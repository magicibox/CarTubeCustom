import Foundation

// Magicibox app icon, embedded as base64 at exact icon sizes.
// Usage: swift generate-icons.swift <output-directory>
let outputDirectory = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : FileManager.default.currentDirectoryPath
try? FileManager.default.createDirectory(
    atPath: outputDirectory, withIntermediateDirectories: true)

let icons: [String: String] = [
    "AppIcon60x60@2x.png":
        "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" +
        "AElFTkSuQmCC" +
        "",
    "AppIcon60x60@3x.png":
        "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" +
        "",
    "AppIcon76x76@2x~ipad.png":
        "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" +
        "",
]
for (name, base64) in icons {
    guard let data = Data(base64Encoded: base64) else { exit(1) }
    try data.write(to: URL(fileURLWithPath: outputDirectory).appendingPathComponent(name))
}
print("Wrote Magicibox icons")
