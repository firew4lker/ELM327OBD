#!/usr/bin/env bash
# Builds release packages into dist/:
#   Linux:   elm327obd-<version>-linux-x64.tar.gz (bundle + install.sh)
#            elm327obd-<version>-linux-x64.run    (single-file executable)
#   Arch:    elm327obd-<version>-1-x86_64.pkg.tar.zst (needs the Linux tarball)
#   AppImage: elm327obd-<version>-x86_64.AppImage (needs appimagetool)
#   Android: elm327obd-<version>-<abi>.apk (one per CPU type)
# Usage: tool/package.sh [linux] [arch] [appimage] [android]   (default: linux android)
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(sed -n 's/^version: \([^+]*\).*/\1/p' pubspec.yaml)
TARGETS=("${@:-linux android}")
mkdir -p dist

if [[ " ${TARGETS[*]} " == *" linux "* ]]; then
  flutter build linux --release
  STAGE=$(mktemp -d)/elm327obd-$VERSION
  mkdir -p "$STAGE"
  cp -r build/linux/x64/release/bundle "$STAGE/bundle"
  cp linux/packaging/elm327obd.desktop linux/packaging/elm327obd.png linux/packaging/install.sh LICENSE "$STAGE/"
  chmod +x "$STAGE/install.sh"
  tar -C "$(dirname "$STAGE")" -czf "dist/elm327obd-$VERSION-linux-x64.tar.gz" "$(basename "$STAGE")"
  echo "dist/elm327obd-$VERSION-linux-x64.tar.gz"

  # Single-file executable: shell header + gzipped bundle.
  PAYLOAD=$(mktemp)
  tar -C build/linux/x64/release/bundle -czf "$PAYLOAD" .
  HASH=$(sha256sum "$PAYLOAD" | cut -c1-12)
  RUN="dist/elm327obd-$VERSION-linux-x64.run"
  sed -e "s/@VERSION@/$VERSION/g" -e "s/@HASH@/$HASH/g" linux/packaging/selfextract_header.sh > "$RUN"
  cat "$PAYLOAD" >> "$RUN"
  chmod +x "$RUN"
  rm -f "$PAYLOAD"
  echo "$RUN"
fi

if [[ " ${TARGETS[*]} " == *" arch "* ]]; then
  # Arch package from the Linux tarball (built above, or earlier).
  TARBALL="dist/elm327obd-$VERSION-linux-x64.tar.gz"
  [[ -f "$TARBALL" ]] || { echo "Build the Linux package first: tool/package.sh linux arch" >&2; exit 1; }
  WORK=$(mktemp -d)
  cp "$TARBALL" packaging/arch/elm327obd.install "$WORK/"
  sed -e "s/@VERSION@/$VERSION/" -e "s/@SHA256@/$(sha256sum "$TARBALL" | cut -d' ' -f1)/" \
    packaging/arch/PKGBUILD > "$WORK/PKGBUILD"
  (cd "$WORK" && makepkg -f --nodeps --noconfirm >/dev/null)
  cp "$WORK"/elm327obd-"$VERSION"-*.pkg.tar.zst dist/
  rm -rf "$WORK"
  ls dist/elm327obd-"$VERSION"-*.pkg.tar.zst
fi

if [[ " ${TARGETS[*]} " == *" appimage "* ]]; then
  # AppDir from the release bundle, then appimagetool (if installed).
  [[ -d build/linux/x64/release/bundle ]] || flutter build linux --release
  APPDIR=build/appimage/ELM327_OBD.AppDir
  rm -rf "$APPDIR" && mkdir -p "$APPDIR/usr/lib/elm327obd" "$APPDIR/usr/share/applications" \
    "$APPDIR/usr/share/icons/hicolor/256x256/apps" "$APPDIR/usr/share/metainfo"
  cp -a build/linux/x64/release/bundle/. "$APPDIR/usr/lib/elm327obd/"
  install -Dm644 LICENSE "$APPDIR/usr/share/licenses/elm327obd/LICENSE"
  install -m755 packaging/appimage/AppRun "$APPDIR/AppRun"
  sed 's|@EXEC@|elm327obd|' linux/packaging/elm327obd.desktop > "$APPDIR/elm327obd.desktop"
  cp "$APPDIR/elm327obd.desktop" "$APPDIR/usr/share/applications/"
  cp linux/packaging/elm327obd.png "$APPDIR/elm327obd.png"
  cp linux/packaging/elm327obd.png "$APPDIR/usr/share/icons/hicolor/256x256/apps/"
  ln -sf elm327obd.png "$APPDIR/.DirIcon"
  sed -e "s/@VERSION@/$VERSION/" -e "s/@DATE@/$(date +%F)/" packaging/appimage/com.example.elm327obd.appdata.xml \
    > "$APPDIR/usr/share/metainfo/com.example.elm327obd.appdata.xml"
  # APPIMAGETOOL=/path/to/appimagetool overrides the one on PATH.
  TOOL="${APPIMAGETOOL:-$(command -v appimagetool || true)}"
  if [[ -n "$TOOL" ]]; then
    # Extract-and-run: works without FUSE.
    ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 "$TOOL" --no-appstream "$APPDIR" "dist/elm327obd-$VERSION-x86_64.AppImage"
    echo "dist/elm327obd-$VERSION-x86_64.AppImage"
  else
    echo "AppDir ready at $APPDIR (run $APPDIR/AppRun to try it)."
    echo "Install appimagetool to make the AppImage, e.g.: yay -S appimagetool-bin" >&2
  fi
fi

if [[ " ${TARGETS[*]} " == *" android "* ]]; then
  flutter build apk --release --split-per-abi
  for f in build/app/outputs/flutter-apk/app-*-release.apk; do
    abi=$(basename "$f" | sed 's/app-\(.*\)-release.apk/\1/')
    cp "$f" "dist/elm327obd-$VERSION-$abi.apk"
    echo "dist/elm327obd-$VERSION-$abi.apk"
  done
fi
