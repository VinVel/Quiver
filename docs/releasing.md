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

When Rust dependencies change, regenerate `licenses/third-party.html`:

```sh
cargo about generate --locked --config licenses/about.toml --output-file licenses/third-party.html licenses/about.hbs
```
