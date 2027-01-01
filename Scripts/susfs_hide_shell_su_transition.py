#!/usr/bin/env python3
"""Spoof shell -> su:process access queries via SUSFS SUS_AVD_ALLOWED_HLIST.

On user-reported builds with LineageOS or root sepolicy rules, unprivileged
queries via android.os.SELinux.checkSELinuxAccess() (which go through
susfs_security_compute_av_user()) can observe `shell -> su:process transition`
as allowed.

This script hooks selinux_policy_commit() in security/selinux/ss/services.c to
register (shell, su, process) -> 0 via susfs_add_sus_avd_allowed_by_type().
The real SELinux policy and actual shell/su access remain untouched; only the
unprivileged query path spoofed by SUSFS returns denied.
"""

from __future__ import annotations

import pathlib
import sys


def patch_services_c(kernel_dir: pathlib.Path) -> None:
    services_c = kernel_dir / "security" / "selinux" / "ss" / "services.c"
    if not services_c.is_file():
        raise SystemExit(f"ERROR: {services_c} not found")

    src = services_c.read_text(encoding="utf-8")

    # 1. Declare susfs_add_sus_avd_allowed_by_type alongside existing SUSFS externs.
    extern_anchor = "extern bool susfs_is_sus_type_rcu(u32 sid);\n"
    extern_line = (
        "extern int susfs_add_sus_avd_allowed_by_type("
        "u32 s_type, u32 t_type, u32 c_type, u32 orig_avd_allowed);\n"
    )
    if extern_line not in src:
        if extern_anchor not in src:
            raise SystemExit(
                f"ERROR: SUSFS extern anchor not found in {services_c}; "
                "is SUSFS applied?"
            )
        src = src.replace(extern_anchor, extern_anchor + extern_line, 1)

    # 2. Register (shell, su, process) -> 0 inside selinux_policy_commit().
    commit_anchor = "\t/* Load the policycaps from the new policy */\n"
    if commit_anchor not in src:
        raise SystemExit(f"ERROR: selinux_policy_commit anchor not found in {services_c}")

    if "susfs_add_sus_avd_allowed_by_type(" in src:
        print(f"[=] shell -> su:process AVD spoof already registered in {services_c}")
        return

    injection = (
        "#ifdef CONFIG_KSU_SUSFS\n"
        "\t{\n"
        '\t\tstruct type_datum *sus_s = symtab_search(&newpolicy->policydb.p_types, "shell");\n'
        '\t\tstruct type_datum *sus_t = symtab_search(&newpolicy->policydb.p_types, "su");\n'
        '\t\tstruct class_datum *sus_c = symtab_search(&newpolicy->policydb.p_classes, "process");\n'
        "\n"
        "\t\tif (sus_s && !sus_s->attribute && sus_t && !sus_t->attribute && sus_c)\n"
        "\t\t\tsusfs_add_sus_avd_allowed_by_type(sus_s->value, sus_t->value, sus_c->value, 0);\n"
        "\t}\n"
        "#endif // #ifdef CONFIG_KSU_SUSFS\n\n"
    )
    src = src.replace(commit_anchor, injection + commit_anchor, 1)
    services_c.write_text(src, encoding="utf-8")
    print(f"[+] Registered shell -> su:process AVD spoof in {services_c}")


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("Usage: susfs_hide_shell_su_transition.py <kernel_dir>")
    patch_services_c(pathlib.Path(sys.argv[1]))


if __name__ == "__main__":
    main()
