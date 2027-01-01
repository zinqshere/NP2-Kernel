#!/usr/bin/env python3
"""Clear AVD_FLAGS_PERMISSIVE in susfs_security_compute_av_user().

SUSFS masks avd->allowed for unprivileged callers (UID >= 10000 with
selinux_hide enabled) inside susfs_security_compute_av_user(), but leaves
AVD_FLAGS_PERMISSIVE (bit 0) set for permissive domains such as u:r:su:s0.

Clearing the flag at the shared `out:` exit label (right before
rcu_read_unlock()) covers every return path—including early `goto out;`—without
touching the original security_compute_av_user(), SELinux policy, root access,
or kernel ABI/KMI.
"""

from __future__ import annotations

import pathlib
import re
import sys

FUNC_SIGNATURE = "void susfs_security_compute_av_user("
MASK_LINE = "avd->flags &= ~AVD_FLAGS_PERMISSIVE;"
# Match both ` out:` (Linux 5.10 susfs4ksu patch) and `out:` (6.x patches).
EXIT_ANCHOR_RE = re.compile(r"(?m)^([ \t]*out:\n\t)(rcu_read_unlock\(\);\n)")


def find_function_body_span(src: str, signature: str) -> tuple[int, int]:
    """Return (start, end) byte offsets of the single matching function body."""
    first = src.find(signature)
    if first == -1:
        raise SystemExit(f"ERROR: '{signature}' not found; is SUSFS applied?")
    if src.find(signature, first + 1) != -1:
        raise SystemExit(f"ERROR: multiple occurrences of '{signature}' found")

    brace_open = src.find("{", first)
    if brace_open == -1:
        raise SystemExit(f"ERROR: opening '{{' not found for '{signature}'")

    depth = 0
    for idx in range(brace_open, len(src)):
        ch = src[idx]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return brace_open, idx + 1

    raise SystemExit(f"ERROR: unmatched '{{' for '{signature}'")


def patch_services_c(kernel_dir: pathlib.Path) -> None:
    services_c = kernel_dir / "security" / "selinux" / "ss" / "services.c"
    if not services_c.is_file():
        raise SystemExit(f"ERROR: {services_c} not found")

    src = services_c.read_text(encoding="utf-8")
    body_start, body_end = find_function_body_span(src, FUNC_SIGNATURE)
    body = src[body_start:body_end]

    if MASK_LINE in body:
        print(f"[=] already patched: {services_c}")
        return

    matches = list(EXIT_ANCHOR_RE.finditer(body))
    if len(matches) != 1:
        raise SystemExit(
            f"ERROR: expected exactly 1 exit anchor in susfs_security_compute_av_user, "
            f"found {len(matches)}"
        )

    match = matches[0]
    patched_body = (
        body[: match.start()]
        + f"{match.group(1)}{MASK_LINE}\n\t{match.group(2)}"
        + body[match.end() :]
    )
    services_c.write_text(
        src[:body_start] + patched_body + src[body_end:], encoding="utf-8"
    )
    print(f"[+] Masked AVD_FLAGS_PERMISSIVE in susfs_security_compute_av_user ({services_c})")


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("Usage: susfs_mask_permissive_flag.py <kernel_dir>")
    patch_services_c(pathlib.Path(sys.argv[1]))


if __name__ == "__main__":
    main()
