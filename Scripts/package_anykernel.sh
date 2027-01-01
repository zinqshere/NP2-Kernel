#!/usr/bin/env bash
set -euo pipefail

: "${KERNEL_DIR:?KERNEL_DIR is required}"
: "${ANYKERNEL_DIR:?ANYKERNEL_DIR is required}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE="${KERNEL_DIR}/out/arch/arm64/boot/Image"
if [ ! -s "${IMAGE}" ]; then
  echo "ERROR: kernel Image not found or empty: ${IMAGE}" >&2
  exit 1
fi

cp "${IMAGE}" "${ANYKERNEL_DIR}/Image"
if [ -f "${KERNEL_DIR}/out/arch/arm64/boot/Image.gz" ]; then
  cp "${KERNEL_DIR}/out/arch/arm64/boot/Image.gz" "${ANYKERNEL_DIR}/Image.gz"
else
  rm -f "${ANYKERNEL_DIR}/Image.gz"
fi

if [ -f "${KERNEL_DIR}/out/kernel-version.txt" ]; then
  cp "${KERNEL_DIR}/out/kernel-version.txt" "${ANYKERNEL_DIR}/kernel-version.txt"
fi

cp "${SCRIPT_DIR}/anykernel.sh" "${ANYKERNEL_DIR}/anykernel.sh"
if [ ! -s "${ANYKERNEL_DIR}/anykernel.sh" ]; then
  echo "ERROR: failed to stage anykernel.sh in ${ANYKERNEL_DIR}" >&2
  exit 1
fi

# Keep the installer identity aligned with the root driver used for this build.
case "${ROOT_SOLUTION:-kernelsu-next}" in
  kernelsu-next) ROOT_SOLUTION_LABEL="KernelSU-Next" ;;
  bakasu) ROOT_SOLUTION_LABEL="BakaSU" ;;
  *) echo "ERROR: unsupported ROOT_SOLUTION: ${ROOT_SOLUTION}" >&2; exit 1 ;;
esac

if [ "$(grep -c '^kernel.string=' "${ANYKERNEL_DIR}/anykernel.sh")" -ne 1 ]; then
  echo "ERROR: expected exactly one kernel.string entry in staged anykernel.sh" >&2
  exit 1
fi
sed -i "s/^kernel.string=.*/kernel.string=NP2 Kernel - ${ROOT_SOLUTION_LABEL}/" "${ANYKERNEL_DIR}/anykernel.sh"
if ! grep -Fxq "kernel.string=NP2 Kernel - ${ROOT_SOLUTION_LABEL}" "${ANYKERNEL_DIR}/anykernel.sh"; then
  echo "ERROR: failed to set AnyKernel identity for ${ROOT_SOLUTION_LABEL}" >&2
  exit 1
fi
echo "Verified AnyKernel installer identity: NP2 Kernel - ${ROOT_SOLUTION_LABEL}"

# Generate a SHA-256 checksum for the staged kernel Image.
(cd "${ANYKERNEL_DIR}" && sha256sum Image > Image.sha256)

# The CI upload step uploads this directory itself, so the resulting
# downloaded artifact is the flashable AnyKernel3 zip with no nested archive.
echo "Staged AnyKernel3 files in ${ANYKERNEL_DIR} ($(du -sh "${ANYKERNEL_DIR}" | cut -f1))"
