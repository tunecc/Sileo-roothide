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
- 完成时间: 2026-12-13T06:12:47.013Z
- 摘要: 全部 16 项验收通过：构建成功（BUILD SUCCEEDED），设置页开关的允许/拒绝/关闭路径与持久化有模拟器截图和 plist 证据；启动不再请求权限，后台更新通知受 UpdateNotifications 门控（缺省 false），原更新检查与通知规则保持不变；CHANGELOG 检查通过。

## 验收

| 编号 | 结果 | 来源 | 验收项 | 原因 |
| --- | --- | --- | --- | --- |
| A1 | passed | brief.md | A1：全新安装启动后不弹出系统通知权限请求，`UpdateNotifications` 缺省为 false。 | Fresh install (notification authorization notDetermined) launched with no system permission alert (notif-fresh1..7.png) and the update-notification toggle rendered OFF; no launch-time requestAuthorization exists in the source. |
| A2 | passed | brief.md | A2：设置页存在“更新通知”开关，默认关闭；打开时弹出系统权限请求，允许后开关保持开启。 | Settings row 13 '更新通知' exists with fallback false; enabling it triggers the system permission alert; after Allow the switch stays ON (notif-allow6.png) and the plist stores UpdateNotifications => 1. |
| A3 | passed | brief.md | A3：系统权限被拒绝时，开关回退为关闭，并提示用户去系统设置开启。 | With permission denied the switch fell back to OFF (notif-enable1.png) and the app presented the 通知已关闭 alert with Cancel / 打开设置 (opens the app's system settings). |
| A4 | passed | brief.md | A4：已授权通知的现有用户升级后开关保持开启，后台更新通知继续工作。 | A previously authorized user with stored pref true kept the switch ON after terminate+relaunch (desk_d2l.png, notif-relaunch1.png, plist 1); the launch sync leaves stored true untouched while the system status is authorized, so the background gate stays open. |
| A5 | passed | brief.md | A5：关闭开关后不再发送后台更新通知，并清除已送达通知和角标。 | Turning the switch OFF saved pref 0, the icon badge (previously 1) cleared (notif_off_home.png / notif_off_icon.png), Notification Center no longer listed the delivered notification (notif_nc_after3.png); handler calls removeAllPendingNotificationRequests and removeAllDeliveredNotifications. |
| A6 | passed | brief.md | A6：后台刷新和更新检查逻辑保持不变；关闭通知只影响通知发送。 | git diff shows the background refresh, repository update, availableUpdates diff and wishlist logic unchanged; only additions are the launch authorization sync and the opt-in guard before notification construction. |
| A7 | passed | brief.md | A7：`CHANGELOG.md` 的 `Unreleased` 用中英双语记录本次变化。 | CHANGELOG.md Unreleased contains the Chinese-first entry with <br> English describing manual opt-in; python3 -I Scripts/changelog.py --check exits 0. |
| A8 | passed | specs/update-notifications/spec.md | 全新安装无状态 - **WHEN** 全新安装启动应用且 `UpdateNotifications` 未设置 - **THEN** 不弹出系统通知权限请求 - **AND** `UpdateNotifications` 按 false 处理 - **AND** 设置页开关显示为关闭 | Fresh install showed no prompt and the switch OFF because the key is unset and the cell uses fallback false; the background gate also defaults to false via bool(forKey:fallback:). |
| A9 | passed | specs/update-notifications/spec.md | 已有授权用户 - **WHEN** 用户升级前已在系统中允许 Sileo 通知，且 `UpdateNotifications` 未设置 - **THEN** 启动时通过 `getNotificationSettings` 读取已有授权 - **AND** 将 `UpdateNotifications` 初始化为 true - **AND** 不弹出系统权限请求 - **AND** 后台更新通知继续工作 | applicationDidFinishLaunching reads getNotificationSettings; when UpdateNotifications is unset it is initialized to true for authorized/provisional/ephemeral users without requesting permission. Verified by source review (simulator cannot preset authorization with the key absent). |
| A10 | passed | specs/update-notifications/spec.md | 已有授权被系统撤销 - **WHEN** `UpdateNotifications` 为 true 但系统通知授权已变为 denied - **THEN** 将 `UpdateNotifications` 同步为 false - **AND** 不再发送通知 | Source review: stored true with a non-authorized status is synchronously written back to false at launch, and the background gate then blocks all notification requests. |
| A11 | passed | specs/update-notifications/spec.md | 打开开关并允许 - **WHEN** 用户在设置页打开“更新通知” - **THEN** 调用 `UNUserNotificationCenter.requestAuthorization` 请求 alert、badge、sound 权限 - **AND** 用户允许后 `UpdateNotifications` 保存为 true - **AND** 开关保持开启 | Settings toggle calls UNUserNotificationCenter.requestAuthorization(options: [.alert, .badge, .sound]); on grant it saves true and the switch remains ON (notif-allow6.png, plist 1). |
| A12 | passed | specs/update-notifications/spec.md | 打开开关但拒绝 - **WHEN** 用户打开“更新通知”并在系统弹窗中拒绝，或系统权限此前已被拒绝 - **THEN** `UpdateNotifications` 保持 false - **AND** 开关回退为关闭 - **AND** 提示用户可在系统设置中允许 Sileo 通知，并提供打开系统设置的入口 | On denial (or prior denial) the handler sets control.isOn = false, saves false and presents the settings alert with an Open Settings action; observed in notif-enable1.png with plist 0. |
| A13 | passed | specs/update-notifications/spec.md | 关闭开关 - **WHEN** 用户关闭“更新通知” - **THEN** `UpdateNotifications` 保存为 false - **AND** 不再发送后台更新通知 - **AND** 清除待发送和已送达的通知 - **AND** 清除应用角标 | OFF handler saves false, calls removeAllPendingNotificationRequests/removeAllDeliveredNotifications and sets applicationIconBadgeNumber = 0; runtime confirmed pref 0, badge cleared and no delivered notification in Notification Center. |
| A14 | passed | specs/update-notifications/spec.md | 关闭时不发送通知 - **WHEN** 后台刷新发现新更新但 `UpdateNotifications` 为 false - **THEN** 不创建任何通知请求 - **AND** 包列表和更新检查仍正常完成 | The guard sits after the update diff is computed and before any UNNotificationRequest; with pref false it returns completion() so no notification request is created while repository refresh and package list still complete. |
| A15 | passed | specs/update-notifications/spec.md | 开启时保持原有通知 - **WHEN** 后台刷新发现新更新且 `UpdateNotifications` 为 true - **THEN** 保持原有规则：1–3 个逐包通知，超过 3 个汇总通知，愿望单新包也通知 - **AND** 角标继续设置为可用更新总数 | Inside the opt-in gate the original rules are unchanged: >3 new updates → single org.coolstar.sileo.updates aggregate; otherwise one org.coolstar.sileo.update-<package> per package; wishlist new packages notified; content.badge = newUpdates.count. |
| A16 | passed | specs/update-notifications/spec.md | Unreleased 包含通知变化 - **WHEN** 读取 `CHANGELOG.md` 的 `Unreleased` 节 - **THEN** 中文在前、`<br>` 后接英文地记录“启动时不再请求通知权限，改为设置内手动开启” - **AND** 不把构建或内部重构写成用户更新 | Unreleased entry reads '启动时不再请求通知权限，改为在设置页的「更新通知」开关中手动开启；已允许通知的用户保持开启。' followed by <br> English; no build/internal refactor entries. |

## 检查

| Agent 报告的检查 | 结果 | 执行与证据 |
| --- | --- | --- |
| xcodebuild-simulator | passed | xcodebuild -project Sileo.xcodeproj -scheme Sileo -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/sileo-dd-privacy CODE_SIGNING_ALLOWED=NO build: exit 0, '** BUILD SUCCEEDED **' (log /tmp/sileo-notif-build-final.log). |
| launch-path-review | passed | Sileo/AppDelegate.swift: applicationDidFinishLaunching runs getNotificationSettings; no requestAuthorization remains outside the Settings toggle (grep shows the only call is SettingsViewController.swift:227). Unset key → initialized from authorized/provisional/ephemeral; stored true with non-authorized status → written back to false. |
| background-gate-review | passed | git diff of AppDelegate is 2 hunks: the launch authorization sync and a guard in backgroundRepoRefreshTask placed after availableUpdates diffing and before notification construction; repository refresh, update list and wishlist loops and badge rules are byte-identical to before. Guard uses fallback false and calls completion(). |
| settings-toggle-review | passed | SettingsViewController row 13 uses SettingsSwitchTableViewCell with defaultKey UpdateNotifications, fallback false, sync() reads UserDefaults. ON → requestAuthorization([.alert,.badge,.sound]); granted → save true; denied → control.isOn = false, save false, presentNotificationSettingsAlert (Cancel / Open Settings → UIApplication.openSettingsURLString). OFF → save false, removeAllPendingNotificationRequests, removeAllDeliveredNotifications, badge 0. Localization keys present in Base and zh-Hans. |
| simulator-runtime-evidence | passed | Reviewed the recorded simulator screenshots on the notification build: fresh install no permission alert and toggle OFF (/tmp/notif-fresh1.png … notif-fresh7.png); allow keeps switch ON and plist 1 (/tmp/notif-allow6.png); deny falls back OFF with the settings alert (/tmp/notif-enable1.png); relaunch keeps it ON (/tmp/desk_d2l.png, /tmp/notif-relaunch1.png); after push with badge 1 (/tmp/desk_home_badge2.png) switching OFF saved plist 0, cleared the icon badge (/tmp/notif_off_home.png, /tmp/notif_off_icon.png) and Notification Center showed no delivered notification (/tmp/notif_nc_after3.png). |
| changelog-check | passed | python3 -I Scripts/changelog.py --check: exit 0, no output; Unreleased has the Chinese-first 通知 entry with <br> English. |

### Builder 报告的证据

以下为 Builder 报告，不等同于 Runtime 检查凭据或独立验收结果。

- xcodebuild-simulator: passed — xcodebuild -project Sileo.xcodeproj -scheme Sileo -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/sileo-dd-privacy CODE_SIGNING_ALLOWED=NO build: exit 0, '** BUILD SUCCEEDED **', log /tmp/sileo-notif-build-final.log.
- fresh-install-no-prompt: passed — Uninstalled and reinstalled the freshly built com.amywhile.sileo on the iPhone 16 Pro simulator (iOS 18.6, UDID C94A6B5A-54CF-4E6B-8EDC-455D3312F7F7, app-data container DE488C3F-...) so notification authorization was notDetermined, then launched: no system notification permission alert appeared (/tmp/notif-fresh1.png … /tmp/notif-fresh7.png); the Settings toggle 更新通知 rendered OFF and the stored key was unset/absent.
- toggle-on-requests-and-saves: passed — In Settings, turning 更新通知 ON presented the system notification permission alert; tapping 允许 kept the switch ON (/tmp/notif-allow6.png) and plutil -p of the app container plist showed "UpdateNotifications" => 1. The handler calls requestAuthorization([.alert, .badge, .sound]) and saves true only on grant.
- toggle-denied-falls-back: passed — With notification permission denied, turning the switch ON fell back to OFF and the app showed the 通知已关闭 alert with Cancel / 打开设置 (opens UIApplication.openSettingsURLString); /tmp/notif-enable1.png shows the switch OFF after denial; plist stayed 0. Request handler sets control.isOn = false, saves false and presents the settings alert.
- relaunch-persistence: passed — After enabling and allowing (system authorized, pref true), terminated and relaunched the app: the Settings modal still showed 更新通知 ON (/tmp/desk_d2l.png, /tmp/notif-relaunch1.png) and plist remained "UpdateNotifications" => 1, keeping the background notification gate open for previously authorized users.
- toggle-off-clears-badge-and-delivered: passed — Delivered a test notification with xcrun simctl push (payload /tmp/sileo-push.json, badge 1); the home screen showed the Sileo icon badge 1 (/tmp/desk_home_badge2.png). Switched 更新通知 OFF in Settings: app kept running, plist saved "UpdateNotifications" => 0, the icon badge cleared (/tmp/notif_off_home.png, cropped /tmp/notif_off_icon.png), and the Notification Center opened by a top-edge swipe no longer listed the delivered 'Sileo Test' notification (/tmp/notif_nc_after3.png). The OFF handler calls removeAllPendingNotificationRequests, removeAllDeliveredNotifications and sets applicationIconBadgeNumber = 0.
- background-gate-code-review: passed — git diff Sileo/AppDelegate.swift: repository refresh, available-updates diffing and wishlist loops are unchanged; the only change in backgroundRepoRefreshTask is 'guard UserDefaults.standard.bool(forKey: "UpdateNotifications", fallback: false) else { return completion() }' placed after the update diff is computed and before any UNNotificationRequest. With the pref false no notification request is created while repository update and package list still complete. With the pref true the original rules are unchanged: more than 3 new updates → one aggregate notification 'org.coolstar.sileo.updates'; otherwise one notification 'org.coolstar.sileo.update-<package>' per package; wishlist new packages still notified; content.badge = newUpdates.count.
- launch-authorization-sync-code-review: passed — git diff Sileo/AppDelegate.swift replaces the launch-time requestAuthorization with getNotificationSettings: when UpdateNotifications is unset it is initialized to (authorized || provisional || ephemeral), so an already-authorized user upgrades with the switch ON and no prompt; when it is stored true but the system status is not authorized it is written back to false so no further notifications are sent. Simulator cannot toggle system notification authorization after install, so these two upgrade/revocation paths are confirmed by this code review only.
- changelog-check: passed — python3 -I Scripts/changelog.py --check: exit 0, no output. CHANGELOG.md Unreleased contains the Chinese-first line with <br> English: '启动时不再请求通知权限，改为在设置页的「更新通知」开关中手动开启；已允许通知的用户保持开启。' followed by 'Notification permission is no longer requested on launch; enable update notifications with the Update Notifications switch in Settings. Users who already allowed notifications stay enabled.' No build or internal refactor entries.
- 已知限制: 模拟器无法修改系统通知授权（simctl privacy 不提供 notifications 服务），A9/A10 的「升级时已有授权」和「系统已撤销授权」路径通过代码审查确认，未做运行时模拟。
- 已知限制: A5/A13 的已送达通知清除依据关闭开关后 Notification Center 为空（未列出 Sileo 通知），并结合 removeAllDeliveredNotifications 代码路径；未逐条断言通知对象已被删除。

## 阻塞项

- **user**: Verification passed; user acceptance is required before Archive. — next: `await-user`

## 风险与跳过的工作

- 模拟器无法在保留授权的情况下清空该偏好，A9/A10 的升级与撤销路径依据代码审查而非运行时模拟。
- A9 的初始化在启动后异步完成；若升级用户在同一时刻立即打开设置页，开关可能先显示关闭，重新进入即可看到正确状态，属于低概率显示时序问题。

## 之前的迭代

| 目标周期 | 迭代 | 尝试 | 结果 | 未解决项 | 摘要 | 完成时间 |
| ---: | ---: | ---: | --- | --- | --- | --- |
| 1 | 1 | 1 | pass | — | 全部 16 项验收通过：构建成功（BUILD SUCCEEDED），设置页开关的允许/拒绝/关闭路径与持久化有模拟器截图和 plist 证据；启动不再请求权限，后台更新通知受 UpdateNotifications 门控（缺省 false），原更新检查与通知规则保持不变；CHANGELOG 检查通过。 | 2026-12-13T06:12:47.013Z |



## 结论

全部 16 项验收通过：构建成功（BUILD SUCCEEDED），设置页开关的允许/拒绝/关闭路径与持久化有模拟器截图和 plist 证据；启动不再请求权限，后台更新通知受 UpdateNotifications 门控（缺省 false），原更新检查与通知规则保持不变；CHANGELOG 检查通过。
