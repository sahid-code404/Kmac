# Kmac

A minimal, upstream-rebaseable KDE Plasma 6.8 fork workspace built against system-installed KDE Frameworks 6 and sibling Plasma libraries into a local prefix (`./usr`).

## Architecture

This umbrella repository tracks only workspace configuration ([kde-builder.yaml](kde-builder.yaml)), sync tooling ([scripts/sync-upstream.sh](scripts/sync-upstream.sh)), and CI ([.github/workflows/build.yml](.github/workflows/build.yml)). The 9 forked KDE repositories live under `src/` (gitignored here) and use a triangular fork workflow:

- `upstream` -> `https://invent.kde.org/...` (read/rebase from KDE)
- `origin` -> `git@github.com:sahid-code404/kmac-<repo>.git` (push to GitHub, default branch `kmac`)

All builds use `kde-builder` with `include-dependencies: false`, Ninja, `ccache`, `mold` (`-fuse-ld=mold`), and `RelWithDebInfo`.

## Tracked Repositories

| Directory | GitHub Fork | Upstream KDE Repo | Base Branch | Local Branch |
| :--- | :--- | :--- | :--- | :--- |
| `src/kdecoration` | `sahid-code404/kmac-kdecoration` | `plasma/kdecoration` | `Plasma/6.8` | `kmac` |
| `src/breeze` | `sahid-code404/kmac-breeze` | `plasma/breeze` | `Plasma/6.8` | `kmac` |
| `src/kwin` | `sahid-code404/kmac-kwin` | `plasma/kwin` | `Plasma/6.8` | `kmac` |
| `src/plasma-workspace` | `sahid-code404/kmac-plasma-workspace` | `plasma/plasma-workspace` | `Plasma/6.8` | `kmac` |
| `src/systemsettings` | `sahid-code404/kmac-systemsettings` | `plasma/systemsettings` | `Plasma/6.8` | `kmac` |
| `src/plasma-desktop` | `sahid-code404/kmac-plasma-desktop` | `plasma/plasma-desktop` | `Plasma/6.8` | `kmac` |
| `src/plasma-systemmonitor` | `sahid-code404/kmac-plasma-systemmonitor` | `plasma/plasma-systemmonitor` | `Plasma/6.8` | `kmac` |
| `src/dolphin` | `sahid-code404/kmac-dolphin` | `system/dolphin` | `release/26.12` | `kmac` |
| `src/konsole` | `sahid-code404/kmac-konsole` | `utilities/konsole` | `release/26.12` | `kmac` |

### Project-Specific CMake Flags
- `breeze`: `-DBUILD_QT5=OFF` (Qt6/KF6 only)
- `plasma-workspace`: `-DINSTALL_BROKEN_KAUTH_POLICY_FILES=ON` (installs `org.kde.fontinst.policy` inside `./usr/share/polkit-1/actions/` instead of `/usr/share/polkit-1/actions/`)

## Local Build Commands

Always pass `--no-src` so `kde-builder` stays on your local `kmac` branches:

```bash
# Incremental rebuild of all 9 repos into ./usr
kde-builder --no-metadata --no-src --all-config-projects

# Rebuild a single repo (e.g., kwin)
kde-builder --no-metadata --no-src kwin

# Clean rebuild of one repo
kde-builder --no-metadata --no-src --clean-build kwin
```

## Deploying an Isolated Login Session (`/opt/kmac`)

Keep your primary GNOME user untouched by deploying `./usr` into `/opt/kmac` and running Kmac under a separate `kmac` test user:

```bash
sudo ./scripts/deploy-session.sh
sudo passwd kmac   # one-time, to unlock GDM login for 'kmac'
```

## Nested-Window & App Testing

Run KWin in a nested Wayland window against the local prefix:

```bash
source build/kwin/prefix.sh
dbus-run-session ./usr/bin/kwin_wayland --xwayland --width 1280 --height 800 --exit-with-session ./usr/bin/konsole
```

Run individual apps from `./usr`:

```bash
kde-builder --run dolphin
kde-builder --run konsole
kde-builder --run systemsettings
kde-builder --run plasma-systemmonitor
```

## Syncing with Upstream KDE

```bash
# Verify clean trees across all 9 repos, fetch upstream, and rebase each kmac branch
./scripts/sync-upstream.sh

# Push updated kmac branches to GitHub (origin is configured as remote.pushDefault)
for repo in kdecoration breeze kwin plasma-workspace systemsettings plasma-desktop plasma-systemmonitor dolphin konsole; do
  git -C "src/$repo" push --force-with-lease
done
```

For a single repo, `git -C src/kwin pull --rebase` pulls from `upstream/Plasma/6.8` and `git -C src/kwin push` pushes to `origin` (`kmac`).

## CI

GitHub Actions ([.github/workflows/build.yml](.github/workflows/build.yml)) compiles all 9 forks inside `archlinux:base-devel` on `push` to `main` or via `workflow_dispatch` (all repos or a single selected repo), builds `kdecoration` first and shares its prefix artifact with the remaining 8 parallel matrix jobs, caches `ccache` per repo, and uploads `.tar.zst` install prefix artifacts (`retention-days: 3`).
