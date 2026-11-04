import Foundation
import GoToFinderKit

/// 侧边栏行路径与目标路径的比较口径：必须能识别卷别名、大小写、符号链接。
enum PathCanonicalTests {
    static func register(_ suite: TestSuite) {
        suite.test("bare volume name is the same folder as /Volumes/name") {
            try expect(PathCanonical.isSame("/Volumes/MacApps", "MacApps"),
                       "/Volumes/MacApps 与裸卷名 MacApps 必须是同一目录")
            try expect(PathCanonical.isSame("/Volumes/MacApps/dev/MiniDCC", "/Volumes/MacApps/dev/MiniDCC/"),
                       "尾斜杠不影响比较")
        }

        suite.test("case and symlinks are normalized") {
            try expect(PathCanonical.isSame("/Users/dunhou/Desktop", "/users/dunhou/desktop"),
                       "路径大小写不敏感")
            try expect(PathCanonical.isSame("/tmp", "/private/tmp"),
                       "/tmp 与 /private/tmp 是同一个目录")
            try expect(PathCanonical.isSame("~/dev/../dev/A", NSHomeDirectory() + "/dev/A"),
                       "~ 与相对段必须展开")
        }

        suite.test("different folders are not conflated") {
            try expect(!PathCanonical.isSame("/tmp/a/Foo", "/tmp/b/Foo"),
                       "同名不同父目录不能判等")
            try expect(!PathCanonical.isSame("/Volumes/MacApps", "/Volumes/Shared"),
                       "不同卷不能判等")
        }
    }
}
