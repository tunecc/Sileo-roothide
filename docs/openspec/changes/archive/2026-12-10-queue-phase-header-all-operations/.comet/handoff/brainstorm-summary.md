# Design brainstorm summary

Status: candidate design for user decision. No Spec Patch.

## Confirmed by the user

- Uninstall batches show Prepare → Uninstall → Finish.
- A mixed install/uninstall batch shows both Install and Uninstall steps.
- Steps that do not occur in the batch are hidden.

## Candidate approach

1. `QueuePhaseHeader` renders an ordered `steps` array instead of `Step.allCases`. Add `.uninstall`; rebuild captions, markers and connectors when the list changes.
2. A pure `QueuePhasePlan` composes the steps: Prepare always; Download only when a package needs it; Convert only with conversion jobs; Install when installs/upgrades/install deps exist; Uninstall when removals/uninstall deps exist; Finish always. Freeze it when the batch is confirmed.
3. `QueueExecutionState` derives active/completed execution steps from `Action` install/removal types and progress, with the completion callback as the final authority. Mixed activity shows the most recently reported step.
4. Header visibility becomes independent of `mixedBatch`: visible with conversion preparation rows or a confirmed batch in progress/finished; hidden when the queue is empty or cleared. `mixedBatch` keeps its diagnostics and auto-complete semantics.
5. Add `Queue_StepUninstall` to Base and Simplified Chinese strings.
6. Test the plan and execution-state value types, extend existing header tests for dynamic/three/six-step, accessibility and Reduce Motion, then build and manually exercise ordinary install, uninstall, conversion and mixed batches.

## Constraints

- Do not change APT arguments, conversion logic, per-package rows or confirmation flow.
- Preserve Reduce Motion, accessibility values and narrow-width vertical layout.
