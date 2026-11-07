import CoreGraphics

/// 菜单栏图标尺寸：遵循 Apple 状态项规范的 18×18pt 正方形画布。
/// 源图无论什么比例，都只能放进这个正方形里等比 aspect-fit（居中、不拉伸、不裁切）。
public enum StatusItemIconSizing {
    /// 画布边长：系统状态项图标的 18pt 惯例（菜单栏厚度 22pt，上下各留 2pt）。
    public static let side: CGFloat = 18
    /// 正方形画布。
    public static let square = CGSize(width: side, height: side)

    /// 任何源图都归一化到同一个正方形画布；源图比例只影响画布内部怎么画，不参与画布尺寸计算。
    public static func size(for original: CGSize) -> CGSize {
        square
    }

    /// 源内容等比放进正方形后所占的矩形：取宽高两个方向约束的较小比例，再居中。
    /// 无效尺寸（0、负数、NaN）直接铺满画布，保证状态项永远有内容。
    public static func fittedRect(for content: CGSize) -> CGRect {
        guard content.width > 0, content.height > 0,
              content.width.isFinite, content.height.isFinite else {
            return CGRect(origin: .zero, size: square)
        }
        let scale = min(side / content.width, side / content.height)
        let width = content.width * scale
        let height = content.height * scale
        return CGRect(x: (side - width) / 2, y: (side - height) / 2,
                      width: width, height: height)
    }
}
