# Release status

Quiver's Qt Quick version has no release packaging workflow yet. CI builds and
tests the GUI and sidecars on Linux x86_64 and Windows x64, with experimental
macOS arm64 coverage. No GitHub Release archives, signatures, or cargo-binstall
installation path are produced. Do not tag a new release until a packaging and
installation process has been designed and tested.

The sidecars remain Cargo binary targets. `src/build.rs` builds or stages them
beside the development executable; release packaging will need to carry the
same required binaries and Qt runtime components. macOS still delegates
FFmpeg and ffprobe to Homebrew. A build from source needs Qt 6.10 or newer and
the toolchains listed in [README.md](../README.md#build-from-source).

## Local bundle recipes

Install `just` before packaging. Linux and macOS also need `jq`; Windows uses
PowerShell, `windeployqt` from the Qt installation, and the WiX .NET tool on
`PATH`. The `justfile` builds the GUI and all sidecars in release mode, then
copies the staged native sidecars
from Cargo's build manifest into the bundle. Packaging must run on the target
operating system. The application identifier is `net.velcore.quiver`.

- `just linux` creates an AppImage under `dist/`. On first use it downloads
  linuxdeploy and its Qt plugin from their official continuous releases into
  `target/bundle/tools/downloads/` and reuses those files on later runs. Set
  `LINUXDEPLOY_APPIMAGE` and `LINUXDEPLOY_QT_APPIMAGE` to use installed copies;
  `LINUXDEPLOY_DIR` also accepts a directory containing `linuxdeploy.appimage`
  and `linuxdeploypluginqt.appimage`. The downloaded `continuous` assets can
  change; remove their cached files to fetch newer builds. The recipe extracts
  these tools locally so it also works where FUSE is unavailable. It deploys Qt
  libraries, QML imports, and X11/Wayland plugins, including Wayland graphics
  integration, and produces the AppImage directly.
- `just macos` creates `dist/Quiver.app` from `packaging/macos/Info.plist.in`
  and deploys Qt with `macdeployqt` from the Qt installation selected by
  `QMAKE` or the `qmake6`/`qmake` command. Install
  Homebrew FFmpeg and ffprobe on the destination Mac until those tools are bundled.
- `just windows` creates `dist/Quiver-windows-x64.msi` from a folder processed
  by `windeployqt` from the same Qt installation. The MSI installs to Program
  Files, creates a Start menu shortcut, and supports repair, uninstall, and
  upgrades through Windows Installer.

The current red application icon lives at `src/assets/app-icon.png`. Prepared
Windows and macOS icons are in `packaging/icons/`; the `just` recipes do not
regenerate them.

These recipes are local packaging steps, not a release workflow. Validate the
bundles on clean systems before publishing or tagging a release.

The manually triggered `Debug bundles` GitHub Actions workflow runs the three
`just` packaging recipes on native runners and uploads the results as workflow
artifacts. The Linux AppImage and macOS app are wrapped in tar archives to
preserve executable permissions and bundle symlinks.

When Rust dependencies change, regenerate `licenses/third-party.html`:

```sh
cargo about generate --locked --config licenses/about.toml --output-file licenses/third-party.html licenses/about.hbs
```
