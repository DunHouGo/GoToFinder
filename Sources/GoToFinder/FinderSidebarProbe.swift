import Foundation
import GoToFinderKit

/// `--probe-finder-sidebar`：在安装版身份下实测能否读 Finder 收藏 sfl4，
/// 打印字节数、条目数、每条名称与解析出的路径、FDA 状态与真实错误码。
/// 退出码：0 = 已授权且解析成功；2 = 缺完全磁盘访问；3 = 其它读取/解析失败。
enum FinderSidebarProbe {
    static func run() -> Int32 {
        let url = FinderSidebarSource.defaultURL()
        print("path=\(url.path)")
        if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) {
            let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
            let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
            print("stat size=\(size) mode=\(String(format: "0%o", mode))")
        } else {
            print("stat unavailable")
        }

        let result = FinderSidebarSource.read(url: url)
        let fda = FDAStatus.detect(result)
        print("fda=\(fda.isGranted) status=\(fda.text(language: .zhHans).status)")

        switch result {
        case .loaded(let entries):
            let bytes = (try? Data(contentsOf: url))?.count ?? 0
            print("read bytes=\(bytes) entries=\(entries.count)")
            for (index, entry) in entries.enumerated() {
                print("  [\(index)] name=\(entry.name) posix=\(entry.path) "
                    + "exists=\(FileManager.default.fileExists(atPath: entry.path))")
            }
            print("SUMMARY fda=granted entries=\(entries.count)")
            return 0
        case .failed(let failure):
            print("read failed \(failure.displayReason) permissionDenied=\(failure.isPermissionDenied)")
            print("SUMMARY fda=granted:false reason=\(failure.displayReason)")
            return failure.isPermissionDenied ? 2 : 3
        }
    }
}
