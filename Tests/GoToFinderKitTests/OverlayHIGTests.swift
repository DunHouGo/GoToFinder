import Foundation
import GoToFinderKit

/// HIG 字号等级：正文 13pt、辅助 11pt，任何角色都不得低于 11pt。
enum OverlayTypographyTests {
    static func register(_ suite: TestSuite) {
        suite.test("body is 13pt and secondary is 11pt") {
            try expectEqual(OverlayTypography.size(for: .body), 13, accuracy: 0.001, "正文")
            try expectEqual(OverlayTypography.size(for: .secondary), 11, accuracy: 0.001, "辅助")
        }

        suite.test("no role goes below the readable minimum") {
            for role in OverlayTextRole.allCases {
                try expectGreaterThanOrEqual(OverlayTypography.size(for: role),
                                             OverlayTypography.minimumSize,
                                             "\(role) 不得小于最小可读字号")
            }
        }

        suite.test("hardcoded sizes are lifted to the floor") {
            try expectEqual(OverlayTypography.readableSize(8), 11, accuracy: 0.001, "8pt 徽章")
            try expectEqual(OverlayTypography.readableSize(9.5), 11, accuracy: 0.001, "9.5pt 提示")
            try expectEqual(OverlayTypography.readableSize(13), 13, accuracy: 0.001, "已经够大")
        }
    }
}

/// 点击目标：macOS 默认 28pt，项目要求所有可点击控件 ≥ 28pt。
enum OverlayMetricsTests {
    static func register(_ suite: TestSuite) {
        suite.test("minimum hit target is 28pt") {
            try expectEqual(OverlayMetrics.minimumHitTarget, 28, accuracy: 0.001)
        }

        suite.test("every control kind reaches 28pt in both axes") {
            for kind in OverlayControlKind.allCases {
                let size = OverlayMetrics.hitSize(for: kind)
                try expectGreaterThanOrEqual(size.height, 28, "\(kind) 高度")
                try expectGreaterThanOrEqual(size.width, 28, "\(kind) 宽度")
            }
        }

        suite.test("rows and chips stay above the target") {
            try expectGreaterThanOrEqual(OverlayChipStyle.minHitHeight, 28, "chip 最小高度")
            try expectGreaterThanOrEqual(BarOverlayVisualStyle.rowHeight, 28, "行高")
        }

        suite.test("undo link actually uses the defined 28pt hit target") {
            // 撤销链接是纯文本，视觉高度只有约 17pt；AppKit 点击命中必须补到 28pt。
            try expectEqual(OverlayUndoLink.minimumHitHeight, 28, accuracy: 0.001)
            try expectEqual(OverlayUndoLink.minimumHitWidth, 28, accuracy: 0.001)
            try expectEqual(OverlayUndoLink.hitHeight(textHeight: 13), 28, accuracy: 0.001,
                            "13pt 文本也要撑到 28pt")
            try expectEqual(OverlayUndoLink.hitHeight(textHeight: 32), 32, accuracy: 0.001,
                            "更大的文本不被压缩")
        }
    }
}

/// 非 key 窗口不能看起来像 key window：选择态不得用强调色。
enum OverlayWindowChromeTests {
    static func register(_ suite: TestSuite) {
        suite.test("inactive window uses neutral selection") {
            let tokens = OverlayWindowChrome.tokens(isKey: false, increaseContrast: false)
            try expectEqual(tokens.usesAccentForSelection, false, "非激活窗口不用强调色")
        }

        suite.test("key window may use accent selection") {
            let tokens = OverlayWindowChrome.tokens(isKey: true, increaseContrast: false)
            try expectEqual(tokens.usesAccentForSelection, true)
        }

        suite.test("selected fill is at least twice the hover fill") {
            let tokens = OverlayWindowChrome.tokens(isKey: false, increaseContrast: false)
            try expectGreaterThanOrEqual(tokens.selectionFillOpacity,
                                         tokens.hoverFillOpacity * 2, "选中与 hover 需可区分")
        }

        suite.test("sidebar rows take text from surface tokens instead of a flat 0.55") {
            let normal = OverlaySurfaceStyle.tokens(tone: .dark, increaseContrast: false)
            let strong = OverlaySurfaceStyle.tokens(tone: .dark, increaseContrast: true)
            let row = OverlaySidebarRowStyle.tokens(surface: normal, isMissing: false, isSelected: false)
            try expectEqual(row.nameOpacity, normal.primaryTextOpacity, accuracy: 0.001)
            try expectEqual(row.pathOpacity, normal.secondaryTextOpacity, accuracy: 0.001)
            try expectEqual(row.trailingOpacity, normal.tertiaryTextOpacity, accuracy: 0.001)
            try expectEqual(row.rowOpacity, 1, accuracy: 0.001, "不再对整行乘 0.55")

            let missing = OverlaySidebarRowStyle.tokens(surface: normal, isMissing: true, isSelected: false)
            try expectEqual(missing.nameOpacity, normal.secondaryTextOpacity, accuracy: 0.001)
            try expectEqual(missing.pathOpacity, normal.tertiaryTextOpacity, accuracy: 0.001)
            try expectEqual(missing.rowOpacity, 1, accuracy: 0.001, "缺失行也不整体变淡")

            let strongRow = OverlaySidebarRowStyle.tokens(surface: strong, isMissing: false, isSelected: false)
            try expectGreaterThan(strongRow.pathOpacity, row.pathOpacity,
                                  "增强对比度必须提亮次要文字")

            let selected = OverlaySidebarRowStyle.tokens(surface: normal, isMissing: false, isSelected: true)
            try expect(selected.announcesSelection, "侧栏行选中态要带 isSelected trait")
            try expect(!row.announcesSelection, "未选中不声明选中")
        }

        suite.test("increase contrast lifts secondary text and borders") {
            let normal = OverlayWindowChrome.tokens(isKey: false, increaseContrast: false)
            let strong = OverlayWindowChrome.tokens(isKey: false, increaseContrast: true)
            let normalText = OverlaySurfaceStyle.tokens(tone: .dark, increaseContrast: false)
            let strongText = OverlaySurfaceStyle.tokens(tone: .dark, increaseContrast: true)
            try expectGreaterThanOrEqual(strongText.secondaryTextOpacity, 0.75, "次要文字")
            try expectGreaterThanOrEqual(strongText.tertiaryTextOpacity, 0.60, "三级文字")
            try expectGreaterThan(strongText.secondaryTextOpacity,
                                  normalText.secondaryTextOpacity, "增强对比度必须真的更亮")
            try expectGreaterThan(strong.surfaceBorderOpacity, normal.surfaceBorderOpacity, "描边")
            try expectGreaterThan(strong.dividerOpacity, normal.dividerOpacity, "分隔线")
        }
    }
}

/// 浅色/深色外观的表面 token：同一套 token 在两套外观下都要有可读的文字。
enum OverlaySurfaceStyleTests {
    static func register(_ suite: TestSuite) {
        suite.test("dark tone keeps light ink") {
            let tokens = OverlaySurfaceStyle.tokens(tone: .dark, increaseContrast: false)
            try expectEqual(tokens.ink, .light)
            try expectGreaterThan(tokens.scrimBlack, tokens.fillWhite, "深色底比高光重")
        }

        suite.test("light tone flips ink to dark") {
            let tokens = OverlaySurfaceStyle.tokens(tone: .light, increaseContrast: false)
            try expectEqual(tokens.ink, .dark)
            try expectGreaterThan(tokens.fillWhite, tokens.scrimBlack, "浅色底以白为主")
        }

        suite.test("both tones clear the text contrast floor") {
            for tone in OverlaySurfaceTone.allCases {
                let tokens = OverlaySurfaceStyle.tokens(tone: tone, increaseContrast: false)
                // 用合成后的等效亮度判定，而不是文字自身的透明度：浅色外观下
                // 深色文字 + 浅色底要靠 composite 之后的值才能算对比度。
                let ratio = HIGContrast.ratio(foreground: tokens.primaryTextLuminance,
                                              background: tokens.backgroundLuminance)
                try expectGreaterThanOrEqual(ratio, 4.5, "\(tone) 正文对比度")
            }
        }
    }
}

enum HIGContrastTests {
    static func register(_ suite: TestSuite) {
        suite.test("black on white is 21:1") {
            try expectEqual(HIGContrast.ratio(foreground: 0, background: 1), 21, accuracy: 0.01)
        }

        suite.test("same luminance is 1:1") {
            try expectEqual(HIGContrast.ratio(foreground: 0.5, background: 0.5), 1, accuracy: 0.001)
        }

        suite.test("text thresholds") {
            try expectEqual(HIGContrast.passesText(4.5), true)
            try expectEqual(HIGContrast.passesText(4.4), false)
            try expectEqual(HIGContrast.passesLargeText(3.0), true)
        }
    }
}

/// 右键菜单与横栏菜单的分组：对象操作 / 清理 / 路径工具 / 设置，组间用分隔线。
enum OverlayMenuGroupingTests {
    private static func makeItem(favorite: Bool = false, missing: Bool = false,
                                 finderSidebar: Bool = false) -> FolderSuggestion {
        FolderSuggestion(id: 1, path: "/Users/dunhou/Documents",
                         displayName: "Documents", score: 1,
                         visitCount: 1, lastVisited: Date(timeIntervalSince1970: 0),
                         isFavorite: favorite, isAppMemory: false, isMissing: missing,
                         isFinderSidebar: finderSidebar)
    }

    static func register(_ suite: TestSuite) {
        suite.test("bar menu keeps settings and close in the last group") {
            let context = OverlayBarMenuContext(hasCurrentPath: true, hasPanel: true,
                                                appName: "Xcode", isFavorite: false,
                                                isDefaultForApp: false)
            let groups = OverlayBarLayout.menuGroups(context: context)
            try expectEqual(groups.count, 3, "对象操作 / 路径工具 / 窗口命令")
            try expectEqual(groups[0], [.pinCurrentFolder, .setCurrentAsDefault])
            try expectEqual(groups[1], [.copyPath])
            try expectEqual(groups[2], [.settings, .closeOverlay])
        }

        suite.test("bar menu drops path groups without a current path") {
            let context = OverlayBarMenuContext(hasCurrentPath: false, hasPanel: false,
                                                appName: nil, isFavorite: false,
                                                isDefaultForApp: false)
            let groups = OverlayBarLayout.menuGroups(context: context)
            try expectEqual(groups.count, 1)
            try expectEqual(groups[0], [.settings, .closeOverlay])
        }

        suite.test("context menu separates cleanup and path tools") {
            let item = makeItem()
            let groups = OverlayContextMenu.groups(for: item, context: nil)
            try expectEqual(groups.count, 4, "整理 / 清理 / 路径 / 设置")
            try expectEqual(groups[0], [.pin])
            try expectEqual(groups[1], [.removeFromRecent])
            try expectEqual(groups[2], [.copyPath, .revealInFinder])
            try expectEqual(groups[3], [.settings])
        }

        suite.test("context menu drops reveal for missing folders") {
            let item = makeItem(missing: true)
            let groups = OverlayContextMenu.groups(for: item, context: nil)
            try expectEqual(groups[2], [.copyPath])
        }

        suite.test("context menu drops cleanup for finder sidebar rows") {
            let item = makeItem(finderSidebar: true)
            let groups = OverlayContextMenu.groups(for: item, context: nil)
            try expectEqual(groups.count, 3, "没有清理组")
            try expectEqual(groups[0], [.pin])
        }

        suite.test("menu titles follow the selected language") {
            try expectEqual(OverlayContextAction.pin.title(language: .zhHans), "收藏此文件夹")
            try expectEqual(OverlayContextAction.unpin.title(language: .zhHans), "取消收藏")
            try expectEqual(OverlayContextAction.setAsDefault.title(language: .zhHans, appName: "Safari"),
                            "设为 Safari 的默认目录")
            try expectEqual(OverlayContextAction.pin.title(language: .en), "Pin as favorite")
            try expectEqual(OverlayContextAction.setAsDefault.title(language: .en, appName: "Safari"),
                            "Set as default for Safari")
        }
    }
}

enum OverlayMotionTests {
    static func register(_ suite: TestSuite) {
        suite.test("reduce motion collapses durations to zero") {
            for base in [0.08, 0.12, 0.2] {
                try expectEqual(OverlayMotion.duration(base, reduceMotion: true), 0,
                                accuracy: 0.0001, "\(base)s 应降级")
            }
        }

        suite.test("normal motion keeps the design duration") {
            try expectEqual(OverlayMotion.duration(0.12, reduceMotion: false), 0.12, accuracy: 0.0001)
        }
    }
}

/// 页脚提示：320pt 面板减去左右各 10pt 内边距，单行最多 300pt。
/// 超过就必须主动折行，否则会出现“关闭”被甩到第二行的孤字。
enum OverlayFooterCopyTests {
    static func register(_ suite: TestSuite) {
        suite.test("footer hints fit the 320pt overlay footer width") {
            for mode in [OverlaySessionMode.panel, .global] {
                for click in [OverlayClickMode.singleJump, .doubleJump] {
                    for language in [AppLanguage.zhHans, .en] {
                        let hint = OverlayHint.footer(mode: mode, clickMode: click, language: language)
                        let lines = hint.components(separatedBy: "\n")
                        for line in lines {
                            let width = OverlayTextBudget.estimatedWidth(
                                line, fontSize: OverlayTypography.secondarySize)
                            try expectLessThanOrEqual(
                                width, OverlayTextBudget.footerLineWidth,
                                "\(mode.rawValue)/\(click.rawValue)/\(language.rawValue) "
                                + "行宽 \(Int(width.rounded()))pt：\(line)")
                        }
                        try expectLessThanOrEqual(lines.count, 2,
                                                  "\(mode.rawValue)/\(click.rawValue) 最多两行")
                    }
                }
            }
        }

        suite.test("footer shows only shortcut symbols; the sentence moves to tooltip/VoiceOver") {
            for mode in [OverlaySessionMode.panel, .global] {
                for click in [OverlayClickMode.singleJump, .doubleJump] {
                    for language in [AppLanguage.zhHans, .en] {
                        let hint = OverlayHint.footerKeys(mode: mode, clickMode: click,
                                                          hasItems: true, readOnly: false,
                                                          language: language)
                        let full = OverlayHint.footer(mode: mode, clickMode: click,
                                                      language: language)
                        try expectEqual(hint.accessibilityText, full,
                                        "tooltip 与无障碍 label 仍须完整朗读整句")
                        try expect(!hint.keys.isEmpty, "有可用交互时必须至少给一个快捷键")
                        for key in hint.keys {
                            try expect(key.rangeOfCharacter(from: .letters) == nil,
                                       "只显示快捷键符号，不显示文字：\(key)")
                            try expect(!key.unicodeScalars.contains {
                                (0x4E00...0x9FFF).contains($0.value)
                            }, "不得混入中文：\(key)")
                        }
                        try expect(hint.keys.contains("⎋"), "任何可用状态都能 Esc 关闭")
                    }
                }
            }
        }

        suite.test("footer keys follow the actions that are actually available") {
            let panelSingle = OverlayHint.footerKeys(mode: .panel, clickMode: .singleJump,
                                                     language: .zhHans)
            try expectEqual(panelSingle.keys, ["↑↓", "↩", "⎋"], "单击模式：选择 / Return / Esc")

            let panelDouble = OverlayHint.footerKeys(mode: .panel, clickMode: .doubleJump,
                                                     language: .zhHans)
            try expectEqual(panelDouble.keys, ["↑↓", "⎋"], "双击模式下没有 Return")

            let off = OverlayHint.footerKeys(mode: .panel, clickMode: .off, language: .zhHans)
            try expectEqual(off.keys, [], "关闭点击跳转后不显示任何快捷键")
            try expectEqual(off.accessibilityText, "")

            let readOnly = OverlayHint.footerKeys(mode: .panel, clickMode: .singleJump,
                                                  readOnly: true, language: .zhHans)
            try expectEqual(readOnly.keys, ["↑↓", "⎋"], "只读态没有 Return")

            let empty = OverlayHint.footerKeys(mode: .panel, clickMode: .singleJump,
                                               hasItems: false, language: .zhHans)
            try expectEqual(empty.keys, ["⎋"], "空态只剩 Esc")
            try expectEqual(empty.accessibilityText,
                            OverlayHint.footer(mode: .panel, clickMode: .singleJump,
                                               language: .zhHans),
                            "空态仍用完整句子做无障碍说明")
        }

        suite.test("bar shortcut keeps only the key symbol") {
            for language in [AppLanguage.zhHans, .en] {
                let hint = OverlayHint.barShortcut(language: language)
                try expectEqual(hint.keys, ["⌘⇧G"], "横栏只显示快捷键")
                let label = L10n.t(.overlayBarShortcutLabel, language: language)
                try expectEqual(hint.accessibilityText, "\(label) ⌘⇧G",
                                "解释文字（前往 / Go to）进 tooltip")
            }
        }
    }
}
