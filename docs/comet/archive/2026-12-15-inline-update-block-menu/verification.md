---
generated_from_state_version: 8
---

# 验证

## 当前结果

- 结果: **已归档**
- 验证情况: **已完成检查，验证结果已确认**
- 目标周期: 1
- 迭代: 1
- 验证器尝试次数: 1
- 完成时间: 2026-12-15T15:13:58.089Z
- 摘要: 长按菜单屏蔽更新已改为两选项 UIMenu 子菜单面板，不再弹底部操作表；无候选/已屏蔽快速路径和详情页分享底部操作表保持可用，82 项测试通过。

## 验收

| 编号 | 结果 | 来源 | 验收项 | 原因 |
| --- | --- | --- | --- | --- |
| A1 | passed | brief.md | A1：任意包条目长按菜单（搜索、已安装、更新、News、精选包/横幅）或详情页操作按钮长按菜单中，已安装且未屏蔽的包存在更新的候选版本时，顶层菜单只显示一个「屏蔽更新」入口，该入口是可展开的子菜单，子菜单中恰好包含「永久屏蔽」和「屏蔽此版本（候选版本）」两个选项，不包含「取消」行，也不在顶层直接显示这两个选项。 | PackageQueueButton.actionItems 与 detailActions 在有候选版本且未屏蔽时通过 UpdateBlockAction.scopeActions() 生成仅含永久屏蔽和屏蔽此版本两项的 UIMenu，PackageViewController.actions 返回 [UIMenuElement] 并统一作用于搜索/已安装/更新/News/精选包/精选横幅及详情页长按菜单；测试 testLongPressMenuHasSingleBlockEntryWithDistinctCandidateVersions、testBlockMenuItemBuildsTwoScopeSubmenuWithoutPresentingSheet、testDetailPageBlockMenuItemAlsoUsesSubmenuWithoutFallbackPresentation 验证顶层仅一个入口、子菜单两项且无取消行。 |
| A2 | passed | brief.md | A2：点击长按菜单中的「屏蔽更新」时，不呈现任何底部 UIAlertController 操作表，而是通过菜单子面板展示上述两个选项；选择「永久屏蔽」写入永久规则，选择「屏蔽此版本（候选版本）」写入最大版本规则，并按现有逻辑发送更新列表刷新通知。 | 长按菜单项改为 UIMenu 子菜单，不再调用 presenter.present(UIAlertController)；子菜单 UIAction 通过 select 写入对应规则并触发 PackageListManager.prefsNotification。测试断言 presenter 未收到弹窗、永久与版本选择分别写入规则且发送通知。 |
| A3 | passed | brief.md | A3：打开「屏蔽更新」子菜单后不选择任何选项直接关闭面板，不写入或修改任何屏蔽规则；菜单打开后若已有其他入口写入规则，后续选择不会覆盖既有规则。 | 未选择直接关闭不触发任何动作；select 增加 !isBlocked 防护，菜单打开后若已有规则则子菜单选择不会覆盖。testStaleSubmenuSelectionDoesNotOverwriteExistingRule 验证既有 maxVersion 规则不被覆盖。 |
| A4 | passed | brief.md | A4：已安装且未屏蔽、但没有比已安装版本更新的候选版本时，长按菜单点击「屏蔽更新」直接永久屏蔽，不显示子菜单或任何弹窗；已屏蔽时菜单入口为「取消屏蔽更新」，点击后直接取消屏蔽，不显示子菜单或弹窗。 | 无候选版本时 scopeActions 为空，actionItems 走普通动作并直接永久屏蔽；已屏蔽时 entry 为 unblock，菜单显示取消屏蔽更新并直接取消屏蔽，不展示子菜单或弹窗。testLongPressMenuBlockItemExecutesUnblockAndPermanentBlock、testNoNewerVersionBlocksPermanentlyWithoutRangeChoice 验证。 |
| A5 | passed | brief.md | A5：详情页分享按钮的底部操作表仍可正常展示，其中「屏蔽更新」的现有底部选择流程保持可用，不被本次长按菜单改造破坏。 | PackageViewController.shareMenu 未改动，仍通过 UpdateBlockAction.perform(.block) 与 choiceSheet 展示底部 UIAlertController；testDetailMenuHasSingleBlockEntryAndUnblockVariant 与 testCancelOrDuplicateEntryDoesNotWriteRule 覆盖分享菜单入口和范围选择表。 |

## 检查

| Agent 报告的检查 | 结果 | 执行与证据 | 验收项 | 执行原因 |
| --- | --- | --- | --- | --- |
| Sileo Backend Tests (iPhone 16 / iOS 18.6) | passed | xcodebuild -project Sileo.xcodeproj -scheme "Sileo (Test Handler)" -configuration Debug -sdk iphonesimulator -destination "platform=iOS Simulator,name=iPhone 16,OS=18.6" CODE_SIGNING_ALLOWED=NO test：82 tests, 0 failures；UpdateBlockActionTests 覆盖子菜单结构、范围写入与通知、过期菜单防覆盖、无候选/已屏蔽路径与详情页分享操作表。 | A1, A2, A3, A4, A5 | — |

### Builder 报告的证据

以下为 Builder 报告，不等同于 Runtime 检查凭据或独立验收结果。

- Sileo Backend Tests (iPhone 16 / iOS 18.6): passed — xcodebuild -project Sileo.xcodeproj -scheme "Sileo (Test Handler)" -destination "platform=iOS Simulator,name=iPhone 16,OS=18.6" test：82 tests, 0 failures；新增/更新 UpdateBlockActionTests 覆盖子菜单结构、范围写入与通知、过期菜单防覆盖、无候选/已屏蔽路径与详情页分享操作表。
- 已知限制: 未改动详情页分享按钮点击后底部操作表中的屏蔽更新流程（按已确认非目标）；长按菜单子面板由系统 UIContextMenu 呈现，测试验证 UIMenu 结构与行为，不含真机视觉截图。

## 阻塞项

_无。_

## 风险与跳过的工作

- 长按菜单子面板由系统 UIContextMenu 呈现，测试验证 UIMenu 结构与行为，未包含真机视觉截图。

## 之前的迭代

| 目标周期 | 迭代 | 尝试 | 结果 | 未解决项 | 摘要 | 完成时间 |
| ---: | ---: | ---: | --- | --- | --- | --- |
| 1 | 1 | 1 | pass | — | 长按菜单屏蔽更新已改为两选项 UIMenu 子菜单面板，不再弹底部操作表；无候选/已屏蔽快速路径和详情页分享底部操作表保持可用，82 项测试通过。 | 2026-12-15T15:13:58.089Z |



## 结论

长按菜单屏蔽更新已改为两选项 UIMenu 子菜单面板，不再弹底部操作表；无候选/已屏蔽快速路径和详情页分享底部操作表保持可用，82 项测试通过。
