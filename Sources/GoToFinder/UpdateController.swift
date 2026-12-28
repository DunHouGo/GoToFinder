import AppKit
import GoToFinderKit

/// 升级检测的接线：定时（每天一次）或手动查询，发现新版后由菜单和设置页打开下载页。
@MainActor
final class UpdateController {
    private(set) var status: UpdateStatus?
    /// 可用版本变化时回调，用来刷新菜单。
    var onChange: () -> Void = {}
    private(set) var isChecking = false
    private var timer: Timer?
    private let settings = AppSettings()

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    var available: AvailableUpdate? {
        if case .available(let update) = status { return update }
        return nil
    }

    /// 启动后查一次，之后每小时看一下是否已满一天。
    func start() {
        checkIfDue()
        timer = Timer.scheduledTimer(withTimeInterval: 3_600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
    }

    private func checkIfDue() {
        guard settings.automaticUpdateCheck,
              UpdateCheck.isDue(lastCheck: settings.lastUpdateCheck, now: Date()) else { return }
        check()
    }

    func check() {
        guard !isChecking else { return }
        isChecking = true
        settings.lastUpdateCheck = Date()
        let current = Self.currentVersion
        Task {
            let result = await UpdateCheck.run(current: current) { url in
                var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                                         timeoutInterval: 15)
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                let (data, response) = try await URLSession.shared.data(for: request)
                return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
            }
            let previous = available
            status = result
            isChecking = false
            Diagnostics.shared.log("update check finished: \(result)")
            // 只有可用版本变了才重建菜单栏项，避免图标无故换位置。
            if available != previous { onChange() }
        }
    }

    func openDownloadPage() {
        guard let page = available?.page else { return }
        NSWorkspace.shared.open(page)
    }

    /// 设置页版本行的状态文字。
    var statusText: String {
        if isChecking { return L10n.t(.updateChecking) }
        switch status {
        case .available(let update): return L10n.format(.updateAvailableFormat, update.version)
        case .upToDate: return L10n.t(.updateUpToDate)
        case .failed: return L10n.t(.updateFailed)
        case nil: return ""
        }
    }
}
