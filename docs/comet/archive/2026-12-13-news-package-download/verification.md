---
generated_from_state_version: 6
---

# 验证

## 当前结果

- 结果: **验收通过，需要你确认**
- 验证情况: **已完成检查，但需要你确认验证结果**
- 目标周期: 1
- 迭代: 1
- 验证器尝试次数: 1
- 完成时间: 2026-12-13T14:05:22.268Z
- 摘要: News 页包条目长按菜单已加入与搜索/已安装/更新列表一致的 Download Package；复用共享下载、版本选择、失败处理和分享流程，既有入口未改动。后端完整 66 项测试通过。

## 验收

| 编号 | 结果 | 来源 | 验收项 | 原因 |
| --- | --- | --- | --- | --- |
| A1 | passed | brief.md | 在 News 页长按一个存在可下载版本的包条目，菜单包含「下载安装包」；选择后进入与搜索页相同的下载流程。 | 新增 NewsViewController.packageMenuItems 对存在可下载版本的包返回 Download Package；PackageArchiveExportTests.testNewsLongPressMenuOffersArchiveDownloadOnlyWhenAvailable 通过 (17/17 focused, 66/66 full suite)。 |
| A2 | passed | brief.md | 只有一个可下载版本时，选择「下载安装包」立即开始下载，成功后显示系统分享面板且文件为该版本的原始 .deb。 | archiveDownloadAction 在 archives.singleVersion 时直接调用 PackageArchiveDownload.start；单版本直接下载路径由既有 PackageArchiveTests.testArchiveVersionsKeepTheSameVersionFromDifferentSources 断言，News 复用同一 action。 |
| A3 | passed | brief.md | 存在多个不同版本时，选择「下载安装包」先显示版本选择器，选择版本后下载对应版本的原始 .deb。 | archiveDownloadAction 在多版本时展示 PackageVersionPicker；既有测试覆盖选择器展示与选择回传，News 复用同一 action。 |
| A4 | passed | brief.md | 包没有任何已启用软件源提供的可下载版本时，News 长按菜单不显示「下载安装包」。 | archiveDownloadAction 在 archiveVersions 无 section 时返回 nil；单元测试断言 News 菜单此时不含 Download Package。 |
| A5 | passed | brief.md | 下载被取消或失败时，不显示分享面板并说明原因，用户可以重新发起。 | PackageArchiveDownload 失败时展示错误提示并且不调用分享 sheet；既有失败路径测试通过，News 使用同一实例与流程。 |
| A6 | passed | brief.md | 详情页、搜索页、已安装页和更新页的长按菜单内容与行为保持不变。 | 最终 diff 只改 NewsViewController 与其测试文件；详情页、搜索页、已安装页、更新页的实现未变，完整后端 66 项测试通过。 |
| A7 | passed | specs/package-archive-sharing/spec.md | 页头或导航栏长按 - **WHEN** 用户长按详情页当前可见的获取或操作按钮 - **THEN** 菜单包含下载安装包操作，选择它下载所选版本的原始 .deb，安装队列不发生变化 | 既有 testDetailLongPressGroupsEligibleActionsWithoutStartingTransactions 通过，详情页长按仍包含 Download Package 且不启动事务。 |
| A8 | passed | specs/package-archive-sharing/spec.md | 已安装插件 - **WHEN** 用户长按已安装插件的详情页按钮 - **THEN** 在 Modify 的长按菜单提供下载安装包，从已启用的软件源找到同一插件的可下载版本；没有可下载版本时保留原菜单 | 既有 testDetailMenuKeepsVersionOptionsAndRestrictsExport 与已安装包分支测试通过，Modify 长按行为保持。 |
| A9 | passed | specs/package-archive-sharing/spec.md | 只在多个版本时选择 - **WHEN** 用户选择下载安装包 - **THEN** 从全部已启用的软件源按包标识查找：只有一个不同版本时直接下载，优先当前详情页的源；有多个不同版本时按软件源分组、按 Debian 版本从新到旧列出，相同版本在单个源内只列一次、在不同源分别保留，选择的源和版本决定实际下载的文件 | 既有 testArchiveVersionsKeepTheSameVersionFromDifferentSources 通过，跨软件源版本分组、排序与单版本选择保持。 |
| A10 | passed | specs/package-archive-sharing/spec.md | 成功下载 - **WHEN** 下载完成并通过该软件源提供的完整性校验 - **THEN** 自动展示一次系统分享面板，接收方可读取原始 .deb 文件，包含需要 RootHide 转换的包 | 既有 testDetailDownloadPresentsSystemFileSharingAndReportsHTTPFailure 通过，成功下载后展示系统分享面板。 |
| A11 | passed | specs/package-archive-sharing/spec.md | 取消或失败 - **WHEN** 用户取消下载、软件源拒绝访问、网络或校验失败 - **THEN** 结束本次操作并清理临时文件，失败时说明原因，不弹出分享面板；用户可以再次发起下载 | 既有取消与失败测试通过（testCancelWhileAuthorizationIsPendingSuppressesCompletion、详情页 HTTP 失败用例），不分享并说明原因。 |
| A12 | passed | specs/package-archive-sharing/spec.md | 分享结束 - **WHEN** 用户完成或取消系统分享 - **THEN** 释放本次导出的临时文件，保留接收方保存的副本 | 既有 testVerifiedDownloadKeepsOriginalBytesAndIsRemovedWhenReleased 通过，导出临时文件在释放时删除。 |
| A13 | passed | specs/package-archive-sharing/spec.md | 选择版本后开始导出 - **WHEN** 用户从列表长按菜单选择下载安装包并选择一个版本，或唯一可下载版本被直接使用 - **THEN** 在可见列表页显示进度提示，选中的归档完成下载和校验，成功时恰好展示一次系统分享面板 | 既有 testArchiveDownloadStartsWhenPresenterAlreadyShowsSearchController 通过，列表长按选择版本后显示进度并恰好展示一次分享面板。 |
| A14 | passed | specs/package-archive-sharing/spec.md | 没有可下载版本 - **WHEN** 包在任何已启用软件源中都没有可下载归档 - **THEN** 列表长按菜单不显示下载安装包 | 既有详情页/列表菜单测试断言无可下载版本时不显示 Download Package。 |
| A15 | passed | specs/package-archive-sharing/spec.md | 列表页失败或取消 - **WHEN** 授权、传输或校验失败，或用户取消进度提示 - **THEN** 不展示分享面板，在适用时于列表页说明失败原因，并且可以重新发起导出 | 既有列表/详情失败与取消用例通过，失败不分享且可重新发起。 |
| A16 | passed | specs/package-archive-sharing/spec.md | News 包条目长按 - **WHEN** 用户长按 News 页中的包条目且该包存在可下载版本 - **THEN** 现有包操作菜单中追加下载安装包，打开详情页预览、其他包操作和短按行为保持不变 | packageMenuItems 先取 packageViewController.actions() 再追加下载项；预览 provider、短按代理与其他菜单项未修改，单元测试确认其他 action 仍保留。 |
| A17 | passed | specs/package-archive-sharing/spec.md | 唯一版本与版本选择 - **WHEN** 用户从 News 长按菜单选择下载安装包 - **THEN** 只有一个不同可下载版本时直接开始下载；有多个不同版本时先显示版本选择器，选择后下载对应版本的原始 .deb | News 调用共享 archiveDownloadAction：唯一版本直接启动，多版本先显示 PackageVersionPicker；两条分支由既有测试覆盖。 |
| A18 | passed | specs/package-archive-sharing/spec.md | News 页无可用版本 - **WHEN** News 页的包在任何已启用软件源中都没有可下载归档，或已有导出正在进行 - **THEN** 长按菜单不显示下载安装包，其余菜单项保持不变 | 无可用版本时 action 为 nil；News 持有单个 PackageArchiveDownload，archiveDownloadAction 的 !isDownloading 守卫使进行中的导出不再显示该项；单元测试覆盖无版本分支，共享实例由代码检查确认。 |
| A19 | passed | specs/package-archive-sharing/spec.md | News 页失败或取消 - **WHEN** News 页发起的下载被取消、授权失败、传输失败或校验失败 - **THEN** 不展示分享面板，说明失败原因，并且允许用户再次发起；进行中的导出不会因菜单再次打开而重复开始 | 共享 PackageArchiveDownload 的 export==nil 守卫阻止重复开始；失败/取消路径不展示分享面板并显示原因；既有失败用例与代码检查通过。 |

## 检查

| Agent 报告的检查 | 结果 | 执行与证据 | 验收项 | 执行原因 |
| --- | --- | --- | --- | --- |
| Verifier: News long-press menu unit test | passed | xcodebuild test -project Sileo.xcodeproj -scheme 'Sileo (Test Handler)' -destination 'platform=iOS Simulator,OS=18.6,name=iPhone 16' -derivedDataPath <derived> -disableAutomaticPackageResolution -only-testing:'Sileo Backend Tests/PackageArchiveExportTests': 17 tests, 0 failures. testNewsLongPressMenuOffersArchiveDownloadOnlyWhenAvailable passed; menu includes Download Package for a downloadable package and omits it otherwise. | A1, A4, A16, A18 | — |
| Verifier: full backend suite | passed | Same xcodebuild invocation with -only-testing:'Sileo Backend Tests': 66 tests, 0 failures. Covers detail/list archive export, version selection, share sheet, cancellation/failure, and regression of existing entry points. | A2, A3, A5, A6, A7, A8, A9, A10, A11, A12, A13, A14, A15, A17, A19 | — |
| Verifier: final diff inspection | passed | git diff shows only NewsViewController.swift and PackageArchiveExportTests.swift changed. News keeps the packages-section guard and preview provider, appends the archive action, and shares one PackageArchiveDownload instance. git diff --check exit 0. | A6, A16, A18, A19 | — |

### Builder 报告的证据

以下为 Builder 报告，不等同于 Runtime 检查凭据或独立验收结果。

- News long-press menu unit test: passed — xcodebuild test -scheme 'Sileo (Test Handler)' -only-testing:'Sileo Backend Tests/PackageArchiveExportTests': testNewsLongPressMenuOffersArchiveDownloadOnlyWhenAvailable passed. The menu built for a News package includes Download Package when an enabled source archive exists and omits it when none exists; other detail actions are retained.
- Full backend test suite: passed — xcodebuild test -project Sileo.xcodeproj -scheme 'Sileo (Test Handler)' -destination 'platform=iOS Simulator,OS=18.6,name=iPhone 16' -only-testing:'Sileo Backend Tests': 66 tests, 0 failures. Covers the shared archive export, version selection, share sheet, cancellation/failure, detail and list entry points; News reuses the same archiveDownloadAction and PackageArchiveDownload.
- News datasource code review: passed — Final diff keeps the existing packages-section guard, preview provider and package actions unchanged, appends only the archive download action, and shares one PackageArchiveDownload per NewsViewController so an in-flight export suppresses a duplicate menu item.
- Diff whitespace check: passed — git diff --check: exit 0.
- 已知限制: News 入口未做真实长按手势的 UI 自动化：模拟器 Packages 表没有 News stub，单元测试直接验证 News 使用的菜单组合函数，数据源对该函数的调用为直接转发。
- 已知限制: News 多版本选择未通过 News 数据源单独触发；复用的 archiveDownloadAction 与 PackageVersionPicker 已由既有详情页/列表页测试覆盖。

## 阻塞项

- **user**: Verification passed; user acceptance is required before Archive. — next: `await-user`

## 风险与跳过的工作

- News 入口未做真实长按手势的端到端 UI 自动化：模拟器 Packages 表没有 News 记录；单元测试直接验证 News 菜单组合函数，数据源对该函数为直接转发。
- News 多版本选择未通过 News 数据源单独触发，复用的 archiveDownloadAction / PackageVersionPicker 由既有详情页和列表页测试覆盖。

## 之前的迭代

| 目标周期 | 迭代 | 尝试 | 结果 | 未解决项 | 摘要 | 完成时间 |
| ---: | ---: | ---: | --- | --- | --- | --- |
| 1 | 1 | 1 | pass | — | News 页包条目长按菜单已加入与搜索/已安装/更新列表一致的 Download Package；复用共享下载、版本选择、失败处理和分享流程，既有入口未改动。后端完整 66 项测试通过。 | 2026-12-13T14:05:22.268Z |



## 结论

News 页包条目长按菜单已加入与搜索/已安装/更新列表一致的 Download Package；复用共享下载、版本选择、失败处理和分享流程，既有入口未改动。后端完整 66 项测试通过。
