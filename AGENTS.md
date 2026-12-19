# Repository Guidelines

## Structure

Quiver is a root-level Rust 2024 crate. `src/main.rs` launches the Qt Quick
desktop app; `src/gui.rs` exposes Rust state and actions to QML through
qtbridge-rust, and `src/qml/Main.qml` defines the interface. `src/lib.rs`
exposes presets, download orchestration, yt-dlp execution, the POT server and
plugin, subtitle conversion, settings, and tool delegation. `Cargo.toml`
declares `quiver` and six `quiver-*` sidecar binary targets. `src/build.rs`
stages or builds sidecars in Cargo's `OUT_DIR`, writes their manifest, and
builds the small public-Qt window-icon bridge in `src/window_icon.cpp`.

`YTSubConverter/`, `bgutil-ytdlp-pot-provider/`, `yt-dlp/`, and `lucide/` are
upstream submodules. Do not edit their sources for Quiver cleanup. Embed only
the Lucide SVGs the interface uses. The GUI reads
`licenses/third-party.html` for its license viewer. See `README.md` for source
build prerequisites and `docs/releasing.md` for release status.

## Build and test

- `cargo build --locked --bins`: build the GUI and prepare available sidecars.
- `cargo run --locked --bin quiver`: run the GUI from a development build.
- `cargo fmt --all -- --check`: check Rust formatting.
- `cargo check --locked --all-targets`: check the crate.
- `cargo test --locked`: run Rust tests.
- `cargo clippy --locked --all-targets --all-features`: run lints.
- `cargo build --release --locked --target TARGET --bins`: build native release
  binaries; this does not package them.

Use stable Rust 1.88 or newer, Qt 6.10 or newer with Qt Base and Declarative
private development headers, Qt Quick/Controls/Dialogs/Layouts/SVG, Qt 6 `qmake`
(or `qmake6` via `QMAKE`), and a native C/C++ toolchain. Sidecar builds also
need uv and the .NET 10 SDK; the build downloads Deno for the POT provider.
uv syncs yt-dlp's locked dependencies with a compatible Python (3.11 or newer),
using an installed interpreter or downloading one. Linux also needs OpenSSL
development headers, `pkg-config`, and the Qt Wayland plugin for Wayland
sessions. Source builds may need network access for sidecars. When Rust
dependencies change,
regenerate the license document with:

```sh
cargo about generate --locked --config licenses/about.toml \
  --output-file licenses/third-party.html licenses/about.hbs
```

## Coding and UI

Use rustfmt and keep Clippy warning-free. Give state one owner and derive
displayed values from it. Keep download logic in Rust application modules,
outside QML. Use Qt Quick Controls and the system palette instead of custom
appearance themes; Qt is the UI layer, not a packaging or download framework.
The public Qt icon bridge is the existing narrow exception to QML-only UI
code. Keep the command preview live as inputs change. Preserve colored,
selectable output and virtualized output and license lists. Prefer the Linux
desktop file chooser portal for path buttons, with a Qt Quick dialog fallback;
use native dialogs on Windows and macOS. Verify Wayland and narrow-window
layouts when UI behavior changes.

## Sidecars

Quiver must not require Python, uv, or a system yt-dlp at runtime. Resolve
`quiver-*` sidecars beside the running executable, with Cargo's staged paths
available for development; keep `QUIVER_YT_DLP_BINARY` as a development
override. Keep `src/build.rs` as the single sidecar build orchestrator and
stage generated files in `OUT_DIR`. Required sidecars must be present in
release builds. Windows and Linux use FFmpeg and ffprobe sidecars; macOS
delegates those names to Homebrew and must report a clear missing-tool error.

## CI, releases, and changes

GitHub Actions builds and tests Linux x86_64, Windows x64, and experimental
macOS arm64 on native runners. Release packaging is deferred: there is no
archive, signing, cargo-binstall, or crates.io publishing workflow. Do not
tag a new release until packaging and installation have been designed and
tested; consult `docs/releasing.md`.

Keep commits short, imperative, and capitalized. In pull requests, describe
user-visible changes, validation commands, and sidecar or submodule impact.
Preserve all four upstream submodules unless the task targets them.
