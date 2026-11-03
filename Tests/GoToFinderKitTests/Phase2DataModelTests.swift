import Foundation
import GoToFinderKit

enum VolumeIdentityTests {
    static func register(_ suite: TestSuite) {
        suite.test("volume uuid is real, not an empty placeholder") {
            let uuid = PathKey.volumeUUID(for: "/")
            try expect(!uuid.isEmpty, "root volume must expose a UUID, got '\(uuid)'")
        }

        suite.test("recorded folders persist the real volume uuid") {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-volume-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try SQLiteStore(url: directory.appendingPathComponent("test.sqlite"))
            let path = directory.path
            _ = try store.record(JumpRecord(path: path, bundleID: "com.example.volume",
                                            appName: "VolumeApp", source: .dialogJump))
            let uuid = try store.volumeUUID(forPath: path)
            try expectEqual(uuid, PathKey.volumeUUID(for: path),
                            "folder row must store the real volume uuid")
            try expect(!(uuid ?? "").isEmpty, "stored uuid must not be empty")
        }
    }
}

enum AppMemoryFlagsTests {
    static func register(_ suite: TestSuite) {
        suite.test("pinned flag is persisted and read back") {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-pinned-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try SQLiteStore(url: directory.appendingPathComponent("test.sqlite"))
            let path = directory.path
            _ = try store.record(JumpRecord(path: path, bundleID: "com.example.pinned",
                                            appName: "PinnedApp", source: .dialogJump))
            let before = try store.appMemoryRows().first
            try expectEqual(before?.pinned, false, "default is unpinned")
            try store.setAppPinned(bundleID: "com.example.pinned", pinned: true)
            let after = try store.appMemoryRows().first
            try expectEqual(after?.pinned, true, "pinned must round-trip")
        }

        suite.test("auto_jump flag gates the app default directory") {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-autojump-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try SQLiteStore(url: directory.appendingPathComponent("test.sqlite"))
            let path = directory.path
            _ = try store.record(JumpRecord(path: path, bundleID: "com.example.gate",
                                            appName: "GateApp", source: .dialogJump))
            try expectNotNil(try store.appMemory(for: "com.example.gate"), "enabled by default")
            try store.setAppAutoJump(bundleID: "com.example.gate", enabled: false)
            try expectNil(try store.appMemory(for: "com.example.gate"), "disabled -> no memory")
            let row = try store.appMemoryRows().first
            try expectEqual(row?.autoJump, false, "row reflects the flag")
        }
    }
}
