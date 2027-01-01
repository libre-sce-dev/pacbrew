# LibreSCE packages for the SDK

The LibreSCE SDK and libraries for PS4 and PS5 homebrew, packaged
as Arch Linux style PKGBUILDs. There is one recipe for both consoles.

The libraries include SDL2, SDL3, Mesa (OpenGL, OpenGL ES and Vulkan), FFmpeg, mpv,
curl and OpenSSL.

## Installing
The packages are in a pacman repository. On Ubuntu 26.04, install `pacman-package-manager`
first. Then add this to `/etc/pacman.conf`:
```ini
[libresce-sdk]
SigLevel = Optional TrustAll
Server = https://github.com/LibreSCE/packages-sdk/releases/download/stable
```

Install the SDK, and the libraries you need:
```sh
sudo pacman -Sy libre-sce-sdk ps5-sdl3 ps5-curl
```

The groups `ps4-dev` and `ps5-dev` have all libraries. For newer packages, which
are less tested, replace `stable` with `testing` in the address.

## Building
The packages to install on Ubuntu 26.04 are listed in
`.github/workflows/repo.yml`. Other systems need LLVM 21 and Meson 1.4 or newer.
The [SDK](https://github.com/LibreSCE/sdk) is downloaded and built as the
first package. To build and install everything:
```sh
./ci-libs.sh ps5
```

The SDK, which is for both consoles, ends up in `/opt/libre-sce-sdk`, with the
libraries for the PS4 in `orbis/user/local`, and those for the PS5 in
`prospero/user/local`. To build only some of the packages, name them:
```sh
./ci-libs.sh ps5 zlib openssl
```

To download the sources once for both consoles, put them in a shared folder:
```sh
export SRCDEST=$HOME/libresce-sources
./ci-libs.sh download
```

To install a package file by hand:
```sh
sudo pacman --config pacman.conf -U packages/zlib/ps5-zlib-*.pkg.tar.*
```

## Adding a package
Each package has a folder in `packages`, with a PKGBUILD and its patches.

The packages have `arch=('any')`, as they are for cross compiling and install on
any computer. `PACBREW_PLATFORM` is the console to build for, `ps4` or `ps5`.
Start the PKGBUILD with `source ../platform.sh`, which sets `PLATFORM` from it.
Start the names of packages with `${PLATFORM}`, and `source "${TOOLCHAIN}"` in
`build()` and `package()`. Then add the package to the list in `ci-libs.sh`,
after those it depends on.

For what only one console needs, use an `if`, and say why:
```sh
if [ "${PLATFORM}" = ps4 ]; then # the kernel has no such call
    ...
fi
```

To build a package by hand: `PACBREW_PLATFORM=ps5 makepkg`.

## Publishing
Two workflows publish the packages as pacman repositories, each in a GitHub release.
Start them by hand, on the Actions page:

1. `repo` builds the packages that changed, and those built from them, and updates
   the `testing` release. If a package fails, the next run continues from there.
2. `stable` copies `testing` to the `stable` release, without building anything.
   It first shows what changes, and waits for an approval.

Both use `ci-repo.py`. To rebuild everything, e.g. for a new compiler, raise
`REBUILD` in it. To update the SDK, change `_commit` and `pkgver` in
`packages/sdk/PKGBUILD`, which also rebuilds everything.

## License
The recipes are GPL-3.0-or-later, see [LICENSE](LICENSE). Each library keeps its
own license, as named in its PKGBUILD, and so do the patches for it.
