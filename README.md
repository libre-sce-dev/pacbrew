# LibreSCE pacbrew

The LibreSCE SDK and libraries for PS4 and PS5 homebrew and payloads, packaged
as Arch Linux style PKGBUILDs. There is one recipe for both consoles.

The libraries include SDL2, Mesa (OpenGL, OpenGL ES and Vulkan), FFmpeg, mpv,
curl and OpenSSL. Payloads get all but those for graphics and audio output, as
they run as system programs, which cannot use them.

## Building
The packages to install on Ubuntu 26.04 are listed in
`.github/workflows/libs.yml`. Other systems need LLVM 21 and Meson 1.4 or newer.
The [SDK](https://github.com/libre-sce-dev/sdk) is downloaded and built as the
first package. To build and install everything:
```sh
./ci-libs.sh ps5-homebrew
```

The libraries end up in `/opt/ps5-homebrew-sdk`. The other platforms are
`ps4-homebrew`, `ps4-payload` and `ps5-payload`, each with an SDK folder of its
own. To build only some of the packages, name them:
```sh
./ci-libs.sh ps5-homebrew zlib openssl
```

To download the sources once for several platforms, put them in a shared folder:
```sh
export SRCDEST=$HOME/pacbrew-sources
./ci-libs.sh download
```

To install a package file by hand, use the `pacman.conf` in this folder. That
of the system usually only accepts packages for the computer itself:
```sh
sudo pacman --config pacman.conf -U zlib/ps5-homebrew-zlib-*.pkg.tar.*
```

## Adding a package
The consoles are architectures to `makepkg`: `CARCH` is `ps4` or `ps5`. Start
the PKGBUILD with `source ../platform.sh`, start the names of packages with
`${PLATFORM}`, e.g. `ps5-payload`, and `source "${TOOLCHAIN}"` in `build()` and
`package()`. Then add the package to the list in `ci-libs.sh`, after those it
depends on.

What only one console needs goes in `source_ps4`, `sha256sums_ps4`,
`depends_ps4` and so on, and a package for only one of them has `arch=('ps5')`.
In the functions, use an `if`, and say why:
```sh
if [ "${CARCH}" = ps4 ]; then # the kernel has no such call
    ...
fi
```

Packages that payloads cannot use go in `HOMEBREW_PKGS` in `ci-libs.sh`. Payloads
have no shared libraries, so build static ones only. To build a package by hand:
`CARCH=ps5 PLATFORM=ps5-payload makepkg`.

## License
The recipes are GPL-3.0-or-later, see [LICENSE](LICENSE). Each library keeps its
own license, as named in its PKGBUILD, and so do the patches for it.
