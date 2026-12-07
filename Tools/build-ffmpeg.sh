#!/bin/bash
# Builds the part of FFmpeg that Reel Plozz needs (LGPL 2.1+, no GPL code, no network code), for
# macOS on Apple silicon and Intel, then joins the two into universal static libraries.
# Same options and Dolby Vision patch as Reel (github.com/bjartureinars/reel, Tools/build-ffmpeg.sh).
#
#   bash Tools/build-ffmpeg.sh
set -euo pipefail

VERSION="8.1.3"
SHA256="7138d28c96d9d3e3af4ee3d8cad72741f8ffb40da90c1112235dea3ecd3178a3"
VENDOR="$HOME/Developer/ReelPlozzMac/vendor"
ARCHIVE="$VENDOR/ffmpeg-$VERSION.tar.xz"
SOURCE="$VENDOR/ffmpeg-$VERSION-source"
OUT="$VENDOR/ffmpeg"
mkdir -p "$VENDOR"

[[ -f "$ARCHIVE" ]] || curl -fL -o "$ARCHIVE" "https://ffmpeg.org/releases/ffmpeg-$VERSION.tar.xz"
echo "$SHA256  $ARCHIVE" | shasum -a 256 -c -
if [[ ! -x "$SOURCE/configure" ]]; then
    mkdir -p "$SOURCE"
    tar -xJf "$ARCHIVE" -C "$SOURCE" --strip-components 1
fi
PATCH="$(cd "$(dirname "$0")" && pwd)/ffmpeg-dovi-p81.patch"
grep -q "to_p81" "$SOURCE/libavcodec/bsf/dovi_rpu.c" || patch -d "$SOURCE" -p1 < "$PATCH"

OPTIONS=(
    --disable-everything --disable-autodetect --disable-programs --disable-doc --disable-debug
    --disable-network --disable-avdevice --disable-avfilter --disable-swscale --disable-x86asm
    --enable-static --disable-shared --enable-pic --enable-zlib --enable-iconv
    --enable-demuxer=matroska,mov,mpegts,mpegps,avi,asf,srt,ass
    --enable-muxer=mp4,mov
    --enable-decoder=h264,hevc,dca,truehd,mlp,ac3,eac3,aac,aac_latm,flac,alac,opus,vorbis,mp1,mp2,mp3,wmav1,wmav2,wmapro
    --enable-decoder=pcm_bluray,pcm_dvd,pcm_s16le,pcm_s16be,pcm_s24le,pcm_s24be,pcm_s32le,pcm_f32le
    --enable-decoder=pgssub,dvdsub,subrip,srt,ass,ssa,mov_text,webvtt
    --enable-encoder=alac
    --enable-parser=h264,hevc,av1,dca,mlp,ac3,aac,aac_latm,flac,mpegaudio,opus,vorbis,mpegvideo,vc1,mpeg4video
    --enable-bsf=extract_extradata,aac_adtstoasc,h264_mp4toannexb,hevc_mp4toannexb,eac3_core,dovi_rpu,null
)

root="$(xcrun --sdk macosx --show-sdk-path)"
for arch in arm64 x86_64; do
    work="$VENDOR/ffmpeg-$VERSION-build/$arch"
    flags="-target $arch-apple-macos15.0 -isysroot $root"
    mkdir -p "$work"; cd "$work"
    "$SOURCE/configure" --prefix="$OUT/$arch" --arch="$arch" --target-os=darwin --enable-cross-compile \
        --cc="$(xcrun --sdk macosx --find clang)" --sysroot="$root" \
        --extra-cflags="$flags" --extra-ldflags="$flags" "${OPTIONS[@]}" > configure.log
    grep -i "^License:" configure.log
    make -j"$(sysctl -n hw.ncpu)" > make.log 2>&1
    make install > install.log 2>&1
done

rm -rf "$OUT/universal"; mkdir -p "$OUT/universal/lib"
cp -R "$OUT/arm64/include" "$OUT/universal/include"
for lib in "$OUT"/arm64/lib/*.a; do
    lipo -create "$lib" "$OUT/x86_64/lib/$(basename "$lib")" -output "$OUT/universal/lib/$(basename "$lib")"
done
cp "$SOURCE/COPYING.LGPLv2.1" "$OUT/COPYING.LGPLv2.1"
lipo -info "$OUT/universal/lib/libavcodec.a"
echo "FFMPEG-RESULT=ok"
