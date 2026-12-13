---
generated_from_state_version: 8
---

# 验证

## 当前结果

- 结果: **已归档**
- 验证情况: **已在实现会话中完成验收**
- 目标周期: 1
- 迭代: 1
- 验证器尝试次数: 1
- 完成时间: 2026-12-13T04:37:15.635Z
- 摘要: Pass. The bilingual Keep a Changelog file, validation/extraction script, build gate and AGENTS.md rule match the confirmed Shape. All 21 acceptance items have fresh evidence; the rootful build confirms the gate does not break the release flow.

## 验收

| 编号 | 结果 | 来源 | 验收项 | 原因 |
| --- | --- | --- | --- | --- |
| A1 | passed | brief.md | A1: `CHANGELOG.md` 存在于仓库根目录，包含 `## [Unreleased]` 和 `## [2.5.1-18] - 2026-12-13`、`## [2.5.1-16] - 2026-12-09`；版本按从新到旧排列，分类标题固定为中英并列的六类，每条变更同时包含中文和英文。 | CHANGELOG.md is at the repository root with ## [Unreleased], ## [2.5.1-18] - 2026-12-13 and ## [2.5.1-16] - 2026-12-09 in newest-first order. Category headings are the fixed bilingual six; every entry contains Chinese followed by <br> and English. --check exits 0. |
| A2 | passed | brief.md | A2: `2.5.1-18` 条目准确覆盖该版本的用户可见变化（默认主题改为 System、升级包时提供 RootHide 转换、从搜索列表下载安装包、更新屏蔽规则持久化、安装/卸载队列阶段进度等），不包含纯构建或内部文档提交；`2.5.1-16` 条目覆盖该版本发布时的转换、下载分享、文件树、屏蔽更新、源管理等功能。 | The 2.5.1-18 section covers the System default theme, RootHide conversion on upgrade, archive download from search results, persisted update block rules and queue phase progress. The 2.5.1-16 section covers conversion, archive download/share, file tree, blocked updates, translation, long-press actions and source management. No build: or chore: commits were written as user changes. |
| A3 | passed | brief.md | A3: `python3 Scripts/changelog.py --check` 在当前 `MARKETING_VERSION` 有对应条目时退出码为 0；将版本改成不存在的值测试时，退出码非 0，并输出缺失的版本号和应添加的标题。 | python3 Scripts/changelog.py --check exits 0 for MARKETING_VERSION 2.5.1-18. With --version 9.9.9 it exits 2 and prints 'no section for MARKETING_VERSION 9.9.9' plus the exact '## [9.9.9] - YYYY-MM-DD' heading to add. |
| A4 | passed | brief.md | A4: `python3 Scripts/changelog.py --notes 2.5.1-18` 只输出 `2.5.1-18` 这一节的内容，不包含其他版本、不包含 `[Unreleased]`，可直接粘贴为 GitHub Release 正文的更新内容部分。 | python3 Scripts/changelog.py --notes 2.5.1-18 outputs only the 2.5.1-18 body (14 lines), starting at '### 新增 / Added' and ending at the last fixed entry; it contains no other version heading, [Unreleased], or link definitions. |
| A5 | passed | brief.md | A5: `Scripts/build_packages.sh` 在构建开始前执行校验；缺少当前版本条目时在任何 scheme 构建前失败，存在条目时继续原构建流程。 | build_packages.sh runs the Python check immediately after cd to the repo root, before the THEOS check, the build lock, and the scheme loop. A temp root with version 9.9.9 exits 2 before 'Set THEOS'; a valid 2.5.1-18 root proceeds to the THEOS check, and a real rootful build exited 0. |
| A6 | passed | brief.md | A6: 按回填范围（Q3）生成的历史条目与对应提交/归档材料一致，不把未验证或未发布的内容写成已发布。 | Both backfilled entries were checked against commits in 2.5.1-16..2.5.1-18, the 2.5.1-16 release body, and the README feature guides. Dates match the tag commits (2026-12-09 and 2026-12-13). No unreleased or unverified capability is presented as released. |
| A7 | passed | brief.md | A7: GitHub Release 模板（文档或脚本输出）保留现有适用环境表与 SHA-256 位置，更新内容位于正文开头；若 Q4 不选脚本，则以 `CHANGELOG.md` 条目为准并人工复制。 | --notes 2.5.1-18 --github outputs the notes first, then the existing rootful/rootless/RootHide environment table with 待填写 statuses, then three SHA-256 placeholders. This preserves the existing release-body structure while forcing real verification status and hashes to be filled. |
| A8 | passed | specs/release-changelog/spec.md | 文件结构有效 - **WHEN** 读取 `CHANGELOG.md` - **THEN** 顶部存在 `## [Unreleased]` - **AND** 其后每个已发布版本使用 `## [<版本>] - YYYY-MM-DD` 标题 - **AND** 版本按从新到旧排列 - **AND** 文件底部为 `Unreleased` 和各版本提供 compare 或 releases 链接 | The file starts with Unreleased, then released versions newest first, and ends with link definitions for [Unreleased], [2.5.1-18] and [2.5.1-16]. The validator checks the first section, dates, order and links; the harness covers missing Unreleased and missing version links. |
| A9 | passed | specs/release-changelog/spec.md | 变更分类固定 - **WHEN** 版本节内出现分类标题 - **THEN** 只允许 `### 新增 / Added`、`### 变更 / Changed`、`### 弃用 / Deprecated`、`### 移除 / Removed`、`### 修复 / Fixed`、`### 安全 / Security` - **AND** 不出现空分类；没有内容的分类直接省略 - **AND** 不新增 `性能`、`内部`、`依赖` 等 Keep a Changelog 之外的分类 | Only the six fixed headings are accepted. The harness rejects '性能 / Performance' as unknown and rejects an empty '变更 / Changed' section; the actual file has no empty categories. |
| A10 | passed | specs/release-changelog/spec.md | 双语条目有效 - **WHEN** 校验某个版本节 - **THEN** 每个顶层列表项都包含 `<br>` - **AND** `<br>` 两侧都有非空文本 - **AND** 条目描述用户可感知的变化，而不是提交哈希、文件重命名或纯内部重构 | Every top-level entry in both released sections contains <br> with non-empty text on both sides. The harness rejects an entry without <br>, and the content review confirmed the entries describe user-visible changes rather than commit hashes or internal refactors. |
| A11 | passed | specs/release-changelog/spec.md | 2.5.1-18 条目准确 - **WHEN** 阅读 `2.5.1-18` 条目 - **THEN** 至少覆盖：新安装默认使用“系统”主题、升级包时提供 RootHide 转换、从搜索列表下载安装包、更新屏蔽规则在重装后保留、安装/卸载队列显示阶段进度 - **AND** 不把 `build:`、`chore:`、归档文档等内部改动写成用户更新内容 | 2.5.1-18 covers all required items: System theme, RootHide conversion on upgrade, search-list archive download, persisted block rules, and queue phase progress, plus the search-list alert/share-sheet fix. No build or archive-document commit is included. |
| A12 | passed | specs/release-changelog/spec.md | 2.5.1-16 条目准确 - **WHEN** 阅读 `2.5.1-16` 条目 - **THEN** 至少覆盖：在 Sileo 内转换兼容插件、从详情页下载和分享原始安装包、已安装文件树与大小、屏蔽更新、源管理增强和 522 处理 - **AND** 不把上游同步本身或未验证的能力写成已验证 | 2.5.1-16 covers in-app conversion (including WCRefine mixed-case IDs), archive download/share, installed-file tree, block updates, translation, long-press version actions, source search/disable/export, HTTP 522 classification and rootless/RootHide version access. It does not claim upstream sync or unverified device results. |
| A13 | passed | specs/release-changelog/spec.md | 当前版本存在且有效 - **WHEN** 运行 `python3 Scripts/changelog.py --check` - **THEN** 退出码为 0 - **AND** 不输出错误信息 | python3 Scripts/changelog.py --check exits 0 and prints no output. |
| A14 | passed | specs/release-changelog/spec.md | 当前版本缺失 - **WHEN** `CHANGELOG.md` 中没有当前 `MARKETING_VERSION` 的版本节 - **THEN** 退出码非 0 - **AND** 错误信息包含缺失的版本号和应添加的标题 `## [<版本>] - YYYY-MM-DD` | With --version 9.9.9, --check exits 2 and the message contains both '9.9.9' and '## [9.9.9] - YYYY-MM-DD'. |
| A15 | passed | specs/release-changelog/spec.md | 结构无效 - **WHEN** 版本日期不是 `YYYY-MM-DD`、版本重复、版本顺序不是从新到旧、出现未知分类、空分类或缺少双语分隔 - **THEN** 退出码非 0 - **AND** 错误信息指出具体文件、版本和问题 | The harness verified exit 2 and specific messages for invalid date, duplicate version, wrong order, unknown category, empty category, missing bilingual <br>, and missing version link. |
| A16 | passed | specs/release-changelog/spec.md | 提取 2.5.1-18 - **WHEN** 运行 `python3 Scripts/changelog.py --notes 2.5.1-18` - **THEN** 输出以该版本节第一个分类标题或条目开始 - **AND** 输出在下一个 `## [` 标题前结束 - **AND** 不包含其他版本标题和 `[Unreleased]` | --notes 2.5.1-18 starts with the first category heading and ends before the next '## [' heading; it does not contain other versions or [Unreleased]. |
| A17 | passed | specs/release-changelog/spec.md | 提取不存在的版本 - **WHEN** `--notes` 指定的版本不存在 - **THEN** 退出码非 0 - **AND** 错误信息列出可用版本或明确说明该版本缺失 | --notes 9.9.9 exits 2 with 'no section for version 9.9.9; available: Unreleased, 2.5.1-18, 2.5.1-16'. |
| A18 | passed | specs/release-changelog/spec.md | 缺少更新日志时提前失败 - **WHEN** 当前 `MARKETING_VERSION` 没有对应的 `CHANGELOG.md` 版本节 - **THEN** `build_packages.sh` 在第一个 scheme 构建前以非 0 退出 - **AND** 输出包含缺失版本和修复提示 | In a temp repo root with MARKETING_VERSION 9.9.9 and no valid THEOS, build_packages.sh exits 2 with the missing-version message and never reaches the THEOS check or a scheme build. |
| A19 | passed | specs/release-changelog/spec.md | 更新日志有效时正常构建 - **WHEN** 当前版本条目存在且结构有效 - **THEN** 校验通过并继续原有的三线构建流程 - **AND** 不改变构建产物、架构、签名、命名或包内容 | With a valid 2.5.1-18 section the gate passes and the script proceeds to the existing THEOS check; a real rootful build exited 0 and produced the expected deb. The tracked diff only adds the gate lines and does not change package logic, naming, architecture, signing or contents. Rootless and roothide were not rebuilt in this change. |
| A20 | passed | specs/release-changelog/spec.md | Release 正文结构 - **WHEN** 创建某个版本的 GitHub Release - **THEN** 正文开头是该版本的中英双语更新内容 - **AND** 之后是适用环境与验证状态表 - **AND** 最后是三个附件的 SHA-256 - **AND** 更新内容与 `CHANGELOG.md` 对应版本节一致 | The --github output places the bilingual update notes first, the environment/verification table second, and the three SHA-256 placeholders last; the notes are exactly the 2.5.1-18 section from CHANGELOG.md. No remote GitHub Release was created or edited. |
| A21 | passed | specs/release-changelog/spec.md | 后续会话遵循规则 - **WHEN** 后续 Agent 会话准备发布新版本 - **THEN** 能在 `AGENTS.md` 找到版本号、changelog、校验和 Release 正文的对应步骤 - **AND** 规则不要求引入第三方工具或联网 | AGENTS.md in both the change worktree and the main checkout contains the '发布与更新日志' section with version bump -> changelog, --check, --notes --github, and no-release-without-entry rules. It requires no third-party tool or network. The file is gitignored, so this is a local rule; the versioned enforcement is the build gate. |

## 检查

| Agent 报告的检查 | 结果 | 执行与证据 | 验收项 | 执行原因 |
| --- | --- | --- | --- | --- |
| changelog-check | passed | python3 Scripts/changelog.py --check: exit 0, no output. The script resolved 2.5.1-18 from the Sileo app target (configs carrying SILEO_ROOTHIDE_LINK and Sileo/Info.plist), not from the daemon/wrapper/demo/upstream targets. | A1, A3, A8, A13 | — |
| validation-harness | passed | python3 -I /tmp/changelog-tests.py: 13/13 passed. Invalid date, duplicate version, wrong order, unknown category, empty category, missing bilingual <br>, missing version link, missing Unreleased first section, notes isolation, notes excludes GitHub table, GitHub body structure, missing --notes version, and --github without --notes all behaved as required. | A3, A8, A9, A10, A14, A15, A17 | — |
| notes-extraction | passed | python3 Scripts/changelog.py --notes 2.5.1-18: exit 0, 14 lines, starts with '### 新增 / Added', contains no other version heading, no [Unreleased], no bottom link definitions, and no environment table. | A4, A16 | — |
| github-release-body | passed | python3 Scripts/changelog.py --notes 2.5.1-18 --github: exit 0. Output starts with the 2.5.1-18 notes, then the iOS 15+ rootful/rootless/RootHide table with 待填写 statuses, then three <SHA-256> placeholders for Sileo_2.5.1-18_*.deb. | A7, A20 | — |
| build-gate-both-paths | passed | Temp repo root with MARKETING_VERSION 9.9.9: build_packages.sh exits 2 with 'no section for MARKETING_VERSION 9.9.9' and never reaches the THEOS check or a scheme build. With 2.5.1-18: the changelog check passes and the script proceeds to 'Set THEOS', proving the gate is before the scheme loop. | A5, A18, A19 | — |
| rootful-build | passed | Reused Builder evidence on the same candidate: Scripts/build_packages.sh rootful exited 0 after the gate and produced out/Sileo_2.5.1-18_rootful_arm.deb (3,229,404 bytes). No code changes were made after this build; rootless and roothide were not rerun. | A5, A19 | — |
| shell-syntax | passed | bash -n Scripts/build_packages.sh: exit 0. | A5, A18, A19 | — |
| python-compile | passed | PYTHONPYCACHEPREFIX=/tmp/changelog-pycache python3 -m py_compile Scripts/changelog.py: exit 0. | A3, A4 | — |
| content-review | passed | Read CHANGELOG.md and compared it with commits 2.5.1-16..2.5.1-18, the 2.5.1-16 feature range, the 2.5.1-16 GitHub Release body, and the README feature guides. The 2.5.1-18 section covers the System theme, upgrade conversion, search-list archive download, persisted block rules and queue phase progress; the 2.5.1-16 section covers conversion, archive sharing, file tree, block updates, translation and source management. Dates 2026-12-13 and 2026-12-09 match the tag commits. | A2, A6, A11, A12 | — |
| agents-rule | passed | grep '发布与更新日志' returns one match in the change worktree AGENTS.md and one in the main checkout AGENTS.md. The rule covers version bump -> changelog, --check, --notes --github, and no release without an entry, with no third-party tool or network requirement. | A21 | — |
| diff-check | passed | git diff --check: exit 0. The tracked diff is the 5-line gate in Scripts/build_packages.sh; CHANGELOG.md and Scripts/changelog.py are new files. AGENTS.md is gitignored. | A1, A5, A19 | — |

### Builder 报告的证据

以下为 Builder 报告，不等同于 Runtime 检查凭据或独立验收结果。

- changelog-check: passed — python3 Scripts/changelog.py --check: exit 0. Resolved the Sileo app target's MARKETING_VERSION 2.5.1-18 from Sileo.xcodeproj/project.pbxproj; other targets (daemon/wrapper/demo/upstream app) have separate versions.
- changelog-validation-cases: passed — python3 -I /tmp/changelog-tests.py: 13/13 passed. Covered invalid date, duplicate version, wrong order, unknown category, empty category, missing bilingual <br>, missing version link, missing Unreleased first section, notes isolation, GitHub table exclusion, GitHub body structure, missing --notes version, and --github without --notes.
- notes-extraction: passed — python3 Scripts/changelog.py --notes 2.5.1-18: exit 0; output starts with '### 新增 / Added', contains only the 2.5.1-18 section, and contains no other version, [Unreleased], or bottom link definitions.
- github-release-body: passed — python3 Scripts/changelog.py --notes 2.5.1-18 --github: exit 0; update notes first, then the rootful/rootless/RootHide environment table with '待填写' verification status, then three <SHA-256> placeholders for Sileo_2.5.1-18_*.deb.
- build-gate-missing-version: passed — Temp repo root with MARKETING_VERSION 9.9.9 and THEOS missing: Scripts/build_packages.sh exits 2 with 'no section for MARKETING_VERSION 9.9.9' and never reaches 'Set THEOS' or any scheme build.
- build-gate-valid-version: passed — Same temp repo with MARKETING_VERSION 2.5.1-18: the changelog check passes and the script proceeds to the THEOS check, proving the gate is before the scheme loop and does not block a valid release.
- rootful-build: passed — Scripts/build_packages.sh rootful: exit 0 after the gate; Theos and dpkg-deb completed and produced out/Sileo_2.5.1-18_rootful_arm.deb (3,229,404 bytes). The artifact remains in the ignored out/ directory.
- shell-syntax: passed — bash -n Scripts/build_packages.sh: exit 0.
- python-compile: passed — python3 -m py_compile Scripts/changelog.py: exit 0.
- content-accuracy: passed — Reviewed commits 2.5.1-16..2.5.1-18 (6 user-visible commits), the 2.5.1-16 feature range and README guides. 2.5.1-18 covers System theme, upgrade conversion, search-list archive download, persisted block rules and queue phase progress; 2.5.1-16 covers conversion, archive sharing, file tree, block updates and source management. Dates 2026-12-13 and 2026-12-09 match the tag commits.
- agents-release-rule: passed — AGENTS.md contains a '## 发布与更新日志' section in the change worktree and the main checkout, covering version bump -> changelog, --check, --notes --github, and no release without an entry. AGENTS.md is gitignored, so this is a local rule; the tracked enforcement is the build gate.
- diff-check: passed — git diff --check: exit 0; tracked diff is only the 5-line gate addition in Scripts/build_packages.sh, plus new CHANGELOG.md and Scripts/changelog.py.
- 已知限制: AGENTS.md is ignored by .gitignore; the release rule was written to the main checkout and mirrored in this worktree, but it is not part of the tracked change. The build gate is the versioned enforcement.
- 已知限制: Only the rootful scheme was rebuilt to prove the gate does not break the flow; rootless and roothide were not rebuilt in this change, and Scripts/package_release.sh was intentionally untouched because the main checkout has an uncommitted compression change.
- 已知限制: The GitHub Release for 2.5.1-18 was not created or edited; publishing is a remote write and awaits a separate decision. The body can be generated with --notes 2.5.1-18 --github.

## 阻塞项

_无。_

## 风险与跳过的工作

- AGENTS.md is gitignored, so the maintenance rule is local to this machine's checkouts rather than part of the tracked change. The build gate and the script are tracked.
- Only the rootful scheme was rebuilt after the gate change; rootless and roothide were not rerun. The gate is common to all schemes and sits before the loop, and the shell syntax check passed.
- The 2.5.1-18 GitHub Release was not created or edited because that is a remote write requiring separate authorization. The body can be generated with --notes 2.5.1-18 --github.

## 之前的迭代

| 目标周期 | 迭代 | 尝试 | 结果 | 未解决项 | 摘要 | 完成时间 |
| ---: | ---: | ---: | --- | --- | --- | --- |
| 1 | 1 | 1 | pass | — | Pass. The bilingual Keep a Changelog file, validation/extraction script, build gate and AGENTS.md rule match the confirmed Shape. All 21 acceptance items have fresh evidence; the rootful build confirms the gate does not break the release flow. | 2026-12-13T04:37:15.635Z |



## 结论

Pass. The bilingual Keep a Changelog file, validation/extraction script, build gate and AGENTS.md rule match the confirmed Shape. All 21 acceptance items have fresh evidence; the rootful build confirms the gate does not break the release flow.
