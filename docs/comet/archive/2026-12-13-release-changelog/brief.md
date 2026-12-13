# 目标

为 Sileo-roothide 建立一套用户可读、每次发版都会更新的更新日志（changelog）与 Release 说明流程，让用户能够知道每个版本新增、变更和修复了什么；同时用脚本把“当前版本必须有更新日志”变成可执行的发布门禁，避免漏写。

# 背景与研究结论

## 仓库现状

- 项目没有 `CHANGELOG.md`，也没有 debian changelog；历史变更只存在于 Git 提交和归档文档中。
- GitHub 仓库 `tunecc/Sileo-roothide` 是公开仓库，已有 `2.5.1-16` Release，正文包含适用环境表、验证状态和 SHA-256，但没有“更新内容”部分。
- 标签 `2.5.1-16`、`2.5.1-18` 的注释只有版本和一句适用说明；`2.5.1-18` 尚未创建 GitHub Release。
- `layout/DEBIAN/control.in` 的 `SileoDepiction` 指向上游 `https://featuredpage.getsileo.app/depiction.json`，其 Changelog 标签停留在 2.5，不包含本 fork 的 2.5.1-16/17/18 变化，不能作为本项目的用户更新说明。
- 提交信息已有 `feat/fix/build/...` 前缀习惯，`Scripts/CommitLint.swift` 定义了 Conventional Commits 规则，但当前仓库没有安装对应 Git hook，规则未强制执行。

## 成熟项目做法（检索结果）

- **Keep a Changelog**（`keepachangelog.com`，当前 2.0.0，六类变更与 1.1.0 一致）：更新日志是给人看的，不是 git log；每个版本一条记录，按 `Added / Changed / Deprecated / Removed / Fixed / Security` 分组，最新版本在前，日期用 `YYYY-MM-DD`，顶部保留 `Unreleased`；应注明版本方案；面向用户的文字要直白；依赖更新不是单独类别，只有影响用户时才写入对应类别；破坏性变更用 `**Breaking:**` 标出。<https://keepachangelog.com/en/2.0.0/>、<https://keepachangelog.com/zh-CN/1.1.0/>
- **Kubernetes**：任何用户可见或运维可见的改动都必须有 release note；每条说明改动类型、是否需要用户操作、受影响的 API/配置/命令行，并链接文档。完整 changelog 记录所有合并改动，发布公告另行提炼重点。<https://kubernetes.dev/docs/guide/release-notes>
- **Rust / React**：仓库内维护按版本、按日期分类的 `CHANGELOG.md` / `RELEASES.md`，另用发布公告讲重点；两者职责分开。
- **GitHub Releases**：自动生成的 release notes 只聚合 PR 标题和标签，不会替你写内容；可用 `.github/release.yml` 按标签分类，但本项目发布不经过 PR 标签流程，收益有限。<https://docs.github.com/en/repositories/releasing-projects-on-github/automatically-generated-release-notes>
- **工具对比**：`semantic-release` 适合单包、完全自动发布；`release-please` 适合用 PR 审核发布；`git-cliff` 可从 Conventional Commits 生成高度可定制的 changelog；`changesets` 面向 monorepo。本项目是单仓库、Debian 风格版本（`2.5.1-18`，不是 SemVer）、维护者单人、发布由本地三线构建脚本完成，引入全自动发布工具会增加配置和提交信息约束，收益低于人工整理 + 脚本校验。<https://www.nazarboyko.com/articles/conventional-commits-automated-semantic-release>、<https://www.pistack.xyz/posts/2026-04-22-git-cliff-vs-release-please-vs-auto-self-hosted-changelog-generator-guide-2026>
- **上游 Sileo**：GitHub Release 会写 2–4 条简短更新说明；其 depiction 的 Changelog 标签也维护了版本条目。可作为同类项目的写法参照，但它不覆盖本 fork。

## 结论

采用 **Keep a Changelog 的结构 + 人工整理用户可见变更 + 发布脚本校验和提取**：

- 不把 git log 直接当更新日志；提交信息只作为整理素材。
- 不引入 semantic-release / release-please / git-cliff 作为发布主流程；保留后续按需接入 `git-cliff --unreleased` 作为起草辅助的可能。
- 版本方案明确写为 Debian 风格：上游版本 + 包修订号，不声称遵循 SemVer。
- GitHub Release 正文以更新日志条目开头，保留现有适用环境表和 SHA-256。

# 范围

## 目录结构

### 新建

- `CHANGELOG.md`：仓库根目录，Keep a Changelog 结构；`## [Unreleased]` + 每个已发布版本一节；每条变更中文在前、英文在后（同一列表项内用 `<br>` 换行）；职责是完整、按时间倒序的用户可读变更记录，也是 Release 正文的唯一来源。
- `Scripts/changelog.py`：仅用 Python 标准库；`--check` 校验 `CHANGELOG.md` 存在当前版本条目且格式有效，`--notes <version>` 输出该版本正文，`--notes <version> --github` 追加环境表与 SHA 占位，供 GitHub Release 使用；职责是发布门禁与正文提取。
- 如 Q1 选择“仅 GitHub Releases”，不新建 depiction 文件。

### 修改

- `Scripts/build_packages.sh`：三线构建开始前调用 `Scripts/changelog.py --check`，读取 `Sileo.xcodeproj` 的 `MARKETING_VERSION`；缺失条目时在构建前失败并给出可操作提示。职责是让“每个版本都有更新日志”成为实际门禁。
- `AGENTS.md`：增加简短的发布与更新日志维护规则（版本号变更时同步 `CHANGELOG.md`；发布时先运行 `--check`，用 `--notes <版本> --github` 生成 Release 正文）。该文件被 `.gitignore` 忽略，因此规则会同时写入主检出和本 worktree 的本地文件；可版本化的强制手段是三线构建门禁和脚本。

### 明确不建 / 不修改

- 不修改 `Scripts/package_release.sh`：主检出存在该文件的未提交 level-6 压缩改动，避免在 change 分支制造冲突。
- 不修改 `layout/DEBIAN/control.in`、不改 `SileoDepiction`（除非 Q1 选择 C）。
- 不引入 `.github/release.yml`、semantic-release、release-please、git-cliff 或 Node 工具链。
- 不改应用内 UI，不新增“更新后弹出更新日志”功能。

# 非目标

- 不实现自动版本号推断或自动发版；版本号仍由 `MARKETING_VERSION` 手动维护。
- 不把历史所有提交逐条翻译成更新日志；只记录用户可见、值得知道的变化。
- 不保证 rootful/rootless 的真机验证状态；Release 正文继续如实标注当前验证范围。
- 不改变包内容、架构、签名、安装路径或三线构建产物命名。

# 约束

- `CHANGELOG.md` 必须能被人直接阅读，不能是提交列表。
- 每个已发布版本必须有条目；最新版本在前；日期使用 `YYYY-MM-DD`。
- 变更分类只使用 Keep a Changelog 的六类，标题固定为中英并列：`### 新增 / Added`、`### 变更 / Changed`、`### 弃用 / Deprecated`、`### 移除 / Removed`、`### 修复 / Fixed`、`### 安全 / Security`。
- 每条变更使用一个列表项，中文说明在前，`<br>` 后接英文说明：`- 中文说明。<br>English description.`；两种语言必须表达同一件事，不得只更新其中一种。
- 版本标题固定为 `## [<版本>] - YYYY-MM-DD`，顶部保留 `## [Unreleased]`；文件底部提供 `Unreleased` 与各版本的 `compare`/`releases` 链接。
- GitHub Release 正文必须包含：本版本更新内容、适用环境与验证状态表、附件 SHA-256；不得把未验证的包写成“已通过真机测试”。
- 脚本不得依赖第三方 Python 包；不得联网；不得修改构建产物。
- 门禁必须在构建前失败，不能等三线构建完成后才报错。

# 关键决定

- 结构标准：Keep a Changelog 2.0.0 的格式与六类变更（与 1.1.0 兼容）。
- 版本方案：Debian 风格 `上游版本-包修订号`，在 `CHANGELOG.md` 头部明确说明不采用 SemVer。
- 维护方式：人工整理用户可见变更；脚本只做校验和提取，不自动生成内容。
- 发布渠道（Q1）：沿用 GitHub Releases + 根目录 `CHANGELOG.md`；Release 正文以该版本更新内容开头。不修改 `SileoDepiction`，不改应用内 depiction。
- 语言（Q2）：中英双语。每条变更中文在前、英文在后，分类标题中英并列。
- 回填范围（Q3）：回填 `2.5.1-16`（2026-12-09）与 `2.5.1-18`（2026-12-13），从现有提交和归档材料整理，不编造历史。
- 维护方式（Q4）：人工整理 `CHANGELOG.md`；`Scripts/changelog.py` 提供 `--check` 与 `--notes`；`Scripts/build_packages.sh` 在三线构建前校验当前 `MARKETING_VERSION`；在 `AGENTS.md` 记录发版规则。

# Open questions

无。

# 验收示例

- A1: `CHANGELOG.md` 存在于仓库根目录，包含 `## [Unreleased]` 和 `## [2.5.1-18] - 2026-12-13`、`## [2.5.1-16] - 2026-12-09`；版本按从新到旧排列，分类标题固定为中英并列的六类，每条变更同时包含中文和英文。
- A2: `2.5.1-18` 条目准确覆盖该版本的用户可见变化（默认主题改为 System、升级包时提供 RootHide 转换、从搜索列表下载安装包、更新屏蔽规则持久化、安装/卸载队列阶段进度等），不包含纯构建或内部文档提交；`2.5.1-16` 条目覆盖该版本发布时的转换、下载分享、文件树、屏蔽更新、源管理等功能。
- A3: `python3 Scripts/changelog.py --check` 在当前 `MARKETING_VERSION` 有对应条目时退出码为 0；将版本改成不存在的值测试时，退出码非 0，并输出缺失的版本号和应添加的标题。
- A4: `python3 Scripts/changelog.py --notes 2.5.1-18` 只输出 `2.5.1-18` 这一节的内容，不包含其他版本、不包含 `[Unreleased]`，可直接粘贴为 GitHub Release 正文的更新内容部分。
- A5: `Scripts/build_packages.sh` 在构建开始前执行校验；缺少当前版本条目时在任何 scheme 构建前失败，存在条目时继续原构建流程。
- A6: 按回填范围（Q3）生成的历史条目与对应提交/归档材料一致，不把未验证或未发布的内容写成已发布。
- A7: GitHub Release 模板（文档或脚本输出）保留现有适用环境表与 SHA-256 位置，更新内容位于正文开头；若 Q4 不选脚本，则以 `CHANGELOG.md` 条目为准并人工复制。
