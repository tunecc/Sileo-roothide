# 目标

让 GitHub Release 正文在中英文更新内容之间带有分割线，把发布标签统一为 `v<版本>` 形式并让 Release 标题不再带软件名，同时让仓库主页 README 持续记录本 fork 相对上游的用户可见更新，并把已发布但漏记的隐私改动补进更新日志。

# 背景与研究结论

## 仓库现状

- `Scripts/changelog.py --notes` 直接输出版本节正文，中文 `###` 分类块之后紧接英文 `###` 分类块，两者之间只有空行，没有分割线；`--github` 再追加适用环境表和 SHA-256 占位。
- 现有标签为 `2.5.1-18`，GitHub Release 标题为 `Sileo 2.5.1-18`，包含三个 deb 资产。
- `.github/workflows/release.yml` 当前由 `[0-9]*` 标签触发，发布标题写死为 `Sileo ${VERSION}`；手动触发输入示例仍是 `2.5.1-18`。
- `README.md` / `README.en.md` 是面向 RootHide 用户的功能指南，底部只说明“基于 RootHide 版 Sileo”，没有集中列出本 fork 相对上游的差异。
- 标签 `2.5.1-18` 指向 `4326de4`，其中包含 `0f9539a`（下载分析默认关闭、移除后台刷新提示）和 `3e25239`（通知改为设置页手动开启），但 `CHANGELOG.md` 把这三项放在 `Unreleased`，已发布的 Release 正文因此没有它们。
- CI 已改为无证书流程，支持标签推送和 `workflow_dispatch`；`RELEASE_TAG` 在各步骤中已用 `${RELEASE_TAG#v}` 去掉 `v` 前缀得到包版本。

## 结论

- 分割线只在生成 Release 正文时插入，`CHANGELOG.md` 结构保持一致。
- 标签和 Release 标题统一为 `v<版本>`，版本节和包文件名继续使用不带 `v` 的 `<版本>`。
- README 用功能主题摘要说明相对上游的差异，并链接完整 `CHANGELOG.md` 与上游仓库；后续用户可见变化需要同步两份 README。
- 三个已随 `2.5.1-18` 发布的隐私改动移入该版本节，确保 Release 正文与实际包内容一致。

# 范围

## 目录结构

### 修改

- `Scripts/changelog.py`：`render_notes` 在中文分类块与英文分类块之间插入 Markdown 水平线 `---`（前后各一个空行）；`--notes` 和 `--notes --github` 都使用该输出；`--check` 的校验规则不变，`CHANGELOG.md` 本身不插入分割线。
- `.github/workflows/release.yml`：标签触发改为 `v*`；手动触发示例改为 `v2.5.1-18`；统一把 `RELEASE_TAG` 规范为 `v<版本>`；Release 标题直接使用标签名（不再拼 `Sileo`）；构建、资产校验、Release 正文生成和上传步骤保持不变。
- `CHANGELOG.md`：把 `Unreleased` 中的三条隐私改动（下载分析默认关闭、移除后台刷新提示、通知改为手动开启）移入 `[2.5.1-18]` 的中文 `### 变更` 和英文 `### Changed`；`Unreleased` 保留为空标题。
- `README.md`：新增「与上游的差异」章节，用功能主题概括本 fork 的用户可见改动，并链接 `CHANGELOG.md` 与上游仓库。
- `README.en.md`：新增对应的「Differences from upstream」章节，内容与中文主题一一对应。
- `AGENTS.md`（本机文件，被 `.gitignore` 忽略）：补充发布标签 `v` 前缀、Release 标题用标签名、分割线规则，以及用户可见功能变化时同步 README 的维护规则。

### 新建

- `docs/comet/changes/release-notes-and-readme/specs/release-changelog/spec.md`：本 change 的完整目标规格，覆盖现有更新日志要求以及本次新增的分割线、标签前缀和 README 差异摘要要求。

### 删除

- 无。

### 明确不建 / 不修改

- 不在 `CHANGELOG.md` 内插入 `---`，避免影响仓库内阅读和既有校验结构。
- 不修改 `Scripts/build_packages.sh`、`Scripts/package_release.sh`、包内容、版本号、产物命名或签名。
- 不新增自动生成 README 或自动同步上游的脚本；README 内容继续人工维护。
- 不改应用内 UI，不新增应用内更新日志。
- 不重命名 `2.5.1-16` 或其他历史标签；只迁移当前 `2.5.1-18`。

# 非目标

- 不提升 `MARKETING_VERSION`，不构建或修改已发布的 deb 内容。
- 不把 README 改写成逐提交的完整变更清单，也不回填全部历史细节。
- 不引入 semantic-release、release-please、git-cliff 或第三方 Python 包。
- 不改变 Release 正文里适用环境表、验证状态和 SHA-256 的既有含义。

# 约束

- 分割线只使用标准 Markdown 水平线 `---`，位于英文块首个分类标题之前，前后各保留一个空行。
- 标签格式固定为 `v<版本>`，例如 `v2.5.1-18`；包版本、`CHANGELOG.md` 版本节和资产文件名仍为 `<版本>`。
- Release 标题必须与标签完全一致，不再包含 `Sileo`。
- README 中文和英文两份必须同时更新，主题与事实一致。
- 迁移现有标签时保留三个 deb 资产，不重新签名或修改包内容。

# 关键决定

- Q1：Release 标题使用 `v2.5.1-18`，完全不带软件名。
- Q2：现有 `2.5.1-18` 标签和 Release 一并迁移为 `v2.5.1-18`，远端旧标签和旧 Release 在新 Release 成功后删除。
- Q3：分割线只加在生成的 Release 正文，`CHANGELOG.md` 保持现状。
- Q4：README 用功能主题摘要呈现与上游的差异，并链接完整更新日志。
- Q5：把 `Unreleased` 中已随 `2.5.1-18` 发布的隐私改动移入 `[2.5.1-18]`，重新生成的发布说明包含它们。

# 验收示例

- A1: `python3 Scripts/changelog.py --notes 2.5.1-18` 的输出在中文分类块与英文分类块之间恰好出现一次 `---`，`---` 前后各有一个空行；输出不包含其他版本或 `[Unreleased]`。
- A2: `python3 Scripts/changelog.py --notes 2.5.1-18 --github` 在英文块之后继续输出适用环境表与三个 SHA-256 占位，文件名包含 `2.5.1-18`。
- A3: `python3 Scripts/changelog.py --check` 退出码为 0；`CHANGELOG.md` 中不出现 `---` 分割线，中文块后仍直接是英文分类块。
- A4: `[2.5.1-18]` 的中文 `### 变更` 和英文 `### Changed` 同时包含下载分析默认关闭、移除后台刷新提示、通知改为设置页手动开启三项；`Unreleased` 不再包含这三项。
- A5: `.github/workflows/release.yml` 的标签触发只匹配 `v*`；手动输入说明使用 `v2.5.1-18`；发布步骤的 Release 标题等于规范化后的标签 `v2.5.1-18`，而不是 `Sileo 2.5.1-18`。
- A6: 工作流仍会先校验 changelog、构建三线包、校验三个 deb、生成带分割线的发布说明、上传资产并创建或更新 Release；YAML 可被解析。
- A7: `README.md` 存在「与上游的差异」章节，按功能主题覆盖转换、下载与分享、版本选择、更新屏蔽、翻译、文件树、源管理、大小显示、主题、隐私与通知等本 fork 改动，并链接 `CHANGELOG.md` 与上游仓库。
- A8: `README.en.md` 存在对应的「Differences from upstream」章节，主题和事实与中文版一致。
- A9: `AGENTS.md` 记录标签 `v` 前缀、Release 标题、分割线和 README 同步规则；`docs/comet/changes/release-notes-and-readme/specs/release-changelog/spec.md` 包含对应的完整要求。
- A10: 本地和远端存在 `v2.5.1-18` 标签且指向本次提交；旧 `2.5.1-18` 标签不再保留；远端 Release 标题和标签均为 `v2.5.1-18`，包含三个 deb 资产且正文含分割线；旧 `Sileo 2.5.1-18` Release 已删除。

# Open questions

无。Q1–Q5 已由用户确认。
