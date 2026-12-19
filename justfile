[linux]
set shell := ["bash", "-eu", "-o", "pipefail", "-c"]

[macos]
set shell := ["zsh", "-eu", "-o", "pipefail", "-c"]

[unix]
set tempdir := "/tmp"

[windows]
set shell := ["powershell.exe", "-NoProfile", "-Command"]

# Build the GUI and all sidecar targets on the native platform.
build:
    cargo build --release --locked --bins

# Package an AppImage on Linux. Deployment tools are downloaded on first use.
[linux]
linux: build
    #!/usr/bin/env bash
    set -euo pipefail
    downloads="$PWD/target/bundle/tools/downloads"
    mkdir -p "$downloads"
    linuxdeploy_image="${LINUXDEPLOY_APPIMAGE:-${LINUXDEPLOY_DIR:+$LINUXDEPLOY_DIR/linuxdeploy.appimage}}"
    qt_image="${LINUXDEPLOY_QT_APPIMAGE:-${LINUXDEPLOY_DIR:+$LINUXDEPLOY_DIR/linuxdeploypluginqt.appimage}}"
    if [ -z "$linuxdeploy_image" ]; then
        linuxdeploy_image="$downloads/linuxdeploy-x86_64.AppImage"
        if [ ! -s "$linuxdeploy_image" ]; then
            curl --fail --location --retry 3 --silent --show-error --output "$linuxdeploy_image.tmp" \
                https://github.com/linuxdeploy/linuxdeploy/releases/download/continuous/linuxdeploy-x86_64.AppImage
            mv "$linuxdeploy_image.tmp" "$linuxdeploy_image"
            chmod +x "$linuxdeploy_image"
        fi
    fi
    if [ -z "$qt_image" ]; then
        qt_image="$downloads/linuxdeploy-plugin-qt-x86_64.AppImage"
        if [ ! -s "$qt_image" ]; then
            curl --fail --location --retry 3 --silent --show-error --output "$qt_image.tmp" \
                https://github.com/linuxdeploy/linuxdeploy-plugin-qt/releases/download/continuous/linuxdeploy-plugin-qt-x86_64.AppImage
            mv "$qt_image.tmp" "$qt_image"
            chmod +x "$qt_image"
        fi
    fi
    for image in "$linuxdeploy_image" "$qt_image"; do
        test -x "$image" || { echo "Missing or non-executable AppImage: $image" >&2; exit 1; }
    done
    linuxdeploy_image=$(realpath "$linuxdeploy_image")
    qt_image=$(realpath "$qt_image")
    if [ "${TERM:-dumb}" = dumb ]; then export TERM=xterm; fi
    version=$(cargo metadata --no-deps --format-version 1 | jq -er '.packages[] | select(.name == "quiver") | .version')
    appdir="$PWD/target/release/bundle/appimage/Quiver.AppDir"
    rm -rf "$appdir"
    mkdir -p "$appdir/usr/bin"
    cp target/release/quiver "$appdir/usr/bin/"
    desktop="$PWD/packaging/linux/quiver.desktop"
    icon="$PWD/src/assets/app-icon.png"
    manifest=$(find target/release -type f -name sidecar-manifest.json -print -quit)
    test -n "$manifest" || { echo 'Cargo sidecar manifest is missing' >&2; exit 1; }
    jq -r '.sidecars[] | select(.source == "staged") | .path' "$manifest" |
        while IFS= read -r source; do cp "$source" "$appdir/usr/bin/"; done
    mkdir -p target/bundle/tools/linuxdeploy target/bundle/tools/qt target/bundle/tools/bin
    extract_tool() {
        local image="$1" directory="$2" hash previous
        hash=$(sha256sum "$image" | cut -d' ' -f1)
        previous=$(cat "$directory/source.sha256" 2>/dev/null || true)
        if [ "$hash" != "$previous" ] || [ ! -e "$directory/squashfs-root/AppRun" ]; then
            rm -rf "$directory/squashfs-root"
            (cd "$directory" && "$image" --appimage-extract >/dev/null)
            printf '%s\n' "$hash" > "$directory/source.sha256"
        fi
    }
    extract_tool "$linuxdeploy_image" target/bundle/tools/linuxdeploy
    extract_tool "$qt_image" target/bundle/tools/qt
    printf '#!/bin/sh\nexec "%s" "$@"\n' "$PWD/target/bundle/tools/qt/squashfs-root/AppRun" > target/bundle/tools/bin/linuxdeploy-plugin-qt
    chmod +x target/bundle/tools/bin/linuxdeploy-plugin-qt
    export PATH="$PWD/target/bundle/tools/bin:$PATH"
    export QMAKE="${QMAKE:-$(command -v qmake6)}"
    export QML_SOURCES_PATHS="$PWD/src/qml"
    export NO_STRIP=1
    export EXTRA_QT_MODULES=waylandcompositor
    qt_plugins=$("$QMAKE" -query QT_INSTALL_PLUGINS)
    extra_platform_plugins=()
    has_wayland=0
    for candidate in libqwayland.so libqwayland-egl.so libqwayland-generic.so libqoffscreen.so; do
        if [ -f "$qt_plugins/platforms/$candidate" ]; then
            extra_platform_plugins+=("$candidate")
            if [[ "$candidate" == libqwayland* ]]; then has_wayland=1; fi
        fi
    done
    if [ "$has_wayland" -eq 0 ]; then
        echo "No Qt Wayland platform plugin found under $qt_plugins/platforms" >&2
        exit 1
    fi
    export EXTRA_PLATFORM_PLUGINS="$(IFS=';'; echo "${extra_platform_plugins[*]}")"
    linuxdeploy="$PWD/target/bundle/tools/linuxdeploy/squashfs-root/AppRun"
    mkdir -p dist
    if ! (cd dist && "$linuxdeploy" --appdir "$appdir" --desktop-file "$desktop" --icon-file "$icon" --icon-filename quiver --deploy-deps-only "$appdir/usr/bin" --plugin qt --output appimage) > target/bundle/linuxdeploy.log 2>&1; then
        tail -n 80 target/bundle/linuxdeploy.log >&2
        exit 1
    fi
    mv -f dist/Quiver-x86_64.AppImage "dist/Quiver-${version}-x86_64.AppImage"
    ls -lh "dist/Quiver-${version}-x86_64.AppImage"

# Bundle a macOS application on a native macOS host.
[macos]
macos: build
    #!/usr/bin/env zsh
    set -euo pipefail
    qmake="${QMAKE:-$(command -v qmake6 || command -v qmake)}"
    qt_bin_dir=$("$qmake" -query QT_INSTALL_BINS)
    macdeployqt="$qt_bin_dir/macdeployqt"
    test -x "$macdeployqt" || { echo "macdeployqt is missing from $qt_bin_dir" >&2; exit 1; }
    if [ "${TERM:-dumb}" = dumb ]; then export TERM=xterm; fi
    version=$(cargo metadata --no-deps --format-version 1 | jq -er '.packages[] | select(.name == "quiver") | .version')
    app="$PWD/target/release/bundle/macos/Quiver.app"
    rm -rf "$app"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    cp target/release/quiver "$app/Contents/MacOS/"
    sed "s/@VERSION@/$version/g" packaging/macos/Info.plist.in > "$app/Contents/Info.plist"
    plutil -lint "$app/Contents/Info.plist"
    cp packaging/icons/quiver.icns "$app/Contents/Resources/Quiver.icns"
    manifest=$(find target/release -type f -name sidecar-manifest.json -print -quit)
    test -n "$manifest" || { echo 'Cargo sidecar manifest is missing' >&2; exit 1; }
    jq -r '.sidecars[] | select(.source == "staged") | .path' "$manifest" |
        while IFS= read -r source; do cp "$source" "$app/Contents/MacOS/"; done
    "$macdeployqt" "$app" -qmldir="$PWD/src/qml"
    mkdir -p dist
    rm -rf dist/Quiver.app
    cp -R "$app" dist/

# Build a Windows installer from a windeployqt-populated directory.
[windows]
[script("powershell.exe", "-NoProfile", "-File")]
windows: build
    $ErrorActionPreference = 'Stop'
    $qmake = if ($env:QMAKE) { $env:QMAKE } else {
        $command = Get-Command qmake6.exe, qmake.exe -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $command) { throw 'Qt qmake was not found; set QMAKE to the Qt build tool' }
        $command.Source
    }
    $qtBinDir = (& $qmake -query QT_INSTALL_BINS).Trim()
    if ($LASTEXITCODE -ne 0) { throw 'Could not query the Qt installation' }
    $windeployqt = Join-Path $qtBinDir 'windeployqt.exe'
    if (-not (Test-Path $windeployqt)) { throw "windeployqt is missing from $qtBinDir" }
    $root = (Get-Location).Path
    $stage = Join-Path $root 'target/release/bundle/windows/Quiver'
    $dist = Join-Path $root 'dist'
    if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
    New-Item -ItemType Directory -Force $stage, $dist | Out-Null
    Copy-Item 'target/release/quiver.exe' (Join-Path $stage 'quiver.exe')
    Copy-Item 'packaging/icons/quiver.ico' (Join-Path $stage 'quiver.ico')
    $manifest = Get-ChildItem 'target/release' -Filter sidecar-manifest.json -Recurse -File | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $manifest) { throw 'Cargo sidecar manifest is missing' }
    $sidecars = (Get-Content $manifest.FullName -Raw | ConvertFrom-Json).sidecars
    foreach ($sidecar in $sidecars) {
        if ($sidecar.source -eq 'staged') {
            Copy-Item $sidecar.path (Join-Path $stage $sidecar.bin)
        }
    }
    & $windeployqt --qmake $qmake --qmldir (Join-Path $root 'src/qml') --dir $stage (Join-Path $stage 'quiver.exe')
    if ($LASTEXITCODE -ne 0) { throw 'windeployqt failed' }
    $wixCommand = Get-Command wix.exe, wix -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $wixCommand) { throw 'WiX was not found on PATH; install the wix .NET tool' }
    $wix = $wixCommand.Source
    $wixVersion = (& $wix --version).Trim()
    $wixVersionMatch = [regex]::Match($wixVersion, '^\d+\.\d+\.\d+')
    if ($LASTEXITCODE -ne 0 -or -not $wixVersionMatch.Success) { throw 'Could not read the WiX version' }
    $wixVersion = $wixVersionMatch.Value
    $version = ((cargo metadata --no-deps --format-version 1 | ConvertFrom-Json).packages | Where-Object name -eq 'quiver' | Select-Object -First 1).version
    if ($LASTEXITCODE -ne 0 -or -not $version) { throw 'Could not read the Quiver version from Cargo metadata' }
    $iconPath = Join-Path $root 'packaging/icons/quiver.ico'
    $licenseRtf = Join-Path $root 'packaging/windows/License.rtf'
    & $wix extension add -g "WixToolset.UI.wixext/$wixVersion"
    if ($LASTEXITCODE -ne 0) { throw 'Could not install the WiX UI extension' }
    & $wix build (Join-Path $root 'packaging/windows/Quiver.wxs') -arch x64 -ext WixToolset.UI.wixext -d "SourceDir=$stage" -d "QuiverVersion=$version" -d "IconPath=$iconPath" -d "LicenseRtf=$licenseRtf" -out (Join-Path $dist 'Quiver-windows-x64.msi')
    if ($LASTEXITCODE -ne 0) { throw 'WiX MSI build failed' }
