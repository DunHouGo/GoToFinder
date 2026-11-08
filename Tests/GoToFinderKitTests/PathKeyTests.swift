import Foundation
import GoToFinderKit

enum PathKeyTests {
    static func register(_ suite: TestSuite) {
        suite.test("trailing slash removed") {
            try expectEqual(PathKey.normalize("/Users/Shared/Folder/"), "/users/shared/folder")
            try expectEqual(PathKey.standardized("/Users/Shared/Folder/"), "/Users/Shared/Folder")
        }

        suite.test("key follows the volume's case sensitivity") {
            try expectEqual(PathKey.normalize("/Users/Shared/A", caseSensitivity: .caseInsensitive),
                            "/users/shared/a")
            try expectEqual(PathKey.normalize("/Users/Shared/A", caseSensitivity: .caseSensitive),
                            "/Users/Shared/A")
            try expectEqual(PathKey.standardized("/Users/Shared/A"), "/Users/Shared/A")
        }

        suite.test("volume probe agrees with the filesystem") {
            let dir = URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("gft-case-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }

            let upper = dir.appendingPathComponent("CaseProbe")
            try expect(FileManager.default.createFile(atPath: upper.path, contents: Data()),
                       "probe file created")
            let lowerExists = FileManager.default.fileExists(
                atPath: dir.appendingPathComponent("caseprobe").path)
            try expectEqual(PathVolumeCaseSensitivity.isCaseSensitive(at: dir.path), !lowerExists,
                            "volume flag must match whether the other case resolves")
        }

        suite.test("dot segments standardized") {
            try expectEqual(PathKey.standardized("/Users/Shared/../Shared/Folder"), "/Users/Shared/Folder")
        }

        suite.test("tilde expansion") {
            try expectEqual(PathKey.standardized("~/Documents"), NSHomeDirectory() + "/Documents")
        }

        suite.test("display name") {
            try expectEqual(PathKey.displayName(for: "/Users/Shared/Folder/"), "Folder")
            try expectEqual(PathKey.displayName(for: "/"), "/")
        }

        suite.test("excluded roots") {
            try expect(PathKey.isExcluded("/"), "root excluded")
            try expect(PathKey.isExcluded("/System/Library"), "system excluded")
            try expect(PathKey.isExcluded(NSHomeDirectory() + "/Library/Caches"), "home Library excluded")
            try expect(!PathKey.isExcluded(NSHomeDirectory() + "/Documents"), "Documents allowed")
            try expect(!PathKey.isExcluded("/Users/Shared"), "Shared allowed")
        }

        suite.test("volume roots and mount points are excluded, folders inside them are not") {
            var mounts = PathKey.mountPoints()
            mounts.insert(PathKey.normalize("/Volumes/MacApps"))
            try expect(PathKey.isVolumeRoot("/Volumes/MacApps", mountPoints: mounts), "mount point")
            try expect(PathKey.isVolumeRoot("/Volumes/MacApps/", mountPoints: mounts), "trailing slash")
            try expect(PathKey.isVolumeRoot("/Volumes/AnotherDisk", mountPoints: mounts),
                       "volume root by path shape")
            try expect(PathKey.isVolumeRoot("/System/Volumes/Data", mountPoints: mounts),
                       "system volume")
            try expect(PathKey.isVolumeRoot("/", mountPoints: mounts), "startup root")
            try expect(!PathKey.isVolumeRoot("/Volumes/MacApps/App", mountPoints: mounts),
                       "a normal folder inside an external volume is a real user directory")
        }

        suite.test("existing directory") {
            try expect(PathKey.isExistingDirectory("/tmp"), "/tmp exists")
            try expect(!PathKey.isExistingDirectory("/tmp/definitely-not-here-\(UUID().uuidString)"),
                       "missing path rejected")
        }
    }
}
