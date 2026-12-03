#!/usr/bin/env python3
# Subject: [PATCH] tu/z: TU_Z_BGRA_SWAP default off in the glibc (Winlator) build
"""Turnip-Z port, glibc build only: turn the BGRA8 colour swap off by default.

The swap from 09-tu-z-bgra-swap.py / 11-tu-z-bgra-companion.py gives a blue
picture inside Winlator. The Android build handles that with
12-tu-z-bgra-winlator-off.py, which detects Winlator at run time, but that
detection only exists under __ANDROID__ and always answers "no" in a glibc
build. A glibc driver is only ever loaded by Winlator, so no detection is
needed: the default is simply false.

Runs after the common patches (patches/), so the option line is either still
the original one from 09/11 (default true) or the one patch 12 rewrote
(default !tu_z_is_winlator()). Both are replaced with false. TU_Z_BGRA_SWAP=1
in the environment still turns the swap on.

Run from the Mesa source root. Each file is changed completely or not at all.
"""
import sys

NAME = "12-tu-z-bgra-off.py"
FILES = [
    "src/freedreno/fdl/fd6_format_table.c",
    "src/freedreno/vulkan/tu_pipeline.cc",
    "src/freedreno/vulkan/tu_clear_blit.cc",
]
PREFIX = 'DEBUG_GET_ONCE_BOOL_OPTION(tu_z_bgra_swap, "TU_Z_BGRA_SWAP", '
OLDS = [PREFIX + "true)\n", PREFIX + "!tu_z_is_winlator())\n"]
NEW = PREFIX + "false)\n"


def main():
    todo = {}
    for path in FILES:
        try:
            s = open(path, encoding="utf-8").read()
        except OSError:
            continue
        if NEW in s:
            print(f"{NAME}: already applied")
            return 0
        n = sum(s.count(old) for old in OLDS)
        if n == 1:
            todo[path] = s
        elif n > 1:
            print(f"{NAME}: WARNING option line matched {n}x in {path}; patch skipped")
            return 0
    if not todo:
        print(f"{NAME}: WARNING TU_Z_BGRA_SWAP option not found (09/11 missing or "
              f"changed upstream); patch skipped")
        return 0
    for path, s in todo.items():
        for old in OLDS:
            s = s.replace(old, NEW)
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write(s)
    print(f"{NAME}: applied (TU_Z_BGRA_SWAP default off, {len(todo)} file(s))")
    return 0


if __name__ == "__main__":
    sys.exit(main())
