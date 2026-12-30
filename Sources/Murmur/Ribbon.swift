import SwiftUI
import MurmurCore

/// The text over other apps: a panel that stays in front, also of a film that fills the screen, and never takes the focus.
final class Ribbon {
    private let listener: Listener
    private var panel: NSPanel?

    init(listener: Listener) { self.listener = listener }

    var isShown = false {
        didSet {
            guard isShown != oldValue else { return }
            isShown ? show() : hide()
        }
    }

    private var window: NSWindow? { NSApp.windows.first { $0.identifier?.rawValue == "main" } }

    private func show() {
        let screen = (window?.screen ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let size = NSSize(width: min(1000, screen.width - 80), height: 150)
        let panel = NSPanel(contentRect: NSRect(x: screen.midX - size.width / 2, y: screen.minY + 48, width: size.width, height: size.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        (panel.isOpaque, panel.hasShadow, panel.backgroundColor) = (false, false, .clear)
        (panel.isMovableByWindowBackground, panel.hidesOnDeactivate, panel.isReleasedWhenClosed) = (true, false, false)
        panel.contentView = NSHostingView(rootView: RibbonView().environment(listener))
        panel.orderFrontRegardless()
        self.panel = panel
        window?.miniaturize(nil)
    }

    private func hide() {
        panel?.close()
        panel = nil
        window?.deminiaturize(nil)
    }
}

private struct RibbonView: View {
    @Environment(Listener.self) private var listener
    @State private var isHovered = false

    var body: some View {
        let lines = Array(listener.lines.suffix(2))
        TimelineView(.periodic(from: .now, by: 1)) { moment in
            let isQuiet = listener.elapsed(at: moment.date) - listener.changedAt > 5
            VStack(spacing: 6) {
                if lines.isEmpty || isQuiet {
                    // Something to hold on to while there is nothing to read.
                    CommaView(height: 22).opacity(0.55).padding(.vertical, 4)
                } else {
                    ForEach(lines) { line in
                        LyricLine(line: line, size: 32)
                            .opacity(line.id == lines.last?.id ? 1 : 0.55)
                            .transition(.asymmetric(insertion: .opacity, removal: .identity))
                    }
                }
            }
            .animation(.smooth(duration: 0.3), value: lines.last?.id)
            .direction(of: listener.language)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(Color.black.opacity(0.72), in: .rect(cornerRadius: 8))
            .overlay(alignment: .topTrailing) {
                if isHovered {
                    HStack(spacing: 2) {
                        button("Back to the window", "macwindow") { listener.isFloating = false }
                        button("Finish", "xmark") { listener.stop() }
                    }
                    .padding(3)
                    .background(Color.black, in: .rect(cornerRadius: 6))
                    .offset(x: 10, y: -16)
                }
            }
            .contentShape(.rect)
            .onHover { isHovered = $0 }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .foregroundStyle(Color(red: 0.98, green: 0.94, blue: 0.89))
    }

    private func button(_ name: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(name, systemImage: symbol, action: action)
            .buttonStyle(IconButton(symbol: 13, side: 30)).help(name)
    }
}
