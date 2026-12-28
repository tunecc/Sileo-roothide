# 目标

修复手动刷新单个软件源、以及添加/导入软件源后的自动刷新在已有刷新轮次进行时被丢弃或排到末尾、需要等待很久的问题，让这些显式指定源的刷新请求优先立即执行。

## 背景与根因

- 启动时 `PackageListManager` 在 `AutoRefreshSources`（默认开启）下发出 `refreshReposNotification`（`Sileo/Backend/Package Manager/PackageListManager.swift:96-98`），`SourcesViewController` 以 `isBackground: true` 发起覆盖全部活动源的后台刷新轮次。后台轮次默认并发只有 2、硬上限 4（`RepoRefreshCore.swift:183`），源数量多时整轮持续时间很长。
- `d6702ce` 为修复重叠轮次引入 `RepoRefreshRoundGate`（`RepoRefreshCore.swift:635`）和 `RepoManager.update` 开头的 `guard refreshRoundGate.tryBegin()`（`RepoManager.swift:1586-1593`）。当任何一轮刷新正在运行时（启动后台刷新、全量刷新、设置页刷新禁用源等），新的 `update` 请求会被直接丢弃，只打印 `ignoring refresh request: another refresh round is already running` 并立即以 `(false, "")` 调用完成回调。
- 手动刷新单个源（左滑 `updateSingleRepo`，`SourcesViewController.swift:657`；长按菜单 `updateSpecific([repo])`，`SourcesViewController.swift:1188`）、添加源（添加弹窗 `updateSingleRepo`，`SourcesViewController.swift:941`；剪贴板/导入 `updateSpecific(newRepos)`，`SourcesViewController.swift:489, 1010`）以及设置页刷新禁用源（`SettingsViewController.swift:1787, 1844`）都走 `RepoManager.update`，因此只要另一轮刷新在进行，就会被静默丢弃；用户感知为“手动刷新/添加源没有置顶、不是第一个做，而是要等很久”。
- 即使没有其他轮次在进行，新添加的源在一轮全量刷新中也没有优先级：`RepoRefreshScheduler.order`（`RepoRefreshCore.swift:103-113`）把有成功记录的源排最前（按耗时）、无记录的源排中间、失败过的源排最后，新源既不在最前，也不享有插队能力。
- `d6702ce` 之前没有轮次互斥，手动刷新单源会另起一轮并立即完成；现在被丢弃正是退化来源。

# 范围

## 目录结构

### 修改

- `Sileo/Backend/Repo Manager/RepoRefreshCoordinator.swift`：在单轮内支持优先任务——维护优先待执行队列，提供向运行中的轮次插入/提升优先任务的能力；优先任务优先于所有普通待执行任务被调度，不再受轮次并发上限与每主机上限阻塞；同一源已在途时不重复发起；源完成或被 kill 时正确释放名额与回调。
- `Sileo/Backend/Repo Manager/RepoRefreshCore.swift`：必要的纯策略（优先队列/提升与去重决策、优先任务是否可立即启动）保持可单测；不修改既有并发上限、hostLimit、stall/kill/total 计算。
- `Sileo/Backend/Repo Manager/RepoManager.swift`：记录当前运行轮次；显式源刷新请求（`selectionMode == .explicit`）在一轮进行中不再被 `refreshRoundGate` 丢弃，而是附加到当前轮次作为优先任务；修复轮次收尾窗口（轮次已 idle、gate 尚未释放）的请求也不丢失；保证每个请求的完成回调恰好调用一次，并保留其 `force`、`forceReload`、`selectionMode` 与失败收尾语义。
- `Sileo Backend Tests/RepoRefreshCoreTests.swift`、`Sileo Backend Tests/RepoRefreshPipelineTests.swift`：覆盖优先任务插入/提升、在途去重、并发/主机上限已满时立即启动、收尾窗口不丢失、全量刷新单轮互斥保持等行为。
- `CHANGELOG.md`：在 `## [Unreleased]` 增加中英双语条目，说明手动刷新单源与新增源刷新优先执行。

### 明确不修改

- `RepoRefreshScheduler.order` 对普通源的排序规则（有成功记录、无记录、失败的顺序）保持不变，只让显式优先任务绕过它。
- `RepoRefreshConcurrency` 的 Wi-Fi/蜂窝/后台默认值、`hardMax`、`hostLimit`、stall/kill/total 窗口，以及共享 `URLSession` 连接复用保持不变。
- 自动禁用/恢复策略、失败分类、`repo-refresh-state.json` 格式、刷新设置项与本地化不变。
- 后台自动刷新的触发条件与周期不变。

# 关键决定

- D1：保持“同一时间只运行一轮刷新”的不变量；优先任务在当前轮次内执行，不新开重叠轮次。
- D2：优先范围是所有显式指定源的刷新请求（`selectionMode == .explicit`）：单源手动刷新、添加/导入源后的自动刷新、设置页刷新禁用源。全量/后台/Pull-to-refresh 刷新在已有轮次进行时仍按现有行为忽略，不叠加第二轮。
- D3：优先任务排在所有普通待执行任务之前。目标源已在当前轮次的待执行队列中时，将其提升到队首；目标源正在被当前轮次刷新（在途）时不重复发起请求，直接复用该在途刷新并在其完成时回调请求方。
- D4：优先任务不等待普通并发槽位：即使轮次并发上限或每主机上限已满，也立即启动（作为额外在途任务）；普通待执行任务仍遵守并发与每主机上限。
- D5：显式请求不会因轮次收尾竞态被静默丢弃；若无法附加到当前轮次，则在当前轮次结束后立即开始该请求。
- D6：新增/导入源刷新保持 `force = true`、`forceReload = true`、`selectionMode = .explicit` 的既有语义；刷新成功/失败结果、错误提示与自动恢复逻辑不变。
- D7：需求中的“置顶/第一个弄”理解为刷新队列优先级（先执行这个源），不改变软件源列表的字母排序展示。

# 非目标

- 不改变刷新并发默认值、每主机上限、连接复用、停滞/取消策略和后台刷新调度。
- 不改变普通全量刷新内部对健康源的排序策略。
- 不新增源列表置顶/排序/分组 UI，不改设置项或本地化文案（除必要变更日志外）。
- 不引入跨进程或后台任务系统重做。

# 验收示例

- A1：一轮刷新进行中（含启动后台刷新/全量刷新）时，手动刷新单个源（左滑或长按菜单）不会被丢弃，该源排在所有剩余待执行源之前并尽快完成；完成后该请求的完成回调恰好触发一次。
- A2：一轮刷新进行中时，通过添加弹窗、剪贴板或导入添加的源立即获得优先刷新，无需等待整轮结束。
- A3：优先目标源已在运行轮次的待执行队列中时被提升到队首，不再按原位置等待；已在途时不重复发起同源请求，结果只记录一次。
- A4：轮次并发上限或每主机上限已满时，优先任务仍立即启动；普通待执行任务继续遵守并发上限与每主机上限，停滞/取消窗口不变。
- A5：在轮次收尾窗口（轮次已空闲但 gate 尚未释放）发起的显式刷新请求不会丢失，会在当前轮次结束后立即执行。
- A6：已有轮次进行时再次发起全量刷新/后台刷新仍不会产生重叠第二轮；全量刷新单轮互斥保持不变。
- A7：有单元测试覆盖上述优先调度、提升、在途去重、上限已满立即启动和收尾竞态；完整后端测试套件通过，iOS 模拟器构建成功。
- A8：`CHANGELOG.md` 的 `## [Unreleased]` 同时包含中英文条目，`python3 Scripts/changelog.py --check` 通过。
- A9：构建并安装 iPhone 测试包到测试设备，核对已安装版本与本次构建一致；真机手动验证手动刷新单源/添加源在一轮刷新进行时优先完成。
