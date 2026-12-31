# NP² Kernel — Nothing Phone 2 (Pong)

Configurable GitHub Actions build system for flashable **Nothing Phone 2 (Pong)** kernel packages.

The workflow supports two selectable root integrations:

- **KernelSU-Next** (default)
- **BakaSU**

Both can be built with optional kernel-side **SUSFS** integration, subject to the selected kernel source and root-driver compatibility. Optional Droidspaces-related configuration/patches and Baseband Guard (BBG) are also supported.

[![Build NP2 Kernel](https://github.com/zinqshere/NP2-KernelSU-Next/actions/workflows/build.yml/badge.svg)](https://github.com/zinqshere/NP2-KernelSU-Next/actions/workflows/build.yml)
[![Test All Builds](https://github.com/zinqshere/NP2-KernelSU-Next/actions/workflows/build-all.yml/badge.svg)](https://github.com/zinqshere/NP2-KernelSU-Next/actions/workflows/build-all.yml)

## Downloads

- [GitHub Actions](https://github.com/zinqshere/NP2-KernelSU-Next/actions) — manually triggered builds and artifacts.
- [Releases](https://github.com/zinqshere/NP2-KernelSU-Next/releases) — published packages, when available.

The workflow uploads the staged AnyKernel3 directory as an Actions artifact (30-day retention). A successful build does not automatically create a GitHub Release.

## Supported kernel sources

| Variant | Source | Default branch |
| --- | --- | --- |
| LineageOS | [LineageOS/android_kernel_nothing_sm8475](https://github.com/LineageOS/android_kernel_nothing_sm8475) | `lineage-23.2` |
| NothingOSS | [NothingOSS/android_kernel_msm-5.10_nothing_sm8475](https://github.com/NothingOSS/android_kernel_msm-5.10_nothing_sm8475) | `sm8475/b/mr` |
| arter97 | [arter97/android_kernel_nothing_sm8475](https://github.com/arter97/android_kernel_nothing_sm8475) | `master` |

These source trees have different configuration and patch requirements. Select a build that matches the ROM/kernel base on the device; do not assume variants are interchangeable.

## Root solutions

### KernelSU-Next

When SUSFS is enabled, the workflow uses the SUSFS-integrated [pershoot KernelSU-Next fork](https://github.com/pershoot/KernelSU-Next) on `dev-susfs`. With SUSFS disabled, it fetches upstream [KernelSU-Next](https://github.com/KernelSU-Next/KernelSU-Next).

### BakaSU

The workflow fetches [BakaSU](https://github.com/Baka-SU/BakaSU) and wires its kernel driver into the selected kernel source. When SUSFS is enabled, a preparation step moves BakaSU's `KSU_SUSFS` Kconfig symbol outside the hook-method `choice`, keeping SUSFS independent of the syscall-hook selection. The build then verifies driver-side `CONFIG_KSU_SUSFS` and applies the matching kernel-side SUSFS patch.

This Kconfig normalization is performed only in the build workspace; it does not modify upstream BakaSU.

### SUSFS

SUSFS is optional. The workflow checks for driver-side `CONFIG_KSU_SUSFS`, applies the selected kernel-side patch from [susfs4ksu](https://gitlab.com/simonpunk/susfs4ksu), and fails if required configuration or patches are missing. Successful patch application is not proof of runtime compatibility; test the resulting kernel on the target device.

## Other integrations

- **Droidspaces-related configuration:** optional config fragment and repository-managed patches. The all-build matrix enables it for LineageOS/NothingOSS and disables it for arter97.
- **Baseband Guard (BBG):** optional integration. It defaults to disabled in both workflows. BBG may bootloop with some ReSukiSU/SUSFS configurations.
- **Local patches:** selected through `extra_patches_dir`. The matrix uses `patches/droidspaces` for LineageOS/NothingOSS and `patches/arter97` for arter97.

## Build with GitHub Actions

### Build one kernel

1. Open [Build NP2 Kernel](https://github.com/zinqshere/NP2-KernelSU-Next/actions/workflows/build.yml).
2. Select **Run workflow**.
3. Choose `kernelsu-next` or `bakasu` under **Root solution**.
4. Select the kernel source repository, branch, defconfig, and kernel type.
5. Configure SUSFS, extra patches, BBG, and Droidspaces as required.
6. Optionally supply full 40-character commit SHAs to pin the kernel source, root solution, or SUSFS source.
7. Run the workflow and download the matching root-solution-specific artifact.

### Build all kernel variants

Open [Test All Builds](https://github.com/zinqshere/NP2-KernelSU-Next/actions/workflows/build-all.yml), select **Run workflow**, and choose the root solution. The workflow runs LineageOS, NothingOSS, and arter97 as separate matrix jobs. BBG is disabled in this matrix.

## Build identity and provenance

The build does not append a repository-specific `-zinq` suffix. It leaves upstream `scripts/setlocalversion` unchanged and lets Kbuild derive the kernel release from the selected source tree.

Before compilation, the build verifies that generated `utsrelease.h` matches `make kernelrelease`. After compilation, it checks the Image banner and generated UTS version. The workflow validates the Linux 5.10 release family and rejects a `-zinq` suffix.

Each package includes `kernel-version.txt` with:

- `KERNELRELEASE` and `UTS_VERSION`
- `ROOT_SOLUTION`, `ROOT_SOLUTION_REPO`, `ROOT_SOLUTION_BRANCH`, and `ROOT_SOLUTION_SHA`
- Kernel source repository, branch, and full commit SHA
- SUSFS repository, branch, and full commit SHA when enabled
- Build workflow repository commit SHA

All recorded source revisions are full 40-character Git SHAs. Extract the manifest after downloading the package and compare `KERNELRELEASE` with `uname -r` after flashing. Matching release strings establish identity, not runtime compatibility.

## KPM status

**KPM is not integrated by this workflow.** Do not assume KernelPatch/KPM support is present.

## Installation and safety

1. Confirm that the package is for Nothing Phone 2 (Pong) and matches your ROM/kernel base.
2. Back up your current boot image and keep a working recovery/restore method available.
3. Flash using a compatible recovery or the installation method appropriate for your setup.
4. Reboot and verify that the device boots and the expected kernel is running.

Kernel flashing can cause bootloops or data loss. Always maintain a tested restore path. Installer metadata does not guarantee that every source/ROM combination has been tested.

## Repository layout

```text
.github/workflows/
  build.yml          # Configurable single-kernel workflow
  build-all.yml      # LineageOS, NothingOSS, and arter97 matrix
Scripts/
  build_kernel.sh    # Configuration, build, image and provenance validation
  normalize_bakasu_kconfig.py
  package_anykernel.sh
patches/
  droidspaces/
  arter97/
```

## Credits

- [LineageOS](https://github.com/LineageOS) and [NothingOSS](https://github.com/NothingOSS) — kernel sources.
- [arter97](https://github.com/arter97) — alternate kernel source and related work.
- [KernelSU-Next](https://github.com/KernelSU-Next/KernelSU-Next) and [pershoot](https://github.com/pershoot/KernelSU-Next) — KernelSU-Next integrations.
- [BakaSU](https://github.com/Baka-SU/BakaSU) — alternative root driver.
- [SUSFS](https://gitlab.com/simonpunk/susfs4ksu) — SUSFS kernel patches.
- [Baseband Guard](https://github.com/vc-teahouse/Baseband-guard) — optional BBG integration.
- [osm0sis](https://github.com/osm0sis/AnyKernel3) — AnyKernel3 packaging framework.

Maintained by [zinqshere](https://github.com/zinqshere).
