import AppKit
import GoToFinderKit

/// `--probe-focus-chain`：OV-9 焦点链的控制器级探针。
///
/// 真实路径是 CGEvent tap → `handleKey`。本机 Accessibility 未授权时
/// (`AXIsProcessTrusted() == false`)，合成的 Tab 根本到不了 tap，
/// 所以这里直接调用与 tap 完全相同的 `handleKey` 入口，验证
/// 焦点链推进、放行边界与激活分派；差别只在“谁递按键”，不在被测代码路径。
@MainActor
enum OverlayFocusProbe {
    static func run(useSyntheticKeys: Bool, hold: Bool = false, focus: String? = nil,
                    appearance: String? = nil) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let appearanceName: NSAppearance.Name? = switch appearance {
        case "light": .aqua
        case "dark": .darkAqua
        default: nil
        }
        if let appearanceName { app.appearance = NSAppearance(named: appearanceName) }

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let controller = OverlayController()
        controller.placementModeOverride = .bottom
        controller.model.currentFolderPath = home
        let panel = PanelInfo(pid: 0, bundleID: "com.apple.Preview", appName: "Preview",
                              kind: .open, frame: CGRect(x: 240, y: 200, width: 620, height: 400),
                              identifier: "probe-focus", title: "Open")
        let items = [
            FolderSuggestion(id: 1, path: home + "/Documents", displayName: "Documents",
                             score: 0, visitCount: 12, lastVisited: Date(),
                             isFavorite: true, isAppMemory: false, isMissing: false),
            FolderSuggestion(id: 2, path: "/Applications", displayName: "Applications",
                             score: 0, visitCount: 3, lastVisited: Date(),
                             isFavorite: false, isAppMemory: false, isMissing: false,
                             isFinderSidebar: true),
            FolderSuggestion(id: 3, path: home + "/Downloads", displayName: "Downloads",
                             score: 0, visitCount: 9, lastVisited: Date(),
                             isFavorite: false, isAppMemory: false, isMissing: false)
        ]
        controller.show(panelInfo: panel, items: items, reason: "probe-focus-chain")
        controller.setItems(items)
        controller.model.clickMode = .singleJump
        controller.model.focusInput()
        controller.overlayWindow?.level = .screenSaver
        controller.overlayWindow?.orderFrontRegardless()

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            // 截图探针：窗口级 appearance 才稳定影响 SwiftUI 的 colorScheme。
            if let appearanceName {
                let resolved = NSAppearance(named: appearanceName)
                controller.overlayWindow?.appearance = resolved
                controller.expansionWindow?.appearance = resolved
                controller.overlayWindow?.orderFrontRegardless()
                controller.expansionWindow?.orderFrontRegardless()
            }
            if hold {
                print("PROBE appearance app=\(app.effectiveAppearance.name.rawValue) "
                    + "window=\(controller.overlayWindow?.effectiveAppearance.name.rawValue ?? "-")")
                // 截图模式：只把焦点放到指定元素，保持窗口不退出。
                let element: OverlayFocusElement
                switch focus {
                case "chip": element = .chip(controller.model.barChips.first?.id ?? -2)
                case "gear": element = .gear
                case "overflow": element = .overflow
                case "row": element = .expansionRow(0)
                default: element = .searchField
                }
                controller.model.focusedElement = element
                print("PROBE hold focus=\(element.debugName) "
                    + "chain=\(controller.model.focusChain.map(\.debugName).joined(separator: ">"))")
                return
            }
            let chain = controller.model.focusChain
            print("---- probe focus chain ----")
            print("PROBE ax=\(AXIsProcessTrusted()) synthetic=\(useSyntheticKeys)")
            print("PROBE chain=" + chain.map(\.debugName).joined(separator: ">"))
            print("PROBE expansionVisible=\(controller.model.isExpansionVisible) "
                + "rows=\(controller.model.expansionRows.count) "
                + "query=\"\(controller.model.query)\"")

            // 1) 正向 Tab 走满一圈 + 反向 Shift+Tab 走满一圈。
            controller.model.focusedElement = nil
            for step in 0..<(chain.count * 2) {
                let forward = step < chain.count
                var consumed = false
                if useSyntheticKeys {
                    // 合成路径：与本机 --probe-overlay-input 相同，AX 未授权时不会到达。
                    postKey(48, shift: !forward)
                    consumed = controller.model.focusedElement != nil
                } else {
                    consumed = controller.handleKey(forward ? .focusNext : .focusPrevious)
                }
                let focus = controller.model.focusedElement?.debugName ?? "nil"
                print("PROBE focus: step=\(step) key=\(forward ? "tab" : "shiftTab") "
                    + "consumed=\(consumed) focus=\(focus)")
            }

            // 2) 激活分派：只作用于焦点元素。
            controller.model.focusedElement = .gear
            let gearConsumed = controller.handleKey(.preview)
            print("PROBE activate: gear + space consumed=\(gearConsumed) → settings")

            if let chip = controller.model.barChips.first {
                controller.model.focusedElement = .chip(chip.id)
                let chipConsumed = controller.handleKey(.jump)
                print("PROBE activate: \(chip.id) chip + return consumed=\(chipConsumed) → jump chip")
            }

            if !controller.model.expansionRows.isEmpty {
                controller.model.focusedElement = .expansionRow(0)
                let rowConsumed = controller.handleKey(.jump)
                print("PROBE activate: expansionRow(0) + return consumed=\(rowConsumed) → open row")
            }

            // 3) 放行边界：输入中 / 隐藏时 Tab 必须交给对话框。
            controller.model.focusedElement = .searchField
            controller.model.appendQuery("d")
            let typingConsumed = controller.handleKey(.focusNext)
            print("PROBE gate: query=\"\(controller.model.query)\" tab consumed=\(typingConsumed) (expect false)")

            controller.model.clearQuery()
            controller.hide(reason: "probe-focus-chain-hide")
            let hiddenConsumed = controller.handleKey(.focusNext)
            print("PROBE gate: hidden tab consumed=\(hiddenConsumed) (expect false)")

            print("PASS: focus chain walked")
            exit(0)
        }
        app.run()
    }

    /// 与 OverlayKeyTap 相同的 HID 级投递；本机未授权时 postEvent 会失败。
    private static func postKey(_ code: CGKeyCode, shift: Bool) {
        let source = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
        if shift {
            down?.flags = .maskShift
            up?.flags = .maskShift
        }
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
