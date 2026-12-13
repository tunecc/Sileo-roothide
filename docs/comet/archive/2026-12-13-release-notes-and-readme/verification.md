---
generated_from_state_version: 6
---

# 验证

## 当前结果

- 结果: **验收通过，需要你确认**
- 验证情况: **已在实现会话中完成验收**
- 目标周期: 1
- 迭代: 1
- 验证器尝试次数: 1
- 完成时间: 2026-12-13T07:22:14.927Z
- 摘要: 全部 33 项验收通过：Release 正文在中英文块之间包含一条分割线，工作流按 v* 标签触发并以标签作为标题，CHANGELOG 隐私条目已归入 2.5.1-18，两份 README 均有与上游的差异章节；本地与远端 v2.5.1-18 一致，CI 发布成功，旧标签和旧 Release 已删除。

## 验收

| 编号 | 结果 | 来源 | 验收项 | 原因 |
| --- | --- | --- | --- | --- |
| A1 | passed | brief.md | A1: `python3 Scripts/changelog.py --notes 2.5.1-18` 的输出在中文分类块与英文分类块之间恰好出现一次 `---`，`---` 前后各有一个空行；输出不包含其他版本或 `[Unreleased]`。 | --notes 2.5.1-18 exits 0; exactly one '---' at line 19 with blank lines 18/20; starts at ### 新增 and contains no version headings or Unreleased. |
| A2 | passed | brief.md | A2: `python3 Scripts/changelog.py --notes 2.5.1-18 --github` 在英文块之后继续输出适用环境表与三个 SHA-256 占位，文件名包含 `2.5.1-18`。 | --notes 2.5.1-18 --github keeps one '---', appends the environment table (line 39) and three SHA-256 placeholders named Sileo_2.5.1-18_* (lines 50-52). |
| A3 | passed | brief.md | A3: `python3 Scripts/changelog.py --check` 退出码为 0；`CHANGELOG.md` 中不出现 `---` 分割线，中文块后仍直接是英文分类块。 | --check exits 0 at 7757880; grep '^---$' CHANGELOG.md returns no matches. |
| A4 | passed | brief.md | A4: `[2.5.1-18]` 的中文 `### 变更` 和英文 `### Changed` 同时包含下载分析默认关闭、移除后台刷新提示、通知改为设置页手动开启三项；`Unreleased` 不再包含这三项。 | [Unreleased] is empty; the three privacy entries appear at lines 11-13 (Chinese 变更) and 29-31 (English Changed) under 2.5.1-18. |
| A5 | passed | brief.md | A5: `.github/workflows/release.yml` 的标签触发只匹配 `v*`；手动输入说明使用 `v2.5.1-18`；发布步骤的 Release 标题等于规范化后的标签 `v2.5.1-18`，而不是 `Sileo 2.5.1-18`。 | release.yml triggers on 'v*'; dispatch example is v2.5.1-18; both create and edit use --title "$RELEASE_TAG". |
| A6 | passed | brief.md | A6: 工作流仍会先校验 changelog、构建三线包、校验三个 deb、生成带分割线的发布说明、上传资产并创建或更新 Release；YAML 可被解析。 | Ruby YAML.load_file succeeds; steps include Validate changelog, Build three packages, Verify release assets, Generate release notes, Upload build artifacts, Publish GitHub Release; CI run 49080120911 succeeded end to end. |
| A7 | passed | brief.md | A7: `README.md` 存在「与上游的差异」章节，按功能主题覆盖转换、下载与分享、版本选择、更新屏蔽、翻译、文件树、源管理、大小显示、主题、隐私与通知等本 fork 改动，并链接 `CHANGELOG.md` 与上游仓库。 | README.md line 7 has ## 与上游的差异 with 11 themed bullets and links to CHANGELOG.md and https://github.com/roothide/Sileo-roothide. |
| A8 | passed | brief.md | A8: `README.en.md` 存在对应的「Differences from upstream」章节，主题和事实与中文版一致。 | README.en.md line 7 has ## Differences from upstream with the same 11 themes and links. |
| A9 | passed | brief.md | A9: `AGENTS.md` 记录标签 `v` 前缀、Release 标题、分割线和 README 同步规则；`docs/comet/changes/release-notes-and-readme/specs/release-changelog/spec.md` 包含对应的完整要求。 | AGENTS.md lines 25/27/28 record v-prefixed tags, release title, separator placement, and README sync; the change spec contains the corresponding full requirements. |
| A10 | passed | brief.md | A10: 本地和远端存在 `v2.5.1-18` 标签且指向本次提交；旧 `2.5.1-18` 标签不再保留；远端 Release 标题和标签均为 `v2.5.1-18`，包含三个 deb 资产且正文含分割线；旧 `Sileo 2.5.1-18` Release 已删除。 | Local and remote refs/tags/v2.5.1-18 point to 7757880; remote refs/tags/2.5.1-18 is absent; gh release v2.5.1-18 has title/tag v2.5.1-18, three deb assets, and one body separator; old Sileo 2.5.1-18 release is gone. |
| A11 | passed | specs/release-changelog/spec.md | 文件结构有效 - **WHEN** 读取 `CHANGELOG.md` - **THEN** 顶部存在 `## [Unreleased]` - **AND** 其后每个已发布版本使用 `## [<版本>] - YYYY-MM-DD` 标题 - **AND** 版本按从新到旧排列 - **AND** 文件底部为 `Unreleased` 和各版本提供 compare 或 releases 链接 | Parser accepts CHANGELOG.md with Unreleased first, dated versions newest-first, and link definitions at the bottom. |
| A12 | passed | specs/release-changelog/spec.md | 变更分类固定 - **WHEN** 版本节内出现分类标题 - **THEN** 中文块只允许 `### 新增`、`### 变更`、`### 弃用`、`### 移除`、`### 修复`、`### 安全` - **AND** 英文块只允许 `### Added`、`### Changed`、`### Deprecated`、`### Removed`、`### Fixed`、`### Security` - **AND** 不出现空分类；没有内容的分类直接省略 - **AND** 不新增 `性能`、`内部`、`依赖` 等 Keep a Changelog 之外的分类 | Parser accepts only the six Chinese and six English categories; a 性能 category test exits 2 with the allowed-category list. |
| A13 | passed | specs/release-changelog/spec.md | 双语分块有效 - **WHEN** 校验某个版本节 - **THEN** 中文分类和条目全部位于英文分类之前 - **AND** 每个中文分类都有对应的英文分类（如 `修复` 对应 `Fixed`），且顺序一致 - **AND** 中文块和英文块都至少包含一个分类和条目 - **AND** 条目描述用户可感知的变化，而不是提交哈希、文件重命名或纯内部重构 | Parsed blocks for 2.5.1-18 are zh 新增/变更/修复 then en Added/Changed/Fixed, mirrored in order; 2.5.1-16 mirrors the same way. |
| A14 | passed | specs/release-changelog/spec.md | 仓库内不插入分割线 - **WHEN** 读取 `CHANGELOG.md` 的任何版本节 - **THEN** 中文块与英文块之间不使用 `---`、`<hr>` 或其他 Markdown 分隔线 - **AND** 分割线只由 `Scripts/changelog.py` 在生成 Release 正文时插入 | grep for '^---$' and '<hr' in CHANGELOG.md returns nothing; the separator exists only in generated notes. |
| A15 | passed | specs/release-changelog/spec.md | 2.5.1-18 条目准确 - **WHEN** 阅读 `2.5.1-18` 条目 - **THEN** 至少覆盖：新安装默认使用“系统”主题、升级包时提供 RootHide 转换、从搜索列表下载安装包、更新屏蔽规则在重装后保留、安装/卸载队列显示阶段进度 - **AND** 包含标签实际包含的隐私改动：下载分析默认关闭、移除后台刷新提示、通知改为在设置页手动开启 - **AND** 不把 `build:`、`chore:`、归档文档等内部改动写成用户更新内容 | 2.5.1-18 covers System theme, RootHide conversion on upgrade, search-list download, queue progress, block-rule persistence, plus download analytics off, background refresh prompt removal, and notification opt-in. |
| A16 | passed | specs/release-changelog/spec.md | 2.5.1-16 条目准确 - **WHEN** 阅读 `2.5.1-16` 条目 - **THEN** 至少覆盖：在 Sileo 内转换兼容插件、从详情页下载和分享原始安装包、已安装文件树与大小、屏蔽更新、源管理增强和 522 处理 - **AND** 不把上游同步本身或未验证的能力写成已验证 | 2.5.1-16 covers in-app conversion, archive download/share, installed file tree, blocked updates, source management, and HTTP 522 handling. |
| A17 | passed | specs/release-changelog/spec.md | 当前版本存在且有效 - **WHEN** 运行 `python3 Scripts/changelog.py --check` - **THEN** 退出码为 0 - **AND** 不输出错误信息 | python3 Scripts/changelog.py --check exits 0 with no error output. |
| A18 | passed | specs/release-changelog/spec.md | 当前版本缺失 - **WHEN** `CHANGELOG.md` 中没有当前 `MARKETING_VERSION` 的版本节 - **THEN** 退出码非 0 - **AND** 错误信息包含缺失的版本号和应添加的标题 `## [<版本>] - YYYY-MM-DD` | --check --version 9.9.9 exits 2 and prints the missing version plus '## [9.9.9] - YYYY-MM-DD'. |
| A19 | passed | specs/release-changelog/spec.md | 结构无效 - **WHEN** 版本日期不是 `YYYY-MM-DD`、版本重复、版本顺序不是从新到旧、出现未知分类、空分类、缺少中文或英文块、英文分类与中文分类不镜像，或条目使用 `<br>` 混排 - **THEN** 退出码非 0 - **AND** 错误信息指出具体文件、版本和问题 | Missing English block, Chinese category after English, unknown category 性能, and <br> entries each exit 2 with file, line, version, and a specific message. |
| A20 | passed | specs/release-changelog/spec.md | 中英文块之间插入分割线 - **WHEN** 运行 `python3 Scripts/changelog.py --notes <版本>` - **THEN** 中文分类块和英文分类块之间恰好出现一次 `---` - **AND** `---` 前后各有一个空行 - **AND** 输出其余内容与对应版本节一致，不增加或删除条目 | Generated notes contain exactly one '---' between the language blocks with a blank line on each side; no entries were added or removed. |
| A21 | passed | specs/release-changelog/spec.md | 提取 2.5.1-18 - **WHEN** 运行 `python3 Scripts/changelog.py --notes 2.5.1-18` - **THEN** 输出以该版本节第一个分类标题或条目开始 - **AND** 输出在下一个 `## [` 标题前结束 - **AND** 不包含其他版本标题和 `[Unreleased]` | --notes 2.5.1-18 starts at the first Chinese category and ends at the last Fixed entry, with no other version heading or Unreleased content. |
| A22 | passed | specs/release-changelog/spec.md | 生成完整 Release 正文 - **WHEN** 运行 `python3 Scripts/changelog.py --notes 2.5.1-18 --github` - **THEN** 更新内容位于正文开头，并包含中英文块之间的 `---` - **AND** 其后是 rootful、rootless、RootHide 的适用环境与验证状态表，状态为待填写 - **AND** 最后是三个附件的 SHA-256 占位，文件名包含 `2.5.1-18` | --github appends the rootful/rootless/RootHide table and three SHA-256 placeholders with Sileo_2.5.1-18 filenames after the English block. |
| A23 | passed | specs/release-changelog/spec.md | 提取不存在的版本 - **WHEN** `--notes` 指定的版本不存在 - **THEN** 退出码非 0 - **AND** 错误信息列出可用版本或明确说明该版本缺失 | --notes 9.9.9 exits 2 and lists available sections: Unreleased, 2.5.1-18, 2.5.1-16. |
| A24 | passed | specs/release-changelog/spec.md | 缺少更新日志时提前失败 - **WHEN** 当前 `MARKETING_VERSION` 没有对应的 `CHANGELOG.md` 版本节 - **THEN** `build_packages.sh` 在第一个 scheme 构建前以非 0 退出 - **AND** 输出包含缺失版本和修复提示 | build_packages.sh line 10 runs changelog.py --check before the scheme loop at line 29; the missing-version path exits 2 and no scheme build starts. |
| A25 | passed | specs/release-changelog/spec.md | 更新日志有效时正常构建 - **WHEN** 当前版本条目存在且结构有效 - **THEN** 校验通过并继续原有的三线构建流程 - **AND** 不改变构建产物、架构、签名、命名或包内容 | --check exits 0 for MARKETING_VERSION 2.5.1-18, and CI run 49080120911 built and verified all three debs from this commit. |
| A26 | passed | specs/release-changelog/spec.md | 标签触发发布 - **WHEN** 推送形如 `v2.5.1-18` 的标签 - **THEN** Release 工作流被触发 - **AND** 构建使用去除 `v` 后的包版本定位 `CHANGELOG.md` 版本节和资产文件 | Tag pattern is 'v*'; pushing v2.5.1-18 triggered run 49080120911; later steps derive the package version with ${RELEASE_TAG#v}. |
| A27 | passed | specs/release-changelog/spec.md | 手动触发发布 - **WHEN** 通过 `workflow_dispatch` 输入标签 `v2.5.1-18` - **THEN** 工作流把标签规范为 `v` 前缀形式 - **AND** 创建的 Release 标签和标题均为 `v2.5.1-18` | Dispatch input description is v2.5.1-18; Normalize release tag prepends v when absent and exports RELEASE_TAG for later steps. |
| A28 | passed | specs/release-changelog/spec.md | 标题不含软件名 - **WHEN** Release 创建或更新 - **THEN** 标题等于发布标签（例如 `v2.5.1-18`） - **AND** 不拼接 `Sileo` 或其他软件名 | Publish step uses --title "$RELEASE_TAG"; gh release view shows name v2.5.1-18 with no Sileo prefix. |
| A29 | passed | specs/release-changelog/spec.md | 迁移完成 - **WHEN** 迁移执行完成 - **THEN** 本地和远端存在 `v2.5.1-18` 标签 - **AND** 远端 Release 的标签和标题均为 `v2.5.1-18`，包含 rootful、rootless、RootHide 三个 deb - **AND** 旧 `2.5.1-18` 标签和旧 Release 不再存在 | Remote v2.5.1-18 release has three deb assets and a separator in the body; old tag refs/tags/2.5.1-18 and old Sileo 2.5.1-18 release no longer exist. |
| A30 | passed | specs/release-changelog/spec.md | 中文 README 包含差异章节 - **WHEN** 读取 `README.md` - **THEN** 存在「与上游的差异」章节 - **AND** 按功能主题覆盖转换、下载与分享、版本选择、更新屏蔽、翻译、文件树、源管理、大小显示、主题、隐私与通知等当前 fork 改动 - **AND** 链接到 `CHANGELOG.md` 与上游仓库 | README.md contains the Chinese section at line 7, covering conversion, download/share, versions, blocked updates, translation, file tree, sources, size, theme, privacy, and notifications, with links. |
| A31 | passed | specs/release-changelog/spec.md | 英文 README 与中文对应 - **WHEN** 读取 `README.en.md` - **THEN** 存在「Differences from upstream」章节 - **AND** 主题、事实和链接与中文 README 一致 | README.en.md contains the English section at line 7 with the same 11 themes, facts, and links. |
| A32 | passed | specs/release-changelog/spec.md | Release 正文结构 - **WHEN** 创建某个版本的 GitHub Release - **THEN** 正文开头是该版本的中英双语更新内容，并在两种语言之间显示分割线 - **AND** 之后是适用环境与验证状态表 - **AND** 最后是三个附件的 SHA-256 - **AND** 更新内容与 `CHANGELOG.md` 对应版本节一致（不含仓库内不存在的分割线） - **AND** 可使用 `--notes <版本> --github` 生成该结构，再填写实际验证状态和 SHA | The published v2.5.1-18 body starts with Chinese entries, has one '---' at line 19, then English entries, the environment table, and SHA placeholders; privacy entries are included. |
| A33 | passed | specs/release-changelog/spec.md | 后续会话遵循规则 - **WHEN** 后续 Agent 会话准备发布新版本 - **THEN** 能在 `AGENTS.md` 找到版本号、changelog、标签、Release 正文和 README 的对应步骤 - **AND** 规则不要求引入第三方工具或联网 | AGENTS.md records the changelog, tag, release title, separator, and README rules; the change spec contains the same requirements and no third-party tooling. |

## 检查

| Agent 报告的检查 | 结果 | 执行与证据 |
| --- | --- | --- |
| head-and-worktree | passed | HEAD 7757880; only Runtime-managed comet-state.yaml is modified after the candidate commit |
| changelog-check | passed | python3 Scripts/changelog.py --check exited 0 |
| notes-separator | passed | exactly one '---' at line 19, blank lines 18 and 20 |
| notes-github | passed | environment table and three Sileo_2.5.1-18 SHA placeholders appended |
| changelog-structure | passed | no separators in CHANGELOG.md; blocks mirror zh to en; Unreleased empty |
| negative-validation | passed | missing version, missing English block, misplaced Chinese, unknown category, missing notes, and <br> all exit 2 with specific messages |
| workflow-and-title | passed | v* trigger, normalize step, title equals tag; YAML parses |
| build-gate-order | passed | changelog.py --check on line 10 precedes the scheme loop on line 29 |
| bilingual-readme | passed | both READMEs have 11 themed bullets and links to CHANGELOG and upstream |
| maintenance-docs | passed | AGENTS.md and change spec record tag, title, separator, and README rules |
| remote-migration | passed | v2.5.1-18 release/tag with three assets; old 2.5.1-18 release and tag removed |
| ci-run | passed | run 49080120911 completed successfully from the v2.5.1-18 tag |

### Builder 报告的证据

以下为 Builder 报告，不等同于 Runtime 检查凭据或独立验收结果。

- changelog-check: passed — python3 Scripts/changelog.py --check at 7757880 exited 0
- release-notes-separator: passed — --notes 2.5.1-18 contains exactly one '---' at line 19 with blank lines 18 and 20
- release-notes-github: passed — --notes 2.5.1-18 --github keeps the separator and appends the environment table plus three SHA-256 placeholders named Sileo_2.5.1-18_*
- changelog-no-separator: passed — grep '^---$' CHANGELOG.md returned no matches
- privacy-entries-moved: passed — Unreleased is empty; download analytics, background refresh prompt, and notification opt-in entries appear in [2.5.1-18] Chinese 变更 and English Changed
- negative-validation: passed — missing MARKETING_VERSION, missing English block, Chinese category after English, unknown category 性能, missing --notes version, and <br> entries each exit 2 with a specific message
- workflow-yaml: passed — Ruby YAML.load_file parsed .github/workflows/release.yml; steps include Normalize release tag, Build, Verify assets, Generate notes, Publish
- workflow-tag-trigger: passed — trigger is v*; normalization prepends v; release title is $RELEASE_TAG; tag-triggered CI run 49080120911 completed successfully
- readme-zh: passed — README.md line 7 has 与上游的差异 with 11 themed bullets linking CHANGELOG.md and the upstream repo
- readme-en: passed — README.en.md line 7 has Differences from upstream with 11 matching bullets and links
- agents-and-spec: passed — AGENTS.md records v-prefixed tags, release title, separator, and README sync; change spec specs/release-changelog/spec.md contains the full requirements
- release-migration: passed — gh release view v2.5.1-18 shows title/tag v2.5.1-18, three deb assets, body separator at line 19; remote refs/tags/2.5.1-18 is gone and old release Sileo 2.5.1-18 no longer exists
- py-compile: passed — python3 -m py_compile Scripts/changelog.py succeeded
- 已知限制: 远端旧 Release 与旧标签已按用户确认删除；新 Release 保留三个 deb 资产。
- 已知限制: 发布说明中的验证状态和 SHA-256 仍为占位，沿用既有发布流程。

## 阻塞项

- **user**: Verification passed; user acceptance is required before Archive. — next: `await-user`

## 风险与跳过的工作

- 远端旧 Release 和旧标签已按用户确认删除；新 Release 保留三个 deb 资产。
- 发布说明中的验证状态与 SHA-256 仍为占位，需在后续发布中填写实际结果。

## 之前的迭代

| 目标周期 | 迭代 | 尝试 | 结果 | 未解决项 | 摘要 | 完成时间 |
| ---: | ---: | ---: | --- | --- | --- | --- |
| 1 | 1 | 1 | pass | — | 全部 33 项验收通过：Release 正文在中英文块之间包含一条分割线，工作流按 v* 标签触发并以标签作为标题，CHANGELOG 隐私条目已归入 2.5.1-18，两份 README 均有与上游的差异章节；本地与远端 v2.5.1-18 一致，CI 发布成功，旧标签和旧 Release 已删除。 | 2026-12-13T07:22:14.927Z |



## 结论

全部 33 项验收通过：Release 正文在中英文块之间包含一条分割线，工作流按 v* 标签触发并以标签作为标题，CHANGELOG 隐私条目已归入 2.5.1-18，两份 README 均有与上游的差异章节；本地与远端 v2.5.1-18 一致，CI 发布成功，旧标签和旧 Release 已删除。
