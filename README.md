# Quiver

![](./Screenshots/Screenshot.png)

Quiver is a Qt Quick interface for `yt-dlp`. Paste a URL, choose one of eight
presets, review the command preview, and start a download without writing a
`yt-dlp` command by hand.

## Features

- Eight presets for YouTube or general sites, video or audio, with or without cookies.
- Editable save directory and cookies file, with saved paths reused between runs.
- Location pickers using the desktop portal on Linux when available, with a Qt
  dialog fallback, and native dialogs on Windows and macOS.
- Automatic command preview, colored streaming output, and download cancellation.
- Optional advanced subtitle conversion for YouTube video downloads.
- A virtualized viewer for third-party license notices.
- Qt Quick Controls that follow the operating system's appearance.
- Sidecars for `yt-dlp`, Deno, the POT provider, and YTSubConverter. FFmpeg and
  ffprobe are staged alongside Quiver on Windows and Linux; macOS uses Homebrew tools.

## Availability

GUI builds currently target Linux x86_64 and Windows x64. macOS arm64 support is
experimental. Release packaging is being redesigned, so there is no current
installer or archive for this version. Build from source to try it now.

## Use

Run `quiver`, paste a URL, and select a preset. The preview updates as you edit
the URL, preset, save directory, or cookies path. Use the location buttons to
choose paths, or type them directly. Click **Download** to start, and **Cancel**
to stop an active download. The output panel follows new lines until you scroll
back. The **Licenses** button opens the third-party notices.

The advanced subtitle pipeline applies to YouTube video presets. It downloads
YouTube `srv3` subtitles, converts them with YTSubConverter, then remuxes the
result using FFmpeg.

## Build from source

Clone the repository with its submodules:

```sh
git clone --recurse-submodules https://github.com/VinVel/Quiver.git
cd Quiver
```

Building requires stable Rust (1.88 or newer), a C++ toolchain, Qt 6.10 or
newer with Qt Base private development headers, Qt Quick, Qt Quick Controls,
Qt Quick Dialogs, Qt SVG, and `qmake6` in `PATH`. The sidecar build also requires
[uv](https://docs.astral.sh/uv/), Node.js 24 and npm (see `.node-version`),
and the .NET 10 SDK. uv obtains the Python 3.11 version in `.python-version`
when building the yt-dlp sidecar. Linux additionally needs OpenSSL development
headers and `pkg-config`; a Wayland session needs the Qt Wayland plugin.

On [Fedora 44 or newer](https://packages.fedoraproject.org/pkgs/nodejs24/nodejs24-bin/):

```sh
sudo dnf install rust cargo gcc-c++ make pkgconf-pkg-config openssl-devel \
  qt6-qtbase-devel qt6-qtbase-private-devel qt6-qtdeclarative-devel \
  qt6-qtsvg qt6-qtwayland nodejs24 nodejs24-bin nodejs24-npm \
  nodejs24-npm-bin uv dotnet-sdk-10.0
```

On [Ubuntu 26.04](https://packages.ubuntu.com/resolute/qt6-base-dev) (with
Universe enabled) or [Debian testing (forky)](https://packages.debian.org/forky/qt6-base-dev):

```sh
sudo apt install rustc cargo build-essential pkgconf libssl-dev \
  qt6-base-dev qt6-base-private-dev qt6-declarative-dev qt6-svg-dev \
  qt6-svg-plugins qt6-wayland qml6-module-qtquick \
  qml6-module-qtquick-controls qml6-module-qtquick-layouts \
  qml6-module-qtquick-dialogs
case "$(. /etc/os-release; printf '%s' "$ID")" in
  ubuntu) sudo apt install dotnet-sdk-10.0 ;;
  debian) sudo apt install nodejs npm ;;
esac
```

Ubuntu 26.04's `nodejs` package is Node.js 22, so install Node.js 24 and npm
separately. Install [uv](https://docs.astral.sh/uv/getting-started/installation/)
separately as well. Debian testing needs [.NET 10 installed outside apt](https://learn.microsoft.com/en-us/dotnet/core/install/linux-scripted-manual)
because Microsoft's [Debian package feed](https://learn.microsoft.com/en-us/dotnet/core/install/linux-debian?tabs=dotnet10)
only covers Debian 12 and 13.
Debian 13 ships Qt older than 6.10, so this apt setup does not apply to it.
Linux location browsing uses the desktop file chooser portal when available
and falls back to Qt's dialog when it is not.

The build script prepares the sidecars and may download upstream tools.

```sh
cargo build --locked --bins
cargo run --locked --bin quiver
```

On macOS, install FFmpeg and ffprobe with Homebrew:

```sh
brew install ffmpeg
```

For local development, `QUIVER_YT_DLP_BINARY` can point to a custom yt-dlp
executable. Normal runs resolve the sidecars beside the `quiver` executable.
Python, uv, and a system yt-dlp are not required at runtime.

Run the project checks with:

```sh
cargo fmt --all -- --check
cargo check --locked --all-targets
cargo test --locked
cargo clippy --locked --all-targets --all-features
```

See [the release guide](docs/releasing.md) for the current release status.

## Licenses

Quiver is licensed under GPL-3.0-or-later; see [LICENSE](LICENSE). The GUI's
license viewer displays [Rust crate license notices](licenses/third-party.html).
Those notices include qtbridge-rust's LGPL-3.0-only terms.
The build uses the [yt-dlp](https://github.com/yt-dlp/yt-dlp),
[bgutil POT provider](https://github.com/Brainicism/bgutil-ytdlp-pot-provider),
[YTSubConverter](https://github.com/arcusmaximus/YTSubConverter), and
[Lucide](https://github.com/lucide-icons/lucide) submodules. Each tool and icon
retains its own license.
