# RelayMill Core

RelayMill Core is a self-hosted newsletter application for small teams. An editor prepares an update for readers who agreed to a topic. A designated person reviews the exact message and audience. The operator can then account for each recipient, including anyone skipped or still awaiting confirmation.

## Find your next action

Start on [Today](RE_ENTRY.md#follow-a-broadcast-from-today-to-recipient-results). Check the workspace and dispatch state before choosing a draft, a pending request or a saved schedule. An unconfirmed attempt needs a provider check before any resend. Use **Menu** on a phone to find the same destinations.

## Try one update

1. Follow the [local Docker preview](docs/human/LOCAL_PREVIEW.md#start-here). Run `./install.sh --check` before `./install.sh --local`. Verify **Dispatch is paused**. Use fictional contacts and leave the schedule blank. The preview needs no provider keys.
2. Open [Broadcast guide and help](RE_ENTRY.md#review-the-workspace-broadcast-guide) in the intended workspace. Check [topic permission for the address version](RE_ENTRY.md#record-marketing-consent). If a reader opts out, [check which addresses the request covers](RE_ENTRY.md#check-which-addresses-a-withdrawal-covers). An import alone gives no permission.
3. In an isolated test with a synthetic sender, [submit the saved draft](RE_ENTRY.md#submit-a-core-broadcast-for-human-review). Check the request number, sender, audience and copy. Only an instance operator who belongs to that workspace can [grant approval rights](RE_ENTRY.md#manage-approval-rights). Approval and scheduling are separate actions.
4. For a scheduled request, choose **View delivery report** by the request number. In [Recipient results](RE_ENTRY.md#review-delivery-results), open the attempt number to follow one recipient as feedback arrives. Match the identity and address version to the attempt and its receipts. If the outcome is unknown, keep it on hold. Missing feedback alone never justifies another send.

**A two-reader check.** Alder opts out after approval. Birch's submission times out. Expect no attempt for Alder and one unresolved attempt for Birch. A matching acceptance received twice counts once. Only a separate delivery receipt confirms acceptance by the receiving server. [Run this check without sending mail](RE_ENTRY.md#reconcile-the-first-letter).

## Develop and verify

See the [Core release checklist](docs/human/RELEASE.md) for qualification gaps, publication and rollback.

For an offline installation rehearsal, [stage a separate release directory](docs/human/INSTALL_STAGING.md). Verify a cold snapshot and prepare independent upgrade and rollback copies. This ends before starting services or publishing an endpoint.

The Rails host serves the workspace at `/` and mounts the administration engine at `/admin`. See the [setup and verification commands](RE_ENTRY.md), [acceptance matrix](docs/agent/06_ACCEPTANCE_MATRIX.md) and [baseline receipt](SPEC_BASELINE.md). Core is distributed under the [MIT license](LICENSE).

[Try the four bilingual skills](docs/human/ASSISTED_DRAFTS.md#use-the-four-built-in-skills) for audience counts, writing, segmentation and delivery review. [Review an agent or model suggestion](docs/human/ASSISTED_DRAFTS.md) using a workspace token or the browser. Saving a suggestion creates an unaddressed draft.
