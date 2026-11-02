# Brainstorm Summary

- Change: sync-upstream-2-5-1-15
- Date: 2026-11-02

## 确认的技术方案

分类为 Bounded（一次上游合并 + 验证链绑定，不改架构）。用户已确认（提案哈希 `064ff10665ff4933aaf6542890ef41df3cc44918aba69b23e3eae4ba6bf49a93`）：

1. 在 worktree 分支 `comet/sync-upstream-2-5-1-15` 执行 `git merge upstream/main` 合入 `065fb49`，生成 merge commit，保持 `upstream/main` 为 HEAD 祖先；不用 cherry-pick/rebase。
2. `MARKETING_VERSION` 直接取上游 `2.5.1-15`，不加 fork 后缀。
3. 接受上游删除 `zh-Hans` 的恒等条目 `"Remove"`，依赖 `Base.lproj` 回退；不顺手补中文翻译。
4. 冲突时「保留 fork 定制 + 采纳上游修复」；若发现上游已实现与 fork 相同的功能，暂停并向用户比较两份实现后由用户取舍。本轮 `git merge-tree` 干跑无冲突、无功能重合。
5. 验证链在 worktree 内新写 `.comet/check-policy.json`（v2，两条命令，`cwd: "."`），构建用 `comet check run … build --timeout-ms 3600000 -- ./Scripts/build_packages.sh`，测试用固定 `derivedDataPath /tmp/sileo-15-makebuild`。

## 关键取舍与风险

- `check-policy` 的 `files` 不能包含 `Sileo/Sileo/**` 或 `Sileo/**`：`Sileo/Sileo/nb.lproj` 是符号链接，会触发 `Check input is a symbolic link` 使证据登记失败；zh-Hans 改动用字面量路径声明，另加 `git: "all"`。
- 构建证据不加 `--local`：`make package` 经 `patch-deps` 联网 resolve SPM。默认 300 秒超时不足以跑完两轮 `make clean package`。
- 裸 `xcodebuild` 不能作为构建入口：Alderis 的 iOS 26 tab 补丁由 `make` 的 `patch-deps` 应用。
- worktree 的 `.gitignore` 不含 Comet 托管块，`.comet/` 显示为未跟踪 → 提交只 `git add` 本 change 路径，禁止 `git add -A`。
- `project.pbxproj` 是 fork 改动最大的文件（+67/−10），自动合并可能吞掉 fork 的 file reference，需 diff 校验。
- `getPackages()` 改为 `map/joined` 后，旧实现在空列表上取 `NSRange(count - 1, 1)` 的边界行为消失，需走查调用点。
- 回退：`git merge --abort`（冲突期）或 `git reset --hard 41bb1c8`（合并提交未推送、分支独立）。

## 测试策略

- 自动化：`UpdateBlockManagerTests` 全部用例通过；`out/` 三个 deb 的 `Version` 为 `2.5.1-15`，`Architecture` 分别为 `iphoneos-arm` / `iphoneos-arm64` / `iphoneos-arm64e`。
- 半自动：fork 定制符号 grep 清单（`UpdateBlockManager`、`BlockedUpdatesViewController`、`patcherBundleIDs`、`RootHideCompat`、`Makefile` 的 `SILEO_APP_INSTALL_PATH` 与 postinst 路径替换）。
- 人工/走查：`swipe-action-dismissal` 的 4 个场景（UI 滑动态无法在本仓库自动化）与新闻页/列表页行为一致性。

## Spec Patch

无。`specs/swipe-action-dismissal/spec.md` 的 2 项 Requirement 与 4 个场景已覆盖本轮行为变更。
