# 目标

修复两个近期回归：

1. 更新列表（以及复用同一长按菜单的已安装/搜索列表、News、精选包卡片/横幅）长按插件点击「屏蔽更新」时，存在可用新版本应弹出范围选择（「永久屏蔽」「屏蔽此版本（候选版本）」「取消」），不再菜单关闭后毫无反应；没有可用新版本时直接永久屏蔽；已屏蔽时只显示「取消屏蔽更新」。
2. 设置页「长按描述翻译」行点击后进入提供方选择页（外部插件 / Sileo 整页翻译），选择后持久化并同步勾选与设置页副标题；不再因行号错位无响应，且「更新通知」开关行不会触发该跳转。

# 范围

## 现状调查

- 长按屏蔽更新根因：`PackageViewController.actions()` 使用仅作为 context menu 预览的 `PackageViewController` 的 `downloadButton.actionItems()` 构建动作；`actionItems` 的屏蔽动作回调通过 `self.viewControllerForPresentation?.present(sheet, ...)` 展示范围选择，而该 `viewControllerForPresentation` 指向不在窗口层级中的预览控制器，`present` 静默失败，表现为菜单直接关闭、不弹选项。`PackageListViewController`、`NewsViewController`、`FeaturedPackageView`、`FeaturedBannerView` 均走该路径；`PackageListViewController` 的「下载安装包」动作已采用显式 `presenter: self` 模式。
- 长按翻译设置根因：`SettingsViewController` 第 2 节在 `cellForRowAt` 中把「更新通知」开关放在 row 13、把「长按描述翻译」放在 row 14，但 `didSelectRowAt` 仍判断 `indexPath.row == 13` 才推入 `DetailLongPressSettingsController`，导致点击 row 14 无任何反应。

## 目录结构

### 修改

- `Sileo/UI/NativePackageViewController/NativePackageViewController.swift`：`PackageActions` 菜单构建接受实际宿主 presenter 与可选锚点视图。
- `Sileo/UI/PackageViewController/PackageViewController.swift`：`actions` 将宿主 presenter/锚点传给菜单动作，避免使用预览控制器展示弹窗。
- `Sileo/UI/PackageViewController/PackageButton/PackageQueueButton.swift`：`actionItems` 的屏蔽动作使用显式 presenter 与锚点展示范围选择 sheet；详情页未传显式 presenter 时保持原有 `viewControllerForPresentation` 行为。
- `Sileo/UI/PackageListViewController/PackageListViewController.swift`：长按菜单传入列表控制器及对应 cell 作为 presenter/锚点。
- `Sileo/UI/NewsViewController/NewsViewController.swift`：列表长按菜单传入宿主控制器与锚点。
- `Sileo/UI/FeaturedViewController/FeaturedView/FeaturedPackageView/FeaturedPackageView.swift`：精选包卡片长按菜单传入宿主控制器与自身锚点。
- `Sileo/UI/FeaturedViewController/FeaturedView/FeaturedBannersView/FeaturedBannerView/FeaturedBannerView.swift`：精选横幅长按菜单传入宿主控制器与横幅锚点。
- `Sileo/UI/SettingsViewController/Root/SettingsViewController.swift`：修正「长按描述翻译」行的 `didSelectRowAt` 索引为 row 14，使点击进入提供方选择页；row 13 保持为通知开关。
- `Sileo Backend Tests/`：补充覆盖屏蔽菜单动作 presenter 传递与设置页行路由的自动化测试（沿用现有测试工程可运行的检查）。
- `CHANGELOG.md`：在 `Unreleased` 按仓库规则用中英双语记录本次修复。

### 不新建

- 不新增屏蔽规则存储类型、持久化文件、设置页面或新的菜单入口。
- 不新增长按翻译的提供方类型或翻译流程。

# 非目标

- 不改变 `UpdateBlockManager` 的规则存储、过滤、角标计数、`Upgrade All` 排除规则、手动安装指定版本以及「已屏蔽更新」设置页的管理行为。
- 不改变详情页操作菜单与详情页按钮长按菜单中已经工作的屏蔽交互与文案。
- 不改变「长按描述翻译」的翻译实现、语言菜单、翻译缓存或外部插件处理方式；只修复设置入口跳转与选择保存链路。
- 不改变「更新通知」开关的权限请求、通知发送和清除行为。

# 关键决定

- 两个问题均已通过源码定位到明确根因，预期行为沿用现有已确认规格与文档描述，不涉及会改变用户可见结果的新决定，无新增用户问题。

# 开放问题

无未决问题。

# 验收示例

- A1：更新列表中长按有可用更新的已安装插件，点击「屏蔽更新」后从列表宿主控制器弹出范围选择，包含「永久屏蔽」「屏蔽此版本（候选版本）」「取消」。
- A2：在范围选择中选择「屏蔽此版本（候选版本）」仅写入屏蔽至该版本的规则并刷新更新列表；选择「永久屏蔽」写入永久规则；选择「取消」不写入规则。
- A3：没有可用新版本时点击「屏蔽更新」直接写入永久屏蔽规则，不弹范围选择；已屏蔽时菜单只显示「取消屏蔽更新」，点击后解除并恢复更新列表显示。
- A4：已安装列表、搜索列表、News 以及精选包卡片/横幅的长按菜单中，「屏蔽更新」同样能从可见宿主控制器展示范围选择或按规则直接屏蔽，不静默失败；iPad 上 action sheet 有有效锚点。
- A5：设置页点击「长按描述翻译」行进入提供方选择页；选择「Sileo 整页翻译」或「外部插件」后勾选状态、设置页副标题同步更新并持久化，重新进入设置页仍保持。
- A6：点击设置页「更新通知」开关行不会跳转到长按翻译选择页，开关行为不变。
- A7：补充的自动化测试通过并记录结果；`CHANGELOG.md` 的 `Unreleased` 用中英双语记录本次修复。
