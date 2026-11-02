# Comet Design Handoff

- Change: sync-upstream-2-5-1-15
- Phase: design
- Mode: compact
- Context hash: d1913d83f9bc552bf809e2520063fd51ff5375a424ca66e6646e49b3c77a19a7

Generated-by: comet-handoff.sh
Task hash policy: task-content-v1. Read tasks.md for live completion; excerpts are design-time context.

OpenSpec remains the canonical capability spec. This handoff is a deterministic, source-traceable context pack, not an agent-authored summary.

## docs/openspec/changes/sync-upstream-2-5-1-15/proposal.md

- Source: docs/openspec/changes/sync-upstream-2-5-1-15/proposal.md
- Lines: 1-32
- SHA256: 2ee73b225a1cd22d141fb267fee3307cd873db5419a3f655ead6d9581e708a36

```md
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

```

## docs/openspec/changes/sync-upstream-2-5-1-15/design.md

- Source: docs/openspec/changes/sync-upstream-2-5-1-15/design.md
- Lines: 1-109
- SHA256: 6365ad6515daa5c2f89993903885504daafc282a04b7dc81869a457bf9188234

[TRUNCATED]

```md
---
comet_change: sync-upstream-2-5-1-15
role: technical-design
canonical_spec: openspec
---

# Design

## Context

动机见 proposal.md - Why。当前状态与约束：

- fork 分支 `main`（`41bb1c8`）已通过 `312bc0e "Merge upstream 2.5.1-14 into fork"` 与上游接轨；本轮上游增量为单提交 `84645de..065fb49`，4 个文件、+12/−18。
- `git merge-tree --write-tree main 065fb49` 干跑返回干净树，无冲突文件，因此本轮预计不需要逐文件仲裁。
- fork 在 `84645de..main` 对上游触及的四个文件都有本地改动（`project.pbxproj` +67/−10、`zh-Hans/Localizable.strings` +46、`NewsViewController.swift` +38/−8、`PackageListViewController.swift` +92/−9），但改动位置与本轮上游改动不重叠：fork 未修改 `getPackages()`，也未修改 `viewWillDisappear`。
- deb 版本号来自 `Makefile` 读取 staged `Info.plist` 的 `CFBundleShortVersionString`，而后者由 `MARKETING_VERSION` 注入，因此版本变更只需 pbxproj 一处来源；仓库内没有 debian changelog。
- 本 change 在独立 worktree `.worktrees/sync-upstream-2-5-1-15`（分支 `comet/sync-upstream-2-5-1-15`）执行；主目录中未提交的 Comet 工具链文件按用户选择保持不处理，因此 worktree 内没有 `.comet/check-policy.json`，且 worktree 的 `.gitignore` 不含 Comet 托管块。
- worktree 已包含构建所需内容：`.gitmodules` 为空（无子模块），`Deps/` 与 `patches/alderis-ios26-tab.patch` 均已随分支签出。

## Goals / Non-Goals

**Goals:**

- 让 `comet/sync-upstream-2-5-1-15` 的历史包含上游 `065fb49`，使下一次同步的 base 仍是上游提交而不是 fork 提交。
- 上游的三处行为/元数据变更（新闻页滑动收起、`getPackages()` 重写、`MARKETING_VERSION`）原样进入 fork。
- fork 定制（屏蔽更新、源管理、Umbra Patcher 优先、iPad 搜索状态修复、roothide 打包链、本地化新增条目）逐项可验证地保留。
- 用一次真实的全量打包 + 一次单元测试作为验收，并把它们登记成 Runtime 可复核的证据。

**Non-Goals:**

- 不为本轮引入任何 fork 新功能，包括给 `"Remove"` 补一条真正的中文翻译。
- 不重构 fork 侧与上游相邻的既有代码，不做风格统一。
- 不改动上游未触及的模块，即使发现可顺手优化之处（另立 change）。

## Decisions

### D1：用 `git merge upstream/main` 生成合并提交，而不是 cherry-pick 或 rebase

与 `312bc0e` 保持一致，`upstream/main` 成为 HEAD 的祖先，后续同步的 `git log <old-upstream>..<new-upstream>` 与 fork 定制清单仍然可用。fork 侧 HEAD 含 fork 提交、`upstream/main` 是 `84645de` 的后代，因此该 merge 必然生成合并提交而非 fast-forward。cherry-pick 会让上游提交变成同内容的分叉提交，rebase 会重写已发布到 `origin` 的历史。

### D2：冲突策略——「保留 fork 定制 + 采纳上游修复」，功能重合时停下来问

干跑虽无冲突，实际合并仍可能出现新冲突（三元合并差异等）。规则：同一区域双方都在修且语义不冲突 → 取并集；fork 定制被上游删除 → 恢复定制；**上游已实现与 fork 相同的功能** → 暂停，把两份实现的行为差异、维护成本与后续同步影响列给用户，由用户选择保留哪一份。本轮干跑未发现功能重合。

### D3：`MARKETING_VERSION` 直接采用上游 `2.5.1-15`，不加 fork 后缀

fork 的包版本历史上与上游保持一致（`2.5.1-14`），`Sileo_<version>_<arch>.deb` 的文件名由 Makefile 从 plist 推导。加后缀会让每一次同步都在 pbxproj 产生额外冲突。

### D4：接受上游删除 `zh-Hans` 的重复 `"Remove"` 条目（Build 阶段修正的判断）

原判断「删除后显示不变」有误。`git show` 核对三份文件后确认事实：

- 上游 `84645de` 的 `zh-Hans` 中 `"Remove"` 定义了两次——第 25 行 `"移除"`、第 104 行 `"Remove"`；fork `41bb1c8` 因自身新增把后者推到第 116 行。
- `.strings` 采用后者胜出，所以合并前中文界面实际显示 `Remove`。
- 上游 `065fb49` 删掉恒等条目后，`zh-Hans` 只剩第 25 行的 `"移除"`，中文界面（`String(localizationKey: "Remove")` 的调用点包括 `SettingsViewController.swift:981`、`:1924`，`SourcesViewController.swift:1252`，`SearchHistoryCollectionViewCell.swift:59`）改为显示「移除」。

这是上游对重复 key 的修复，方向是改善而非回归，因此直接采纳，不需要 fork 侧另做处理；fork 在该文件新增的 46 行不涉及该 key。替代方案（保留 fork 自己的恒等条目）会把这个显示 bug 继续留在 fork 里，不采用。

### D5：验收用 `Scripts/build_packages.sh` 全量打包，外加 `UpdateBlockManagerTests`

用户确认采用全量脚本（rootful + rootless + roothide 三个 deb），它覆盖 `make clean package` 与 roothide 路径转换，比 `make stage` 更接近真实交付。`make` 流程会先经上游的 `patch-deps` 给 Alderis 打 iOS 26 补丁，因此不能用裸 `xcodebuild` 作为构建入口。测试沿用上一轮同步的 `UpdateBlockManagerTests`（上一轮 7/7 通过），用于确认屏蔽更新定制在合并后仍可用。

### D6：在 worktree 内新建 `.comet/check-policy.json`（v2），两条命令、`cwd: "."`

主目录那份 policy 未被 Git 跟踪，worktree 中不存在，且其 `argv` 绑定的是上一轮的 `xcodebuild -derivedDataPath /tmp/sileo-umbra-makebuild`。Guard 只在「证据的 cwd 与 guard 调用目录一致」或「命令在 v2 policy 中以该 cwd 声明」时复用证据，因此本 change 的两条命令都以 `cwd: "."` 声明：

1. `./Scripts/build_packages.sh` —— `files` 显式列举 `Sileo/Backend/**`、`Sileo/UI/**`、`Sileo/Contrib/**`、`Sileo.xcodeproj/**`、`Deps/**`、`patches/**`、`layout/**`、`giveMeRoot/**`、`Makefile`、`Scripts/build_packages.sh`，并额外声明字面量 `Sileo/Sileo/zh-Hans.lproj/Localizable.strings`；同时声明 `git: "all"`，因为构建读取 HEAD 推导版本。
2. `xcodebuild test … -only-testing:'Sileo Backend Tests/UpdateBlockManagerTests'` —— `derivedDataPath` 使用固定 `/tmp/sileo-15-makebuild`。

替代方案是直接复用主目录的 policy 文件：`argv` 与本次实际命令不匹配会让证据按保守规则失效，且 `files` 覆盖不到 `patches/`、`Scripts/`，因此不采用。

### D7：`files` 声明必须避开 `Sileo/Sileo/**` 与 `Sileo/**`

`Sileo/Sileo/nb.lproj` 是符号链接，按通配纳入会触发 `Check input is a symbolic link` 并使证据登记失败（上一轮已踩过）。本轮唯一需要纳入的该目录文件是 `Sileo/Sileo/zh-Hans.lproj/Localizable.strings`，用字面量路径声明即可，既覆盖改动又不遍历符号链接。

### D8：构建证据不加 `--local`，并显式放大超时

`make package` 会经 `patch-deps` 联网 resolve SPM 依赖，属于「网络 + 外部状态影响结果」，因此不满足 `--local` 的前提。`comet check` 默认超时 300000ms，而全量脚本要跑两轮 `make clean package` 再加 roothide 转换，耗时以十分钟计，必须用 `--timeout-ms 3600000`。命令形态：

```bash

```

Full source: docs/openspec/changes/sync-upstream-2-5-1-15/design.md

## docs/openspec/changes/sync-upstream-2-5-1-15/tasks.md

- Source: docs/openspec/changes/sync-upstream-2-5-1-15/tasks.md
- Lines: 1-22
- SHA256: 16e36ae98b63e597fa9498a1850b3ac79dc28a788a6a95c8b9124998e7c2a600

```md
# Tasks

## 1. 合并上游 2.5.1-15

- [x] 1.1 在 worktree `.worktrees/sync-upstream-2-5-1-15`（分支 `comet/sync-upstream-2-5-1-15`）执行 `git merge upstream/main` 合入 `065fb49`，记录实际冲突文件清单；验证：`git status --short` 的冲突清单为空或与预期重叠面（`Sileo.xcodeproj/project.pbxproj`、`Sileo/Sileo/zh-Hans.lproj/Localizable.strings`、`NewsViewController.swift`、`PackageListViewController.swift`）一致，无意外目录或生成物 <!-- comet-task:7c46afda-10f6-469b-ae73-3075dd5b87a0 -->
- [x] 1.2 按 design D3 核对工程版本号：`grep -c 'MARKETING_VERSION = "2.5.1-15"' Sileo.xcodeproj/project.pbxproj` 为 3 且无 `2.5.1-14` 残留；验证：`git diff HEAD~1 -- Sileo.xcodeproj/project.pbxproj` 相对上游的额外差异只来自 fork 既有新增，fork 新增的 file reference 仍被 target 引用 <!-- comet-task:62fcc40f-6320-4ce3-87a8-d752eb390aa1 -->
- [x] 1.3 核对 UI 合并结果：`NewsViewController.viewWillDisappear` 含上游的 `hideSwipe(animated: false)` 循环且 fork 在该文件的既有定制仍在；`PackageListViewController.getPackages()` 采用上游 `map/joined` 实现且 fork 的屏蔽更新过滤、搜索状态修复仍在；验证：`grep -n "hideSwipe" Sileo/UI/NewsViewController/NewsViewController.swift` 命中，`grep -n "UpdateBlockManager" Sileo/UI/PackageListViewController/PackageListViewController.swift` 命中，两文件无冲突标记 <!-- comet-task:6b62fbec-473b-4ecc-b407-59625aefa418 -->
- [x] 1.4 按 design D4（Build 阶段修正）核对本地化：`zh-Hans.lproj/Localizable.strings` 中 `"Remove"` 只剩第 25 行的 `"移除"`，重复的恒等条目已随上游删除，中文界面改为显示「移除」；fork 新增条目全部保留；验证：`grep -c '^"Remove"' Sileo/Sileo/zh-Hans.lproj/Localizable.strings` 为 1 且该行值为 `移除`，`git diff 065fb49 HEAD -- Sileo/Sileo/zh-Hans.lproj/Localizable.strings` 只显示 fork 自己的新增行 <!-- comet-task:934497a3-2bdd-4e0f-8ca5-ff900e05a398 -->
- [x] 1.5 审查 spec `swipe-action-dismissal` 的两项 Requirement 是否成立：新闻页与软件列表页在离开时均收起滑动态、收起不触发动作、无动画；验证：对 `NewsViewController.viewWillDisappear` 与 `PackageListViewController` 对应位置做代码走查并记录结论，同时比对新旧 `getPackages()` 对空 `packages` 的返回值（旧实现在空列表上取 `NSRange(count - 1, 1)`），确认没有调用点依赖旧行为 <!-- comet-task:0c4e6d5d-6b52-4055-82f6-94d057238a74 -->

## 2. 验证构建与 fork 定制

- [x] 2.1 按 design D6/D7 在 worktree 内写定 `.comet/check-policy.json`（v2）：两条命令的 `argv` 与本次实际执行的构建/测试命令逐元素一致、`cwd` 均为 `.`、`files` 显式列举且不含 `Sileo/Sileo/**` 或 `Sileo/**`（`Sileo/Sileo/nb.lproj` 是符号链接，纳入会让证据登记失败）；验证：`python3 -c "import json;json.load(open('.comet/check-policy.json'))"` 通过，`argv` 与实际执行命令逐字比对一致，声明的 `files` 通配展开后不含 `Sileo/Sileo/nb.lproj`。构建与测试的 Runtime 证据收据（`comet check run`）在 `complete-build` 开放 check Action 后录制，并由 Build/Verify 阶段门禁校验 <!-- comet-task:e7373d8b-6cd7-4f79-bb61-93d34af0e703 -->
- [x] 2.2 在 worktree 根运行 `./Scripts/build_packages.sh`（后台，保留日志），确认 rootful、rootless、roothide 三个 deb 构建成功；验证：`out/` 下三个 deb 的 `dpkg-deb -f <deb> Version` 均为 `2.5.1-15`，Architecture 分别为 `iphoneos-arm`、`iphoneos-arm64`、`iphoneos-arm64e` <!-- comet-task:6c6a8913-bd10-4673-8619-77fb4265a8e8 -->
- [x] 2.3 运行 `Sileo Backend Tests` 中的 `UpdateBlockManagerTests`；验证：记录实际命令与通过用例数，若环境无法运行则记录具体原因与替代验证 <!-- comet-task:cdb7a700-2ab0-4920-b553-7f5824657321 -->
- [x] 2.4 核对 fork 定制完整性：屏蔽更新（`UpdateBlockManager`）、源管理增强、Umbra Patcher 优先（`patcherBundleIDs`）、iPad 搜索状态修复、roothide 打包链（`Makefile` 的 `SILEO_APP_INSTALL_PATH`、postinst 路径替换）均在合并结果中；验证：对以上关键符号与文件执行 grep 清单并记录命中结果 <!-- comet-task:43f46fb0-6678-4daa-bc26-03f7a186f792 -->
- [x] 2.5 确认合并关系与工作区状态：`git merge-base --is-ancestor upstream/main HEAD` 退出码为 0，`git grep -n "<<<<<<<"` 无命中，`git status --short` 只包含本 change 的预期文件；验证：三条命令的实际输出 <!-- comet-task:59afab0c-5689-4446-b549-c8296725b8f7 -->

## Workflow follow-up

- 归档前完成一次覆盖最终实现的集成审查。
- 归档 change，并按用户确认的交付方式处理分支合并与推送。

```

## docs/openspec/changes/sync-upstream-2-5-1-15/.openspec.yaml

- Source: docs/openspec/changes/sync-upstream-2-5-1-15/.openspec.yaml
- Lines: 1-2
- SHA256: 71e91d8f42848565b00ec7bb4da95cf19e2182f4adc440c230b10a0f3345023b

```md
schema: spec-driven
created: 2026-11-02

```

## docs/openspec/changes/sync-upstream-2-5-1-15/specs/swipe-action-dismissal/spec.md

- Source: docs/openspec/changes/sync-upstream-2-5-1-15/specs/swipe-action-dismissal/spec.md
- Lines: 1-36
- SHA256: b12df8cb122df0a98095e7fd3e2d9dc0fbabb7179e6c9d1867039badab64b5a4

```md
# Spec Delta

## Purpose

规范 Sileo 中展示软件包单元格的页面在用户离开时的滑动态行为，确保已展开的滑动操作不会残留到页面切换之后，避免用户返回时看到或误触仍处于展开状态的单元格。

## ADDED Requirements

### Requirement: 离开页面时收起已展开的滑动操作

系统 MUST 在用户离开正在展示软件包单元格的页面时，收起该页面当前可见单元格中已展开的滑动操作，且收起过程不得触发该滑动操作对应的动作。

#### Scenario: 从新闻页跳转后返回

- **WHEN** 用户在新闻页向左滑动某个软件包单元格使操作按钮展开，随后点击进入软件详情页再返回
- **THEN** 该单元格不再处于滑动态，操作按钮已收起
- **AND** 返回过程中没有触发「卸载」「购买」等任何滑动动作

#### Scenario: 页面离开时没有展开的单元格

- **WHEN** 用户在未展开任何滑动操作的情况下离开页面
- **THEN** 页面状态与离开前一致，不出现闪烁、报错或额外的动画

#### Scenario: 收起过程不带动画

- **WHEN** 页面进入即将消失的状态并收起滑动操作
- **THEN** 收起以无动画方式完成，不影响页面切换动画本身

### Requirement: 各包列表页面的收起行为一致

系统 MUST 对展示同类软件包单元格的页面（软件列表页与新闻页）提供一致的收起时机，使任一页面离开后都不会残留滑动态。

#### Scenario: 软件列表页与新闻页行为对齐

- **WHEN** 用户分别在软件列表页和新闻页展开某个单元格的滑动操作后离开该页面
- **THEN** 两个页面都在离开时收起该操作，用户观察到的行为一致

```
