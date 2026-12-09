# Compact package contents

The package detail view uses the existing Show Package Contents action. The installed listing opens with all ancestors expanded. A directory tap updates the visible subtree; the original listed path remains available to copy or resolve for the preferred file manager.

The tests read real fixture metadata separately from the displayed path. They distinguish an empty file, an empty directory, a missing item, and a library with a known logical byte count. The rendered screen verified a 2.4 MB library beside a 386 B plist, with no aggregate for their directory. The simulator captured both Sileo's light and dark appearances.

The final simulator run temporarily used a single repository-refresh worker after a separate startup crash in URLManager.urlRequest; the original simulator setting was restored. The user accepted the updated tree appearance on their iPhone running Sileo 2.5.1-15+conversion.15.

On-device feedback on build .14 identified insufficient contrast in both appearances. Build .15 increases guide opacity from 20% to 60%. Simulator captures measured gray changing from 204 to 102 on white and from RGB (73, 73, 75) to (164, 164, 165) on the dark background.

<!-- comet-check-results -->

| Check | Result | Notes |
| --- | --- | --- |
| Installed contents and file manager tests | passed | Five iPhone 16 Pro simulator tests passed. Covered omitted parents, row order and branch guides, folding, logical byte sizes, zero-byte files, empty directories, missing paths, manager priority and URL encoding. |
| Light and dark UI | passed | Rendered both Sileo appearances with real fixture files. DynamicLibraries/ had no size; Example.dylib showed 2.4 MB and Example.plist showed 386 B. |
| Repository validation | passed | The isolated change passed OpenSpec strict validation and git diff --check. |
| Release device build | passed | Sileo built successfully for generic iOS arm64 with code signing disabled. |
| Guide contrast | passed | Compared matching branch pixels in both simulator appearances. The guides use 60% label opacity, up from 20%. |
| Physical iPhone acceptance | passed | The user accepted the updated tree appearance on Sileo 2.5.1-15+conversion.15 and requested archival. |

<!-- /comet-check-results -->
