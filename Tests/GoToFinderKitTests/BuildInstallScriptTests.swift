import Foundation

enum BuildInstallScriptTests {
    static func register(_ suite: TestSuite) {
        suite.test("build and install script exposes release debug and launch modes") {
            let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            let script = root.appendingPathComponent("Scripts/build_install.sh")
            let output = Pipe()
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [script.path, "--help"]
            process.standardOutput = output
            process.standardError = output
            try process.run()
            process.waitUntilExit()
            let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)

            try expectEqual(process.terminationStatus, 0, "help exit status: \(text)")
            try expect(text.contains("--debug"), "help should document debug builds: \(text)")
            try expect(text.contains("--launch"), "help should document launching after install: \(text)")
        }
    }
}
