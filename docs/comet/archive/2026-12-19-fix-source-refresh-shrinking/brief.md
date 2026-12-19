# 目标

修复 Sileo 2.5.1-24 中「越刷新软件源越少、点刷新所有软件源也恢复不了」的问题。

## 真机取证结论（2026-12-19，iPhone 15 Pro Max / iOS 17.1 / roothide，Sileo 2.5.1-24）

- 触发路径：Sources 页 → 右上角 Refresh → Refresh All Sources（「刷新所有软件源」）。
- 默认并发：`effectiveRefreshConcurrency` 前台取 `processorCount × 2 × 2`（本机 6 核 = 24 个源并发），每个源在阶段 1 同时下载 `Release` 与首选 `Packages` 索引，最多约 48 条并发连接。
- 超时判定：`RepoRefreshCoordinator` 用 `RepoRefreshScheduler` 判定停滞；会话的“活动”只来自下载进度回调，建立连接/TLS/等待响应期间没有任何活动回调。空闲达到 `kill = max(timeoutSeconds, 5)`（本机超时设置为 20 秒）即被取消，并归类为 `timeout`（“Timed out waiting for Release from …”）。取消与正常完成的边界就在 20 秒处（日志可见 20.44 秒被取消、20.52 秒完成）。
- 在 Auto 并发（24）下执行一次「刷新所有软件源」（227 个源）：3 分 50 秒结束，仅 32 个成功，195 个因 20 秒超时被取消；用设备 shell 单独请求同一批源基本都能立即返回 200，说明超时是刷新自身并发过高造成的，而不是源失效。
- 自动禁用：设备设置中「Auto Disable on Timeouts」已开启、「Auto Disable After Timeouts」= 1。一次超时即把源标记为 `autoTimeout`，清空 `packageDict` 并从 Sources 列表隐藏（只能在 Source Management → Disabled Sources 看到）。取证前设备上 227 个源中 196 个处于禁用状态，Sources 列表只剩 1 个源。
- 再次点击「刷新所有软件源」会重新尝试自动禁用的源（`refreshAllCandidateRepoList` 只排除手动禁用），但同样以 24 并发运行，仍然大面积超时，单轮只恢复约 32 个源，因此源越刷越少。
- 对照实验：把设置页并发临时改为 6 后执行「刷新所有软件源」，1 分 47 秒结束，196/227 个源刷新成功并自动恢复；其余 31 个为 11 个 404/410、11 个网络/SSL、4 个内容损坏、1 个 CDN 不一致、4 个超时。恢复 Auto 后问题可复现。实验结束后已把设备并发设置恢复为 Auto。
- 与参考项目 Irisin（`~/Downloads/Irisin`，`Packages/AptRepository`）对比：Irisin `UpdateSchedule.Limits()` 默认 `base = 4`、`hardMax = 12`、`stall = 8s`、`kill = 25s`、`total = 90s`；`RepositoryCenter+Downloader.swift` 在响应头到达时立即调用 `networking.activity()`，接收 body 期间每约 1 秒上报一次，配合 CPU 阶段 `beating` 心跳（`DownloadWatchdogTests` 验证：挂起/中途停滞会被取消，慢速持续下载完整保留）。本项目的 `RepoRefreshScheduler.Limits` 结构体默认值与 Irisin 相同，但 `RepoManager._update` 构造时用 `effectiveRefreshConcurrency` 把 `base` 覆盖为 24、`hardMax` 覆盖为 28，并把 `kill` 压到 20 秒；活动上报又只挂在下载进度回调（`didWriteData`，且仅 200 状态）和从未启用的 `waitingCallback` 上，导致连接/TLS/等待响应阶段被当作无活动而在 20 秒时取消。Irisin 失败或放弃刷新时只保留旧缓存与报告，不禁用、不隐藏软件源；其 `pendingUpdateRequest` 集合与 `currentlyInUpdate` 保证同一源不重复在途、重复触发不会叠加轮次。
- 刷新入口没有互斥：上一轮未结束时再次触发会并行开启新的 `RepoRefreshCoordinator` 轮次，连接数翻倍，进一步加重超时。

## 目标行为

让「刷新所有软件源」在正常网络下不再把可访问的软件源成批误判为超时并自动禁用；整体网络异常导致的成批超时不记入单个源的自动禁用计数；重复点击不会叠加并发轮次。已自动禁用的源在刷新成功后继续按现有语义自动恢复。

# 范围

## 目录结构

- `Sileo/Backend/Repo Manager/RepoManager.swift`：默认并发值改为更稳健的较低值（保留 `RepoRefreshConcurrencyOverride` 手动覆盖与后台更低并发）；刷新入口增加单轮互斥；把本轮的超时/失败统计交给失败记录策略，实现整体网络异常保护。
- `Sileo/Backend/Repo Manager/RepoRefreshCore.swift`：调度限制与判定（默认并发上限、空闲/超时口径）；`RepoRefreshStatePolicy` 支持“本轮整体网络异常时的超时不计入自动禁用”，并补充纯函数测试支撑。
- `Sileo/Backend/Repo Manager/RepoRefreshCoordinator.swift`：按新的限制运行；汇总本轮已结束任务的超时数量与结果供整体异常判定使用。
- `Sileo/Backend/Repo Manager/RepoRefreshPipeline.swift`、`RepoRefreshTransport.swift`：让仍在配置超时内的连接/等待响应阶段不被调度器当成停滞提前取消（活动心跳或与配置超时对齐的取消口径）。
- `Sileo Backend Tests/`：为默认并发、调度超时口径、整体网络异常不计入自动禁用、刷新互斥补充单元测试。

## 关键决定

- D1：默认调度限制对齐 Irisin 的 `UpdateSchedule.Limits()`：`base = 4` 个源并发、`hardMax = 12`、`stall = 8s`、`kill = 25s`、`total = 90s`；设置页手动并发覆盖 N>0 时作为 `base` 生效（`hardMax = max(12, N)`）；后台并发不超过前台默认值。
- D2：活动判定对齐 Irisin：收到服务器响应（响应头到达）即算活动，下载数据期间持续上报进度活动，CPU 阶段保留现有心跳；连接/等待响应阶段在调度器 `kill` 窗口（默认 25 秒，用户配置的「Source Refresh Timeout」作为单请求超时上限）内不得被调度器当作停滞提前取消；确实挂起或中途停滞的请求仍会被取消，取消时保留已缓存包与旧报告，并有单元测试覆盖（参考 Irisin `DownloadWatchdogTests` 的挂起/停滞/慢速持续下载场景）。
- D3：整体网络异常保护：一轮刷新中大面积源同时超时时（例如本轮已结束的源里超时占多数，实现给出明确阈值并有测试），这些超时不计入各源的连续超时计数、不触发自动禁用；已自动禁用的源仍会在「刷新所有软件源」中重试并在成功时恢复。本轮其他源大多正常时，单个源的超时仍按用户设置累计与自动禁用。
- D4：同一时间只运行一轮刷新；刷新进行中再次触发「刷新所有软件源」不会启动重叠的第二轮。
- D5：不修改用户设备上的既有设置值，也不改变禁用源分组展示、手动禁用保护、404/410 等既有分类语义和 `repo-refresh-state.json` 兼容格式。

# 非目标

- 不重做软件源管理界面、禁用源分组或本地化文案。
- 不改变 `Repo` / `Source` 持久化结构和 `repo-refresh-state.json` 读取兼容。
- 不引入 PGP 校验、不重做后台任务体系、不调整图标/精选等可选元数据逻辑。

# 验收示例

- A1：前台并发为 Auto 时默认同时刷新不超过 4 个源，停滞源让出名额后自适应上限不超过 12；设置页手动并发覆盖仍然生效；后台并发不超过前台默认值。
- A2：响应头到达、下载进度和 CPU 心跳都计为活动；处于连接/等待响应阶段且未超过超时上限的请求不会被调度器以“无下载进度”提前取消；挂起或中途停滞的请求仍会被取消、报告超时并保留旧缓存；慢速持续下载能完整完成；有单元测试覆盖。
- A3：一轮刷新中多数源同时超时（整体网络异常）时，这些超时不计入单个源的连续超时计数、不触发自动禁用；本轮其余源正常时，单源超时仍按用户设置累计并可触发自动禁用；有单元测试覆盖。
- A4：刷新进行中再次触发刷新（含「刷新所有软件源」）不会启动重叠的第二轮刷新；有单元测试或可验证实现。
- A5：iOS 模拟器编译成功，完整后端测试套件（含新增测试）通过。
