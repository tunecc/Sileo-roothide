# package-archive-sharing Specification

## Purpose
Let users download a chosen version of a repository package from its detail page and share the verified original Debian archive.

## Requirements

### Requirement: 从详情页长按下载安装包
Sileo SHALL 在有软件源安装包的已安装及未安装插件详情页提供「下载安装包」（Download Package）长按操作，同时保留现有版本选项和短按行为。

#### Scenario: 页头或导航栏长按
- **WHEN** 用户长按详情页当前可见的获取或操作按钮
- **THEN** 菜单包含下载安装包操作，选择它下载所选版本的原始 .deb，安装队列不发生变化

#### Scenario: 已安装插件
- **WHEN** 用户长按已安装插件的详情页按钮
- **THEN** 在 Modify 的长按菜单提供下载安装包，从已启用的软件源找到同一插件的可下载版本；没有可下载版本时保留原菜单。

#### Scenario: 只在多个版本时选择
- **WHEN** 用户选择下载安装包
- **THEN** 从全部已启用的软件源按包标识查找。只有一个不同版本时直接下载，优先当前详情页的源。有多个不同版本时按软件源分组，每组按 Debian 版本从新到旧列出。相同版本在单个源内只列一次，在不同源分别保留。选择的源和版本决定实际下载的文件。

### Requirement: 将完整原包交给系统分享
Sileo SHALL 遵守软件源下载权限，成功后将校验通过的本地 .deb 文件交给系统分享面板。

#### Scenario: 成功下载
- **WHEN** 下载完成并通过该软件源提供的完整性校验
- **THEN** 自动展示一次系统分享面板，接收方可读取原始 .deb 文件，包含需要 RootHide 转换的包

#### Scenario: 取消或失败
- **WHEN** 用户取消下载、软件源拒绝访问、网络或校验失败
- **THEN** 结束本次操作并清理临时文件，失败时说明原因，不弹出分享面板；用户可以再次发起下载

#### Scenario: 分享结束
- **WHEN** 用户完成或取消系统分享
- **THEN** 释放本次导出的临时文件，保留接收方保存的副本

### Requirement: Download a package from list long-press menus
Sileo SHALL offer "Download Package" in the long-press context menu for packages shown in list pages (search results, installed, and updates) when the package has at least one downloadable version from an enabled repository, and SHALL run the same verified archive export and share flow as the package detail page.

#### Scenario: Choosing a version starts the export
- **WHEN** the user chooses Download Package from a list context menu and selects a version, or the only downloadable version is used directly
- **THEN** a progress alert appears on the visible list page, the selected version's archive downloads and verifies, and exactly one system share sheet is presented on success

#### Scenario: No downloadable version
- **WHEN** the package has no downloadable archive from any enabled repository
- **THEN** the list context menu omits Download Package

#### Scenario: Failure or cancellation on the list page
- **WHEN** authorization, transfer, or verification fails, or the user cancels the progress alert
- **THEN** no share sheet is presented, the failure reason is shown on the list page when applicable, and the export can be started again
