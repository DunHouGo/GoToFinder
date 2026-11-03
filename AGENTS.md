# GoToFinder 开发规则

## TDD：先红后绿，不允许“改完再补测试”

每一个行为改动（新功能、bug 修复、交互调整）都必须按下面的顺序做，并在交付报告里留下证据：

1. **先写一条会失败的测试**。用例放在 `Tests/GoToFinderKitTests/`，纯逻辑抽到 `Sources/GoToFinderKit/`。
   如果被测对象还不存在，编译错误也是红灯，但必须贴出真实输出。
2. **跑出红灯**，把失败输出原样贴进报告。失败信息必须能定位：
   - 用例名可单独筛：`./Scripts/check.sh --list` / `./Scripts/check.sh --filter SomeCase`
   - 断言自带 expected/actual，例如 `expected 3, got 2  [FooTests.swift:12]`
3. **再实现到通过**。不要为了让测试过而改测试的语义；测试写错了（例如参数写反）要单独说明。
4. **最后跑闸门**：`./Scripts/check.sh`（`swift build` + 全量测试）。失败即非零退出。
5. 报告里每个改动至少一组 “失败输出 → 通过输出”。没有红→绿证据的改动视为未完成。

禁止：先改实现、跑通后再补一个“事后测试”来冒充 TDD。发现这种情况会被要求重做。

## 唯一闸门

```bash
./Scripts/check.sh
```

它做两件事：`swift build`，然后 `swift run GoToFinderKitTests`。任一步失败立即非零退出，
输出最后一行是 `CHECK FAILED: ...` 或 `CHECK PASSED: build + all tests`。

定位单条用例：

```bash
./Scripts/check.sh --list                     # 列出 suite.case
./Scripts/check.sh --filter OverlayState      # 只跑名字里含 OverlayState 的用例
./Scripts/check.sh --filter "OverlayState.retry moves failure to loading"
```

## 红线（改动必须保持）

- 跳转成功与否只看 `panelDirAfter == target`。侧边栏零表单路径失败必须回退到 ⌘⇧G 表单，
  回退后的结果同样要复核目录。
- 不为了视觉牺牲响应：改完跑
  `swift run GoToFinder --bench-panels --iterations 20`，p50 ≤ 75ms、p95 ≤ 110ms；
  超出必须在报告里说明原因。
- `/Applications` 安装版必须同步更新：`Scripts/build_app.sh` → `Scripts/install.sh`。
  用户日常使用的是安装版，不能只留 `dist/`。

## 测试框架

本机只有 Command Line Tools，没有 XCTest。测试是自建 runner：

- `suite("Name")` + `suite.test("case name") { ... }`
- 断言：`expect` / `expectEqual` / `expectNil` / `expectNotNil` /
  `expectGreaterThanOrEqual` / `expectLessThanOrEqual`
- 新增 suite 后要在 `Tests/GoToFinderKitTests/main.swift` 里注册。
- AppKit / SwiftUI 依赖的部分不放进 Kit；把可测逻辑（状态机、排序、键盘落点、菜单项、
  几何布局）抽到 `GoToFinderKit`，App 层只做接线。
