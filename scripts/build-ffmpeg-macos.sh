#!/bin/bash
# The Media Studio engine for Apple Silicon: LGPL FFmpeg with the same abilities as the Windows engine
# (libopenh264 video, AAC, ass captions, drawtext, png, silencedetect, xfade), built from the official
# sources on GitHub Actions (.github/workflows/build.yml). Nobody trustworthy publishes such a build for the Mac;
# the few on GitHub come from one-person repositories (searched 14. 12. 2026).
#
# Every library is linked in statically; the programs need only macOS itself (checked below with
# otool). No network protocols, no GPL parts. Output in $1 (default ./ffmpeg-macos):
#   ffmpeg-<version>-macos-arm64-lgpl.zip   ffmpeg + ffprobe + licences + SOURCES.txt
#   ffmpeg-<version>-macos-arm64-sources.zip the exact source archives (LGPL: offer the source)
#   SHA256SUMS
set -euo pipefail

FFMPEG=8.1.4
FREETYPE=2.14.3
FRIBIDI=1.0.18
HARFBUZZ=15.2.0
LIBASS=0.17.5
OPENH264=2.7.0

REPO=$PWD
OUT=${1:-$PWD/ffmpeg-macos}
WORK=$(mktemp -d)
PREFIX=$WORK/prefix
SRC=$WORK/src
mkdir -p "$PREFIX" "$SRC" "$OUT"
OUT=$(cd "$OUT" && pwd)

# Build tools only; nothing from Homebrew is linked (pkg-config sees only $PREFIX).
brew install nasm pkg-config meson ninja >/dev/null
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_PATH=""
export MACOSX_DEPLOYMENT_TARGET=12.0
export CFLAGS="-O2 -arch arm64 -mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET"
export CXXFLAGS="$CFLAGS"
export LDFLAGS="-arch arm64 -mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET"
JOBS=$(sysctl -n hw.ncpu)

fetch() { # url file
  curl -fsSL --retry 3 "$1" -o "$SRC/$2"
  tar -xf "$SRC/$2" -C "$WORK"
}
fetch "https://download.savannah.gnu.org/releases/freetype/freetype-$FREETYPE.tar.xz" "freetype-$FREETYPE.tar.xz"
fetch "https://github.com/fribidi/fribidi/releases/download/v$FRIBIDI/fribidi-$FRIBIDI.tar.xz" "fribidi-$FRIBIDI.tar.xz"
fetch "https://github.com/harfbuzz/harfbuzz/releases/download/$HARFBUZZ/harfbuzz-$HARFBUZZ.tar.xz" "harfbuzz-$HARFBUZZ.tar.xz"
fetch "https://github.com/libass/libass/releases/download/$LIBASS/libass-$LIBASS.tar.xz" "libass-$LIBASS.tar.xz"
fetch "https://github.com/cisco/openh264/archive/refs/tags/v$OPENH264.tar.gz" "openh264-$OPENH264.tar.gz"
fetch "https://ffmpeg.org/releases/ffmpeg-$FFMPEG.tar.xz" "ffmpeg-$FFMPEG.tar.xz"

meson_static() { # dir options...
  local dir=$1; shift
  (cd "$WORK/$dir" && meson setup build --prefix="$PREFIX" --libdir=lib --buildtype=release \
    --default-library=static "$@" && ninja -C build -j"$JOBS" && ninja -C build install)
}

echo "== freetype $FREETYPE"
(cd "$WORK/freetype-$FREETYPE" && ./configure --prefix="$PREFIX" --enable-static --disable-shared \
  --without-harfbuzz --without-png --without-zlib --without-bzip2 --without-brotli && make -j"$JOBS" && make install)

echo "== fribidi $FRIBIDI"
meson_static "fribidi-$FRIBIDI" -Ddocs=false -Dtests=false -Dbin=false

echo "== harfbuzz $HARFBUZZ"
meson_static "harfbuzz-$HARFBUZZ" -Dfreetype=enabled -Dglib=disabled -Dgobject=disabled -Dcairo=disabled \
  -Dicu=disabled -Dchafa=disabled -Dtests=disabled -Ddocs=disabled -Dutilities=disabled -Dintrospection=disabled

echo "== libass $LIBASS"
(cd "$WORK/libass-$LIBASS" && ./configure --prefix="$PREFIX" --enable-static --disable-shared \
  --disable-fontconfig --disable-libunibreak --disable-require-system-font-provider && make -j"$JOBS" && make install)

echo "== openh264 $OPENH264"
(cd "$WORK/openh264-$OPENH264" && make -j"$JOBS" OS=darwin ARCH=arm64 PREFIX="$PREFIX" install-static)

echo "== ffmpeg $FFMPEG"
(cd "$WORK/ffmpeg-$FFMPEG" && ./configure --prefix="$PREFIX" --pkg-config-flags=--static \
  --disable-autodetect --disable-debug --disable-doc --disable-ffplay --disable-network \
  --enable-zlib --enable-videotoolbox --enable-audiotoolbox \
  --enable-libass --enable-libfreetype --enable-libharfbuzz --enable-libfribidi --enable-libopenh264 \
  --extra-cflags="$CFLAGS -I$PREFIX/include" \
  --extra-ldflags="$LDFLAGS -L$PREFIX/lib -framework CoreText -framework CoreFoundation -framework CoreGraphics" \
  --extra-libs="-lc++" && make -j"$JOBS" && make install)

BIN=$PREFIX/bin
echo "== checks"
# Only macOS's own libraries may be loaded: a Homebrew or build path would break on users' Macs.
for program in ffmpeg ffprobe; do
  otool -L "$BIN/$program"
  if otool -L "$BIN/$program" | tail -n +2 | grep -v -E '^\s+(/usr/lib/|/System/Library/)'; then
    echo "$program links a library outside macOS" >&2; exit 1
  fi
done
config=$("$BIN/ffmpeg" -hide_banner -buildconf)
if grep -q -- '--enable-gpl\|--enable-nonfree' <<<"$config"; then echo "not an LGPL build" >&2; exit 1; fi
"$BIN/ffmpeg" -hide_banner -L | head -3
for need in libopenh264 aac png; do "$BIN/ffmpeg" -hide_banner -encoders | grep -q " $need " || { echo "missing encoder $need" >&2; exit 1; }; done
for need in ass subtitles drawtext silencedetect xfade overlay scale; do "$BIN/ffmpeg" -hide_banner -filters | grep -q " $need " || { echo "missing filter $need" >&2; exit 1; }; done

# What the Media Studio does: a clip with sound, captions burnt in, a title, a picture.
T=$WORK/smoke; mkdir -p "$T/fonts"; cd "$T"
font=$(ls /System/Library/Fonts/Supplemental/Arial.ttf /System/Library/Fonts/Helvetica.ttc 2>/dev/null | head -1)
cp "$font" fonts/font.ttf; cp "$font" font.ttf
printf '[Script Info]\nScriptType: v4.00+\nPlayResX: 320\nPlayResY: 180\n\n[V4+ Styles]\nFormat: Name, Fontname, Fontsize, PrimaryColour, OutlineColour, BorderStyle, Outline, Alignment\nStyle: Default,Arial,24,&H00FFFFFF,&H00000000,1,2,2\n\n[Events]\nFormat: Layer, Start, End, Style, Text\nDialogue: 0,0:00:00.00,0:00:02.00,Default,Příliš žluťoučký kůň\n' > captions.ass
printf 'Úvodní titulek' > title.txt
"$BIN/ffmpeg" -hide_banner -v error -f lavfi -i testsrc2=s=320x180:r=30:d=2 -f lavfi -i "sine=f=440:d=2" \
  -vf "ass=captions.ass:fontsdir=fonts,drawtext=fontfile=font.ttf:textfile=title.txt:expansion=none:fontsize=20:fontcolor=white:x=10:y=10" \
  -c:v libopenh264 -b:v 1M -pix_fmt yuv420p -c:a aac -b:a 128k -shortest clip.mp4
"$BIN/ffmpeg" -hide_banner -v error -i clip.mp4 -af silencedetect=n=-30dB:d=0.3 -f null -
"$BIN/ffmpeg" -hide_banner -v error -ss 1 -i clip.mp4 -frames:v 1 picture.png
"$BIN/ffprobe" -v error -show_entries stream=codec_name -of csv=p=0 clip.mp4 | tee probe.txt
grep -q h264 probe.txt && grep -q aac probe.txt && test -s picture.png
echo "smoke test OK"

echo "== package"
NAME=ffmpeg-$FFMPEG-macos-arm64
PKG=$WORK/$NAME; mkdir -p "$PKG/bin" "$PKG/licenses"
cp "$BIN/ffmpeg" "$BIN/ffprobe" "$PKG/bin/"
cp "$WORK/ffmpeg-$FFMPEG/COPYING.LGPLv2.1" "$PKG/licenses/FFmpeg-COPYING.LGPLv2.1.txt"
cp "$WORK/freetype-$FREETYPE/LICENSE.TXT" "$PKG/licenses/freetype-LICENSE.txt"
cp "$WORK/fribidi-$FRIBIDI/COPYING" "$PKG/licenses/fribidi-COPYING.txt"
cp "$WORK/harfbuzz-$HARFBUZZ/COPYING" "$PKG/licenses/harfbuzz-COPYING.txt"
cp "$WORK/libass-$LIBASS/COPYING" "$PKG/licenses/libass-COPYING.txt"
cp "$WORK/openh264-$OPENH264/LICENSE" "$PKG/licenses/openh264-LICENSE.txt"
{
  echo "Syniru Media Studio engine for macOS (Apple Silicon), built by scripts/build-ffmpeg-macos.sh"
  echo "FFmpeg $FFMPEG (LGPL 2.1 or later), freetype $FREETYPE, fribidi $FRIBIDI, harfbuzz $HARFBUZZ, libass $LIBASS, openh264 $OPENH264"
  echo "Sources: $NAME-sources.zip next to this archive, or the official addresses in the build script."
  echo
  echo "$config"
} > "$PKG/SOURCES.txt"
(cd "$WORK" && zip -qry "$OUT/$NAME-lgpl.zip" "$NAME")
(cd "$SRC" && zip -qr "$OUT/$NAME-sources.zip" .)
cp "$REPO/scripts/build-ffmpeg-macos.sh" "$OUT/"
(cd "$OUT" && shasum -a 256 "$NAME-lgpl.zip" "$NAME-sources.zip" | tee SHA256SUMS)
(cd "$PKG" && shasum -a 256 bin/ffmpeg bin/ffprobe | tee -a "$OUT/SHA256SUMS")
ls -l "$OUT"
