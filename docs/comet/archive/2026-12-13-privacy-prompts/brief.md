# 目标

- 下载分析（Canister ingest）改为默认拒绝：新安装或首次启动时不再自动上传下载数据，只有用户明确接受后才上传。
- 移除启动后弹出的“后台 App 刷新”提示，保留后台刷新与更新通知功能本身。

# 范围

## 现状调查

### 分析数据上传位置

- 上传接口：`POST https://api.canister.me/v2/jailbreak/download/ingest`，HTTPS JSON。
- 上传字段：`package_id`、`package_version`、`package_author`、`package_maintainer`、`repository_uri`。
- 请求头 additionally 包含：Sileo 版本、jailbreak/bootstrap 类型、iOS 版本、架构、位数、设备型号（`UIDevice.current.headers`）。
- 调用点：
  - `Sileo/Backend/Download Manager/DownloadManager.swift` 的 `add(package:queue:...)`，当前**未检查**同意开关。
  - `Sileo/UI/PackageViewController/PackageViewController.swift` 的 `viewDidLoad`，当前**未检查**同意开关。
  - `Sileo/UI/DownloadsViewController/DownloadsTableViewController.swift` 的 `transferToAction()`，检查了 `CanisterIngest`。
  - `Sileo/Backend/Canister Resolver/CanisterResolver.swift` 的 `ingest(packages:)` 本身没有同意检查。

### 分析弹窗触发

- `Sileo/UI/FeaturedViewController/FeaturedViewController.swift` 请求 `https://api.canister.me/v2/`，读取 `privacy_policy` 与 `privacy_updated`。
- 当 `CanisterIngest` 未设置，或远端 `privacy_updated` 与本地 `CanisterUpdateDate` 不同，就展示 `PrivacyViewController`。
- 弹窗按钮：Privacy Policy / Deny / Accept；Deny 写入 `CanisterIngest=false`，Accept 写入 `true`。
- 设置页 About 第 4 行也会打开同一个 `PrivacyViewController`，默认隐私链接为 `https://canister.me/privacy`。

### 后台刷新提示触发

- `Sileo/AppDelegate.swift` 启动 3 秒后，如果 `updatesPrompt` 为 false 且系统 `backgroundRefreshStatus == .denied`，弹出 `Background_App_Refresh` 提示。
- 后台任务本身使用 `BGTaskScheduler` 标识 `sileo.backgroundrefresh`，并保留 `setMinimumBackgroundFetchInterval` 的旧系统分支。

## 目录结构

### 修改

- `Sileo/UI/FeaturedViewController/FeaturedViewController.swift`：移除自动弹出分析同意页的逻辑（或按最终决定调整）。
- `Sileo/Backend/Canister Resolver/CanisterResolver.swift`：在 `ingest` 入口增加同意检查，拒绝时直接返回。
- `Sileo/Backend/Download Manager/DownloadManager.swift`：确认下载入队路径受同意开关控制。
- `Sileo/UI/PackageViewController/PackageViewController.swift`：确认包详情加载路径受同意开关控制。
- `Sileo/AppDelegate.swift`：移除后台 App 刷新提示弹窗。
- `CHANGELOG.md`：在 `Unreleased` 记录默认拒绝分析与移除后台刷新提示。

### 明确不建

- 不新增独立设置页面；继续复用现有 `PrivacyViewController` 作为设置中的手动入口。
- 不修改 Canister 搜索/包解析功能，只处理下载分析上传与提示。

# 非目标

- 不改变分析数据的上传接口、字段或服务端。
- 不改变后台刷新的调度周期、通知逻辑或 BGTask 标识。
- 不改变搜索页从 Canister 获取临时包信息的行为。

# 验收示例

- A1：全新安装、`CanisterIngest` 未设置时，启动后不自动弹出下载分析同意页，且不向 `api.canister.me` 的 ingest 接口发送下载数据。
- A2：用户拒绝后，即使包详情页、下载入队或批量安装流程调用 ingest，也不会发出上传请求。
- A3：用户在设置页的 Download Analytics 入口明确接受后，ingest 恢复上传。
- A4：系统后台 App 刷新被关闭时，启动后不再出现 `Background_App_Refresh` 提示；后台刷新任务注册与调度保持不变。
- A5：`CHANGELOG.md` 的 `Unreleased` 用中英双语记录上述两项用户可见变化。

# 用户决定

- Q1：移除下载分析的自动弹窗，默认拒绝；保留设置页 About 中的 Download Analytics 手动入口，供用户明确接受。
- Q2：保留此前已经明确接受过分析上传的现有用户选择；只把未选择、已拒绝和全新安装的默认行为改为拒绝。

# Open questions

（无）
