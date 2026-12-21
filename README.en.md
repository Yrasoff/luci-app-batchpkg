# luci-app-batchpkg

[Русский](README.md) · [English](README.en.md) · [Changelog](CHANGELOG.md) · [Releases](https://github.com/Yrasoff/luci-app-batchpkg/releases)

[![OpenWrt](https://github.com/Yrasoff/luci-app-batchpkg/actions/workflows/release.yml/badge.svg?branch=main)](https://github.com/Yrasoff/luci-app-batchpkg/actions/workflows/release.yml)
[![Stable 1.0.104](https://img.shields.io/badge/Stable-1.0.104-22865b)](channels/stable.txt)
[![MIT](https://img.shields.io/badge/license-MIT-357ac3)](LICENSE)

Select packages, review the combined APK plan and apply changes in one operation. **System → Batch packages** runs alongside the standard LuCI package manager on OpenWrt 25.12 with APK. For OpenWrt 24.10 see the separate preview below.

<p>
  <img alt="LuCI desktop" width="72%" src="https://github.com/Yrasoff/luci-app-batchpkg/releases/download/v1.0.104/desktop-en.png">
  <img alt="LuCI mobile" width="20%" src="https://github.com/Yrasoff/luci-app-batchpkg/releases/download/v1.0.104/mobile-en.png">
</p>

The previews show the stable release with sample data. Your LuCI theme determines the final appearance.

## OpenWrt 24.10 · OPKG · 1.1.0-beta.3

**Experimental package changes.** Refresh indexes and select up to 50 packages in Updates or Available. Review versions and additional dependencies. Open Installed → Details to remove or reinstall one package. Reinstall removes the package first and requires the same version. Protected packages are blocked even as dependencies. OpenWrt 23.05 is unsupported.

Keep an independent backup and wired access. OPKG can download packages repeatedly during preview, recheck and commit. Disk budgeting uses four times the download size plus 64 KiB per package and a default 4 MiB reserve. This is an estimate. Partial changes are possible. No OPKG recovery timer or package rollback is provided.

By default one pre-operation configuration backup is kept in `/tmp/luci-batchpkg/opkg-backup.tar.gz`. Download it before the next operation or reboot and protect its secrets. External storage, scheduling and self-update are unavailable in OPKG mode. Upgrade beta.1 or beta.2 using the same installation method without uninstalling first.

In beta.3 for OPKG and APK, open **Settings**, check “Disable automatic backup before package changes” and click “Save backup setting”. This affects installs, upgrades, reinstalls and removals until cleared, even across reboots. Existing backups, free space checks, manual and scheduled APK backups stay intact. Clear and save the option after use.

Choose the IPK from the [prerelease](https://github.com/Yrasoff/luci-app-batchpkg/releases/tag/v1.1.0-beta.3) or run this command as root over SSH. It checks SHA-256 and restarts rpcd. Sign back in to LuCI.

```sh
( f=$(mktemp /tmp/batchpkg.XXXXXX) || exit 1; trap 'rm -f "$f"' EXIT; wget -O "$f" https://raw.githubusercontent.com/Yrasoff/luci-app-batchpkg/v1.1.0-beta.3/versions/batchpkg-1.0.103.sh && echo "8823fed5f39bd93135f34d9b8e59cafd3d721a5b58fb4a0c528ad7346454f250  $f" | sha256sum -c - && sh "$f" )
```

Remove a script installation using the same verified [installer](versions/batchpkg-1.0.103.sh) with the `remove` argument. For IPK use `opkg remove luci-app-batchpkg`. APK features remain available on 25.12. Numeric package version 1.0.103. Stable and Development stay on 1.0.104. [Older installers](versions/). The rest of this guide covers **25.12 with APK**.

## Install Stable 1.0.104

LuCI selects Russian or English for the interface. Some logs and helper messages remain in their original language. Sign in to the router over SSH as root. The command needs wget, trusted HTTPS certificates and sha256sum. Review the installer and trust the source before running it.

<!-- wget:start -->
```sh
(f=$(mktemp /tmp/batchpkg.XXXXXX) || exit 1; trap 'rm -f "$f"' EXIT; wget -O "$f" https://raw.githubusercontent.com/Yrasoff/luci-app-batchpkg/main/batchpkg-1.0.104.sh && sum=$(sha256sum "$f") && { [ "${sum%% *}" = c438b0646a2a4d2fcb861c3479975418ce2d32dfe26a292feec49df2b1943c00 ] || { echo 'SHA-256 mismatch'; exit 1; }; } && sh "$f")
```
<!-- wget:end -->

The command checks the download before execution and removes the temporary file. The checksum comes from the same repository and does not authenticate the publisher. Alternatively download the [raw installer](batchpkg-1.0.104.sh), verify its hash independently, copy it to /tmp with SCP and run `sh /tmp/batchpkg-1.0.104.sh`. Sign back in after rpcd restarts. To uninstall, run the matching installer with the argument `remove`.

## APK changes in 1.0.104

Overview opens first. Network diagnostics run in the background after loading the package lists. Reload repeats the check. The Updates card opens the list and shows the latest APK check time, falling back to the index timestamp when available. Test guard follows Reload.

Settings lets you disable pre-transaction configuration backups. Save the setting to persist it across reboots. Manual and scheduled backups, the recovery timer and application self-update backups work separately. OPKG remains experimental.

## Upgrade to Stable 1.0.104

For script installations, open **System → Batch packages → Settings**, choose **Stable**, save and select **Check for updates → Update application**. Confirm version **1.0.104** and sign back in after rpcd restarts. If you tested a release candidate, save Stable to receive stable releases only. For APK installations, use the package manager.

### Install the APK on a clean system

Use either the script or APK throughout. Install LuCI and flock from trusted feeds first. Download the APK and SHA256SUMS from the [release](https://github.com/Yrasoff/luci-app-batchpkg/releases/tag/v1.0.104). Copy the APK to /tmp and compare its sha256sum with a trusted digest. Prefer installation with a trusted signing key. If the build key is unavailable, only after independent verification, the following command allows untrusted packages for this transaction.

```sh
apk add --allow-untrusted /tmp/luci-app-batchpkg-1.0.104-r1.apk
```

Use APK for future updates. Before `apk del luci-app-batchpkg`, disable scheduled scans and backups and clear any bot credentials.

## Review a batch

1. Refresh indexes and check free space. Search for several names, filter by category and review the selection across pages. Exclude locally maintained packages.
2. Review dependencies, versions, download size and removals. Bulk updates include network and interface packages. Critical packages require explicit selection. Keep a separate backup and a wired recovery path.
3. Choose a confirmation timer if needed. After APK finishes, test access from a client and confirm even if APK reported an error. Reopen LuCI to resume the countdown. Over SSH use `/usr/libexec/batchpkg protection` and, only in pending state, `/usr/libexec/batchpkg confirm guard.XXXXXX` with the returned identifier.
4. On expiry the guard tries to restore changed pre-existing network, wireless, firewall, dhcp, dropbear, uhttpd and rpcd configuration files. It cannot restore package versions or drivers, remove new files or survive reboot. Test expiry only on a lab device with independent access.

## Backups and monitoring

Select a writable trusted mount under /mnt, /media or /tmp/mnt. The app creates a private directory. Switching storage leaves existing files in place. When automatic backups are enabled, a missing disk blocks package changes. Default temporary backups disappear on reboot. Download and verify a separate copy. Configure retention and scheduling in Backups. Scheduled checks report available updates without applying them. Telegram is optional.

### Archive management

Under **Backups**, check several archives or review the filenames before deleting them. Sizes count tar.gz files. Deletion also removes JSON and SHA-256 companions. Legacy archives without a checksum can only be checked for readability. Incomplete sets fail verification.

Only regular sets count towards the drive limit. Ten regular and four legacy archives therefore show a total of 14. Pin important archives to exclude them from cleanup. Unpin before deleting. The latest backup is protected. Review **Clean up excess** to apply the saved limit now. Automatic cleanup runs after each successful backup. RAM storage keeps one replaceable copy.

## Development

```sh
python3 tools/build.py
sh -n batchpkg-1.0.104.sh
python3 tests/audit.py
sh tests/backend.sh
sh tests/install.sh
sh tests/wget.sh
python3 tests/upgrade.py
python3 tests/guard.py
node tests/ui.cjs
```

Run `bash tools/sdk.sh` to build with the OpenWrt SDK. Candidates update Development only. CI checks the [permission boundaries](SECURITY.md), runs fixture tests, renders the view in Chrome and packages the APK. Confirm guard behavior on hardware before promoting a candidate.
