# Stage a stopped Core installation

Use [the local preview](LOCAL_PREVIEW.md#start-here) to try the product. Use this procedure to prepare a separate release directory and rehearse recovery. It creates no web endpoint, worker, account or public certificate. The generated Compose file has two one-off services with networking disabled, no published ports, dispatch paused and image pulls disabled.

## Prepare inputs

- Use Linux, Python 3.10 or newer with SQLite, a private operator account and storage accessible only to that account. Use an unused destination on protected storage for each step. Allow space for the source, snapshot and each independent copy.
- Copy [the image receipt template](../../deploy/release/images.example.json) outside the checkout. Fill in the three-part version and the full, distinct Linux image IDs from a separately verified release. Match the loaded image to the platform, version and trusted publication record before running any container. The placeholders will fail. The tool checks the input format and selects the requested image. It cannot establish publisher identity or check what an image contains.
- Supply the absolute path of the existing private instance key file through `RELAYMILL_INSTALL_KEYS`. For a fresh rehearsal provision a separate test file through protected configuration. Use the [four-line Rails format](../../config/environments/production.rb), four different 64-character lowercase hexadecimal values, one per line, owner-only permissions. Keep the file outside every instance and backup. Retain a protected copy separately. The instance records a fingerprint and Compose mounts the original file read-only.

## Prepare an empty instance

Use dedicated private paths for the variables below. Choose `linux/arm64` on a matching host. The release selector does not create images or emulate another architecture.

```sh
bin/stage-install fresh "$release" "$instance" --platform linux/amd64
docker compose -f "$instance/compose.json" --profile prepare --profile verify config --quiet
```

Review the selected image and the two mounts. Only on an authorized isolated engine with the matching image loaded, prepare this new directory. Run these commands one at a time and stop on any failure.

```sh
docker compose -f "$instance/compose.json" run --rm --no-deps --pull never prepare
docker compose -f "$instance/compose.json" run --rm --no-deps --pull never verify
bin/stage-install verify "$instance"
```

For an existing installation, start with `verify` on the stopped directory. A missing store, changed configuration or key mismatch needs investigation. Running database preparation against the original could silently create a missing database. Leave the local preview directory under the control of `install.sh`.

## Take a cold snapshot

Stop all writers first, including uploads and background work. Keep them stopped for the entire copy. Confirm the four databases are checkpointed. A nonempty write-ahead log or a rollback journal stops the operation. Do not delete these files to get past the check. A read-only connection may leave an empty WAL and its shared-memory index. The copy omits these transient files. The flag below is an operator confirmation. The tool does not stop processes.

```sh
bin/stage-install backup "$instance" "$backup" --stopped
```

Save the printed SHA-256 of `snapshot.json` independently with the release and checkpoint time. The snapshot contains all four stores and files under `data/`, including local attachments. It excludes the external key file. It is a sensitive plaintext directory. Use protected storage and a separately approved encrypted transport for any off-host backup. External buckets and changes after capture are outside this snapshot.

## Rehearse an upgrade and rollback

Use the digest saved at capture for both operations. Restore also supports a same-version reinstall on a new directory. The snapshot records the original platform and release. Upgrade requires a higher version.

```sh
bin/stage-install upgrade "$backup" "$next_release" "$candidate" --sha256 "$saved_digest"
bin/stage-install restore "$backup" "$fallback" --sha256 "$saved_digest"
```

Use the preparation and verification steps on the candidate only. Verify the fallback with its original image. A rollback uses the pre-upgrade snapshot in a separate directory. Never point an older image at migrated data. Compare the original and restored records before considering a switch. Keep both copies isolated. They can contain active sessions, credentials, pending jobs and earlier consent. Reconcile later withdrawals, provider receipts and revocations from independent records. Unknown outcomes stay on hold. This procedure ends before any cutover or dispatch.

## Reproduce the checks

Run `python3 -IB test/stage-install.py -v` for isolated SQLite fixtures, both image selections, key and file mismatch checks, and a protected original. No engine or provider is needed.

For a separate source check, use a disposable checkout, isolated dependencies, synthetic keys and no external database configuration. Block outbound connections. On each prepared directory, set `RELAYMILL_STORAGE_DIR` to its absolute `data` path, `RELAYMILL_KEY_FILE` to the test key path, `RELAYMILL_PAUSE_DISPATCH=1` and `RAILS_ENV=production`. Run `bundle exec ruby bin/rails db:prepare` and `bundle exec ruby -r ./lib/relay_mill/preview_stores -e 'RelayMill::PreviewStores.verify!(ENV.fetch("RELAYMILL_STORAGE_DIR"))'`. Close both processes and run the host verification. Add one synthetic attachment before the cold snapshot and compare it in both copies. Parse the Compose files offline. Use the same source and synthetic image IDs only for this source check.
