import Foundation
import GoToFinderKit

/// OV-9 键盘焦点链：Tab 在搜索框 → chips → 齿轮 → 省略号 → 展开面板行之间循环，
/// Shift+Tab 反向；激活键分派与放行边界都是纯逻辑，先在这里锁住语义。
enum OverlayFocusChainTests {
    static func register(_ suite: TestSuite) {
        suite.test("focus chain runs search, current chip, other chips, gear, overflow, rows") {
            let chain = OverlayFocusChain.elements(chipIDs: [10, 20, 30], hasGear: true,
                                                   hasOverflow: true, expansionRowCount: 2)
            try expectEqual(chain, [.searchField, .chip(10), .chip(20), .chip(30),
                                    .gear, .overflow, .expansionRow(0), .expansionRow(1)],
                            "固定顺序：搜索框 → 当前 chip → 其余 chip → 齿轮 → 省略号 → 展开行")
        }

        suite.test("focus chain skips absent surfaces but always keeps the search field") {
            try expectEqual(OverlayFocusChain.elements(chipIDs: [], hasGear: true,
                                                      hasOverflow: false, expansionRowCount: 0),
                            [.searchField, .gear],
                            "侧栏没有 chip/省略号/展开面板时只留搜索框与齿轮")
            try expectEqual(OverlayFocusChain.elements(chipIDs: [7], hasGear: false,
                                                      hasOverflow: false, expansionRowCount: 0),
                            [.searchField, .chip(7)],
                            "没有齿轮时不虚构焦点项")
            try expectEqual(OverlayFocusChain.elements(chipIDs: [], hasGear: true,
                                                      hasOverflow: false, expansionRowCount: 0).count, 2,
                            "空集合仍可循环")
        }

        suite.test("tab and shift-tab wrap around the whole chain") {
            let chain = OverlayFocusChain.elements(chipIDs: [10, 20, 30], hasGear: true,
                                                   hasOverflow: true, expansionRowCount: 2)
            try expectEqual(OverlayFocusChain.advance(from: nil, forward: true, in: chain),
                            .searchField, "第一次 Tab 落在搜索框")
            try expectEqual(OverlayFocusChain.advance(from: nil, forward: false, in: chain),
                            .expansionRow(1), "第一次 Shift+Tab 落在链尾")
            try expectEqual(OverlayFocusChain.advance(from: .gear, forward: true, in: chain),
                            .overflow, "齿轮之后是省略号")
            try expectEqual(OverlayFocusChain.advance(from: .gear, forward: false, in: chain),
                            .chip(30), "Shift+Tab 反向相邻")
            try expectEqual(OverlayFocusChain.advance(from: .expansionRow(1), forward: true, in: chain),
                            .searchField, "链尾回到搜索框")
            try expectEqual(OverlayFocusChain.advance(from: .searchField, forward: false, in: chain),
                            .expansionRow(1), "链首反向回到链尾")
            try expectEqual(OverlayFocusChain.advance(from: .chip(999), forward: true, in: chain),
                            .searchField, "焦点项已消失（查询变化）时回到链首，不卡死")
            try expectEqual(OverlayFocusChain.advance(from: .chip(999), forward: false, in: chain),
                            .expansionRow(1), "反向同样从链尾重新开始")
        }

        suite.test("activation dispatches by focused element, never the list selection") {
            try expectEqual(OverlayFocusActivation.action(for: .chip(10), command: .jump),
                            .jumpChip(10), "chip 上的 Return 跳该 chip")
            try expectEqual(OverlayFocusActivation.action(for: .gear, command: .jump),
                            .openSettings, "齿轮上的 Return 打开设置")
            try expectEqual(OverlayFocusActivation.action(for: .overflow, command: .jump),
                            .showOverflowMenu, "省略号上的 Return 弹菜单")
            try expectEqual(OverlayFocusActivation.action(for: .expansionRow(1), command: .jump),
                            .openRow(1), "展开行上的 Return 打开该行")
            try expectEqual(OverlayFocusActivation.action(for: .searchField, command: .jump),
                            .beginTextInput, "搜索框上的 Return 只进入输入态，跳转仍走既有语义")
        }

        suite.test("space activates the focused element and never becomes a leading space") {
            for command in [OverlayKeyCommand.preview, .text(" ")] {
                try expectEqual(OverlayFocusActivation.action(for: .chip(10), command: command),
                                .jumpChip(10), "空格在 chip 上触发跳转而不是插入空格")
                try expectEqual(OverlayFocusActivation.action(for: .gear, command: command),
                                .openSettings, "空格在齿轮上打开设置")
            }
            try expectNil(OverlayFocusActivation.action(for: .chip(10), command: .text("a")),
                          "字母键不是激活键，交给输入逻辑")
            try expectNil(OverlayFocusActivation.action(for: .chip(10), command: .moveUp),
                          "方向键不激活焦点，仍移动列表选中项")
        }

        suite.test("tab passes through when the overlay is hidden, read-only, or the user is typing") {
            try expect(OverlayFocusGate.consumesTab(isVisible: true, isTextInputActive: false,
                                                   isReadOnly: false, isKeyboardActive: true),
                       "可见且空闲时接管 Tab")
            try expect(!OverlayFocusGate.consumesTab(isVisible: false, isTextInputActive: false,
                                                    isReadOnly: false, isKeyboardActive: true),
                       "浮层不可见一律放行")
            try expect(!OverlayFocusGate.consumesTab(isVisible: true, isTextInputActive: true,
                                                    isReadOnly: false, isKeyboardActive: true),
                       "用户正在输入/面板搜索框有查询时必须放行，不能破坏输入即搜")
            try expect(!OverlayFocusGate.consumesTab(isVisible: true, isTextInputActive: false,
                                                    isReadOnly: true, isKeyboardActive: true),
                       "只读浮层不接管键盘")
            try expect(!OverlayFocusGate.consumesTab(isVisible: true, isTextInputActive: false,
                                                    isReadOnly: false, isKeyboardActive: false),
                       "未进入输入态时 Tab 必须透传给目标 App")
        }

        suite.test("tab key maps to the focus chain instead of group cycling") {
            try expectEqual(OverlayKeyCommand.map(keyCode: 48), .focusNext, "Tab")
            try expectEqual(OverlayKeyCommand.map(keyCode: 48, modifiers: [.shift]),
                            .focusNext, "Shift 由 tap 层翻译成 focusPrevious")
        }

        suite.test("focus ring is neutral, thicker than selection, and stronger with increase contrast") {
            try expectGreaterThanOrEqual(OverlayFocusRing.lineWidth, 1.5, "焦点环至少 1.5pt")
            let normal = OverlayFocusRing.strokeOpacity(increaseContrast: false)
            let contrast = OverlayFocusRing.strokeOpacity(increaseContrast: true)
            try expectGreaterThanOrEqual(normal,
                                         OverlayFocusRing.selectionBorderOpacity + 0.30,
                                         "焦点环必须比选中态 1pt/0.22 描边明显")
            try expect(normal <= 0.75, "非 key 窗口用中性灰，不能像强调色一样抢眼")
            try expectGreaterThanOrEqual(contrast, normal + 0.15, "增强对比度时焦点环加深")
        }

        suite.test("moreChips (+N) has a distinct focus element and action from overflow (ellipsis)") {
            let chain = OverlayFocusChain.elements(chipIDs: [10], hasGear: true,
                                                   hasOverflow: true, hasMoreChips: true,
                                                   expansionRowCount: 0)
            try expectEqual(chain, [.searchField, .chip(10), .moreChips, .gear, .overflow],
                            "+N 与省略号各自独立成环")
            try expectEqual(OverlayFocusActivation.action(for: .moreChips, command: .jump),
                            .showMoreChipsMenu, "+N 激活弹芯片溢出菜单")
            try expectEqual(OverlayFocusActivation.action(for: .overflow, command: .jump),
                            .showOverflowMenu, "省略号激活弹主菜单")
        }

        suite.test("list movement is suppressed while focus rests on chrome buttons or chips") {
            try expect(OverlayFocusChain.allowsListMovement(focusedElement: nil), "unfocused allows movement")
            try expect(OverlayFocusChain.allowsListMovement(focusedElement: .searchField), "search allows movement")
            try expect(OverlayFocusChain.allowsListMovement(focusedElement: .expansionRow(0)), "row allows movement")
            try expect(!OverlayFocusChain.allowsListMovement(focusedElement: .chip(1)), "chip suppresses list arrows")
            try expect(!OverlayFocusChain.allowsListMovement(focusedElement: .gear), "gear suppresses list arrows")
            try expect(!OverlayFocusChain.allowsListMovement(focusedElement: .moreChips), "moreChips suppresses list arrows")
            try expect(!OverlayFocusChain.allowsListMovement(focusedElement: .overflow), "overflow suppresses list arrows")
        }
    }
}
