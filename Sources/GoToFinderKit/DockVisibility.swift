import Foundation

/// 应用激活策略的抽象，避免 Kit 依赖 AppKit。
/// 菜单栏图标可能被 Hidden Bar / Bartender 折叠到屏幕外，Dock 是可选的可靠入口。
public enum DockActivation: String, Equatable, Sendable {
    case regular
    case accessory
}

public enum DockVisibilityPolicy {
    public static func activation(for showInDock: Bool) -> DockActivation {
        showInDock ? .regular : .accessory
    }
}
