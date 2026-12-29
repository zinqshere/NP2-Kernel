#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ ! -f "${KERNEL_DIR}/out/arch/arm64/boot/Image" ]; then
  echo "ERROR: kernel Image not found" >&2
  exit 1
fi

cp "${KERNEL_DIR}/out/arch/arm64/boot/Image" "${ANYKERNEL_DIR}/"
cp "${KERNEL_DIR}/out/arch/arm64/boot/Image.gz" "${ANYKERNEL_DIR}/" 2>/dev/null || true
if [ -f "${KERNEL_DIR}/out/kernel-version.txt" ]; then
  cp "${KERNEL_DIR}/out/kernel-version.txt" "${ANYKERNEL_DIR}/"
fi

cp "${SCRIPT_DIR}/anykernel.sh" "${ANYKERNEL_DIR}/anykernel.sh"

cd "${ANYKERNEL_DIR}"
KERNEL_TYPE="${KERNEL_TYPE:-LineageOS}"
ZIP_NAME="kernel-${KERNEL_TYPE}-NP2-KSUN.zip"
zip -r9 "../${ZIP_NAME}" ./*
