import Foundation
import GoToFinderKit

/// 剪贴板路径识别与“每次剪贴板内容只询问一次”的策略。
enum ClipboardPathTests {
    static func register(_ suite: TestSuite) {
        suite.test("parse accepts an absolute path and trims quotes/whitespace") {
            try expectEqual(ClipboardPath.parse(text: "  \"/Users/demo/My Project\"\n"),
                            "/Users/demo/My Project", "带引号与空白")
            try expectEqual(ClipboardPath.parse(text: "/Users/demo/Documents"),
                            "/Users/demo/Documents", "普通绝对路径")
        }

        suite.test("parse expands tilde and decodes file URLs") {
            try expectEqual(ClipboardPath.parse(text: "~/Documents"),
                            NSHomeDirectory() + "/Documents", "波浪号展开")
            try expectEqual(ClipboardPath.parse(text: "file:///Users/demo/My%20Project"),
                            "/Users/demo/My Project", "file URL 百分号解码")
        }

        suite.test("parse picks the first valid path from multiple lines") {
            try expectEqual(ClipboardPath.parse(text: "not a path\nfile:///Users/demo/Downloads"),
                            "/Users/demo/Downloads", "跳过无效行")
            try expectNil(ClipboardPath.parse(text: "file://example.com/remote"), "远程 file URL")
        }

        suite.test("parse rejects non-path clipboard text") {
            try expectNil(ClipboardPath.parse(text: ""), "空文本")
            try expectNil(ClipboardPath.parse(text: "   \n  "), "纯空白")
            try expectNil(ClipboardPath.parse(text: "relative/path"), "相对路径")
            try expectNil(ClipboardPath.parse(text: "https://example.com/a/b"), "网址")
            try expectNil(ClipboardPath.parse(text: "hello world"), "普通文本")
        }

        suite.test("directory resolves files to their parent folder") {
            try expectEqual(ClipboardPath.directory(for: "/Users/demo/a.txt", isDirectory: false),
                            "/Users/demo", "文件 -> 所在文件夹")
            try expectEqual(ClipboardPath.directory(for: "/Users/demo/Documents/", isDirectory: true),
                            "/Users/demo/Documents", "文件夹 -> 自身")
        }

        suite.test("prompt policy asks once per clipboard change") {
            var policy = ClipboardPathPromptPolicy()
            try expect(policy.shouldPrompt(changeCount: 5), "首次应询问")
            policy.beginPrompt()
            try expect(!policy.shouldPrompt(changeCount: 5), "弹窗期间不重复询问")
            policy.endPrompt(changeCount: 5)
            try expect(!policy.shouldPrompt(changeCount: 5), "内容未变化不再询问")
            try expect(policy.shouldPrompt(changeCount: 6), "剪贴板变化后重新询问")
        }

        suite.test("prompt policy remembers a dismissed clipboard") {
            var policy = ClipboardPathPromptPolicy()
            policy.beginPrompt()
            policy.endPrompt(changeCount: 9)
            try expect(!policy.shouldPrompt(changeCount: 9), "取消后同一内容不再打扰")
            try expect(policy.shouldPrompt(changeCount: 10), "新内容重新询问")
        }
    }
}
