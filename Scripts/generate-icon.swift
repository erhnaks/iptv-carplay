// Export a preview from the app's authoritative Icon Composer document.
// Usage: swift Scripts/generate-icon.swift <output.png> [Default|Dark|TintedDark] [26|27]
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift Scripts/generate-icon.swift <output.png> [rendition] [generation]\n", stderr)
    exit(1)
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let selector = Process()
selector.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
selector.arguments = ["-p"]
let selectedPath = Pipe()
selector.standardOutput = selectedPath
try selector.run()
let selectedData = selectedPath.fileHandleForReading.readDataToEndOfFile()
selector.waitUntilExit()
guard selector.terminationStatus == 0 else { exit(selector.terminationStatus) }
let developerPath = ProcessInfo.processInfo.environment["DEVELOPER_DIR"]
    ?? String(decoding: selectedData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
let tool = URL(fileURLWithPath: developerPath).deletingLastPathComponent()
    .appendingPathComponent("Applications/Icon Composer.app/Contents/Executables/ictool")
let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
let exporter = Process()
exporter.executableURL = tool
exporter.arguments = [
    root.appendingPathComponent("App/AppIcon.icon").path,
    "--export-image", "--output-file", output.path,
    "--platform", "iOS", "--rendition", CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "Default",
    "--width", "1024", "--height", "1024", "--scale", "1",
    "--design-generation", CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "27"
]
try exporter.run()
exporter.waitUntilExit()
exit(exporter.terminationStatus)
