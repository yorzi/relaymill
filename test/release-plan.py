"""Resolve the release recipe with Buildx. No builder, account or network required."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
RECIPE = ROOT / "deploy/release/core.hcl"


class ReleasePlanTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.work = Path(tmp.name)
        (self.work / "source").mkdir()
        self.inputs = {"CORE_REVISION": "1" * 40, "CORE_EPOCH": "1798866000", "CORE_VERSION": "1.0.0"}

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
        self.assertEqual(target["core"], {
            "context": "source", "dockerfile": "Dockerfile",
            "args": {"SOURCE_DATE_EPOCH": self.inputs["CORE_EPOCH"]},
            "labels": {"org.opencontainers.image.title": "RelayMill Core",
                       "org.opencontainers.image.version": self.inputs["CORE_VERSION"],
                       "org.opencontainers.image.revision": self.inputs["CORE_REVISION"]},
            "platforms": ["linux/amd64", "linux/arm64"],
            "output": [{"type": "oci", "dest": "./layout", "tar": "false",
                        "compression": "gzip", "oci-mediatypes": "true"}]
        })
        replay = self.work / "plan.json"
        replay.write_text(json.dumps(plan))
        self.assertEqual(plan, self.plan({}, replay))

    def test_require_the_commit_timestamp_and_three_part_version(self):
        for name, examples in {"CORE_REVISION": ("abcdef1", "x" * 40), "CORE_EPOCH": ("-1", "today"),
                               "CORE_VERSION": ("latest", "v1.0.0", "1.0.01", "1.0")}.items():
            inputs = self.inputs.copy()
            del inputs[name]
            self.plan(inputs, reject=True)
            for value in examples:
                self.plan({**inputs, name: value}, reject=True)


if __name__ == "__main__":
    unittest.main()
