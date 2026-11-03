import Foundation
import ServiceManagement

/// 登录时启动（macOS 13+ 的 SMAppService.mainApp）。
///
/// 注意：
/// - 必须把 App 放在 /Applications 再注册；从 dist 里直接注册通常返回 `.notFound`。
/// - 自签名 App 未公证时注册可能失败（`kSMErrorInvalidSignature` 一类），
///   这里把错误原样抛给调用方，由 UI 显示原因，不静默吞掉。
public enum LaunchAtLogin {
    public static var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    public static var isEnabled: Bool {
        status == .enabled
    }

    public static var statusText: String {
        switch status {
        case .enabled:
            return "Enabled"
        case .notRegistered:
            return "Not registered"
        case .requiresApproval:
            return "Waiting for approval in System Settings → General → Login Items"
        case .notFound:
            return "App not found (move GoToFinder to /Applications first)"
        @unknown default:
            return "Unknown"
        }
    }

    public static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    public static func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
