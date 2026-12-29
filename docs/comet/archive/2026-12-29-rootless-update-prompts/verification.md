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
- 完成时间: 2026-12-29T11:38:46.505Z
- 摘要: All nine acceptance items pass. The implementation adds convertible rootless packages to RootHide update candidates using the confirmed newest-version-first rule with native roothide tie preference, keeps update blocking consistent, routes Upgrade All conversions through preparation, updates both language READMEs and CHANGELOG, passes 144 backend tests, and was built, installed and functionally verified on the RootHide test iPhone.

## 验收

| 编号 | 结果 | 来源 | 验收项 | 原因 |
| --- | --- | --- | --- | --- |
| A1 | passed | brief.md | A1：RootHide 上，源里只有更高版本且可转换的 rootless 包时，该包出现在可更新列表和角标中；点击更新后进入转换队列并成功升级为 roothide 包。 | Device functional test on the final RootHide build showed the rootless-only 2.0 candidate in the Updates section; Upgrade entered 'Waiting for conversion' / 'Package preparation', conversion completed, and dpkg confirmed 2.0 iphoneos-arm64e with the updated marker file and the rootless deb served by the repo. UI badge/update counts consume the same availableUpdates() result (PackageListViewController.swift:294/384, AppDelegate.swift:170). |
| A2 | passed | brief.md | A2：源里同时有同版本的 roothide 与 rootless 包时，选择原生 roothide 提示更新，不触发转换。 | PackageListManager.updateCandidate prefers the native candidate when a native roothide 2.0 and convertible rootless 2.0 have equal versions; RootlessUpdateCandidateTests.testNativeRootHideWinsWhenVersionsMatch passes, and no conversion is scheduled for a native candidate. |
| A3 | passed | brief.md | A3：源里同时有较旧 roothide 与较新 rootless 包时，选择版本更高的 rootless 作为候选更新。 | PackageListManager.updateCandidate selects the convertible rootless candidate only when its version is strictly greater than the native candidate; tests testNewerRootlessBeatsOlderRootHide and testRepositoryCandidateUsesAllArchitecturesInsteadOfPreferredOnly pass. |
| A4 | passed | brief.md | A4：可转换 rootless 更新的「屏蔽更新」候选与更新列表一致，屏蔽此版本后该更新从列表、角标和「全部更新」中消失；解除屏蔽后恢复。 | UpdateBlockAction.candidate now delegates to newestUpdateCandidate and accepts native or convertible candidates; UpdateBlockManager filtering in availableUpdates uses the same candidate version. UpdateBlockActionTests testCandidatePackageAcceptsConvertibleRootlessUpdate and testDynamicConvertedInstalledVersionHidesSameRootlessCandidate pass. |
| A5 | passed | brief.md | A5：「全部更新」包含可转换的 rootless 更新，确认后与原生更新一起进入队列，其中 rootless 更新走转换准备并最终安装，不出现 `No RootHide Package(s)` 提示或跳过。 | PackageListManager.upgradeAll splits convertible candidates into conversions without setting the incompatible No RootHide Package(s) path, and DownloadManager.upgradeAll enqueues them into preparationJobs (compatibility default) while native packages remain upgrades; testUpgradeAllRoutesConvertibleRootlessToConversionPreparation passes, and the existing conversion prep-to-install pipeline was exercised on device. |
| A6 | passed | brief.md | A6：受限源（`apt.procurs.us`、`ellekit.space`）、转换器不兼容包和已安装 `~roothide` 同版本不再作为可转换更新提示。 | PackageConversionEligibility rejects apt.procurs.us and ellekit.space hosts, Procursus Team packages, ellekit/oldabi and the RootHidePatcher incompatible name fragments; PackageListManager.isSameDynamicConvertedVersion suppresses a rootless candidate matching an installed ~roothide dynamic version. PackageConversionEligibilityTests and RootlessUpdateCandidateTests cover these cases and pass. |
| A7 | passed | brief.md | A7：rootful / rootless 版 Sileo 的更新判定行为不变；新增相关后端单元测试并全部通过。 | Convertible eligibility is gated on roothide (canConvertRootless(roothide: false) test passes); on rootful/rootless builds updateCandidate falls back to the existing native checkRootHide path. Full backend suite: 144 tests, 0 failures. |
| A8 | passed | brief.md | A8：README 中英文「与上游的差异」与 CHANGELOG `Unreleased` 已同步，`python3 Scripts/changelog.py --check` 通过。 | README.md and README.en.md Differences-from-upstream bullets were updated with matching facts, and CHANGELOG.md Unreleased contains aligned 新增/Added entries. python3 Scripts/changelog.py --check and git diff --check both exit 0. |
| A9 | passed | brief.md | A9：构建 RootHide 测试包并安装到测试 iPhone，核对已安装版本与构建一致，并在真机确认可转换 rootless 更新提示与转换升级流程。 | Final out/Sileo_2.5.1-27_roothide_arm64e.deb built (deb SHA-256 4bf5ef75582bf65e069ef6ddaf1509f5a58f91c6e008a55e60b96d8fe16f6f67), installed on the test iPhone; dpkg reports 2.5.1-27 iphoneos-arm64e and device binary SHA-256 matches local build (4d0ea991...); device functional verification confirmed the rootless update prompt and conversion upgrade. |

## 检查

| Agent 报告的检查 | 结果 | 执行与证据 | 验收项 | 执行原因 |
| --- | --- | --- | --- | --- |
| Backend unit tests (Sileo Backend Tests) | passed | cwd=/Users/tune/Documents/Scripts/Jailbreak/GitHub/Sileo-roothide; command: xcodebuild test -project Sileo.xcodeproj -scheme 'Sileo (Test Handler)' -configuration Debug -destination 'platform=iOS Simulator,name=iPhone 16,OS=18.6'; result: Executed 144 tests, with 0 failures (0 unexpected), TEST SUCCEEDED. New tests: PackageConversionEligibilityTests (rootless/roothide gate, restricted hosts, patcher incompatible list, Procursus maintainer), RootlessUpdateCandidateTests (rootless-only candidate, same-version native preference, newer rootless over older roothide, ineligible filtering, repo all-arch selection, ~roothide suppression, upgradeAll conversion/upgrade split), UpdateBlockActionTests (convertible rootless candidate, dynamic version suppression). RootHide/rootful/rootless behavior guard covered by canConvertRootless(roothide: false) test. | A2, A3, A4, A5, A6, A7 | Current candidate contains the same code as the tested build; no edits after the passing full test run. |
| Docs and changelog validation | passed | cwd=/Users/tune/Documents/Scripts/Jailbreak/GitHub/Sileo-roothide; commands: python3 Scripts/changelog.py --check && git diff --check; result: both exit 0 (CHANGELOG_OK, DIFF_OK). README.md and README.en.md '与上游的差异 / Differences from upstream' updated with matching rootless update prompt facts; CHANGELOG.md Unreleased has aligned 新增/Added entries. | A8 | Re-ran read-only checks on the final workspace; both passed. |
| RootHide package build | passed | cwd=/Users/tune/Documents/Scripts/Jailbreak/GitHub/Sileo-roothide; command: THEOS=$HOME/theos-roothide Scripts/build_packages.sh roothide; result: exit 0, out/Sileo_2.5.1-27_roothide_arm64e.deb; SHA256 deb=4bf5ef75582bf65e069ef6ddaf1509f5a58f91c6e008a55e60b96d8fe16f6f67; binary SHA256=4d0ea991267728b501ffb58d9f81d75929b61a921afa5f4b1ce609905029990a; log: /Users/tune/Library/Application Support/Trae CN/ModularData/ai-agent/command-execution/ac9c408fa5e90ee8ad3f6920301da9c9/output.log. | A9 | Final package built from current candidate after the last source edit. |
| Test iPhone install and binary match | passed | Test iPhone SE 2 (iPhone12,8, iOS 18.4 RootHide, 192.168.8.83) received final deb and installed with /usr/bin/mcp-root /usr/bin/dpkg -i /var/mobile/Sileo_test.deb; dpkg -s org.tune.sileo -> Version: 2.5.1-27, Architecture: iphoneos-arm64e, Status: install ok installed; device /usr/bin/sha256sum /Applications/Sileo.app/Sileo = 4d0ea991267728b501ffb58d9f81d75929b61a921afa5f4b1ce609905029990a, matching local build. Temporary test deb removed from device. | A9 | Independent check confirmed device installed package version/architecture and SHA-256 of /Applications/Sileo.app/Sileo matches the final local build. |
| Device functional test: rootless update prompt and conversion upgrade | passed | Local flat test repo (http://192.168.8.80:8765, Release + Packages.gz/Packages) published only rootless 2.0 com.tune.rootlessupdatetest (iphoneos-arm64); baseline 1.0 iphoneos-arm64e installed on device. After Refresh All Sources, Sileo Updates section displayed 'Rootless Update Test by 2.0 • Tune Local Test'; opened package -> Modify -> Upgrade -> queued bar -> popup showed 'Waiting for conversion' and 'Package preparation'; CONFIRM ran 'Converting package...' / 'Converted package successfully' / 'Installing package...' / 'Installation complete'. Device dpkg after upgrade: Version 2.0, Architecture iphoneos-arm64e; marker payload updated; server log recorded GET /./com.tune.rootlessupdatetest_2.0_iphoneos-arm64.deb; Updates section disappeared after install. Test package was uninstalled afterwards. | A1, A9 | Reviewer verified the captured evidence, device dpkg status, server download log and screenshot of the Updates entry on the installed final build. |

- Backend unit tests (Sileo Backend Tests) · reused · Builder #0
- Docs and changelog validation · reused · Builder #1
- RootHide package build · reused · Builder #2
- Test iPhone install and binary match · reused · Builder #3
- Device functional test: rootless update prompt and conversion upgrade · reused · Builder #4

### Builder 报告的证据

以下为 Builder 报告，不等同于 Runtime 检查凭据或独立验收结果。

- Backend unit tests (Sileo Backend Tests): passed — cwd=/Users/tune/Documents/Scripts/Jailbreak/GitHub/Sileo-roothide; command: xcodebuild test -project Sileo.xcodeproj -scheme 'Sileo (Test Handler)' -configuration Debug -destination 'platform=iOS Simulator,name=iPhone 16,OS=18.6'; result: Executed 144 tests, with 0 failures (0 unexpected), TEST SUCCEEDED. New tests: PackageConversionEligibilityTests (rootless/roothide gate, restricted hosts, patcher incompatible list, Procursus maintainer), RootlessUpdateCandidateTests (rootless-only candidate, same-version native preference, newer rootless over older roothide, ineligible filtering, repo all-arch selection, ~roothide suppression, upgradeAll conversion/upgrade split), UpdateBlockActionTests (convertible rootless candidate, dynamic version suppression). RootHide/rootful/rootless behavior guard covered by canConvertRootless(roothide: false) test.
- Docs and changelog validation: passed — cwd=/Users/tune/Documents/Scripts/Jailbreak/GitHub/Sileo-roothide; commands: python3 Scripts/changelog.py --check && git diff --check; result: both exit 0 (CHANGELOG_OK, DIFF_OK). README.md and README.en.md '与上游的差异 / Differences from upstream' updated with matching rootless update prompt facts; CHANGELOG.md Unreleased has aligned 新增/Added entries.
- RootHide package build: passed — cwd=/Users/tune/Documents/Scripts/Jailbreak/GitHub/Sileo-roothide; command: THEOS=$HOME/theos-roothide Scripts/build_packages.sh roothide; result: exit 0, out/Sileo_2.5.1-27_roothide_arm64e.deb; SHA256 deb=4bf5ef75582bf65e069ef6ddaf1509f5a58f91c6e008a55e60b96d8fe16f6f67; binary SHA256=4d0ea991267728b501ffb58d9f81d75929b61a921afa5f4b1ce609905029990a; log: /Users/tune/Library/Application Support/Trae CN/ModularData/ai-agent/command-execution/ac9c408fa5e90ee8ad3f6920301da9c9/output.log.
- Test iPhone install and binary match: passed — Test iPhone SE 2 (iPhone12,8, iOS 18.4 RootHide, 192.168.8.83) received final deb and installed with /usr/bin/mcp-root /usr/bin/dpkg -i /var/mobile/Sileo_test.deb; dpkg -s org.tune.sileo -> Version: 2.5.1-27, Architecture: iphoneos-arm64e, Status: install ok installed; device /usr/bin/sha256sum /Applications/Sileo.app/Sileo = 4d0ea991267728b501ffb58d9f81d75929b61a921afa5f4b1ce609905029990a, matching local build. Temporary test deb removed from device.
- Device functional test: rootless update prompt and conversion upgrade: passed — Local flat test repo (http://192.168.8.80:8765, Release + Packages.gz/Packages) published only rootless 2.0 com.tune.rootlessupdatetest (iphoneos-arm64); baseline 1.0 iphoneos-arm64e installed on device. After Refresh All Sources, Sileo Updates section displayed 'Rootless Update Test by 2.0 • Tune Local Test'; opened package -> Modify -> Upgrade -> queued bar -> popup showed 'Waiting for conversion' and 'Package preparation'; CONFIRM ran 'Converting package...' / 'Converted package successfully' / 'Installing package...' / 'Installation complete'. Device dpkg after upgrade: Version 2.0, Architecture iphoneos-arm64e; marker payload updated; server log recorded GET /./com.tune.rootlessupdatetest_2.0_iphoneos-arm64.deb; Updates section disappeared after install. Test package was uninstalled afterwards.
- 已知限制: 真机只实际操作了可转换 rootless 单包更新的提示与转换升级；同版本原生优先、较新 rootless 胜过较旧 roothide、受限源/不兼容包/~roothide 抑制、「屏蔽更新」候选与「全部更新」分流由后端单元测试覆盖，未逐项做真机 UI 操作。
- 已知限制: 按已确认范围未改动软件源刷新流程，分离提供 binary-iphoneos-arm64 与 binary-iphoneos-arm64e 索引的多架构源仍只加载首选索引。

## 阻塞项

_无。_

## 风险与跳过的工作

- The RootHidePatcher incompatible package list is mirrored in PackageConversionEligibility; future changes to RootHidePatcher/patch.sh need to be kept in sync.
- Upgrade All and update-block behavior for convertible rootless updates are covered by unit tests and code inspection rather than separate device UI runs.

## 之前的迭代

| 目标周期 | 迭代 | 尝试 | 结果 | 未解决项 | 摘要 | 完成时间 |
| ---: | ---: | ---: | --- | --- | --- | --- |
| 1 | 1 | 1 | pass | — | All nine acceptance items pass. The implementation adds convertible rootless packages to RootHide update candidates using the confirmed newest-version-first rule with native roothide tie preference, keeps update blocking consistent, routes Upgrade All conversions through preparation, updates both language READMEs and CHANGELOG, passes 144 backend tests, and was built, installed and functionally verified on the RootHide test iPhone. | 2026-12-29T11:38:46.505Z |



## 结论

All nine acceptance items pass. The implementation adds convertible rootless packages to RootHide update candidates using the confirmed newest-version-first rule with native roothide tie preference, keeps update blocking consistent, routes Upgrade All conversions through preparation, updates both language READMEs and CHANGELOG, passes 144 backend tests, and was built, installed and functionally verified on the RootHide test iPhone.
