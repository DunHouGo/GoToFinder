import Foundation

/// 自检/探针启动参数。发布版一律忽略：这些参数能让本进程用自己的辅助功能权限
/// 合成按键、读取别的 App 界面，本机任何程序都可以用 `open --args` 传进来。
/// 需要探针时用 debug 构建，或 `Scripts/build_app.sh --probes`。
enum ProbeArguments {
    static var all: [String] {
        #if DEBUG || GTF_PROBES
        return CommandLine.arguments
        #else
        return []
        #endif
    }
}
