# Mesa for the PS4 and the PS5

| Library | pkg-config | What it is |
|---|---|---|
| `libvulkan.so.1` | `vulkan` | RADV, exporting the Vulkan API itself (there is no loader) |
| `libgallium-*.so` | | zink, Mesa's OpenGL on Vulkan |
| `libEGL.so.1` | `egl` | EGL on the display: `EGL_DEFAULT_DISPLAY`, and any non-zero native window |
| `libGL.so.1` | `gl` | OpenGL, without GLX |
| `libGLESv2.so.2` | `glesv2` | OpenGL ES 2.0 to 3.2 |

An application ships the libraries it uses in its `sce_module/` folder,
converted with the SDK's `elf2self`. They only show something in an application
started from the home screen.

## The patches

Both consoles use the same patches, on top of Mesa's release. What differs is in
`src/amd/vulkan/winsys/ps4` and `ps5`, and in `src/vulkan/wsi/wsi_common_videoout_ps4.c`
and `_ps5.c`; `-Dradv-winsys` selects the console. The PS5's RADV is based on
[PS5_Mesa](https://github.com/mihawk-99/PS5_Mesa), commit 504adad.

To change them, edit them as commits on Mesa's release, and run `updpkgsums`
afterwards:

```sh
git clone --filter=blob:none -b mesa-26.2.0 https://gitlab.freedesktop.org/mesa/mesa.git
cd mesa
git am ../00*.patch
# edit, commit, git rebase -i
git format-patch --zero-commit --no-signature -o .. mesa-26.2.0
```

## Building

Mesa's shader compiler runs on the host. On Ubuntu it needs:

```sh
sudo apt install llvm-21-dev libclang-21-dev libclang-cpp21-dev \
    libllvmspirvlib-21-dev libclc-21-dev spirv-tools glslang-tools \
    python3-mako python3-yaml bison flex meson
```
