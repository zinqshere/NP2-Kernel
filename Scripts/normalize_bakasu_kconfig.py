#!/usr/bin/env python3
"""Move BakaSU's SUSFS Kconfig symbol outside its hook-method choice."""
from pathlib import Path
import re
import sys

if len(sys.argv) != 2:
    raise SystemExit("usage: normalize_bakasu_kconfig.py PATH_TO_KERNEL_KCONFIG")
path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
if text.count("config KSU_SUSFS") != 1:
    raise SystemExit("Expected exactly one config KSU_SUSFS entry in BakaSU Kconfig")

# In BakaSU's current Kconfig, KSU_SUSFS is incorrectly a member of the
# mutually-exclusive hook-method choice. Move the complete option block
# immediately after that choice so enabling SUSFS cannot disable the hook.
pattern = re.compile(r"(?ms)^config KSU_SUSFS\n.*?(?=^endchoice\s*$)")
match = pattern.search(text)
if match:
    block = match.group(0).rstrip()
    text = text[:match.start()] + text[match.end():]
    endchoice = re.search(r"(?m)^endchoice\s*$", text)
    if not endchoice:
        raise SystemExit("Could not locate the hook-method endchoice")
    pos = endchoice.end()
    text = text[:pos] + "\n\n" + block + text[pos:]
else:
    pos = text.index("config KSU_SUSFS")
    before = text[:pos]
    choice_depth = 0
    for line in before.splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if re.match(r"^choice(?:\\s|$)", stripped):
            choice_depth += 1
        elif stripped == "endchoice":
            choice_depth -= 1
    if choice_depth > 0:
        raise SystemExit("KSU_SUSFS remains inside a Kconfig choice")

if text.count("config KSU_SUSFS") != 1:
    raise SystemExit("KSU_SUSFS relocation produced duplicate or missing entries")
if "config KSU_TRACEPOINT_HOOK" not in text or "config KSU_MANUAL_HOOK" not in text:
    raise SystemExit("BakaSU hook-method choice was unexpectedly altered")
path.write_text(text, encoding="utf-8")
print("Verified: BakaSU KSU_SUSFS is independent of the hook-method choice.")
