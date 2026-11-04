import Foundation
import GoToFinderKit

/// “文件与文件夹访问（可选）”三态：已授权 / 未授权 / 未知。
/// 本机探针只能证明 sfl4 是否可读，无法区分“完全未授权”与“仅部分授权”，文案必须如实说明。
enum FilesAndFoldersStatusTests {
    static func register(_ suite: TestSuite) {
        suite.test("three states map from the real FDA probe") {
            try expectEqual(FilesAndFoldersStatus.detect(.granted), .granted)
            try expectEqual(FilesAndFoldersStatus.detect(.denied(code: 257)),
                            .notGranted(code: 257))
            try expectEqual(FilesAndFoldersStatus.detect(.unknown), .unknown)
            try expectEqual(FilesAndFoldersStatus.granted.isGranted, true)
            try expectEqual(FilesAndFoldersStatus.notGranted(code: 257).isGranted, false)
        }

        suite.test("optional copy states cost and benefit without pushing users to grant") {
            let text = FilesAndFoldersStatus.notGranted(code: 257).text(language: .zhHans)
            try expect(text.status.contains("未授权"), "状态必须是明确的三态之一")
            try expect(text.detail.contains("可选"), "必须标注可选: \(text.detail)")
            try expect(text.detail.contains("Finder 收藏"), "写清代价: \(text.detail)")
            try expect(text.detail.contains("跳转功能不受影响"), "写清收益边界: \(text.detail)")
            try expect(text.note.contains("无法区分"), "如实说明无法区分部分授权: \(text.note)")
            try expect(text.note.contains("未完全授权"), "统一按未完全授权处理: \(text.note)")
        }

        suite.test("granted copy still marks the permission optional") {
            let text = FilesAndFoldersStatus.granted.text(language: .zhHans)
            try expectEqual(text.status, "已授权")
            try expect(text.detail.contains("可选"), "已授权也不引导无脑授权: \(text.detail)")
            let english = FilesAndFoldersStatus.unknown.text(language: .en)
            try expectEqual(english.status, "Unknown")
            try expect(english.detail.lowercased().contains("optional"), english.detail)
        }
    }
}
