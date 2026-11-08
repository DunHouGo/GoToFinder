import Foundation
import GoToFinderKit

/// 浮层表面背景不透明度：默认值必须等于当前观感；
/// 下限由正文/次要文字的对比度反算（深色与浅色各一套，Increase Contrast 更高），
/// 任何低于下限的值都在提交前被夹到最小值。
enum OverlaySurfaceOpacityTests {
    static func register(_ suite: TestSuite) {
        suite.test("default opacity keeps the current surface tokens") {
            for tone in OverlaySurfaceTone.allCases {
                for increased in [false, true] {
                    let current = OverlaySurfaceStyle.tokens(tone: tone,
                                                             increaseContrast: increased)
                    let scaled = OverlaySurfaceStyle.tokens(
                        tone: tone, increaseContrast: increased,
                        surfaceOpacity: OverlaySurfaceOpacity.defaultValue)
                    try expectEqual(scaled, current,
                                    "\(tone.rawValue)/contrast=\(increased) 默认不得改变观感")
                }
            }
        }

        suite.test("opacity inside the allowed range is kept") {
            let darkMin = OverlaySurfaceOpacity.minimum(tone: .dark, increaseContrast: false)
            let lightMin = OverlaySurfaceOpacity.minimum(tone: .light, increaseContrast: false)
            try expectEqual(OverlaySurfaceOpacity.clamped(1, tone: .dark,
                                                          increaseContrast: false),
                            1, accuracy: 0.0001, "上限")
            try expectEqual(OverlaySurfaceOpacity.clamped(darkMin + 0.05, tone: .dark,
                                                          increaseContrast: false),
                            darkMin + 0.05, accuracy: 0.0001, "深色范围内不夹")
            try expectEqual(OverlaySurfaceOpacity.clamped(lightMin + 0.05, tone: .light,
                                                          increaseContrast: false),
                            lightMin + 0.05, accuracy: 0.0001, "浅色范围内不夹")
        }

        suite.test("opacity below the computed minimum is clamped up") {
            for tone in OverlaySurfaceTone.allCases {
                for increased in [false, true] {
                    let minimum = OverlaySurfaceOpacity.minimum(tone: tone,
                                                                increaseContrast: increased)
                    try expectGreaterThan(minimum, 0.5,
                                          "\(tone.rawValue)/contrast=\(increased) 下限应明显高于 0")
                    try expectEqual(OverlaySurfaceOpacity.clamped(0.05, tone: tone,
                                                                  increaseContrast: increased),
                                    minimum, accuracy: 0.0001,
                                    "\(tone.rawValue)/contrast=\(increased) 越界必须夹到最小值")
                }
            }
        }

        suite.test("dark and light appearances need different minimums") {
            let dark = OverlaySurfaceOpacity.minimum(tone: .dark, increaseContrast: false)
            let light = OverlaySurfaceOpacity.minimum(tone: .light, increaseContrast: false)
            try expect(dark != light, "深色 \(dark) 与浅色 \(light) 不应共用同一个下限")
        }

        suite.test("increase contrast raises the minimum for both tones") {
            for tone in OverlaySurfaceTone.allCases {
                let normal = OverlaySurfaceOpacity.minimum(tone: tone, increaseContrast: false)
                let strong = OverlaySurfaceOpacity.minimum(tone: tone, increaseContrast: true)
                try expectGreaterThan(strong, normal,
                                      "\(tone.rawValue) Increase Contrast 下限必须更高：\(strong) > \(normal)")
            }
        }

        suite.test("minimum opacity keeps body and secondary text above 4.5:1") {
            for tone in OverlaySurfaceTone.allCases {
                let minimum = OverlaySurfaceOpacity.minimum(tone: tone, increaseContrast: false)
                let ratio = OverlaySurfaceOpacity.contrast(at: minimum, tone: tone,
                                                           increaseContrast: false)
                try expectGreaterThanOrEqual(ratio, 4.5,
                                             "\(tone.rawValue) 在下限 \(minimum) 时对比度 \(ratio)")
            }
        }

        suite.test("increase contrast minimum keeps text above 7:1") {
            for tone in OverlaySurfaceTone.allCases {
                let minimum = OverlaySurfaceOpacity.minimum(tone: tone, increaseContrast: true)
                let ratio = OverlaySurfaceOpacity.contrast(at: minimum, tone: tone,
                                                           increaseContrast: true)
                try expectGreaterThanOrEqual(ratio, 7,
                                             "\(tone.rawValue) 增强对比度下限 \(minimum) 时 \(ratio)")
            }
        }

        suite.test("percent conversion rounds and clamps to the slider range") {
            try expectEqual(OverlaySurfaceOpacity.percent(1), 100, "100%")
            try expectEqual(OverlaySurfaceOpacity.percent(0.856), 86, "四舍五入")
            try expectEqual(OverlaySurfaceOpacity.percent(0.1), 50, "低于滑块范围夹到 50")
            try expectEqual(OverlaySurfaceOpacity.opacity(percent: 100), 1, accuracy: 0.0001)
            try expectEqual(OverlaySurfaceOpacity.opacity(percent: 50), 0.5, accuracy: 0.0001)
        }
    }
}
