# Proposal

## Why

On a RootHide jailbreak, when the user opens an updated `.deb` for a package that is already installed, Sileo treats the action as an **Upgrade**. The conversion gate in `DownloadManager.add` only runs for the `.installations` queue, so the upgrade path never offers the RootHide conversion choices (Compatibility / Direct / Dynamic) and instead shows the "Not Updated — please contact @roothideDev" alert. The same `.deb` converts normally in UmbraPatcher, which confirms the package itself is convertible. Users therefore cannot install updated rootless packages on RootHide even though the conversion engine supports them.

## What Changes

- `DownloadManager.add` accepts the conversion flow for explicit installs queued as `.upgrades`, in addition to `.installations`, when the build is RootHide and the host is not restricted.
- Upgraded packages that complete conversion continue through the existing preparation pipeline and are enqueued for installation as before; the `.upgrades` queue's existing unbatched/batch behavior is unchanged apart from the conversion gate.
- Add regression coverage so an upgrade of an installed rootless package enters conversion and produces the same mode choices as a fresh install.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `package-conversion`: The conversion trigger requirement now covers upgrades of installed packages, not only fresh installs.

## Impact

- Code: `Sileo/Backend/Download Manager/DownloadManager.swift` (conversion gate in `add(package:queue:explicitInstall:approved:completion:)`, possibly extracted into a testable predicate), `Sileo Backend Tests/PackageConversionTests.swift`.
- Behavior: RootHide devices now see conversion options when upgrading an installed package from a rootless `.deb`; rootful packages and restricted hosts keep the existing alert.
- No changes to the conversion engine (`Sileo/Contrib/RootHidePatcher`) or archive formats.
