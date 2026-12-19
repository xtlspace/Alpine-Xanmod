#!/usr/bin/env python3
"""Trim non-virt XanMod changes from an extracted XanMod source tree.

1. Find the XanMod tag commit and its upstream merge base on GitLab.
2. Select commits whose subjects are listed in scripts/xanmod-drop.txt.
3. Download their patches from GitLab and apply them in reverse
   (newest-to-oldest) to the extracted source tree.
4. Emit one forward unified diff: xanmod-trim.patch (original -> trimmed).
   The APKBUILD prepare() applies this forward patch to the unmodified
   XanMod tarball; the trimmed tree in this script is then ready for config
   generation and local validation.
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

API = "https://gitlab.com/api/v4/projects/xanmod%2Flinux"
WEB = "https://gitlab.com/xanmod/linux"
USER_AGENT = "alpine-xanmod-trim/1.0"


def http_get(url: str, timeout: int = 60) -> bytes:
    last_err: Exception | None = None
    for attempt in range(4):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                return resp.read()
        except Exception as exc:  # noqa: BLE001
            last_err = exc
            if attempt < 3:
                time.sleep(2 * (attempt + 1))
    raise RuntimeError(f"GET {url} failed: {last_err}")


def get_json(path: str):
    return json.loads(http_get(API + path).decode("utf-8"))


def get_commit(ref: str):
    return get_json("/repository/commits/" + urllib.parse.quote(ref, safe=""))


def find_upstream_base(tag: str) -> str:
    """Return the upstream Linux commit merged into the XanMod tag."""
    commit = get_commit(tag)
    parents = commit.get("parent_ids") or []
    if len(parents) == 2:
        # Tag directly on a merge commit: the second parent is upstream.
        return parents[1]
    if len(parents) == 1:
        merge = get_commit(parents[0])
        mparents = merge.get("parent_ids") or []
        if len(mparents) == 2:
            # XanMod merge commits are "Merge tag 'vX.Y.Z' into M.m":
            # parent 0 is the XanMod branch, parent 1 is the upstream tag.
            return mparents[1]
    # Fallback: walk up a few commits looking for a merge with a vX.Y.Z parent.
    cur = commit
    for _ in range(8):
        cps = cur.get("parent_ids") or []
        if len(cps) == 2:
            return cps[1]
        if not cps:
            break
        cur = get_commit(cps[0])
    raise RuntimeError(f"Could not determine upstream base for tag {tag}")


def parse_date(value: str) -> datetime:
    return datetime.fromisoformat(value.replace("Z", "+00:00")).astimezone(timezone.utc)


def extract_diff(patch_text: str) -> str:
    idx = patch_text.find("diff --git ")
    if idx < 0:
        raise RuntimeError("no diff --git section found in downloaded patch")
    return patch_text[idx:]


def diff_paths(diff: str) -> set[str]:
    paths: set[str] = set()
    for line in diff.splitlines():
        if not line.startswith("diff --git "):
            continue
        # Format: diff --git a/path b/path (paths are normally unquoted).
        rest = line[len("diff --git ") :]
        if " b/" not in rest:
            continue
        a_part, b_part = rest.split(" b/", 1)
        if a_part.startswith("a/"):
            a_part = a_part[2:]
        paths.add(a_part)
        paths.add(b_part)
    return paths


def run(cmd: list[str], **kwargs) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, check=True, **kwargs)


def main() -> int:
    if len(sys.argv) != 5:
        print(
            "usage: trim-xanmod.py <srctree> <tag> <drop-list> <output-patch>",
            file=sys.stderr,
        )
        return 2

    srctree = Path(sys.argv[1]).resolve()
    tag = sys.argv[2]
    drop_file = Path(sys.argv[3])
    patch_out = Path(sys.argv[4]).resolve()
    if not srctree.is_dir():
        raise SystemExit(f"source tree not found: {srctree}")

    drop_titles = [
        line.strip()
        for line in drop_file.read_text().splitlines()
        if line.strip() and not line.lstrip().startswith("#")
    ]
    drop_set = set(drop_titles)

    upstream = find_upstream_base(tag)
    print(f">> XanMod tag {tag}; upstream base {upstream[:12]}")
    compare = get_json(
        "/repository/compare?from="
        + urllib.parse.quote(upstream, safe="")
        + "&to="
        + urllib.parse.quote(tag, safe="")
        + "&straight=true&per_page=100"
    )
    commits = compare.get("commits", [])
    if not commits:
        raise SystemExit("ERROR: empty GitLab comparison between upstream and tag")

    selected = []
    present_titles = set()
    for item in commits:
        title = item.get("title", "")
        if title in drop_set:
            selected.append(item)
            present_titles.add(title)
    missing = drop_set - present_titles
    for title in sorted(missing):
        print(f"!! drop-list commit no longer present, ignored: {title}")

    if not selected:
        raise SystemExit("ERROR: none of the drop-list commits were found")

    # GitLab compare returns commits oldest-to-newest; reverse that order so
    # dependent follow-up commits are unwound before the commit they build on
    # (for example Steam Deck sysfs follow-up before the MFD base driver).
    selected.reverse()
    print(f">> Reverting {len(selected)} commits (newest first)")

    tmp = Path(tempfile.mkdtemp(prefix="xanmod-trim-"))
    try:
        patches: list[tuple[dict, Path, str]] = []
        all_paths: set[str] = set()
        for item in selected:
            sha = item["id"]
            title = item.get("title", "")
            raw = http_get(f"{WEB}/-/commit/{sha}.patch").decode("utf-8", "replace")
            diff = extract_diff(raw)
            p = tmp / f"{sha}.patch"
            p.write_text(diff)
            paths = diff_paths(diff)
            all_paths |= paths
            patches.append((item, p, diff))
            print(f"   - {title}")

        # Initialize a tiny git index containing only files touched by these
        # patches so git diff can generate a clean unified patch afterwards.
        git_dir = srctree / ".git"
        if git_dir.exists():
            shutil.rmtree(git_dir)
        run(["git", "-C", str(srctree), "init", "-q"])
        existing = sorted(p for p in all_paths if (srctree / p).exists())
        if existing:
            # Some XanMod top-level files (e.g. .gitlab-ci.yml) are matched by
            # the kernel's own .gitignore; force-add the known touched files.
            run(["git", "-C", str(srctree), "add", "-f", "-A", "--", *existing])

        for item, patch_file, diff in patches:
            sha = item["id"]
            title = item.get("title", "")
            try:
                run(
                    [
                        "git",
                        "-C",
                        str(srctree),
                        "apply",
                        "--reverse",
                        "--whitespace=nowarn",
                        str(patch_file),
                    ],
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                )
            except subprocess.CalledProcessError:
                # Context can shift because upstream moved slightly after the
                # original XanMod commit. Try GNU patch with fuzz before
                # giving up.
                try:
                    run(
                        [
                            "patch",
                            "--batch",
                            "--reverse",
                            "-p1",
                            "--fuzz=3",
                            "--no-backup-if-mismatch",
                            "-d",
                            str(srctree),
                            "-i",
                            str(patch_file),
                        ],
                        stdout=subprocess.PIPE,
                        stderr=subprocess.PIPE,
                    )
                except subprocess.CalledProcessError as exc:
                    print(
                        f"ERROR: could not revert {sha} ({title})\n"
                        f"{exc.stdout.decode(errors='replace')}\n"
                        f"{exc.stderr.decode(errors='replace')}",
                        file=sys.stderr,
                    )
                    return 1

        # Reverse application may recreate files deleted by XanMod; mark any
        # present touched path as intent-to-add so it appears in git diff.
        present = sorted(p for p in all_paths if (srctree / p).exists())
        if present:
            run(["git", "-C", str(srctree), "add", "-f", "-N", "--", *present])
        diff_data = subprocess.run(
            ["git", "-C", str(srctree), "diff", "--binary", "--no-ext-diff"],
            check=True,
            stdout=subprocess.PIPE,
        ).stdout
        if not diff_data.strip():
            raise SystemExit("ERROR: generated trim patch is empty")
        patch_out.parent.mkdir(parents=True, exist_ok=True)
        patch_out.write_bytes(diff_data)

        # Verify the generated forward patch applies cleanly in reverse to the
        # trimmed working tree.
        run(
            ["git", "-C", str(srctree), "apply", "--reverse", "--check", str(patch_out)],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        print(f">> Wrote {patch_out} ({len(diff_data)} bytes)")
        print(f">> Trimmed source tree: {srctree}")
        return 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
        # Keep the source tree free of git metadata so kernel version helpers
        # and source-package tooling see a clean tarball extraction.
        shutil.rmtree(srctree / ".git", ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
