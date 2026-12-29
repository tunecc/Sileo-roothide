# 目标

在 RootHide 设备上，Sileo 的「可更新」应包含可以通过内置转换流程安装的 rootless（`iphoneos-arm64`）新版本，而不再只提示原生 `iphoneos-arm64e` 包；点击更新和「全部更新」时按现有队列转换流程完成升级。

## 根因（已确认）

- `PackageListManager.availableUpdates()` 对候选包执行 `checkRootHide(latestPackage)`，rootless 架构直接返回 false，因此不会进入更新列表、角标和「全部更新」。
- `preferredPackage(old:new:)` 在 RootHide 下把 roothide 架构优先级固定放在版本比较之前，源里同时有旧 roothide 与更新的 rootless 时不会选到更新的 rootless。
- `UpdateBlockAction.candidate(for:)` 依赖 `checkRootHide` 保持与更新列表一致。
- `PackageListManager.upgradeAll()` 对非 `checkRootHide` 候选判为不兼容；`DownloadManager.upgradeAll(packages:)` 直接把包放进升级队列，不经过转换准备流程。
- 内置转换已能在手动安装/升级 rootless 包时完成转换（`DownloadManager.add` → `enqueueConversion` → 队列中选择/默认转换模式）。

# 范围

## 目录结构

- 修改 `Sileo/Backend/Package Manager/PackageListManager.swift`：更新候选判定/版本选择，接入可转换 rootless 包与「全部更新」。
- 修改 `Sileo/Backend/Update Block Manager/UpdateBlockAction.swift`：屏蔽更新候选与更新列表保持一致。
- 修改 `Sileo/Backend/Download Manager/DownloadManager.swift`：让可转换的 rootless 更新在「全部更新」中走转换准备流程。
- 修改 `Sileo/Backend/Download Manager/PackageConversion.swift`（或相邻位置）：抽出可转换更新资格判定，复用 `PackageConversionMode.choices`、受限源与转换器不兼容规则。
- 新增/修改 `Sileo Backend Tests/`：更新候选、版本选择、屏蔽更新与「全部更新」的单元测试。
- 修改 `README.md`、`README.en.md` 的「与上游的差异 / Differences from upstream」；在 `CHANGELOG.md` 的 `Unreleased` 记录用户可见变化。
- 目标规格：`specs/rootless-update-prompts/spec.md`。

## 行为约定

- RootHide 下，兼容候选（`checkRootHide` 为真）和可转换的 rootless 候选（`iphoneos-arm64` 且 `PackageConversionMode.choices` 非空、来源主机不是 `apt.procurs.us` / `ellekit.space`、不在转换器不兼容名单）都参与更新判断。
- 在多个可用源/架构候选中选择版本最高的可接受候选；版本相同时优先原生 roothide/兼容候选，避免不必要转换。
- 候选版本必须高于已安装版本（沿用 `DpkgWrapper.isVersion`）；已安装动态转换版本（同一版本加 `~roothide`）对同版本 rootless 候选不重复提示。
- rootful / rootless 版 Sileo 保持原有 `checkRootHide` 行为，不新增转换入口。
- 更新的列表展示、角标、后台通知、「屏蔽更新」过滤和「全部更新」都基于同一候选结果。
- 点击单个 rootless 更新或「全部更新」时，沿用现有转换准备队列与默认转换模式（队列中仍可切换模式）。

## 已确认决策

- Q1：源里同时出现较旧 roothide 与较新 rootless 时，提示版本更高的 rootless（升级时转换）；同版本仍优先原生 roothide。
- Q2：本轮不改软件源刷新流程（不合并分离的多架构索引）；只处理当前已加载的包，扁平源与仅 rootless 的源立即可用。

# 非目标

- 不改变普通搜索/浏览/详情页默认呈现的软件包版本（只扩展更新相关入口）。
- 不修改转换引擎、补丁规则或转换模式集合。
- 不改变已屏蔽更新、Hold、通知开关等既有规则。
- 不扩展软件源刷新去合并分离的 `binary-iphoneos-arm64` 与 `binary-iphoneos-arm64e` 索引。

# 验收示例

- A1：RootHide 上，源里只有更高版本且可转换的 rootless 包时，该包出现在可更新列表和角标中；点击更新后进入转换队列并成功升级为 roothide 包。
- A2：源里同时有同版本的 roothide 与 rootless 包时，选择原生 roothide 提示更新，不触发转换。
- A3：源里同时有较旧 roothide 与较新 rootless 包时，选择版本更高的 rootless 作为候选更新。
- A4：可转换 rootless 更新的「屏蔽更新」候选与更新列表一致，屏蔽此版本后该更新从列表、角标和「全部更新」中消失；解除屏蔽后恢复。
- A5：「全部更新」包含可转换的 rootless 更新，确认后与原生更新一起进入队列，其中 rootless 更新走转换准备并最终安装，不出现 `No RootHide Package(s)` 提示或跳过。
- A6：受限源（`apt.procurs.us`、`ellekit.space`）、转换器不兼容包和已安装 `~roothide` 同版本不再作为可转换更新提示。
- A7：rootful / rootless 版 Sileo 的更新判定行为不变；新增相关后端单元测试并全部通过。
- A8：README 中英文「与上游的差异」与 CHANGELOG `Unreleased` 已同步，`python3 Scripts/changelog.py --check` 通过。
- A9：构建 RootHide 测试包并安装到测试 iPhone，核对已安装版本与构建一致，并在真机确认可转换 rootless 更新提示与转换升级流程。
