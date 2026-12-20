#!/usr/bin/env bash

# Builds and installs all packages, or only those given: ./ci-libs.sh PLATFORM [PACKAGE]...
# Only downloads the sources, which all platforms share: SRCDEST=FOLDER ./ci-libs.sh download

SCRIPT_PATH="$(realpath "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname "${SCRIPT_PATH}")"

# In the order of their dependencies. SDL3 and sdl2-compat are only built when named, as they are for the PS5 only.
PKGS=(sdk openlibm libcxx openmp fast_float fmt glm
      zlib zstd bzip2 xz lz4 libminizip libdeflate
      libpng libjpeg-turbo libwebp giflib
      tinyxml2 expat json-c jansson yaml-cpp libiconv libxml2 libconfig libb64
      lexbor libfribidi libpsl libevent file
      openssl libssh libssh2 libsodium libarchive libzip
      curl enet miniupnpc libnatpmp libutp dht
      sqlite libmicrohttpd libmicrodns libnfs libsmb2
      libsamplerate a52dec faad2 libogg libvorbis flac lame mpg123 opus
      libmad libmodplug libsndfile
      libtheora libmpeg2 libvpx libx264 libyuv
      freetype harfbuzz fontconfig libass dav1d
      lua luajit libquickjs
      ncurses physfs)

# Payloads run as system programs, which cannot use the GPU, the screen and audio
HOMEBREW_PKGS=(vulkan-headers mesa glslang glu glew
	       ffmpeg
	       SDL2 SDL2_mixer SDL2_ttf SDL2_image SDL2_net SDL2_gfx SDL2_kitchensink
	       imgui openal
	       libplacebo mpv rmlui)
PAYLOAD_PKGS=(ffmpeg)

case "$1" in
    download)
	DOWNLOAD_ONLY=1
	export PLATFORM=ps5-homebrew # has all packages
	PKGS+=("${HOMEBREW_PKGS[@]}");;
    ps4-homebrew|ps5-homebrew)
	export PLATFORM=$1
	PKGS+=("${HOMEBREW_PKGS[@]}");;
    ps4-payload|ps5-payload)
	export PLATFORM=$1
	PKGS+=("${PAYLOAD_PKGS[@]}");;
    *)
	echo "Usage: $0 download|ps4-homebrew|ps5-homebrew|ps4-payload|ps5-payload [PACKAGE]..." >&2
	exit 1;;
esac
shift

export CARCH=${PLATFORM%-*}

# Keeps the builds of all platforms apart
export BUILDDIR="${SCRIPT_DIR}/build"

# Use all CPU cores, unless told otherwise
export MAKEFLAGS="${MAKEFLAGS:--j$(nproc)}"

if [ $# -gt 0 ]; then
    PKGS=("$@")
fi

# Download everything before building anything, and try again when a server drops the connection
FAILED=()
for PKG in "${PKGS[@]}"; do
    pushd "${SCRIPT_DIR}/${PKG}" || exit 1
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

if [ $# -eq 0 ] && pacman -Qg ${PLATFORM}-dev > /dev/null 2>&1; then
    sudo pacman --noconfirm --remove ${PLATFORM}-dev || exit 1
fi

for PKG in "${PKGS[@]}"; do
    pushd "${SCRIPT_DIR}/${PKG}" || exit 1
    rm -f ${PLATFORM}-*.pkg.tar.*
    makepkg -c -f -C || exit 1
    sudo pacman \
	 --config "${SCRIPT_DIR}/pacman.conf" \
	 --noconfirm -U ./${PLATFORM}-*.pkg.tar.* || exit 1
    popd
done
