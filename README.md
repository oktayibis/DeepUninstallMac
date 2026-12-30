<p align="center">
  <img src="Bundle/AppIcon.png" width="128" height="128" alt="DeepUninstall Icon" />
</p>

# DeepUninstall

A small, native macOS app that uninstalls apps completely and frees disk space. No background processes, no account, no tracking. English and Turkish.

---

## Features

**Uninstall apps completely**
- Finds an app's files in `~/Library`, `/Library` and the system caches by bundle ID, developer ID and exact name.
- Knows the helpers inside the app: login items, XPC services, privileged tools, shared containers.
- Finds background jobs by the program they start, command line links (`/usr/local/bin`), installer receipts and Homebrew records.
- Quits running helpers first, scans again afterwards and shows what is still there.

**Clean up**
- App caches, logs, Xcode data, simulators, developer tool caches, installers, device backups, large files, Trash.
- Works with a fixed list of known places. Caches of running apps, personal files and anything that can't be created again are never selected for you.

**Orphaned files** of apps that are already gone, and background jobs whose program no longer exists.

**Maintenance**: five fixes for specific problems, such as a broken “Open With” menu.

**Updates and feedback** in the app. When it opens it asks its own server for updates, sending the app version and language; this can be turned off in Settings. Feedback is sent only when you press Send. Names of your apps and files never leave your Mac.

**Safety**
- Nothing is removed without confirmation. Items go to the Trash, with *Put Back*, unless you choose to delete them.
- Files shared with other installed apps are marked and not selected.
- Mail, Keychains, SSH keys and system folders are blocked in the removal code itself.
- *Always Keep* hides items for good. Every removal is logged in `~/Library/Logs/DeepUninstall`.

See [docs/arastirma.md](docs/arastirma.md) (Turkish) for the incidents in other cleaners these rules are based on.

---

## Requirements

- macOS 14.0 or newer
- Apple Silicon or Intel Mac

---

## Building and Running

### Build `.app` Bundle
To build the release application bundle:
```bash
./build.sh
```
The resulting application is placed in `dist/DeepUninstall.app`.

### Build & Open Directly
```bash
./build.sh --open
```

### Run Unit Tests
```bash
swift test
```

---

## Architecture

- **`DeepUninstallCore`**: all logic, no UI.
  - `AppScanner`, `EmbeddedCode`: installed apps and what is inside them.
  - `LeftoverScan`, `ItemClassifier`, `Matcher`, `VendorRules`: which files belong to an app and how certain that is.
  - `PackageReceipt`: files installed by `.pkg` installers.
  - `CleanupScanner`, `Cleaner`: the Clean Up screen.
  - `Remover`, `ProcessStopper`, `RemovalLog`: removal and its safety checks.
- **`DeepUninstall`**: SwiftUI front-end.
- **`DeepUninstallCoreTests`**: tests in a throw-away file system.

Releases: see [docs/release.md](docs/release.md) (Turkish).
