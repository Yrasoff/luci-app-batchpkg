# Privileges and recovery

Treat accounts with Batchpkg write access as router administrators. They can change installed software, run a verified installer as root, schedule checks and retrieve backups containing secrets. Use trusted feeds and restrict LuCI access.

- The read role allows inventory, package metadata, health, progress, history and status queries. These may reveal package names, mount paths and system details.
- Write access uses explicit helper commands. The file write permission is limited to the Telegram input path. No general shell, arbitrary file download or worker entry point is listed in the role.
- The helper checks its private state directory and uses a restrictive umask. Package names are validated before use. The installer refuses to overwrite an APK-managed installation or run during a pending guard operation.
- SHA-256 detects mismatches. A compromised publishing account could replace both the installer and its checksum. A separately provisioned usign public key requires a matching signature. This candidate ships without a project signing key.
- The guard restores selected configuration files only. Keep an offline backup and independent console access.

The source review and automated checks cover the application ACL, installer, UI and simulated upgrade and recovery paths. They do not certify the permissions of other LuCI roles or test hardware recovery. Before release, test the actual target with separate restricted and administrator sessions.

Report sensitive issues privately to the maintainer. Never attach credentials, configuration archives, Telegram tokens or unredacted logs to public issues.
