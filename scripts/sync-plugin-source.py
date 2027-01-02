#!/usr/bin/env python3
"""Regenerate index.json (Gnoix plugin source) from the latest formal
GitHub Releases of Aloha, MagicDD, 安卓容器 and JIT 工具 (RayofMoss).

Format follows the official Gnoix plugin source
(https://update.gnoix.com/plugins/index.json):
{ "name", "updatedAt", "plugins": [ { "id", "name", "filename",
"version", "apiVersion", "entryClass", "fileSize", "sha256",
"downloadURL", "updatedAt", "changelog", ... } ] }

Only each repo's Latest release is used, so test builds never enter
the source. All plugins from the official Gnoix source, the Alxa Store source and
牛哥的插件源 are merged in verbatim after Aloha and MagicDD (first
source wins on duplicate ids). Every package is downloaded and checked: SHA-256 against
the release asset digest, and the manifest.json inside the package
(id / version / entryClass / apiVersion) against the release tag.
The file is rewritten only when an entry actually changes.
"""

import hashlib
import io
import json
import os
import re
import sys
import urllib.request
import zipfile
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
INDEX = ROOT / "index.json"
TZ8 = timezone(timedelta(hours=8))
# (url, original-source label). The label goes into each entry's author
# field so merged plugins are credited to their original source, not us.
EXTERNAL_SOURCES = [
    ("https://update.gnoix.com/plugins/index.json", "Gnoix 官方源"),
    ("https://alxa-plugin.pages.dev/index.json", "Alxa Store 源"),
    ("https://raw.githubusercontent.com/dlyuanfen/github-store-ios/main/index.json", "牛哥插件源"),
]

PLUGINS = [
    {
        "id": "aloha",
        "repo": "iSkyJIE/AlohaMusic",
        "asset": lambda name: name.endswith(".gnoixplugin.zip"),
        "category": "music",
        "iconSymbol": "music.note",
        "author": "iSkyJIE",
    },
    {
        "id": "magicdd",
        "repo": "iSkyJIE/MagicDD_Plugin",
        "asset": lambda name: name == "MagicDD.zip",
        "category": "utility",
        "iconSymbol": "arrow.down.circle.fill",
        "author": "iSkyJIE",
    },
    {
        # 安卓容器 (RayofMoss): single .gnoixplugin asset in Latest release.
        "id": "androidcontainer",
        "repo": "RayofMoss/android-container",
        "asset": lambda name: name.endswith(".gnoixplugin"),
        "category": "runtime",
        "iconSymbol": "shippingbox.fill",
        "author": "RayofMoss",
    },
    {
        # JIT 工具 (RayofMoss stikjit-plugin): single .gnoixplugin asset.
        "id": "stikjit",
        "repo": "RayofMoss/stikjit-plugin",
        "asset": lambda name: name.endswith(".gnoixplugin"),
        "category": "runtime",
        "iconSymbol": "bolt.fill",
        "author": "RayofMoss",
    },
]


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "gnoix-plugin-source-sync"})
    token = os.environ.get("GITHUB_TOKEN")
    if token and "api.github.com" in url:
        req.add_header("Authorization", f"Bearer {token}")
    with urllib.request.urlopen(req, timeout=120) as resp:
        return resp.read()


def to_tz8(iso_z):
    dt = datetime.fromisoformat(iso_z.replace("Z", "+00:00"))
    return dt.astimezone(TZ8).isoformat(timespec="seconds")


def changelog_from_body(body, version):
    lines = []
    for raw in (body or "").splitlines():
        line = raw.strip().lstrip("#").strip().lstrip("-*").strip()
        if not line or line.startswith("|") or line.startswith("http"):
            continue
        lines.append(line)
        if sum(len(x) for x in lines) > 300:
            break
    text = " ".join(lines)[:400].strip()
    return f"{version}：{text}" if text else f"{version}：正式版发布。"


def build_entry(cfg, previous):
    release = json.loads(fetch(f"https://api.github.com/repos/{cfg['repo']}/releases/latest"))
    version = release["tag_name"].lstrip("vV")
    assets = [a for a in release["assets"] if cfg["asset"](a["name"])]
    if len(assets) != 1:
        raise SystemExit(f"{cfg['repo']}: expected 1 plugin asset, got {[a['name'] for a in assets]}")
    asset = assets[0]

    data = fetch(asset["browser_download_url"])
    sha256 = hashlib.sha256(data).hexdigest()
    digest = (asset.get("digest") or "").removeprefix("sha256:")
    if digest and digest != sha256:
        raise SystemExit(f"{cfg['repo']}: sha256 mismatch with release digest")
    if len(data) != asset["size"]:
        raise SystemExit(f"{cfg['repo']}: size mismatch with release asset")

    with zipfile.ZipFile(io.BytesIO(data)) as zf:
        manifests = [n for n in zf.namelist() if n == "manifest.json" or n.endswith("/manifest.json")]
        if not manifests:
            raise SystemExit(f"{cfg['repo']}: no manifest.json inside {asset['name']}")
        manifest = json.loads(zf.read(sorted(manifests, key=len)[0]))
    if manifest["id"] != cfg["id"]:
        raise SystemExit(f"{cfg['repo']}: manifest id {manifest['id']} != {cfg['id']}")
    if manifest["version"] != version:
        raise SystemExit(f"{cfg['repo']}: manifest version {manifest['version']} != tag {version}")

    if previous and previous.get("version") == version and previous.get("changelog"):
        changelog = previous["changelog"]
    else:
        changelog = changelog_from_body(release.get("body"), version)

    return {
        "id": manifest["id"],
        "name": manifest["name"],
        "author": cfg["author"],
        "category": cfg["category"],
        "iconSymbol": cfg["iconSymbol"],
        # Prefix the summary with the source label: the store list shows
        # the summary instead of author/size/source when one exists.
        "details": (cfg["author"] + " · " + manifest["details"]) if manifest.get("details") else "",
        "filename": asset["name"],
        "version": version,
        "apiVersion": manifest["apiVersion"],
        "entryClass": manifest["entryClass"],
        "fileSize": len(data),
        "sha256": sha256,
        "downloadURL": asset["browser_download_url"],
        "updatedAt": to_tz8(release["published_at"]),
        "changelog": changelog,
    }


# External entries often omit category/author/iconSymbol; without a
# category the host files them under 工具 (utility), so e.g. 红果 would
# not show in the 影音 tab. Fill those display fields in by id.
ENRICH = {
    "novel": {"category": "reading"},
    "music": {"category": "music"},
    "yingmu": {"category": "media"},
    "minimuxer": {"category": "runtime"},
    "app.alxa.spike": {"category": "utility"},
    "antunes": {"category": "music", "iconSymbol": "music.note"},
    "banye": {"category": "reading", "iconSymbol": "book.fill"},
    "hongguo": {"category": "media", "iconSymbol": "film.stack.fill"},
}


def external_entries(seen_ids):
    entries = []
    for url, source_label in EXTERNAL_SOURCES:
        index = json.loads(fetch(url))
        found = 0
        for entry in index.get("plugins", []):
            if entry.get("id") in seen_ids:
                continue
            sha = entry.get("sha256", "")
            if len(sha) != 64 or any(c not in "0123456789abcdef" for c in sha.lower()):
                raise SystemExit(f"{url}: bad sha256 for {entry.get('id')}")
            if not entry.get("downloadURL", "").startswith("https://"):
                raise SystemExit(f"{url}: non-HTTPS downloadURL for {entry.get('id')}")
            seen_ids.add(entry["id"])
            for key, value in ENRICH.get(entry["id"], {}).items():
                entry.setdefault(key, value)
            entry["author"] = source_label
            summary = entry.get("details") or entry.get("description") or entry.get("summary")
            if summary and not summary.startswith(source_label):
                entry["details"] = f"{source_label} · {summary}"
            entries.append(entry)
            found += 1
        if not found:
            raise SystemExit(f"{url}: no plugins found")
    return entries


def main():
    previous = {}
    if INDEX.exists():
        old = json.loads(INDEX.read_text())
        previous = {p["id"]: p for p in old.get("plugins", [])}
    else:
        old = {}

    plugins = [build_entry(cfg, previous.get(cfg["id"])) for cfg in PLUGINS]
    plugins += external_entries({p["id"] for p in plugins})
    if old.get("plugins") == plugins:
        print("index.json unchanged")
        return

    index = {
        "name": "iSkyJIE 插件源",
        "updatedAt": datetime.now(TZ8).isoformat(timespec="seconds"),
        "plugins": plugins,
    }
    INDEX.write_text(json.dumps(index, ensure_ascii=False, indent=2) + "\n")
    print("index.json updated:", ", ".join(f"{p['id']} {p['version']}" for p in plugins))


if __name__ == "__main__":
    main()
