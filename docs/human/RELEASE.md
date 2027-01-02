# Core release checklist

**Status — unreleased.** Core has first priority under the [January 2 decision](../agent/05_SPEC_DELTA_PROTOCOL.md#independent-release-decisions). Its release can proceed as soon as its own requirements are met and the owner approves that candidate. Development checkouts and local previews remain available for evaluation.

## S6 candidate qualification

Keep one record for each candidate. Record the commit, version, platform, image ID, archive digest, test date, operator, command, expected and observed results, and a link to redacted evidence. Use the [acceptance matrix](../agent/06_ACCEPTANCE_MATRIX.md) to check every applicable Must against that candidate. A missing result, a failed check or an unresolved regression in a shared dependency keeps the affected candidate on hold. Retest affected paths after a change.

| Area | Evidence needed to pass | Current gap |
|---|---|---|
| Distribution | Match the published-source candidate to reproducible Linux amd64 and arm64 artifacts, their digests, independent authenticity checks and installation instructions. Check the shipped files, dependencies, license and supported platforms. | [Offline index checks](INSTALL_STAGING.md#verify-an-offline-release-index) can prepare candidate receipts. The [local builder](LOCAL_PREVIEW.md#on-the-build-machine) produces previews. Final builds and native verification are pending. |
| First installation | On the reference Ubuntu 24.04 host with one CPU and 2 GB of memory, time a clean public HTTPS installation against the five-minute target. Verify certificate, health, first operator, restart, safe reinstall and separate instance keys. | The [stopped staging flow](INSTALL_STAGING.md) and loopback preview cover different parts. Public host testing awaits authorization. |
| Recovery | On separate storage, upgrade from the supported earlier version, interrupt and retry, restore a cold backup, check files and four stores, and independently rehearse rollback. Account for queued work and later events. | [Source checks](../../RE_ENTRY.md#rehearse-installation-staging) still need confirmation with the release artifacts and a measured restore on the target host. |
| First newsletter | A first-time operator can set up the workspace, record permission, draft, obtain human approval, schedule and reconcile each recipient. Confirm the two languages, accessibility, workspace isolation, error handling and sustained load on the candidate. | [The two-reader exercise](../../RE_ENTRY.md#follow-two-readers-through-a-late-receipt) uses intercepted traffic. Independent user and sustained candidate checks remain open. |
| Models and tools | Check all [four bilingual skills](ASSISTED_DRAFTS.md#use-the-four-built-in-skills), the [MCP inventory and both desktop clients](#desktop-and-tool-qualification). | [SDK and permission checks](ASSISTED_DRAFTS.md#choose-email-operations) cover isolated clients. Desktop use, model behavior and the remaining tool coverage still need evidence. |
| Delivery | After separate authorization, follow [SES](SES_QUALIFICATION.md#before-a-live-trial) and [SMTP](SMTP_QUALIFICATION.md#verification-and-rollback) qualification. Verify authentication, replies from the provider, one-click unsubscribe and suppression. Retain evidence of late or duplicated events. | Live delivery and feedback remain open. SMTP acceptance alone does not prove delivery. An uncertain outcome stays on hold. |

### Desktop and tool qualification

Use Claude Desktop and Cursor against the same candidate. Across the two real applications, demonstrate both a Workspace Token and OAuth with dynamic client registration. Record each client version, host platform, connection method, result and date without credentials, callback parameters or personal data. Mark unsupported combinations as such. Both clients and both connection methods need working evidence.

1. Use isolated workspaces, synthetic contacts and paused dispatch. Check discovery, refusal, revocation and reconnect. For OAuth, verify [registration](ASSISTED_DRAFTS.md#check-native-client-registration-in-the-application), callback, resource, consent and S256 exchange. Confirm that a workspace switch or role change does not expand access.
2. Repeat the [four skill examples](ASSISTED_DRAFTS.md#use-the-four-built-in-skills) in both languages. Compare counts to the web page, save a suggestion only after personal review, check segment conditions manually and reconcile the sample rates. Record results obtained by following web instructions separately from tool calls.
3. Check MCP against the same services and permissions used by the web app for contacts, segments, campaigns, templates, sequences, channel status, requesting approval, test sending and analytics. Match results, errors and side effects. Counts and draft suggestions cover only part of that list. Current optional tools cover audience preview, requesting review and scheduling. Missing operations remain open. Keep test sends intercepted unless separately authorized.
4. Verify that older grants retain their choices. New submission and scheduling choices start unchecked and are independent. Require explicit confirmation of an unsegmented list, a human decision on the reviewed version and a separate scheduling grant. The assistant must never approve. Stop on any permission discrepancy.

### Prepare a local build plan

Use a trusted Linux checkout and Docker Buildx with Bake validation support (tested with 0.31.0). Check the approved source commit independently. The following Bash block exports committed files with consistent modes into a new private directory, renders [the Core recipe](../../deploy/release/core.hcl) and reads the saved plan back. Both invocations use `--print` and an unavailable socket. No build or publication occurs.

```bash
(
  set -euo pipefail
  umask 077
  revision=$(git rev-parse --verify HEAD)
  epoch=$(git show -s --format=%ct "$revision")
  work=$(mktemp -d)
  mkdir "$work/source" "$work/home"
  git -c tar.umask=0022 archive --format=tar "$revision" | tar --no-same-owner -xpf - -C "$work/source"
  cd "$work"
  offline=(env -i PATH="$PATH" HOME="$PWD/home" DOCKER_HOST="unix://$PWD/absent.sock")
  "${offline[@]}" CORE_REVISION="$revision" CORE_VERSION=1.0.0 CORE_EPOCH="$epoch" \
    CORE_DOCKERFILE="$(cat source/Dockerfile)" \
    docker buildx bake --file source/deploy/release/core.hcl --print core > plan.json
  "${offline[@]}" docker buildx bake --file plan.json --print core | cmp - plan.json
  sha256sum plan.json
  printf '%s\n' "$revision" "$PWD"
)
```

Review `plan.json` before any build. Expect only the `core` target, the exported `source` context, both Linux platforms, the commit timestamp and the [three Core labels](INSTALL_STAGING.md#check-the-loaded-image). Check the embedded Dockerfile against the [pinned inputs](#review-the-release-inputs). Output must be a local OCI directory named `layout` with gzip compression and timestamp rewriting. Stop on a modified context, existing output, registry output, tags or credentials. Retain the printed digest and commit independently.

When a build is authorized and resources are available, use the saved plan from that directory with a multi-platform builder supporting `rewrite-timestamp` (BuildKit 0.13 or later). Retain the builder version, provenance, multi-platform digest and per-platform manifests for [offline receipt checks](INSTALL_STAGING.md#verify-an-offline-release-index). [Compare independent builds](INSTALL_STAGING.md#compare-independent-core-builds), including layer and configuration digests. Investigate any variation, including generated assets, compiled extensions and attestations. The plan still uses online Ruby and npm installation. A stable plan alone gives no evidence of equal image bytes, verified provenance or working installations.

To repeat the offline check, run `python3 -IB test/release-plan.py -v`. It resolves both the recipe and its JSON output through the installed Buildx CLI, checks the full target and rejects absent or malformed inputs without a live engine.

### Review the release inputs

The recipe checks the SHA-256 of the exported Dockerfile before embedding the release instructions. Its two image references include the official Docker Hub index digests. To review or refresh them, use `docker buildx imagetools inspect --raw` on each tagged reference and again on the chosen index by digest. Compare the raw bytes and their SHA-256. For each index, fetch the Linux amd64 and arm64 child manifests by digest and check both length and SHA-256 against their descriptors. Record these results with the candidate. A moving tag cannot identify an earlier build.

The tools and encryption stages use the Debian snapshot at `20270101T000000Z`. Both use only the three listed sources. APT must verify the Debian signatures and all three InRelease files must match their SHA-256 before installation. The archived security source alone permits replay past its expiry. The runtime retains its regular package sources. Before qualification, review available security updates and refresh the snapshot and hashes together if needed. Never fall back to a live mirror during a replay.

Repeat package resolution for each architecture in a disposable environment with the reviewed sources, an empty package list directory and the Debian archive keyring. After the update and checksum steps in the plan, simulate both installation commands with `apt-get -s` using the same source options. Change one expected hash and confirm the command stops before installation. Keep the checked-in Dockerfile and preview build path separate from these release pins.

### Check the Bundler installer

Before installing any gems, BuildKit verifies the SHA-256 of the Bundler archive from RubyGems. An offline step checks the corresponding entry in [Gemfile.lock](../../Gemfile.lock) and installs only the local archive. The following dependency installation still needs registry access. When changing Bundler, review the locked version, digest and [recipe](../../deploy/release/core.hcl) together.

Run `python3 -IB test/release-plan.py -v` and compare the archive from the plan's HTTPS URL with its `ADD --checksum` and the lockfile. In a disposable Ruby environment with an empty gem home, repeat the offline step with the verified file. With only the expected checksum in a scratch copy of the lockfile changed, the same step must stop before installing Bundler. Both cases passed with Ruby 4.0.10 and Bundler 4.0.24.

With a local builder and access to public image metadata, check the saved plan from the private directory using `docker buildx bake -f plan.json --call=check --set core.output=type=cacheonly --set core.platform=linux/amd64 core`. Check which architecture the builder actually reports. This reads the build definition without running its installation steps or exporting an image.

## S7 release decision

The planned Core channels are a GitHub Release for `v1.0.0` and the public GHCR image for Linux amd64 and arm64. Both remain pending. Only in the approved release change, remove the pre-release [invitation gate](../../app/services/registration_gate.rb), its [form dependency](../../app/views/registrations/new.html.erb) and the need for `REGISTRATION_OPEN` and `INVITE_CODES`. Preserve first-operator setup, workspace invitations, membership boundaries and approval rights. Retest affected paths on the final candidate and confirm approval for its exact revision. No running instance changes as part of this checklist.

For the pre-release comparison use isolated test databases and compiled assets. Run `bin/rails test test/{identity,first_operator_race,workspace_members,workspace_invitation,workspace_invitation_flow,workspace_review_access,registry,draft_proposals}_test.rb --seed 61303`. On `b11e1bbd`, 63 tests and 1,117 assertions passed with the gate in place. For the approved change, update the invite-specific expectations and repeat the operator, membership and review checks.

1. Review the S6 record, security and dependency findings, known limitations, upgrade instructions, backup location and fallback with the owner. Record explicit approval for the exact version, commit, artifacts and channel before tagging or publishing. Keep deployment, external sends and public registration separately controlled.
2. After authorized publication, retrieve the GitHub assets and both GHCR platform images through public access. Compare the tag, source revision, index, per-platform digests, checksums and authenticity with the approved record. Install from the retrieved copies and verify startup, restart, health, persistence and the documented recovery procedure.
3. Record the public locations, time, verification results and remaining issues. Keep the decision open if any check fails. Update this status only after publication and verification.

## Stop and roll back

Stop on a wrong artifact, failed boot or migration, loss of data, broken isolation, unexpected dispatch, missing withdrawal or uncertain restore. Pause dispatch and further rollout. Preserve the affected state and evidence. If already published, follow the authorized withdrawal or correction procedure for that channel.

Restore the original image and its matching pre-upgrade snapshot into a separate directory. Keep the migrated stores intact. [Compare withdrawals](INSTALL_STAGING.md#compare-email-withdrawals-before-a-switch) and [reconcile changes through cutover](UPGRADE_DRILL.md#limits-for-a-real-cutover), including revocations, receipts, deletions and outstanding attempts. Never replay a queue blindly or retry an unknown result. If any interval is missing, stay paused. Verify the fallback and obtain the applicable approval before switching or resuming.
