#!/usr/bin/env swift
// 生成 App 图标（Finder 蓝文件夹 + 跳转箭头），并打包成 .icns。
// 用法: swift Scripts/make_icon.swift <out.icns>
// 不依赖外部素材；构建脚本每次都会重新生成，保证 Contents/Resources 里一定有图标。
import AppKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    print("usage: swift Scripts/make_icon.swift <out.icns>")
    exit(2)
}
let output = URL(fileURLWithPath: arguments[1])
let fileManager = FileManager.default
let iconset = output.deletingPathExtension().appendingPathExtension("iconset")
try? fileManager.removeItem(at: iconset)
try fileManager.createDirectory(at: iconset, withIntermediateDirectories: true)

/// 按像素尺寸直接绘制，避免缩放带来的模糊。
func render(pixels: Int) -> Data {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                     pixelsWide: pixels, pixelsHigh: pixels,
                                     bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: rep) else {
        fatalError("无法创建 \(pixels)px 位图")
    }
    let size = CGFloat(pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let ctx = context.cgContext
    ctx.setShouldAntialias(true)
    ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

    // macOS 风格圆角方块（不是满幅矩形，留出透明边距）。
    let inset = size * 0.085
    let square = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = square.width * 0.225
    let squircle = CGPath(roundedRect: square, cornerWidth: radius, cornerHeight: radius, transform: nil)

    let top = CGColor(red: 0.31, green: 0.58, blue: 0.99, alpha: 1.0)
    let bottom = CGColor(red: 0.08, green: 0.33, blue: 0.83, alpha: 1.0)
    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: [top, bottom] as CFArray,
                                 locations: [0, 1]) {
        ctx.saveGState()
        ctx.addPath(squircle)
        ctx.clip()
        ctx.drawLinearGradient(gradient,
                               start: CGPoint(x: square.minX, y: square.maxY),
                               end: CGPoint(x: square.maxX, y: square.minY),
                               options: [])
        ctx.restoreGState()
    }

    // 白色文件夹：标签页 + 主体。
    let folderX = square.minX + square.width * 0.17
    let folderW = square.width * 0.66
    let folderH = square.height * 0.40
    let folderY = square.minY + square.height * 0.27
    let corner = square.width * 0.055
    let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
    ctx.setFillColor(white)
    let tab = CGRect(x: folderX, y: folderY + folderH - corner,
                     width: folderW * 0.46, height: square.height * 0.13 + corner)
    ctx.addPath(CGPath(roundedRect: tab, cornerWidth: corner, cornerHeight: corner, transform: nil))
    ctx.fillPath()
    let body = CGRect(x: folderX, y: folderY, width: folderW, height: folderH)
    ctx.addPath(CGPath(roundedRect: body, cornerWidth: corner, cornerHeight: corner, transform: nil))
    ctx.fillPath()

    // 文件夹里的跳转箭头（蓝色，与背景同色系）。
    let arrow = CGColor(red: 0.09, green: 0.36, blue: 0.88, alpha: 1.0)
    ctx.setFillColor(arrow)
    let centerY = folderY + folderH * 0.48
    let shaftW = folderW * 0.44
    let shaftH = folderH * 0.20
    let shaftX = square.midX - shaftW * 0.56
    ctx.addPath(CGPath(roundedRect: CGRect(x: shaftX, y: centerY - shaftH / 2,
                                           width: shaftW, height: shaftH),
                       cornerWidth: shaftH * 0.22, cornerHeight: shaftH * 0.22, transform: nil))
    let headW = folderH * 0.44
    let headH = folderH * 0.56
    let headPath = CGMutablePath()
    headPath.move(to: CGPoint(x: shaftX + shaftW, y: centerY + headH / 2))
    headPath.addLine(to: CGPoint(x: shaftX + shaftW + headW, y: centerY))
    headPath.addLine(to: CGPoint(x: shaftX + shaftW, y: centerY - headH / 2))
    headPath.closeSubpath()
    ctx.addPath(headPath)
    ctx.fillPath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

// iconutil 要求的固定文件名（1x / 2x）。
let variants: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]
for (name, pixels) in variants {
    try render(pixels: pixels).write(to: iconset.appendingPathComponent(name))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0, fileManager.fileExists(atPath: output.path) else {
    print("FAIL: iconutil 退出码 \(iconutil.terminationStatus)")
    exit(1)
}
print("icon: \(output.path) (\(variants.map { $0.1 }.max()!)px max)")
