#!/usr/bin/env bash

# Builds and installs all packages, or only those given: ./ci-libs.sh ps4|ps5 [PACKAGE]...
# Only downloads the sources, which both consoles share: SRCDEST=FOLDER ./ci-libs.sh download

SCRIPT_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"

# A pattern for package files is empty without a match
shopt -s nullglob

# The folders in packages/, in the order of their dependencies. Also read by ci-repo.py.
PKGS=(sdk libcxx openmp fast_float fmt glm
      zlib zstd bzip2 xz lz4 libminizip libdeflate
      libpng libjpeg-turbo libwebp giflib
      tinyxml2 expat json-c jansson yaml-cpp libiconv libxml2 libconfig libb64
      lexbor libfribidi libpsl libevent file libusb
      openssl libssh libssh2 libsodium libarchive libzip
      curl enet miniupnpc libnatpmp libutp dht
      sqlite libmicrohttpd libmicrodns libnfs libsmb2
      libsamplerate a52dec faad2 libogg libvorbis flac lame mpg123 opus opusfile
      libmad libmodplug libsndfile
      libtheora libmpeg2 libvpx libx264 libyuv
      brotli freetype harfbuzz fontconfig libass dav1d
      lua luajit libquickjs
      ncurses physfs
      vulkan-headers mesa glslang glu glew
      ffmpeg
      SDL3 SDL3_mixer SDL3_ttf SDL3_image SDL3_net
      sdl2-compat SDL2_mixer SDL2_ttf SDL2_image SDL2_net
      imgui openal
      libplacebo mpv rmlui)

case "$1" in
    download)
	DOWNLOAD_ONLY=1
	export PACBREW_PLATFORM=ps5;; # either one will do
    ps4|ps5)
	export PACBREW_PLATFORM=$1;;
    *)
	echo "Usage: $0 download|ps4|ps5 [PACKAGE]..." >&2
	exit 1;;
esac
shift

# Keeps the builds of both consoles apart
export BUILDDIR="${SCRIPT_DIR}/build"

# Use all CPU cores, unless told otherwise
export MAKEFLAGS="${MAKEFLAGS:--j$(nproc)}"

if [ $# -gt 0 ]; then
    PKGS=("$@")
fi

# Download everything before building anything, and try again when a server drops the connection
FAILED=()
for PKG in "${PKGS[@]}"; do
    pushd "${SCRIPT_DIR}/packages/${PKG}" || exit 1
    for DELAY in 10 60 0; do
	makepkg -f --verifysource && break
	[ ${DELAY} -gt 0 ] || FAILED+=("${PKG}")
	sleep ${DELAY}
    done
    popd
done
if [ ${#FAILED[@]} -gt 0 ]; then
    echo "Could not download: ${FAILED[*]}" >&2
    exit 1
fi
[ -z "${DOWNLOAD_ONLY}" ] || exit 0

if [ $# -eq 0 ] && pacman -Qg ${PACBREW_PLATFORM}-dev > /dev/null 2>&1; then
    sudo pacman --noconfirm --remove ${PACBREW_PLATFORM}-dev || exit 1
fi

for PKG in "${PKGS[@]}"; do
    pushd "${SCRIPT_DIR}/packages/${PKG}" || exit 1
    rm -f ./{${PACBREW_PLATFORM},libre-sce}-*.pkg.tar.*
    makepkg -c -f -C || exit 1
    sudo pacman \
	 --config "${SCRIPT_DIR}/pacman.conf" \
	 --noconfirm -U ./{${PACBREW_PLATFORM},libre-sce}-*.pkg.tar.* || exit 1
    popd
done
