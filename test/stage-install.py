import gzip
import hashlib
import io
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import tarfile
import tempfile
import unittest


CLI = Path(__file__).resolve().parents[1] / "bin/stage-install"
STORES = {
    "primary": "instance_bootstraps users workspaces contacts",
    "queue": "solid_queue_jobs solid_queue_processes",
    "cache": "solid_cache_entries",
    "cable": "solid_cable_messages",
}


class StageInstallTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.keys = self.root / "keys"
        self.write_keys(self.keys)
        self.release = self.root / "release.json"
        self.images = {"linux/amd64": "sha256:" + "a" * 64, "linux/arm64": "sha256:" + "b" * 64}
        self.publish("1.0.0")
        self.source = self.root / "source"
        self.data = self.source / "data"
        self.backup = self.root / "backup"

    def write_keys(self, path):
        with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as keys:
            for _ in range(4):
                keys.write(os.urandom(32).hex() + "\n")

    def publish(self, version):
        self.release.write_text(json.dumps({"version": version, "images": self.images}))

    def command(self, *args, reject=False, env=None, reason=None):
        result = subprocess.run([CLI, *args], cwd=self.root, capture_output=True, timeout=15,
                                env={"PATH": os.environ["PATH"], "RELAYMILL_INSTALL_KEYS": str(self.keys), **(env or {})})
        for value in self.keys.read_bytes().splitlines():
            self.assertFalse(value in result.stdout + result.stderr)
        self.assertNotIn(b"Traceback", result.stderr)
        self.assertNotIn(b"private-marker", result.stdout + result.stderr)
        if args[0] in ("compare-withdrawals", "check-image", "image-receipt", "compare-builds") and reject:
            self.assertEqual(result.stdout, b"")
        if args[0] in ("image-receipt", "compare-builds") and reject:
            self.assertTrue(result.stderr.startswith(b"Hold:"))
        if reason:
            self.assertIn(reason, result.stderr)
        self.assertEqual(result.returncode != 0, reject, str(args[0]))
        return result.stdout

    def check_plan(self, path, platform):
        self.assertTrue((path / "instance.json").is_file())
        services = json.loads((path / "compose.json").read_text())["services"]
        self.assertEqual(set(services), {"prepare", "verify"})
        for service in services.values():
            self.assertEqual(service["image"], self.images[platform])
            self.assertEqual(service["platform"], platform)
            self.assertEqual(service["pull_policy"], "never")
            self.assertEqual(service["network_mode"], "none")
            self.assertNotIn("ports", service)
            self.assertEqual(service["environment"]["RELAYMILL_PAUSE_DISPATCH"], "1")
            key, = [v for v in service["volumes"] if v["target"] == service["environment"]["RELAYMILL_KEY_FILE"]]
            self.assertEqual(key["source"], str(self.keys))
            self.assertTrue(key["read_only"])

    def prepare(self, platform="linux/amd64"):
        self.command("fresh", self.release, self.source, "--platform", platform)
        self.check_plan(self.source, platform)
        for role, tables in STORES.items():
            with sqlite3.connect(self.data / f"production_{role}.sqlite3") as db:
                db.execute("CREATE TABLE schema_migrations(version TEXT)")
                db.execute("INSERT INTO schema_migrations VALUES ('20261201000000')")
                for table in tables.split():
                    db.execute(f"CREATE TABLE {table}(id INTEGER PRIMARY KEY)")
            db.close()
        self.file = self.data / "ab/cd/abcdefghijklmnopqrstuvwxyz"
        self.file.parent.mkdir(parents=True)
        self.file.write_bytes(b"first attachment")
        self.command("verify", self.source)

    def snapshot(self):
        output = self.command("backup", self.source, self.backup, "--stopped")
        self.digest = hashlib.sha256((self.backup / "snapshot.json").read_bytes()).hexdigest()
        self.assertTrue(self.digest.encode() in output)

    def files(self, path):
        return {p.relative_to(path): hashlib.sha256(p.read_bytes()).hexdigest() for p in path.rglob("*") if p.is_file()}

    def docker(self, platform="linux/amd64", version="1.0.0", revision="1" * 40):
        self.calls = self.root / "calls"
        self.calls.write_text("")
        program = self.root / "docker"
        program.write_text("""#!/bin/sh
set -eu
echo private-marker >&2
test -z "${RELAYMILL_INSTALL_KEYS-}"
if test "$1" = context; then
  echo context >> calls
  test "$2" = inspect
  if test "${DOCKER_CONTEXT-}" = default; then
    echo "${DOCKER_HOST:-unix:///test.sock}"
    exit
  fi
  cat endpoint
  exit
fi
test "$1" = --host && test "$2" = unix:///test.sock || exit 1
test -z "${DOCKER_CONTEXT-}${DOCKER_HOST-}"
shift 2
case "$1" in
  version) echo version >> calls; cat engine ;;
  image)
    test "$2" = inspect && test "$3" = --format && test "$#" = 5 || exit 1
    echo "inspect $5" >> calls
    cat image ;;
  *) echo unexpected >> calls; exit 1 ;;
esac
""")
        program.chmod(0o700)
        (self.root / "endpoint").write_text("unix:///test.sock\n")
        (self.root / "engine").write_text(platform + "\n")
        self.metadata = [self.images[platform], platform, "RelayMill Core", version, revision]
        (self.root / "image").write_text("\t".join(self.metadata) + "\n")

    def check_image(self, path, revision="1" * 40, reject=False, **env):
        return self.command("check-image", path, "--revision", revision, reject=reject,
                            env={"PATH": str(self.root) + os.pathsep + os.environ["PATH"], **env})

    def layout(self, *, wrapped=False, attestation=False, platforms=("amd64", "arm64"), change=None,
               mtime=0, annotation=None):
        self.layout_path = self.root / "oci"
        self.blobs = self.layout_path / "blobs/sha256"
        self.blobs.mkdir(parents=True, exist_ok=True)
        (self.layout_path / "oci-layout").write_text('{"imageLayoutVersion":"1.0.0"}')
        self.digest_map = {"classic": {}, "containerd": {}}

        def blob(kind, value):
            data = value if isinstance(value, bytes) else json.dumps(value).encode()
            sha = hashlib.sha256(data).hexdigest()
            (self.blobs / sha).write_bytes(data)
            return {"mediaType": "application/vnd.oci.image." + kind, "digest": "sha256:" + sha, "size": len(data)}

        entries = []
        def tar_layer(name):
            stream = io.BytesIO()
            with tarfile.open(fileobj=stream, mode="w") as tar:
                tar.addfile(tarfile.TarInfo(name))
            return stream.getvalue()

        self.layer = blob("layer.v1.tar", tar_layer("first"))
        second = tar_layer("second")
        compressed = blob("layer.v1.tar+gzip", gzip.compress(second, mtime=mtime))
        for arch in platforms:
            platform = {"os": "linux", "architecture": arch}
            labels = {"org.opencontainers.image." + key: value for key, value in
                      {"title": "RelayMill Core", "version": "1.0.0", "revision": "1" * 40}.items()}
            config = {**platform, "config": {"Labels": labels},
                      "rootfs": {"type": "layers", "diff_ids": [self.layer["digest"],
                                 "sha256:" + hashlib.sha256(second).hexdigest()]}}
            if arch == "arm64" and change:
                change(config)
            item = blob("config.v1+json", config)
            manifest = {"schemaVersion": 2, "config": item, "layers": [self.layer, compressed]}
            if annotation:
                manifest["annotations"] = {"org.opencontainers.image.description": annotation}
            entry = blob("manifest.v1+json", manifest)
            entries.append({**entry, "platform": platform})
            self.digest_map["classic"]["linux/" + arch] = item["digest"]
            self.digest_map["containerd"]["linux/" + arch] = entry["digest"]
        if attestation:
            proof = blob("manifest.v1+json", {"schemaVersion": 2})
            entries.append({**proof, "platform": {"os": "unknown", "architecture": "unknown"},
                            "annotations": {"vnd.docker.reference.type": "attestation-manifest",
                                            "vnd.docker.reference.digest": entries[0]["digest"]}})
        index = {"schemaVersion": 2, "manifests": entries}
        self.index = blob("index.v1+json", index)
        if wrapped:
            index = {"schemaVersion": 2, "manifests": [self.index]}
        (self.layout_path / "index.json").write_text(json.dumps(index))

    def receipt(self, name, *, store="classic", revision="1" * 40, reject=False):
        dest = self.root / name
        self.command("image-receipt", self.layout_path, dest, "--index", self.index["digest"],
                     "--revision", revision, "--version", "1.0.0", "--store", store, reject=reject,
                     env={"RELAYMILL_INSTALL_KEYS": "", "DOCKER_HOST": "unavailable:"})
        return dest

    def original_build(self):
        self.layout()
        self.original = self.layout_path.rename(self.root / "original")
        self.original_index = self.index["digest"]

    def compare_builds(self, reason=None, revision="1" * 40):
        return self.command("compare-builds", self.original, self.layout_path, "--index", self.original_index,
                            "--rebuild-index", self.index["digest"], "--version", "1.0.0", "--revision", revision,
                            env={"RELAYMILL_INSTALL_KEYS": "", "DOCKER_HOST": "unavailable:"},
                            reject=bool(reason), reason=reason)

    def test_compare_stored_images_across_two_layouts_without_writing(self):
        self.original_build()
        self.layout(wrapped=True)

        def snapshot():
            return {p: p.read_bytes() for p in self.root.rglob("*") if p.is_file()}

        before = snapshot()
        self.assertIn(b"match", self.compare_builds())
        self.compare_builds(b"source revision", revision="2" * 40)
        self.assertEqual(snapshot(), before)
        self.layout_path = self.original
        self.compare_builds(b"separate")

    def test_compare_holds_on_layer_configuration_or_index_only_changes(self):
        self.original_build()
        self.layout(mtime=5)
        self.compare_builds(b"linux/amd64 layer")
        self.layout(change=lambda c: c.update(created="2027-01-02T00:00:00Z"))
        self.compare_builds(b"linux/arm64 configuration")
        self.layout(annotation="private-marker")
        self.compare_builds(b"linux/amd64 manifest")
        self.layout(attestation=True)
        self.compare_builds(b"indexes differ")

    def test_compare_verifies_both_complete_exports_even_when_the_index_matches(self):
        self.original_build()
        self.layout()
        self.index["digest"] = "sha256:" + "9" * 64
        self.compare_builds(b"index")
        self.index["digest"] = self.original_index
        for root in (self.layout_path, self.original):
            path = root / "blobs/sha256" / self.layer["digest"][7:]
            data = path.read_bytes()
            path.write_bytes(b"!" + data[1:])
            self.compare_builds(b"changed OCI layer")
            path.write_bytes(data)

    def test_image_receipt_selects_platform_ids_and_matches_the_loaded_image(self):
        for store in ("classic", "containerd"):
            self.layout(wrapped=store == "containerd", attestation=True)
            receipt = self.receipt(store, store=store)
            self.images = self.digest_map[store]
            self.assertEqual(json.loads(receipt.read_bytes()), {"version": "1.0.0", "images": self.images})
            self.receipt(store, store=store, reject=True)
            for platform in self.images:
                dest = self.root / (store + platform.split("/")[1])
                self.command("fresh", receipt, dest, "--platform", platform)
                self.docker(platform)
                self.check_image(dest)
                self.assertTrue(self.calls.read_text().endswith("inspect " + self.images[platform] + "\n"))

    def test_image_receipt_requires_a_complete_consistent_pair(self):
        for platforms in (("amd64",), ("arm64", "arm64"), ("amd64", "arm64", "s390x")):
            self.layout(platforms=platforms)
            self.assertFalse(self.receipt("reject", reject=True).exists())
        for change in (lambda c: c.update(architecture="amd64"),
                       lambda c: c["config"].update(Labels={}),
                       lambda c: c["config"]["Labels"].update({"org.opencontainers.image.version": "1.0.1"}),
                       lambda c: c["config"]["Labels"].update({"org.opencontainers.image.revision": "2" * 40})):
            self.layout(change=change)
            self.assertFalse(self.receipt("reject", reject=True).exists())

    def test_image_receipt_rejects_changed_blobs_or_an_untrusted_index(self):
        self.layout(wrapped=True)
        self.assertFalse(self.receipt("reject", revision="2" * 40, reject=True).exists())
        for identifier in (self.index["digest"], self.digest_map["containerd"]["linux/arm64"],
                           self.digest_map["classic"]["linux/amd64"], self.layer["digest"]):
            path = self.blobs / identifier.split(":")[1]
            saved = path.read_bytes()
            path.write_bytes(bytes(len(saved)))
            self.assertFalse(self.receipt("reject", reject=True).exists())
            path.write_bytes(saved)
        self.index["digest"] = "sha256:" + "0" * 64
        self.assertFalse(self.receipt("reject", reject=True).exists())

    def test_image_receipt_checks_root_filesystem_and_cpu_variant(self):
        for change in (lambda c: c.pop("rootfs"),
                       lambda c: c["rootfs"]["diff_ids"].pop(),
                       lambda c: c["rootfs"]["diff_ids"].reverse(),
                       lambda c: c["rootfs"]["diff_ids"].__setitem__(1, "sha256:" + "0" * 64),
                       lambda c: c.update(variant="v9")):
            self.layout(change=change)
            self.assertFalse(self.receipt("reject", reject=True).exists())
        self.layout(change=lambda c: c.update(variant="v8"))
        self.assertTrue(self.receipt("arm").is_file())
        self.assertFalse(self.receipt("oci/overlap", reject=True).exists())

    def test_image_receipt_does_not_count_proofs_as_platforms_or_accept_an_unrelated_subject(self):
        self.layout(attestation=True)
        path = self.layout_path / "index.json"
        index = json.loads(path.read_bytes())
        annotations = index["manifests"][-1]["annotations"]
        for key, value in (("vnd.docker.reference.type", "unrelated"),
                           ("vnd.docker.reference.digest", "sha256:" + "0" * 64)):
            saved = annotations[key]
            annotations[key] = value
            path.write_text(json.dumps(index))
            self.index["digest"] = "sha256:" + hashlib.sha256(path.read_bytes()).hexdigest()
            self.assertFalse(self.receipt("reject", reject=True).exists())
            annotations[key] = saved

    def test_check_image_before_initialization_and_on_both_recovery_copies(self):
        self.command("fresh", self.release, self.source, "--platform", "linux/amd64")
        self.docker()
        before = self.files(self.source)
        self.assertIn(b"Image", self.check_image(self.source, DOCKER_HOST="unix:///test.sock"))
        self.assertEqual(self.calls.read_text().splitlines(), ["version", "inspect " + self.images["linux/amd64"]])
        self.assertEqual(before, self.files(self.source))
        self.assertFalse(list(self.data.iterdir()))
        self.source = self.root / "arm"
        self.data = self.source / "data"
        self.prepare("linux/arm64")
        self.snapshot()
        fallback, candidate = self.root / "old", self.root / "candidate"
        self.command("restore", self.backup, fallback, "--sha256", self.digest)
        self.docker("linux/arm64")
        self.check_image(fallback)
        self.images["linux/arm64"] = "sha256:" + "c" * 64
        self.publish("1.1.0")
        self.command("upgrade", self.backup, self.release, candidate, "--sha256", self.digest)
        self.check_image(candidate, "2" * 40, reject=True)
        self.docker("linux/arm64", "1.1.0", "2" * 40)
        self.check_image(candidate, "2" * 40)
        self.assertEqual(self.calls.read_text().splitlines(), ["context", "version", "inspect " + self.images["linux/arm64"]])
        self.check_image(fallback, reject=True)

    def test_check_image_rejects_missing_or_different_metadata(self):
        self.command("fresh", self.release, self.source, "--platform", "linux/amd64")
        self.docker()
        image = self.root / "image"
        for i, value in enumerate(("sha256:" + "c" * 64, "linux/arm64", "other", "1.1.0", "2" * 40)):
            fields = self.metadata.copy()
            fields[i] = value
            image.write_text("\t".join(fields) + "\n")
            self.check_image(self.source, reject=True)
        image.write_text("private-marker\n")
        self.check_image(self.source, reject=True)
        image.unlink()
        self.check_image(self.source, reject=True)
        self.docker()
        (self.root / "engine").write_text("linux/arm64\n")
        self.check_image(self.source, reject=True)
        self.assertEqual(self.calls.read_text(), "context\nversion\n")

    def test_check_image_stops_before_engine_access(self):
        self.command("fresh", self.release, self.source, "--platform", "linux/amd64")
        self.docker()
        for host in ("tcp://example.invalid", "ssh://example.invalid", "unix://relative"):
            self.check_image(self.source, reject=True, DOCKER_HOST=host)
        self.assertEqual(self.calls.read_text(), "")
        self.check_image(self.source, reject=True, DOCKER_HOST="ssh://example.invalid", DOCKER_CONTEXT="default")
        self.assertEqual(self.calls.read_text(), "context\n")
        self.docker()
        (self.root / "endpoint").write_text("ssh://example.invalid\n")
        self.check_image(self.source, reject=True, DOCKER_HOST="unix:///test.sock", DOCKER_CONTEXT="other")
        self.assertEqual(self.calls.read_text(), "context\n")
        self.docker()
        self.check_image(self.source, "abcdef1", reject=True)
        original = self.keys
        self.keys = self.root / "other"
        self.write_keys(self.keys)
        self.check_image(self.source, reject=True)
        self.keys = original
        (self.source / "compose.json").write_text("{}")
        self.check_image(self.source, reject=True)
        self.assertEqual(self.calls.read_text(), "")

    def test_restore_and_upgrade_preserve_the_source_and_original_release(self):
        self.prepare("linux/arm64")
        original = self.files(self.source)
        self.snapshot()
        saved = self.files(self.backup)
        before = self.files(self.data)
        self.assertEqual(self.files(self.backup / "data"), before)
        upgraded, restored = self.root / "new", self.root / "old"
        for version in ("1.0.0", "0.9.9"):
            self.publish(version)
            self.command("upgrade", self.backup, self.release, upgraded, "--sha256", self.digest, reject=True)
        self.images["linux/arm64"] = "sha256:" + "c" * 64
        self.publish("1.1.0")
        self.command("upgrade", self.backup, self.release, upgraded, "--sha256", self.digest)
        self.check_plan(upgraded, "linux/arm64")
        self.assertEqual(self.files(upgraded / "data"), before)
        self.command("restore", self.backup, restored, "--sha256", self.digest)
        self.images["linux/arm64"] = "sha256:" + "b" * 64
        self.check_plan(restored, "linux/arm64")
        self.command("verify", restored)
        self.assertEqual(self.files(restored / "data"), before)
        self.command("restore", self.backup, self.source, "--sha256", self.digest, reject=True)
        self.assertEqual(self.files(self.source), original)
        self.assertEqual(self.files(self.backup), saved)

    def test_unsafe_or_incomplete_source(self):
        self.prepare()
        self.command("backup", self.source, self.backup, reject=True)
        store = self.data / "production_cache.sqlite3"
        wal = Path(str(store) + "-wal")
        wal.write_bytes(b"not checkpointed")
        self.command("backup", self.source, self.backup, "--stopped", reject=True)
        wal.unlink()
        store.rename(self.root / "outside")
        self.command("verify", self.source, reject=True)
        store.symlink_to(self.root / "outside")
        self.command("backup", self.source, self.backup, "--stopped", reject=True)
        self.assertFalse(self.backup.exists())

    def test_empty_sqlite_sidecars_are_not_attachments(self):
        self.prepare()
        wal = self.data / "production_primary.sqlite3-wal"
        shm = self.data / "production_primary.sqlite3-shm"
        wal.touch()
        shm.write_bytes(bytes(32768))
        attachment = self.file.with_name(wal.name)
        attachment.write_bytes(b"keep this upload")
        self.snapshot()
        self.assertTrue(wal.exists() and shm.exists())
        saved = self.backup / "data"
        self.assertFalse((saved / wal.name).exists())
        self.assertFalse((saved / shm.name).exists())
        self.assertEqual((saved / attachment.relative_to(self.data)).read_bytes(), attachment.read_bytes())

    def withdrawal_pair(self):
        self.prepare()
        with sqlite3.connect(self.data / "production_primary.sqlite3") as db:
            db.executescript("""
                CREATE TABLE suppressions(workspace_id, channel_type, address_digest, topic, created_at);
                CREATE TABLE contact_topic_opt_outs(id, workspace_id, contact_id, channel_type, topic, created_at);
                INSERT INTO suppressions VALUES(1, 'email', 'private-marker', 'notes', '2026-12-21');
                INSERT INTO contact_topic_opt_outs VALUES(1, 1, 2, 'email', 'notes', '2026-12-21');
            """)
        db.close()
        self.snapshot()
        self.fallback = self.root / "fallback"
        self.command("restore", self.backup, self.fallback, "--sha256", self.digest)
        return ("compare-withdrawals", self.source, self.fallback, "--stopped")

    def test_withdrawal_check_compares_scope_and_identity_without_writing(self):
        check = self.withdrawal_pair()
        self.command(*check[:-1], reject=True)
        self.command(check[0], self.source, self.source, "--stopped", reject=True)
        before = self.files(self.source), self.files(self.fallback)
        self.assertIn(b"withdrawals match", self.command(*check))
        self.assertEqual(before, (self.files(self.source), self.files(self.fallback)))
        with sqlite3.connect(self.data / "production_primary.sqlite3") as db:
            for change in ("UPDATE suppressions SET workspace_id = 3",
                           "UPDATE suppressions SET address_digest = 'other'",
                           "UPDATE contact_topic_opt_outs SET contact_id = 3",
                           "UPDATE contact_topic_opt_outs SET topic = '*'"):
                db.execute(change)
                db.commit()
                self.command(*check, reject=True)
                db.execute("UPDATE suppressions SET workspace_id = 1, address_digest = 'private-marker'")
                db.execute("UPDATE contact_topic_opt_outs SET contact_id = 2, topic = 'notes'")
                db.commit()
        db.close()

    def test_earlier_schema_matches_until_an_operator_records_a_withdrawal(self):
        check = self.withdrawal_pair()
        with sqlite3.connect(self.data / "production_primary.sqlite3") as db:
            db.execute("INSERT INTO schema_migrations VALUES ('20261223000200')")
            db.commit()
            self.command(*check, reject=True)
            db.execute("CREATE TABLE manual_email_opt_outs(contact_topic_opt_out_id, recorded_by_id, source, created_at)")
            db.commit()
            self.assertIn(b"withdrawals match", self.command(*check))
            db.execute("INSERT INTO manual_email_opt_outs VALUES(1, 2, 'support', '2026-12-23')")
            db.commit()
            self.command(*check, reject=True)
        db.close()

    def test_changed_compose_and_reused_keys_stop_before_backup(self):
        self.prepare()
        plan = self.source / "compose.json"
        original = plan.read_bytes()
        contents = json.loads(original)
        contents["services"]["prepare"]["environment"]["RELAYMILL_PAUSE_DISPATCH"] = "0"
        plan.write_text(json.dumps(contents))
        self.command("backup", self.source, self.backup, "--stopped", reject=True)
        plan.write_bytes(original)
        self.keys.write_bytes((self.keys.read_bytes().splitlines()[0] + b"\n") * 4)
        self.command("backup", self.source, self.backup, "--stopped", reject=True)
        self.assertFalse(self.backup.exists())

    def test_read_only_snapshot_produces_writable_private_copies(self):
        self.prepare()
        self.snapshot()
        saved = self.backup / "data"
        self.publish("1.1.0")
        dirs = [saved, *(p for p in saved.rglob("*") if p.is_dir())]
        for path in saved.rglob("*"):
            if path.is_file():
                path.chmod(0o400)
        for path in dirs:
            path.chmod(0o500)
            self.addCleanup(path.chmod, 0o700)
        for operation, extra in (("upgrade", [self.release]), ("restore", [])):
            target = self.root / operation
            self.command(operation, self.backup, *extra, target, "--sha256", self.digest)
            for path in target.rglob("*"):
                self.assertEqual(path.stat().st_mode & 0o777, 0o700 if path.is_dir() else 0o600)
            self.assertEqual(saved.stat().st_mode & 0o777, 0o500)
            self.assertEqual((saved / "production_primary.sqlite3").stat().st_mode & 0o777, 0o400)

    def test_store_needs_a_migration_and_image_map_must_be_an_object(self):
        self.prepare()
        with sqlite3.connect(self.data / "production_primary.sqlite3") as db:
            db.execute("UPDATE schema_migrations SET version = NULL")
        db.close()
        self.command("verify", self.source, reject=True)
        self.command("backup", self.source, self.backup, "--stopped", reject=True)
        self.images = list(self.images)
        self.publish("1.2.0")
        self.command("fresh", self.release, self.root / "invalid", "--platform", "linux/arm64", reject=True)
        self.assertFalse((self.root / "invalid").exists())

    def test_snapshot_requires_the_original_keys_digest_and_bytes(self):
        self.prepare()
        self.snapshot()
        dest = self.root / "copy"
        self.command("restore", self.backup, dest, "--sha256", "0" * 64, reject=True)
        original = self.keys
        self.keys = self.root / "other"
        self.write_keys(self.keys)
        self.command("verify", self.source, reject=True)
        self.command("restore", self.backup, dest, "--sha256", self.digest, reject=True)
        self.keys = original
        saved = self.backup / "data" / self.file.relative_to(self.data)
        self.assertEqual(saved.read_bytes(), self.file.read_bytes())
        saved.write_bytes(b"other attachment")
        self.command("restore", self.backup, dest, "--sha256", self.digest, reject=True)
        self.assertFalse(dest.exists())

    def test_fresh_rejects_an_existing_directory_and_unpinned_image(self):
        self.source.mkdir()
        self.command("fresh", self.release, self.source, "--platform", "linux/amd64", reject=True)
        self.assertEqual(list(self.source.iterdir()), [])
        self.images["linux/amd64"] = "relaymill:latest"
        self.publish("1.0.0")
        self.command("fresh", self.release, self.root / "bad", "--platform", "linux/amd64", reject=True)
        self.assertFalse((self.root / "bad").exists())


if __name__ == "__main__":
    unittest.main()
