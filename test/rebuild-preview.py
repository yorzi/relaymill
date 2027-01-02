#!/usr/bin/env python3
"""Check two completed private builds against the committed runtime and each other."""

import argparse
import hashlib
import io
import json
from contextlib import contextmanager
from pathlib import Path
import runpy
import subprocess
import tarfile
import tempfile
from unittest.mock import patch

build = runpy.run_path("bin/rebuild-preview")


def check(ok, reason):
    if not ok:
        raise SystemExit(reason)


def verify_revision(record, expected):
    check(record == f"{expected}\nlinux/amd64\n".encode(), "Wrong revision or platform.")


def verify_roles(ids):
    check(len(ids) == 2 and ids[0] != build["PROXY"] and ids[1] == build["PROXY"],
          "Expected the application followed by the retained proxy.")


def verify_images(path, revision):
    with tarfile.open(path, "r:") as images:
        index = json.load(images.extractfile("index.json"))
        entries = json.load(images.extractfile("manifest.json"))
        check(len(entries) == len(index["manifests"]) == 2, "Expected the application and proxy.")

        def read(descriptor):
            data = images.extractfile(build["blob"](descriptor["digest"])).read()
            check(len(data) == descriptor["size"] and build["digest"](data) == descriptor["digest"], "Invalid OCI object.")
            return json.loads(data)

        ids = []
        for entry, descriptor in zip(entries, index["manifests"]):
            manifest = read(descriptor)
            config = read(manifest["config"])
            image = manifest["config"]["digest"]
            ids.append(image)
            check(not entry["RepoTags"] and entry["Config"] == build["blob"](image), "Unexpected tag or image.")
            check(config["os"] == "linux" and config["architecture"] == "amd64", "Wrong platform.")
            layers = manifest["layers"]
            check([item["digest"] for item in layers] == config["rootfs"]["diff_ids"], "Layer order changed.")
            check([build["blob"](item["digest"]) for item in layers] == entry["Layers"], "Docker and OCI differ.")
            for layer in layers:
                entry = images.getmember(build["blob"](layer["digest"]))
                with images.extractfile(entry) as stream:
                    check(entry.size == layer["size"] and "sha256:" + hashlib.file_digest(stream, "sha256").hexdigest() ==
                          layer["digest"], "Layer bytes changed.")
            if image == build["PROXY"]:
                continue
            check(len(layers) == 9 and config["config"]["User"] == "1000:1000", "Unexpected application layers.")
            check(config["history"][-1]["created_by"].endswith(revision), "Wrong source revision.")
            with tarfile.open(fileobj=images.extractfile(build["blob"](layers[-1]["digest"]))) as tree:
                verify_runtime(tree, revision)
        verify_roles(ids)
        return ids


def verify_assets(propshaft, vite, sizes):
    def included(prefix, name):
        check(isinstance(name, str) and sizes.get(prefix + name, 0) > 0, "Missing or empty compiled asset.")

    check(isinstance(propshaft, dict) and {"tailwind.css", "unsubscribe.css"} <= propshaft.keys(),
          "Missing layout stylesheet.")
    for asset in propshaft.values():
        check(isinstance(asset, dict), "Invalid Propshaft record.")
        included("public/assets/", asset.get("digested_path"))

    entry = "entrypoints/application.js"
    check(isinstance(vite, dict) and isinstance(vite.get(entry), dict) and vite[entry].get("isEntry") is True,
          "Missing Vite application entry.")
    for chunk in vite.values():
        check(isinstance(chunk, dict), "Invalid Vite record.")
        included("public/vite/", chunk.get("file"))
        for group in ("css", "assets", "imports", "dynamicImports"):
            values = chunk.get(group, [])
            check(isinstance(values, list), "Invalid Vite references.")
            for value in values:
                if group in ("imports", "dynamicImports"):
                    # Vite records imports by manifest key, including keys outside the source tree.
                    check(isinstance(value, str) and value in vite, "Missing Vite import.")
                else:
                    included("public/vite/", value)


def asset_refusals():
    styles = {"tailwind.css": {"digested_path": "main.css"}, "unsubscribe.css": {"digested_path": "opt-out.css"}}
    entry = "entrypoints/application.js"
    chunks = {entry: {"isEntry": True, "file": "app.js", "dynamicImports": ["feature"]},
              "feature": {"file": "feature.js", "css": ["feature.css"], "assets": ["icon.svg"]}}
    sizes = {name: 1 for name in ("public/assets/main.css", "public/assets/opt-out.css", "public/vite/app.js",
                                  "public/vite/feature.js", "public/vite/feature.css", "public/vite/icon.svg")}
    verify_assets(styles, chunks, sizes)
    for name in sizes:
        missing = sizes.copy()
        del missing[name]
        for changed in (missing, {**sizes, name: 0}):
            with expect_refusal("Missing or empty compiled asset."):
                verify_assets(styles, chunks, changed)
    for kind in ("imports", "dynamicImports"):
        with expect_refusal("Missing Vite import."):
            verify_assets(styles, {entry: {"isEntry": True, "file": "app.js", kind: ["missing"]}}, sizes)
    with expect_refusal("Missing Vite application entry."):
        verify_assets(styles, {"feature": chunks["feature"]}, sizes)
    with expect_refusal("Missing layout stylesheet."):
        verify_assets({"tailwind.css": styles["tailwind.css"]}, chunks, sizes)
    print("PASS missing and empty asset files and unresolved manifest references refused")


@contextmanager
def expect_refusal(reason):
    try:
        yield
    except SystemExit as error:
        check(str(error) == reason, "Unexpected refusal.")
    else:
        raise SystemExit("Expected a refusal: " + reason)


def verify_runtime(tree, revision):
    sizes = {m.name.removeprefix("rails/"): m.size for m in tree if m.isfile()}
    names = set(sizes)
    for directory in ("storage", "tmp", "tmp/pids", "log"):
        item = tree.getmember("rails/" + directory)
        check(item.isdir() and item.uid == item.gid == 1000, "Wrong writable directory.")
    for manifest in ("public/assets/.manifest.json", "public/vite/.vite/manifest.json"):
        check(manifest in names, "Missing assets.")
    propshaft = json.load(tree.extractfile("rails/public/assets/.manifest.json"))
    vite = json.load(tree.extractfile("rails/public/vite/.vite/manifest.json"))
    verify_assets(propshaft, vite, sizes)
    sources = build["source_files"](revision)
    skills = {f"lib/relay_mill/skills/relaymill-{name}/SKILL.md"
              for name in ("draft", "audience", "segment", "recap")}
    check(skills <= sources.keys(), "Missing a built-in skill.")
    for path, mode in sources.items():
        item = tree.getmember("rails/" + path)
        body = subprocess.check_output(["git", "show", revision + ":" + path])
        check(item.mode == mode and tree.extractfile(item).read() == body, "Source or mode differs.")
        names.remove(path)
    check(all(p.startswith(("public/assets/", "public/vite/")) for p in names), "Unexpected runtime file.")
    print("PASS", len(sources), "committed files and", len(names), "generated public files")
    print("PASS four built-in skills match the checked-out revision")
    print("PASS packaged files satisfy the Propshaft and Vite manifests")


def refusals():
    for record in [b"1" * 40 + b"\nlinux/amd64\n", b"2" * 40 + b"\nlinux/arm64\n"]:
        with expect_refusal("Wrong revision or platform."):
            verify_revision(record, "2" * 40)
    app, proxy = build["APP"], build["PROXY"]
    for ids in ([proxy, proxy], [app, app], [proxy, app]):
        with expect_refusal("Expected the application followed by the retained proxy."):
            verify_roles(ids)
    print("PASS different revision, wrong platform and incorrect image roles refused")
    with tempfile.TemporaryDirectory() as tmp:
        output = Path(tmp) / "kit.tar.gz"
        for exists, message in [(False, "Wrong dependency archive"), (True, "Choose a new")]:
            if exists:
                output.write_bytes(b"preserve")
            result = subprocess.run(["bin/rebuild-preview", "README.md", output], capture_output=True)
            check(result.returncode != 0 and message.encode() in result.stderr, "Expected a clean refusal.")
            check(output.read_bytes() == b"preserve" if exists else not output.exists(), "Unexpected output.")
    for changed in ["Dockerfile", ".dockerignore", *build["LOCKED"]]:
        with patch.dict(build["source_files"].__globals__, git=lambda *args: changed if changed in args else ""):
            try:
                build["source_files"]("new")
            except ValueError as error:
                check("Dependency inputs changed" in str(error), "Unexpected refusal.")
            else:
                raise SystemExit("Changed build input accepted.")
    print("PASS wrong base, existing output and changed dependency inputs refused")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("first", type=Path)
    parser.add_argument("second", type=Path)
    args = parser.parse_args()
    refusals()
    asset_refusals()
    check(not args.first.samefile(args.second), "Supply two separate builds.")
    with args.first.open("rb") as first, args.second.open("rb") as second:
        check(hashlib.file_digest(first, "sha256").digest() == hashlib.file_digest(second, "sha256").digest(),
              "Package bytes differ.")
    with tempfile.TemporaryDirectory() as tmp, tarfile.open(args.first, "r:gz") as kit:
        revision = build["git"]("rev-parse", "--verify", "HEAD^{commit}")
        verify_revision(kit.extractfile("./REVISION").read(), revision)
        for name in build["KIT"]:
            check(kit.extractfile("./" + name).read() == subprocess.check_output(["git", "show", revision + ":" + name]),
                  "Installer differs.")
        path = Path(tmp) / "images.tar"
        with path.open("xb") as file:
            source = kit.extractfile("./images.tar")
            while block := source.read(1024 * 1024):
                file.write(block)
        ids = verify_images(path, revision)
        check(kit.extractfile("./deploy/local/images").read().decode().splitlines() == ids, "Installer image IDs differ.")
    print("PASS two matching archives, installer, Docker and OCI digests")


if __name__ == "__main__":
    main()
