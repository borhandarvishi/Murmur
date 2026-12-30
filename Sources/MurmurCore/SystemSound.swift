import AVFoundation
import CoreAudio
import Foundation

/// Hears what other apps play on this Mac, as 16 kHz mono samples. Nothing is written to disk.
public final class SystemSound: @unchecked Sendable {
    public struct Chunk: Sendable {
        public var samples: [Float]
        /// Not a single sample is different from zero. macOS also delivers this when it doesn't let us listen.
        public var isEmpty: Bool
    }

    private let queue = DispatchQueue(label: "murmur.system-sound", qos: .userInteractive)
    /// What is done with the sound must not hold up the queue on which it arrives, or parts of it get lost.
    private let work = DispatchQueue(label: "murmur.system-sound.work", qos: .userInitiated)
    private let pulse: Pulse
    private let onChunk: @Sendable (Chunk) -> Void
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var procedure: AudioDeviceIOProcID?
    private var gathered: [Float] = []

    /// `onChunk` runs on a background queue, about ten times a second.
    /// `pulse` follows the sound much closer.
    public init(pulse: Pulse, onChunk: @escaping @Sendable (Chunk) -> Void) { (self.pulse, self.onChunk) = (pulse, onChunk) }

    deinit { stop() }

    /// macOS asks the user for permission the first time.
    public func start() throws {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: Self.process(getpid()).map { [$0] } ?? [])
        description.isPrivate = true
        description.muteBehavior = .unmuted
        do {
            try Self.check(AudioHardwareCreateProcessTap(description, &tap))
            var format = AudioStreamBasicDescription()
            try Self.check(Self.read(tap, kAudioTapPropertyFormat, into: &format))
            guard let source = AVAudioFormat(streamDescription: &format),
                  let converter = AVAudioConverter(from: source, to: Microphone.speechFormat) else { throw MurmurError.noSystemSound }
            converter.downmix = true
            // A tap can only be read through a device. This one is private, so it doesn't show up anywhere.
            try Self.check(AudioHardwareCreateAggregateDevice([
                kAudioAggregateDeviceNameKey: "Murmur",
                kAudioAggregateDeviceUIDKey: UUID().uuidString,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceTapListKey: [[
                    kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true,
                ]],
            ] as CFDictionary, &device))
            try Self.check(AudioDeviceCreateIOProcIDWithBlock(&procedure, device, queue) { [weak self] _, input, time, _, _ in
                guard let self, let buffer = AVAudioPCMBuffer(pcmFormat: source, bufferListNoCopy: input),
                      let speech = Microphone.convert(buffer, with: converter), speech.frameLength > 0 else { return }
                let samples = Array(UnsafeBufferPointer(start: speech.floatChannelData![0], count: Int(speech.frameLength)))
                let start = AVAudioTime.seconds(forHostTime: time.pointee.mHostTime) - AVAudioTime.seconds(forHostTime: mach_absolute_time())
                pulse.hear(samples, at: Date.timeIntervalSinceReferenceDate + start + Double(samples.count) / Double(sampleRate))
                take(samples)
            })
            try Self.check(AudioDeviceStart(device, procedure))
        } catch {
            stop()
            throw error
        }
    }

    func take(_ samples: [Float]) {
        gathered += samples
        guard gathered.count >= sampleRate / 10 else { return }
        let chunk = Chunk(samples: gathered, isEmpty: gathered.allSatisfy { $0 == 0 })
        work.async { [onChunk] in onChunk(chunk) }
        gathered.removeAll(keepingCapacity: true)
    }

    public func stop() {
        if let procedure {
            AudioDeviceStop(device, procedure)
            AudioDeviceDestroyIOProcID(device, procedure)
        }
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        (procedure, device, tap) = (nil, AudioObjectID(kAudioObjectUnknown), AudioObjectID(kAudioObjectUnknown))
    }

    // MARK: Who is playing

    /// The processes other than this one that are playing something now.
    public static var playing: [(pid: pid_t, bundleID: String)] {
        var address = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else { return [] }
        return processes.compactMap { process in
            var isPlaying: UInt32 = 0, pid: pid_t = 0
            guard read(process, kAudioProcessPropertyIsRunningOutput, into: &isPlaying) == noErr, isPlaying != 0,
                  read(process, kAudioProcessPropertyPID, into: &pid) == noErr, pid != getpid() else { return nil }
            var name: Unmanaged<CFString>?
            _ = read(process, kAudioProcessPropertyBundleID, into: &name)
            return (pid, name?.takeRetainedValue() as String? ?? "")
        }
    }

    /// Seconds until sound that an app plays now is heard, as the current output says.
    public static var delay: Double {
        var device = AudioObjectID(kAudioObjectUnknown), rate = 0.0, frames: UInt32 = 0
        guard read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, into: &device) == noErr,
              read(device, kAudioDevicePropertyNominalSampleRate, into: &rate) == noErr, rate > 0 else { return 0 }
        for part in [kAudioDevicePropertyLatency, kAudioDevicePropertySafetyOffset, kAudioDevicePropertyBufferFrameSize] {
            var address = AudioObjectPropertyAddress(mSelector: part, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            var count: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &count) == noErr { frames += count }
        }
        return min(Double(frames) / rate, 0.4)
    }

    private static func process(_ pid: pid_t) -> AudioObjectID? {
        var address = address(kAudioHardwarePropertyTranslatePIDToProcessObject), pid = pid
        var process = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &process)
        return status == noErr && process != kAudioObjectUnknown ? process : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<Value>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, into value: inout Value) -> OSStatus {
        var address = address(selector), size = UInt32(MemoryLayout<Value>.size)
        return withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) }
    }

    private static func check(_ status: OSStatus) throws { if status != noErr { throw MurmurError.noSystemSound } }
}
