# 目标

在 Sileo 2.5.1-25 的软件源刷新管线上恢复 HTTP 连接复用，并把前台默认并发调到经过真机验证的区间，让「刷新所有软件源」更快，同时不改变用户可见的刷新语义。

## 背景与依据

- 2.5.1-25 把前台 Auto 并发从最多 24 降到 4，解决了高并发导致的批量超时和自动禁用；代价是 227 个源的全量刷新需要更多轮次，用户主观上明显变慢。
- 当前每个下载都在 `RepoRefreshTransport.swift` 中新建并销毁一个 `URLSession`，无法复用 TCP/TLS；每个源阶段 1 至少请求 `Release` 和索引，全量刷新意味着 450 次以上握手。共享会话还能让 HTTP/2 主机多路复用。
- 真机对照（2026-12-19，iPhone 15 Pro Max / iOS 17.1，227 个源）：并发 24 时 3 分 50 秒、32 个成功；并发 6 时 1 分 47 秒、196 个成功。6 并发已被同一设备验证，4 并发的新默认值则明显更慢。
- 外部实践：Apple `httpMaximumConnectionsPerHost` 默认每主机 6 条连接，HTTP/2 会忽略该属性并复用多路连接；Apple 建议批处理网络请求以避免反复唤醒无线电。APT 默认按主机排队（每主机一条连接），pnpm 在主机超时后把每主机并发降到 1，aria2/Zypper 默认 5 个并发下载。取 6 个全局并发、每主机 3 个源，是偏保守的中间值。
- 用户已确认（AskUserQuestion）：共享 URLSession 复用连接 + Wi-Fi 默认 6、蜂窝 4、每主机 2-3 个在途（本方案取 3），保留停滞自适应到 12，不改用户可见刷新语义。

# 范围

## 目录结构

### 修改

- `Sileo/Backend/Repo Manager/RepoRefreshTransport.swift`：新增共享 HTTP 客户端（按请求超时值复用 `URLSession`、任务委托路由、每主机连接上限、禁用 URLCache）和网络类型监视器；`RepoDownloadOperation` 改用共享会话，保留响应/数据活动上报、临时文件、取消与等待语义。
- `Sileo/Backend/Repo Manager/RepoRefreshCore.swift`：新增 `RepoRefreshNetworkKind`、前台网络并发默认值、每主机在途限制器与主机键；`RepoRefreshConcurrency.base/limits` 接受网络类型并携带主机上限；调度器的停滞让位、kill、total 逻辑保持不变。
- `Sileo/Backend/Repo Manager/RepoRefreshCoordinator.swift`：泵任务时按主机上限选择下一个可启动的源；源完成或被 kill 时释放主机名额；不可达主机跳过、单轮互斥与轮次汇总逻辑保持不变。
- `Sileo/Backend/Repo Manager/RepoManager.swift`：每轮开始时快照网络类型并传入并发限制；同步更新 `effectiveRefreshConcurrency` 的调用。
- `Sileo Backend Tests/RepoRefreshCoreTests.swift`：网络并发默认值、覆盖/后台上限、主机限制器、主机键与 limits 的单元测试。
- `Sileo Backend Tests/RepoRefreshPipelineTests.swift`：共享会话池/配置、协调器每主机并发与名额释放、现有 watchdog 回归。
- `CHANGELOG.md`：在 `## [Unreleased]` 增加中英双语条目，说明连接复用与 Auto 并发默认值变化。

### 明确不新建

- 不新增 Swift 源文件，不修改 `Sileo.xcodeproj/project.pbxproj`；新增类型放进现有 Transport/Core 文件，避免工程文件多目标同步风险。
- 不新增 UI 设置项或本地化文案。

### 明确不修改

- `RepoRefreshPipeline.swift` 的索引选择、摘要校验、解压与编译逻辑。
- `RepoRefreshStateStore.swift`、`repo-refresh-state.json` 的数据格式与自动禁用计数器。
- Sources 页面、设置页、后台任务调度。

## 关键决定

- D1：共享会话按请求超时值分池。同一超时值的所有下载复用同一个 `URLSession`；会话常驻、不 invalidate。每个会话 `httpMaximumConnectionsPerHost = 3`，`urlCache = nil`。这样既恢复连接复用，又保留每个请求配置的超时语义（现有 0.8 秒看门狗测试依赖该语义）。
- D2：前台 Auto 并发为 Wi-Fi/有线 6、蜂窝 4、其他/未知 4；后台 Auto 为 2、硬上限 4；手动覆盖 >0 时前台按覆盖值、后台仍不超过 4；前台 hardMax 12。`stall = 8s`、`kill = max(25s, timeout)`、`total = max(90s, 3 × timeout)` 保持不变。
- D3：每主机最多 3 个源同时在途。主机键为 host + 非默认端口（默认端口归一）；达到上限时跳过该源先启动其他主机；源完成或被 kill 时立即释放名额，kill 后的完成回调不重复释放。单个源内部 Release 与索引仍并行。
- D4：网络类型在每轮开始时快照一次：Wi-Fi/有线以太网→`wifi`；蜂窝或 `isExpensive`→`cellular`；其余→`other`。轮次中不因路径变化调整上限，保证行为可预期。
- D5：共享会话禁用 URLCache，保持现有「每轮实际访问服务器」的语义，避免复用会话后出现缓存命中导致的 304 或旧索引；不改变请求头、If-Modified-Since 与结果分类。
- D6：每主机限制只在协调器串行队列内使用；不可达主机跳过优先于主机名额检查；被跳过的源不占名额。
- D7：保持单轮互斥、后台低并发、自动禁用与失败分类不变；新的默认并发只影响前台 Auto。

## 拆分评估

本需求集中在同一刷新子系统的传输、调度与协调器三个紧耦合文件，需要反复修改同一核心区域；没有两个可独立交付、并行验证的子任务，不满足 Supervisor 拆分的收益条件，采用单个 Native Change。

# 非目标

- 不实现按源最近刷新时间跳过（Irisin 的 smart refresh）、轮次汇总日志、Release 未变化时取消索引预取。
- 不改变刷新入口、选择模式、自动禁用/恢复策略、失败分类、报告字段、设置键、状态文件格式和本地化文案。
- 不改变后台刷新触发条件与周期，不提高后台并发。
- 不重写索引选择/校验/解压/编译，不引入第三方网络库。
- 不对单个源内部的请求做串行化。

# 验收示例

- A1：前台 Auto 在 Wi-Fi/有线时为 6、蜂窝为 4、其他/未知为 4；后台为 2 且硬上限 4；手动覆盖 >0 时前台按覆盖值、后台不超过 4；hardMax 12、stall 8s、kill=max(25s, timeout)、total=max(90s, 3 × timeout) 保持不变；有单元测试覆盖各输入。
- A2：同一超时配置的多个下载使用同一个 URLSession 实例，不再每次请求创建/销毁会话；该会话 `httpMaximumConnectionsPerHost = 3` 且不使用 URLCache；不同超时配置使用不同会话；有单元测试覆盖。
- A3：同一轮次中同一 host:port 最多 3 个源同时在途；达到上限时协调器跳过该源先启动其他主机；源完成或被取消后名额释放；不可达主机仍整轮跳过；有单元测试覆盖。
- A4：响应头/响应体到达与 CPU 心跳仍上报活动；挂起或中途停滞的源仍会被调度器取消，慢速持续下载仍能完成；现有超时、自动禁用、单轮互斥、选择模式测试全部保持通过。
- A5：用户可见刷新语义不变：刷新入口与选择模式、自动禁用与手动禁用保护、失败分类与报告、设置键、`repo-refresh-state.json` 格式均未改变；以代码核对和现有回归测试证明。
- A6：`CHANGELOG.md` 的 `## [Unreleased]` 同时包含中英文条目，描述连接复用与 Auto 并发默认值变化；`python3 Scripts/changelog.py --check` 通过。
- A7：iOS 模拟器构建成功，完整后端测试套件（含新增测试）通过。
- A8：构建并安装 iPhone 测试包到测试设备，核对已安装版本与本次构建一致。

> 安装后的主观/计时对比由用户手动执行，作为交付后的验证建议，不计入本 change 的自动验收项；真机 6 并发对照实验已记录在背景依据中。
