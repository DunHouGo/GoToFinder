import Foundation
import GoToFinderKit
/// 仓库级审计用例：审查发现的几处问题在这里固化为断言，防止回归。
/// 这些检查读取仓库内的真实文件（测试进程的工作目录是仓库根，与 BuildInstallScriptTests 同口径）。
enum RepoAuditTests {
    private static func repoFile(_ relative: String) throws -> String {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    private static func occurrences(of needle: String, in haystack: String) -> Int {
        var count = 0
        var range = haystack.startIndex..<haystack.endIndex
        while let found = haystack.range(of: needle, range: range) {
            count += 1
            range = found.upperBound..<haystack.endIndex
        }
        return count
    }

    static func register(_ suite: TestSuite) {
        suite.test("CI runs the gate on the repository default branch") {
            let workflow = try repoFile(".github/workflows/ci.yml")
            try expect(workflow.contains("branches: [master"),
                        "远端默认分支是 master；push 过滤必须包含 master，否则直推永远不跑 CI")
        }
        suite.test("jump failures never overwrite the system pasteboard") {
            let coordinator = try repoFile("Sources/GoToFinder/AppCoordinator.swift")
            let clears = occurrences(of: "NSPasteboard.general.clearContents()", in: coordinator)
            try expectEqual(clears, 1,
                            "清空剪贴板只允许出现在显式的“复制路径”动作里，got \(clears) 处")
            try expect(coordinator.contains("clipboardPathPromptEnabled"),
                        "剪贴板询问必须走设置开关，而不是探针参数之外无条件启用")
        }
        suite.test("jump success reuses the jumper's verified directory instead of rereading") {
            let coordinator = try repoFile("Sources/GoToFinder/AppCoordinator.swift")
            // 剩下的读取：自动跳转决策前、浮层 chip 后台读取、跳转失败时写日志。
            try expectEqual(occurrences(of: "PanelPathReader.currentDirectory(", in: coordinator), 3,
                            "directory reads in AppCoordinator")
            try expectEqual(occurrences(of: "PanelPathReader.directoryLabel(", in: coordinator), 1,
                            "where label reads in AppCoordinator")
            // 红线：两条写历史的成功路径仍然要拿实际读数和目标比对。
            try expectEqual(occurrences(of: "JumpVerification.evaluate(target:", in: coordinator), 2,
                            "success paths that recheck the directory")
        }

        suite.test("the raised bar is lowered as soon as another app activates") {
            let monitor = try repoFile("Sources/GoToFinder/OverlayZOrderMonitor.swift")
            try expectEqual(occurrences(of: "NSWorkspace.didActivateApplicationNotification", in: monitor), 1,
                            "waiting for the 150ms tick leaves the bar above the new app")
        }

        suite.test("store no longer ships the misleading removeMissing dead path") {
            let store = try repoFile("Sources/GoToFinderKit/SQLiteStore.swift")
            try expect(!store.contains("func removeMissing"),
                        "removeMissing 无人调用且语义与名字相反（不看 is_missing、按路径关联保护 app_memory）；要么删除要么真正按失效目录收敛")
        }
        suite.test("store SQL keeps every value behind a bound parameter") {
            let store = try repoFile("Sources/GoToFinderKit/SQLiteStore.swift")
            try expect(!store.contains("\\(loser)"),
                        "迁移 SQL 里不允许字符串插值 loser；必须用 ? 绑定")
            try expect(!store.contains("\\(keeper)"),
                        "迁移 SQL 里不允许字符串插值 keeper；必须用 ? 绑定")
        }
        suite.test("verify-all never reports PASS without a directory recheck") {
            let verifier = try repoFile("Sources/GoToFinderKit/VerifyAll.swift")
            try expect(!verifier.contains("PASS(按键链)"),
                        "复核读不到面板目录时只能判 FAIL；“按键链 PASS”会让证据失真")
        }
        suite.test("diagnostics keeps os log redaction and artifact pruning wired") {
            let diagnostics = try repoFile("Sources/GoToFinderKit/Diagnostics.swift")
            try expect(diagnostics.contains("privacy: .private"),
                        "用户路径走统一日志必须以 private 记录")
            try expect(!diagnostics.contains("privacy: .public"),
                       "不允许再以 public 记录可能含路径的消息")
            try expect(diagnostics.contains("pruneDiagnosticArtifacts"),
                        "诊断产物（s2/verify/auto-jump/watch/probe）必须接入按前缀滚动清理")
        }
        suite.test("packaging scripts stay directly executable") {
            // 实测 ./Scripts/build_app.sh 曾因丢失可执行位直接 permission denied，
            // 文档与 CI 都按 ./Scripts/… 调用，必须保住执行位。
            let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            let fm = FileManager.default
            for name in ["Scripts/build_app.sh", "Scripts/install.sh", "Scripts/check.sh"] {
                let path = root.appendingPathComponent(name).path
                let attributes = try? fm.attributesOfItem(atPath: path)
                let mode = (attributes?[.posixPermissions] as? Int) ?? 0
                try expect(mode & 0o100 != 0, "\(name) 必须可执行，当前 mode=\(String(mode, radix: 8))")
            }
        }
        suite.test("app launch directories are configurable and wired end to end") {
            let controller = try repoFile("Sources/GoToFinder/QuickSearchController.swift")
            try expect(controller.contains("rescanApplicationCatalog"),
                        "设置变更必须能触发 App 目录 catalog 重扫")
            try expect(controller.contains("QuickApplicationCatalog.invalidate()"),
                        "重扫前必须失效进程级 catalog 缓存")
            let coordinator = try repoFile("Sources/GoToFinder/AppCoordinator.swift")
            try expect(coordinator.contains(".rescanApplicationCatalog"),
                       "applySettingsChange 必须接线 rescanApplicationCatalog 动作")
            let settings = try repoFile("Sources/GoToFinder/SettingsView.swift")
            try expect(settings.contains("AppSearchRootsStore"),
                       "设置页必须能增删 App 启动目录（用户外置盘目录）")
            try expect(settings.contains("AppSearchRootsStore.settingsKey"),
                       "设置页增删目录后必须按 SettingsChangePlan 的合成键触发重扫")
            let delegate = try repoFile("Sources/GoToFinder/AppDelegate.swift")
            try expect(delegate.contains("loadAppRoots"),
                       "AppDelegate 要把目录列表与增删动作接进设置页")
        }
        suite.test("quick search surface and app windows are token-driven") {
            let quickSearch = try repoFile("Sources/GoToFinder/QuickSearchController.swift")
            try expect(!quickSearch.contains("cornerRadius: 12, style"),
                        "面板圆角必须走 QuickSearchMetrics.panelCornerRadius")
            let uses = quickSearch.components(separatedBy: "QuickSearchMetrics.").count - 1
                + quickSearch.components(separatedBy: "ResultRowLayout.rowVerticalPadding").count - 1
            try expectGreaterThanOrEqual(uses, 8,
                                          "快速搜索面板的尺寸/间距/圆角必须至少 8 处走令牌，got \(uses)")
            let delegate = try repoFile("Sources/GoToFinder/AppDelegate.swift")
            try expect(delegate.contains("SettingsMetrics.windowWidth"),
                        "设置窗口宽度必须走 SettingsMetrics 令牌")
            try expect(delegate.contains("SettingsMetrics.onboardingWidth"),
                        "引导窗口宽度必须走 SettingsMetrics 令牌")
        }
        suite.test("settings chrome is token-driven and keeps the 11pt floor") {
            let settings = try repoFile("Sources/GoToFinder/SettingsView.swift")
            try expect(!settings.contains(".font(.system(size: 10"),
                        "10pt 字号低于 HIG 下限，必须抬到令牌化的 captionSize")
            try expect(!settings.contains("frame(width: 150)"),
                        "控件列宽不得各自为政（150pt 版本必须并入统一列宽令牌）")
            try expect(!settings.contains("frame(width: 110)"),
                        "控件列宽不得各自为政（110pt 版本必须并入统一列宽令牌）")
            try expect(!settings.contains("cornerRadius: 10, style"),
                        "卡片圆角必须走 SettingsMetrics.cardCornerRadius，不得写字面量")
            let tokenUses = settings.components(separatedBy: "SettingsMetrics.").count - 1
                + settings.components(separatedBy: "SettingsTypography.size(for:").count - 1
            try expectGreaterThanOrEqual(tokenUses, 8,
                                          "设置页的字号/间距/宽度必须至少有 8 处走令牌，got \(tokenUses)")
        }
        suite.test("settings pages use flat fixed-height rows") {
            let settings = try repoFile("Sources/GoToFinder/SettingsView.swift")
            try expect(!settings.contains("DisclosureGroup"),
                       "系统折叠组的箭头会跑出卡片内边距，改用对齐的设置行")
            try expect(settings.contains("struct AppRootsSheet"),
                       "App 目录列表必须放进独立面板，不能塞进 29pt 的固定行高")
            try expect(!settings.contains("frame(width: 600"),
                       "管理面板不得保留 600pt 宽度")
        }
        suite.test("clipboard prompt logs carry no path payload") {
            let prompt = try repoFile("Sources/GoToFinder/ClipboardPathPrompt.swift")
            try expect(!prompt.contains("prompt target="), "询问日志不得携带完整路径")
            try expect(!prompt.contains("jump target="), "跳转日志不得携带完整路径")
        }
    }
}
