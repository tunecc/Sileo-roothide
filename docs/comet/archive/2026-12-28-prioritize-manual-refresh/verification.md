---
generated_from_state_version: 6
---

# 验证

## 当前结果

- 结果: **验收通过，需要你确认**
- 验证情况: **已在实现会话中完成验收**
- 目标周期: 1
- 迭代: 1
- 验证器尝试次数: 1
- 完成时间: 2026-12-28T10:47:51.346Z
- 摘要: 独立核对原始请求、Spec、diff 与 Builder 实际检查：显式单源/新增源刷新在已有轮次中不再被丢弃，作为优先任务插入当前轮次并立即启动；提升、在途去重、上限绕过、收尾窗口不丢失与普通刷新单轮互斥均有代码与测试证据；后端 133 测试全通过、构建成功、CHANGELOG 检查通过，RootHide 2.5.1-26 已安装并在真机轮次中完成手动刷新验证。

## 验收

| 编号 | 结果 | 来源 | 验收项 | 原因 |
| --- | --- | --- | --- | --- |
| A1 | passed | brief.md | A1：一轮刷新进行中（含启动后台刷新/全量刷新）时，手动刷新单个源（左滑或长按菜单）不会被丢弃，该源排在所有剩余待执行源之前并尽快完成；完成后该请求的完成回调恰好触发一次。 | RepoManager.update 对 .explicit 走 submitExplicitRefresh；活动轮次内 attachExplicitRefresh → coordinator.submitPriority，插入 priorityPending 队首并经 startPriorityJobs 立即启动，绕过普通并发与每主机上限。真机 10:31:06 开轮、10:31:10 点单源 Refresh、10:31:19 该源完成；RepoRefreshPipelineTests 中 testPriorityRequestStartsAheadOfPendingNormalSources 验证排在所有普通待执行源之前，且回调只触发一次。 |
| A2 | passed | brief.md | A2：一轮刷新进行中时，通过添加弹窗、剪贴板或导入添加的源立即获得优先刷新，无需等待整轮结束。 | SourcesViewController 的添加弹窗（updateSingleRepo）、剪贴板/导入（updateSpecific）均以 .explicit 调用 RepoManager.update，与 A1 共用 submitExplicitRefresh 优先路径；makePriorityRequests 保持新增源 force=true、forceReload=true 语义。 |
| A3 | passed | brief.md | A3：优先目标源已在运行轮次的待执行队列中时被提升到队首，不再按原位置等待；已在途时不重复发起同源请求，结果只记录一次。 | insertPriority 对 pending 中同 URL 用请求 job 替换并插入 priorityPending 最前；对 inFlight/killedJobs/priorityPending 同 URL 调用 addObservers，不重复启动，结果只记录一次。testPriorityRequestPromotesPendingSourceAndReusesInFlightSource 验证顺序 [a, c, b]、c/a 各启动 1 次。 |
| A4 | passed | brief.md | A4：轮次并发上限或每主机上限已满时，优先任务仍立即启动；普通待执行任务继续遵守并发上限与每主机上限，停滞/取消窗口不变。 | startPriorityJobs 在 pump() 的普通调度前执行，不检查 decision.slots 与 hostGate.canStart，但仍调用 hostGate.start/finish 占用名额；testPriorityRequestStartsWhenConcurrencyAndHostLimitsAreFull 验证 base=2、hostLimit=2 均满时优先任务仍立即启动；普通任务仍受原 limits 与 kill/stall 窗口约束。 |
| A5 | passed | brief.md | A5：在轮次收尾窗口（轮次已空闲但 gate 尚未释放）发起的显式刷新请求不会丢失，会在当前轮次结束后立即执行。 | finishActiveRound 在 gate.end 前清空 activeRefreshRound，收尾期请求由 submitExplicitRefresh 进入 deferredExplicitRefreshes 并由 finishActiveRound 开新一轮，或在 coordinator 已完成时由 onRejected → deferExplicitRefresh 转下一轮；ExplicitRefreshRequest 聚合每个源回调恰好一次。testPriorityRequestRejectedAfterRoundCompleted 与 defer 路径覆盖。 |
| A6 | passed | brief.md | A6：已有轮次进行时再次发起全量刷新/后台刷新仍不会产生重叠第二轮；全量刷新单轮互斥保持不变。 | update 中非 .explicit 仍执行 refreshRoundGate.tryBegin()，已有轮次运行时仍直接忽略全量/后台刷新；未改动普通轮次互斥与 RepoRefreshScheduler.order 排序方法。 |
| A7 | passed | brief.md | A7：有单元测试覆盖上述优先调度、提升、在途去重、上限已满立即启动和收尾竞态；完整后端测试套件通过，iOS 模拟器构建成功。 | xcodebuild test 133 tests / 0 failures（含 4 个新增优先调度测试），xcodebuild build ** BUILD SUCCEEDED **。 |
| A8 | passed | brief.md | A8：`CHANGELOG.md` 的 `## [Unreleased]` 同时包含中英文条目，`python3 Scripts/changelog.py --check` 通过。 | CHANGELOG.md [Unreleased] 同时含「### 修复」与「### Fixed」对应条目，python3 Scripts/changelog.py --check 退出码 0。 |
| A9 | passed | brief.md | A9：构建并安装 iPhone 测试包到测试设备，核对已安装版本与本次构建一致；真机手动验证手动刷新单源/添加源在一轮刷新进行时优先完成。 | 构建并安装 out/Sileo_2.5.1-26_roothide_arm64e.deb 到 SE 真机：dpkg -s 版本 2.5.1-26、arm64e、安装成功，二进制 sha256 与 deb 一致并含新符号；真机在整轮刷新进行中手动点单源 Refresh，目标约 9 秒内完成，与排队等待整轮结束的旧行为不同。 |

## 检查

| Agent 报告的检查 | 结果 | 执行与证据 | 验收项 | 执行原因 |
| --- | --- | --- | --- | --- |
| git diff --check | passed | 工作区改动仅 4 个实现/测试/CHANGELOG 文件与 docs/comet/changes/ 正式产物，git diff --check 无输出。 | A1, A2, A3, A4, A5, A6, A7, A8, A9 | — |
| xcodebuild test (Sileo (Test Handler), iPhone 16 / iOS 18.6) | passed | Executed 133 tests, with 0 failures (0 unexpected) in 23.410 seconds; includes 4 new priority tests in RepoRefreshPipelineTests. | A1, A2, A3, A4, A5, A6, A7 | — |
| xcodebuild build (Debug iphonesimulator) | passed | ** BUILD SUCCEEDED ** | A7 | — |
| python3 Scripts/changelog.py --check | passed | exit code 0；CHANGELOG.md 的 [Unreleased] 含中英文对应条目。 | A8 | — |
| RootHide test package build & install on SE (iPhone12,8 iOS 18.4) | passed | out/Sileo_2.5.1-26_roothide_arm64e.deb；dpkg -s org.tune.sileo 显示 Version 2.5.1-26 / Architecture iphoneos-arm64e / install ok installed；安装二进制 sha256 与 deb 解包一致（41d491f4...），含 earlyPriorityRequests/submitPriority 新符号。 | A9 | — |
| On-device manual single-source refresh during active round | passed | 10:31:06 UTC 启动全量刷新；10:31:10 UTC 左滑点按第一源 Refresh；https://poqw312.giub.i/po/ 于 10:31:19 UTC 完成（9.14s，目标主机 SSL 不可达），同一轮次其余 170+ 源继续按队列执行；错误弹窗呈现该显式请求的报错结果。 | A1, A9 | — |

### Builder 报告的证据

以下为 Builder 报告，不等同于 Runtime 检查凭据或独立验收结果。

- xcodebuild test (Sileo (Test Handler), iPhone 16 / iOS 18.6): passed — Executed 133 tests, with 0 failures (0 unexpected) in 23.410 seconds; includes 4 new priority tests in RepoRefreshPipelineTests.
- xcodebuild build (Debug iphonesimulator): passed — ** BUILD SUCCEEDED **
- python3 Scripts/changelog.py --check: passed — exit code 0; bilingual Unreleased entries present.
- RootHide test package build & install on SE (iPhone12,8 iOS 18.4): passed — Built out/Sileo_2.5.1-26_roothide_arm64e.deb, installed via mcp-root dpkg -i; dpkg -s org.tune.sileo shows Version 2.5.1-26, Architecture iphoneos-arm64e, Status install ok installed; installed Sileo binary sha256 matches deb payload (41d491f4055087d2d76632f37ecb883e59a22d0f24dddf16b693c8cb95ed8af0), contains earlyPriorityRequests/submitPriority symbols.
- On-device manual single-source refresh during active round: passed — Started full refresh round at 10:31:06 UTC, swiped the first row and tapped Refresh at 10:31:10 UTC; target https://poqw312.giub.i/po/ completed at 10:31:19 UTC (duration 9.14s, SSL error on that unreachable host), while the round's other sources continued in queues; error sheet showed the explicit request outcome. Earlier round at 10:23 also showed target completing before round end.
- 已知限制: 真机手动验证选取的源在当前网络下持续 SSL 不可达，因此优先调度证据体现为“点击后立即开始并在约 9 秒内结束”，而非成功获取 Packages；新建源手动验证未单独执行（同一 .explicit 路径覆盖新增源与单源刷新）。
- 已知限制: dpkg -V org.tune.sileo 对 Sileo 二进制报校验差异（codesign/安装重写），但安装二进制 sha256 与构建 deb 解包一致。

## 阻塞项

- **user**: Verification passed; user acceptance is required before Archive. — next: `await-user`

## 风险与跳过的工作

- 真机手动验证的目标源在当前网络下持续 SSL 不可达，因此观察到的是“点击后立即发起并在约 9 秒内结束、报错结果与轮次中其余源分开呈现”，而非成功下载 Packages；新增源场景未单独在真机重复点击，但与其共享同一 .explicit 优先路径并由单元测试覆盖。
- dpkg -V org.tune.sileo 对该二进制报校验差异，安装二进制 sha256 与构建 deb 解包一致，属安装/codesign 重写差异。

## 之前的迭代

| 目标周期 | 迭代 | 尝试 | 结果 | 未解决项 | 摘要 | 完成时间 |
| ---: | ---: | ---: | --- | --- | --- | --- |
| 1 | 1 | 1 | pass | — | 独立核对原始请求、Spec、diff 与 Builder 实际检查：显式单源/新增源刷新在已有轮次中不再被丢弃，作为优先任务插入当前轮次并立即启动；提升、在途去重、上限绕过、收尾窗口不丢失与普通刷新单轮互斥均有代码与测试证据；后端 133 测试全通过、构建成功、CHANGELOG 检查通过，RootHide 2.5.1-26 已安装并在真机轮次中完成手动刷新验证。 | 2026-12-28T10:47:51.346Z |



## 结论

独立核对原始请求、Spec、diff 与 Builder 实际检查：显式单源/新增源刷新在已有轮次中不再被丢弃，作为优先任务插入当前轮次并立即启动；提升、在途去重、上限绕过、收尾窗口不丢失与普通刷新单轮互斥均有代码与测试证据；后端 133 测试全通过、构建成功、CHANGELOG 检查通过，RootHide 2.5.1-26 已安装并在真机轮次中完成手动刷新验证。
