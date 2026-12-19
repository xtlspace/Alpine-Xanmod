#!/usr/bin/env python3
"""Update pkgver/_xanmod/sha512sums in kernel/APKBUILD for a XanMod tag."""
import hashlib
import pathlib
import re
import sys


def sha512_file(path: pathlib.Path) -> str:
    h = hashlib.sha512()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    if len(sys.argv) != 10:
        print(
            "usage: update-apkbuild.py <APKBUILD> <pkgver> <xanmod> "
            "<tarball> <trim-patch> <objtool-patch> "
            "<x64v1.config> <x64v2.config> <x64v3.config>",
            file=sys.stderr,
        )
        return 2

    apkbuild = pathlib.Path(sys.argv[1])
    pkgver = sys.argv[2]
    xanmod = sys.argv[3]
    tarball = pathlib.Path(sys.argv[4])
    trim_patch = pathlib.Path(sys.argv[5])
    objtool_patch = pathlib.Path(sys.argv[6])
    configs = [pathlib.Path(p) for p in sys.argv[7:10]]

    # Order must match the source= block in kernel/APKBUILD.
    source_entries = [
        (tarball, f"linux-{pkgver}-xanmod{xanmod}.tar.bz2"),
        (trim_patch, "xanmod-trim.patch"),
        (objtool_patch, "objtool-sigstack.patch"),
        (configs[0], "x64v1.config"),
        (configs[1], "x64v2.config"),
        (configs[2], "x64v3.config"),
    ]

    text = apkbuild.read_text()
    old_pkgver_match = re.search(r"^pkgver=(.*)$", text, re.M)
    if not old_pkgver_match:
        raise SystemExit("pkgver= line not found in APKBUILD")

    # pkgrel is derived from _xanmod/_pkgrev in APKBUILD, so only pkgver,
    # _xanmod and checksums need updating here.
    text = re.sub(r"^pkgver=.*$", f"pkgver={pkgver}", text, count=1, flags=re.M)
    text = re.sub(r"^_xanmod=.*$", f"_xanmod={xanmod}", text, count=1, flags=re.M)

    lines = []
    for path, name in source_entries:
        if not path.is_file():
            raise SystemExit(f"missing file: {path}")
        lines.append(f"{sha512_file(path)}  {name}")
    new_sums = 'sha512sums="\n' + "\n".join(lines) + '\n"'

    text, n = re.subn(r'sha512sums="\n(?:[0-9a-fA-F]{128}  .*\n)+"', new_sums, text, count=1)
    if n != 1:
        raise SystemExit("failed to replace sha512sums block in APKBUILD")

    apkbuild.write_text(text)
    print(f">> Updated {apkbuild} for {pkgver}-xanmod{xanmod}")
    for _, name in source_entries:
        print(f"   source: {name}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
