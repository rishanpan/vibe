#!/usr/bin/env python3
"""Download Vibe's built-in asset packs from their original sources.

The pack contents are not stored in the git repository. This script reads
sidecars/vibe_kit/packs/sources.json, downloads each asset from Poly Haven,
ambientCG, Kenney or Quaternius, or from the hd-assets release on GitHub for the
HD packs, and writes one folder per pack under
vibe-packs/ (gitignored), each with a manifest.json.

Usage:
  python3 scripts/fetch_packs.py                  # all packs
  python3 scripts/fetch_packs.py nature city      # selected packs
  python3 scripts/fetch_packs.py --include-optional
  python3 scripts/fetch_packs.py --out /path/to/vibe-packs
  python3 scripts/fetch_packs.py --list

Only the Python standard library is needed. Downloads are skipped when the
file is already present with the expected size, so reruns are cheap.
"""

import argparse
import hashlib
import http.cookiejar
import json
import os
import re
import shutil
import struct
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile

LICENSE_URLS = {
    "CC0-1.0": "https://creativecommons.org/publicdomain/zero/1.0/",
    "CC-BY-4.0": "https://creativecommons.org/licenses/by/4.0/",
    "MIT": "https://opensource.org/license/mit",
}

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCES = os.path.join(ROOT, "sidecars", "vibe_kit", "packs", "sources.json")
UA = "Mozilla/5.0 (compatible; vibe-fetch-packs/1.0)"

LICENSES = {
    "polyhaven": {
        "license": "CC0-1.0",
        "license_url": "https://polyhaven.com/license",
        "author": "Poly Haven",
    },
    "ambientcg": {
        "license": "CC0-1.0",
        "license_url": "https://docs.ambientcg.com/license/",
        "author": "ambientCG (Lennart Demes)",
    },
    "kenney": {
        "license": "CC0-1.0",
        "license_url": "https://kenney.nl/assets",
        "author": "Kenney",
    },
    "quaternius": {
        "license": "CC0-1.0",
        "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
        "author": "Quaternius",
    },
}


def log(msg):
    print(msg, flush=True)


def _open(url, data=None, headers=None, timeout=120):
    h = {"User-Agent": UA}
    if headers:
        h.update(headers)
    req = urllib.request.Request(url, data=data, headers=h)
    return urllib.request.urlopen(req, timeout=timeout)


def get_json(url, data=None, headers=None):
    last = None
    for attempt in range(4):
        try:
            with _open(url, data=data, headers=headers) as r:
                return json.loads(r.read().decode("utf-8"))
        except Exception as e:  # network hiccups: retry with backoff
            last = e
            time.sleep(2 * (attempt + 1))
    raise RuntimeError("failed to fetch %s: %s" % (url, last))


def sha256_of(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def md5_of(path):
    h = hashlib.md5()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def download(url, dest, md5=None, headers=None):
    """Download url to dest unless it is already there. Returns bytes on disk."""
    if os.path.exists(dest) and os.path.getsize(dest) > 0:
        if md5 is None or md5_of(dest) == md5:
            return os.path.getsize(dest)
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    tmp = dest + ".part"
    last = None
    for attempt in range(4):
        try:
            with _open(url, headers=headers, timeout=300) as r, open(tmp, "wb") as f:
                shutil.copyfileobj(r, f, 1 << 20)
            if md5 and md5_of(tmp) != md5:
                raise RuntimeError("md5 mismatch for %s" % url)
            os.replace(tmp, dest)
            return os.path.getsize(dest)
        except Exception as e:
            last = e
            time.sleep(2 * (attempt + 1))
    if os.path.exists(tmp):
        os.remove(tmp)
    raise RuntimeError("download failed %s: %s" % (url, last))


def rel_files(folder):
    out = []
    for base, _dirs, files in os.walk(folder):
        for f in files:
            out.append(os.path.relpath(os.path.join(base, f), folder).replace(os.sep, "/"))
    return sorted(out)


def folder_size(folder):
    total = 0
    for base, _dirs, files in os.walk(folder):
        for f in files:
            total += os.path.getsize(os.path.join(base, f))
    return total


def pick_model_file(folder):
    files = rel_files(folder)
    for ext in (".glb", ".gltf"):
        cands = [f for f in files if f.lower().endswith(ext)]
        if cands:
            # Prefer the shallowest path, then alphabetical.
            cands.sort(key=lambda f: (f.count("/"), f))
            return cands[0]
    return None


# ---------------------------------------------------------------- Poly Haven

_ph_cache = {}


def ph_assets(kind):
    if kind not in _ph_cache:
        _ph_cache[kind] = get_json("https://api.polyhaven.com/assets?t=" + kind)
    return _ph_cache[kind]


def ph_meta(kind, asset_id):
    info = ph_assets(kind).get(asset_id, {})
    authors = info.get("authors") or {}
    author = "Poly Haven"
    if authors:
        author = "Poly Haven (%s)" % ", ".join(sorted(authors.keys()))
    tags = [t for t in info.get("tags", [])][:12]
    cats = [c for c in info.get("categories", []) if not c.startswith("collection:")]
    return info.get("name", asset_id), author, tags, cats


def fetch_polyhaven_model(asset_id, dest, res):
    files = get_json("https://api.polyhaven.com/files/" + asset_id)
    gltf = files.get("gltf", {})
    order = [res, "2k", "1k", "4k"]
    chosen = next((r for r in order if r in gltf), None)
    if chosen is None:
        raise RuntimeError("no glTF download for " + asset_id)
    entry = gltf[chosen]["gltf"]
    name = os.path.basename(entry["url"])
    download(entry["url"], os.path.join(dest, name), entry.get("md5"))
    for rel, inc in entry.get("include", {}).items():
        download(inc["url"], os.path.join(dest, rel), inc.get("md5"))
    # Foliage opacity maps are not referenced by the glTF; keep them next to the textures.
    for key, val in files.items():
        if key.endswith("_alpha") or key.endswith("_mask"):
            r = chosen if chosen in val else ("1k" if "1k" in val else None)
            if r and "png" in val[r]:
                png = val[r]["png"]
                download(png["url"], os.path.join(dest, "textures", os.path.basename(png["url"])), png.get("md5"))
    return chosen


def fetch_polyhaven_texture(asset_id, dest, res):
    files = get_json("https://api.polyhaven.com/files/" + asset_id)
    chosen = None
    maps = {}
    if "Diffuse" not in files:
        # Some materials only ship colour variants (col_1, col_2, ...).
        cols = sorted(k for k in files if k.lower().startswith("col"))
        if cols:
            files = dict(files)
            files["Diffuse"] = files[cols[0]]
    for key, short in (("Diffuse", "diff"), ("nor_gl", "nor_gl"), ("arm", "arm"), ("Displacement", "disp"), ("Rough", "rough"), ("AO", "ao")):
        val = files.get(key)
        if not isinstance(val, dict):
            continue
        r = next((x for x in (res, "2k", "1k", "4k") if x in val), None)
        if r is None:
            continue
        fmt = "jpg" if "jpg" in val[r] else ("png" if "png" in val[r] else None)
        if fmt is None:
            continue
        f = val[r][fmt]
        fname = os.path.basename(f["url"])
        download(f["url"], os.path.join(dest, fname), f.get("md5"))
        maps[short] = fname
        chosen = chosen or r
    return chosen, maps


# ---------------------------------------------------------------- ambientCG


def fetch_ambientcg(asset_id, dest, res):
    attr = res.upper() + "-JPG"
    url = "https://ambientcg.com/get?file=%s_%s.zip" % (asset_id, attr)
    marker = os.path.join(dest, ".complete_" + attr)
    legacy = os.path.join(dest, "%s_%s_Color.jpg" % (asset_id, attr))
    if not os.path.exists(marker) and not os.path.exists(legacy):
        zpath = os.path.join(dest, "_%s.zip" % asset_id)
        download(url, zpath)
        with zipfile.ZipFile(zpath) as z:
            for n in z.namelist():
                if n.endswith("/") or "_NormalDX" in n:
                    continue
                # Skip the bundled source/engine files; only the texture maps are needed.
                if n.lower().endswith((".blend", ".usdc", ".mtlx", ".tres", ".usd", ".usda")) or n.lower() == (asset_id + ".png").lower():
                    continue
                z.extract(n, dest)
        os.remove(zpath)
        with open(marker, "w") as f:
            f.write(attr + "\n")
    maps = {}
    suffixes = (("color", "diff"), ("normalgl", "nor_gl"), ("roughness", "rough"),
                ("ambientocclusion", "ao"), ("displacement", "disp"), ("metalness", "metal"),
                ("opacity", "opacity"))
    for f in rel_files(dest):
        low = f.lower()
        if not low.endswith(".jpg") or ("_" + attr.lower() + "_") not in low:
            continue
        stem = low[:-4]
        for suffix, key in suffixes:
            if stem.endswith("_" + suffix):
                maps[key] = f
    return maps


# ---------------------------------------------------------------- Kenney


def kenney_zip(slug, cache_dir):
    page_url = "https://kenney.nl/assets/" + slug
    with _open(page_url) as r:
        html = r.read().decode("utf-8", "replace")
    m = re.search(r"data-download-id='([0-9a-f]+)'", html)
    if not m:
        raise RuntimeError("could not find the download id on " + page_url)
    link = get_json("https://kenney.nl/download-link/" + m.group(1), headers={"Referer": page_url, "Accept": "application/json"})
    if "url" not in link:
        raise RuntimeError("Kenney did not return a download url for " + slug)
    zpath = os.path.join(cache_dir, "kenney_%s.zip" % slug)
    if not os.path.exists(zpath):
        download(link["url"], zpath, headers={"Referer": page_url})
    return zpath


# ---------------------------------------------------------------- itch.io (Quaternius)


def itch_zip(user, game, name_filter, cache_dir):
    base = "https://%s.itch.io/%s" % (user, game)
    jar = http.cookiejar.CookieJar()
    opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))

    def req(url, data=None, xhr=False):
        h = {"User-Agent": UA}
        if xhr:
            h["X-Requested-With"] = "XMLHttpRequest"
        r = opener.open(urllib.request.Request(url, data=data, headers=h), timeout=120)
        return r.read()

    req(base)
    dl = json.loads(req(base + "/download_url", data=b"", xhr=True))
    page = req(dl["url"]).decode("utf-8", "replace")
    csrf = re.search(r'csrf_token" value="([^"]*)', page).group(1)
    uploads = re.findall(r'data-upload_id="(\d+)".*?<strong class="name" title="([^"]+)"', page, re.S)
    for uid, name in uploads:
        if name_filter and name_filter.lower() not in name.lower():
            continue
        zpath = os.path.join(cache_dir, "%s_%s.zip" % (user, game))
        if os.path.exists(zpath) and zipfile.is_zipfile(zpath):
            return zpath, name
        body = urllib.parse.urlencode({"csrf_token": csrf}).encode()
        info = json.loads(req("%s/file/%s?source=view_game&as_props=1" % (base, uid), data=body, xhr=True))
        if "url" not in info:
            raise RuntimeError("itch.io did not return a file url for %s: %s" % (game, info))
        os.makedirs(cache_dir, exist_ok=True)
        tmp = zpath + ".part"
        with urllib.request.urlopen(urllib.request.Request(info["url"], headers={"User-Agent": UA}), timeout=600) as r, open(tmp, "wb") as f:
            shutil.copyfileobj(r, f, 1 << 20)
        os.replace(tmp, zpath)
        return zpath, name
    raise RuntimeError("no matching upload on " + base)


def _matches(name, prefixes):
    for k in prefixes:
        if name.startswith(k) or ("/" + k) in name:
            return True
    return False


def extract_zip(zpath, dest, keep=None, drop=None):
    os.makedirs(dest, exist_ok=True)
    with zipfile.ZipFile(zpath) as z:
        for n in z.namelist():
            if n.endswith("/"):
                continue
            if keep and not _matches(n, keep):
                continue
            if drop and any(d in n for d in drop):
                continue
            z.extract(n, dest)


def zip_assets(folder, kind_tags):
    """Turn an extracted kit into one manifest entry per model (or per kit if it has none)."""
    entries = []
    for base, _dirs, files in os.walk(folder):
        for f in files:
            low = f.lower()
            if low.endswith(".glb") or low.endswith(".gltf"):
                rel = os.path.relpath(os.path.join(base, f), folder).replace(os.sep, "/")
                entries.append(rel)
    return sorted(entries)


def read_gltf(path):
    with open(path, "rb") as f:
        if path.lower().endswith(".gltf"):
            return json.load(f)
        h = f.read(20)
        if len(h) < 20 or h[:4] != b"glTF":
            return {}
        n = struct.unpack("<I", h[12:16])[0]
        return json.loads(f.read(n))


def add_metadata(pack_dir, assets):
    """Add consistent metadata and reference the transparency maps and existing tree impostors."""
    all_tags = set()
    for a in assets:
        a["source_url"] = a["source"]
        full = os.path.join(pack_dir, a["file"])
        res = a.get("lods", [None])[0] if a.get("lods") and isinstance(a["lods"][0], str) else None
        if a.get("lods") and isinstance(a["lods"][0], dict):
            continue
        a["texture_resolution"] = res
        lods = [{"level": 0, "file": a["file"], "texture_resolution": res}]
        if full.lower().endswith((".gltf", ".glb")):
            d = read_gltf(full)
            tris = 0
            acc = d.get("accessors", [])
            for mesh in d.get("meshes", []):
                for prim in mesh.get("primitives", []):
                    if prim.get("mode", 4) != 4:
                        continue
                    idx = prim.get("indices", prim.get("attributes", {}).get("POSITION"))
                    if idx is not None and idx < len(acc):
                        tris += acc[idx].get("count", 0) // 3
            lods[0]["triangles"] = tris
            if d.get("animations"):
                a["animations"] = [an.get("name", "") for an in d["animations"]]
            folder = os.path.dirname(full)
            alpha = [os.path.relpath(os.path.join(folder, f), pack_dir).replace(os.sep, "/")
                     for f in rel_files(folder)
                     if ("_alpha_" in os.path.basename(f).lower()) and f.lower().endswith(".png")] if a["id"].startswith("polyhaven/") else []
            if alpha:
                a["opacity_maps"] = alpha
        if a["id"].startswith("polyhaven/"):
            aid = a["id"].split("/", 1)[1]
            trees = os.path.join(ROOT, "sidecars", "vibe_kit", "assets", "trees")
            if os.path.isdir(trees):
                impostors = sorted(f for f in os.listdir(trees) if f.startswith(aid) and f.endswith("_impostor.png"))
                if impostors:
                    tail = lambda f: re.fullmatch(re.escape(aid) + r"(_[a-z])?_impostor\.png", f)
                    impostors = [f for f in impostors if tail(f)]
                for f in impostors:
                    lods.append({"level": 1, "type": "impostor", "file": "res://vibe_kit/assets/trees/" + f})
        a["lods"] = lods
        all_tags.update(a.get("tags", []))
    return sorted(all_tags)


# ---------------------------------------------------------------- packs


def build_pack(pack_id, spec, out_root, res, include_optional, cache_dir):
    pack_dir = os.path.join(out_root, pack_id)
    os.makedirs(pack_dir, exist_ok=True)
    assets = []
    errors = []
    for src in spec["sources"]:
        if src.get("optional") and not include_optional:
            continue
        stype = src["type"]
        try:
            if stype == "polyhaven_model":
                for aid in src["ids"]:
                    dest = os.path.join(pack_dir, "polyhaven", aid)
                    log("  [%s] polyhaven model %s" % (pack_id, aid))
                    chosen = fetch_polyhaven_model(aid, dest, res)
                    name, author, tags, cats = ph_meta("models", aid)
                    assets.append({
                        "id": "polyhaven/" + aid,
                        "name": name,
                        "type": "model",
                        "file": "polyhaven/%s/%s" % (aid, pick_model_file(dest)),
                        "license": "CC0-1.0",
                        "author": author,
                        "source": "https://polyhaven.com/a/" + aid,
                        "tags": sorted(set(src.get("tags", []) + cats)),
                        "lods": [chosen],
                        "bytes": folder_size(dest),
                    })
            elif stype == "polyhaven_texture":
                for aid in src["ids"]:
                    dest = os.path.join(pack_dir, "polyhaven", aid)
                    log("  [%s] polyhaven texture %s" % (pack_id, aid))
                    chosen, maps = fetch_polyhaven_texture(aid, dest, res)
                    name, author, tags, cats = ph_meta("textures", aid)
                    assets.append({
                        "id": "polyhaven/" + aid,
                        "name": name,
                        "type": "material",
                        "file": "polyhaven/%s/%s" % (aid, maps.get("diff", "")),
                        "maps": {k: "polyhaven/%s/%s" % (aid, v) for k, v in maps.items()},
                        "license": "CC0-1.0",
                        "author": author,
                        "source": "https://polyhaven.com/a/" + aid,
                        "tags": sorted(set(src.get("tags", []) + cats)),
                        "lods": [chosen],
                        "bytes": folder_size(dest),
                    })
            elif stype == "ambientcg":
                for aid in src["ids"]:
                    dest = os.path.join(pack_dir, "ambientcg", aid)
                    log("  [%s] ambientCG %s" % (pack_id, aid))
                    maps = fetch_ambientcg(aid, dest, res)
                    assets.append({
                        "id": "ambientcg/" + aid,
                        "name": aid,
                        "type": "material",
                        "file": "ambientcg/%s/%s" % (aid, maps.get("diff", "")),
                        "maps": {k: "ambientcg/%s/%s" % (aid, v) for k, v in maps.items()},
                        "license": "CC0-1.0",
                        "author": LICENSES["ambientcg"]["author"],
                        "source": "https://ambientcg.com/view?id=" + aid,
                        "tags": src.get("tags", []),
                        "lods": [res],
                        "bytes": folder_size(dest),
                    })
            elif stype == "kenney":
                slug = src["slug"]
                dest = os.path.join(pack_dir, "kenney", slug)
                log("  [%s] kenney %s" % (pack_id, slug))
                zpath = kenney_zip(slug, cache_dir)
                extract_zip(zpath, dest, keep=["Models/GLB format/", "Models/GLTF format/", "License.txt"])
                models = zip_assets(dest, src.get("tags", []))
                for rel in models:
                    mid = os.path.splitext(os.path.basename(rel))[0]
                    assets.append({
                        "id": "kenney/%s/%s" % (slug, mid),
                        "name": mid.replace("-", " ").replace("_", " ").title(),
                        "type": "model",
                        "file": "kenney/%s/%s" % (slug, rel),
                        "license": "CC0-1.0",
                        "author": "Kenney",
                        "source": "https://kenney.nl/assets/" + slug,
                        "tags": src.get("tags", []),
                        "lods": [],
                        "bytes": os.path.getsize(os.path.join(dest, rel)),
                    })
            elif stype == "itch":
                game = src["game"]
                dest = os.path.join(pack_dir, src["user"], game)
                log("  [%s] %s %s" % (pack_id, src["user"], game))
                zpath, _name = itch_zip(src["user"], game, src.get("file", ""), cache_dir)
                keep = list(src.get("keep", []))
                extract_zip(zpath, dest, keep=keep or None, drop=src.get("drop"))
                with zipfile.ZipFile(zpath) as z:
                    for n in z.namelist():
                        if os.path.basename(n).lower().startswith("license"):
                            z.extract(n, dest)
                models = zip_assets(dest, src.get("tags", []))
                for rel in models:
                    mid = os.path.splitext(os.path.basename(rel))[0]
                    full = os.path.join(dest, rel)
                    assets.append({
                        "id": "%s/%s/%s" % (src["user"], game, mid),
                        "name": mid.replace("_", " "),
                        "type": "animation_library" if "animation-library" in game else ("character" if "character" in game else "model"),
                        "file": "%s/%s/%s" % (src["user"], game, rel),
                        "license": "CC0-1.0",
                        "author": "Quaternius",
                        "source": "https://%s.itch.io/%s" % (src["user"], game),
                        "tags": src.get("tags", []),
                        "lods": [],
                        "bytes": os.path.getsize(full),
                    })
            elif stype == "hosted":
                # Files prepared for Vibe and published as GitHub release assets.
                for a in src["assets"]:
                    dest = os.path.join(pack_dir, a["file"])
                    log("  [%s] hosted %s" % (pack_id, a["id"]))
                    download(a["url"], dest)
                    if a.get("sha256") and sha256_of(dest) != a["sha256"]:
                        os.remove(dest)
                        raise RuntimeError("sha256 mismatch for %s" % a["id"])
                    lods = []
                    for lod in a.get("lods", []):
                        ldest = os.path.join(pack_dir, lod["file"])
                        download(lod["url"], ldest)
                        if lod.get("sha256") and sha256_of(ldest) != lod["sha256"]:
                            os.remove(ldest)
                            raise RuntimeError("sha256 mismatch for %s" % lod["file"])
                        lods.append({"level": lod["level"], "file": lod["file"], "triangles": lod.get("triangles")})
                    item = {k: a[k] for k in ("id", "name", "type", "file", "license", "author", "source", "tags") if k in a}
                    for k in ("license_url", "triangles", "rigged", "animations", "changes", "sha256"):
                        if k in a:
                            item[k] = a[k]
                    item["download"] = a["url"]
                    item["lods"] = lods
                    item["bytes"] = os.path.getsize(dest) + sum(os.path.getsize(os.path.join(pack_dir, l["file"])) for l in lods)
                    assets.append(item)
            else:
                errors.append("unknown source type " + stype)
        except Exception as e:
            errors.append("%s: %s" % (stype, e))
            log("  !! %s" % e)

    tags = add_metadata(pack_dir, assets)
    licenses = sorted({a["license"] for a in assets})
    pack_license = licenses[0] if len(licenses) == 1 else "mixed"
    counts = {}
    for a in assets:
        counts[a["type"]] = counts.get(a["type"], 0) + 1
    manifest = {
        "id": pack_id,
        "name": spec["name"],
        "description": spec.get("description", ""),
        "license": pack_license,
        "license_url": LICENSE_URLS.get(pack_license, ""),
        "licenses": licenses,
        "authors": sorted({a["author"].split(" (")[0] for a in assets}),
        "author": ", ".join(sorted({a["author"].split(" (")[0] for a in assets})),
        "source_urls": sorted({a["source"] for a in assets}),
        "tags": tags,
        "asset_count": len(assets),
        "counts_by_type": counts,
        "bytes": folder_size(pack_dir),
        "assets": assets,
    }
    if errors:
        manifest["errors"] = errors
    with open(os.path.join(pack_dir, "manifest.json"), "w") as f:
        json.dump(manifest, f, indent=2)
    return manifest


def write_index(out_root):
    packs = []
    for name in sorted(os.listdir(out_root)):
        mp = os.path.join(out_root, name, "manifest.json")
        if os.path.isfile(mp):
            with open(mp) as f:
                m = json.load(f)
            packs.append({
                "id": m["id"],
                "name": m["name"],
                "manifest": "%s/manifest.json" % name,
                "asset_count": m["asset_count"],
                "bytes": folder_size(os.path.join(out_root, name)),
                "license": m["license"],
            })
    with open(os.path.join(out_root, "index.json"), "w") as f:
        json.dump({"format": 1, "packs": packs}, f, indent=2)
    return packs


def main():
    ap = argparse.ArgumentParser(description="Download Vibe's built-in asset packs.")
    ap.add_argument("packs", nargs="*", help="pack ids (default: all)")
    ap.add_argument("--out", default=os.path.join(ROOT, "vibe-packs"), help="output folder (default: <repo>/vibe-packs)")
    ap.add_argument("--res", default="2k", choices=["1k", "2k", "4k"], help="texture resolution (default 2k)")
    ap.add_argument("--include-optional", action="store_true", help="also fetch optional very large assets")
    ap.add_argument("--list", action="store_true", help="list available packs and exit")
    ap.add_argument("--keep-cache", action="store_true", help="keep downloaded zip archives")
    ap.add_argument("--save-manifests", action="store_true", help="copy generated manifests into sidecars/vibe_kit/packs/manifests")
    args = ap.parse_args()

    with open(SOURCES) as f:
        sources = json.load(f)
    all_packs = sources["packs"]
    if args.list:
        for pid, spec in all_packs.items():
            print("%-12s %s" % (pid, spec["name"]))
        return 0
    wanted = args.packs or list(all_packs.keys())
    for p in wanted:
        if p not in all_packs:
            print("unknown pack: %s (known: %s)" % (p, ", ".join(all_packs)))
            return 2
    out_root = os.path.abspath(args.out)
    cache_dir = os.path.join(out_root, ".cache")
    os.makedirs(cache_dir, exist_ok=True)
    # Packs are loaded directly from disk; keep the editor from importing gigabytes of files.
    ignore = os.path.join(out_root, ".gdignore")
    if not os.path.exists(ignore):
        open(ignore, "w").close()
    failed = False
    for pid in wanted:
        log("pack %s" % pid)
        m = build_pack(pid, all_packs[pid], out_root, args.res, args.include_optional, cache_dir)
        log("  -> %d assets, %.1f MB%s" % (m["asset_count"], m["bytes"] / 1e6, " (%d errors)" % len(m["errors"]) if m.get("errors") else ""))
        failed = failed or bool(m.get("errors"))
    if not args.keep_cache:
        shutil.rmtree(cache_dir, ignore_errors=True)
    if args.save_manifests:
        dest_dir = os.path.join(os.path.dirname(SOURCES), "manifests")
        os.makedirs(dest_dir, exist_ok=True)
        for pid in wanted:
            shutil.copyfile(os.path.join(out_root, pid, "manifest.json"), os.path.join(dest_dir, pid + ".json"))
    for p in write_index(out_root):
        log("%-12s %4d assets %8.1f MB" % (p["id"], p["asset_count"], p["bytes"] / 1e6))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
