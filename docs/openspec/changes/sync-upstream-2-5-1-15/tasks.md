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
