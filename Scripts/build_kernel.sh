#!/usr/bin/env bash
set -euo pipefail

: "${KERNEL_DIR:?KERNEL_DIR is required}"
: "${MAKE_ARGS:?MAKE_ARGS is required}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

cd "${KERNEL_DIR}"

die() {
  echo "::error::$*" >&2
  exit 1
}

SUSFS_SUPPORT="${SUSFS_SUPPORT:-false}"
BBG_SUPPORT="${BBG_SUPPORT:-false}"
DROIDSPACES_SUPPORT="${DROIDSPACES_SUPPORT:-false}"

# Do not add a repository-specific LOCALVERSION suffix.
# Let the selected upstream kernel tree generate its native release string.
# Keep the kernel's UTS version timestamp deterministic within this build.
export KBUILD_BUILD_TIMESTAMP="${KBUILD_BUILD_TIMESTAMP:-$(date -u '+%a %b %d %H:%M:%S UTC %Y')}"

defconfig_targets=()
defconfig_paths=()
if [ -n "${DEFCONFIG:-}" ]; then
  read -r -a defconfig_list <<< "${DEFCONFIG}"
  for def in "${defconfig_list[@]}"; do
    case "${def}" in
      /*) def_path="${def#/}" ;;
      *)
        if [ -f "arch/arm64/configs/${def}" ]; then
          def_path="arch/arm64/configs/${def}"
        elif [ -f "${def}" ]; then
          def_path="${def}"
        else
          die "Defconfig path not found: ${def}"
        fi
        ;;
    esac

    [ -f "${def_path}" ] || die "Defconfig path not found: ${def_path}"

    def_target="$(basename "${def_path}")"
    if [ "${def_path}" != "arch/arm64/configs/${def_target}" ]; then
      cp "${def_path}" "arch/arm64/configs/${def_target}"
    fi

    defconfig_targets+=("${def_target}")
    defconfig_paths+=("arch/arm64/configs/${def_target}")
  done
fi

if [ "${#defconfig_targets[@]}" -lt 1 ]; then
  die "No defconfig provided (set DEFCONFIG)"
fi

frags=()
if [ -n "${DEFCONFIG_FRAGS:-}" ]; then
  read -r -a frag_list <<< "${DEFCONFIG_FRAGS}"
  for frag in "${frag_list[@]}"; do
    case "${frag}" in
      /*) frag_path="${frag#/}" ;;
      *)
        if [ -f "${frag}" ]; then
          frag_path="${frag}"
        elif [ -f "arch/arm64/configs/${frag}" ]; then
          frag_path="arch/arm64/configs/${frag}"
        else
          die "Defconfig fragment not found: ${frag}"
        fi
        ;;
    esac

    [ -f "${frag_path}" ] || die "Defconfig fragment not found: ${frag_path}"
    frags+=("${frag_path}")
  done
fi

droidspaces_frags=()
if [ "${DROIDSPACES_SUPPORT}" = "true" ]; then
  frag="${REPO_ROOT}/patches/droidspaces/droidspaces_defconfig.fragment"
  [ -f "${frag}" ] || die "Droidspaces fragment not found: ${frag}"
  droidspaces_frags+=("${frag}")
fi

# Remove all generated output before configuring. This prevents stale
# utsrelease.h/utsversion.h and other generated metadata from being reused.
make ${MAKE_ARGS} mrproper

make ${MAKE_ARGS} "${defconfig_targets[0]}"

merge_frags=()
if [ "${#defconfig_paths[@]}" -gt 1 ]; then
  merge_frags+=("${defconfig_paths[@]:1}")
fi
if [ "${#frags[@]}" -gt 0 ]; then
  merge_frags+=("${frags[@]}")
fi
if [ "${#droidspaces_frags[@]}" -gt 0 ]; then
  merge_frags+=("${droidspaces_frags[@]}")
fi

if [ "${#merge_frags[@]}" -gt 0 ]; then
  if [ ! -x "scripts/kconfig/merge_config.sh" ]; then
    die "scripts/kconfig/merge_config.sh not found or not executable"
  fi
  scripts/kconfig/merge_config.sh -m -O out out/.config "${merge_frags[@]}"
fi

if [ ! -x "scripts/config" ]; then
  die "scripts/config not found or not executable"
fi

requested_configs=("CONFIG_KSU=y" "CONFIG_KALLSYMS=y" "CONFIG_KALLSYMS_ALL=y" "CONFIG_KPROBES=y" "CONFIG_LTO_CLANG_THIN=y")
scripts/config --file out/.config \
  --enable KSU \
  --enable KALLSYMS \
  --enable KALLSYMS_ALL \
  --enable KPROBES \
  --enable LTO_CLANG_THIN \
  --disable LTO_CLANG_FULL

# The selected root driver exposes KSU as the driver Kconfig option.
# When SUSFS is enabled, the workflow verifies driver-side support and applies
# the matching external kernel-side SUSFS patch set.
if [ "${SUSFS_SUPPORT}" = "true" ]; then
  if [ "${ROOT_SOLUTION:-kernelsu-next}" = "bakasu" ]; then
    # In BakaSU, KSU_SUSFS is a mutually-exclusive member of the hook-method choice.
    scripts/config --file out/.config \
      --disable KSU_TRACEPOINT_HOOK \
      --disable KSU_MANUAL_HOOK \
      --enable KSU_SUSFS
    # Verify that Kconfig preserves the SUSFS Inline Hook selection after
    # olddefconfig, rather than silently falling back to another hook.
    requested_configs+=(
      "# CONFIG_KSU_TRACEPOINT_HOOK is not set"
      "# CONFIG_KSU_MANUAL_HOOK is not set"
    )
  else
    scripts/config --file out/.config --enable KSU_SUSFS
  fi
  requested_configs+=("CONFIG_KSU_SUSFS=y")
fi

if [ "${BBG_SUPPORT}" = "true" ]; then
  scripts/config --file out/.config --enable BBG
  requested_configs+=("CONFIG_BBG=y")
fi

# Verify every option declared by the merged Droidspaces fragments so the
# fragments remain the single source of truth.
for frag in "${droidspaces_frags[@]}"; do
  while IFS= read -r line || [ -n "${line}" ]; do
    if [[ "${line}" =~ ^CONFIG_[A-Za-z0-9_]+=y$ ]]; then
      requested_configs+=("${line}")
    fi
  done < "${frag}"
done

if [ -f version ]; then
  cp version out/version
fi
make ${MAKE_ARGS} olddefconfig

require_config() {
  local expected="$1"
  if ! grep -Fqx "${expected}" out/.config; then
    echo "Requested configuration options:" >&2
    printf '  %s\n' "${requested_configs[@]}" >&2
    die "Required config not set after olddefconfig: ${expected}"
  fi
}

for requested in "${requested_configs[@]}"; do
  require_config "${requested}"
done

# Keep the upstream scripts/setlocalversion implementation unchanged.
# Kbuild will generate the native SCM suffix from the selected source tree.

# Generate the headers (including utsrelease.h) before validating the release.
# kernelrelease can be computed before this header exists, so checking it
# immediately after olddefconfig causes a false failure on a clean output tree.
make ${MAKE_ARGS} prepare

# Verify that Kbuild generated one consistent release identifier before
# compiling it into both init_uts_ns (uname) and the /proc/version banner.
EXPECTED_RELEASE="$(make -s ${MAKE_ARGS} kernelrelease)"
UTSRELEASE_FILE="out/include/generated/utsrelease.h"
if [ ! -s "${UTSRELEASE_FILE}" ] || ! grep -Fq "#define UTS_RELEASE \"${EXPECTED_RELEASE}\"" "${UTSRELEASE_FILE}"; then
  echo "::error::Generated UTS_RELEASE does not match Kbuild kernelrelease (${EXPECTED_RELEASE})." >&2
  [ -f "${UTSRELEASE_FILE}" ] && cat "${UTSRELEASE_FILE}" >&2
  exit 1
fi
echo "Verified kernel release: ${EXPECTED_RELEASE}"
echo "Kernel build timestamp: ${KBUILD_BUILD_TIMESTAMP}"

# Use all available CPU cores by default. An explicit JOBS value can
# still be supplied to limit parallelism when needed.
JOBS="${JOBS:-$(nproc)}"
[ "${JOBS}" -lt 1 ] && JOBS=1
make -j"${JOBS}" ${MAKE_ARGS} Image KCFLAGS="-Wno-error"

IMAGE="out/arch/arm64/boot/Image"
# Linux 5.10 generates UTS_VERSION in compile.h (not utsversion.h).
COMPILE_HEADER="out/include/generated/compile.h"
if [ ! -s "${COMPILE_HEADER}" ]; then
  echo "::error::Missing generated compile header: ${COMPILE_HEADER}" >&2
  exit 1
fi
EXPECTED_UTS_VERSION="$(sed -n 's/^#define UTS_VERSION "\(.*\)"/\1/p' "${COMPILE_HEADER}")"
if [ -z "${EXPECTED_UTS_VERSION}" ]; then
  echo "::error::Could not read generated UTS_VERSION." >&2
  exit 1
fi
if [ ! -s "${IMAGE}" ] || ! grep -aFq "Linux version ${EXPECTED_RELEASE} (" "${IMAGE}"; then
  echo "::error::Built Image banner does not contain expected release ${EXPECTED_RELEASE}." >&2
  exit 1
fi
if ! grep -aFq "${EXPECTED_UTS_VERSION}" "${IMAGE}"; then
  echo "::error::Built Image does not contain generated UTS_VERSION (${EXPECTED_UTS_VERSION})." >&2
  exit 1
fi
echo "Verified Image banner release: ${EXPECTED_RELEASE}"
echo "Verified Image UTS version: ${EXPECTED_UTS_VERSION}"

# Keep a machine-readable provenance manifest with the build output. The
# release was already verified against utsrelease.h and the built Image.
ROOT_SOLUTION="${ROOT_SOLUTION:-kernelsu-next}"
case "${ROOT_SOLUTION}" in
  kernelsu-next) DEFAULT_ROOT_SOLUTION_DIR="KernelSU-Next" ;;
  bakasu) DEFAULT_ROOT_SOLUTION_DIR="KernelSU" ;;
  *) die "Unsupported ROOT_SOLUTION: ${ROOT_SOLUTION}" ;;
esac
ROOT_SOLUTION_DIR="${ROOT_SOLUTION_DIR:-${DEFAULT_ROOT_SOLUTION_DIR}}"
KERNEL_SOURCE_SHA="$(git rev-parse HEAD)"
ROOT_SOLUTION_SHA="$(git -C "${ROOT_SOLUTION_DIR}" rev-parse HEAD)"
BUILD_REPO_SHA="${BUILD_REPO_SHA:-}"

validate_sha() {
  local name="$1" value="$2"
  if [[ ! "$value" =~ ^[0-9a-fA-F]{40}$ ]]; then
    echo "::error::$name must be a full 40-character Git SHA; got: $value" >&2
    exit 1
  fi
}

validate_sha KERNEL_SOURCE_SHA "$KERNEL_SOURCE_SHA"
validate_sha ROOT_SOLUTION_SHA "$ROOT_SOLUTION_SHA"
validate_sha BUILD_REPO_SHA "$BUILD_REPO_SHA"

ROOT_SOLUTION_BRANCH="${ROOT_SOLUTION_BRANCH:-$(git -C "${ROOT_SOLUTION_DIR}" branch --show-current)}"
[ -n "$ROOT_SOLUTION_BRANCH" ] || ROOT_SOLUTION_BRANCH="detached"
VERSION_MANIFEST="out/kernel-version.txt"
{
  printf 'KERNELRELEASE=%s\n' "${EXPECTED_RELEASE}"
  printf 'UTS_VERSION=%s\n' "${EXPECTED_UTS_VERSION}"
  printf 'ROOT_SOLUTION=%s\n' "${ROOT_SOLUTION}"
  printf 'KERNEL_SOURCE_REPO=%s\n' "${KERNEL_SOURCE_REPO:-unknown}"
  printf 'KERNEL_SOURCE_BRANCH=%s\n' "${KERNEL_SOURCE_BRANCH:-unknown}"
  printf 'KERNEL_SOURCE_SHA=%s\n' "${KERNEL_SOURCE_SHA}"
  printf 'ROOT_SOLUTION_REPO=%s\n' "${ROOT_SOLUTION_REPO:-unknown}"
  printf 'ROOT_SOLUTION_BRANCH=%s\n' "${ROOT_SOLUTION_BRANCH:-unknown}"
  printf 'ROOT_SOLUTION_SHA=%s\n' "${ROOT_SOLUTION_SHA}"
  if [ "${SUSFS_SUPPORT:-false}" = "true" ]; then
    SUSFS_SHA="$(git -C ../susfs4ksu rev-parse HEAD)"
    validate_sha SUSFS_SHA "$SUSFS_SHA"
    printf 'SUSFS_REPO=%s\n' "${SUSFS_REPO:-unknown}"
    printf 'SUSFS_BRANCH=%s\n' "${SUSFS_BRANCH:-unknown}"
    printf 'SUSFS_SHA=%s\n' "${SUSFS_SHA}"
  fi
  printf 'BUILD_REPO_SHA=%s\n' "${BUILD_REPO_SHA:-unknown}"
} > "${VERSION_MANIFEST}"
