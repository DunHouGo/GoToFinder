import Foundation
import GoToFinderKit

/// Finder 侧边栏实时同步：解析 sfl4、无 FDA 降级、与自家收藏去重、分组标签、开关持久化。
enum FinderSidebarSourceTests {
    private static func makeFixtureDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gtf-sidebar-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static func bookmark(for url: URL) throws -> Data {
        try url.bookmarkData(options: [], relativeTo: nil)
    }

    static func register(_ suite: TestSuite) {
        suite.test("sfl4 entries keep Finder names and resolve POSIX paths") {
            let root = try makeFixtureDirectory()
            defer { try? FileManager.default.removeItem(at: root) }
            let project = root.appendingPathComponent("ProjectX")
            try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
            let plist: [String: Any] = [
                "items": [
                    ["Name": "ProjectX", "Bookmark": try bookmark(for: project)],
                    ["Name": "NoBookmark"],
                    ["Name": "Missing", "Bookmark": (try? bookmark(
                        for: root.appendingPathComponent("does-not-exist"))) ?? Data()],
                ]
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
            let entries = try FinderSidebarSource.entries(from: data)
            try expectEqual(entries.count, 1, "only resolvable directory bookmarks count")
            let first = try expectNotNil(entries.first)
            try expectEqual(first.name, "ProjectX")
            try expectEqual(first.path, project.resolvingSymlinksInPath().path)
        }

        suite.test("unreadable sfl4 downgrades to noFullDiskAccess instead of throwing in the UI") {
            let denied = FinderSidebarSource.classify(error: NSError(
                domain: NSCocoaErrorDomain, code: 257, userInfo: nil))
            try expectEqual(denied, .noFullDiskAccess(code: 257))
            let other = FinderSidebarSource.classify(error: NSError(
                domain: NSOSStatusErrorDomain, code: -61, userInfo: nil))
            try expectEqual(other, .unreadable(code: -61))
        }

        suite.test("reading a chmod-000 file reports noFullDiskAccess and empty entries") {
            let root = try makeFixtureDirectory()
            defer { try? FileManager.default.removeItem(at: root) }
            let url = root.appendingPathComponent("FavoriteItems.sfl4")
            let plist: [String: Any] = ["items": []]
            try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
                .write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
            let result = FinderSidebarSource.read(url: url)
            guard case .failed(let failure) = result else {
                throw failure("expected failed result, got \(result)")
            }
            try expect(failure.isPermissionDenied, "chmod 000 must be classified as permission denied")
        }

        suite.test("TCC-protected parent directory reports noFullDiskAccess, not missing file") {
            let root = try makeFixtureDirectory()
            let protected = root.appendingPathComponent("protected")
            try FileManager.default.createDirectory(at: protected, withIntermediateDirectories: true)
            defer {
                try? FileManager.default.setAttributes([.posixPermissions: 0o755],
                                                      ofItemAtPath: protected.path)
                try? FileManager.default.removeItem(at: root)
            }
            try FileManager.default.setAttributes([.posixPermissions: 0o000],
                                                  ofItemAtPath: protected.path)
            let result = FinderSidebarSource.read(
                url: protected.appendingPathComponent("FavoriteItems.sfl4"))
            guard case .failed(let failure) = result else {
                throw failure("expected failed result, got \(result)")
            }
            try expect(failure.isPermissionDenied,
                       "TCC denied directory is read as 260 (no such file), must still mean no FDA")
        }

        suite.test("garbage sfl4 reports malformed, never crashes") {
            let result = FinderSidebarSource.read(data: Data("not a plist".utf8))
            guard case .failed(.malformed) = result else {
                throw failure("expected malformed, got \(result)")
            }
        }

        suite.test("sidebar entries dedupe against GoToFinder favorites and themselves") {
            let entries = [FinderSidebarEntry(name: "A", path: "/tmp/A"),
                           FinderSidebarEntry(name: "B", path: "/tmp/B"),
                           FinderSidebarEntry(name: "A2", path: "/tmp/A/")]
            let visible = FinderSidebarPolicy.visibleEntries(sidebar: entries,
                                                             favorites: ["/tmp/B"],
                                                             enabled: true)
            try expectEqual(visible.map(\.name), ["A"], "own favorites win and duplicate paths collapse")
            try expectEqual(FinderSidebarPolicy.visibleEntries(sidebar: entries,
                                                               favorites: [],
                                                               enabled: false), [],
                            "settings switch off hides the whole group")
        }

        suite.test("finder sidebar is its own section ahead of favorites") {
            let sidebarItem = FolderSuggestion(id: -7, path: "/tmp/S", displayName: "S",
                                               score: 0, visitCount: 0, lastVisited: nil,
                                               isFavorite: false, isAppMemory: false,
                                               isMissing: false, isFinderSidebar: true)
            let favorite = FolderSuggestion(id: 1, path: "/tmp/F", displayName: "F",
                                            score: 10, visitCount: 5, lastVisited: Date(),
                                            isFavorite: true, isAppMemory: false, isMissing: false)
            let sections = SuggestionGrouping.sections([favorite, sidebarItem])
            try expectEqual(sections.finderSidebar.map(\.displayName), ["S"])
            try expectEqual(sections.favorites.map(\.displayName), ["F"])
            try expectEqual(SuggestionGrouping.ordered([favorite, sidebarItem]).map(\.displayName), ["S", "F"],
                            "sidebar group renders first")
            try expectEqual(SuggestionSource.finderSidebar.displayName(language: .en), "Finder Sidebar",
                            "source lives in the section title / accessibility, not a row badge")
            try expectEqual(SuggestionRanking.source(for: sidebarItem), .finderSidebar)
        }

        suite.test("finder sidebar rows can be pinned but not removed from recent") {
            let item = FolderSuggestion(id: -8, path: "/tmp/S2", displayName: "S2",
                                        score: 0, visitCount: 0, lastVisited: nil,
                                        isFavorite: false, isAppMemory: false,
                                        isMissing: false, isFinderSidebar: true)
            let actions = OverlayContextMenu.actions(for: item)
            try expect(actions.contains(.pin), "sidebar folder can be pinned into GoToFinder")
            try expect(!actions.contains(.removeFromRecent),
                       "it is not a recent entry, so removing it would be a no-op")
        }

        suite.test("show Finder sidebar setting defaults on and persists") {
            let name = "gtf.test.finderSidebar.\(UUID().uuidString)"
            let defaults = try expectNotNil(temporaryDefaults(named: name))
            defer { defaults.removePersistentDomain(forName: name) }
            let settings = AppSettings(defaults: defaults)
            try expectEqual(settings.showFinderSidebar, true, "default is on")
            settings.showFinderSidebar = false
            try expectEqual(AppSettings(defaults: defaults).showFinderSidebar, false, "value persists")
        }

        suite.test("sfl4 reload is throttled to five minutes on Finder changes") {
            let now = Date()
            try expectEqual(FinderSidebarPolicy.shouldReload(lastLoaded: nil, now: now, finderChanged: false),
                            true, "first launch always reads")
            try expectEqual(FinderSidebarPolicy.shouldReload(lastLoaded: now.addingTimeInterval(-10),
                                                             now: now, finderChanged: true),
                            false, "within the throttle window")
            try expectEqual(FinderSidebarPolicy.shouldReload(lastLoaded: now.addingTimeInterval(-301),
                                                             now: now, finderChanged: true),
                            true, "after five minutes")
            try expectEqual(FinderSidebarPolicy.shouldReload(lastLoaded: now.addingTimeInterval(-301),
                                                             now: now, finderChanged: false),
                            false, "no Finder change, no read")
        }

        suite.test("FDA status maps to readable permission text and settings deep link") {
            try expectEqual(FDAStatus.detect(nil), .unknown, "never probed is unknown, not granted")
            try expectEqual(FDAStatus.detect(.failed(.noFullDiskAccess(code: 257))), .denied(code: 257))
            try expectEqual(FDAStatus.granted.isGranted, true)
            try expectEqual(FDAStatus.denied(code: 257).isGranted, false)
            let deniedText = FDAStatus.denied(code: 257).text(language: .zhHans)
            try expect(deniedText.detail.contains("Finder 侧边栏"), "explains what FDA is used for")
            try expect(deniedText.status.contains("257"), "shows the real error code")
            let grantedText = FDAStatus.granted.text(language: .en)
            try expectEqual(grantedText.status, "Granted")
            try expectEqual(FinderSidebarPolicy.openSettingsURL,
                            "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
        }
    }
}
