# rootless-update-prompts

## Purpose

在 RootHide 设备上，让 Sileo 的更新检查把可通过内置 RootHide 转换流程升级的 rootless（`iphoneos-arm64`）新版本纳入可更新候选，并让更新列表、角标、后台通知、屏蔽更新和「全部更新」使用同一候选结果；普通浏览与安装行为、rootful/rootless 版 Sileo 的更新判定保持不变。

## Requirements

### Requirement: RootHide 更新候选包含可转换的 rootless 包

在 RootHide 环境（`Bootstrap.roothide` 为真，非 `SILEO_ROOTFUL` / `SILEO_ROOTLESS` 构建）下，检查已安装插件的更新时，候选包必须同时接受：

- 通过现有 `checkRootHide` 的原生兼容包；
- `Architecture: iphoneos-arm64` 的 rootless 包，且该包有可下载文件（`filename` 非空）、`PackageConversionMode.choices(for: .rootless, hasMatchingPatch:)` 非空、来源主机不是 `apt.procurs.us` 或 `ellekit.space`、并且不属于 `RootHidePatcher/patch.sh` 明确拒绝转换的包（`ellekit`、`oldabi`、Procursus 团队维护的包，以及不兼容包名片段名单）。

rootful / rootless 版 Sileo 不启用这条规则，继续使用原有 `checkRootHide` 结果。

#### Scenario: 只有更高版本的 rootless 包

- **WHEN** RootHide 设备已安装某插件，源中只有更高版本的 rootless 包且该包满足可转换条件
- **THEN** 该 rootless 包成为该插件的更新候选，出现在可更新列表与角标中

#### Scenario: 原生 roothide 与 rootless 同版本

- **WHEN** 源中同一插件同时提供同版本的 roothide 包与 rootless 包
- **THEN** 选择 roothide 包作为更新候选，不触发转换

#### Scenario: 较新 rootless 优先于较旧 roothide

- **WHEN** 源中同一插件有较旧的 roothide 版本，同时有版本更高的可转换 rootless 包
- **THEN** 选择版本更高的 rootless 包作为更新候选

#### Scenario: 受限源与不可转换包不提示

- **WHEN** 更高版本的 rootless 包来自 `apt.procurs.us` / `ellekit.space`，或被转换器列入不兼容名单
- **THEN** 该包不作为更新候选出现在可更新列表

#### Scenario: 动态转换版本不重复提示

- **WHEN** 已安装版本是某 rootless 版本加 `~roothide` 后缀的动态转换结果，且源中同版本 rootless 包仍是最高候选
- **THEN** 不把同一上游版本再次视为可更新

### Requirement: 更新相关入口共享同一候选

可更新列表、Tab/图标角标、后台更新通知、已屏蔽更新过滤、「屏蔽更新」的候选版本以及「全部更新」都必须使用同一套更新候选结果。屏蔽规则按候选包的版本匹配；屏蔽可转换的 rootless 更新后，该更新从列表、角标和「全部更新」中移除。

#### Scenario: 可转换 rootless 更新的屏蔽与解除

- **WHEN** 可更新列表中存在可转换的 rootless 更新，用户长按该插件并选择屏蔽此版本
- **THEN** 该候选版本被记录，更新从可更新列表、角标与「全部更新」中消失
- **AND** 解除屏蔽或出现更高版本后按既有规则恢复参与更新判断

#### Scenario: 角标与通知计数一致

- **WHEN** 可更新列表包含可转换的 rootless 更新
- **THEN** 角标数量与启用通知时的后台更新提示都包含这些更新

### Requirement: 点击更新与「全部更新」按转换流程升级

从可更新列表或详情页升级可转换的 rootless 候选时，继续复用现有安装队列的转换准备流程和默认转换模式（队列中仍可切换模式）。「全部更新」遇到可转换的 rootless 候选时也必须将其纳入队列并经过转换准备，而不是判为不兼容、跳过或只弹出 `No RootHide Package(s)`；原生更新仍按普通升级进入队列。

#### Scenario: 单条 rootless 更新

- **WHEN** 用户在可更新列表或详情页触发一个可转换 rootless 候选的升级
- **THEN** 该包进入安装队列的准备阶段，经过转换后以 roothide 包安装

#### Scenario: 全部更新混合原生与 rootless

- **WHEN** 可更新列表同时包含原生更新和可转换的 rootless 更新，用户执行「全部更新」并确认
- **THEN** 原生更新进入升级队列，可转换的 rootless 更新进入转换准备队列
- **AND** 不出现 `No RootHide Package(s)` 提示，也不跳过可转换更新

### Requirement: 文档与发布说明同步

更新 `README.md` 与 `README.en.md` 的「与上游的差异 / Differences from upstream」章节，用中英文说明 RootHide 下可转换的 rootless 更新也会提示并自动转换；在 `CHANGELOG.md` 的 `Unreleased` 下按现有中英文分区格式记录这条用户可见变化。

#### Scenario: 文档与更新日志检查

- **WHEN** 执行发布前检查 `python3 Scripts/changelog.py --check`
- **THEN** 检查通过，且 README 两种语言的主题和事实一致

### Requirement: 验证覆盖

新增或更新后端单元测试，覆盖 rootless 候选进入更新、同版本偏好 roothide、较新 rootless 胜过较旧 roothide、受限源/不兼容包排除、`~roothide` 同版本抑制、屏蔽更新候选与「全部更新」的分流。构建 RootHide 测试包并安装到测试 iPhone，核对已安装版本与构建一致，并在真机验证 rootless 更新提示与转换升级流程。

#### Scenario: 本地测试与真机验证

- **WHEN** 完成实现并运行后端测试、构建 RootHide 测试包安装到测试设备
- **THEN** 相关单元测试通过，设备上的已安装版本与构建一致，且可转换 rootless 更新能提示并通过转换完成升级
