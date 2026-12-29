# NP² KernelSU-Next

Custom Linux kernel build workflow for the **Nothing Phone (2) (Pong)**.

This repository builds flashable AnyKernel3 ZIP packages from supported Nothing Phone 2 kernel source trees. Builds are driven by GitHub Actions and can integrate KernelSU-Next, SUSFS, optional Droidspaces-related configuration/patches, and optional Baseband Guard (BBG).

[![Build NP2 Kernel](https://github.com/zinqshere/NP2-KernelSU-Next/actions/workflows/build.yml/badge.svg)](https://github.com/zinqshere/NP2-KernelSU-Next/actions/workflows/build.yml)
[![Test All Builds](https://github.com/zinqshere/NP2-KernelSU-Next/actions/workflows/build-all.yml/badge.svg)](https://github.com/zinqshere/NP2-KernelSU-Next/actions/workflows/build-all.yml)

## Downloads

- **[Releases](https://github.com/zinqshere/NP2-KernelSU-Next/releases)** — published release packages, when available.
- **[GitHub Actions](https://github.com/zinqshere/NP2-KernelSU-Next/actions)** — manually triggered builds and downloadable workflow artifacts.

The build workflow uploads the kernel ZIP as an Actions artifact with a **30-day retention period**. A successful workflow run does not necessarily publish a GitHub Release.

## Supported kernel sources

The **Test All Builds** workflow runs these source/branch combinations:

| Variant | Source repository | Branch |
| --- | --- | --- |
| LineageOS | [LineageOS/android_kernel_nothing_sm8475](https://github.com/LineageOS/android_kernel_nothing_sm8475) | `lineage-23.2` |
| NothingOSS | [NothingOSS/android_kernel_msm-5.10_nothing_sm8475](https://github.com/NothingOSS/android_kernel_msm-5.10_nothing_sm8475) | `sm8475/b/mr` |
| arter97 | [arter97/android_kernel_nothing_sm8475](https://github.com/arter97/android_kernel_nothing_sm8475) | `master` |

These variants use different source trees and configuration inputs. Select a build compatible with the ROM/kernel base installed on your device; do not assume the packages are interchangeable.

## Features and integrations

- **[KernelSU-Next](https://github.com/KernelSU-Next/KernelSU-Next)** — integrated into the kernel build. When SUSFS is enabled, the workflow uses the SUSFS-integrated [pershoot KernelSU-Next fork](https://github.com/pershoot/KernelSU-Next) on its `dev-susfs` branch. When SUSFS is disabled, it fetches upstream KernelSU-Next.
- **[SUSFS](https://gitlab.com/simonpunk/susfs4ksu)** — optional kernel-side SUSFS support. The workflow checks that the selected KernelSU-Next tree exposes `CONFIG_KSU_SUSFS`, applies the matching SUSFS kernel patch, and fails rather than packaging a partially patched SUSFS build.
- **Droidspaces-related configuration** — optional configuration flags and repository-managed patches. The all-build matrix enables this for LineageOS and NothingOSS and disables it for arter97.
- **[Baseband Guard (BBG)](https://github.com/vc-teahouse/Baseband-guard)** — optional integration. The manually triggered workflow currently defaults BBG to enabled, while the all-build matrix disables it. The workflow warns that BBG may cause bootloops with ReSukiSU/SUSFS; enable it only if you understand and have tested the compatibility implications.
- **Local patches** — selected through the `extra_patches_dir` workflow input. The all-build matrix uses `patches/droidspaces` for LineageOS/NothingOSS and `patches/arter97` for arter97.

### Kernel release identity and provenance

The build intentionally **does not append a repository-specific `-zinq` suffix**. It leaves upstream `scripts/setlocalversion` unchanged and lets Kbuild derive the release string from the selected source tree and its SCM state.

Before compiling, the build script verifies that generated `utsrelease.h` agrees with `make kernelrelease`. After compiling, it checks that the kernel Image contains the expected Linux release banner and generated UTS version. The workflow validates the 5.10.x release family and rejects a `-zinq` suffix.

Each package contains `kernel-version.txt`, with the verified release and full 40-character Git SHAs for the kernel source, KernelSU-Next, the workflow repository, and SUSFS when enabled. SHA values are validated; a missing or malformed revision fails the build instead of producing misleading `unknown` provenance. The workflow compares the complete packaged manifest with the build output.

Build inputs normally follow selected branch heads. The manual workflow exposes optional `kernel_commit`, `kernelsu_next_commit`, and `susfs_commit` inputs: supply a full 40-character Git SHA to pin the corresponding source checkout, or leave it empty to follow the selected branch. `susfs_commit` is used only when SUSFS is enabled. The KernelSU-Next source branch and SUSFS patch-selection branch remain selected by their normal inputs; pinning changes the checked-out revision, not the branch used to select the SUSFS patch. The full checked-out SHAs are recorded in `kernel-version.txt`.

To inspect a package's provenance, extract `kernel-version.txt` from the AnyKernel3 ZIP. After flashing, compare its `KERNELRELEASE` value with `uname -r` on the device. This confirms release-string identity, not successful runtime compatibility by itself.

### KPM status

**KPM is not integrated by this build workflow.** Do not assume KernelPatch/KPM support is present in these packages.

## Build with GitHub Actions

### Build one kernel

1. Open [Build NP2 Kernel](https://github.com/zinqshere/NP2-KernelSU-Next/actions/workflows/build.yml).
2. Select **Run workflow**.
3. Set the kernel source repository, branch, defconfig, and kernel type. The defaults target LineageOS `lineage-23.2`.
4. Configure SUSFS, extra patches, BBG, and Droidspaces support as required. Review the BBG warning before enabling it.
5. Start the workflow and wait for the build job to finish.
6. Download the generated kernel ZIP from the run's **Artifacts** section.

The workflow's default inputs enable SUSFS, BBG, and Droidspaces support. The BBG default is intentionally called out because it may be incompatible with some ReSukiSU/SUSFS setups.

### Build all supported variants

Open [Test All Builds](https://github.com/zinqshere/NP2-KernelSU-Next/actions/workflows/build-all.yml) and select **Run workflow**. The workflow builds the LineageOS, NothingOSS, and arter97 variants as separate matrix jobs. Its matrix disables BBG.

### Build locally

The main build logic is in [`Scripts/build_kernel.sh`](Scripts/build_kernel.sh), and AnyKernel3 packaging is handled by [`Scripts/package_anykernel.sh`](Scripts/package_anykernel.sh). The GitHub Actions workflow defines the toolchain, source checkout, environment variables, patch application, and packaging sequence. Use [`.github/workflows/build.yml`](.github/workflows/build.yml) as the authoritative reference for required environment variables and build steps.

## Installation

1. Confirm that the ZIP is intended for the Nothing Phone 2 (Pong) and matches your ROM/kernel base.
2. Download the package from [Releases](https://github.com/zinqshere/NP2-KernelSU-Next/releases) or from the successful Actions run's artifacts.
3. Back up your current boot image and ensure you have a working recovery/restore method.
4. Flash the ZIP using a compatible custom recovery or the installation method appropriate for your setup.
5. Reboot and verify that the device boots and the expected kernel is running.

**Warning:** Kernel flashing can cause bootloops or data loss. Unlocking the bootloader may wipe device data. Make a backup before flashing and know how to restore your previous or stock boot image. You assume all risks associated with flashing this kernel.

The AnyKernel3 installer metadata is the final authority for its device assertions and partition targets. Installer metadata alone does not guarantee that every source variant or ROM combination has been tested on every Android version.

## Repository layout

```text
.github/workflows/
  build.yml          # Configurable single-kernel build workflow
  build-all.yml      # LineageOS, NothingOSS, and arter97 build matrix
Scripts/
  build_kernel.sh    # Kernel configuration, build, and image validation
  package_anykernel.sh
patches/
  droidspaces/       # Droidspaces-related patches
  arter97/           # arter97-specific patches
```

## Project links

- **Repository:** https://github.com/zinqshere/NP2-KernelSU-Next
- **Releases:** https://github.com/zinqshere/NP2-KernelSU-Next/releases
- **Build one kernel:** https://github.com/zinqshere/NP2-KernelSU-Next/actions/workflows/build.yml
- **Build all variants:** https://github.com/zinqshere/NP2-KernelSU-Next/actions/workflows/build-all.yml
- **Issues / bug reports:** https://github.com/zinqshere/NP2-KernelSU-Next/issues

## Credits and upstream projects

- [LineageOS](https://github.com/LineageOS) — LineageOS kernel source.
- [NothingOSS](https://github.com/NothingOSS) — Nothing kernel source.
- [arter97](https://github.com/arter97) — alternate kernel source and related work.
- [KernelSU-Next](https://github.com/KernelSU-Next/KernelSU-Next) — upstream KernelSU-Next.
- [pershoot](https://github.com/pershoot/KernelSU-Next) — SUSFS-integrated KernelSU-Next fork used when SUSFS is enabled.
- [SUSFS](https://gitlab.com/simonpunk/susfs4ksu) — SUSFS kernel patches.
- [Baseband Guard](https://github.com/vc-teahouse/Baseband-guard) — optional BBG integration.
- [osm0sis](https://github.com/osm0sis/AnyKernel3) — AnyKernel3 packaging framework.

---

Maintained by [zinqshere](https://github.com/zinqshere).
