import Foundation
import GoToFinderKit

private final class FakeAXBridge: DialogAXBridge {
    var isTrusted = true
    var baseline: AXFieldSnapshot?
    let fieldToken = NSObject()
    var fieldAppearsAtPoll = 1
    var valueReadyAtPoll = 1
    var valueSettable = true
    var role = "AXTextField"
    var identifier: String? = "PathTextField"
    var title: String? = "Go to Folder"
    var currentValue: String? = ""
    /// 表单里文本框是否真的持有 AXFocused；nil 表示读不到。
    var focusedState: Bool? = true
    var setValueResult: Int32 = 0
    var appliesSetValue = true
    var focusResult: Int32 = 0
    var confirmResult: Int32?
    var setValueCalls: [(value: String, token: AnyObject)] = []
    var focusCalls = 0
    var confirmCalls = 0
    private var baselineDelivered = false
    private var polls = 0

    var pollCount: Int { polls }

    func focusedField() -> AXFieldSnapshot? {
        if !baselineDelivered {
            baselineDelivered = true
            return baseline
        }
        polls += 1
        guard polls >= fieldAppearsAtPoll else { return nil }
        let ready = polls >= valueReadyAtPoll
        return AXFieldSnapshot(token: fieldToken, role: role, subrole: nil, identifier: identifier,
                               title: title, value: ready ? currentValue : nil,
                               valueSettable: valueSettable, focused: focusedState)
    }

    func readValue(_ token: AnyObject) -> String? { currentValue }

    func setValue(_ value: String, token: AnyObject) -> Int32 {
        setValueCalls.append((value, token))
        if setValueResult == 0 && appliesSetValue { currentValue = value }
        return setValueResult
    }

    func focus(_ token: AnyObject) -> Int32 {
        focusCalls += 1
        return focusResult
    }

    func confirm(_ token: AnyObject) -> Int32? {
        confirmCalls += 1
        return confirmResult
    }

    func snapshotOfField() -> AXFieldSnapshot {
        AXFieldSnapshot(token: fieldToken, role: role, subrole: nil, identifier: identifier,
                        title: title, value: currentValue, valueSettable: valueSettable,
                        focused: focusedState)
    }
}

private final class WaitRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [TimeInterval] = []

    func record(_ interval: TimeInterval) {
        lock.lock()
        storage.append(interval)
        lock.unlock()
    }

    var intervals: [TimeInterval] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

private final class FakePoster: JumpEventPoster {
    var isTrusted = true
    var modifiersHeld = false
    var typeUnicodeResult = true
    var commandShiftGResult = true
    var returnResult = true
    var onTypeUnicode: ((String) -> Void)?
    var onCommandShiftG: (() -> Void)?
    var calls: [String] = []
    var typed: [String] = []

    func pressCommandShiftG() -> Bool {
        calls.append("commandShiftG")
        onCommandShiftG?()
        return commandShiftGResult
    }

    func pressEsc() -> Bool {
        calls.append("esc")
        return true
    }

    func pressReturn() -> Bool {
        calls.append("return")
        return returnResult
    }

    func pressSelectAll() -> Bool {
        calls.append("selectAll")
        return true
    }

    func typeUnicode(_ text: String) -> Bool {
        calls.append("typeUnicode")
        guard typeUnicodeResult else { return false }
        typed.append(text)
        onTypeUnicode?(text)
        return true
    }
}

enum DialogJumperTests {
    private static func makePanel(pid: pid_t = 4242) -> PanelInfo {
        PanelInfo(pid: pid, bundleID: "com.example.testapp", appName: "TestApp",
                  kind: .open, frame: CGRect(x: 100, y: 100, width: 600, height: 400),
                  identifier: "open-panel", title: "Open")
    }

    private static func makeJumper(_ ax: FakeAXBridge, _ poster: FakePoster,
                                   frontmost: pid_t? = 4242,
                                   panelDirectory: ((PanelInfo) -> String?)? = nil,
                                   panelDirectoryLabel: ((PanelInfo) -> String?)? = nil,
                                   formPresent: ((PanelInfo) -> Bool)? = nil,
                                   secureInput: Bool = false,
                                   settings: AppSettings = AppSettings(),
                                   wait: @escaping @Sendable (TimeInterval) async -> Void = { _ in },
                                   shouldAbort: @escaping @Sendable () -> Bool = { false },
                                   trace: ((String) -> Void)? = nil) -> DialogJumper {
        DialogJumper(ax: ax, events: poster, frontmostPID: { frontmost },
                     panelDirectory: panelDirectory ?? { _ in ax.currentValue },
                     panelDirectoryLabel: panelDirectoryLabel ?? { _ in nil },
                     formPresent: formPresent ?? { _ in false },
                     secureInputActive: { secureInput },
                     shouldAbort: shouldAbort,
                     wait: wait, settings: settings, trace: trace)
    }

    static func register(_ suite: TestSuite) {
        suite.test("secure input blocks every synthesized key") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            let result = await makeJumper(ax, poster, secureInput: true)
                .jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .failure(.secureInput) = result else {
                throw failure("expected secureInput, got \(result)")
            }
            try expect(poster.calls.isEmpty, "no key events, got \(poster.calls)")
            try expect(ax.setValueCalls.isEmpty, "no AX write")
            try expectEqual(ax.focusCalls, 0, "no focus")
        }
        suite.test("stale request posts no keys at all") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            let result = await makeJumper(ax, poster, shouldAbort: { true })
                .jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .failure(.cancelled) = result else {
                throw failure("expected cancelled, got \(result)")
            }
            try expect(poster.calls.isEmpty, "no keys for a stale request, got \(poster.calls)")
            try expect(ax.setValueCalls.isEmpty, "no AX write for a stale request")
        }

        suite.test("request superseded after the form appears never presses Return") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            var stale = false
            var lines: [String] = []
            poster.onCommandShiftG = { stale = true }
            let result = await makeJumper(ax, poster, shouldAbort: { stale },
                                          trace: { lines.append($0) })
                .jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .failure(.cancelled) = result else {
                throw failure("expected cancelled, got \(result)")
            }
            try expect(!poster.calls.contains("return"),
                       "superseded request must not confirm navigation: \(poster.calls)")
            try expect(lines.contains { $0.contains("superseded") },
                       "abort must be logged: \(lines)")
        }

        suite.test("request superseded while typing never presses Return") {
            let ax = FakeAXBridge()
            ax.setValueResult = -25208
            ax.appliesSetValue = false
            let poster = FakePoster()
            var stale = false
            poster.onTypeUnicode = { value in
                ax.currentValue = value
                stale = true
            }
            let result = await makeJumper(ax, poster, shouldAbort: { stale })
                .jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .failure(.cancelled) = result else {
                throw failure("expected cancelled, got \(result)")
            }
            try expect(!poster.calls.contains("return"),
                       "no confirmation after supersession: \(poster.calls)")
        }

        suite.test("happy path writes value, verifies readback, presses return") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            let result = await makeJumper(ax, poster).jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .success = result else {
                throw failure("expected success, got \(result)")
            }
            try expectEqual(poster.calls, ["commandShiftG", "return"])
            try expect(poster.typed.isEmpty, "no unicode fallback")
            try expectEqual(ax.setValueCalls.count, 1, "one AX write")
            try expectEqual(ax.currentValue, "/Users/Shared/Target", "value applied")
        }

        suite.test("focused path field is handled after one rapid observation") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            let waits = WaitRecorder()
            let settings = AppSettings()
            let previousAddressBarSetting = settings.jumpShowsAddressBar
            defer { settings.jumpShowsAddressBar = previousAddressBarSetting }
            settings.jumpShowsAddressBar = false
            let result = await makeJumper(ax, poster, settings: settings,
                                          wait: { waits.record($0) })
                .jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .success = result else {
                throw failure("expected success, got \(result)")
            }
            try expectEqual(ax.pollCount, 1, "a focused PathTextField needs one AX sample")
            try expect(waits.intervals.first.map { $0 <= 0.03 } == true,
                       "first form poll should wait at most 30ms, got \(waits.intervals)")
            try expect(waits.intervals.contains(0.02),
                       "verified value should use the 20ms commit delay: \(waits.intervals)")
            try expectEqual(poster.calls, ["commandShiftG", "return"])
        }

        suite.test("explicitly showing the address bar keeps stable polling and normal delay") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            let waits = WaitRecorder()
            let settings = AppSettings()
            let previousAddressBarSetting = settings.jumpShowsAddressBar
            defer { settings.jumpShowsAddressBar = previousAddressBarSetting }
            settings.jumpShowsAddressBar = true
            let result = await makeJumper(ax, poster, settings: settings,
                                          wait: { waits.record($0) })
                .jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .success = result else {
                throw failure("expected success, got \(result)")
            }
            try expectEqual(ax.pollCount, 2, "explicit address bar setting keeps stable-field check")
            try expect(waits.intervals.first == 0.075,
                       "explicit address bar setting should use normal polling: \(waits.intervals)")
            try expect(waits.intervals.contains(0.04),
                       "explicit address bar setting should keep normal commit delay: \(waits.intervals)")
        }

        suite.test("waits for field to become ready instead of fixed sleep") {
            let ax = FakeAXBridge()
            ax.valueReadyAtPoll = 4   // 前几次轮询 AXValue 不可读
            let poster = FakePoster()
            let result = await makeJumper(ax, poster).jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .success = result else {
                throw failure("expected success after waiting, got \(result)")
            }
            try expectEqual(ax.setValueCalls.count, 1, "written after ready")
        }

        suite.test("fails with detail when field value is never readable") {
            let ax = FakeAXBridge()
            ax.valueReadyAtPoll = 999
            let poster = FakePoster()
            let result = await makeJumper(ax, poster).jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .failure(.goToFolderFormNotFound(let field)) = result else {
                throw failure("expected goToFolderFormNotFound, got \(result)")
            }
            try expect(field.contains("PathTextField"), "detail should describe last focused field: \(field)")
            try expect(ax.setValueCalls.isEmpty, "must not write to an unready field")
            try expectEqual(poster.calls, ["commandShiftG"], "no return pressed")
        }

        suite.test("every AXError code falls back to unicode typing on a focused field") {
            for code in [Int32(-25205), -25204, -25208, -25212, -25211, -25202, -25201] {
                let ax = FakeAXBridge()
                ax.setValueResult = code
                let poster = FakePoster()
                poster.onTypeUnicode = { ax.currentValue = $0 }
                let result = await makeJumper(ax, poster).jump(to: "/Users/Shared/Target", panel: makePanel())
                guard case .success = result else {
                    throw failure("code \(code): expected fallback success, got \(result)")
                }
                try expectEqual(poster.calls, ["commandShiftG", "selectAll", "typeUnicode", "return"],
                                "event order for code \(code)")
                try expectEqual(ax.focusCalls, 1, "field focused before typing for code \(code)")
                try expectEqual(ax.currentValue, "/Users/Shared/Target", "value typed for code \(code)")
            }
        }

        suite.test("AX reports success but value unchanged -> verifies then falls back") {
            let ax = FakeAXBridge()
            ax.appliesSetValue = false
            let poster = FakePoster()
            poster.onTypeUnicode = { ax.currentValue = $0 }
            let result = await makeJumper(ax, poster).jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .success = result else {
                throw failure("expected fallback success, got \(result)")
            }
            try expectEqual(ax.setValueCalls.count, 1, "AX write attempted once")
            try expectEqual(poster.typed, ["/Users/Shared/Target"], "typed fallback")
            try expectEqual(poster.calls, ["commandShiftG", "selectAll", "typeUnicode", "return"])
        }

        suite.test("logs full target and readback when AX claims success but value differs") {
            var lines: [String] = []
            let ax = FakeAXBridge()
            ax.appliesSetValue = false
            let poster = FakePoster()
            poster.onTypeUnicode = { ax.currentValue = $0 }
            let result = await makeJumper(ax, poster, trace: { lines.append($0) })
                .jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .success = result else {
                throw failure("expected fallback success, got \(result)")
            }
            let writeLine = lines.first { $0.contains("compareAXWrite") }
            try expectNotNil(writeLine, "must log the AX equality check")
            try expect(writeLine?.contains("target=\"/Users/Shared/Target\"") == true,
                       "full target, no truncation: \(writeLine ?? "-")")
            try expect(writeLine?.contains("readback=\"\"") == true, "actual readback: \(writeLine ?? "-")")
            try expect(writeLine?.contains("equal=false") == true, "mismatch must be explicit")
            let typedLine = lines.first { $0.contains("compareTypedValue") }
            try expect(typedLine?.contains("equal=true") == true, "typed fallback verified: \(typedLine ?? "-")")
        }

        suite.test("panelDir matches but form never closes is a failure, not false success") {
            var lines: [String] = []
            let ax = FakeAXBridge()
            let poster = FakePoster()
            let jumper = makeJumper(ax, poster,
                                    panelDirectory: { _ in "/Users/Shared/Target" },
                                    formPresent: { _ in true },
                                    trace: { lines.append($0) })
            let result = await jumper.jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .failure(.jumpNotConfirmed(let detail)) = result else {
                throw failure("expected jumpNotConfirmed, got \(result)")
            }
            try expect(detail.contains("表单仍在"), "detail must say the form survived: \(detail)")
            try expectEqual(poster.calls, ["commandShiftG", "return", "return"],
                            "one initial Return plus one termination attempt")
            let compare = lines.first { $0.contains("compare target=") }
            try expect(compare?.contains("target=\"/Users/Shared/Target\"") == true,
                       "comparison must print both values verbatim: \(compare ?? "-")")
            try expect(lines.last?.contains("jump not confirmed") == true, "no success line")
        }

        suite.test("save panel with only a matching where label is unverified, not success") {
            var lines: [String] = []
            let ax = FakeAXBridge()
            let poster = FakePoster()
            let savePanel = PanelInfo(pid: 4242, bundleID: "com.example.testapp", appName: "TestApp",
                                      kind: .save,
                                      frame: CGRect(x: 100, y: 100, width: 430, height: 197),
                                      identifier: "save-panel", title: "")
            let jumper = makeJumper(ax, poster,
                                    panelDirectory: { _ in nil },
                                    panelDirectoryLabel: { _ in "Projects" },
                                    formPresent: { _ in false },
                                    trace: { lines.append($0) })
            // 位置显示名只是目录的最后一段：同名不能证明同目录，必须判未验证。
            let result = await jumper.jump(to: "/B/Projects", panel: savePanel)
            guard case .failure(.jumpNotConfirmed(let detail)) = result else {
                throw failure("label-only save panel must not pass, got \(result)")
            }
            try expect(detail.contains("saveWhere=\"Projects\""),
                       "detail must still carry the where label for diagnosis: \(detail)")
            try expect(!lines.contains { $0.contains("jump confirmed") },
                       "must not log a confirmation: \(lines.filter { $0.contains("confirmed") })")
        }

        suite.test("same folder name in another directory never passes the red line") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            // Save 面板能读到目录但目录不对，位置显示名恰好与目标同名：旧的 label 通道会误报成功。
            let savePanel = PanelInfo(pid: 4242, bundleID: "com.example.testapp", appName: "TestApp",
                                      kind: .save,
                                      frame: CGRect(x: 100, y: 100, width: 430, height: 197),
                                      identifier: "save-panel", title: "")
            let result = await makeJumper(ax, poster,
                                          panelDirectory: { _ in "/A/Projects" },
                                          panelDirectoryLabel: { _ in "Projects" },
                                          formPresent: { _ in false })
                .jump(to: "/B/Projects", panel: savePanel)
            guard case .failure(.jumpNotConfirmed(let detail)) = result else {
                throw failure("same basename in a different directory must fail, got \(result)")
            }
            try expect(detail.contains("/A/Projects"),
                       "detail must show the real panel directory: \(detail)")
        }

        suite.test("save panel label mismatch is a failure") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            let savePanel = PanelInfo(pid: 4242, bundleID: "com.example.testapp", appName: "TestApp",
                                      kind: .save,
                                      frame: CGRect(x: 100, y: 100, width: 430, height: 197),
                                      identifier: "save-panel", title: "")
            let result = await makeJumper(ax, poster,
                                          panelDirectory: { _ in nil },
                                          panelDirectoryLabel: { _ in "A" })
                .jump(to: "/Users/demo/gtf-verify/B", panel: savePanel)
            guard case .failure(.jumpNotConfirmed(let detail)) = result else {
                throw failure("expected failure on label mismatch, got \(result)")
            }
            try expect(detail.contains("saveWhere=\"A\""), "detail must show where label: \(detail)")
        }


        suite.test("skips AX write when field's AXValue is not settable") {
            let ax = FakeAXBridge()
            ax.valueSettable = false
            let poster = FakePoster()
            poster.onTypeUnicode = { ax.currentValue = $0 }
            let result = await makeJumper(ax, poster).jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .success = result else {
                throw failure("expected typing success, got \(result)")
            }
            try expect(ax.setValueCalls.isEmpty, "no AX write on non-settable field")
            try expectEqual(poster.typed, ["/Users/Shared/Target"])
        }

        suite.test("fallback event failure surfaces AX code in diagnostics") {
            let ax = FakeAXBridge()
            ax.setValueResult = -25204
            ax.appliesSetValue = false
            let poster = FakePoster()
            poster.typeUnicodeResult = false
            let result = await makeJumper(ax, poster).jump(to: "/tmp", panel: makePanel())
            guard case .failure(.fallbackTypingFailed(let detail)) = result else {
                throw failure("expected fallbackTypingFailed, got \(result)")
            }
            try expect(detail.contains("-25204"), "must carry original AX error code: \(detail)")
            try expect(detail.contains("kAXErrorCannotComplete"), "must carry AX error name: \(detail)")
            try expect(poster.calls.contains("return") == false, "must not press return after failed fallback")
        }

        suite.test("typed value that does not read back is a failure, not silent success") {
            let ax = FakeAXBridge()
            ax.setValueResult = -25208
            ax.appliesSetValue = false
            let poster = FakePoster()   // 不应用键入值，模拟面板吞掉输入
            let result = await makeJumper(ax, poster).jump(to: "/tmp", panel: makePanel())
            guard case .failure(.fallbackTypingFailed(let detail)) = result else {
                throw failure("expected fallbackTypingFailed, got \(result)")
            }
            try expect(detail.contains("回读不一致"), "detail should report readback mismatch: \(detail)")
            try expect(detail.contains("-25208"), "detail should carry AX code: \(detail)")
        }

        suite.test("does not write when focus never leaves the pre-shortcut field") {
            let ax = FakeAXBridge()
            ax.currentValue = "/Users/Shared"
            ax.baseline = ax.snapshotOfField()
            let poster = FakePoster()
            let result = await makeJumper(ax, poster).jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .failure(.goToFolderFormNotFound) = result else {
                throw failure("expected goToFolderFormNotFound, got \(result)")
            }
            try expect(ax.setValueCalls.isEmpty, "must not overwrite the panel's existing field")
        }

        suite.test("fails when shortcut cannot be posted") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            poster.commandShiftGResult = false
            let result = await makeJumper(ax, poster).jump(to: "/tmp", panel: makePanel())
            guard case .failure(.shortcutPostFailed) = result else {
                throw failure("expected shortcutPostFailed, got \(result)")
            }
        }

        suite.test("fails when panel is not frontmost") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            let result = await makeJumper(ax, poster, frontmost: 9999)
                .jump(to: "/tmp", panel: makePanel())
            guard case .failure(.panelGone) = result else {
                throw failure("expected panelGone, got \(result)")
            }
            try expect(poster.calls.isEmpty, "no events posted")
        }

        suite.test("fails without accessibility permission") {
            let ax = FakeAXBridge()
            ax.isTrusted = false
            let poster = FakePoster()
            let result = await makeJumper(ax, poster).jump(to: "/tmp", panel: makePanel())
            guard case .failure(.accessibilityNotTrusted) = result else {
                throw failure("expected accessibilityNotTrusted, got \(result)")
            }
        }

        suite.test("waits for modifier release then continues") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            poster.modifiersHeld = true
            // 注入的 wait 是 no-op，修饰键一直“按住”；引擎最多尝试 18 次后继续。
            let result = await makeJumper(ax, poster).jump(to: "/tmp", panel: makePanel())
            guard case .success = result else {
                throw failure("expected success after giving up waiting, got \(result)")
            }
        }

        // MARK: 以“面板真实目录”为准的判定

        suite.test("field without AXFocused gets focused before the value is written") {
            let ax = FakeAXBridge()
            ax.focusedState = false
            let poster = FakePoster()
            let result = await makeJumper(ax, poster).jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .success = result else {
                throw failure("expected success, got \(result)")
            }
            try expectEqual(ax.focusCalls, 1, "must set AXFocused when the form field is not focused")
            try expectEqual(ax.pollCount, 2, "unfocused field must remain stable across two AX samples")
            try expectEqual(ax.currentValue, "/Users/Shared/Target", "value written after focusing")
        }

        suite.test("fails when Return was posted but panel directory never changed") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            // 写入与回读都成功，但面板目录始终没变（用户截图里的假成功场景）。
            let result = await makeJumper(ax, poster,
                                          panelDirectory: { _ in "/Users/Shared" },
                                          formPresent: { _ in true })
                .jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .failure(.jumpNotConfirmed(let detail)) = result else {
                throw failure("expected jumpNotConfirmed, got \(result)")
            }
            try expect(detail.contains("期望=\"/Users/Shared/Target\""), "detail must carry expected path: \(detail)")
            try expect(detail.contains("form=true"), "detail must report lingering form: \(detail)")
            try expect(poster.calls.contains("return"), "Return must still have been posted")
        }

        suite.test("succeeds only after panel directory changes (poll detects the transition)") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            var reads = 0
            let result = await makeJumper(ax, poster, panelDirectory: { _ in
                reads += 1
                return reads <= 2 ? "/Users/Shared" : "/Users/Shared/Target"
            }, formPresent: { _ in false })
                .jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .success = result else {
                throw failure("expected success once panelDir matches, got \(result)")
            }
            try expect(reads >= 3, "must poll until the directory actually changes: reads=\(reads)")
        }

        // MARK: 回车后只做判定需要的 AX 读取（每次读取都会推迟“已跳转”提示）

        suite.test("confirmed jump reads the panel directory and form once") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            var directoryReads = 0
            var formChecks = 0
            let result = await makeJumper(ax, poster, panelDirectory: { _ in
                directoryReads += 1
                return "/Users/Shared/Target"
            }, formPresent: { _ in
                formChecks += 1
                return false
            })
                .jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .success = result else {
                throw failure("expected success, got \(result)")
            }
            try expectEqual(directoryReads, 1, "panel directory reads")
            try expectEqual(formChecks, 1, "form checks")
        }

        suite.test("confirmed jump never reads the save panel where label") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            var labelReads = 0
            let result = await makeJumper(ax, poster, panelDirectoryLabel: { _ in
                labelReads += 1
                return "Target"
            })
                .jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .success = result else {
                throw failure("expected success, got \(result)")
            }
            try expectEqual(labelReads, 0, "where label reads")
        }

        suite.test("lingering form costs one extra directory read after terminating") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            var directoryReads = 0
            var formChecks = 0
            let result = await makeJumper(ax, poster, panelDirectory: { _ in
                directoryReads += 1
                return "/Users/Shared/Target"
            }, formPresent: { _ in
                formChecks += 1
                return formChecks <= 1
            })
                .jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .success = result else {
                throw failure("expected success, got \(result)")
            }
            try expectEqual(directoryReads, 2, "panel directory reads")
        }

        suite.test("failed jump reads the where label once for the diagnostic detail") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            var labelReads = 0
            let result = await makeJumper(ax, poster,
                                          panelDirectory: { _ in "/Users/Shared" },
                                          panelDirectoryLabel: { _ in
                labelReads += 1
                return "Shared"
            })
                .jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .failure(.jumpNotConfirmed(let detail)) = result else {
                throw failure("expected jumpNotConfirmed, got \(result)")
            }
            try expect(detail.contains("saveWhere=\"Shared\""), "detail keeps the label: \(detail)")
            try expectEqual(labelReads, 1, "where label reads")
        }

        suite.test("success carries the directory read back from the panel") {
            let ax = FakeAXBridge()
            let poster = FakePoster()
            // 回读值带尾斜杠：证明带回的是面板读数，不是把目标原样抄回来。
            let result = await makeJumper(ax, poster,
                                          panelDirectory: { _ in "/Users/Shared/Target/" })
                .jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .success(let directory) = result else {
                throw failure("expected success, got \(result)")
            }
            try expectEqual(directory, "/Users/Shared/Target/", "verified directory")
        }

        suite.test("navigated but form remains: send a terminate Return, then AXConfirm") {
            let ax = FakeAXBridge()
            ax.confirmResult = 0
            let poster = FakePoster()
            var formChecks = 0
            let result = await makeJumper(ax, poster,
                                          panelDirectory: { _ in "/Users/Shared/Target" },
                                          formPresent: { _ in
                formChecks += 1
                return formChecks <= 2    // 导航已成功，但表单前两次检查都还在
            })
                .jump(to: "/Users/Shared/Target", panel: makePanel())
            guard case .success = result else {
                throw failure("expected success after terminating the sheet, got \(result)")
            }
            let returns = poster.calls.filter { $0 == "return" }.count
            try expect(returns == 2, "expected initial Return + terminate Return, got \(poster.calls)")
            try expect(ax.confirmCalls == 1, "AXConfirm should be attempted when the sheet lingers")
        }
    }
}
