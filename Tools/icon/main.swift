// Draws the app icon from Logo.swift. Usage, from the repository root:
//   swiftc -swift-version 6 Sources/Murmur/Logo.swift Tools/icon/main.swift -o .build/icon && .build/icon Resources/Murmur.icns
import SwiftUI

let folder = FileManager.default.temporaryDirectory.appending(path: "Murmur.iconset")
try? FileManager.default.removeItem(at: folder)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let renderer = ImageRenderer(content: IconView(isSmall: points <= 32))
    renderer.scale = CGFloat(points * scale) / 1024
    let png = NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!
    try png.write(to: folder.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}
let tool = try Process.run(URL(filePath: "/usr/bin/iconutil"), arguments: ["-c", "icns", "-o", CommandLine.arguments[1], folder.path])
tool.waitUntilExit()
exit(tool.terminationStatus)
