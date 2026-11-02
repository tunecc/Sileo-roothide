---
comet_change: sync-upstream-2-5-1-15
role: technical-design
canonical_spec: openspec
archived-with: 2026-11-02-sync-upstream-2-5-1-15
status: final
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
comet check run sync-upstream-2-5-1-15 build --timeout-ms 3600000 -- ./Scripts/build_packages.sh
```

测试证据在 Verify 阶段以 `comet check run sync-upstream-2-5-1-15 verify …` 记录。

### D9：提交阶段只 `git add` 本 change 的路径

worktree 的 `.gitignore` 不含 Comet 托管块，`.comet/`（含 D6 新建的 policy）与 `out/`、`packages/` 之外的工具产物在 worktree 里都显示为未跟踪。用显式路径暂存，禁止 `git add -A`，暂存后用 `git status` 复核，避免把工具链文件带进交付。

## Risks / Trade-offs

- [干跑无冲突不等于实际无冲突] → 合并后立刻用 `git status --short` 核对冲突清单，只允许出现预期文件；出现意外冲突按 D2 处理。
- [`project.pbxproj` 是 fork 改动最大的文件（+67/−10），自动合并可能吞掉 fork 的文件引用] → 合并后 diff 校验：相对上游的额外差异只应来自 fork 既有新增，`MARKETING_VERSION` 三处均为 `2.5.1-15`，fork 新增的 file reference 仍被 target 引用。
- [全量打包耗时数分钟且依赖完整工具链，可能因环境问题失败] → 后台运行并保留日志；失败按 debug-gate 调查根因，不能用静态检查冒充构建通过。
- [check-policy 绑定失败（symlink、argv 不匹配、cwd 不匹配）导致 Verify 无法登记构建证据] → 按 D6/D7/D8 的声明方式绑定；仍失败时报告原始错误，不绕过 Guard。
- [上游把 `getPackages()` 换成 `map/joined` 后，旧实现在空 `packages` 上取 `NSRange(count - 1, 1)` 的边界行为消失] → 代码审查比对新旧实现对空列表的返回值（旧实现依赖末尾换行被裁掉，新实现直接返回空串），确认没有调用点依赖旧行为。
- [主目录 9 项未提交工具文件与本 change 无关，容易被误纳入提交] → 按 D9 只暂存本 change 路径。
- [测试环境若已变化，`UpdateBlockManagerTests` 可能跑不起来] → 记录实际失败原因并按 tasks 2.3 的替代验证说明，不谎报测试通过。

## Migration Plan

1. 在 worktree 执行 `git merge upstream/main`，生成 merge commit（预期无冲突）。
2. 按 D2/D3/D4 的核对点逐项验证合并结果，并暂存/提交本 change 产物。
3. 按 D6/D7 在 worktree 绑定 `.comet/check-policy.json`，按 D8 记录构建证据并运行测试。
4. 回退策略：冲突阶段 `git merge --abort`；合并提交产生后若验证无法通过，`git reset --hard 41bb1c8`（worktree 分支独立于 `main` 与 `origin`，未推送，回退不影响他人）。

## Open Questions

无。验收方式、工作区隔离、未提交工具文件的处理与上述设计均已由用户确认。
