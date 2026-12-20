# luci-app-batchpkg

[Русский](README.md) · [English](README.en.md) · [Changelog](CHANGELOG.md) · [Releases](https://github.com/Yrasoff/luci-app-batchpkg/releases)

[![OpenWrt](https://github.com/Yrasoff/luci-app-batchpkg/actions/workflows/release.yml/badge.svg?branch=main)](https://github.com/Yrasoff/luci-app-batchpkg/actions/workflows/release.yml)
[![Stable 0.9.1](https://img.shields.io/badge/Stable-0.9.1-22865b)](channels/stable.txt)
[![Development 1.0.0-rc.3](https://img.shields.io/badge/Development-1.0.0--rc.3-d18b16)](https://github.com/Yrasoff/luci-app-batchpkg/releases/tag/v1.0.0-rc.3)
[![MIT](https://img.shields.io/badge/license-MIT-357ac3)](LICENSE)

Select packages, review the combined APK plan and apply changes in one operation. **System → Batch packages** runs alongside the standard LuCI package manager on OpenWrt 25.12 with APK. Systems using opkg are unsupported.

<p>
  <img alt="LuCI desktop" width="72%" src="https://github.com/Yrasoff/luci-app-batchpkg/releases/download/v1.0.0-rc.3/desktop-en.png">
  <img alt="LuCI mobile" width="20%" src="https://github.com/Yrasoff/luci-app-batchpkg/releases/download/v1.0.0-rc.3/mobile-en.png">
</p>

The previews show the release candidate with sample data. Your LuCI theme determines the final appearance.

## Install Stable 0.9.1

Stable has a Russian interface. For English, follow the Development steps below. Sign in to the router over SSH as root. The command needs wget, trusted HTTPS certificates and sha256sum. Review the installer and trust the source before running it.

<!-- wget:start -->
```sh
(f=$(mktemp /tmp/batchpkg.XXXXXX) || exit 1; trap 'rm -f "$f"' EXIT; wget -O "$f" https://raw.githubusercontent.com/Yrasoff/luci-app-batchpkg/main/batchpkg-0.9.1.sh && sum=$(sha256sum "$f") && { [ "${sum%% *}" = f456435824cec45af18d98ba89b12af78b677a3da39188caf2010ea46f6fafa4 ] || { echo 'SHA-256 mismatch'; exit 1; }; } && sh "$f")
```
<!-- wget:end -->

The command checks the download before execution and removes the temporary file. The checksum comes from the same repository and does not authenticate the publisher. Alternatively download the [raw installer](batchpkg-0.9.1.sh), verify its hash independently, copy it to /tmp with SCP and run `sh /tmp/batchpkg-0.9.1.sh`. Sign back in after rpcd restarts. To uninstall, run the matching installer with the argument `remove`.

## Test 1.0.0-rc.3

On a script installation open **Система → Пакеты группой → Настройки**, choose **Development** under **Канал приложения**, click **Сохранить**, then **Проверить обновления → Обновить приложение**. Confirm **0.99.3**, the numeric version understood by older clients. Sign back in. The heading should show 1.0.0-rc.3. Select English in LuCI. Raw helper output, history and Telegram messages may remain in Russian. Switching channels does not downgrade the app.

### Install the APK on a clean system

Use either the script or APK throughout. Install LuCI and flock from trusted feeds first. Download the APK and SHA256SUMS from the [release](https://github.com/Yrasoff/luci-app-batchpkg/releases/tag/v1.0.0-rc.3). Copy the APK to /tmp and compare its sha256sum with a trusted digest. Prefer installation with a trusted signing key. If the build key is unavailable, only after independent verification, the following command allows untrusted packages for this transaction.

```sh
apk add --allow-untrusted /tmp/luci-app-batchpkg-0.99.3-r1.apk
```

Use APK for future updates. Before `apk del luci-app-batchpkg`, disable scheduled scans and backups and clear any bot credentials.

## Review a batch

1. Refresh indexes and check free space. Search for several names, filter by category and review the selection across pages. Exclude locally maintained packages.
2. Review dependencies, versions, download size and removals. Bulk updates include network and interface packages. Critical packages require explicit selection. Keep a separate backup and a wired recovery path.
3. Choose a confirmation timer if needed. After APK finishes, test access from a client and confirm even if APK reported an error. Reopen LuCI to resume the countdown. Over SSH use `/usr/libexec/batchpkg protection` and, only in pending state, `/usr/libexec/batchpkg confirm guard.XXXXXX` with the returned identifier.
4. On expiry the guard tries to restore changed pre-existing network, wireless, firewall, dhcp, dropbear, uhttpd and rpcd configuration files. It cannot restore package versions or drivers, remove new files or survive reboot. Test expiry only on a lab device with independent access.

## Backups and monitoring

Select a writable trusted mount under /mnt, /media or /tmp/mnt. The app creates a private directory. Switching storage leaves existing files in place. If the selected disk disappears, package changes stop. Default temporary backups disappear on reboot. Download and verify a separate copy. Configure retention and scheduling in Backups. Scheduled checks report available updates without applying them. Telegram is optional.

### Archive management in rc.3

Under **Backups**, check several archives or review the filenames before deleting them. Sizes count tar.gz files. Deletion also removes JSON and SHA-256 companions. Legacy archives without a checksum can only be checked for readability. Incomplete sets fail verification.

Only regular sets count towards the drive limit. Ten regular and four legacy archives therefore show a total of 14. Pin important archives to exclude them from cleanup. Unpin before deleting. The latest backup is protected. Review **Clean up excess** to apply the saved limit now. Automatic cleanup runs after each successful backup. RAM storage keeps one replaceable copy.

## Development

```sh
python3 tools/build.py
sh -n batchpkg-0.99.3.sh
python3 tests/audit.py
sh tests/backend.sh
sh tests/install.sh
sh tests/wget.sh
python3 tests/upgrade.py
python3 tests/guard.py
node tests/ui.cjs
```

Run `bash tools/sdk.sh` to build with the OpenWrt SDK. Candidates update Development only. CI checks the [permission boundaries](SECURITY.md), runs fixture tests, renders the view in Chrome and packages the APK. Confirm guard behavior on hardware before promoting a candidate.
