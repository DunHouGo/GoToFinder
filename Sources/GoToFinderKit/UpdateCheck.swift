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

/// 只读 GitHub 上最新的正式发布；发现新版只给下载页链接，不下载、不安装。
public enum UpdateCheck {
    private static let repository = "DunHouGo/GoToFinder"
    public static let feed = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    public static let interval: TimeInterval = 86_400

    public static func isDue(lastCheck: Date?, now: Date) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= interval
    }

    private struct Release: Decodable {
        let tag_name: String
        let html_url: String
        let draft: Bool
        let prerelease: Bool
    }

    public static func evaluate(current: String, status: Int, data: Data) -> UpdateStatus {
        guard status == 200,
              let release = try? JSONDecoder().decode(Release.self, from: data),
              let installed = AppVersion(current),
              let latest = AppVersion(release.tag_name) else { return .failed }
        guard !release.draft, !release.prerelease, latest > installed else { return .upToDate }
        // 链接来自网络：只接受本仓库的 https 发布页。
        guard release.html_url.hasPrefix("https://github.com/\(repository)/releases/"),
              let page = URL(string: release.html_url) else { return .failed }
        let version = release.tag_name.hasPrefix("v") ? String(release.tag_name.dropFirst()) : release.tag_name
        return .available(AvailableUpdate(version: version, page: page))
    }

    public static func run(current: String,
                           fetch: (URL) async throws -> (Data, Int)) async -> UpdateStatus {
        do {
            let (data, status) = try await fetch(feed)
            return evaluate(current: current, status: status, data: data)
        } catch {
            return .failed
        }
    }
}
