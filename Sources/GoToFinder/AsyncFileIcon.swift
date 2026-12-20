import AppKit
import SwiftUI

/// 文件/目录图标异步缓存：避免在 SwiftUI body 评估期间同步调用
/// `NSWorkspace.shared.icon(forFile:)` 阻塞主线程（大历史或挂载网络卷/休眠外置盘）。
@MainActor
final class FileIconCache {
    static let shared = FileIconCache()

    private let cache = NSCache<NSString, NSImage>()
    private var inFlight: Set<String> = []
    private var waiters: [String: [(NSImage) -> Void]] = [:]
    private let worker = DispatchQueue(label: "com.gotofinder.icon-loader",
                                       qos: .userInitiated,
                                       attributes: .concurrent)

    private init() {
        cache.countLimit = 512
    }

    func cachedIcon(for path: String) -> NSImage? {
        cache.object(forKey: path as NSString)
    }

    func loadIcon(for path: String, completion: @escaping @MainActor (NSImage) -> Void) {
        guard !path.isEmpty else { return }
        if let cached = cache.object(forKey: path as NSString) {
            completion(cached)
            return
        }
        waiters[path, default: []].append(completion)
        guard !inFlight.contains(path) else { return }
        inFlight.insert(path)

        worker.async { [weak self] in
            let icon = NSWorkspace.shared.icon(forFile: path)
            // 拷贝出独立尺寸位图属性，避免跨线程/主线程绘制时重复解码。
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.cache.setObject(icon, forKey: path as NSString)
                self.inFlight.remove(path)
                let callbacks = self.waiters.removeValue(forKey: path) ?? []
                for callback in callbacks {
                    callback(icon)
                }
            }
        }
    }
}

/// 异步渲染真实文件/目录图标：命中缓存立即显示，未命中先渲染轻量 SF Symbol 占位。
struct AsyncFileIcon: View {
    let path: String
    let size: CGFloat
    var fallbackSystemName: String = "folder.fill"
    var fallbackColor: Color = .orange

    @State private var loadedImage: NSImage?
    @State private var loadedPath: String?

    var body: some View {
        let image = FileIconCache.shared.cachedIcon(for: path)
            ?? (loadedPath == path ? loadedImage : nil)
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
            } else {
                Image(systemName: fallbackSystemName)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(fallbackColor)
                    .padding(size * 0.08)
            }
        }
        .frame(width: size, height: size)
        .task(id: path) {
            if let cached = FileIconCache.shared.cachedIcon(for: path) {
                loadedPath = path
                loadedImage = cached
                return
            }
            let targetPath = path
            FileIconCache.shared.loadIcon(for: targetPath) { image in
                guard path == targetPath else { return }
                loadedPath = targetPath
                loadedImage = image
            }
        }
    }
}
