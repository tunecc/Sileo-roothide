# Changelog

本项目的所有重要变更都记录在此文件。

格式基于 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)；六类变更与 2.0.0 规范一致。版本号使用 Debian 风格：`上游版本-包修订号`（例如 `2.5.1-18`），不采用 Semantic Versioning。

每条变更先写中文，再用 `<br>` 换行写英文；分类标题固定为中英并列。这里只记录用户可见的变化，不粘贴 git log。发布前运行 `python3 Scripts/changelog.py --check`，并用 `python3 Scripts/changelog.py --notes <版本> --github` 生成 GitHub Release 正文（更新内容、环境表和 SHA 占位）。

## [Unreleased]

### 变更 / Changed

- 下载分析默认关闭，不再在启动时自动弹窗；可在「设置 → 关于 → Download Analytics」中手动开启。<br>Download analytics is now off by default and no longer prompts on launch; you can opt in from Settings → About → Download Analytics.
- 移除后台 App 刷新提示弹窗，后台刷新功能保持不变。<br>Removed the background app refresh prompt; background refresh itself is unchanged.
- 启动时不再请求通知权限，改为在设置页的「更新通知」开关中手动开启；已允许通知的用户保持开启。<br>Notification permission is no longer requested on launch; enable update notifications with the Update Notifications switch in Settings. Users who already allowed notifications stay enabled.

## [2.5.1-18] - 2026-12-13

### 新增 / Added

- 在搜索结果列表长按插件即可下载安装包；插件列表中的「获取」按钮改名为「安装」。<br>Long-press a package in search results to download its archive; the Get button is now labeled Install.
- 安装和卸载队列在所有批次中显示当前阶段和进度，包括准备、下载、转换、安装或卸载、完成。<br>The install and uninstall queue now shows the current phase and progress for every batch, including prepare, download, convert, install or uninstall, and finish.

### 变更 / Changed

- 新安装默认使用「系统」主题，跟随系统浅色或深色外观；已保存的主题选择保持不变。<br>New installs default to the System theme and follow the system light or dark appearance; existing theme choices are unchanged.

### 修复 / Fixed

- 修复直接升级插件时绕过 RootHide 转换、更新后的 rootless 包显示为未更新的问题。<br>Fixed direct upgrades bypassing RootHide conversion and showing an updated rootless package as not updated.
- 修复从搜索结果列表下载安装包时，进度弹窗和分享面板被搜索界面遮挡的问题。<br>Fixed the progress alert and share sheet being hidden behind the search interface when downloading an archive from the results list.
- 修复更新屏蔽规则在重装 Sileo 后丢失的问题。<br>Fixed update block rules being lost after reinstalling Sileo.

## [2.5.1-16] - 2026-12-09

### 新增 / Added

- 在安装队列内转换兼容插件，支持 WCRefine 这类包标识含大写字母的插件，无需另装转换器。<br>Convert compatible packages inside the install queue, including packages with mixed-case IDs such as WCRefine, without a separate converter.
- 从插件详情页下载并分享原始 `.deb` 安装包。<br>Download and share the original `.deb` archive from package details.
- 以树状列表查看已安装文件及大小，并可跳转到 Filza 或 Fila。<br>Browse installed files as a tree with file sizes, and open them in Filza or Fila.
- 按插件永久屏蔽更新或只跳过当前版本，并在「设置 → 已屏蔽更新」中管理规则。<br>Block updates permanently or skip only the current version, with rules managed in Settings.
- 插件描述支持整页翻译、仅译文和双语对照，并可使用系统翻译。<br>Translate package descriptions as a full page, translation only, or side-by-side bilingual view using system translation.
- 长按详情页的安装或更改按钮，可选择版本、下载安装包或查看包信息。<br>Long-press Install or Modify on package details to choose a version, download the archive, or view package information.
- 软件源支持搜索、停用和导出，并可对超时与网站错误分别设置自动停用和分组恢复。<br>Search, disable, and export sources, with separate automatic disabling and grouped recovery for timeouts and website errors.

### 修复 / Fixed

- 修复从搜索结果打开详情再返回时搜索状态丢失、切出应用后安装队列弹窗不恢复的问题。<br>Fixed search state loss when returning from a result and queue popup restoration after switching away from Sileo.
- 修复部分软件源返回 HTTP 522 时被错误归类的问题，现在按超时或网站错误处理并可自动停用。<br>Fixed HTTP 522 handling so sources are classified as timeouts or website errors and can be auto-disabled.
- 修复软件源同时提供 RootHide 和 rootless 包时无法访问较新 rootless 版本的问题。<br>Fixed access to newer rootless versions when a source also provides a RootHide package.
- 修复网络失败导致 Markdown 描述页面卡住的问题。<br>Fixed Markdown description pages hanging after a network failure.

[Unreleased]: https://github.com/tunecc/Sileo-roothide/compare/2.5.1-18...HEAD
[2.5.1-18]: https://github.com/tunecc/Sileo-roothide/compare/2.5.1-16...2.5.1-18
[2.5.1-16]: https://github.com/tunecc/Sileo-roothide/releases/tag/2.5.1-16
