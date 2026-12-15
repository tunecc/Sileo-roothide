# 目标

把长按菜单里的「屏蔽更新」范围选择从底部系统操作表（`UIAlertController` action sheet）改为与长按菜单一致的面板式交互：点击「屏蔽更新」后，原长按面板淡出，出现只包含「永久屏蔽」和「屏蔽此版本（候选版本）」两个选项的新面板，不再弹出底部系统弹窗；选中后写入对应的屏蔽规则，未选择直接关闭时不改动规则。

# 范围

## 目录结构

- 修改 `Sileo/Backend/Update Block Manager/UpdateBlockAction.swift`
  - 为长按菜单提供生成两个范围选项（永久屏蔽、屏蔽此版本）及子菜单的接口；保留现有底部操作表逻辑供详情页分享按钮的底部菜单使用。
  - 明确区分有候选版本与无候选版本的行为，并维持已屏蔽时的“取消屏蔽更新”入口和规则防误写保护。
- 修改 `Sileo/Contrib/CSActionItem.swift`
  - 扩展菜单项模型，使长按菜单项可以携带子菜单（`UIMenu`）或转换为 `UIMenuElement`，同时保留旧的 `previewAction()` 兼容路径。
- 修改 `Sileo/UI/PackageViewController/PackageButton/PackageQueueButton.swift`
  - `actionItems(...)` 在有候选版本且未屏蔽时，把「屏蔽更新」构造成带两个子选项的 `UIMenu`；无候选版本时保持直接永久屏蔽，已屏蔽时保持直接取消屏蔽。
  - `detailActions(...)`（详情页按钮长按菜单）使用同一套子菜单构造，不再通过 presenter 弹出底部范围选择弹窗。
- 修改 `Sileo/UI/NativePackageViewController/NativePackageViewController.swift`
  - 调整 `PackageActions` 协议，使长按菜单动作可以返回 `UIMenuElement`（包含子菜单 `UIMenu` 与普通 `UIAction`）。
- 修改 `Sileo/UI/PackageViewController/PackageViewController.swift`
  - `actions(presenter:anchor:)` 返回 `[UIMenuElement]`；详情页分享按钮的 `shareMenu` 底部操作表行为保持不变。
- 修改 `Sileo/UI/PackageListViewController/PackageListViewController.swift`
- 修改 `Sileo/UI/NewsViewController/NewsViewController.swift`
- 修改 `Sileo/UI/FeaturedViewController/FeaturedView/FeaturedPackageView/FeaturedPackageView.swift`
- 修改 `Sileo/UI/FeaturedViewController/FeaturedView/FeaturedBannersView/FeaturedBannerView/FeaturedBannerView.swift`
  - 以上长按菜单宿主适配新的 `UIMenuElement` 返回类型，搜索、已安装、更新、News、精选包和精选横幅的长按菜单都使用同一套子菜单构造。
- 修改 `Sileo Backend Tests/UpdateBlockActionTests.swift`
  - 覆盖长按菜单子菜单结构、两个选项的标题与选择后写入规则、无候选版本直接永久屏蔽、已屏蔽直接取消屏蔽、无效/过期菜单不覆盖规则，以及不再调用 presenter 展示 `UIAlertController` 的断言。

# 非目标

- 不改动详情页分享按钮点击后出现的底部操作表（`shareMenu`），也不把该底部操作表整体改成菜单面板；其中的「屏蔽更新」仍沿用现有底部范围选择弹窗，以免扩大交互改动范围。
- 不改动屏蔽规则的数据模型、存储格式、已屏蔽更新管理页面或其他设置项。
- 不改动长按菜单中的其他操作（安装、卸载、下载安装包、复制标识、查看包信息、翻译等）。
- 不调整版本号、更新日志或发布流程。

# 关键决定

1. **使用系统上下文菜单子菜单实现面板切换**：长按菜单本身是 `UIContextMenu` + `UIMenu`，将「屏蔽更新」设为包含两个子项的 `UIMenu` 后，系统会在点击时让原面板淡出并显示子菜单面板，与用户描述的“前一个面板淡淡的隐掉，然后出现来”一致，无需自绘弹窗。
2. **子菜单只保留两个选项**：有可用新版本时，子菜单仅包含「永久屏蔽」和「屏蔽此版本（<候选版本>）」，不添加“取消”行；点击面板外部关闭即取消，不写入规则。
3. **无候选版本与已屏蔽保持快速路径**：没有可用的新版本时点击「屏蔽更新」直接永久屏蔽；已屏蔽时菜单项仍为「取消屏蔽更新」并直接取消屏蔽，不出现子菜单。
4. **统一入口统一实现**：列表长按菜单和详情页按钮长按菜单都通过 `UpdateBlockAction` 生成相同的子菜单内容，保持标题、图标风格和规则写入一致。
5. **保留详情页分享按钮的底部操作表**：用户反馈聚焦长按菜单的面板交互；`shareMenu` 属于点击分享按钮后的底部操作表，不在本次长按改造范围内。

# 验收示例

- A1：任意包条目长按菜单（搜索、已安装、更新、News、精选包/横幅）或详情页操作按钮长按菜单中，已安装且未屏蔽的包存在更新的候选版本时，顶层菜单只显示一个「屏蔽更新」入口，该入口是可展开的子菜单，子菜单中恰好包含「永久屏蔽」和「屏蔽此版本（候选版本）」两个选项，不包含「取消」行，也不在顶层直接显示这两个选项。
- A2：点击长按菜单中的「屏蔽更新」时，不呈现任何底部 `UIAlertController` 操作表，而是通过菜单子面板展示上述两个选项；选择「永久屏蔽」写入永久规则，选择「屏蔽此版本（候选版本）」写入最大版本规则，并按现有逻辑发送更新列表刷新通知。
- A3：打开「屏蔽更新」子菜单后不选择任何选项直接关闭面板，不写入或修改任何屏蔽规则；菜单打开后若已有其他入口写入规则，后续选择不会覆盖既有规则。
- A4：已安装且未屏蔽、但没有比已安装版本更新的候选版本时，长按菜单点击「屏蔽更新」直接永久屏蔽，不显示子菜单或任何弹窗；已屏蔽时菜单入口为「取消屏蔽更新」，点击后直接取消屏蔽，不显示子菜单或弹窗。
- A5：详情页分享按钮的底部操作表仍可正常展示，其中「屏蔽更新」的现有底部选择流程保持可用，不被本次长按菜单改造破坏。
