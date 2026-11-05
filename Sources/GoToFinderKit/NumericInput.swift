import Foundation

/// 数值设置项（滑竿 + 输入框）的纯逻辑：
/// 文本解析、步长对齐、越界回退、提交时机。放在 Kit 里以便单测覆盖边界。
public enum NumericInput {
    /// 输入框文本 → 合法整数。空串、非数字（含小数/尾随字母）、负数、越界一律返回 `nil`，
    /// 由调用方回退到上一个有效值并给出可见反馈，而不是静默夹取或写坏值。
    public static func parse(_ raw: String, in range: ClosedRange<Int>) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let body = trimmed.hasPrefix("-") || trimmed.hasPrefix("+")
            ? String(trimmed.dropFirst())
            : trimmed
        guard !body.isEmpty, body.allSatisfy({ $0.isNumber }), body.allSatisfy({ $0.isASCII }) else {
            return nil
        }
        guard let value = Int(trimmed), range.contains(value) else { return nil }
        return value
    }

    /// 滑竿拖动值 → 对齐步长并夹取到区间。滑竿松手时才调用，避免拖动中途写 UserDefaults。
    public static func commit(fromSlider value: Double, step: Int, in range: ClosedRange<Int>) -> Int {
        let step = max(1, step)
        let snapped = Int((value / Double(step)).rounded()) * step
        return min(max(snapped, range.lowerBound), range.upperBound)
    }

    /// 拖动过程中不提交，松手（`isDragging == false`）提交一次。
    public static func shouldCommit(isDragging: Bool) -> Bool {
        !isDragging
    }

    /// 输入框提交结果：合法则采用，非法则回退到上一个有效值。
    public static func resolvedText(_ raw: String, in range: ClosedRange<Int>, fallback: Int) -> Int {
        parse(raw, in: range) ?? fallback
    }
}
