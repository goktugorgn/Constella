# Constella

Constella manages NFS shares from the macOS menu bar. Save a server and export path, then use the menu to connect, disconnect, or open the mounted volume in Finder. Each share can enable automatic connection and optionally specify a backup address.

## Build and run

Use macOS 14 or later and a Swift 6 toolchain with a macOS SDK. The project has no third-party dependencies. From the project root:

```sh
./Scripts/test.sh --jobs 2
./Scripts/bundle.sh --jobs 2
open dist/Constella.app
```

The build script renders the checked-in `constella.svg`, creates a local application bundle, and signs it ad hoc. The app's **Launch at login** preference is available from the bundle. macOS may ask for local-network access when it first attempts to reach a server.

## Add a share

1. Open the Constella menu and choose **Settings…**.
2. Add a share, enter a hostname or IP and an absolute export path, and save it. The server address field accepts a host, for example `nas.example.net`. The path might be `/exports/media` on Linux or `/volume1/media` on a Synology server, depending on the actual export configuration and NFS version.
3. Choose **Connect** from the share's menu, or use **Connect and Open in Finder** to open the volume as soon as it mounts. **Open in Finder** is available for a connected share. Enable **Connected servers** in Finder’s sidebar settings to show browsable network volumes under **Locations**.
4. Enable **Connect automatically** for shares you want Constella to keep available. A deliberate eject pauses automatic mounting until you manually connect the share again.

Automatic protocol selection asks macOS to try NFS 4.1 through 3. Choose a single version if your server expects a different export path for v3 and v4. A backup address should reach the same export. Constella attempts it when the primary is unreachable and the share is unmounted.

**Connection Details** shows the mounted server, whether the primary or backup address was used when it can be identified, the local mount path, and the NFS version reported by macOS. It also shows the time and result of the latest connection attempt made by Constella in the current session.

**Local file locking** is available when a share uses **NFS 3**. Use it when the server’s NFS lock requests time out over a routed or VPN connection. Locks then apply on this Mac only. Use server locking when multiple computers rely on shared locks while editing the same files.

If you already have a working `mount_nfs` command, take the host and export path from the `host:/path` argument and match its NFS version in Constella. A separate argument such as `/Volumes/Media` is the local mount directory. If the server denies access, check the export’s NFS rule for the address this Mac actually uses to reach the server.

During an outage, Constella keeps existing mounts in place. It checks both server reachability and the NFS mount status reported by macOS. Finder or another application may wait for macOS to recover a file operation.

When macOS reports that a share is busy, close its Finder windows and open files, then retry **Disconnect**. An unresponsive share or a busy disconnect offers **Force Disconnect…** for that share. Confirm only after checking for outstanding file writes.

## Development

See [AGENTS.md](AGENTS.md) for the code map, development workflow, and verification expectations. The optional local Obsidian workspace uses `proje/` in the working directory.

The macOS CI workflow runs the automated suite, builds the signed bundle, and runs `./Scripts/verify-bundle.sh` to check the signature and all ten app icon variants. You can run the same verification locally after building. Live Finder and NAS checks use a real macOS session and a suitable test export.

To run the native mount test, provide a disposable export that is currently unmounted. The test connects read-only and then disconnects the volume it mounted.

```sh
CONSTELLA_TEST_NFS_HOST=nas.example.net \
CONSTELLA_TEST_NFS_EXPORT=/exports/test \
CONSTELLA_TEST_NFS_VERSION=v41 \
./Scripts/test.sh --jobs 2 --filter LiveNFSTests
```

Omit the version to test automatic protocol selection. Use `v41`, `v40`, or `v3` to test a specific version.
Set `CONSTELLA_TEST_NFS_LOCAL_LOCKS=1` together with `v3` to test local file locking.
