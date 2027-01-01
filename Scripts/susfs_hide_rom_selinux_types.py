#!/usr/bin/env python3
"""Register built-in ROM SELinux types (e.g. adbroot) into SUSFS SUS_TYPE_HLIST.

SUSFS automatically hides dynamically added root/Zygisk SELinux types via
ksu_type() -> susfs_add_sus_type(), but ROM-bundled types like `adbroot` are
already present in the initial SELinux policy loaded at boot and never go
through ksu_type().

This script hooks selinux_policy_commit() in security/selinux/ss/services.c so
that whenever a policy containing a requested type is committed, its numeric
type ID is registered via susfs_add_sus_type() (deduplicated via
susfs_is_sus_type_rcu). No new static/global symbols are introduced and no
ABI/KMI structs change.
"""

from __future__ import annotations

import pathlib
import sys


def patch_services_c(kernel_dir: pathlib.Path, extra_types: list[str]) -> None:
    services_c = kernel_dir / "security" / "selinux" / "ss" / "services.c"
    if not services_c.is_file():
        raise SystemExit(f"ERROR: {services_c} not found")

    src = services_c.read_text(encoding="utf-8")

    # 1. Declare susfs_add_sus_type alongside existing SUSFS externs.
    extern_anchor = "extern bool susfs_is_sus_type_rcu(u32 sid);\n"
    extern_line = "extern int susfs_add_sus_type(const char *secctx, u32 type_value);\n"
    if extern_line not in src:
        if extern_anchor not in src:
            raise SystemExit(
                f"ERROR: SUSFS extern anchor not found in {services_c}; "
                "is SUSFS applied?"
            )
        src = src.replace(extern_anchor, extern_anchor + extern_line, 1)

    # 2. Register each requested ROM type inside selinux_policy_commit() right
    #    after newpolicy is installed (policy_mutex is held, sleepable context).
    commit_anchor = "\t/* Load the policycaps from the new policy */\n"
    if commit_anchor not in src:
        raise SystemExit(f"ERROR: selinux_policy_commit anchor not found in {services_c}")

    blocks = []
    for tname in extra_types:
        if f'susfs_add_sus_type("{tname}"' in src:
            print(f"[=] {tname} already registered in {services_c}")
            continue
        blocks.append(
            f'\t\t{{\n'
            f'\t\t\tstruct type_datum *sus_td = symtab_search(&newpolicy->policydb.p_types, "{tname}");\n'
            f'\n'
            f'\t\t\tif (sus_td && !sus_td->attribute) {{\n'
            f'\t\t\t\tbool sus_added;\n'
            f'\n'
            f'\t\t\t\trcu_read_lock();\n'
            f'\t\t\t\tsus_added = susfs_is_sus_type_rcu(sus_td->value);\n'
            f'\t\t\t\trcu_read_unlock();\n'
            f'\t\t\t\tif (!sus_added)\n'
            f'\t\t\t\t\tsusfs_add_sus_type("{tname}", sus_td->value);\n'
            f'\t\t\t}}\n'
            f'\t\t}}\n'
        )

    if blocks:
        injection = (
            "#ifdef CONFIG_KSU_SUSFS\n"
            + "".join(blocks)
            + "#endif // #ifdef CONFIG_KSU_SUSFS\n\n"
        )
        src = src.replace(commit_anchor, injection + commit_anchor, 1)
        services_c.write_text(src, encoding="utf-8")
        print(f"[+] Registered SELinux hidden type(s) {extra_types} in {services_c}")
    else:
        print(f"[=] No changes needed in {services_c}")


def main() -> None:
    if len(sys.argv) < 2:
        raise SystemExit("Usage: susfs_hide_rom_selinux_types.py <kernel_dir> [type ...]")
    kernel_dir = pathlib.Path(sys.argv[1])
    types = sys.argv[2:] or ["adbroot"]
    for t in types:
        if not t.replace("_", "").isalnum():
            raise SystemExit(f"Invalid SELinux type name: {t!r}")
    patch_services_c(kernel_dir, types)


if __name__ == "__main__":
    main()
