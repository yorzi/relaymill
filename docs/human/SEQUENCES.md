# Review email sequences

Approval now authorizes scheduled email through the configured marketing sender for each step. An approval from the earlier enrollment-only preview cannot send. The new approval binds dispatch to the reviewed version and applies only to new qualifying events. Use synthetic contacts, local SMTP and intercepted SES requests for this drill. Do not enable a production channel to reproduce it.

## Submit and review

1. In the active workspace, configure the SES marketing profile and signed receipt settings. Open **Email sequences → New sequence** as an administrator or editor. Choose the broadcast sender and topic that can supply delivery events. Optional segment rules narrow the eligible contacts. Set a UTC start and either a UTC end or **Until revoked or replaced**.
2. Specify the period length and a positive person limit. In each step choose a marketing sender, the required email permission topic, subject, format and copy. Delays and optional exclusive deadlines are measured in minutes from the original verified delivery. Enter steps in chronological order. Use **Add a step** to extend the plan. Check **Remove this step** to drop a row when updating. Submitting a revision stops outstanding work on the previous version.
3. A member with approval authority reviews the version link. Check the workspace, sender, original broadcast topic, segment, per-step permission topics, body, timing, current consumption and proposed limit. The preview renders plain text with synthetic contact values before the unsubscribe footer. Open the source to inspect variables and renderer version. The approval button follows every step. Older links retain their submitted source and cannot approve a newer version.
4. Review the history by contact number and source delivery number. Pause or exit an enrollment as an administrator or editor. Resume rechecks the original approval, identity, permission, segment and deadline. An approver can revoke the sequence. Stopping an enrollment never returns a place. A new approval never adopts earlier work.

## Event and period rules

Only delivery feedback from the authenticated SES notification route matching the original marketing broadcast account, SNS topic, attempt and recipient can start enrollment. A provider acceptance alone does not qualify. An event must occur strictly after both approval and configured activation and fall in the current UTC window. Missing times, uncertain ties, unproven historical consent and expired events stay out. Missing permission, unsubscribes and complaints block enrollment. A segment that references historical channel activity is held because deletion of another identity can erase the evidence needed to reconstruct that activity.

The first effective instant anchors consecutive half-open UTC windows. Changes to the length and ordinary increases take effect at the next boundary. A lower limit or an explicitly reviewed immediate increase applies at approval. Replaying a delivery, including under a second notification ID, cannot allocate another place. A person can enter only once per version per period and cannot have overlapping open entries. Limits, the decision and the first due time share the receipt transaction. The scheduled version check advances windows and stops obsolete and expired work once per minute. There is no automatic catch-up.

## Review step outcomes

The worker scans due enrollments every minute. Each step has one delivery bound to its workspace, approved version, enrollment, recipient identity, address version and sender. The worker checks the source delivery, consent, suppression, identity, timing and previous acceptance before starting. It commits an uncertain attempt before calling the provider outside the transaction. It never reclaims a committed uncertain attempt. A transaction that rolled back before the call leaves the original step due.

Expand a delivery in **Enrollment history** to review its attempts and receipts. Open and click tracking is disabled for sequence steps. Sequence messages include the postal address and direct topic unsubscribe link. Their receipts cannot trigger another sequence.

| Result | Interpretation and next action |
|---|---|
| Acceptance unconfirmed | Keep the original evidence. The next step waits. Resume, queue replay and repeated notifications cannot repeat the first step. Independent enrollments continue. |
| Accepted by provider | A matching provider response or verified SES Send event is sufficient for one adjacent step. SMTP acceptance has no delivery receipt. Check the original planned time. |
| Delivered | The original step has delivery evidence. A late event cannot move the cursor backwards, reactivate a stopped enrollment or override a complaint. |
| Failed | Only a confirmed non-acceptance qualifies for a retry. A member with approval authority and the administrator or editor role can check the confirmation and select **Retry this step once**. This authorizes a new attempt on the same delivery, linked to the previous attempt and user. A stale form cannot retry a later attempt. |
| Paused or stopped | Check the enrollment and approval. A manual pause keeps the time and evidence. Deadlines still apply. Replacement, expiration, withdrawal, suppression and exit cannot be reversed by resuming. |

A verified acceptance received late can advance the original step once if it and the next step are still eligible and unexpired. The next due time is measured from the original event. It is never restarted from the response time. The worker checks again before making that call.

An explicit retry requires a supported SES rejection or an SMTP 450, 451 or 452 refusal. The internal `Ses::ReconcileRejection` adapter can match a retained typed SES SendEmail refusal against the sender, destination, attempt reference, configuration set, region and account. It records a receipt while preserving the inconclusive response. No operator or HTTP action can manufacture this evidence. There is no live provider lookup or guarantee of later evidence after a timeout. Unresolved attempts can remain on hold indefinitely.

## Check a step after its attempt is saved

[Change the reader's permission or the retry operator's role](SES_QUALIFICATION.md#check-permission-after-the-attempt-commits) between saving the attempt and calling the sender. A late withdrawal stops the enrollment. Loss of retry authority leaves the step in place. In both cases the attempt stays unknown and a repeated scan makes no second request. Keep the original attempt history for reconciliation.

## Stop a recurring scan during a hold

Use disposable test databases and the locked test dependencies. Run `bin/rails test test/recurring_hold_test.rb`. The fixture intercepts all sender requests and changes the hold in the running test process. In an installation, apply the intended settings to every worker. A hold cannot recall a request that already left the process.

1. Make 51 sequence steps due. At the first intercepted request, pause dispatch and return HTTP 503. Two scans together should fetch only the first page and leave one unknown outcome. Withdraw the last reader while paused. After two more scans without the pause, expect 49 acceptances, the original unknown attempt and no step delivery for the withdrawn reader.
2. Begin restore review during a two-hour advance of a one-hour period. The period and its open enrollment should keep their previous values. When review ends, the next scan should advance over both periods and stop the expired step without creating a delivery.
3. Pause during the audience check of the first of two scheduled broadcasts. Leave both pending and stop before loading the next broadcast. After resuming, two scans should produce one claim per broadcast.
4. Have the first of two synthetic order adapters start review. The second should first run on a new scan after review ends.

WORK-20261219-23 · FR-04-AC-03, FR-07-AC-02 and NFR-05 partial · IMPLEMENTATION_BUG. Previously the sequence scan read a second page, the period change committed under review, and the other scans loaded another broadcast or called the next adapter. The worker now stops those scans and rolls back an interrupted refresh. On Cloud Linux amd64, Ruby 4.0.10, all four cases passed 83 assertions. The full suite passed 470 tests and 10,087 assertions with no skips. Five independent message checks passed. This exercise does not measure sustained load or verify a live sender.

## Recovery and checks

Keep dispatch paused throughout [snapshot recovery](UPGRADE_DRILL.md#pause-scheduled-broadcasts-during-recovery). Preserve the primary database with the four sequence tables and the corresponding receipt, identity, permission and suppression records. A receipt processed while dispatch is paused can update its original delivery but cannot admit a member. A missing decision, changed version, changed consumed count or missing event needs reconciliation from an independent source. Never clear the counters to resume.

Run the following in an isolated test environment with compiled assets.

```sh
bin/rails test test/sequence_test.rb test/sequence_dispatch_test.rb test/marketing_delivery_test.rb test/engagement_test.rb
bin/test-browser-s0 --sequence
bin/test-browser-s0 --sequence-zh
bin/test-browser-s0 --steps
bin/test-browser-s0 --steps-zh
```

The Rails checks include three concurrent arrivals for two places, duplicate approvals, event replay, invalid signatures, workspace separation, term and period boundaries, explicit expansion, changes in permission and identity, revocation and pause. The approval browser checks verify both steps, the first visible line at 360 × 640, keyboard toggles, larger type, revision links and zero new attempts. The two outcome checks show one held member and one refusal. Confirm the retry and verify two linked attempts, provider acceptance, a scheduled second step and no repeated submission after refresh.

In the A/B/C drill, A and B share an approval. C has A’s contact but a different approved sequence and permission. A times out. With no matching evidence, the second-step call counts are 0, 1, 1. After revocation or expiry they are 0, 0, 1. A topic-only withdrawal leaves 0, 1, 1. Matching acceptance and repeated workers give 1, 1, 1 at the original due time. Confirmed refusal plus one authorized retry yields two first-step calls and one second-step call for A. Provider outcomes are synthetic or loopback observations. Live feedback, DKIM coverage and inbox delivery remain unverified.
