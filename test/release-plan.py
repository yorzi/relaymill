"""Resolve the release recipe with Buildx. No builder, account or network required."""
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
RECIPE = ROOT / "deploy/release/core.hcl"
DOCKERFILE = (ROOT / "Dockerfile").read_text().rstrip("\n")


class ReleasePlanTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.work = Path(tmp.name)
        (self.work / "source").mkdir()
        self.inputs = {"CORE_REVISION": "1" * 40, "CORE_EPOCH": "1798866000", "CORE_VERSION": "1.0.0",
                       "CORE_DOCKERFILE": DOCKERFILE}

    def plan(self, inputs, recipe=RECIPE, reject=False):
        # Keep the developer's Docker context, credentials and Buildx overrides out.
        env = {"PATH": os.environ["PATH"], "HOME": str(self.work),
               "DOCKER_HOST": "unix://" + str(self.work / "absent.sock"), **inputs}
        result = subprocess.run(["docker", "buildx", "bake", "--file", recipe, "--print", "core"],
                                cwd=self.work, env=env, capture_output=True, timeout=20, stdin=subprocess.DEVNULL)
        self.assertFalse((self.work / "layout").exists())
        if reject:
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(b"Validation failed", result.stderr)
            return
        self.assertEqual(result.returncode, 0, "Check Docker CLI and Buildx Bake support.")
        return json.loads(result.stdout)

    def test_replay_uses_the_same_source_labels_and_only_a_local_oci_directory(self):
        plan = self.plan(self.inputs)
        target = plan["target"]
        self.assertEqual(list(target), ["core"])
        options = target["core"].copy()
        self.assertTrue(options.pop("dockerfile-inline"))
        self.assertEqual(options, {
            "context": "source", "dockerfile": "Dockerfile",
            "args": {"SOURCE_DATE_EPOCH": self.inputs["CORE_EPOCH"], "BUILDKIT_MULTI_PLATFORM": "1"},
            "labels": {"org.opencontainers.image.title": "RelayMill Core",
                       "org.opencontainers.image.version": self.inputs["CORE_VERSION"],
                       "org.opencontainers.image.revision": self.inputs["CORE_REVISION"]},
            "platforms": ["linux/amd64", "linux/arm64"],
            "output": [{"type": "oci", "dest": "./layout", "tar": "false",
                        "compression": "gzip", "oci-mediatypes": "true", "rewrite-timestamp": "true"}]
        })
        replay = self.work / "plan.json"
        replay.write_text(json.dumps(plan))
        self.assertEqual(plan, self.plan({}, replay))

    def test_only_the_reviewed_release_inputs_change(self):
        rendered = self.plan(self.inputs)["target"]["core"]["dockerfile-inline"]
        for tag in ("node:24-bookworm-slim", "ruby:4.0.10-slim-bookworm"):
            pinned = rf"(?m)^FROM docker\.io/library/{re.escape(tag)}@sha256:[0-9a-f]{{64}} "
            rendered, count = re.subn(pinned, "FROM " + tag + " ", rendered)
            self.assertEqual(count, 1)
        blocks = re.findall(r"^RUN printf .*? install(?= --no-install-recommends)", rendered, re.M | re.S)
        self.assertEqual(len(blocks), 2)
        self.assertEqual(blocks[0], blocks[1])
        block = blocks[0]
        subprocess.run(["sh", "-n"], input=block[4:], text=True, check=True)
        self.assertEqual(block.count("Dir::Etc::sourcelist=/tmp/core.list -o Dir::Etc::sourceparts=-"), 2)
        self.assertIn("update --error-on=any -qq &&", block)
        self.assertIn("| sha256sum --strict -c - &&", block)
        self.assertEqual(block.count("check-valid-until=no"), 1)
        self.assertEqual(block.count("https://"), 3)
        for suite in ("bookworm", "bookworm-updates", "bookworm-security"):
            security = suite == "bookworm-security"
            repo = "debian-security" if security else "debian"
            option = " check-valid-until=no" if security else ""
            self.assertIn(f"'deb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg{option}] "
                          f"https://snapshot.debian.org/archive/{repo}/20270101T000000Z/ {suite} main'", block)
            self.assertRegex(block, r"'[0-9a-f]{64}  /var/lib/apt/lists/snapshot\.debian\.org_archive_"
                             rf"{repo}_20270101T000000Z_dists_{suite}_InRelease'")
        lock = (ROOT / "Gemfile.lock").read_text()
        version = lock.split("\nBUNDLED WITH\n")[1].strip()
        checksum, = re.findall(rf"^  bundler \({re.escape(version)}\) sha256=([0-9a-f]{{64}})$", lock, re.M)
        gem = f"bundler-{version}.gem"
        bootstrap = (f"ADD --checksum=sha256:{checksum} https://rubygems.org/gems/{gem} /tmp/{gem}\n"
                     f"RUN --network=none grep -Fxq '  bundler ({version}) sha256={checksum}' Gemfile.lock && \\\n"
                     f"    gem install --local /tmp/{gem} --no-document\n"
                     "RUN bundle install")
        self.assertEqual(rendered.count(bootstrap), 1)
        rendered = rendered.replace(bootstrap, f"RUN gem install bundler -v {version} --no-document && bundle install")
        # Bake escapes interpolation when serializing HCL as replayable JSON.
        expected = DOCKERFILE.replace("${DEPENDENCIES}", "$${DEPENDENCIES}")
        self.assertEqual(rendered.replace(block, "RUN apt-get update -qq && apt-get install"), expected)

    def test_require_the_reviewed_dockerfile_commit_timestamp_and_version(self):
        for name, examples in {"CORE_DOCKERFILE": (DOCKERFILE.replace("node:24", "node:25"),
                                                  DOCKERFILE.replace("install -", "install  -")),
                               "CORE_REVISION": ("abcdef1", "x" * 40), "CORE_EPOCH": ("-1", "today"),
                               "CORE_VERSION": ("latest", "v1.0.0", "1.0.01", "1.0")}.items():
            inputs = self.inputs.copy()
            del inputs[name]
            self.plan(inputs, reject=True)
            for value in examples:
                self.plan({**inputs, name: value}, reject=True)


if __name__ == "__main__":
    unittest.main()
