# Tasks

## 1. Dynamic header steps

- [x] 1.1 Add the `uninstall` step and change `QueuePhaseHeader` to render an ordered `steps` array instead of `Step.allCases`; rebuild captions, markers and connectors only when the list changes. Verify with the existing queue header tests and a new test that displays a three-step list and asserts only those captions exist. <!-- comet-task:8af8c804-0c47-4cbd-a7a4-8c0b74f22afd -->
- [x] 1.2 Keep the adaptive horizontal/vertical layout and accessibility value working with a variable step count. Verify with a six-step, 320 pt wide header test and an accessibility content-size test. <!-- comet-task:6e77a835-367e-4a98-8920-89fe718dd0b3 -->
- [x] 1.3 Add the `Queue_StepUninstall` key to the Base and Simplified Chinese localizations. Verify both string tables resolve the key to a non-empty value. <!-- comet-task:2c959a12-6e57-40da-b375-c7c7a6bea087 -->

## 2. Batch phase plan

- [x] 2.1 Add a batch phase plan that orders Prepare, Download, Convert, Install, Uninstall and Finish and includes only the steps present in the current queue selection. Verify with unit tests covering ordinary install, install without download, conversion, uninstall-only and mixed install/uninstall batches. <!-- comet-task:c6fc8168-71b7-4aa1-9d89-369f5bb1efc8 -->
- [x] 2.2 Freeze the plan when the batch is confirmed and recompute it only while the queue is idle. Verify with a test that a plan does not change when downloads complete during a running batch. <!-- comet-task:54e8eb08-766f-48e4-9c54-a74c70dfa09a -->
- [x] 2.3 Derive the active and completed execution step from the `Action` install/removal types and progress, with the completion callback as the final authority. Verify with tests for install-only, uninstall-only and interleaved mixed batches. <!-- comet-task:973596f4-b1a3-43a5-9005-7e5387158820 -->

## 3. Header visibility and integration

- [x] 3.1 Replace the conversion-only header guard with the new visibility predicate while leaving `mixedBatch` behavior for diagnostics and auto-complete unchanged. Verify an ordinary install, an uninstall and an empty queue each show or hide the header as specified. <!-- comet-task:25d7ca88-1ec1-4f9d-9e8f-742e835cce55 -->
- [x] 3.2 Update `updateBatchHeader()` to pass the plan and execution state to the header for every batch type. Verify the header shows Prepare/Download/Install/Finish for an ordinary install and Prepare/Uninstall/Finish for an uninstall. <!-- comet-task:6fffb988-9b77-462a-81d7-14a0840fc7f2 -->
- [x] 3.3 Run the backend test target and a project build. Verify the build succeeds and all queue header and conversion tests pass. <!-- comet-task:73eb9ca2-a406-4546-bb59-9494b6e019ac -->
