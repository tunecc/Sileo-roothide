# Sileo-roothide

[简体中文](./README.md) · **English**

This edition of Sileo is maintained for RootHide users. Convert tweaks in the install queue, choose a version from any enabled source, or download the original package to save or share.

## Differences from upstream

This fork builds on the [RootHide edition of Sileo](https://github.com/roothide/Sileo-roothide) and adds the following user-visible changes. See [CHANGELOG](./CHANGELOG.md) for the per-version record.

- **Convert inside the install queue.** Compatible tweaks can be converted in the queue, including packages with mixed-case IDs such as WCRefine, without a separate converter. Upgrades also offer RootHide conversion.
- **Rootless update prompts.** On RootHide, **Updates** also surfaces newer rootless versions that the built-in converter can install, with native roothide packages still preferred for the same version. Single updates and **Upgrade All** route them through the conversion queue, and the badge count and update-blocking rules include them.
- **Download and share archives.** Long-press in package details or search results to download the original `.deb` and save or share it with the iOS share sheet.
- **Choose versions across sources.** Long-press Install or Modify to see versions of the same tweak from enabled sources and choose one to install or download.
- **Queue progress.** Every install and uninstall batch shows its prepare, download, convert, install or uninstall, and finish phases.
- **Block updates.** One **Block Updates** entry lets you choose permanent blocking or blocking the current version; with no newer version available it blocks permanently. Rules survive reinstalling Sileo.
- **Description translation.** Package details support full-page translation, translation only, and bilingual comparison, and you can choose whether Sileo or an external tweak handles a long press.
- **Installed file tree.** Installed files appear as a tree with sizes; copy a path or open it in Filza or Fila.
- **Source management.** Search, disable, and export sources; timeouts and website errors have separate auto-disable settings, and HTTP 522 can be classified either way. Disabled sources are grouped by failure type and show the latest failure reason and time.
- **Package size.** Package details show the archive size in one line, falling back to the known installed size when needed.
- **Default theme.** New installs use the System theme and follow the system light or dark appearance.
- **More conservative privacy defaults.** Download analytics is off by default, the background app refresh prompt is removed, and notification permission is requested from Settings instead of on launch.

## Convert and install tweaks in Sileo

- **Queue packages from sources or local files.** Select a tweak from a source or open a local `.deb` in Sileo. You can queue it alongside ordinary packages. When you confirm, Sileo downloads the files it needs, converts compatible tweaks, and installs the batch. Your original local file is preserved.
- **Choose a conversion mode.** For rootless tweaks, choose **Rootless compatibility** or **Direct conversion**. **Dynamic patches** is available when a matching patch exists. Supported rootful tweaks can use **Direct conversion**. The built-in converter handles mixed-case package identifiers such as WCRefine’s, without requiring a separate converter, `plutil`, or `libxar1`.
- **See which package needs attention.** The queue shows download, conversion, and installation progress for each package. If a file is missing from a source or conversion fails, you can retry, remove that package, or copy the full log. Packages that are ready stay ready. If installation requires a respring or userspace reboot, you can do it immediately or defer it.

## Choose a version, download, or share

- **Long-press the action button.** On iOS 15 and later, long-press the install button in the package header or navigation bar to choose a version, download the package, or view package info. For an installed tweak, long-press **Modify** to reinstall it, remove it, or block updates.
- **Compare versions across sources.** The version picker groups releases of the same tweak by enabled source. The source you’re viewing appears first. Versions are sorted newest first within each source, and the installed version is marked.
- **Share the original archive.** Tap **Download Package**. If there’s only one downloadable version, the download starts immediately. If there are several, you can choose one. The iOS share sheet then lets you save the `.deb` to Files or send it to someone else. This also works for installed tweaks whose archive is available from a source.
- **Check the size at a glance.** The line beneath the author shows a value such as `2.4 MB`. Sileo uses the archive size for the version you’re viewing. For an installed record, it looks for a source package with the same version and architecture. If the archive size is unavailable, it shows the known installed size, or `—` if neither size is known.

## Translate descriptions and browse installed files

- **Read a translation on its own or alongside the original.** On devices that support system translation, the package menu offers **Original**, **Translated**, and **Compared**. Sileo can detect the source language, or you can choose it yourself. Your target language is remembered across packages.
- **Choose what a long press does.** In **Featured → profile icon (top right) → Long-Press Translation**, select **Sileo Full-Page Translation** to replace the description with its translation when you long-press it. If you use HammerIt, leave **External Tweak** selected, which is the default.
- **Find a file on disk.** An installed package’s contents open as a fully expanded tree. Collapse individual directories or check the size next to any file, including a `.dylib`. Long-press an entry to copy its path or open it in Filza. Sileo uses Fila when only Fila is installed.

## Manage sources

- **Find, disable, and export sources.** Search by name or URL, then swipe left or long-press a source to disable it temporarily. Export all sources or just the enabled ones to back up or share your list.
- **Tune refresh behavior.** Set the timeout and the number of sources to refresh at once. Repeated timeouts and website errors have separate thresholds for automatically disabling a source. You can choose whether HTTP 522 counts as a timeout or a website error. Refreshes fetch Release and the index in parallel and automatically try other available compression formats or architectures when a digest does not match; when a host stops responding, the remaining sources on that host are skipped for the round and keep their previous results. Auto concurrency defaults to 6 sources on Wi-Fi/wired and 4 on cellular, at most 3 per host, and downloads in a round share HTTP connections; mass timeouts caused by an overall network problem do not count toward auto-disable, and only one refresh round runs at a time.
- **Recover sources in batches.** **Disabled Sources** groups entries by failure type: manual, invalid address (404 · 410), timeout, or other, and each row shows the latest failure reason and time. Enable, refresh, or remove sources individually or by group. Refreshing all sources retries automatically disabled ones and restores those that respond successfully. Manually disabled sources stay disabled.

## Choose which updates to see

From the updates list, installed list, or package details, tap **Block Updates** for a tweak and choose **Block Permanently** or **Block This Version**; with no newer version available, it blocks permanently. On RootHide, convertible rootless updates are offered the same way and follow the same blocking rules. For example, if you have 1.0 installed and block 1.1, Sileo will still notify you when 1.2 appears. The rule applies to the updates list, badge count, and **Upgrade All**. You can still install a specific version manually. Open **Settings → Blocked Updates** to review your rules or swipe left to unblock a package.

## On iPad

Open a package from search results and your search is restored when you go back. If you switch away from Sileo with packages queued, the queue popup is restored when you return.

Based on the [RootHide edition of Sileo](https://github.com/roothide/Sileo-roothide). See the [project license](./LICENSE).
