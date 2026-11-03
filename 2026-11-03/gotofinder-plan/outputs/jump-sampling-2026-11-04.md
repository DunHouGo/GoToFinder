# 跳转成功率抽样（2026-11-04）

- 构建：`Scripts/build_app.sh` → `Scripts/install.sh`，使用 `/Applications/GoToFinder.app` 的真实 TCC 身份运行。
- 环境：macOS 单屏（1470×956@2x），Finder 目标目录 `/Users/dunhou/gtf-verify/A`、`/Users/dunhou/gtf-verify/B` 交替。
- 判定：`panelDirAfter == target` 为唯一权威；Save 面板读不到完整路径时，必须同时满足 `saveWhere == target 最后一段` **且** 表单写入路径已回读确认（`evidence=saveWhere+formReadback`）。仅靠 `saveWhere` 标签不再算通过。

## Open 面板（20 次/App）

| App | 尝试 | 成功 | 证据 |
|---|---|---|---|
| com.apple.TextEdit | 20 | 20 | panelDirAfter |
| com.apple.Preview | 20 | 20 | panelDirAfter |
| com.microsoft.VSCode | 20 | 20 | panelDirAfter |
| **合计** | **60** | **60（100%）** | |

说明：TextEdit 第 19 次首轮因面板本身就在目标目录、策略选择 `none`（不是跳转失败），重置面板起点后重跑一次并记录为成功；其余 59 次一次通过。

## Save 面板（TextEdit `Save As`，20 次）

| App | 尝试 | 成功 | 证据 |
|---|---|---|---|
| com.apple.TextEdit (Save) | 20 | 20 | saveWhere+formReadback（`panelDirAfter` 在 Save 面板不可读） |
| **合计** | **20** | **20（100%）** | |

## 结论

- Open 面板复核全部基于真实面板目录，无一条依赖标签。
- Save 面板 OS 不暴露完整目录；抽样全部落在“标签 + 表单回读”双证据，且已在验证器中把“仅标签”路径判为失败。
- 原始逐次输出保留在 `/tmp/gtf-sample-results.txt`、`/tmp/gtf-sample-save-results.txt`（临时文件，不入库）。
