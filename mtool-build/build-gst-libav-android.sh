#!/bin/bash
# Cross-build gst-libav for the Winlator imagefs (bionic aarch64) without meson.
# usage: build-gst-libav.sh <git-ref> <out-dir>
set -euo pipefail
REF=$1
OUT=$2
rm -rf "$OUT" && mkdir -p "$OUT/src" "$OUT/obj" "$OUT/gen/libavutil"
ROOT=/root/gst-libav-build
NDK=/root/Android/Sdk/ndk/27.3.13750724
CC=$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android24-clang
TX=/root/termuxfs/aarch64/data/data/com.termux/files/usr
FF=$ROOT/ffmpeg-7.1.1
GST=$ROOT/gstreamer-1.26.1
GSTPB=$ROOT/gst-plugins-base-1.26.1
LIBS=$ROOT/imagefs/usr/lib

# The plugin descriptor takes its version from gstversion.h; a 1.28 header
# makes the 1.26 core refuse to load the plugin. Use the 1.26.1 headers and
# take only build-generated ones (gstconfig.h, *-enumtypes.h) from termux.
mkdir -p "$OUT/gen/gst/pbutils"
sed -e 's/@GST_VERSION_MAJOR@/1/' -e 's/@GST_VERSION_MINOR@/26/' \
    -e 's/@GST_VERSION_MICRO@/1/' -e 's/@GST_VERSION_NANO@/0/' \
    "$GST/gst/gstversion.h.in" > "$OUT/gen/gst/gstversion.h"
sed -e 's/@PACKAGE_VERSION_MAJOR@/1/' -e 's/@PACKAGE_VERSION_MINOR@/26/' \
    -e 's/@PACKAGE_VERSION_MICRO@/1/' -e 's/@PACKAGE_VERSION_NANO@/0/' \
    "$GSTPB/gst-libs/gst/pbutils/gstpluginsbaseversion.h.in" > "$OUT/gen/gst/pbutils/gstpluginsbaseversion.h"

git -C $ROOT/gstreamer archive "$REF" subprojects/gst-libav | tar -x -C "$OUT/src"
SRC=$OUT/src/subprojects/gst-libav

cat > "$OUT/gen/config.h" <<'EOF'
#define GST_API_VERSION "1.0"
#define GST_LICENSE "LGPL"
#define GST_PACKAGE_NAME "GStreamer FFMPEG Plug-ins source release"
#define GST_PACKAGE_ORIGIN "Unknown package origin"
#define GST_PACKAGE_RELEASE_DATETIME "2025-04-24"
#define LIBAV_SOURCE "system install"
#define PACKAGE "gst-libav"
#define PACKAGE_VERSION "1.26.1"
#define HAVE_UNISTD_H 1
EOF

cat > "$OUT/gen/libavutil/avconfig.h" <<'EOF'
#ifndef AVUTIL_AVCONFIG_H
#define AVUTIL_AVCONFIG_H
#define AV_HAVE_BIGENDIAN 0
#define AV_HAVE_FAST_UNALIGNED 1
#endif
EOF
echo '#define FFMPEG_VERSION "7.1.1"' > "$OUT/gen/libavutil/ffversion.h"

CFLAGS=(
  -O2 -g0 -fPIC -fvisibility=hidden -fno-strict-aliasing -std=gnu99
  -DHAVE_CONFIG_H
  -DGLIB_VERSION_MIN_REQUIRED=GLIB_VERSION_2_84
  -DGLIB_VERSION_MAX_ALLOWED=GLIB_VERSION_2_84
  -I"$OUT/gen" -I"$SRC"
  -I"$GST" -I"$GST/libs" -I"$GSTPB/gst-libs"
  -I"$TX/include/gstreamer-1.0"
  -I"$TX/include/glib-2.0" -I"$TX/lib/glib-2.0/include"
  -I"$FF"
  -Wno-deprecated-declarations
)

objs=()
for f in gstav gstavprotocol gstavcodecmap gstavutils gstavaudenc gstavvidenc \
         gstavauddec gstavviddec gstavcfg gstavdemux gstavmux gstavdeinterlace gstavvidcmp; do
  "$CC" "${CFLAGS[@]}" -c "$SRC/ext/libav/$f.c" -o "$OUT/obj/$f.o" &
  objs+=("$OUT/obj/$f.o")
done
wait

"$CC" -shared -o "$OUT/libgstlibav.so" "${objs[@]}" \
  -Wl,--no-undefined -Wl,-z,defs -Wl,--build-id=sha1 \
  -Wl,-soname,libgstlibav.so \
  -Wl,-rpath,/data/data/com.termux/files/usr/lib:/data/data/com.winlator/files/imagefs/usr/lib \
  -L"$LIBS" -lgstvideo-1.0 -lgstaudio-1.0 -lgstpbutils-1.0 -lgstbase-1.0 -lgstreamer-1.0 \
  -lgobject-2.0 -lglib-2.0 -lavfilter -lavformat -lavcodec -lavutil -lm

"$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip" --strip-unneeded -o "$OUT/libgstlibav.stripped.so" "$OUT/libgstlibav.so"
ls -l "$OUT"/*.so
