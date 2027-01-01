import Foundation

public enum QuickSource: String, CaseIterable, Sendable {
    case favorite
    case app
    case recent
    case finder
    case application

    public var priority: Int {
        switch self {
        case .favorite: return 0
        case .app: return 1
        case .recent: return 2
        case .finder: return 3
        case .application: return 4
        }
    }
}

public enum QuickResultKind: Equatable, Sendable {
    case folder
    case application
}

public enum QuickSearchMode: String, CaseIterable, Equatable, Identifiable, Sendable {
    case folders
    case applications

    /// 唤起快速搜索时默认停在 App 模式。
    public static let defaultMode: QuickSearchMode = .applications

    /// ⌘1 → App，⌘2 → 目录，与分段控件从左到右一致。必须只按 ⌘，否则放行给输入框。
    public static func forShortcut(keyCode: UInt16, modifiers: HotkeyModifierSet) -> QuickSearchMode? {
        guard modifiers == .command else { return nil }
        switch keyCode {
        case 18, 83: return .applications   // 1 / 小键盘 1
        case 19, 84: return .folders        // 2 / 小键盘 2
        default: return nil
        }
    }

    public var id: String { rawValue }
}

public struct QuickResult: Identifiable, Equatable, Sendable {
    public let path: String
    public let displayName: String
    public let source: QuickSource
    public let kind: QuickResultKind
    /// 同一对象的其它可搜索名称：本地化名称、bundle 原名等（展示仍用 displayName）。
    public let aliases: [String]

    public var id: String { path }

    public init(path: String, displayName: String? = nil, source: QuickSource,
                kind: QuickResultKind = .folder, aliases: [String] = []) {
        let standardized = (path as NSString).standardizingPath
        self.path = standardized
        self.displayName = displayName ?? (standardized as NSString).lastPathComponent
        self.source = source
        self.kind = kind
        self.aliases = aliases
    }

    public static func == (lhs: QuickResult, rhs: QuickResult) -> Bool {
        lhs.path == rhs.path && lhs.displayName == rhs.displayName
            && lhs.source == rhs.source && lhs.kind == rhs.kind
            && lhs.aliases == rhs.aliases
    }
}

public enum QuickSearchActivation: Equatable, Sendable {
    case jumpToPanel(path: String)
    case openInFinder(path: String)
    case launchApplication(path: String)

    public static func action(for result: QuickResult, panelVisible: Bool) -> Self {
        if result.kind == .application { return .launchApplication(path: result.path) }
        return panelVisible ? .jumpToPanel(path: result.path) : .openInFinder(path: result.path)
    }
}

public enum QuickApplicationCatalog {
    /// 进程级缓存：roots 签名变化（用户在设置页加/删 App 目录）即重扫；
    /// 显式 `invalidate()` 也作废缓存，供设置变更路径强制重扫。
    private static let cacheLock = NSLock()
    private static var cache: (signature: String, apps: [QuickResult])?

    /// 系统 App 位置：内置、不可删除；用户目录由 AppSearchRootsStore 提供。
    public static func systemRoots() -> [URL] {
        let manager = FileManager.default
        return [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Library/CoreServices/Applications", isDirectory: true),
            manager.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
        ]
    }

    /// 合并扫描 roots：系统位置 + 用户目录，按标准化路径去重（重复添加系统目录不重复扫描）。
    public static func roots(userRoots: [String]) -> [URL] {
        var seen = Set<String>()
        var urls: [URL] = []
        let userPaths = userRoots.compactMap { AppSearchRootsStore.standardize($0) }
        for url in systemRoots() + userPaths.map { URL(fileURLWithPath: $0, isDirectory: true) } {
            let path = PathKey.standardized(url.path)
            guard seen.insert(path).inserted else { continue }
            urls.append(URL(fileURLWithPath: path, isDirectory: true))
        }
        return urls
    }

    public static func invalidate() {
        cacheLock.lock()
        cache = nil
        cacheLock.unlock()
    }

    /// App 模式的目录快照：按当前 roots（含用户目录）扫描并缓存。
    /// `defaults` 可注入，测试与设置页预览不必污染标准域。
    public static func scan(limit: Int = 1000, defaults: UserDefaults = .standard) -> [QuickResult] {
        let userRoots = AppSearchRootsStore(defaults: defaults).userRoots
        let roots = roots(userRoots: userRoots)
        let languages = Locale.preferredLanguages
        let signature = roots.map(\.path).joined(separator: "\n")
            + "\nlang=" + languages.joined(separator: ",")

        cacheLock.lock()
        let cached = cache
        cacheLock.unlock()
        if let cached, cached.signature == signature {
            return Array(cached.apps.prefix(max(0, limit)))
        }

        let apps = scan(roots: roots, preferredLanguages: languages)
        cacheLock.lock()
        cache = (signature, apps)
        cacheLock.unlock()
        return Array(apps.prefix(max(0, limit)))
    }

    public static func scan(roots: [URL], limit: Int = 1000,
                            preferredLanguages: [String] = Locale.preferredLanguages) -> [QuickResult] {
        guard limit > 0 else { return [] }
        let manager = FileManager.default
        var applications: [String: QuickResult] = [:]

        for root in roots {
            guard root.isFileURL, applications.count < limit else { break }
            guard let enumerator = manager.enumerator(at: root,
                                                     includingPropertiesForKeys: [.isDirectoryKey],
                                                     options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
                continue
            }
            while let url = enumerator.nextObject() as? URL {
                guard url.pathExtension.caseInsensitiveCompare("app") == .orderedSame else { continue }
                enumerator.skipDescendants()
                let path = PathKey.standardized(url.path)
                guard applications[path] == nil else { continue }
                let names = localizedNames(at: url, preferredLanguages: preferredLanguages)
                applications[path] = QuickResult(path: path, displayName: names.displayName,
                                                 source: .application, kind: .application,
                                                 aliases: names.aliases)
                if applications.count >= limit { break }
            }
        }

        return applications.values.sorted {
            let order = $0.displayName.localizedStandardCompare($1.displayName)
            if order != .orderedSame { return order == .orderedAscending }
            return $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }
    }

    private struct AppNames {
        let displayName: String
        let aliases: [String]
    }

    private static func localizedNames(at url: URL, preferredLanguages: [String]) -> AppNames {
        let base = baseNames(at: url)
        let resources = url.appendingPathComponent("Contents/Resources", isDirectory: true)
        let lprojURLs = (try? FileManager.default.contentsOfDirectory(
            at: resources, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        // 规范化语言码 → lproj 目录（zh-Hans.lproj / zh_CN.lproj 都归一成小写连字符形式）。
        var lprojByLanguage: [String: URL] = [:]
        for lproj in lprojURLs
        where lproj.pathExtension.caseInsensitiveCompare("lproj") == .orderedSame {
            let language = normalizedLanguage(lproj.deletingPathExtension().lastPathComponent)
            if lprojByLanguage[language] == nil { lprojByLanguage[language] = lproj }
        }

        // 系统 App 的本地化 Info.plist 字符串放在 Resources/InfoPlist.loctable（按语言分表），
        // 而不是 zh_CN.lproj/InfoPlist.strings；两种来源都读，后者存在时覆盖前者。
        let loctable = infoPlistLoctable(resources: resources)
        var loaded: [String: [String: String]] = [:]
        func localized(_ language: String) -> [String: String]? {
            if let hit = loaded[language] { return hit }
            var names = loctable[language] ?? [:]
            // loctable 已经给出该语言的名称时不再探测 lproj（系统 App 两者常有大量空目录）。
            if names["CFBundleDisplayName"] == nil, names["CFBundleName"] == nil,
               let lproj = lprojByLanguage[language] {
                let file = lproj.appendingPathComponent("InfoPlist.strings")
                if let data = try? Data(contentsOf: file),
                   let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
                   let dict = plist as? [String: Any] {
                    for key in ["CFBundleDisplayName", "CFBundleName"] {
                        if let value = dict[key] as? String, !value.isEmpty { names[key] = value }
                    }
                }
            }
            guard !names.isEmpty else { return nil }
            loaded[language] = names
            return names
        }

        var display = base.display
        var matchedLanguage: String?
        outer: for preferred in preferredLanguages {
            for language in languageCandidates(for: preferred) {
                guard let names = localized(language) else { continue }
                if let name = names["CFBundleDisplayName"] ?? names["CFBundleName"], !name.isEmpty {
                    display = name
                    matchedLanguage = language
                    break outer
                }
            }
        }

        // 可搜索别名：Base 名称 + 所有语言的本地化名称（展示仍只跟随当前系统语言）。
        var rawNames: [String] = [base.display]
        if !base.bundleName.isEmpty { rawNames.append(base.bundleName) }
        let availableLanguages = Set(lprojByLanguage.keys).union(loctable.keys)
        for language in availableLanguages.sorted() {
            guard let names = localized(language) else { continue }
            if let value = names["CFBundleDisplayName"] ?? names["CFBundleName"] { rawNames.append(value) }
        }
        var seen = Set<String>([display])
        var aliases: [String] = []
        for name in rawNames where !name.isEmpty && seen.insert(name).inserted {
            aliases.append(name)
        }
        return AppNames(displayName: display, aliases: aliases)
    }

    /// `Contents/Resources/InfoPlist.loctable`：顶层按语言码分表，读取其中的显示名与 bundle 名。
    private static func infoPlistLoctable(resources: URL) -> [String: [String: String]] {
        let file = resources.appendingPathComponent("InfoPlist.loctable")
        guard let data = try? Data(contentsOf: file),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let table = plist as? [String: Any] else { return [:] }
        var result: [String: [String: String]] = [:]
        for (rawLanguage, value) in table {
            guard let entries = value as? [String: Any] else { continue }
            var names: [String: String] = [:]
            for key in ["CFBundleDisplayName", "CFBundleName"] {
                if let name = entries[key] as? String, !name.isEmpty { names[key] = name }
            }
            if !names.isEmpty { result[normalizedLanguage(rawLanguage)] = names }
        }
        return result
    }

    private static func baseNames(at url: URL) -> (display: String, bundleName: String) {
        let fallback = url.deletingPathExtension().lastPathComponent
        let infoURL = url.appendingPathComponent("Contents/Info.plist")
        var display: String?
        var bundleName = ""
        if let data = try? Data(contentsOf: infoURL),
           let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
           let info = plist as? [String: Any] {
            for key in ["CFBundleDisplayName", "CFBundleName"] {
                if let name = info[key] as? String, !name.isEmpty {
                    if display == nil { display = name }
                    if key == "CFBundleName" { bundleName = name }
                }
            }
        }
        return (display ?? fallback, bundleName)
    }

    private static func normalizedLanguage(_ raw: String) -> String {
        raw.lowercased().replacingOccurrences(of: "_", with: "-")
    }

    /// 首选语言 → 候选 lproj 语言码（按优先级）：zh-Hans-CN → zh-hans-cn / zh-hans / zh-cn / zh。
    private static func languageCandidates(for preferred: String) -> [String] {
        let normalized = normalizedLanguage(preferred)
        var parts = normalized.split(separator: "-").map(String.init)
        var result: [String] = [normalized]
        while parts.count > 1 {
            parts.removeLast()
            result.append(parts.joined(separator: "-"))
        }
        // 老式首选语言码只有地区（zh-CN / zh-TW），lproj 却可能是脚本码（zh-Hans / zh-Hant）。
        let simplified = normalized.hasPrefix("zh-hans")
            || normalized == "zh-cn" || normalized.hasPrefix("zh-cn-")
            || normalized == "zh-sg" || normalized.hasPrefix("zh-sg-")
        let traditional = normalized.hasPrefix("zh-hant")
            || normalized == "zh-tw" || normalized.hasPrefix("zh-tw-")
            || normalized == "zh-hk" || normalized.hasPrefix("zh-hk-")
            || normalized == "zh-mo" || normalized.hasPrefix("zh-mo-")
        if simplified {
            result.append(contentsOf: ["zh-hans", "zh-cn", "zh-sg", "zh"])
        } else if traditional {
            result.append(contentsOf: ["zh-hant", "zh-tw", "zh-hk", "zh-mo", "zh"])
        } else if normalized.hasPrefix("zh") {
            result.append("zh")
        }
        var seen = Set<String>()
        return result.filter { seen.insert($0).inserted }
    }
}

/// 全局快速搜索的匹配与合并逻辑（不读磁盘，磁盘扫描在 DirectoryScan）。
public enum QuickSearch {
    private static let wordSeparators = CharacterSet.whitespacesAndNewlines
        .union(CharacterSet(charactersIn: "-_./"))

    /// 0 名称前缀 → 1 词前缀 → 2 名称子串 → 3 全拼 → 4 拼音首字母 → 5 路径 → 6 模糊子序列。
    /// 全拼/首字母/查询的拉丁变换按名称与查询做进程级 memo：
    /// 3000 条候选逐键重复跑 applyingTransform 会把单次查询拖过 30ms 预算。
    private static let memoLock = NSLock()
    private static var nameMemo = TwoGenerationCache<String, NameForms>(capacity: 16_384)
    private static var queryMemo: (raw: String, latin: String)?

    private struct NameForms {
        let words: [String]
        let latin: String
        let initials: String
    }

    private static func forms(of name: String) -> NameForms {
        memoLock.lock()
        if let hit = nameMemo.value(for: name) {
            memoLock.unlock()
            return hit
        }
        memoLock.unlock()
        // ASCII 名称只切一次词；非 ASCII 先尝试去音标折叠（拉丁扩展字符零转换），
        // 仅 CJK 等需要转写的文字才跑 applyingTransform，避免多语言别名首次查询卡顿。
        let computed: NameForms
        if name.unicodeScalars.allSatisfy(\.isASCII) {
            if !name.isEmpty, isSimpleLowercaseASCII(name) {
                // 常见路径/文件名（纯小写、无分隔符）：无需切词和小写转换，直接复用原串。
                computed = NameForms(words: [name], latin: name,
                                     initials: name.first.map(String.init) ?? "")
            } else {
                let tokens = words(name)
                computed = NameForms(words: tokens,
                                     latin: name.lowercased().replacingOccurrences(of: " ", with: ""),
                                     initials: String(tokens.compactMap(\.first)))
            }
        } else {
            let tokens = words(name)
            let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                      locale: nil).lowercased()
            let separated: String
            if folded.unicodeScalars.allSatisfy(\.isASCII) {
                separated = folded
            } else if requiresTransliteration(name) {
                let transformed = name.applyingTransform(.toLatin, reverse: false) ?? name
                separated = transformed.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                                locale: nil).lowercased()
            } else {
                separated = folded
            }
            let initials = words(separated).compactMap { $0.first.map(String.init) }.joined()
            computed = NameForms(words: tokens, latin: separated.replacingOccurrences(of: " ", with: ""),
                                 initials: initials)
        }
        memoLock.lock()
        nameMemo.insert(computed, for: name)
        memoLock.unlock()
        return computed
    }

    /// 纯小写 ASCII 且不含切词分隔符：words/latin/initials 都等于原串或首字符。
    private static func isSimpleLowercaseASCII(_ name: String) -> Bool {
        for scalar in name.unicodeScalars {
            switch scalar.value {
            case 65...90, 9...13, 32, 45, 46, 47, 95:
                return false
            default:
                break
            }
        }
        return true
    }

    /// 只有汉字 / 假名 / 谚文等需要拉丁转写（中文全拼）；西里尔、阿拉伯、希腊等
    /// 直接小写折叠即可，避免为几十种语言的本地化别名做昂贵的 ICU 转写。
    private static func requiresTransliteration(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x1100...0x11FF, 0x3040...0x30FF, 0x3130...0x318F, 0x31F0...0x31FF,
                 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF,
                 0x20000...0x2EBEF:
                return true
            default:
                return false
            }
        }
    }

    /// 预热名称形态缓存（全拼拉丁串、首字母、分词）：App 目录扫描完成后在后台调用，
    /// 避免第一次输入时一次性为几千个多语言别名做转写而出现首键卡顿。
    public static func warm(names: [String]) {
        for name in names where !name.isEmpty {
            _ = forms(of: name)
        }
    }

    private static func latinQueryCached(_ query: String) -> String {
        memoLock.lock()
        if let memo = queryMemo, memo.raw == query {
            memoLock.unlock()
            return memo.latin
        }
        memoLock.unlock()
        let computed = latin(query)
        memoLock.lock()
        queryMemo = (query, computed)
        memoLock.unlock()
        return computed
    }

    public static func rank(name: String, path: String, query rawQuery: String,
                            aliases: [String] = []) -> Int? {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return rank(name: name, path: path, normalizedQuery: query, aliases: aliases)
    }

    /// 已归一化（trim + lowercase）的查询：批量候选共用同一查询，避免逐条重复转换。
    static func rank(name: String, path: String, normalizedQuery query: String,
                     aliases: [String]) -> Int? {
        guard !query.isEmpty else { return 0 }
        let queryASCII = query.unicodeScalars.allSatisfy(\.isASCII)
        var best = rankOne(name, path: path, query: query, queryASCII: queryASCII)
        if best == 0 { return 0 }
        for alias in aliases where !alias.isEmpty && alias != name {
            guard let rank = rankOne(alias, path: path, query: query, queryASCII: queryASCII) else { continue }
            if let current = best {
                if rank < current { best = rank }
            } else {
                best = rank
            }
            if best == 0 { break }
        }
        return best
    }

    private static func rankOne(_ name: String, path: String, query: String,
                                queryASCII: Bool) -> Int? {
        let lowerName = name.lowercased()
        if lowerName.hasPrefix(query) { return 0 }
        // 词前缀按 camelCase + 分隔符切词：`GoToFinder` 的词是 go/to/finder。
        let memoized = forms(of: name)
        if memoized.words.contains(where: { $0.hasPrefix(query) }) { return 1 }
        if lowerName.contains(query) { return 2 }
        // 全拼档只在名称或查询含非 ASCII 时有增量：ASCII 名称的拉丁串就是小写名称本身，
        // 与第 2 档重复；跳过可省掉 3000 条候选逐条的转换成本。
        let nameASCII = name.unicodeScalars.allSatisfy(\.isASCII)
        if !(nameASCII && queryASCII) {
            let latinQuery = latinQueryCached(query)
            if !latinQuery.isEmpty, memoized.latin.contains(latinQuery) { return 3 }
        }
        // 首字母串（vsc / wxds / gtf）：包含即可命中，不要求查询是它的前缀。
        if memoized.initials.contains(query) { return 4 }
        if path.lowercased().contains(query) { return 5 }
        // 模糊子序列：查询字符按顺序出现即可（xd → Xcode，fdr → Finder，wyue → 全拼串）。
        // 至少两个字符且首字符是某个词的开头，否则短查询几乎什么都能匹配上。
        guard query.count >= 2, let first = query.first,
              memoized.words.contains(where: { $0.first == first }) || memoized.initials.contains(first)
        else { return nil }
        if isSubsequence(query, of: lowerName)
            || (!(nameASCII && queryASCII) && isSubsequence(query, of: memoized.latin))
            || isSubsequence(query, of: memoized.initials) {
            return 6
        }
        return nil
    }

    public static func merge(_ groups: [(QuickSource, [String])], query: String,
                             exclusions: ExclusionRules) -> [QuickResult] {
        var best: [String: (result: QuickResult, rank: Int)] = [:]
        for (source, paths) in groups {
            for raw in paths {
                let path = (raw as NSString).expandingTildeInPath
                let standardized = (path as NSString).standardizingPath
                guard !exclusions.isExcluded(path: standardized, isDirectory: true) else { continue }
                let name = (standardized as NSString).lastPathComponent
                guard let rank = rank(name: name, path: standardized, query: query) else { continue }
                if let existing = best[standardized] {
                    if rank < existing.rank
                        || (rank == existing.rank && source.priority < existing.result.source.priority) {
                        best[standardized] = (QuickResult(path: standardized, source: source), rank)
                    }
                } else {
                    best[standardized] = (QuickResult(path: standardized, source: source), rank)
                }
            }
        }
        return best.values
            .sorted {
                if $0.rank != $1.rank { return $0.rank < $1.rank }
                if $0.result.source.priority != $1.result.source.priority {
                    return $0.result.source.priority < $1.result.source.priority
                }
                return $0.result.displayName.localizedStandardCompare($1.result.displayName) == .orderedAscending
            }
            .map(\.result)
    }

    public static func latin(_ value: String) -> String {
        if value.unicodeScalars.allSatisfy(\.isASCII) {
            return value.lowercased().replacingOccurrences(of: " ", with: "")
        }
        let transformed = value.applyingTransform(.toLatin, reverse: false) ?? value
        return transformed
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: " ", with: "")
            .lowercased()
    }

    public static func initials(_ value: String) -> String {
        // 非 ASCII 名称先转拉丁（拼音按空格分词），再走统一的 camelCase+分隔符切词，
        // 这样中文名的首字母串（微信读书 → wxds）与英文名（GoToFinder → gtf）同一条路径。
        let source = value.unicodeScalars.allSatisfy(\.isASCII)
            ? value
            : (value.applyingTransform(.toLatin, reverse: false) ?? value)
        let sourceASCII = source.unicodeScalars.allSatisfy(\.isASCII)
        return words(source)
            .compactMap { token in
                // ASCII 词不需要变音折叠：省掉每词一次 folding 分配。
                let folded = sourceASCII
                    ? token
                    : token.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                return folded.first.map(String.init)
            }
            .joined()
            .lowercased()
    }

    /// 查询字符是否按顺序出现在 target 里（子序列，不要求连续）。
    private static func isSubsequence(_ query: String, of target: String) -> Bool {
        guard !query.isEmpty else { return false }
        var index = target.startIndex
        for character in query {
            while index < target.endIndex, target[index] != character {
                index = target.index(after: index)
            }
            guard index < target.endIndex else { return false }
            index = target.index(after: index)
        }
        return true
    }

    /// 切词：分隔符（空白与 -_./）之外，还按 camelCase 边界断词
    /// （小写/数字后跟大写即新词），`QuickSearchController` → quick/search/controller。
    private static func words(_ value: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var previous: Character?

        func flush() {
            guard !current.isEmpty else { return }
            tokens.append(current.lowercased())
            current = ""
        }

        for character in value {
            if let scalar = character.unicodeScalars.first, wordSeparators.contains(scalar) {
                flush()
                previous = nil
                continue
            }
            if character.isUppercase,
               let previous,
               !previous.isUppercase,
               !current.isEmpty {
                flush()
            }
            current.append(character)
            previous = character
        }
        flush()
        return tokens.filter { !$0.isEmpty }
    }
}

/// 快速搜索的可测状态：扫描进行中不阻塞输入与上下选择。
public struct QuickSearchSession: Sendable {
    public private(set) var query = ""
    public private(set) var results: [QuickResult] = []
    public private(set) var isIndexing = false
    public private(set) var selectedIndex: Int?

    private var base: [QuickResult]
    private var scanned: [QuickResult] = []
    private var pendingScanCount = 0
    private var mode: QuickSearchMode = .defaultMode
    private var appOrder = AppLaunchOrder()

    public init(base: [QuickResult] = []) {
        self.base = base
        recompute(exclusions: ExclusionRules())
    }

    public var selected: QuickResult? {
        guard let selectedIndex, results.indices.contains(selectedIndex) else { return nil }
        return results[selectedIndex]
    }

    public mutating func update(query newQuery: String, exclusions: ExclusionRules) {
        // 换了查询就回到第一条，回车执行的必须是当前排第一的结果。
        if newQuery != query { selectedIndex = nil }
        query = newQuery
        recompute(exclusions: exclusions)
    }

    public mutating func setAppOrder(_ order: AppLaunchOrder, exclusions: ExclusionRules) {
        appOrder = order
        recompute(exclusions: exclusions)
    }

    public mutating func setMode(_ mode: QuickSearchMode, exclusions: ExclusionRules) {
        self.mode = mode
        recompute(exclusions: exclusions)
    }

    /// 目录扫描开始：已有结果继续显示，输入与导航不受影响。
    /// 空查询也会显示 indexing…（打开面板时扫描就开始了）。
    public mutating func beginScan() {
        pendingScanCount += 1
        isIndexing = true
    }

    public mutating func finishScan(_ extra: [QuickResult], exclusions: ExclusionRules) {
        var byPath = Dictionary(uniqueKeysWithValues: scanned.map { ($0.path, $0) })
        for result in extra {
            byPath[result.path] = result
        }
        scanned = Array(byPath.values)
        if pendingScanCount > 0 {
            pendingScanCount -= 1
        }
        isIndexing = pendingScanCount > 0
        recompute(exclusions: exclusions)
    }

    public mutating func moveSelection(by delta: Int) {
        guard !results.isEmpty else {
            selectedIndex = nil
            return
        }
        let current = selectedIndex ?? (delta > 0 ? -1 : results.count)
        let next = max(0, min(results.count - 1, current + delta))
        selectedIndex = next
    }

    private mutating func recompute(exclusions: ExclusionRules) {
        let previousPath = selected?.path
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var best: [String: (result: QuickResult, rank: Int)] = [:]
        for result in base + scanned {
            switch mode {
            case .folders:
                guard result.kind == .folder else { continue }
            case .applications:
                guard result.kind == .application else { continue }
            }
            guard !exclusions.isExcluded(path: result.path, isDirectory: true) else { continue }
            guard let rank = QuickSearch.rank(name: result.displayName, path: result.path,
                                              normalizedQuery: normalizedQuery,
                                              aliases: result.aliases) else {
                continue
            }
            if let existing = best[result.path] {
                if rank < existing.rank
                    || (rank == existing.rank && result.source.priority < existing.result.source.priority) {
                    best[result.path] = (result, rank)
                }
            } else {
                best[result.path] = (result, rank)
            }
        }
        let appOrder = self.appOrder
        results = best.values
            .sorted {
                if $0.rank != $1.rank { return $0.rank < $1.rank }
                let left = appOrder.position(of: $0.result.path)
                let right = appOrder.position(of: $1.result.path)
                if left != right { return left < right }
                if $0.result.source.priority != $1.result.source.priority {
                    return $0.result.source.priority < $1.result.source.priority
                }
                return $0.result.displayName.localizedStandardCompare($1.result.displayName) == .orderedAscending
            }
            .map(\.result)

        if let previousPath, let index = results.firstIndex(where: { $0.path == previousPath }) {
            selectedIndex = index
        } else {
            selectedIndex = results.isEmpty ? nil : 0
        }
    }
}
