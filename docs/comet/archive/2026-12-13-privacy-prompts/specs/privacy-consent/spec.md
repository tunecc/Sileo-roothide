# privacy-consent

## Purpose

让下载分析（Canister ingest）默认关闭，只有用户明确接受后才上传；移除启动时自动出现的同意弹窗和后台 App 刷新提示，同时保留设置页的手动入口与后台刷新功能。

## Requirements

### Requirement: 下载分析默认拒绝

全新安装或从未选择过的用户，其下载分析同意状态必须视为拒绝。应用不得自动展示分析同意页，也不得向 `https://api.canister.me/v2/jailbreak/download/ingest` 发送下载分析数据。

#### Scenario: 全新安装不弹窗也不上传

- **WHEN** 应用首次启动且 `CanisterIngest` 未设置
- **THEN** 不自动展示 `PrivacyViewController`
- **AND** 不向 Canister ingest 接口发送任何下载分析请求
- **AND** 用户可以在设置页 About 的 Download Analytics 入口手动选择接受或拒绝

#### Scenario: 保留已有明确同意

- **WHEN** 升级前用户已经明确接受过下载分析（`CanisterIngest = true`）
- **THEN** 升级后继续按已接受状态上传
- **AND** 不因本次改动自动重置该选择

#### Scenario: 已拒绝保持拒绝

- **WHEN** 用户曾明确拒绝或从未选择过下载分析
- **THEN** 不发送下载分析请求
- **AND** 不得因为打开包详情、加入下载队列或批量安装而绕过该状态

### Requirement: 统一的上传同意门禁

所有下载分析上传必须经过同一个同意检查。未接受时，`CanisterResolver.ingest(packages:)` 必须直接返回，不创建网络请求。

#### Scenario: 包详情页不上传

- **WHEN** 未接受下载分析的用户打开包详情页
- **THEN** `PackageViewController` 触发的 ingest 调用不产生网络请求

#### Scenario: 下载入队不上传

- **WHEN** 未接受下载分析的用户把包加入安装或升级队列
- **THEN** `DownloadManager.add` 触发的 ingest 调用不产生网络请求

#### Scenario: 批量安装不上传

- **WHEN** 未接受下载分析的用户执行批量安装或升级
- **THEN** 下载页的 ingest 调用不产生网络请求

#### Scenario: 接受后恢复上传

- **WHEN** 用户在设置页的 Download Analytics 入口点击 Accept
- **THEN** `CanisterIngest` 保存为 true
- **AND** 后续符合条件的下载分析调用可以正常上传

#### Scenario: 拒绝后停止上传

- **WHEN** 用户在设置页的 Download Analytics 入口点击 Deny
- **THEN** `CanisterIngest` 保存为 false
- **AND** 后续下载分析调用不产生网络请求

### Requirement: 设置页保留手动入口

设置页 About 中的 Download Analytics 行必须继续打开现有的 `PrivacyViewController`，并保留 Privacy Policy、Deny、Accept 三个操作。

#### Scenario: 从设置页管理分析同意

- **WHEN** 用户进入设置页 About 并点击 Download Analytics
- **THEN** 打开隐私说明页
- **AND** Accept 与 Deny 分别更新 `CanisterIngest`
- **AND** 关闭页面后设置立即生效

### Requirement: 移除后台 App 刷新提示

应用启动后不得再因系统后台 App 刷新被关闭而弹出提示。后台刷新任务的注册、调度和更新通知逻辑保持不变。

#### Scenario: 后台刷新关闭时无提示

- **WHEN** 应用启动且 `UIApplication.shared.backgroundRefreshStatus == .denied`
- **THEN** 不展示 `Background_App_Refresh` 提示
- **AND** 不写入或依赖 `updatesPrompt` 来抑制该提示

#### Scenario: 后台刷新功能保持

- **WHEN** 应用启动并注册 `sileo.backgroundrefresh` 后台任务
- **THEN** BGTask 注册、调度和更新通知逻辑与改动前一致

### Requirement: 更新日志记录用户可见变化

本次用户可见变化必须记录在 `CHANGELOG.md` 的 `Unreleased` 节，使用现有的中英双语格式。

#### Scenario: Unreleased 包含两项变化

- **WHEN** 读取 `CHANGELOG.md` 的 `Unreleased` 节
- **THEN** 中文在前、`<br>` 后接英文地记录“下载分析默认关闭且不再自动弹窗”
- **AND** 同样记录“移除后台 App 刷新提示”
- **AND** 不把构建或内部重构写成用户更新
