import Foundation

/// 点分数字版本号（`0.2.0` / `v0.2.0`）。
public struct AppVersion: Comparable, Sendable {
    private let parts: [Int]

    public init?(_ text: String) {
        let trimmed = text.hasPrefix("v") ? String(text.dropFirst()) : text
        let pieces = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = pieces.compactMap { Int($0) }
        guard !numbers.isEmpty, numbers.count == pieces.count else { return nil }
        // 去掉末尾的 0：0.1 与 0.1.0 相同。
        var parts = numbers
        while parts.count > 1, parts.last == 0 { parts.removeLast() }
        self.parts = parts
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        lhs.parts.lexicographicallyPrecedes(rhs.parts)
    }
}

public struct AvailableUpdate: Equatable, Sendable {
    public let version: String
    public let page: URL

    public init(version: String, page: URL) {
        self.version = version
        self.page = page
    }
}

public enum UpdateStatus: Equatable, Sendable {
    case upToDate
    case available(AvailableUpdate)
    case failed
}

/// 只看 GitHub 上最新的正式发布；发现新版只给下载页链接，不下载、不安装。
public enum UpdateCheck {
    private static let repository = "https://github.com/DunHouGo/GoToFinder"
    /// 网页端的 latest 会跳转到最新正式发布页（不含草稿和预发布）。
    /// 不走 api.github.com：匿名请求按出口 IP 限流，代理用户经常拿到 403。
    public static let feed = URL(string: "\(repository)/releases/latest")!
    public static let interval: TimeInterval = 86_400

    public static func isDue(lastCheck: Date?, now: Date) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= interval
    }

    public static func evaluate(current: String, status: Int, finalURL: URL?) -> UpdateStatus {
        // 链接来自网络：只接受本仓库的 https 发布页。
        guard status == 200,
              let page = finalURL,
              page.absoluteString.hasPrefix("\(repository)/releases/tag/"),
              let installed = AppVersion(current),
              let latest = AppVersion(page.lastPathComponent) else { return .failed }
        guard latest > installed else { return .upToDate }
        let tag = page.lastPathComponent
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return .available(AvailableUpdate(version: version, page: page))
    }

    /// `fetch` 返回跳转后的最终地址和状态码。
    public static func run(current: String,
                           fetch: (URL) async throws -> (URL?, Int)) async -> UpdateStatus {
        do {
            let (finalURL, status) = try await fetch(feed)
            return evaluate(current: current, status: status, finalURL: finalURL)
        } catch {
            return .failed
        }
    }
}
