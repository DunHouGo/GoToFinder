import Foundation
import GoToFinderKit

enum OverlayInteractionTests {
    private static func suggestion(id: Int64, path: String, favorite: Bool, appMemory: Bool) -> FolderSuggestion {
        FolderSuggestion(id: id, path: path, displayName: (path as NSString).lastPathComponent,
                         score: 1, visitCount: 1, lastVisited: Date(),
                         isFavorite: favorite, isAppMemory: appMemory, isMissing: false)
    }

    static func register(_ suite: TestSuite) {
        // MARK: 单击模式

        suite.test("click mode defaults to single click jump") {
            let name = "gotofinder.tests.clickmode.\(UUID().uuidString)"
            let defaults = try expectNotNil(temporaryDefaults(named: name), "defaults")
            defaults.removePersistentDomain(forName: name)
            let settings = AppSettings(defaults: defaults)
            try expectEqual(settings.overlayClickMode, .singleJump, "default")
            try expectEqual(OverlayClickMode.allCases.count, 3, "three modes")
        }

        suite.test("click mode persists all three values") {
            let name = "gotofinder.tests.clickmode.\(UUID().uuidString)"
            let defaults = try expectNotNil(temporaryDefaults(named: name), "defaults")
            defaults.removePersistentDomain(forName: name)
            let settings = AppSettings(defaults: defaults)
            for mode in OverlayClickMode.allCases {
                settings.overlayClickMode = mode
                try expectEqual(settings.overlayClickMode, mode, mode.rawValue)
            }
            // 未知值回落到默认（单击跳转），不会被读成 off。
            defaults.set("bogus", forKey: "overlayClickMode")
            try expectEqual(settings.overlayClickMode, .singleJump, "fallback")
        }

        // MARK: 键盘

        suite.test("key codes map to overlay commands") {
            try expectEqual(OverlayKeyCommand.map(keyCode: 126), .moveUp, "up")
            try expectEqual(OverlayKeyCommand.map(keyCode: 125), .moveDown, "down")
            try expectEqual(OverlayKeyCommand.map(keyCode: 36), .jump, "return")
            try expectEqual(OverlayKeyCommand.map(keyCode: 76), .jump, "keypad enter")
            try expectEqual(OverlayKeyCommand.map(keyCode: 53), .closeOverlay, "esc")
            try expectNil(OverlayKeyCommand.map(keyCode: 0), "other keys")
        }

        suite.test("space previews only when the filter is empty") {
            try expectEqual(OverlayKeyCommand.previewOrText(filterIsEmpty: true), .preview,
                            "empty filter: space shows folder info")
            try expectEqual(OverlayKeyCommand.previewOrText(filterIsEmpty: false), .text(" "),
                            "typing filter: space stays a space")
        }

        suite.test("selection wraps at both ends") {
            try expectEqual(SelectionStepper.move(current: 0, count: 5, delta: -1), 4, "wrap up")
            try expectEqual(SelectionStepper.move(current: 4, count: 5, delta: 1), 0, "wrap down")
            try expectEqual(SelectionStepper.move(current: 2, count: 5, delta: 1), 3, "plain down")
            try expectEqual(SelectionStepper.move(current: nil, count: 5, delta: 1), 0, "first down")
            try expectEqual(SelectionStepper.move(current: nil, count: 5, delta: -1), 4, "last up")
            try expectNil(SelectionStepper.move(current: 0, count: 0, delta: 1), "empty")
        }

        suite.test("keyboard order matches overlay grouping") {
            let items = [
                suggestion(id: 1, path: "/tmp/recent", favorite: false, appMemory: false),
                suggestion(id: 2, path: "/tmp/app", favorite: false, appMemory: true),
                suggestion(id: 3, path: "/tmp/favorite", favorite: true, appMemory: false),
            ]
            let ordered = SuggestionGrouping.ordered(items)
            try expectEqual(ordered.map(\.id), [3, 2, 1], "favorites → app → recent")
        }

        suite.test("Return is consumed once the overlay is visible and a row is selected") {
            // 浮层可见 + 有候选 + 面板焦点不在文本输入框：Return 一次即跳。
            try expect(OverlayKeyPolicy.consumesReturn(isVisible: true, hasItems: true,
                                                        selectionUserDriven: false,
                                                        focusIsTextEntry: false),
                       "fresh overlay consumes Return when focus is not a text field")
            // 用户已经在浮层里选过行：即使面板搜索框仍有焦点，也归浮层。
            try expect(OverlayKeyPolicy.consumesReturn(isVisible: true, hasItems: true,
                                                       selectionUserDriven: true,
                                                       focusIsTextEntry: true),
                       "user selection wins over panel text focus")
            // 没在浮层里选过、焦点又在文本输入框：放行，避免抢走搜索框的 Return。
            try expect(!OverlayKeyPolicy.consumesReturn(isVisible: true, hasItems: true,
                                                        selectionUserDriven: false,
                                                        focusIsTextEntry: true),
                       "text-entry focus keeps Return for the panel")
            try expect(!OverlayKeyPolicy.consumesReturn(isVisible: false, hasItems: true,
                                                        selectionUserDriven: true,
                                                        focusIsTextEntry: false),
                       "hidden overlay never consumes")
            try expect(!OverlayKeyPolicy.consumesReturn(isVisible: true, hasItems: false,
                                                        selectionUserDriven: true,
                                                        focusIsTextEntry: false),
                       "no candidates → pass through")
            try expect(!OverlayKeyPolicy.consumesMovement(isVisible: true, hasItems: false,
                                                          isInputActive: true),
                       "arrow keys pass through with no candidates")
            try expect(OverlayKeyPolicy.consumesMovement(isVisible: true, hasItems: true,
                                                         isInputActive: true),
                       "arrow keys move the selection when candidates exist")
        }

        suite.test("text keys pass through while the overlay is not in input mode") {
            // 浮层可见但键盘没交给浮层（用户没点输入区）：它只是被动 HUD，
            // 在别的 App / 存盘对话框里打字必须原样透传。
            try expect(!OverlayKeyPolicy.consumesText(isVisible: true, isInputActive: false),
                       "visible but idle overlay must not eat typing from the target app")
            try expect(!OverlayKeyPolicy.consumesText(isVisible: false, isInputActive: true),
                       "hidden overlay never consumes text")
            try expect(OverlayKeyPolicy.consumesText(isVisible: true, isInputActive: true),
                       "clicking into the input area hands the keyboard to the overlay")
            try expect(!OverlayKeyPolicy.consumesMovement(isVisible: true, hasItems: true,
                                                          isInputActive: false),
                       "arrow keys pass through until the overlay owns the keyboard")
        }

        suite.test("click semantics: single jumps; double selects then jumps") {
            try expectEqual(OverlayClickSemantics.intent(mode: .singleJump, clickCount: 1), .jump,
                            "single jump: first click jumps")
            // 双击的第二下也命中 jump，但会被 JumpClickCoalescer 合并成一次。
            try expectEqual(OverlayClickSemantics.intent(mode: .singleJump, clickCount: 2), .jump,
                            "single jump: double click still maps to jump, coalesced at runtime")
            try expectEqual(OverlayClickSemantics.intent(mode: .doubleJump, clickCount: 1), .select,
                            "double jump: single click only selects")
            try expectEqual(OverlayClickSemantics.intent(mode: .doubleJump, clickCount: 2), .jump,
                            "double jump: second click jumps")
            try expectEqual(OverlayClickSemantics.intent(mode: .off, clickCount: 2), .none,
                            "off: ignores clicks")
        }

        suite.test("double-click coalescer accepts only the first click in the window") {
            var coalescer = JumpClickCoalescer(window: 0.35)
            try expect(coalescer.accept(at: 100), "first click accepted")
            try expect(!coalescer.accept(at: 100.2), "second click of a double-click is ignored")
            try expect(!coalescer.accept(at: 100.34), "still inside the window")
            try expect(coalescer.accept(at: 100.36), "next click after the window jumps")
            coalescer.reset()
            try expect(coalescer.accept(at: 100.37), "reset allows a new click")
        }

        // MARK: AppKit 点击命中（非 key 窗口里 SwiftUI 手势不可用，改由行矩形命中）

        suite.test("row hit testing maps window points to row ids") {
            let rows = [OverlayRowRect(id: 1, rect: CGRect(x: 9, y: 60, width: 302, height: 40)),
                        OverlayRowRect(id: 2, rect: CGRect(x: 9, y: 103, width: 302, height: 40))]
            try expectEqual(OverlayRowHitTesting.hit(point: CGPoint(x: 80, y: 78), rows: rows), 1,
                            "center of the first row")
            try expectEqual(OverlayRowHitTesting.hit(point: CGPoint(x: 80, y: 118), rows: rows), 2,
                            "center of the second row")
            // 行间距 3pt：落在缝隙里仍然算最近的一行，避免差 1pt 点空。
            try expectEqual(OverlayRowHitTesting.hit(point: CGPoint(x: 80, y: 102.5), rows: rows), 2,
                            "gap belongs to the nearest row")
            try expectEqual(OverlayRowHitTesting.hit(point: CGPoint(x: 80, y: 20), rows: []), nil,
                            "header area has no row")
            try expectEqual(OverlayRowHitTesting.hit(point: CGPoint(x: 80, y: 200),
                                                     rows: [rows[1]]), nil,
                            "below the last row with empty rects list semantics")
        }

        suite.test("single-click mode: a double click yields exactly one jump") {
            var coalescer = JumpClickCoalescer(window: 0.35)
            var jumps = 0
            var selected = 0
            for clickCount in [1, 2] {
                switch OverlayClickSemantics.intent(mode: .singleJump, clickCount: clickCount) {
                case .jump:
                    if coalescer.accept(at: 100 + Double(clickCount - 1) * 0.08) { jumps += 1 }
                case .select:
                    selected += 1
                case .none:
                    break
                }
            }
            try expectEqual(jumps, 1, "double click must not jump twice")
            try expectEqual(selected, 0, "single-click mode never selects")
        }

        suite.test("double-click mode: first click selects, second click jumps") {
            var coalescer = JumpClickCoalescer(window: 0.35)
            var jumps = 0
            var selected = 0
            for clickCount in [1, 2] {
                switch OverlayClickSemantics.intent(mode: .doubleJump, clickCount: clickCount) {
                case .jump:
                    if coalescer.accept(at: 100 + Double(clickCount - 1) * 0.08) { jumps += 1 }
                case .select:
                    selected += 1
                case .none:
                    break
                }
            }
            try expectEqual(selected, 1, "first click only selects")
            try expectEqual(jumps, 1, "second click jumps once")
        }

        suite.test("same path is deduped and the strongest source wins") {
            let recent = suggestion(id: 1, path: "/tmp/x", favorite: false, appMemory: false)
            let app = suggestion(id: 2, path: "/tmp/x", favorite: false, appMemory: true)
            let pinned = suggestion(id: 3, path: "/tmp/x/", favorite: true, appMemory: true)
            let deduped = SuggestionRanking.deduped([recent, app, pinned])
            try expectEqual(deduped.count, 1, "one row per normalized path")
            try expectEqual(deduped.first?.id, 3, "favorite is the strongest source")
            try expectEqual(SuggestionRanking.source(for: deduped[0]),
                            .favorite, "badge shows PINNED, not APP/RECENT")
        }

        suite.test("frecency ties break by per-app relevance, then recency") {
            let older = FolderSuggestion(id: 1, path: "/tmp/older", displayName: "older",
                                         score: 0.5, visitCount: 2,
                                         lastVisited: Date(timeIntervalSince1970: 100),
                                         isFavorite: false, isAppMemory: true,
                                         isMissing: false, appVisitCount: 1)
            let newer = FolderSuggestion(id: 2, path: "/tmp/newer", displayName: "newer",
                                         score: 0.5, visitCount: 2,
                                         lastVisited: Date(timeIntervalSince1970: 200),
                                         isFavorite: false, isAppMemory: true,
                                         isMissing: false, appVisitCount: 4)
            let ranked = SuggestionRanking.ordered([older, newer])
            try expectEqual(ranked.map(\.id), [2, 1], "same frecency → higher app relevance first")
        }

        suite.test("THIS APP only contains items tied to the current app") {
            let items = [
                suggestion(id: 1, path: "/tmp/favorite", favorite: true, appMemory: true),
                suggestion(id: 2, path: "/tmp/app", favorite: false, appMemory: true),
                suggestion(id: 3, path: "/tmp/recent", favorite: false, appMemory: false),
            ]
            let sections = SuggestionGrouping.sections(items)
            try expectEqual(sections.favorites.map(\.id), [1], "favorites own the pinned item")
            try expectEqual(sections.app.map(\.id), [2], "app section excludes favorites")
            try expectEqual(sections.recent.map(\.id), [3], "recent excludes app/favorite sources")
        }

        suite.test("missing item keeps its ranking metadata and is still deduped") {
            let missing = suggestion(id: 7, path: "/tmp/gone", favorite: false, appMemory: true)
                .withMissing(true)
            try expect(missing.isMissing, "flagged")
            try expect(missing.isAppMemory, "source retained")
            let ranked = SuggestionRanking.ordered([missing])
            try expectEqual(ranked.first?.id, 7, "missing rows still visible for cleanup")
        }

        // MARK: 耗时

        suite.test("latency trace computes stage and total ms") {
            let trace = LatencyTrace(label: "test", start: 100)
            trace.mark("ax", at: 100.012)
            trace.mark("visible", at: 100.050)
            try expectEqual(trace.totalMs, 50, accuracy: 0.0001, "total")
            try expectEqual(trace.stages[0].ms, 12, accuracy: 0.0001, "ax stage")
            try expectEqual(trace.stages[1].ms, 38, accuracy: 0.0001, "visible stage")
            try expect(trace.summary.contains("total=50.0ms"), "summary total")
            try expect(trace.summary.contains("ax=12.0ms"), "summary stage")
        }

        suite.test("latency total stops at visible even if decision comes later") {
            let trace = LatencyTrace(label: "test", start: 200)
            trace.mark("visible", at: 200.040)
            trace.mark("decision", at: 200.090)
            try expectEqual(trace.totalMs, 40, accuracy: 0.0001, "total to visible")
            try expectEqual(trace.stages.last?.name, "decision", "last stage")
            try expectEqual(trace.stages.last?.ms ?? 0, 50, accuracy: 0.0001, "decision duration")
        }

        suite.test("latency percentiles use nearest rank") {
            try expectEqual(LatencyMetrics.percentile([10, 20, 30, 40], 50), 20, "p50")
            try expectEqual(LatencyMetrics.percentile([10, 20, 30, 40], 95), 40, "p95")
            try expectEqual(LatencyMetrics.percentile([5], 99), 5, "single")
            try expectEqual(LatencyMetrics.percentile([], 50), 0, "empty")
        }

        suite.test("latency metrics report p50 p95 max") {
            let metrics = LatencyMetrics()
            for value in [12.0, 20.0, 30.0, 40.0, 55.0] {
                metrics.record(totalMs: value, summary: "s")
            }
            let report = metrics.report()
            try expect(report.contains("samples=5"), "count: \(report)")
            try expect(report.contains("p50=30.0ms"), "p50: \(report)")
            try expect(report.contains("p95=55.0ms"), "p95: \(report)")
            try expect(report.contains("max=55.0ms"), "max: \(report)")
        }

        // MARK: 面板时间戳

        suite.test("panel info keeps appeared timestamps on frame update") {
            let info = PanelInfo(pid: 1, bundleID: "com.example", appName: "Ex", kind: .open,
                                 frame: CGRect(x: 10, y: 10, width: 100, height: 100),
                                 identifier: "open", title: "Open",
                                 appearedAt: 10, infoReadyAt: 10.02)
            let moved = info.withFrame(CGRect(x: 50, y: 50, width: 120, height: 120))
            try expectEqual(moved.appearedAt, 10, accuracy: 0.0001, "appearedAt")
            try expectEqual(moved.infoReadyAt, 10.02, accuracy: 0.0001, "infoReadyAt")
        }

        // MARK: 存在性缓存

        suite.test("directory existence is cached but still correct") {
            DirectoryExistenceCache.clear()
            try expect(DirectoryExistenceCache.isExistingDirectory("/Users"), "/Users exists")
            try expect(!DirectoryExistenceCache.isExistingDirectory("/definitely/not/here/gtf-xyz"), "missing")
        }

        suite.test("command option and shift navigation keys pass through to macOS dialogs") {
            try expectNil(OverlayKeyCommand.map(keyCode: 126, modifiers: [.command]), "Cmd+Up")
            try expectNil(OverlayKeyCommand.map(keyCode: 125, modifiers: [.command]), "Cmd+Down")
            try expectNil(OverlayKeyCommand.map(keyCode: 36, modifiers: [.command]), "Cmd+Return")
            try expectNil(OverlayKeyCommand.map(keyCode: 53, modifiers: [.command]), "Cmd+Esc")
            try expectNil(OverlayKeyCommand.map(keyCode: 48, modifiers: [.command]), "Cmd+Tab")
            try expectNil(OverlayKeyCommand.map(keyCode: 126, modifiers: [.option]), "Opt+Up")
            try expectNil(OverlayKeyCommand.map(keyCode: 126, modifiers: [.shift]), "Shift+Up")
            try expectNil(OverlayKeyCommand.map(keyCode: 18, modifiers: [.control, .command]), "Ctrl+Cmd+1")
        }

        suite.test("text target probe cache preserves yielded state inside throttle window") {
            var gate = TextTargetProbeGate(interval: 0.25)
            var probeCount = 0
            let first = gate.shouldYield(at: 10.0) {
                probeCount += 1
                return true
            }
            let second = gate.shouldYield(at: 10.1) {
                probeCount += 1
                return false
            }
            let third = gate.shouldYield(at: 10.3) {
                probeCount += 1
                return false
            }
            try expect(first, "first probe returns true")
            try expect(second, "within throttle window keeps cached true rather than eating keystroke")
            try expect(!third, "after throttle window refreshes from probe")
            try expectEqual(probeCount, 2, "probed twice across window")
        }
    }
}
