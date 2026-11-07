import CoreGraphics

/// 菜单栏图标的尺寸规则：高度统一到系统状态项的 18pt 惯例，宽度等比换算。
/// 只做等比缩放（`scale` 同时作用于宽高），避免把图标拉成细条或压扁。
public enum StatusItemIconSizing {
    /// 状态项图标目标高度；菜单栏厚度 22pt 时图标留 2pt 上下呼吸位。
    public static let targetHeight: CGFloat = 18
    /// 宽度上限，防止极端宽高比的符号把状态项撑得过宽；超限时整体缩小并保持比例。
    public static let maxWidth: CGFloat = 28
    /// 无效尺寸（0、负数、NaN）的回退值，保证状态项永远有内容。
    public static let fallback = CGSize(width: 18, height: 18)

    public static func size(for original: CGSize) -> CGSize {
        guard original.width > 0, original.height > 0,
              original.width.isFinite, original.height.isFinite else {
            return fallback
        }
        let scale = min(targetHeight / original.height, maxWidth / original.width)
        return CGSize(width: original.width * scale, height: original.height * scale)
    }
}
