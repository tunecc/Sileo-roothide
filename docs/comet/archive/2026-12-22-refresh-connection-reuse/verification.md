---
generated_from_state_version: 10
---

# 验证

## 当前结果

- 结果: **已归档**
- 验证情况: **已在实现会话中完成验收**
- 目标周期: 1
- 迭代: 1
- 验证器尝试次数: 1
- 完成时间: 2026-12-22T09:42:35.796Z
- 摘要: 8 项验收全部通过。代码核对确认共享会话池、Wi-Fi 6/蜂窝 4/其他 4 的 Auto 默认值、每主机 3 个在途门控及原有活动/停滞/取消逻辑均符合 Spec；129 个后端测试、模拟器构建、changelog 校验通过；RootHide 包已在测试 iPhone 安装，二进制哈希与 deb 一致，dpkg 校验通过。未发现未授权范围变化或用户可见刷新语义变化。

## 验收

| 编号 | 结果 | 来源 | 验收项 | 原因 |
| --- | --- | --- | --- | --- |
| A1 | passed | brief.md | A1：前台 Auto 在 Wi-Fi/有线时为 6、蜂窝为 4、其他/未知为 4；后台为 2 且硬上限 4；手动覆盖 >0 时前台按覆盖值、后台不超过 4；hardMax 12、stall 8s、kill=max(25s, timeout)、total=max(90s, 3 × timeout) 保持不变；有单元测试覆盖各输入。 | RepoRefreshConcurrency.foregroundDefault 为 Wi-Fi 6、蜂窝 4、其他/未知 4；base 不超过源数量，后台 Auto 2、硬上限 4；前台 Auto hardMax 12，手动覆盖为 max(12, override)；stall 8s、kill=max(25s, timeout)、total=max(90s, 3×timeout) 未变。testDefaultConcurrencyFollowsNetworkKind 与 testConcurrencyOverrideAndBackgroundCeiling 覆盖各输入并通过。 |
| A2 | passed | brief.md | A2：同一超时配置的多个下载使用同一个 URLSession 实例，不再每次请求创建/销毁会话；该会话 `httpMaximumConnectionsPerHost = 3` 且不使用 URLCache；不同超时配置使用不同会话；有单元测试覆盖。 | RepoRefreshHTTPClient 以请求超时为键池化 URLSession，同一超时复用同一实例，不同超时用不同实例；池内会话 httpMaximumConnectionsPerHost=3、urlCache=nil，且从不在单次下载结束时 invalidate。testSessionPoolReusesSessionsByRequestTimeout 通过。 |
| A3 | passed | brief.md | A3：同一轮次中同一 host:port 最多 3 个源同时在途；达到上限时协调器跳过该源先启动其他主机；源完成或被取消后名额释放；不可达主机仍整轮跳过；有单元测试覆盖。 | RepoHostFlightGate 在协调器串行队列上按 host:port 计数，默认上限 3；pump 在宿主饱和时跳过后面的同 host 源，先尝试其他 host；finish 与 kill 各释放一次，killedJobs 的后续回调不重复释放；不可达主机跳过优先于宿主门控且不占槽位。相关单元测试与集成测试全部通过。 |
| A4 | passed | brief.md | A4：响应头/响应体到达与 CPU 心跳仍上报活动；挂起或中途停滞的源仍会被调度器取消，慢速持续下载仍能完成；现有超时、自动禁用、单轮互斥、选择模式测试全部保持通过。 | transport 保留响应头/响应体活动上报、0.25s 节流、CPU heartbeat、200/206/304 成功分类、错误/取消清理和临时文件写入；挂起或停滞由现有调度器取消，慢速持续下载仍可完成。testResponseArrivalCountsAsActivityWhileBodyIsStillPending、testHangAndStallAreCancelledWhileTrickleCompletes、testSchedulerStallKillAndHeldBack 通过，129/129 全量回归无失败。 |
| A5 | passed | brief.md | A5：用户可见刷新语义不变：刷新入口与选择模式、自动禁用与手动禁用保护、失败分类与报告、设置键、`repo-refresh-state.json` 格式均未改变；以代码核对和现有回归测试证明。 | git diff 仅涉及 RepoRefreshCore、RepoRefreshTransport、RepoRefreshCoordinator、RepoManager、两份刷新测试和 CHANGELOG；刷新入口与选择模式、自动/手动禁用保护、失败分类与报告、设置键和 repo-refresh-state.json 格式均未改动；选择模式与自动禁用回归测试通过。 |
| A6 | passed | brief.md | A6：`CHANGELOG.md` 的 `## [Unreleased]` 同时包含中英文条目，描述连接复用与 Auto 并发默认值变化；`python3 Scripts/changelog.py --check` 通过。 | CHANGELOG.md 的 Unreleased 节同时含中文“变更”和英文“Changed”条目，均描述 HTTP 连接复用及 Auto 并发默认值变化；python3 Scripts/changelog.py --check 退出码 0。 |
| A7 | passed | brief.md | A7：iOS 模拟器构建成功，完整后端测试套件（含新增测试）通过。 | iOS 模拟器构建输出 ** BUILD SUCCEEDED **；Sileo (Test Handler) 完整后端套件输出 129 tests、0 failures，** TEST SUCCEEDED **；源文件修改时间均早于构建/测试日志，检查对应当前候选实现。 |
| A8 | passed | brief.md | A8：构建并安装 iPhone 测试包到测试设备，核对已安装版本与本次构建一致。 | RootHide deb 构建成功（SHA-256 6080d01d…），经 iOS MCP 上传并安装到测试 iPhone 15 Pro Max（iOS 17.1，roothide）。复核 dpkg -s 为 install ok installed / 2.5.1-25 / iphoneos-arm64e；安装后 Sileo 二进制 SHA-256 a3f662cb… 与 deb 内二进制一致（安装前为 3ae4a855…）；新代码标记各命中 3 次（安装前 0）；dpkg -V 退出码 0。 |

## 检查

| Agent 报告的检查 | 结果 | 执行与证据 | 验收项 | 执行原因 |
| --- | --- | --- | --- | --- |
| 单元测试：Auto 并发默认值、覆盖与常量 | passed | RepoRefreshCoreTests.testDefaultConcurrencyFollowsNetworkKind、testConcurrencyOverrideAndBackgroundCeiling 通过：Wi-Fi 6 / 蜂窝 4 / 其他 4，后台 2、硬上限 4，手动前台覆盖生效，hardMax 12、stall 8s、kill 25s、total 90s；源码 RepoRefreshConcurrency 与测试一致。日志 /tmp/sileo-conn-test.log。 | A1 | — |
| 单元测试：共享 URLSession 会话池 | passed | RepoRefreshTransportTests.testSessionPoolReusesSessionsByRequestTimeout 通过：同一请求超时复用同一会话，httpMaximumConnectionsPerHost=3 且 urlCache=nil，不同超时使用不同会话；RepoRefreshHTTPClient.session(for:) 以 ceil(timeout) 为键缓存且从不 invalidate。 | A2 | — |
| 单元测试：每主机在途上限、释放与不可达跳过 | passed | testHostKeyNormalization、testHostFlightGateLimitsAndReleases、testCoordinatorLimitsSourcesPerHostAndReleasesSlots 通过：5 个同 host 源仅 3 个启动，释放 1 个后恰好再启动 1 个，最终全部完成；testCoordinatorSkipsSameHostAfterUnreachableAndKeepsOtherHosts、testHostUnreachableWhenNoRequestAnsweredButNotWhenOffline 通过。源码中 pump 先处理不可达主机，再检查 hostGate，kill/finish 各释放一次。 | A3 | — |
| 完整后端回归：活动上报、停滞取消、自动禁用与选择模式 | passed | xcodebuild test -scheme 'Sileo (Test Handler)' 执行 129 个测试、0 失败；testResponseArrivalCountsAsActivityWhileBodyIsStillPending、testHangAndStallAreCancelledWhileTrickleCompletes、testSchedulerStallKillAndHeldBack、testCongestedRoundTimeoutDoesNotCountOrAutoDisable、testDeterministic404And410AutoDisableAtThreshold、testSelectionPolicyMatchesExistingModes 等均通过。 | A4, A5 | — |
| 代码核对：用户可见刷新语义未变 | passed | git diff 仅涉及 RepoRefreshCore、RepoRefreshTransport、RepoRefreshCoordinator、RepoManager、两份刷新测试和 CHANGELOG；未修改刷新入口/选择模式、自动与手动禁用保护、失败分类与报告、设置键或 repo-refresh-state.json 格式。 | A5 | — |
| CHANGELOG 中英文条目与校验 | passed | CHANGELOG.md 的 Unreleased 同时包含中文与英文的连接复用/并发条目；python3 Scripts/changelog.py --check 退出码 0。 | A6 | — |
| iOS 模拟器构建与完整测试 | passed | xcodebuild ... -sdk iphonesimulator ... ** BUILD SUCCEEDED **；完整测试 ** TEST SUCCEEDED **，129/129；源文件修改时间均早于测试与构建日志。日志 /tmp/sileo-conn-build.log、/tmp/sileo-conn-test.log。 | A7 | — |
| RootHide 测试包构建、真机安装与版本核对 | passed | Scripts/build_packages.sh roothide 生成 out/Sileo_2.5.1-25_roothide_arm64e.deb（3,564,804 bytes，SHA-256 6080d01d3d4fc8d2c5b9fcf510bd74408128c8e4ab7d369e6e68397ea520a7ea）。经 iOS MCP 上传并安装；安装后在 iPhone 15 Pro Max（iPhone16,2，iOS 17.1，roothide）复核：dpkg -s org.tune.sileo 为 Status install ok installed、Version 2.5.1-25、Architecture iphoneos-arm64e；/Applications/Sileo.app/Sileo 的 SHA-256 a3f662cb90f45e1325633873b346962eab25131f59cb3a6d70d5bfefdf19a4bf 与 deb 内二进制一致（安装前 3ae4a855a95a035a5e009b2af8bc159885b74491ff8a5b92241b8975ebdea030）；RepoHostFlightGate/RepoRefreshNetworkMonitor 各命中 3 次（安装前 0）；dpkg -V org.tune.sileo 退出码 0。 | A8 | — |

### Builder 报告的证据

以下为 Builder 报告，不等同于 Runtime 检查凭据或独立验收结果。

- 单元测试：Auto 并发默认值、覆盖与常量: passed — RepoRefreshCoreTests.testDefaultConcurrencyFollowsNetworkKind、testConcurrencyOverrideAndBackgroundCeiling 通过：Wi-Fi 6 / 蜂窝 4 / 其他 4，后台 2、硬上限 4，手动前台覆盖生效，hardMax 12、stall 8s、kill 25s、total 90s。日志 /tmp/sileo-conn-test.log。
- 单元测试：共享 URLSession 会话池: passed — RepoRefreshTransportTests.testSessionPoolReusesSessionsByRequestTimeout 通过：同一请求超时复用同一会话，httpMaximumConnectionsPerHost=3 且 urlCache=nil，不同超时使用不同会话。
- 单元测试：每主机在途上限、释放与不可达跳过: passed — testHostKeyNormalization、testHostFlightGateLimitsAndReleases、testCoordinatorLimitsSourcesPerHostAndReleasesSlots 通过：5 个同 host 源仅 3 个启动，释放 1 个后恰好再启动 1 个，最终全部完成；testCoordinatorSkipsSameHostAfterUnreachableAndKeepsOtherHosts、testHostUnreachableWhenNoRequestAnsweredButNotWhenOffline 通过。
- 完整后端回归：活动上报、停滞取消、自动禁用与选择模式: passed — xcodebuild test -scheme 'Sileo (Test Handler)' 执行 129 个测试、0 失败；testResponseArrivalCountsAsActivityWhileBodyIsStillPending、testHangAndStallAreCancelledWhileTrickleCompletes、testSchedulerStallKillAndHeldBack、testCongestedRoundTimeoutDoesNotCountOrAutoDisable、testDeterministic404And410AutoDisableAtThreshold、testSelectionPolicyMatchesExistingModes 等均通过。
- 代码核对：用户可见刷新语义未变: passed — git diff 仅涉及 RepoRefreshCore、RepoRefreshTransport、RepoRefreshCoordinator、RepoManager、两份刷新测试和 CHANGELOG；未修改刷新入口/选择模式、自动与手动禁用保护、失败分类与报告、设置键或 repo-refresh-state.json 格式。
- CHANGELOG 中英文条目与校验: passed — CHANGELOG.md 的 Unreleased 同时包含中文与英文的连接复用/并发条目；python3 Scripts/changelog.py --check 退出码 0。
- iOS 模拟器构建与完整测试: passed — xcodebuild ... -sdk iphonesimulator ... ** BUILD SUCCEEDED **；完整测试 ** TEST SUCCEEDED **，129/129。日志 /tmp/sileo-conn-build.log、/tmp/sileo-conn-test.log。
- RootHide 测试包构建、真机安装与版本核对: passed — Scripts/build_packages.sh roothide 生成 out/Sileo_2.5.1-25_roothide_arm64e.deb（3,564,804 bytes，SHA-256 6080d01d3d4fc8d2c5b9fcf510bd74408128c8e4ab7d369e6e68397ea520a7ea）。经 iOS MCP 上传并安装；dpkg -s org.tune.sileo：Status install ok installed、Version 2.5.1-25、Architecture iphoneos-arm64e；安装后 /Applications/Sileo.app/Sileo 的 SHA-256 a3f662cb90f45e1325633873b346962eab25131f59cb3a6d70d5bfefdf19a4bf 与 deb 内二进制一致（安装前 3ae4a855a95a035a5e009b2af8bc159885b74491ff8a5b92241b8975ebdea030）；RepoHostFlightGate/RepoRefreshNetworkMonitor 各命中 3 次（安装前 0）；dpkg -V org.tune.sileo 退出码 0。
- 已知限制: 安装后的主观刷新计时对比按 brief 约定由用户手动执行，未计入本次自动验收。

## 阻塞项

_无。_

## 风险与跳过的工作

- 安装后的版本字符串仍为 2.5.1-25，与上一构建相同；A8 以二进制 SHA-256、代码标记和 dpkg -V 证明本次新包已安装，而不是仅凭版本号。
- 首次启动时如果 NWPathMonitor 尚未完成首次路径更新，本轮会按 unknown 使用 4 并发；规范允许 unknown=4，路径可用后的下一轮恢复 Wi-Fi 6。
- 安装后的主观/计时刷新对比未自动执行，按 brief 约定由用户手动完成。

## 之前的迭代

| 目标周期 | 迭代 | 尝试 | 结果 | 未解决项 | 摘要 | 完成时间 |
| ---: | ---: | ---: | --- | --- | --- | --- |
| 1 | 1 | 1 | pass | — | 8 项验收全部通过。代码核对确认共享会话池、Wi-Fi 6/蜂窝 4/其他 4 的 Auto 默认值、每主机 3 个在途门控及原有活动/停滞/取消逻辑均符合 Spec；129 个后端测试、模拟器构建、changelog 校验通过；RootHide 包已在测试 iPhone 安装，二进制哈希与 deb 一致，dpkg 校验通过。未发现未授权范围变化或用户可见刷新语义变化。 | 2026-12-22T09:42:35.796Z |



## 结论

8 项验收全部通过。代码核对确认共享会话池、Wi-Fi 6/蜂窝 4/其他 4 的 Auto 默认值、每主机 3 个在途门控及原有活动/停滞/取消逻辑均符合 Spec；129 个后端测试、模拟器构建、changelog 校验通过；RootHide 包已在测试 iPhone 安装，二进制哈希与 deb 一致，dpkg 校验通过。未发现未授权范围变化或用户可见刷新语义变化。
