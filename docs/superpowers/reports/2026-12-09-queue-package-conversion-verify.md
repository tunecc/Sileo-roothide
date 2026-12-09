# Queue conversion verification

The queue holds selections until confirmation. Tests exercise duplicate selections, source identity changes, cancellation, retained conversion outputs, HTTP failures, and the installation barrier. The header tests cover labels, failure state and animation when a header enters a window. The iOS 18.6 simulator suite also produced light and dark screenshots.

On the designated iPhone, package org.tune.sileo version 2.5.1-15+conversion.9 installed and opened. FT 2.0 from wwg135 returned HTTP 404. The queue identified the package and download stage and kept installation pending. The close control was visibly separated from the five labeled stages. That run did not exercise a successful FT conversion, installation, or finish action. Live VoiceOver and userspace reboot were not exercised in this archive pass.

Independent review of the queue engine confirmed the fixes for local archive identity and diagnostic retention across preparation attempts.

### Presentation limitations in conversion.9

The final source review found three presentation issues. During an ordinary package retry in a mixed queue, the header can retain its previous failure text until the next terminal callback. A dependency resolution failure uses the conversion marker while the heading identifies the resolver failure. After a width change, the header can retain its previous geometry until the next stage update. These affect the displayed header and do not change the queue transaction or package contents. The archive retains the device-tested revision. The review found no blocking package migration or close-control placement defect.

<!-- comet-check-results -->

| Check | Result | Notes |
| --- | --- | --- |
| PackageConversionTests on iOS 18.6, Chinese locale | passed | 12 tests, zero failures, including window attachment animation regression, retry, 404 and queue barriers. XCTest log sileo-ring-green.log. |
| QueuePreparationState standalone check | passed | Compiled and executed the cancellation and stale completion checks during archive. |
| org.tune.sileo DEB migration fixture | passed | Verified replacement of the previous package, file ownership and dependency satisfaction for conversion.9. |
| Physical iPhone queue download failure | passed | Installed conversion.9, confirmed FT 2.0 from wwg135, observed HTTP 404 in the download stage and separation from the close control. |

<!-- /comet-check-results -->
