# Core release checklist

**Status — unreleased.** Core has first priority under the [January 2 decision](../agent/05_SPEC_DELTA_PROTOCOL.md#independent-release-decisions). Its release can proceed as soon as its own requirements are met and the owner approves that candidate. Development checkouts and local previews remain available for evaluation.

## S6 candidate qualification

Keep one record for each candidate. Record the commit, version, platform, image ID, archive digest, test date, operator, command, expected and observed results, and a link to redacted evidence. Use the [acceptance matrix](../agent/06_ACCEPTANCE_MATRIX.md) to check every applicable Must against that candidate. A missing result, a failed check or an unresolved regression in a shared dependency keeps the affected candidate on hold. Retest affected paths after a change.

| Area | Evidence needed to pass | Current gap |
|---|---|---|
| Distribution | Match the published-source candidate to reproducible Linux amd64 and arm64 artifacts, their digests, independent authenticity checks and installation instructions. Check the shipped files, dependencies, license and supported platforms. | The [local builder](LOCAL_PREVIEW.md#on-the-build-machine) produces preview artifacts. Final release builds and native verification are pending. |
| First installation | On the reference Ubuntu 24.04 host with one CPU and 2 GB of memory, time a clean public HTTPS installation against the five-minute target. Verify certificate, health, first operator, restart, safe reinstall and separate instance keys. | The [stopped staging flow](INSTALL_STAGING.md) and loopback preview cover different parts. Public host testing awaits authorization. |
| Recovery | On separate storage, upgrade from the supported earlier version, interrupt and retry, restore a cold backup, check files and four stores, and independently rehearse rollback. Account for queued work and later events. | [Source checks](../../RE_ENTRY.md#rehearse-installation-staging) still need confirmation with the release artifacts and a measured restore on the target host. |
| First newsletter | A first-time operator can set up the workspace, record permission, draft, obtain human approval, schedule and reconcile each recipient. Confirm the two languages, accessibility, workspace isolation, error handling and sustained load on the candidate. | [The two-reader exercise](../../RE_ENTRY.md#follow-two-readers-through-a-late-receipt) uses intercepted traffic. Independent user and sustained candidate checks remain open. |
| Models and tools | Check Core's required bilingual writing skills and complete tool inventory. Verify each named desktop client, scoped consent, review and scheduling choices, refusal, revocation and reconnect on the real host. | [SDK and permission checks](ASSISTED_DRAFTS.md#choose-email-operations) cover isolated clients. Full skills and tool coverage and S6 desktop evidence are pending. |
| Delivery | After separate authorization, follow [SES](SES_QUALIFICATION.md#before-a-live-trial) and [SMTP](SMTP_QUALIFICATION.md#verification-and-rollback) qualification. Verify authentication, replies from the provider, one-click unsubscribe and suppression. Retain evidence of late or duplicated events. | Live delivery and feedback remain open. SMTP acceptance alone does not prove delivery. An uncertain outcome stays on hold. |

## S7 release decision

1. Review the S6 record, security and dependency findings, known limitations, upgrade instructions, backup location and fallback with the owner. Record explicit approval for the exact version, commit, artifacts and channel before tagging or publishing. Keep deployment, external sends and public registration separately controlled.
2. After authorized publication, retrieve the artifacts through the intended public channel. Compare source revision, platform, checksums and authenticity with the approved record. Install from the retrieved copy and verify startup, restart, health, persistence and the documented recovery procedure.
3. Record the public locations, time, verification results and remaining issues. Keep the decision open if any check fails. Update this status only after publication and verification.

## Stop and roll back

Stop on a wrong artifact, failed boot or migration, loss of data, broken isolation, unexpected dispatch, missing withdrawal or uncertain restore. Pause dispatch and further rollout. Preserve the affected state and evidence. If already published, follow the authorized withdrawal or correction procedure for that channel.

Restore the original image and its matching pre-upgrade snapshot into a separate directory. Keep the migrated stores intact. [Compare withdrawals](INSTALL_STAGING.md#compare-email-withdrawals-before-a-switch) and [reconcile changes through cutover](UPGRADE_DRILL.md#limits-for-a-real-cutover), including revocations, receipts, deletions and outstanding attempts. Never replay a queue blindly or retry an unknown result. If any interval is missing, stay paused. Verify the fallback and obtain the applicable approval before switching or resuming.
