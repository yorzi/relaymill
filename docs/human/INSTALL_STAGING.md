# Stage a stopped Core installation

Use [the local preview](LOCAL_PREVIEW.md#start-here) to try the product. Use this procedure to prepare a separate release directory and rehearse recovery. It creates no web endpoint, worker, account or public certificate. The generated Compose file has two one-off services with networking disabled, no published ports, dispatch paused and image pulls disabled.

## Prepare inputs

- Use Linux, Python 3.10 or newer with SQLite, a private operator account and storage accessible only to that account. Use an unused destination on protected storage for each step. Allow space for the source, snapshot and each independent copy.
- Copy [the image receipt template](../../deploy/release/images.example.json) outside the checkout. Fill in the three-part version and the full, distinct Linux image IDs from a separately verified release. The placeholders will fail. Retain the full source commit independently. Use IDs for the target [Docker image store](LOCAL_PREVIEW.md#on-the-build-machine). An archive checksum or a multi-platform index digest cannot stand in for a loaded image ID.
- Supply the absolute path of the existing private instance key file through `RELAYMILL_INSTALL_KEYS`. For a fresh rehearsal provision a separate test file through protected configuration. Use the [four-line Rails format](../../config/environments/production.rb), four different 64-character lowercase hexadecimal values, one per line, owner-only permissions. Keep the file outside every instance and backup. Retain a protected copy separately. The instance records a fingerprint and Compose mounts the original file read-only.

## Verify an offline release index

Release operators can derive a candidate receipt from a complete local OCI image layout. Start with a trusted, immutable export on separate storage. Obtain the multi-platform index digest, version and 40-character commit from an independent release record. Keep the `sha256:` prefix on the index digest. Set `store` to `classic` or `containerd` for the intended host and choose an unused output file outside the layout. This command needs neither Docker nor instance keys.

```sh
bin/stage-install image-receipt "$layout" "$release" --index "$index_digest" \
  --version "$version" --revision "$revision" --store "$store"
```

The root `index.json` can be the recorded index or a catalog pointing to it. The command checks exactly one Linux amd64 and one Linux arm64 image. It checks each manifest and configuration, [Core labels](#check-the-loaded-image), default CPU variants, stored layer sizes and digests, and the ordered uncompressed digests in `rootfs.diff_ids`. It reads raw and gzip tar layers in chunks without extracting them. Allow time for a full read plus a second pass through compressed layers. Use OCI media types and ordinary files without links. Other compression formats and nested indexes beyond the catalog are unsupported.

For classic Docker the output selects the configuration digest. For the containerd store it selects the individual platform manifest digest. Keep separate receipts for the two stores. Import or retrieve the exact platform image only when authorized, then [check the actual local ID](#check-the-loaded-image) on each native engine. An engine reporting an index ID instead of a platform image must stay on hold. Do not edit a receipt to fit the engine.

Recognized Buildx attestation descriptors with `unknown/unknown` must refer to one of these manifests. The check verifies their manifest bytes and subject references only. Verify provenance, signatures, layer contents, boot and recovery independently. Retain the index digest, source revision, version, store, receipt digest and native observations together.

## Compare independent Core builds

Build the same [reviewed plan](RELEASE.md#prepare-a-local-build-plan) twice in separate clean environments with independent caches. Keep each build record and obtain each index digest from its own trusted record. Use two immutable OCI export directories. Run this read-only check before preparing receipts.

```sh
bin/stage-install compare-builds "$layout" "$rebuild" \
  --index "$index_digest" --rebuild-index "$rebuild_digest" \
  --version "$version" --revision "$revision"
```

The command rechecks both layouts even when their recorded indexes match. It compares the stored layer digests in order, configuration and manifest for each platform, then the selected index. A local catalog wrapping the selected index can differ. A different selected index stops the check even when both platform images match. Review the metadata and attestation differences before proceeding. Keep both originals.

Matching results cover only the selected index and verified image content. The command cannot tell whether one export was copied from the other, authenticate attestations or establish that either image boots. Check build independence and provenance separately. It needs no Docker connection or installation keys and creates no files.

## Prepare an empty instance

Use dedicated private paths for the variables below. Choose `linux/arm64` on a matching host. The release selector does not create images or emulate another architecture.

```sh
bin/stage-install fresh "$release" "$instance" --platform linux/amd64
docker compose -f "$instance/compose.json" --profile prepare --profile verify config --quiet
bin/stage-install check-image "$instance" --revision "$revision"
```

### Check the loaded image

Set `revision` to the 40 lowercase hexadecimal characters of the independently verified source commit. Use a trusted local Docker CLI and a Unix socket. Check the engine and image before the first database operation, including on restored copies. Keep the context, socket, files and operator unchanged through the subsequent commands. Repeat the check if any input changes.

The check reads the installation plan, compares the key fingerprint and generated Compose configuration, and requires a private data directory. It accepts an empty directory for a fresh installation. It checks the native engine platform and inspects the exact local image ID for that platform. Release builds must set these OCI labels on the image configuration.

| Label | Expected value |
|---|---|
| `org.opencontainers.image.title` | `RelayMill Core` |
| `org.opencontainers.image.version` | Three-part version in the receipt, without a leading v |
| `org.opencontainers.image.revision` | Full source commit supplied with `--revision` |

The command never pulls or runs an image. Matching labels cannot establish publisher identity or verify image contents. Check artifact authenticity separately. A connection failure, missing label or mismatch means stop and check the release record. Do not substitute a preview image or edit the receipt to force a match.

### Prepare the databases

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
bin/stage-install check-image "$candidate" --revision "$next_revision"
bin/stage-install restore "$backup" "$fallback" --sha256 "$saved_digest"
bin/stage-install check-image "$fallback" --revision "$original_revision"
```

Use the preparation and verification steps on the candidate only. Verify the fallback with its original image. A rollback uses the pre-upgrade snapshot in a separate directory. Never point an older image at migrated data. Compare the original and restored records before considering a switch. Keep both copies isolated. They can contain active sessions, credentials, pending jobs and earlier consent. Reconcile later withdrawals, provider receipts and revocations from independent records. Unknown outcomes stay on hold. This procedure ends before any cutover or dispatch.

## Compare email withdrawals before a switch

When the source is still available, stop both instances and freeze uploads. Use the same operator, protected key file and host paths used to prepare their Compose files. Compare each stopped instance to the other, including after an upgrade. This reads the two primary stores without creating SQLite sidecars.

```sh
bin/stage-install compare-withdrawals "$candidate" "$fallback" --stopped
```

- A mismatch or failed check means hold. A valid snapshot can predate a global opt-out even if the earlier topic opt-out is present. Keep the source, preserve the operator record and reconcile the missing events. Do not remove withdrawals to make the comparison pass.
- A match covers recorded email suppressions, contact withdrawals, their scope and timestamp, and manual records with the recording user and source. The earlier schema can match an empty manual history. Equal record counts alone are insufficient. The command emits no addresses or contact IDs.
- A match cannot establish permission to send. Review later events, changed identities, grants, delivery attempts, receipts and queued work separately. With the source lost, use independent records from the start of the snapshot through the proposed switch. Missing records block a switch.

## Reproduce the checks

WORK-20270102-13 · Run `python3 -IB test/stage-install.py -v`. Three new cases failed on `e8832ba` before adding comparison. All 21 passed with the new command. Synthetic exports covered a direct index and a wrapped one, a reused directory, a wrong revision or digest, corruption on either side, a gzip timestamp change, an arm64 configuration change, a manifest annotation and an extra attestation. The checks preserved both inputs. Real release exports remain pending.

WORK-20270102-08 · On `2ec70a80` the new receipt command was missing. An early implementation accepted a missing root filesystem record. Run `python3 -IB test/stage-install.py -v` and `sh test/preview-check.sh`. All 18 tests and eight preview groups passed after the fix. Direct and catalog-wrapped fixtures used raw and gzip tar layers. Both store selections fed `fresh` and `check-image` for each platform. Wrong variants, mixed releases, changed layers, wrong order, unrelated attestations and an existing destination stopped receipt creation. These are synthetic files and simulated engines only.

To repeat the schema transition, use `e7f426d56e7617d2799f79e084ca84c5e4f559e2` for the source and fallback and `10ec235293a7a2abe9d567d8fd202bb5fd1b983d` for the candidate application. Use the current staging CLI for all three. In the isolated source check below, create an administrator and one synthetic email reader. Record an address and contact withdrawal for the topic `notes` with `TopicUnsubscribe.record!` before backup. Close the source connections. Upgrade a copy and restore another from the same snapshot. The copies must match before a new manual withdrawal.

On the upgraded copy, have that administrator record an all-email withdrawal with `ManualEmailOptOut.record!` using the current address version, scope `all`, no topic and source `support`. Confirm the review and close the connections. Require two suppressions, two contact withdrawals, one manual record and zero delivery attempts. The candidate must now differ from the fallback. Reopen the fallback using the earlier code. Verify it decrypts the same synthetic email, lacks the new table, retains just the earlier topic and matches the untouched source.

Run `python3 -IB test/stage-install.py -v` for isolated SQLite fixtures, both image selections, key and file mismatch checks, and a protected original. The Docker double checks the context and host selection, read-only calls and refusal of altered image metadata. No engine or provider is needed. On each native release host repeat the loaded image check against the trusted record, then with a different commit. Only the original should match.

For a separate source check, use a disposable checkout, isolated dependencies, synthetic keys and no external database configuration. Block outbound connections. On each prepared directory, set `RELAYMILL_STORAGE_DIR` to its absolute `data` path, `RELAYMILL_KEY_FILE` to the test key path, `RELAYMILL_PAUSE_DISPATCH=1` and `RAILS_ENV=production`. Run `bundle exec ruby bin/rails db:prepare` and `bundle exec ruby -r ./lib/relay_mill/preview_stores -e 'RelayMill::PreviewStores.verify!(ENV.fetch("RELAYMILL_STORAGE_DIR"))'`. Close both processes and run the host verification. Add one synthetic attachment before the cold snapshot and compare it in both copies. Parse the Compose files offline. Use the same source and synthetic image IDs only for this source check.
