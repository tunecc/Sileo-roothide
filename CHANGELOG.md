# Changelog

本项目的所有重要变更都记录在此文件。

格式基于 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)；六类变更与 2.0.0 规范一致。版本号使用 Debian 风格：`上游版本-包修订号`（例如 `2.5.1-18`），不采用 Semantic Versioning；Git 发布标签使用 `v` 前缀（例如 `v2.5.1-18`），包版本和本文件版本节仍写 `2.5.1-18`。

每个版本先列中文分类和条目，空行之后再列对应的英文分类（`Added`、`Changed`、`Deprecated`、`Removed`、`Fixed`、`Security`）和条目；两种语言表达同一组用户可见变化。这里只记录用户可见的变化，不粘贴 git log。发布前运行 `python3 Scripts/changelog.py --check`，并用 `python3 Scripts/changelog.py --notes <版本>` 生成 GitHub Release 正文；生成的正文会在中文块与英文块之间插入 `---` 分割线，本文件内不加。Release 正文只写更新内容，不再附环境表、验证状态或 SHA-256。

## [Unreleased]

## [2.5.1-28] - 2026-12-30

### 新增

- RootHide 下「可更新」现在也会提示可通过内置转换升级的 rootless 新版本，同版本仍优先原生 roothide 包；点击更新和「全部更新」时自动进入转换队列，角标和屏蔽更新规则也包含这些更新。

### Added

- On RootHide, **Updates** now also surfaces newer rootless versions that can be installed through the built-in converter, with native roothide packages still preferred for the same version. Single updates and **Upgrade All** route them through the conversion queue, and the badge count and update-blocking rules include them.

## [2.5.1-27] - 2026-12-28

### 修复

- 修复手动刷新单个软件源、添加或导入软件源时，如果已有刷新正在进行，该请求会被忽略或需要等待整轮结束的问题：这些显式刷新现在会作为优先任务插入当前刷新轮次，排在所有待刷新源之前并立即开始，已在队列中的源会被提升到队首，正在刷新的同一源直接复用结果而不会重复请求。

### Fixed

- Fixed manual refresh of a single source and refresh after adding or importing sources being ignored or waiting for the whole round when another refresh is already running: these explicit refreshes are now inserted as priority jobs in the active round, run ahead of all pending sources and start immediately; a source already queued is promoted to the front, and a source already in flight is reused without a duplicate request.

## [2.5.1-26] - 2026-12-22

### 变更

- 软件源刷新复用 HTTP 连接：同一轮次共享 URLSession，减少重复 TCP/TLS 握手；Auto 并发在 Wi-Fi/有线下为 6、蜂窝为 4，同一主机的源最多 3 个同时在途。

### Changed

- Source refresh now reuses HTTP connections: downloads in a round share a URLSession to avoid repeated TCP/TLS handshakes; Auto concurrency is now 6 on Wi-Fi/wired Ethernet and 4 on cellular, with at most 3 sources per host in flight.

## [2.5.1-25] - 2026-12-19

### 变更

- 自动并发下的刷新更稳健：默认同时刷新不超过 4 个源（仍可在设置中手动覆盖），停滞的源让出槽位后自适应提升，最多 12 个。

### 修复

- 修复网络拥堵或并发过高时，正常软件源被误判为超时并自动停用、导致刷新后软件源越来越少的问题；当一轮刷新中大部分源超时（整体网络异常）时，这些超时不再计入自动停用。
- 修复单个源在建立连接或等待响应期间被提前取消的问题：收到响应、持续下载和处理索引都记为进度，只有真正停滞的源会按「软件源刷新超时」设置超时并让出并发槽位。
- 修复刷新进行中再次点击刷新会叠加多轮请求的问题，同一时间只运行一轮刷新。

### Changed

- Auto refresh concurrency is now more conservative: at most 4 sources are refreshed at once by default (still overridable in Settings), and the adaptive limit rises when stalled sources yield their slots, up to 12.

### Fixed

- Fixed healthy sources being treated as timed out and automatically disabled under network congestion or high concurrency, which made the source list shrink after each refresh; when most sources in a round time out (an overall network problem), those timeouts no longer count toward auto-disable.
- Fixed individual sources being cancelled early while connecting or waiting for a response: response arrival, ongoing download progress, and index processing now count as activity, so only truly stalled sources time out according to the Source Refresh Timeout setting and free up their concurrency slot.
- Fixed tapping Refresh again while a round is already running starting overlapping rounds; only one refresh round runs at a time.

## [2.5.1-24] - 2026-12-18

### 变更

- 「已禁用的软件源」改为按失效类别分组：手动禁用、地址失效（404 · 410）、超时和其他；每行显示最近一次失败原因与时间。
- 软件源刷新更稳健：并行获取 Release 和索引；索引与 Release 摘要不一致时，自动尝试 Release 列出的其他可用压缩格式，避免因 CDN 新旧文件混杂导致刷新失败。
- 支持多架构和多组件软件源：优先使用 Release 列出的架构，依次回退到设备支持的架构，并合并同一软件源的多个组件索引。
- 同一轮刷新中，一个源完全无响应时，同一主机的其余源本轮不再重复请求并保留上次结果；解压和处理大型索引期间也不会被误判为停滞。

### 修复

- 修复部分软件源只读取第一个组件索引、无法显示其他组件软件包的问题。

### Changed

- **Disabled Sources** is now grouped by failure type: manual, invalid address (404 · 410), timeout, and other; each row shows the latest failure reason and time.
- Source refresh is more resilient: Release and the index are downloaded in parallel, and when an index does not match the Release digest, Sileo automatically tries other available compression formats listed by Release so mixed CDN versions no longer fail the refresh.
- Sources with multiple architectures or components are supported: Sileo prefers the architectures listed in Release, falls back through the device's supported architectures, and merges index files from multiple components of the same source.
- When a source does not respond at all during a refresh round, the remaining sources on the same host are not requested again in that round and keep their previous results; decompressing and processing large indexes no longer causes a busy source to be treated as stalled.

### Fixed

- Fixed some sources only reading the first component index and missing packages from other components.

## [2.5.1-23] - 2026-12-17

### 变更

- 软件源刷新改为按进度判断卡住的源：缓慢但持续下载的源不会被误判超时，停滞的源会让出并发槽位并自动重试其余源。
- 仅 404/410 等明确失效的地址会累计触发自动禁用；429 限流、5xx 服务端错误、源内容损坏和 CDN 不一致不再被误判为永久失效，离线状态也不记为源失败。

### 修复

- 修复软件源 Release 与 Packages 摘要不一致或 Packages 无法解压时清空本地软件包列表并删除缓存的问题，现在保留原有缓存并报告原因。
- 修复网络请求无响应时被错误记为 HTTP 522 的问题，真实 HTTP 522 仍按原方式处理。

### Changed

- Source refresh now judges stalled sources by activity: slowly progressing downloads are not timed out, while stalled sources give their slots to others and the rest retry automatically.
- Only definitive failures such as 404/410 count toward auto-disable; rate limits, server errors, damaged source data, and CDN inconsistencies are no longer treated as permanent failure, and being offline does not count against a source.

### Fixed

- Fixed a hash mismatch or decompression failure clearing the local package list and deleting cached Packages; the existing cache is kept and the reason is reported.
- Fixed network failures without an HTTP response being recorded as HTTP 522; real HTTP 522 responses are handled as before.

## [2.5.1-22] - 2026-12-15

### 变更

- 长按菜单中的「屏蔽更新」改为在长按菜单内展开两选项子面板，选择「永久屏蔽」或「屏蔽此版本」；不再弹出底部系统操作表。

### Changed

- Block Updates in long-press menus now expands an in-menu two-option submenu for Block Permanently or Block This Version instead of a bottom action sheet.

## [2.5.1-21] - 2026-12-15

### 修复

- 修复在更新列表等长按菜单中点击「屏蔽更新」不弹出范围选择的问题。
- 修复设置页点击「长按描述翻译」没有反应的问题。

### Fixed

- Fixed Block Updates in long-press menus such as the updates list not showing the blocking options.
- Fixed tapping Long-Press Translation in Settings doing nothing.

## [2.5.1-20] - 2026-12-14

### 变更

- 软件包详情页和操作按钮长按菜单中的屏蔽更新合并为一个入口：有可用新版本时再选择屏蔽此版本或永久屏蔽，没有新版本时直接永久屏蔽。

### Changed

- Package details and the action button long-press menu now use one Block Updates entry: choose the current version or permanent blocking when a newer version is available, and block permanently when none is available.

## [2.5.1-19] - 2026-12-13

### 新增

- 在「更新动态」页长按插件条目即可下载安装包，与搜索结果、已安装和更新列表的长按下载行为一致。

### Added

- Long-press a package in the News feed to download its archive, matching the long-press download in search results, installed, and updates lists.

## [2.5.1-18] - 2026-12-13

### 新增

- 在搜索结果列表长按插件即可下载安装包；插件列表中的「获取」按钮改名为「安装」。
- 安装和卸载队列在所有批次中显示当前阶段和进度，包括准备、下载、转换、安装或卸载、完成。

### 变更

- 新安装默认使用「系统」主题，跟随系统浅色或深色外观；已保存的主题选择保持不变。
- 下载分析默认关闭，不再在启动时自动弹窗；可在「设置 → 关于 → Download Analytics」中手动开启。
- 移除后台 App 刷新提示弹窗，后台刷新功能保持不变。
- 启动时不再请求通知权限，改为在设置页的「更新通知」开关中手动开启；已允许通知的用户保持开启。

### 修复

- 修复直接升级插件时绕过 RootHide 转换、更新后的 rootless 包显示为未更新的问题。
- 修复从搜索结果列表下载安装包时，进度弹窗和分享面板被搜索界面遮挡的问题。
- 修复更新屏蔽规则在重装 Sileo 后丢失的问题。

### Added

- Long-press a package in search results to download its archive; the Get button is now labeled Install.
- The install and uninstall queue now shows the current phase and progress for every batch, including prepare, download, convert, install or uninstall, and finish.

### Changed

- New installs default to the System theme and follow the system light or dark appearance; existing theme choices are unchanged.
- Download analytics is now off by default and no longer prompts on launch; you can opt in from Settings → About → Download Analytics.
- Removed the background app refresh prompt; background refresh itself is unchanged.
- Notification permission is no longer requested on launch; enable update notifications with the Update Notifications switch in Settings. Users who already allowed notifications stay enabled.

### Fixed

- Fixed direct upgrades bypassing RootHide conversion and showing an updated rootless package as not updated.
- Fixed the progress alert and share sheet being hidden behind the search interface when downloading an archive from the results list.
- Fixed update block rules being lost after reinstalling Sileo.

## [2.5.1-16] - 2026-12-09

### 新增

- 在安装队列内转换兼容插件，支持 WCRefine 这类包标识含大写字母的插件，无需另装转换器。
- 从插件详情页下载并分享原始 `.deb` 安装包。
- 以树状列表查看已安装文件及大小，并可跳转到 Filza 或 Fila。
- 按插件永久屏蔽更新或只跳过当前版本，并在「设置 → 已屏蔽更新」中管理规则。
- 插件描述支持整页翻译、仅译文和双语对照，并可使用系统翻译。
- 长按详情页的安装或更改按钮，可选择版本、下载安装包或查看包信息。
- 软件源支持搜索、停用和导出，并可对超时与网站错误分别设置自动停用和分组恢复。

### 修复

- 修复从搜索结果打开详情再返回时搜索状态丢失、切出应用后安装队列弹窗不恢复的问题。
- 修复部分软件源返回 HTTP 522 时被错误归类的问题，现在按超时或网站错误处理并可自动停用。
- 修复软件源同时提供 RootHide 和 rootless 包时无法访问较新 rootless 版本的问题。
- 修复网络失败导致 Markdown 描述页面卡住的问题。

### Added

- Convert compatible packages inside the install queue, including packages with mixed-case IDs such as WCRefine, without a separate converter.
- Download and share the original `.deb` archive from package details.
- Browse installed files as a tree with file sizes, and open them in Filza or Fila.
- Block updates permanently or skip only the current version, with rules managed in Settings.
- Translate package descriptions as a full page, translation only, or side-by-side bilingual view using system translation.
- Long-press Install or Modify on package details to choose a version, download the archive, or view package information.
- Search, disable, and export sources, with separate automatic disabling and grouped recovery for timeouts and website errors.

### Fixed

- Fixed search state loss when returning from a result and queue popup restoration after switching away from Sileo.
- Fixed HTTP 522 handling so sources are classified as timeouts or website errors and can be auto-disabled.
- Fixed access to newer rootless versions when a source also provides a RootHide package.
- Fixed Markdown description pages hanging after a network failure.

[Unreleased]: https://github.com/tunecc/Sileo-roothide/compare/2.5.1-28...HEAD
[2.5.1-28]: https://github.com/tunecc/Sileo-roothide/compare/2.5.1-27...2.5.1-28
[2.5.1-27]: https://github.com/tunecc/Sileo-roothide/compare/2.5.1-26...2.5.1-27
[2.5.1-26]: https://github.com/tunecc/Sileo-roothide/compare/2.5.1-25...2.5.1-26
[2.5.1-25]: https://github.com/tunecc/Sileo-roothide/compare/2.5.1-24...2.5.1-25
[2.5.1-24]: https://github.com/tunecc/Sileo-roothide/compare/2.5.1-23...2.5.1-24
[2.5.1-23]: https://github.com/tunecc/Sileo-roothide/compare/2.5.1-22...2.5.1-23
[2.5.1-22]: https://github.com/tunecc/Sileo-roothide/compare/2.5.1-21...2.5.1-22
[2.5.1-21]: https://github.com/tunecc/Sileo-roothide/compare/2.5.1-20...2.5.1-21
[2.5.1-20]: https://github.com/tunecc/Sileo-roothide/compare/2.5.1-19...2.5.1-20
[2.5.1-19]: https://github.com/tunecc/Sileo-roothide/compare/2.5.1-18...2.5.1-19
[2.5.1-18]: https://github.com/tunecc/Sileo-roothide/compare/2.5.1-16...2.5.1-18
[2.5.1-16]: https://github.com/tunecc/Sileo-roothide/releases/tag/2.5.1-16
