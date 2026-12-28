import Foundation
import GoToFinderKit

/// 发布前审阅发现的问题，逐条固化。
enum ReleaseBehaviorTests {
    private static func tempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gtf-release-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    private static func defaults() -> UserDefaults {
        temporaryDefaults("gtf-release")
    }
    private static func repoFile(_ relative: String) throws -> String {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    static func register(_ suite: TestSuite) {
        suite.test("pins match however the path is spelled") {
            let order = AppLaunchOrder(pinned: ["/Applications/x/../Editor.app"])
            try expect(order.isPinned("/Applications/Editor.app"), "存储值要归一化后比较")
            try expect(order.isPinned("/Applications/./Editor.app"), "查询值也要归一化")
            try expectEqual(order.position(of: "/Applications/Editor.app"), 0)
        }
        suite.test("concurrent launch records do not lose entries") {
            let shared = defaults()
            DispatchQueue.concurrentPerform(iterations: 40) { index in
                AppLaunchStore(defaults: shared).recordLaunch("/Applications/App\(index).app")
            }
            try expectEqual(AppLaunchStore(defaults: shared).order.recent.count, 40)
        }
        suite.test("a system folder cannot be added as a user app root") {
            let shared = defaults()
            let store = AppSearchRootsStore(defaults: shared)
            store.add("/Applications")
            try expectEqual(store.userRoots, [])
            shared.set(["/Applications"], forKey: AppSearchRootsStore.userRootsKey)
            let paths = store.entries(pathExists: { _ in true }).map(\.path)
            try expectEqual(paths.count, Set(paths).count, "旧数据里的重复项不能让列表出现两行同一路径")
        }
        suite.test("pruning only removes files the app itself writes") {
            let directory = try tempDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let mine = ["s2-20260101-000000.txt", "s2-20260102-000000.txt"]
            let theirs = ["s2-zz-notes.txt", "verify-report.md", "gotofinder-backup.zip"]
            for name in mine + theirs {
                try "x".write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            Diagnostics.pruneDiagnosticArtifacts(in: directory, keepingPerPrefix: 1)
            let left = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
            try expectEqual(left, (["s2-20260102-000000.txt"] + theirs).sorted())
        }
        suite.test("fuzzy matches must start at a word") {
            try expectNil(QuickSearch.rank(name: "Documents", path: "/x", query: "om"),
                          "从词中间开始的子序列噪声太大")
            try expectEqual(QuickSearch.rank(name: "Finder", path: "/x", query: "fdr"), 6)
            try expectEqual(QuickSearch.rank(name: "Visual Studio Code", path: "/x", query: "sd"), 6)
        }
        suite.test("CI and release run on a supported macOS runner") {
            for file in [".github/workflows/ci.yml", ".github/workflows/release.yml"] {
                let workflow = try repoFile(file)
                try expect(workflow.contains("runs-on: macos-26"), "\(file) 必须用仍受支持的 runner")
            }
        }
        suite.test("release builds ignore probe launch arguments") {
            for file in ["AppDelegate.swift", "AppCoordinator.swift"] {
                let source = try repoFile("Sources/GoToFinder/\(file)")
                try expect(!source.contains("CommandLine.arguments"),
                           "\(file) 只能通过 ProbeArguments 读启动参数")
            }
            let script = try repoFile("Scripts/build_app.sh")
            try expect(script.contains("--probes"), "探针构建要显式开启")
        }
        suite.test("release app is built for both architectures") {
            let script = try repoFile("Scripts/build_app.sh")
            try expect(script.contains("--arch arm64 --arch x86_64"), "发布版要支持 Intel")
        }
        suite.test("changelog records this release work") {
            try expect(try repoFile("CHANGELOG.md").contains("## 2026-12-28"), "更新日志缺本次条目")
        }
        suite.test("closing a panel voids in-flight scans even without a session") {
            let monitor = try repoFile("Sources/GoToFinderKit/PanelMonitor.swift")
            let close = monitor.components(separatedBy: "private func closeSession(pid: pid_t) {")[1]
            let invalidate = close.range(of: "scanGate.invalidate(pid)")
            let guardLine = close.range(of: "guard let session")
            try expect(invalidate != nil && guardLine != nil && invalidate!.lowerBound < guardLine!.lowerBound,
                       "invalidate 必须在 guard 之前")
        }
    }
}

/// 审阅修复里新增的小部件。
enum ReleaseComponentTests {
    static func register(_ suite: TestSuite) {
        suite.test("a panel that died while being scanned is rejected") {
            var gate = PanelScanGate()
            let ticket = gate.ticket(for: 1)
            try expect(!gate.accepts(ticket, pid: 1, isRetry: false, hasSession: false, windowAlive: false),
                       "窗口已经没了")
        }
        suite.test("only one scan runs per app and requests coalesce behind it") {
            var queue = PanelScanCoalescer()
            let first = PanelScanRequest(triggeredAt: 1, isRetry: false)
            try expectEqual(queue.submit(first, for: 7), first, "空闲时立即开始")
            try expectNil(queue.submit(PanelScanRequest(triggeredAt: 2, isRetry: false), for: 7))
            try expectNil(queue.submit(PanelScanRequest(triggeredAt: 3, isRetry: true), for: 7))
            try expectEqual(queue.finished(7), PanelScanRequest(triggeredAt: 2, isRetry: false),
                            "重试不能盖掉新事件")
            try expectNil(queue.finished(7), "没有排队的请求就回到空闲")
            try expectNotNil(queue.submit(first, for: 7))
        }
        suite.test("no detected panel keeps its own exit code") {
            try expectEqual(BenchExit.code(completed: 0, passed: false), 4)
            try expectEqual(BenchExit.code(completed: 20, passed: false), 5)
            try expectEqual(BenchExit.code(completed: 20, passed: true), 0)
        }
        suite.test("on-screen time is the last moment the panel was still absent") {
            var clock = PanelAppearanceClock()
            try expectNil(clock.observe(present: false, sampledAt: 1.0))
            try expectNil(clock.observe(present: false, sampledAt: 1.5))
            try expectEqual(clock.observe(present: true, sampledAt: 2.0), 1.5, "宁可高估延迟")
        }
        suite.test("a full cache drops old entries but keeps recent ones") {
            var cache = TwoGenerationCache<Int, Int>(capacity: 2)
            for key in 1...3 { cache.insert(key, for: key) }
            try expectEqual(cache.value(for: 1), 1, "上一代仍可读")
            for key in 4...6 { cache.insert(key, for: key) }
            try expectNil(cache.value(for: 2), "两代之前的被淘汰")
            try expectEqual(cache.value(for: 6), 6)
        }
        suite.test("sidebar path fallback is bounded by time and a generous row cap") {
            try expect(SidebarScanBudget.allows(row: 20, elapsedMs: 40), "第 21 行也要能解析")
            try expect(!SidebarScanBudget.allows(row: 20, elapsedMs: SidebarScanBudget.maxMs + 1), "超时停止")
            try expect(!SidebarScanBudget.allows(row: SidebarScanBudget.maxRows, elapsedMs: 0), "行数封顶")
        }
        suite.test("app roots can be listed without touching the disk") {
            let store = AppSearchRootsStore(defaults: temporaryDefaults("gtf-list"))
            store.add("/Volumes/Definitely/Missing")
            let listed = store.listedEntries()
            try expect(listed.contains { $0.isUserRoot && !$0.isMissing }, "列出阶段不做存在性检查")
        }
    }
}

/// 第二轮审阅发现的问题。
enum ReviewRoundTwoTests {
    private static var root: URL { URL(fileURLWithPath: FileManager.default.currentDirectoryPath) }
    private static func swiftFiles(_ directory: String) throws -> [(name: String, source: String)] {
        let base = root.appendingPathComponent(directory)
        return try FileManager.default.contentsOfDirectory(atPath: base.path)
            .filter { $0.hasSuffix(".swift") }
            .map { ($0, try String(contentsOf: base.appendingPathComponent($0), encoding: .utf8)) }
    }

    static func register(_ suite: TestSuite) {
        suite.test("reading an old entry keeps it alive across the next rotation") {
            var cache = TwoGenerationCache<Int, Int>(capacity: 2)
            for key in 1...3 { cache.insert(key, for: key) }
            try expectEqual(cache.value(for: 1), 1)
            cache.insert(4, for: 4)
            try expectEqual(cache.value(for: 1), 1, "刚读过的不该被淘汰")
            try expectNil(cache.value(for: 2))
        }
        suite.test("non-release builds never take the release archive names") {
            let script = try String(contentsOf: root.appendingPathComponent("Scripts/build_app.sh"),
                                    encoding: .utf8)
            try expect(script.contains("GoToFinder-$VERSION$SUFFIX.zip"), "zip 名要带构建类型后缀")
            try expect(script.contains("GoToFinder-$VERSION$SUFFIX.dmg"), "DMG 名要带构建类型后缀")
        }
        suite.test("tests create throwaway defaults only through the cleaning helper") {
            let needle = "UserDefaults(suite" + "Name:"
            let offenders = try swiftFiles("Tests/GoToFinderKitTests")
                .filter { $0.name != "TestHarness.swift" && $0.source.contains(needle) }
                .map(\.name).sorted()
            try expectEqual(offenders, [], "直接创建的 suite 不会被清理")
        }
        suite.test("no app source reads launch arguments around ProbeArguments") {
            for file in try swiftFiles("Sources/GoToFinder") where file.name != "ProbeArguments.swift" {
                let reads = file.source.components(separatedBy: "\n")
                    .filter { $0.contains("CommandLine.arguments") }
                if file.name == "main.swift" {
                    try expectEqual(reads.count, 1, "main.swift 只允许 --check-permissions 一处")
                    try expect(reads[0].contains("--check-permissions"), reads[0])
                } else {
                    try expectEqual(reads, [], "\(file.name) 绕过了 ProbeArguments")
                }
            }
            let script = try String(contentsOf: root.appendingPathComponent("Scripts/build_app.sh"),
                                    encoding: .utf8)
            try expectEqual(script.components(separatedBy: "-DGTF_PROBES").count, 2, "探针宏只能出现一处")
        }
    }
}

enum ReviewRoundTwoComponentTests {
    static func register(_ suite: TestSuite) {
        suite.test("detaching an app drops its pending scan") {
            var queue = PanelScanCoalescer()
            let request = PanelScanRequest(triggeredAt: 1, isRetry: false)
            _ = queue.submit(request, for: 7)
            _ = queue.submit(request, for: 7)
            queue.reset(7)
            try expectNil(queue.finished(7), "进程已解除监听，不能再补扫")
            try expectNotNil(queue.submit(request, for: 7))
        }
        suite.test("a relisting keeps the missing badges until the recheck lands") {
            let previous = [AppSearchRootEntry(path: "/Volumes/A", isUserRoot: true, isMissing: true)]
            let listed = [AppSearchRootEntry(path: "/Volumes/A", isUserRoot: true, isMissing: false),
                          AppSearchRootEntry(path: "/Volumes/B", isUserRoot: true, isMissing: false)]
            let merged = AppSearchRootEntry.keepingMissing(listed, from: previous)
            try expectEqual(merged.map(\.isMissing), [true, false])
        }
        suite.test("the sidebar budget is checked between AX nodes, not only between rows") {
            var reads = 0
            let path: String? = SidebarScanBudget.firstPath(in: [1, 2, 3, 4], allows: { reads < 2 },
                                                            read: { _ in reads += 1; return nil })
            try expectNil(path)
            try expectEqual(reads, 2, "超预算后不再读下一个节点")
            try expectEqual(SidebarScanBudget.firstPath(in: [1, 2], allows: { true },
                                                        read: { $0 == 2 ? "/x" : nil }), "/x")
        }
    }
}
