# Tasks

## 1. Reproduce the missing conversion option

- [x] 1.1 Add an XCTest in `Sileo Backend Tests/PackageConversionTests.swift` that queues an explicit upgrade of an installed rootless package on RootHide and asserts a conversion preparation job is created; run `xcodebuild test -project Sileo.xcodeproj -scheme "Sileo (Test Handler)" -destination 'platform=iOS Simulator,name=iPhone 14 Pro'` and save the failing output as evidence that the upgrade path currently bypasses conversion. <!-- comet-task:24e51be1-778a-49e9-9129-02b4aada9ce9 -->

## 2. Implement upgrade conversion

- [x] 2.1 Extract the conversion eligibility check in `Sileo/Backend/Download Manager/DownloadManager.swift` into a testable predicate that returns true for explicit installs in both `.installations` and `.upgrades`, and keep RootHide/restricted-host rules unchanged; verify the new test and the existing `PackageConversionTests` pass. <!-- comet-task:08c8e362-7328-4633-9e1a-88fcf6ede1dd -->
- [x] 2.2 Verify converted upgrade output still enters the installations queue and the queue barrier waits for it by adding or updating a test that asserts the prepared result is enqueued for installation; run the same test command and confirm the assertion passes. <!-- comet-task:06c4418b-a5c4-4f5c-83a2-101a018fb2b0 -->

## 3. Regression and device verification

- [x] 3.1 Run the complete `Sileo (Test Handler)` test suite and confirm no regressions in conversion, queue preparation or archive handling. <!-- comet-task:5442faf8-3b6c-4bbf-837b-3e796d2701b9 -->
- [x] 3.2 Build the RootHide package (`make SILEO_PLATFORM=iphoneos-arm64e`) and confirm the produced deb installs on the test iPhone running Sileo 2.5.1-17, then verify the installed version with `dpkg -s org.tune.sileo` on device. <!-- comet-task:5baecd56-aff1-4804-8485-aa2d043ec2ec -->
- [x] 3.3 With the test build installed, open `WCRefine_2.2-2beta22_016.deb` while WCRefine is installed and confirm the conversion mode choices appear on the Upgrade path (user-visible check). <!-- comet-task:92d57178-3461-4582-a12f-2c923f8f83f5 -->

## Workflow follow-up

- Archive the change after the project's review and verification requirements are satisfied.
