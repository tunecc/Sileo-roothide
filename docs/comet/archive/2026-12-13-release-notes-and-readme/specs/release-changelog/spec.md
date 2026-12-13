# release-changelog

## Purpose

为用户和贡献者提供一份按版本维护的中英双语更新日志，并让“当前版本必须有更新日志”成为发布三线安装包之前的可执行门禁。更新日志是 GitHub Release 正文的唯一来源；Release 正文在中英文之间使用分割线，发布标签统一使用 `v<版本>` 形式，仓库主页 README 持续说明本 fork 相对上游的用户可见更新。

## Requirements

### Requirement: 仓库根目录维护 Keep a Changelog 格式的更新日志

`CHANGELOG.md` 必须位于仓库根目录，使用 Keep a Changelog 的版本节和变更分类结构，最新版本在前。文件头部说明格式来源、版本方案（Debian 风格的上游版本 + 包修订号，不采用 SemVer）以及中英双语的书写约定：每个版本先列中文分类和条目，再列对应的英文分类和条目。

#### Scenario: 文件结构有效

- **WHEN** 读取 `CHANGELOG.md`
- **THEN** 顶部存在 `## [Unreleased]`
- **AND** 其后每个已发布版本使用 `## [<版本>] - YYYY-MM-DD` 标题
- **AND** 版本按从新到旧排列
- **AND** 文件底部为 `Unreleased` 和各版本提供 compare 或 releases 链接

#### Scenario: 变更分类固定

- **WHEN** 版本节内出现分类标题
- **THEN** 中文块只允许 `### 新增`、`### 变更`、`### 弃用`、`### 移除`、`### 修复`、`### 安全`
- **AND** 英文块只允许 `### Added`、`### Changed`、`### Deprecated`、`### Removed`、`### Fixed`、`### Security`
- **AND** 不出现空分类；没有内容的分类直接省略
- **AND** 不新增 `性能`、`内部`、`依赖` 等 Keep a Changelog 之外的分类

### Requirement: 每个版本先中文块后英文块

每个版本节先列出全部分类标题和条目的中文块，空行之后再列出对应的英文块；英文分类必须与中文分类一一对应且顺序相同。两种语言表达同一组用户可见的变化；不得只更新一种语言或让两种语言描述不同内容。条目不得使用 `<br>` 把两种语言混在同一个列表项内。

#### Scenario: 双语分块有效

- **WHEN** 校验某个版本节
- **THEN** 中文分类和条目全部位于英文分类之前
- **AND** 每个中文分类都有对应的英文分类（如 `修复` 对应 `Fixed`），且顺序一致
- **AND** 中文块和英文块都至少包含一个分类和条目
- **AND** 条目描述用户可感知的变化，而不是提交哈希、文件重命名或纯内部重构

#### Scenario: 仓库内不插入分割线

- **WHEN** 读取 `CHANGELOG.md` 的任何版本节
- **THEN** 中文块与英文块之间不使用 `---`、`<hr>` 或其他 Markdown 分隔线
- **AND** 分割线只由 `Scripts/changelog.py` 在生成 Release 正文时插入

### Requirement: 已发布版本具备完整历史

当前回填 `2.5.1-16`（2026-12-09）和 `2.5.1-18`（2026-12-13）两个已公开发布的版本。条目依据对应提交和归档材料整理，只记录用户可见变化；标签实际包含的用户可见改动必须记录在对应版本节，而不是留在 `Unreleased`。

#### Scenario: 2.5.1-18 条目准确

- **WHEN** 阅读 `2.5.1-18` 条目
- **THEN** 至少覆盖：新安装默认使用“系统”主题、升级包时提供 RootHide 转换、从搜索列表下载安装包、更新屏蔽规则在重装后保留、安装/卸载队列显示阶段进度
- **AND** 包含标签实际包含的隐私改动：下载分析默认关闭、移除后台刷新提示、通知改为在设置页手动开启
- **AND** 不把 `build:`、`chore:`、归档文档等内部改动写成用户更新内容

#### Scenario: 2.5.1-16 条目准确

- **WHEN** 阅读 `2.5.1-16` 条目
- **THEN** 至少覆盖：在 Sileo 内转换兼容插件、从详情页下载和分享原始安装包、已安装文件树与大小、屏蔽更新、源管理增强和 522 处理
- **AND** 不把上游同步本身或未验证的能力写成已验证

### Requirement: 校验脚本检查当前版本条目

`Scripts/changelog.py` 只使用 Python 标准库，默认从脚本位置解析仓库根目录，并允许用 `--root` 指定其他根目录以便测试。`--check` 默认读取 `Sileo.xcodeproj/project.pbxproj` 中唯一的 `MARKETING_VERSION`，确认 `CHANGELOG.md` 中存在对应版本节且结构有效。

#### Scenario: 当前版本存在且有效

- **WHEN** 运行 `python3 Scripts/changelog.py --check`
- **THEN** 退出码为 0
- **AND** 不输出错误信息

#### Scenario: 当前版本缺失

- **WHEN** `CHANGELOG.md` 中没有当前 `MARKETING_VERSION` 的版本节
- **THEN** 退出码非 0
- **AND** 错误信息包含缺失的版本号和应添加的标题 `## [<版本>] - YYYY-MM-DD`

#### Scenario: 结构无效

- **WHEN** 版本日期不是 `YYYY-MM-DD`、版本重复、版本顺序不是从新到旧、出现未知分类、空分类、缺少中文或英文块、英文分类与中文分类不镜像，或条目使用 `<br>` 混排
- **THEN** 退出码非 0
- **AND** 错误信息指出具体文件、版本和问题

### Requirement: 提取单个版本的 Release 正文

`Scripts/changelog.py --notes <版本>` 输出该版本节的 Markdown 正文，供 GitHub Release 使用；输出不包含其他版本、`[Unreleased]`、文件头部说明或底部链接。加 `--github` 时，在其后追加适用环境与验证状态表、三线附件 SHA-256 占位，形成完整 Release 正文。

#### Scenario: 中英文块之间插入分割线

- **WHEN** 运行 `python3 Scripts/changelog.py --notes <版本>`
- **THEN** 中文分类块和英文分类块之间恰好出现一次 `---`
- **AND** `---` 前后各有一个空行
- **AND** 输出其余内容与对应版本节一致，不增加或删除条目

#### Scenario: 提取 2.5.1-18

- **WHEN** 运行 `python3 Scripts/changelog.py --notes 2.5.1-18`
- **THEN** 输出以该版本节第一个分类标题或条目开始
- **AND** 输出在下一个 `## [` 标题前结束
- **AND** 不包含其他版本标题和 `[Unreleased]`

#### Scenario: 生成完整 Release 正文

- **WHEN** 运行 `python3 Scripts/changelog.py --notes 2.5.1-18 --github`
- **THEN** 更新内容位于正文开头，并包含中英文块之间的 `---`
- **AND** 其后是 rootful、rootless、RootHide 的适用环境与验证状态表，状态为待填写
- **AND** 最后是三个附件的 SHA-256 占位，文件名包含 `2.5.1-18`

#### Scenario: 提取不存在的版本

- **WHEN** `--notes` 指定的版本不存在
- **THEN** 退出码非 0
- **AND** 错误信息列出可用版本或明确说明该版本缺失

### Requirement: 三线构建前执行发布门禁

`Scripts/build_packages.sh` 在创建任何 scheme 的构建之前调用 `Scripts/changelog.py --check`。校验失败时脚本立即退出，不开始 rootful、rootless 或 RootHide 构建。

#### Scenario: 缺少更新日志时提前失败

- **WHEN** 当前 `MARKETING_VERSION` 没有对应的 `CHANGELOG.md` 版本节
- **THEN** `build_packages.sh` 在第一个 scheme 构建前以非 0 退出
- **AND** 输出包含缺失版本和修复提示

#### Scenario: 更新日志有效时正常构建

- **WHEN** 当前版本条目存在且结构有效
- **THEN** 校验通过并继续原有的三线构建流程
- **AND** 不改变构建产物、架构、签名、命名或包内容

### Requirement: 发布标签统一使用 v 前缀

Git 发布标签使用 `v<版本>` 形式，例如 `v2.5.1-18`；包版本、`CHANGELOG.md` 版本节和资产文件名继续使用不带 `v` 的 `<版本>`。发布工作流从标签中去除可选的 `v` 前缀得到包版本，并把标签本身作为 Release 标题；标题不再包含 `Sileo` 等软件名。

#### Scenario: 标签触发发布

- **WHEN** 推送形如 `v2.5.1-18` 的标签
- **THEN** Release 工作流被触发
- **AND** 构建使用去除 `v` 后的包版本定位 `CHANGELOG.md` 版本节和资产文件

#### Scenario: 手动触发发布

- **WHEN** 通过 `workflow_dispatch` 输入标签 `v2.5.1-18`
- **THEN** 工作流把标签规范为 `v` 前缀形式
- **AND** 创建的 Release 标签和标题均为 `v2.5.1-18`

#### Scenario: 标题不含软件名

- **WHEN** Release 创建或更新
- **THEN** 标题等于发布标签（例如 `v2.5.1-18`）
- **AND** 不拼接 `Sileo` 或其他软件名

### Requirement: 现有发布迁移到 v 前缀

现有 `2.5.1-18` 标签和 GitHub Release 迁移为 `v2.5.1-18`：新 Release 成功创建后，删除旧的 `2.5.1-18` 标签和 `Sileo 2.5.1-18` Release，保留三个 deb 资产且不重新签名或修改包内容。

#### Scenario: 迁移完成

- **WHEN** 迁移执行完成
- **THEN** 本地和远端存在 `v2.5.1-18` 标签
- **AND** 远端 Release 的标签和标题均为 `v2.5.1-18`，包含 rootful、rootless、RootHide 三个 deb
- **AND** 旧 `2.5.1-18` 标签和旧 Release 不再存在

### Requirement: README 持续说明与上游的差异

`README.md` 和 `README.en.md` 必须包含与上游对比的功能主题摘要，覆盖本 fork 的用户可见改动，并链接 `CHANGELOG.md` 和上游仓库。用户可见功能、默认行为或发布方式发生变化时，同步更新两份 README；不要求逐提交或逐版本罗列。

#### Scenario: 中文 README 包含差异章节

- **WHEN** 读取 `README.md`
- **THEN** 存在「与上游的差异」章节
- **AND** 按功能主题覆盖转换、下载与分享、版本选择、更新屏蔽、翻译、文件树、源管理、大小显示、主题、隐私与通知等当前 fork 改动
- **AND** 链接到 `CHANGELOG.md` 与上游仓库

#### Scenario: 英文 README 与中文对应

- **WHEN** 读取 `README.en.md`
- **THEN** 存在「Differences from upstream」章节
- **AND** 主题、事实和链接与中文 README 一致

### Requirement: GitHub Release 使用更新日志并保留现有信息

每次发布 GitHub Release 时，正文以 `--notes <版本>` 的输出开头，其中中英文块之间包含分割线；其后保留现有适用环境与验证状态表、附件 SHA-256。不得把未验证的 scheme 写成已通过真机测试。

#### Scenario: Release 正文结构

- **WHEN** 创建某个版本的 GitHub Release
- **THEN** 正文开头是该版本的中英双语更新内容，并在两种语言之间显示分割线
- **AND** 之后是适用环境与验证状态表
- **AND** 最后是三个附件的 SHA-256
- **AND** 更新内容与 `CHANGELOG.md` 对应版本节一致（不含仓库内不存在的分割线）
- **AND** 可使用 `--notes <版本> --github` 生成该结构，再填写实际验证状态和 SHA

### Requirement: 维护规则可被后续会话执行

`AGENTS.md` 增加简短的发版、更新日志和 README 规则：修改 `MARKETING_VERSION` 时同步更新 `CHANGELOG.md`；发布前运行 `--check`；标签使用 `v<版本>` 且 Release 标题等于标签；用 `--notes` 生成带分割线的 Release 正文；用户可见变化时同步 `README.md` 与 `README.en.md`；没有条目不得发版。

#### Scenario: 后续会话遵循规则

- **WHEN** 后续 Agent 会话准备发布新版本
- **THEN** 能在 `AGENTS.md` 找到版本号、changelog、标签、Release 正文和 README 的对应步骤
- **AND** 规则不要求引入第三方工具或联网

## Non-goals

- 不自动推断版本号或自动发版。
- 不引入 semantic-release、release-please、git-cliff、Node 工具链或 CI 发布流程之外的自动生成工具。
- 不修改 `SileoDepiction`、应用内 depiction 或应用 UI。
- 不改变安装包内容、三线产物命名、签名或架构。
- 不在 `CHANGELOG.md` 内插入分割线。
- 不重命名 `2.5.1-16` 或其他历史标签。
- 不逐条翻译全部提交，只记录用户可见变化。
