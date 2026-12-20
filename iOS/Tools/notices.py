#!/usr/bin/env python3
"""Gather license and notice text from the locked Rust dependency graph."""
import json
import subprocess
from collections import defaultdict
from pathlib import Path

root = Path(__file__).resolve().parents[1]
data = json.loads(subprocess.check_output([
    "cargo", "metadata", "--locked", "--manifest-path", str(root / "Engine/Cargo.toml"),
    "--filter-platform", "aarch64-apple-ios", "--format-version", "1"
]))
texts = defaultdict(list)
packages = []
for package in sorted(data["packages"], key=lambda item: item["name"]):
    if not package["source"]:
        continue
    path = Path(package["manifest_path"]).parent
    name = package["name"] + " " + package["version"]
    files = sorted(item for item in path.iterdir() if item.is_file()
                   and item.name.upper().startswith(("LICENSE", "LICENCE", "COPYING", "COPYRIGHT", "NOTICE", "UNLICENSE")))
    if not files:
        raise RuntimeError(f"Check the licenses for {name}")
    packages.append(f'{name}   {package["license"] or "See license text"}')
    for file in files:
        message = file.read_text(encoding="utf-8").strip()
        if message and name not in texts[message]:
            texts[message].append(name)
sections = ["vizi.OG for iPhone\n\nRust libraries and build dependencies\n\n" + "\n".join(packages)]
sections.extend(", ".join(names) + "\n\n" + body for body, names in texts.items())
(root / "App/Notices.txt").write_text("\n\n──────────\n\n".join(sections) + "\n", encoding="utf-8")
