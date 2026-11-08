import AppKit
import GoToFinderKit

/// 截图探针：造一个“打开面板”形状的窗口 + 真实 OverlayController 横栏，
/// 等 SwiftUI 出首帧后用 screencapture 截取两者，供人工核对 bottom/top 两种贴合形态。
@MainActor
enum OverlayBarProbe {
    static func run(mode: OverlayPlacementMode, gap: Int = 0, hoverChip: Int? = nil,
                    extraRecents: Int = 0, query: String? = nil, fileCount: Int = 0,
                    focusInput: Bool = false, liveData: Bool = false,
                    dark: Bool = false, light: Bool = false,
                    surfaceOpacityPercent: Int? = nil) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let forcedAppearance: NSAppearance? = dark
            ? NSAppearance(named: .darkAqua)
            : (light ? NSAppearance(named: .aqua) : nil)
        app.appearance = forcedAppearance

        let previous = AppSettings().overlayPlacementMode
        let previousGap = AppSettings().overlayBarGap
        AppSettings().overlayPlacementMode = mode
        AppSettings().overlayBarGap = gap

        guard let screen = NSScreen.screens.first(where: { $0.frame.origin == .zero })
            ?? NSScreen.main else {
            print("probe: no screen")
            exit(2)
        }
        let visible = screen.visibleFrame
        let dialogSize = CGSize(width: extraRecents > 0 ? 760 : 900, height: 360)
        let dialogOrigin = CGPoint(x: visible.midX - dialogSize.width / 2,
                                   y: mode == .top
                                       ? visible.minY + 120
                                       : visible.midY - dialogSize.height / 2)
        let dialogFrame = CGRect(origin: dialogOrigin, size: dialogSize)

        let dialog = NSPanel(contentRect: dialogFrame,
                             styleMask: [.titled, .closable],
                             backing: .buffered, defer: false)
        dialog.title = "Open — Preview"
        dialog.isReleasedWhenClosed = false
        // 探针进程不是前台 App，普通层级的窗口会被别的 App 盖住；提到 floating 才拍得到。
        dialog.level = .floating
        dialog.backgroundColor = .windowBackgroundColor
        let content = NSView(frame: CGRect(origin: .zero, size: dialogSize))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        let label = NSTextField(labelWithString: "Open")
        label.font = .systemFont(ofSize: 18, weight: .semibold)
        label.frame = CGRect(x: 20, y: dialogSize.height - 44, width: 200, height: 24)
        content.addSubview(label)
        let field = NSTextField(labelWithString: "GoToFinder")
        field.font = .systemFont(ofSize: 13)
        field.textColor = .secondaryLabelColor
        field.frame = CGRect(x: 20, y: dialogSize.height - 84, width: 400, height: 20)
        content.addSubview(field)
        dialog.contentView = content
        // 先激活自己，再抬到浮动层，确保截图拍到的是本进程的“对话框”。
        app.activate(ignoringOtherApps: true)
        dialog.makeKeyAndOrderFront(nil)

        // AX 坐标是主屏左上原点；OverlayPlacement 内部会翻回 Cocoa。
        let mainHeight = screen.frame.height
        let axFrame = CGRect(x: dialogFrame.minX,
                             y: mainHeight - dialogFrame.maxY,
                             width: dialogFrame.width,
                             height: dialogFrame.height)

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let controller = OverlayController()
        // `--live`：用真实数据库里的最近访问/收藏，截图里的 RECENT 不是 fixture。
        let live = liveData ? (try? SQLiteStore()) : nil
        controller.model.currentFolderPath = live
            .flatMap { try? $0.finderDirectory() }?.path ?? home + "/dev/GoToFinder"
        let panel = PanelInfo(pid: 0, bundleID: "com.apple.Preview", appName: "Preview",
                              kind: .open, frame: axFrame, identifier: "probe",
                              title: "Open")
        let fixture = [
            FolderSuggestion(id: 1, path: home + "/Documents", displayName: "Documents",
                             score: 0, visitCount: 12, lastVisited: Date(),
                             isFavorite: true, isAppMemory: false, isMissing: false),
            FolderSuggestion(id: 2, path: "/Applications", displayName: "Applications",
                             score: 0, visitCount: 3, lastVisited: Date(),
                             isFavorite: false, isAppMemory: false, isMissing: false,
                             isFinderSidebar: true),
            FolderSuggestion(id: 3, path: home + "/Downloads", displayName: "Downloads",
                             score: 0, visitCount: 9, lastVisited: Date(),
                             isFavorite: false, isAppMemory: false, isMissing: false),
            FolderSuggestion(id: 4, path: home + "/Pictures", displayName: "Pictures",
                             score: 0, visitCount: 7, lastVisited: Date(),
                             isFavorite: false, isAppMemory: false, isMissing: false),
            FolderSuggestion(id: 5, path: home + "/Movies", displayName: "Movies",
                             score: 0, visitCount: 4, lastVisited: Date(),
                             isFavorite: false, isAppMemory: true, isMissing: false)
        ]
        let liveItems: [FolderSuggestion]? = live.flatMap {
            try? $0.suggestions(for: "com.apple.Preview", limit: 12)
        }
        let items = (liveItems ?? fixture)
            + (0..<extraRecents).map { index in
                FolderSuggestion(id: Int64(10 + index),
                                 path: home + "/Overflow-\(index + 1)",
                                 displayName: "Overflow \(index + 1)",
                                 score: 0, visitCount: 2, lastVisited: Date(),
                                 isFavorite: false, isAppMemory: false, isMissing: false)
            }
        controller.show(panelInfo: panel, items: items, reason: "probe-overlay-bar")
        controller.setItems(items)
        if let forcedAppearance {
            // SwiftUI 的 colorScheme 只认窗口级 appearance，这里显式设到浮层窗口。
            controller.overlayWindow?.appearance = forcedAppearance
            controller.expansionWindow?.appearance = forcedAppearance
        }
        if let surfaceOpacityPercent {
            // 截图探针只改内存模型，不写 UserDefaults；视图再按当前外观夹到下限。
            controller.model.surfaceOpacity = OverlaySurfaceOpacity.opacity(
                percent: surfaceOpacityPercent)
        }
        if focusInput {
            controller.model.focusInput()
            print("probe: input focused=\(controller.model.inputFocused) "
                + "sections=\(controller.model.expansionSections.map(\.kind.rawValue)) "
                + "rows=\(controller.model.expansionRows.map(\.path))")
        }
        if let query {
            controller.model.setQuery(query)
            let baseNames = ["report.pdf", "notes.txt", "photo.png", "archive.zip", "tool"]
            let fileItems: [SearchResultItem] = (0..<fileCount).map { index in
                let base = baseNames[index % baseNames.count]
                let name = index >= baseNames.count ? "\(base)-\(index)" : base
                return SearchResultItem(name: name,
                                        path: home + "/Documents/file-\(index)",
                                        kind: .file, frecency: 0,
                                        sizeBytes: Int64(1536 * (index + 1)),
                                        modifiedAt: Date().addingTimeInterval(-Double(index) * 3600))
            }
            controller.model.setFileItems(fileItems)
        }
        // 探针所在桌面可能还有别的 App 的浮动层；把横栏提到 screenSaver 层，保证截图拍得到。
        controller.overlayWindow?.level = .screenSaver
        controller.overlayWindow?.orderFrontRegardless()
        print("probe: screen=\(screen.frame) visible=\(visible) mainHeight=\(mainHeight)")

        // 等 SwiftUI 首帧 + 材质渲染。
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            defer {
                AppSettings().overlayPlacementMode = previous
                AppSettings().overlayBarGap = previousGap
            }
            guard let bar = controller.currentFrame else {
                print("probe: no overlay frame")
                exit(3)
            }
            if let forcedAppearance {
                controller.overlayWindow?.appearance = forcedAppearance
                controller.expansionWindow?.appearance = forcedAppearance
                controller.overlayWindow?.orderFrontRegardless()
                controller.expansionWindow?.orderFrontRegardless()
            }
            if let hoverChip, let index = hoverChip as Int?,
               controller.model.rowRects.indices.contains(index) {
                let rect = controller.model.rowRects[index].rect
                let screenPoint = CGPoint(x: bar.minX + rect.midX,
                                          y: bar.maxY - rect.midY)
                CGWarpMouseCursorPosition(screenPoint)
                print("probe: hover chip=\(index) point=\(screenPoint)")
            }
            let expansion = controller.currentExpansionFrame
            if let expansion {
                controller.expansionWindow?.level = .screenSaver
                controller.expansionWindow?.orderFrontRegardless()
                print("probe: expansion frame=\(expansion)")
            }
            let union = dialogFrame.union(bar).union(expansion ?? .zero).insetBy(dx: -8, dy: -8)
            // screencapture 的 -R 原点与 AppKit 屏幕坐标有 ~菜单栏/标题栏偏移；
            // 统一向上多留 70pt，保证横栏一定落在截图内。
            let region = CGRect(x: union.minX,
                                y: mainHeight - union.maxY - 70,
                                width: union.width,
                                height: union.height + 70)
            let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            let artifacts = root.appendingPathComponent("artifacts")
            try? FileManager.default.createDirectory(at: artifacts, withIntermediateDirectories: true)
            let suffix = [hoverChip != nil ? "hover" : nil,
                          extraRecents > 0 ? "overflow" : nil,
                          focusInput ? "focus" : nil,
                          liveData ? "live" : nil,
                          query != nil ? (fileCount > 0 ? "expand" : "empty") : nil,
                          gap > 0 ? "gap\(gap)" : nil,
                          dark ? "dark" : nil,
                          light ? "light" : nil,
                          surfaceOpacityPercent.map { "opacity\($0)" }].compactMap { $0 }
                .joined(separator: "-")
            let name = suffix.isEmpty ? "overlay-bar-\(mode.rawValue).png"
                                      : "overlay-bar-\(mode.rawValue)-\(suffix).png"
            let png = artifacts.appendingPathComponent(name)
            let finish = {
                let capture = Process()
                capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                capture.arguments = ["-x", "-R\(Int(region.minX)),\(Int(region.minY)),"
                    + "\(Int(region.width)),\(Int(region.height))", png.path]
                do {
                    try capture.run()
                    capture.waitUntilExit()
                    print("probe: mode=\(mode.rawValue) gap=\(gap) "
                        + "resolved=\(controller.model.resolvedPlacement.rawValue) "
                        + "bar=\(bar) dialog=\(dialogFrame) png=\(png.path) "
                        + "exit=\(capture.terminationStatus)")
                } catch {
                    print("probe: screencapture failed: \(error.localizedDescription)")
                }
                controller.hide(reason: "probe done")
                dialog.orderOut(nil)
                exit(0)
            }
            // hover 淡入需要 120ms；切换外观后还要等 SwiftUI 重新解析 colorScheme。
            let delay: Double = forcedAppearance == nil ? (hoverChip == nil ? 0 : 0.35) : 0.8
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: finish)
        }
        app.run()
    }
}
