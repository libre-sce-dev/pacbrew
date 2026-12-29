# LibreSCE pacbrew

The LibreSCE SDK and libraries for PS4 and PS5 homebrew, packaged
as Arch Linux style PKGBUILDs. There is one recipe for both consoles.

The libraries include SDL2, SDL3, Mesa (OpenGL, OpenGL ES and Vulkan), FFmpeg, mpv,
curl and OpenSSL.

## Building
The packages to install on Ubuntu 26.04 are listed in
`.github/workflows/libs.yml`. Other systems need LLVM 21 and Meson 1.4 or newer.
The [SDK](https://github.com/libre-sce-dev/sdk) is downloaded and built as the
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
export SRCDEST=$HOME/pacbrew-sources
./ci-libs.sh download
```

To install a package file by hand, use the `pacman.conf` in this folder. That
of the system usually only accepts packages for the computer itself:
```sh
sudo pacman --config pacman.conf -U zlib/ps5-zlib-*.pkg.tar.*
```

## Adding a package
The consoles are architectures to `makepkg`: `CARCH` is `ps4` or `ps5`. Start
the PKGBUILD with `source ../platform.sh`, start the names of packages with
`${PLATFORM}`, e.g. `ps5`, and `source "${TOOLCHAIN}"` in `build()` and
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

To build a package by hand: `CARCH=ps5 makepkg`.

## License
The recipes are GPL-3.0-or-later, see [LICENSE](LICENSE). Each library keeps its
own license, as named in its PKGBUILD, and so do the patches for it.
