# update-notifications

## Purpose

把系统通知权限从启动时自动请求改为设置页手动开启，默认关闭；保留已授权用户的后台更新通知，并在关闭时停止发送通知。

## Requirements

### Requirement: 启动时不请求通知权限

应用启动不得调用会触发系统权限弹窗的通知授权请求。`UpdateNotifications` 未设置时按 false 处理。

#### Scenario: 全新安装无状态

- **WHEN** 全新安装启动应用且 `UpdateNotifications` 未设置
- **THEN** 不弹出系统通知权限请求
- **AND** `UpdateNotifications` 按 false 处理
- **AND** 设置页开关显示为关闭

#### Scenario: 已有授权用户

- **WHEN** 用户升级前已在系统中允许 Sileo 通知，且 `UpdateNotifications` 未设置
- **THEN** 启动时通过 `getNotificationSettings` 读取已有授权
- **AND** 将 `UpdateNotifications` 初始化为 true
- **AND** 不弹出系统权限请求
- **AND** 后台更新通知继续工作

#### Scenario: 已有授权被系统撤销

- **WHEN** `UpdateNotifications` 为 true 但系统通知授权已变为 denied
- **THEN** 将 `UpdateNotifications` 同步为 false
- **AND** 不再发送通知

### Requirement: 设置页提供更新通知开关

设置页第 2 节必须提供“更新通知”开关，打开时才请求系统通知权限。

#### Scenario: 打开开关并允许

- **WHEN** 用户在设置页打开“更新通知”
- **THEN** 调用 `UNUserNotificationCenter.requestAuthorization` 请求 alert、badge、sound 权限
- **AND** 用户允许后 `UpdateNotifications` 保存为 true
- **AND** 开关保持开启

#### Scenario: 打开开关但拒绝

- **WHEN** 用户打开“更新通知”并在系统弹窗中拒绝，或系统权限此前已被拒绝
- **THEN** `UpdateNotifications` 保持 false
- **AND** 开关回退为关闭
- **AND** 提示用户可在系统设置中允许 Sileo 通知，并提供打开系统设置的入口

#### Scenario: 关闭开关

- **WHEN** 用户关闭“更新通知”
- **THEN** `UpdateNotifications` 保存为 false
- **AND** 不再发送后台更新通知
- **AND** 清除待发送和已送达的通知
- **AND** 清除应用角标

### Requirement: 后台通知受开关控制

后台刷新可以继续更新源和检查更新，但只有 `UpdateNotifications` 为 true 时才创建系统通知。

#### Scenario: 关闭时不发送通知

- **WHEN** 后台刷新发现新更新但 `UpdateNotifications` 为 false
- **THEN** 不创建任何通知请求
- **AND** 包列表和更新检查仍正常完成

#### Scenario: 开启时保持原有通知

- **WHEN** 后台刷新发现新更新且 `UpdateNotifications` 为 true
- **THEN** 保持原有规则：1–3 个逐包通知，超过 3 个汇总通知，愿望单新包也通知
- **AND** 角标继续设置为可用更新总数

### Requirement: 更新日志记录用户可见变化

本次变化必须记录在 `CHANGELOG.md` 的 `Unreleased` 节，使用现有中英双语格式。

#### Scenario: Unreleased 包含通知变化

- **WHEN** 读取 `CHANGELOG.md` 的 `Unreleased` 节
- **THEN** 中文在前、`<br>` 后接英文地记录“启动时不再请求通知权限，改为设置内手动开启”
- **AND** 不把构建或内部重构写成用户更新
