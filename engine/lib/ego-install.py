#!/usr/bin/env python3
# =============================================================================
# VANTYX-SOLUS-47 engine - GNOME extension installer (extensions.gnome.org).
#
# Called by engine/modules/gnome.sh (live systems only - a staged root has
# no user to install for).  Everything here is verified against the EGO
# API contract (documentation/GROUND-TRUTH.md "GNOME extension facts"):
#
#   GET /extension-query/?uuid=<uuid>
#     -> {"extensions": [ { "pk": <id>, "shell_version_map":
#          { "<shell-major>": {"pk": <version_tag>, "version": <v>} } } ]}
#   GET /download-extension/<uuid>.shell-extension.zip?version_tag=<version_tag>
#     -> a ZIP that unpacks FLAT (metadata.json at the archive root)
#
# The version selected for the RUNNING shell is resolved from the actual
# `gnome-shell --version` passed with --shell-version (e.g. "49.5" ->
# major "49").  stdlib only; no network fallback magic: a clear exit
# code + message on every failure path.
#
# Exit codes: 0 installed, 1 usage, 2 query failed, 3 no compatible
#             version, 4 download/unpack failed.
# =============================================================================
import argparse
import json
import os
import shutil
import sys
import tempfile
import urllib.parse
import urllib.request
import zipfile

EGO_BASE = os.environ.get("VANTYX_EGO_BASE", "https://extensions.gnome.org")
TIMEOUT = 60


def die(code, msg):
    print("ego-install: %s" % msg, file=sys.stderr)
    sys.exit(code)


def http_get(url):
    req = urllib.request.Request(
        url, headers={"User-Agent": "VANTYX-SOLUS-47/1 (+kit)"})
    with urllib.request.urlopen(req, timeout=TIMEOUT) as resp:
        return resp.read()


def pick_version_tag(shell_version, version_map):
    """Resolve the best version_tag for the running shell (EGO keys the
    map by shell MAJOR version; minor-only keys exist on legacy entries)."""
    if not isinstance(version_map, dict) or not version_map:
        return None
    major = str(shell_version).strip().split(".")[0]
    for key in (major, "%s.0" % major):     # exact major first
        entry = version_map.get(key)
        if entry and entry.get("pk"):
            return str(entry["pk"])
    # legacy fallback: the highest key that still starts with the major
    for key in sorted(version_map, key=lambda k: version_map[k].get("pk", 0),
                     reverse=True):
        if key.startswith(major) and version_map[key].get("pk"):
            return str(version_map[key]["pk"])
    return None


def main():
    ap = argparse.ArgumentParser(add_help=False)
    ap.add_argument("--uuid", required=True)
    ap.add_argument("--shell-version", required=True)
    ap.add_argument("--dest", required=True,
                    help="extension parent dir (~/.local/share/gnome-shell/extensions)")
    args = ap.parse_args()

    uuid = args.uuid.strip()
    dest = os.path.join(args.dest, uuid)
    os.makedirs(args.dest, exist_ok=True)

    # 1. query the extension record
    qurl = "%s/extension-query/?uuid=%s" % (
        EGO_BASE, urllib.parse.quote(uuid, safe=""))
    try:
        data = json.loads(http_get(qurl).decode("utf-8"))
    except Exception as exc:                     # noqa: BLE001 - clear msg
        die(2, "cannot query %s (%s)" % (qurl, exc))
    exts = data.get("extensions") or []
    if not exts:
        die(2, "no extension record for uuid %s at %s" % (uuid, EGO_BASE))
    ext = exts[0]

    # 2. resolve the version compatible with the running shell
    tag = pick_version_tag(args.shell_version,
                           ext.get("shell_version_map") or {})
    if not tag:
        die(3, "%s has no version for GNOME Shell %s (installed %s)"
            % (uuid, str(args.shell_version).split(".")[0], args.shell_version))

    # 3. download the versioned zip
    durl = ("%s/download-extension/%s.shell-extension.zip?version_tag=%s"
            % (EGO_BASE, urllib.parse.quote(uuid, safe=""), tag))
    try:
        blob = http_get(durl)
    except Exception as exc:                     # noqa: BLE001
        die(4, "cannot download %s (%s)" % (durl, exc))

    # 4. unpack into the destination (verify the uuid first)
    with tempfile.TemporaryDirectory(prefix="vantyx-ego-") as tmp:
        zpath = os.path.join(tmp, "ext.zip")
        with open(zpath, "wb") as fh:
            fh.write(blob)
        try:
            zf = zipfile.ZipFile(zpath)
            bad = zf.testzip()
            if bad is not None:
                die(4, "corrupt archive member: %s" % bad)
            meta = json.loads(zf.read("metadata.json").decode("utf-8"))
        except KeyError:
            die(4, "archive has no metadata.json at its root (not an EGO "
                   "extension zip?)")
        except (ValueError, zipfile.BadZipFile) as exc:
            die(4, "cannot read the extension archive (%s)" % exc)
        if meta.get("uuid") != uuid:
            die(4, "metadata uuid %r != requested %r"
                % (meta.get("uuid"), uuid))
        staging = os.path.join(tmp, "out")
        os.makedirs(staging)
        # Reject zip-slip paths before extraction; only members that resolve
        # inside the temporary staging directory are accepted.
        stage_real = os.path.realpath(staging)
        for member in zf.infolist():
            target = os.path.realpath(os.path.join(staging, member.filename))
            if target != stage_real and not target.startswith(stage_real + os.sep):
                die(4, "unsafe archive path rejected: %s" % member.filename)
        zf.extractall(staging)
        if os.path.isdir(dest):
            shutil.rmtree(dest)
        wrapped = os.path.join(staging, uuid)
        if os.path.isdir(wrapped):
            # tolerate a zip wrapped in a <uuid>/ top directory
            shutil.move(wrapped, dest)
        else:
            # the VERIFIED EGO layout: flat (metadata.json at the root)
            shutil.move(staging, dest)

    print("ego-install: %s v%s installed (version_tag %s)"
          % (uuid, meta.get("version", "?"), tag))
    return 0


if __name__ == "__main__":
    sys.exit(main())
