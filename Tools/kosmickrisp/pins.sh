# shellcheck shell=bash disable=SC2034 # read by build.sh
# What build.sh builds. Every source is fetched by commit, so a moved tag or branch changes nothing.

# Mesa's main branch on November 29, 2026 (27.0.0-devel).
mesa_url=https://gitlab.freedesktop.org/mesa/mesa.git
mesa_commit=681b4df9a55dd94315f87011ea9a6ec27d3a96bb

# Khronos's tag vulkan-sdk-1.4.363.0 in both repositories.
loader_url=https://github.com/KhronosGroup/Vulkan-Loader.git
loader_commit=fa218055ff4948b159f31d43f800c808a13d51df
headers_url=https://github.com/KhronosGroup/Vulkan-Headers.git
headers_commit=6802bb4733b63ed5efd3adb308a6c885ef180ea1

# KosmicKrisp is written for Metal 4, which macOS 26 brought.
macos_minimum=26.0
