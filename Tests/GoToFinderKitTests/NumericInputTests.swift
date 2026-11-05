import Foundation
import GoToFinderKit

/// 数值设置项（时效分钟、横栏间距）的输入框/滑竿纯逻辑：
/// 解析、步长对齐、越界回退、提交时机。UI 只负责把结果带回 @AppStorage。
enum NumericInputTests {
    static func register(_ suite: TestSuite) {
        suite.test("text accepts plain integers inside the range") {
            try expectEqual(NumericInput.parse("30", in: 1...1440), 30, "30 min")
            try expectEqual(NumericInput.parse(" 1440 ", in: 1...1440), 1440, "trimmed upper bound")
            try expectEqual(NumericInput.parse("0", in: 0...16), 0, "zero gap")
        }

        suite.test("text rejects empty, non numeric, negative and out of range") {
            try expectNil(NumericInput.parse("", in: 1...1440), "empty")
            try expectNil(NumericInput.parse("   ", in: 1...1440), "whitespace only")
            try expectNil(NumericInput.parse("abc", in: 1...1440), "letters")
            try expectNil(NumericInput.parse("-5", in: 1...1440), "negative")
            try expectNil(NumericInput.parse("99999", in: 1...1440), "above upper bound")
            try expectNil(NumericInput.parse("17", in: 0...16), "gap above upper bound")
            try expectNil(NumericInput.parse("1.5", in: 1...1440), "decimal")
            try expectNil(NumericInput.parse("30abc", in: 1...1440), "trailing letters")
        }

        suite.test("slider values snap to the step and stay inside the range") {
            try expectEqual(NumericInput.commit(fromSlider: 31.9, step: 5, in: 1...1440), 30, "round down")
            try expectEqual(NumericInput.commit(fromSlider: 33.1, step: 5, in: 1...1440), 35, "round up")
            try expectEqual(NumericInput.commit(fromSlider: 1441, step: 5, in: 1...1440), 1440, "clamp high")
            try expectEqual(NumericInput.commit(fromSlider: -3, step: 1, in: 0...16), 0, "clamp low")
            try expectEqual(NumericInput.commit(fromSlider: 16.4, step: 1, in: 0...16), 16, "gap high")
        }

        suite.test("slider drags commit only after the drag ends") {
            try expect(!NumericInput.shouldCommit(isDragging: true), "drag in progress must not write defaults")
            try expect(NumericInput.shouldCommit(isDragging: false), "drag end commits once")
        }

        suite.test("rejected text falls back to the last committed value") {
            try expectEqual(NumericInput.resolvedText("abc", in: 1...1440, fallback: 30), 30, "letters revert")
            try expectEqual(NumericInput.resolvedText("99999", in: 1...1440, fallback: 30), 30, "overflow revert")
            try expectEqual(NumericInput.resolvedText("", in: 1...1440, fallback: 30), 30, "empty revert")
            try expectEqual(NumericInput.resolvedText("45", in: 1...1440, fallback: 30), 45, "valid commit")
        }
    }
}
