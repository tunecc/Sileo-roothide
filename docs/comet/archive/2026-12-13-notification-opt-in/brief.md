# 目标

- 启动时不再请求系统通知权限，全新安装不会弹出“允许发送通知”。
- 在设置页新增“更新通知”开关，默认关闭；用户打开开关时才请求通知权限。
- 保留后台更新通知功能：已授权的用户仍会收到后台刷新发现的新更新提醒。

# 范围

## 现状调查

- `Sileo/AppDelegate.swift` 启动时调用 `UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])`，这是全新安装弹系统通知权限提示的来源。
- 系统通知只在 `backgroundRepoRefreshTask` 中发送：
  - 后台刷新发现 1–3 个新更新时，每个插件一条通知；
  - 超过 3 个时发送一条汇总通知；
  - 愿望单中的插件新出现时也会通知；
  - 通知会把角标设置为可用更新总数。
- 触发时机是 App 进入后台后注册 `BGAppRefreshTask`（最早 4 小时），由 iOS 决定实际执行时间。
- 设置页第 2 节的开关由 `SettingsSwitchTableViewCell` 管理，直接读写 `UserDefaults` 并发送同名通知。
- 现有设置行索引：第 2 节 0–10 为开关，11 为源管理，12 为已屏蔽更新，13 为描述长按设置（仅在系统翻译可用时显示）；新增开关放在第 13 行，翻译设置顺延到第 14 行，确保没有系统翻译的设备也能看到通知开关。

## 目录结构

### 修改

- `Sileo/AppDelegate.swift`：移除启动时的 `requestAuthorization`；用 `getNotificationSettings` 无提示地同步已有授权状态；后台刷新发送通知前检查 `UpdateNotifications`。
- `Sileo/UI/SettingsViewController/Root/SettingsViewController.swift`：第 2 节新增“更新通知”开关行；打开时请求权限，拒绝时回退开关并提示去系统设置。
- `Sileo/UI/SettingsViewController/Root/SettingsSwitchTableViewCell.swift`：为通知开关提供回调，允许控制器在授权失败时回退开关。
- `Sileo/Sileo/Base.lproj/Localizable.strings`、`Sileo/Sileo/zh-Hans.lproj/Localizable.strings`：新增开关和权限提示文案。
- `CHANGELOG.md`：在 `Unreleased` 记录启动不再请求通知权限、设置内手动开启。

### 明确不建

- 不新增独立设置页面；开关直接放在现有设置页。
- 不改变后台刷新周期、BGTask 标识或更新检查逻辑。
- 不改变通知内容、合并规则或角标含义。

# 非目标

- 不改变包安装、更新、源刷新流程。
- 不改变下载分析或后台 App 刷新提示的现有行为。
- 不为通知增加新的服务端或推送通道。

# 验收示例

- A1：全新安装启动后不弹出系统通知权限请求，`UpdateNotifications` 缺省为 false。
- A2：设置页存在“更新通知”开关，默认关闭；打开时弹出系统权限请求，允许后开关保持开启。
- A3：系统权限被拒绝时，开关回退为关闭，并提示用户去系统设置开启。
- A4：已授权通知的现有用户升级后开关保持开启，后台更新通知继续工作。
- A5：关闭开关后不再发送后台更新通知，并清除已送达通知和角标。
- A6：后台刷新和更新检查逻辑保持不变；关闭通知只影响通知发送。
- A7：`CHANGELOG.md` 的 `Unreleased` 用中英双语记录本次变化。

# 用户决定

- Q1：保留此前已经在系统里允许过通知的现有用户授权；升级后开关默认保持开启。全新安装、未授权或已拒绝的用户默认关闭。

# Open questions

（无）
