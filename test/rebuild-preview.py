#!/usr/bin/env python3
"""Check two completed private builds against the committed runtime and each other."""

import argparse
import hashlib
import io
import json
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
        check(ids[1] == build["PROXY"], "Wrong proxy.")
        return ids


def verify_runtime(tree, revision):
    names = {m.name.removeprefix("rails/") for m in tree if m.isfile()}
    for directory in ("storage", "tmp", "tmp/pids", "log"):
        item = tree.getmember("rails/" + directory)
        check(item.isdir() and item.uid == item.gid == 1000, "Wrong writable directory.")
    for manifest in ("public/assets/.manifest.json", "public/vite/.vite/manifest.json"):
        check(manifest in names, "Missing assets.")
    sources = build["source_files"](revision)
    for path, mode in sources.items():
        item = tree.getmember("rails/" + path)
        body = subprocess.check_output(["git", "show", revision + ":" + path])
        check(item.mode == mode and tree.extractfile(item).read() == body, "Source or mode differs.")
        names.remove(path)
    check(all(p.startswith(("public/assets/", "public/vite/")) for p in names), "Unexpected runtime file.")
    print("PASS", len(sources), "committed files and", len(names), "generated public files")


def refusals():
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
    check(not args.first.samefile(args.second), "Supply two separate builds.")
    with args.first.open("rb") as first, args.second.open("rb") as second:
        check(hashlib.file_digest(first, "sha256").digest() == hashlib.file_digest(second, "sha256").digest(),
              "Package bytes differ.")
    with tempfile.TemporaryDirectory() as tmp, tarfile.open(args.first, "r:gz") as kit:
        revision, platform = kit.extractfile("./REVISION").read().decode().splitlines()
        check(build["git"]("rev-parse", revision) == revision and platform == "linux/amd64", "Wrong revision or platform.")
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
