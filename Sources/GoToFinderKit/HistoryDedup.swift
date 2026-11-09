import Foundation

/// `path_key` 历史脏数据的合并计划（纯逻辑，不碰数据库）。
///
/// 旧版在大小写敏感卷上也把键折叠成小写，同一条目录因此可能留下两行：
/// 一行旧键、一行保留大小写的新键。这里只负责判断“哪些行其实是同一条目录”，
/// 以及保留哪一行；真正的备份/移动访问记录/删除由 `SQLiteStore` 执行。
public enum HistoryDedup {
    public struct Row: Equatable, Sendable {
        public let id: Int64
        public let path: String
        public let pathKey: String
        public let volumeUUID: String
        public let visits: Int
        public let createdAt: Int64

        public init(id: Int64, path: String, pathKey: String, volumeUUID: String,
                    visits: Int, createdAt: Int64) {
            self.id = id
            self.path = path
            self.pathKey = pathKey
            self.volumeUUID = volumeUUID
            self.visits = visits
            self.createdAt = createdAt
        }
    }

    public struct Group: Equatable, Sendable {
        public let keeper: Int64
        public let losers: [Int64]

        public init(keeper: Int64, losers: [Int64]) {
            self.keeper = keeper
            self.losers = losers
        }
    }

    /// 按“目录真实身份”分组：路径规范化后的结果就是身份。
    /// 卷 UUID 不同的行属于不同卷上的同名路径，不合并；空 UUID 是旧数据占位，
    /// 只有在同一身份下恰好存在一个真实卷时才并入它。
    public static func plan(rows: [Row],
                            caseSensitivity: PathCaseSensitivity = .volume) -> [Group] {
        var byIdentity: [String: [Row]] = [:]
        for row in rows {
            let identity = PathKey.normalize(row.path, caseSensitivity: caseSensitivity)
            byIdentity[identity, default: []].append(row)
        }

        var groups: [Group] = []
        for (identity, bucket) in byIdentity where bucket.count > 1 {
            var byVolume: [String: [Row]] = [:]
            var legacy: [Row] = []
            for row in bucket {
                if row.volumeUUID.isEmpty {
                    legacy.append(row)
                } else {
                    byVolume[row.volumeUUID, default: []].append(row)
                }
            }
            if byVolume.count == 1, let uuid = byVolume.keys.first {
                byVolume[uuid]! += legacy
                legacy = []
            }
            for volumeRows in byVolume.values where volumeRows.count > 1 {
                groups.append(makeGroup(volumeRows, identity: identity))
            }
            // 多个真实卷并存时无法判断旧行属于谁，只能在旧行彼此之间合并。
            if legacy.count > 1 {
                groups.append(makeGroup(legacy, identity: identity))
            }
        }
        return groups.sorted { $0.keeper < $1.keeper }
    }

    /// 保留 visits 最多的行；visits 相同则优先键已经是规范值的行，再按 id 取早的那条。
    private static func makeGroup(_ rows: [Row], identity: String) -> Group {
        let sorted = rows.sorted { lhs, rhs in
            if lhs.visits != rhs.visits { return lhs.visits > rhs.visits }
            let lhsCanonical = lhs.pathKey == identity
            let rhsCanonical = rhs.pathKey == identity
            if lhsCanonical != rhsCanonical { return lhsCanonical }
            return lhs.id < rhs.id
        }
        return Group(keeper: sorted[0].id, losers: sorted.dropFirst().map(\.id).sorted())
    }
}
