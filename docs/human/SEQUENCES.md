# Review email sequences

This private preview records decisions, enrollment and the first planned step. No sequence worker submits email. The existing marketing broadcast worker remains separate. Use synthetic contacts and local provider fixtures for this drill.

## Submit and review

1. In the active workspace, configure the SES marketing profile and signed receipt settings. Open **Email sequences → New sequence** as an administrator or editor. Choose the broadcast sender and topic that can supply delivery events. Optional segment rules narrow the eligible contacts. Set a UTC start and either a UTC end or **Until revoked or replaced**.
2. Specify the period length and a positive person limit. In each step choose a marketing sender, the required email permission topic, subject, format and copy. Delays and optional exclusive deadlines are measured in minutes from the original verified delivery. Enter steps in chronological order. Use **Add a step** to extend the plan. Check **Remove this step** to drop a row when updating. Submitting a revision stops outstanding work on the previous version.
3. A member with approval authority reviews the version link. Check the workspace, sender, original broadcast topic, segment, per-step permission topics, body, timing, current consumption and proposed limit. The preview renders plain text with synthetic contact values before the unsubscribe footer. Open the source to inspect variables and renderer version. The approval button follows every step. Older links retain their submitted source and cannot approve a newer version.
4. Review the history by contact number and source delivery number. Pause or exit an enrollment as an administrator or editor. Resume rechecks the original approval, identity, permission, segment and deadline. An approver can revoke the sequence. Stopping an enrollment never returns a place. A new approval never adopts earlier work.

## Event and period rules

Only delivery feedback from the authenticated SES notification route matching the original marketing broadcast account, SNS topic, attempt and recipient can start enrollment. A provider acceptance alone does not qualify. An event must occur strictly after both approval and configured activation and fall in the current UTC window. Missing times, uncertain ties, unproven historical consent and expired events stay out. Missing permission, unsubscribes and complaints block enrollment. A segment that references historical channel activity is held because deletion of another identity can erase the evidence needed to reconstruct that activity.

The first effective instant anchors consecutive half-open UTC windows. Changes to the length and ordinary increases take effect at the next boundary. A lower limit or an explicitly reviewed immediate increase applies at approval. Replaying a delivery, including under a second notification ID, cannot allocate another place. A person can enter only once per version per period and cannot have overlapping open entries. Limits, the decision and the first due time share the receipt transaction. The scheduled version check advances windows and stops obsolete and expired work once per minute. There is no automatic catch-up.

## Recovery and checks

Keep dispatch paused throughout [snapshot recovery](UPGRADE_DRILL.md#pause-scheduled-broadcasts-during-recovery). Preserve the primary database with the four sequence tables and the corresponding receipt, identity, permission and suppression records. A receipt processed while dispatch is paused can update its original delivery but cannot admit a member. A missing decision, changed version, changed consumed count or missing event needs reconciliation from an independent source. Never clear the counters to resume.

Run the following in an isolated test environment with compiled assets.

```sh
bin/rails test test/sequence_test.rb test/marketing_delivery_test.rb test/engagement_test.rb
bin/test-browser-s0 --sequence
bin/test-browser-s0 --sequence-zh
```

The Rails checks include three concurrent arrivals for two places, duplicate approvals, event replay, invalid signatures, workspace separation, term and period boundaries, explicit expansion, changes in permission and identity, revocation and pause. The two loopback Chromium checks verify both steps, the first visible line at 360 × 640, keyboard toggles, larger type, revision links and no new attempts or engagement events. Provider submission, unknown-result reconciliation, additional trigger sources and live deliverability remain unverified.
