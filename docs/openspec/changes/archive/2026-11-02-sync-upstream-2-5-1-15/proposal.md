# Proposal

## Why

上游 `roothide/Sileo-roothide` 已发布 2.5.1-15（`065fb49`），fork 仍停在 2.5.1-14（`84645de`）。需要把上游这一轮的修复与版本号带入 fork，同时完整保留 fork 的定制（软件源管理、屏蔽更新、Umbra Patcher 优先、iPad 搜索状态修复、roothide 打包链），让 fork 的 `MARKETING_VERSION` 与上游对齐。

## What Changes

- 在 `comet/sync-upstream-2-5-1-15` 分支合并 `upstream/main` 的 `065fb49`（`84645de..065fb49`，4 个文件、+12/−18）。
- 采纳上游对 `NewsViewController.viewWillDisappear` 的修改：对可见的 `PackageCollectionViewCell` 调用 `hideSwipe(animated: false)`，使新闻页与软件列表页一致地在离开页面时收起滑动操作。
- 采纳上游对 `PackageListViewController.getPackages()` 的 `map/joined` 重写（fork 未改动该函数，直接取上游实现）。
- 采纳 `MARKETING_VERSION = 2.5.1-15`（`Sileo.xcodeproj/project.pbxproj` 3 处）；fork 的 deb 版本号取自 `CFBundleShortVersionString`，随之自动更新，无需另改 changelog。
- 采纳上游删除 `zh-Hans.lproj/Localizable.strings` 中的 `"Remove" = "Remove";`：该文件第 25 行原本已有 `"Remove" = "移除";`，重复的恒等条目在后、按 `.strings` 的后者胜出规则覆盖了正确译文，删除后中文界面改为显示「移除」。fork 在该文件新增的 46 行条目全部保留。
- 保留 fork 全部本地修改。若实际合并出现干跑未预测到的冲突，按「保留 fork 定制 + 采纳上游修复」处理；若发现上游已实现与 fork 相同的功能，暂停并向用户比较两种实现后再决定取舍。
- 非目标：不新增 fork 功能、不重构 fork 既有代码、不调整上游未触及的模块、不改变 fork 的版本号策略。

## Capabilities

### New Capabilities

- `swipe-action-dismissal`：规范包列表类页面（软件列表页、新闻页）在离开当前可见区域时收起单元格滑动操作的行为。

### Modified Capabilities

无。现有 `patcher-handoff`、`source-entry-validation` 两项能力的需求本轮不发生变化。

## Impact

- 源码：`Sileo/UI/NewsViewController/NewsViewController.swift`、`Sileo/UI/PackageListViewController/PackageListViewController.swift`
- 资源与工程：`Sileo/Sileo/zh-Hans.lproj/Localizable.strings`、`Sileo.xcodeproj/project.pbxproj`
- 交付物：`Scripts/build_packages.sh` 产出的 rootful / rootless / roothide 三个 deb 的版本号变为 2.5.1-15
- 验证链：本次 change 位于独立 worktree，主目录里未提交的 `.comet/check-policy.json` 不在 worktree 中，构建检查执行前需要处理该差异（见 design.md）
