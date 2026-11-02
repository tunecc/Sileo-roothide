# Verification Report — sync-upstream-2-5-1-15

- 日期：2026-11-02
- 验证模式：full（规模评估 metrics：任务 10 > 3、delta spec 能力 1、相对基线变更文件 14 > 8）
- 分支：`comet/sync-upstream-2-5-1-15`（worktree `.worktrees/sync-upstream-2-5-1-15`）
- 基线：`41bb1c8`（fork）；上游合入 `065fb49`（2.5.1-15），三方合并基线 `84645de`（2.5.1-14）
- 提交：`b150849` Merge upstream 2.5.1-15 into fork（parents `41bb1c8` + `065fb49`）、`28d2241` docs、`a322abb` chore（tasks 勾选与状态）
- 配置：`build_mode=autonomous`、`tdd_mode=direct`、`review_mode=standard`、`isolation=worktree`
- 阶段历史：`verify_failures=1`（首次集成审查发现构建收据未绑定提交，回到 Build 修复后复验）

## 检查结果总表（7 项）

| # | 检查项 | 结果 | 证据 |
|---|--------|------|------|
| 1 | tasks.md 全部任务完成 | PASS | `comet state tasks`：10/10 completed（1.1–1.5、2.1–2.5），且已随 `a322abb` 落盘 |
| 2 | 改动文件与 tasks 一致 | PASS | `git diff --name-only 41bb1c8..HEAD` = 4 个代码/工程文件（pbxproj、zh-Hans.strings、NewsViewController.swift、PackageListViewController.swift）+ 本 change 的 OpenSpec/Superpowers 产物；无意外目录、无生成物 |
| 3 | 构建通过 | PASS | Runtime 收据 `scope=build`、`cwd=.`、子进程 exit 0（receiptRef `.comet/runtime/classic-sdk-checks/f76ca16e…/de6be061-96e2-41fa-99f5-884a5c0a3040.log`）；manifest 首条输入为 `git:.:head = a322abb00f842f1c7cc4c5c9f713ea1e1103c361`，收据与提交绑定；`out/` 三个 deb 均产出 |
| 4 | 相关测试通过 | PASS | `xcodebuild test -scheme "Sileo (Test Handler)" -only-testing:'Sileo Backend Tests/UpdateBlockManagerTests'` → `** TEST SUCCEEDED **`，Executed 7 tests, 0 failures（日志 `/tmp/sileo-15-test-direct.log`）；Runtime verify 收据由 `comet guard verify --apply -- <同一命令>` 执行并绑定 |
| 5 | 无明显安全问题 | PASS | `git diff 41bb1c8..HEAD -- Sileo` 无密钥/凭证/新增 `unsafe`，未引入新的输入面；改动为上游既有代码 |
| 6 | 最终集成代码审查 | PASS（修复后） | 见下「审查记录」：Build 合并语义审查 PASS；Verify 集成审查提出的 1 条 IMPORTANT（policy 缺 `git: all`）已通过补声明 + 重录收据闭环，其余为已接受偏差 |
| 7 | 核心/失败/边界场景 | PASS | delta spec `swipe-action-dismissal` 2 项 Requirement、4 个场景逐条核对（见下），UI 场景以代码走查 + 依赖库行为佐证，未谎称自动化 |

## Completeness / Correctness / Coherence

| 维度 | 结果 |
|------|------|
| Completeness | 10/10 任务；1 个新能力 2 条需求；OpenSpec `status` 四产物全部 `[x]` |
| Correctness | 2/2 需求有实现落点；4/4 场景有可核查依据（2 个自动化/走查、2 个依赖库语义） |
| Coherence | design D1–D9 全部落实或有已记录偏差；delta spec 与 design 无矛盾；Build 未改写需求规格（仅 1.4/2.1 的验收口径经用户确认修订） |

### 需求与场景核对

**Requirement: 离开页面时收起已展开的滑动操作**

- `Sileo/UI/NewsViewController/NewsViewController.swift:115-124`：`viewWillDisappear` 遍历 `collectionView.visibleCells`，对 `PackageCollectionViewCell` 调 `hideSwipe(animated: false)`。
- 场景「从新闻页跳转后返回」/「收起过程不带动画」：`animated: false`；SwipeCellKit `SwipeController.swift:462-482` 的 `hideSwipe` 在 `state` 非 `.left/.right` 时早退，随后仅复位容器并回调 `didEndEditingSwipeableFor`，不调用任何 `SwipeAction.handler`，因此收起不会触发卸载/购买等动作。
- 场景「页面离开时没有展开的单元格」：同上早退分支，无副作用。

**Requirement: 各包列表页面的收起行为一致**

- 场景「软件列表页与新闻页行为对齐」：`Sileo/UI/PackageListViewController/PackageListViewController.swift:150-161` 与新闻页实现同形（列表页 `collectionView` 声明为可选故先 `guard let`，新闻页为 `@IBOutlet UICollectionView!`，`viewWillDisappear` 必在 `loadView` 之后触发）。

## 设计决策落实（design.md D1–D9）

1. D1 merge 保留祖先关系：`git merge-base --is-ancestor upstream/main HEAD` 退出码 0，`b150849` 双亲为 `41bb1c8` + `065fb49`。
2. D2 冲突策略：实际合并零冲突，未触发功能重合，无需取舍。
3. D3 版本号：`MARKETING_VERSION = "2.5.1-15"` 3 处、无 `2.5.1-14` 残留；`Sileo/Info.plist` 的 `CFBundleShortVersionString` 取 `$(MARKETING_VERSION)`，`plutil -lint` OK；三个 deb 的 `Version` 均为 `2.5.1-15`，`Architecture` 为 `iphoneos-arm` / `iphoneos-arm64` / `iphoneos-arm64e`。
4. D4 本地化（Build 阶段更正并经用户确认）：`zh-Hans` 中 `"Remove"` 只剩第 25 行 `"移除"`，中文界面由显示 `Remove` 变为「移除」；`git diff 065fb49 HEAD` 该文件 46 增 0 删。
5. D5 验收方式：`./Scripts/build_packages.sh` 全量三架构 + `UpdateBlockManagerTests`。
6. D6/D7 check-policy：worktree 内 `.comet/check-policy.json` v2 两条命令、`cwd: "."`、`git: "all"`，声明的 `files` 展开后命中符号链接集合为空（`Sileo/Sileo/nb.lproj` 未纳入，仅有字面量 `Sileo/Sileo/zh-Hans.lproj/Localizable.strings`）。
7. D8 超时与非 `--local`：构建证据以 `comet check run … build --timeout-ms 3600000` 录制，未加 `--local`（`patch-deps` 联网 resolve SPM）。
8. D9 显式暂存：三个提交均按路径 `git add`，未使用 `git add -A`；`out/`、`packages/`、`.comet/`、`docs/openspec/config.yaml`、`.comet-state.lock/` 未进入交付。

## fork 定制完整性（grep 核对）

- 屏蔽更新：`Sileo/Backend/Update Block Manager/UpdateBlockManager.swift`；消费点 `PackageQueueButton`、`PackageViewController:757-780`、`PackageListViewController:214` 通知订阅。
- 屏蔽更新设置页：`Sileo/UI/SettingsViewController/Root/BlockedUpdatesViewController.swift`，入口 `SettingsViewController:324`。
- 源管理增强：`Sileo/Backend/Repo Manager/RepoManagementPolicy.swift`，被 `RepoManager`/`SourcesViewController`/`SettingsViewController` 消费。
- Umbra Patcher 优先：`Sileo/Backend/Download Manager/DownloadManager.swift:64`（`patcherBundleIDs`）、`:946-965`（`patcherReachable` 分支）。
- RootHideCompat：`Sileo/Backend/Root Wrapper/RootHideCompat.mm` 存在且 pbxproj 内 6 处引用。
- iPad 搜索状态修复：`PackageListViewController.swift:74-76`、`:101-124`、`:238`、`:896-903`。
- roothide 打包链：`Makefile:152` `SILEO_APP_INSTALL_PATH` 与 `:301` 对 `layout/DEBIAN/postinst.in` 的 `@@SILEO_APP_PATH@@` 替换（Makefile 本轮未被改动）。
- 冲突标记：`git grep -nE "^(<<<<<<<|>>>>>>>)"` 在源码/工程/资源范围内为空。

## 审查记录

1. Build 阶段合并语义独立审查（`review_mode=standard`）：**PASS**，无 CRITICAL/IMPORTANT；1 条 SUGGESTION 指出合并提交信息「回退 Base.lproj」措辞不准。
2. Verify 阶段最终集成审查：发现 4 项，处理如下。
   - IMPORTANT（已修复）：`.comet/check-policy.json` 缺 design D6 要求的 `git: "all"`，而 `Makefile:169,185` 用 `git rev-parse --short=7 HEAD` 拼版本号，导致已录收据不与提交绑定。处理：`verify-fail` 回到 Build，补 `git: "all"`、提交 `a322abb` 后重录构建收据，manifest 现含 `git:.:head = a322abb…`（本次修复同时验证了 D7：全量输入快照 1747 条未触发符号链接报错）。
   - WARNING（已修复）：tasks.md 勾选与 `comet-state.yaml` 仅在工作区、未提交。处理：随 `a322abb` 落盘。
   - WARNING（接受偏差，见下）：design D6 与 plan 写的 `derivedDataPath /tmp/sileo-15-makebuild`，实际 policy 使用 `/var/folders/…/T/sileo`。
   - SUGGESTION（接受偏差）：`NewsViewController.swift:120` 使用 IUO `collectionView` 而非可选链（同文件 `:85` 用可选链）。

## 已接受偏差（原因与影响范围）

1. 测试的 `derivedDataPath` 实际取 Makefile 的 `SILEOTMP`（`$TMPDIR/sileo`）字面量，而不是 design 举例的 `/tmp/sileo-15-makebuild`。原因：`patch-deps` 把 Alderis 的 iOS 26 补丁应用于 `$TMPDIR/sileo/SourcePackages/checkouts/Alderis`，测试复用同一 checkout 才能避免重复解析与未打补丁编译失败；argv 仍写死字面量路径，已规避 `$TMPDIR` 末尾斜杠导致的 argv 与策略不匹配。影响范围：仅测试命令的 derived data 位置，不改变验收语义。
2. 合并提交 `b150849` 信息中「回退 Base.lproj」的措辞不准（实际是重复 key 的后者被删、同文件第 25 行「移除」胜出）。原因：改写该提交会牵动后续两个提交，且该改动是纯说明性。已在 `28d2241` 的提交信息与 design D4 中记录正确结论，归档产物以 design 为准。影响范围：仅历史提交信息文本。
3. UI 滑动态场景未做设备级自动化验证。原因：本仓库无 UI 自动化测试入口；已用代码走查 + SwipeCellKit 依赖库源码（`SwipeController.swift:462-482`）证明「只收起、不触发动作」。影响范围：`swipe-action-dismissal` 的 4 个场景中 2 个依据为走查与依赖库语义，交付说明如实标注。
4. `NewsViewController` 的 `collectionView` 以 IUO 直接访问。原因：与上游实现一致，且 `viewWillDisappear` 必在 `loadView` 之后触发；同类既有代码（`:49`、`:131`）已如此访问。影响范围：单文件一行，风险低。

## 结论

7 项检查全部 PASS，无 CRITICAL / IMPORTANT 遗留；4 项偏差已记录原因与影响范围。变更范围为上游 2.5.1-15 的 4 个文件加本 change 文档，fork 定制逐项在位。可进入归档。
