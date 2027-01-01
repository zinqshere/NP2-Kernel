#!/usr/bin/env python3
"""Register a SUSFS AVD override for shell -> su:process query checks.

This changes the SUSFS user-query view only. It does not alter the underlying
SELinux policy or grant/revoke real process-transition permissions.
"""

from __future__ import annotations

import pathlib
import sys


DECLARATION = (
    "extern int susfs_add_sus_avd_allowed_by_type("
    "u32 s_type, u32 t_type, u32 c_type, u32 orig_avd_allowed);"
)
FUNCTION_NAME = "susfs_add_sus_avd_allowed_by_type("
REGISTRATION_CALL = (
    "susfs_add_sus_avd_allowed_by_type("
    "sus_s->value, sus_t->value, sus_c->value, 0);"
)
EXTERN_ANCHOR = "extern bool susfs_is_sus_type_rcu(u32 sid);"
COMMIT_ANCHOR = "\t/* Load the policycaps from the new policy */"


def patch_services_c(kernel_dir: pathlib.Path) -> None:
    services_c = kernel_dir / "security" / "selinux" / "ss" / "services.c"
    if not services_c.is_file():
        raise SystemExit(f"ERROR: {services_c} not found")

    src = services_c.read_text(encoding="utf-8")

    # Count before changing anything: an ambiguous source must fail closed.
    declaration_count = src.count(DECLARATION)
    function_name_count = src.count(FUNCTION_NAME)
    registration_count = src.count(REGISTRATION_CALL)

    if declaration_count > 1 or registration_count > 1:
        raise SystemExit(
            "ERROR: duplicate SUSFS shell -> su:process declaration/registration "
            f"(declarations={declaration_count}, registrations={registration_count})"
        )

    if registration_count == 1:
        if declaration_count != 1 or function_name_count != 2:
            raise SystemExit(
                "ERROR: existing shell -> su:process registration has an "
                "inconsistent SUSFS declaration/call state"
            )
        print(f"[=] shell -> su:process AVD registration already present in {services_c}")
        return

    # A function-name occurrence without the exact expected declaration is
    # unexpected source state; do not silently skip or layer another hook.
    if function_name_count != declaration_count:
        raise SystemExit(
            "ERROR: unexpected susfs_add_sus_avd_allowed_by_type() occurrence "
            f"(declarations={declaration_count}, occurrences={function_name_count})"
        )

    if declaration_count == 0:
        if src.count(EXTERN_ANCHOR) != 1:
            raise SystemExit(
                f"ERROR: expected exactly one SUSFS extern anchor in {services_c}; "
                "is SUSFS applied?"
            )
        src = src.replace(
            EXTERN_ANCHOR,
            EXTERN_ANCHOR + "\n" + DECLARATION,
            1,
        )

    if src.count(COMMIT_ANCHOR) != 1:
        raise SystemExit(
            f"ERROR: expected exactly one selinux_policy_commit anchor in {services_c}"
        )

    injection = (
        "#ifdef CONFIG_KSU_SUSFS\n"
        "\t{\n"
        "\t\tint susfs_rc;\n"
        '\t\tstruct type_datum *sus_s = symtab_search(&newpolicy->policydb.p_types, "shell");\n'
        '\t\tstruct type_datum *sus_t = symtab_search(&newpolicy->policydb.p_types, "su");\n'
        '\t\tstruct class_datum *sus_c = symtab_search(&newpolicy->policydb.p_classes, "process");\n'
        "\n"
        "\t\tif (sus_s && !sus_s->attribute && sus_t && !sus_t->attribute && sus_c) {\n"
        f"\t\t\tsusfs_rc = {REGISTRATION_CALL}\n"
        '\t\t\tif (susfs_rc)\n'
        '\t\t\t\tpr_warn("SUSFS: failed to register shell -> su:process AVD override: %d\\n", susfs_rc);\n'
        "\t\t} else {\n"
        '\t\t\tpr_warn("SUSFS: shell, su, or process policy symbol not found; AVD override not registered\\n");\n'
        "\t\t}\n"
        "\t}\n"
        "#endif /* CONFIG_KSU_SUSFS */\n\n"
    )

    patched = src.replace(COMMIT_ANCHOR, injection + COMMIT_ANCHOR, 1)

    # Verify the exact postcondition before writing the source file.
    if (
        patched.count(DECLARATION) != 1
        or patched.count(REGISTRATION_CALL) != 1
        or patched.count(FUNCTION_NAME) != 2
    ):
        raise SystemExit("ERROR: post-patch validation failed; services.c was not written")

    services_c.write_text(patched, encoding="utf-8")
    print(f"[+] Registered shell -> su:process AVD query override in {services_c}")


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("Usage: susfs_hide_shell_su_transition.py <kernel_dir>")
    patch_services_c(pathlib.Path(sys.argv[1]))


if __name__ == "__main__":
    main()
