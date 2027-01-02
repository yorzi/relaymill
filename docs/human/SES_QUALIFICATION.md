# Qualify one-click unsubscribe and SES receipts

Keep marketing disabled until the [operator requirements](../../RE_ENTRY.md#verify-marketing-delivery-without-sending-real-mail) are met. The local rehearsal needs synthetic recipients only.

```sh
bin/rails test test/marketing_delivery_test.rb test/one_click_headers_test.rb test/topic_unsubscribe_test.rb
bundle exec bin/test-browser-s0 --marketing
```

The request tests feed the actual unsubscribe fields from an intercepted SES request into the offline checker with a synthetic signature header. They separately exercise a topic opt-out, signed synthetic notifications, a timeout and an early delivery confirmation. The browser requires precompiled assets. Neither run uses a real provider.

## Check a synthetic SES mailbox

Use a disposable Core test database and precompiled test assets. Prepare the [offline verifier dependencies](#verify-a-complete-sample-against-a-trusted-public-key) first. The regular Rails test reconstructs a multipart message in memory from the intercepted SES request. Enable the optional receiver check to sign this reconstruction with a synthetic key and verify the body and one-click headers. The SMTP cases use bytes captured from the loopback relay.

```sh
node --test tools/verify-message/test.mjs
RELAYMILL_TEST_SES_DKIM=1 RELAYMILL_TEST_SMTP_DKIM=1 bin/rails test \
  test/marketing_delivery_test.rb test/sequence_dispatch_test.rb \
  -i '/synthetic_SES_mailbox|SMTP_uses_the_approved|SMTP_acceptance_without_a_message|SMTP_test_copies_go/' --seed 48243
```

Check the secondary address, Chinese subject and both decoded UTF-8 parts. Each part must include the personalized content, postal address and the URL from the one-click header. Queue a second broadcast on the same topic before submitting that URL twice. Only the first broadcast should record an opt-out. The next copy must be suppressed before an attempt is created. The other topic stays eligible for its own permission checks.

WORK-20261224-03 · Cloud Linux amd64, Ruby 4.0.10 and Node 24.22.3. Five verifier cases and four receiver tests with 159 assertions passed. With both options enabled, the Rails suite passed 618 tests and 13,521 assertions with no skips. The log check covered 310 synthetic values across 28 categories. This exercise used a local MIME reconstruction. SES serialization, signing and inbox delivery still need an authorized original sample.

## Rehearse SNS certificate rotation

Run `bin/rails test test/marketing_delivery_test.rb -n /SNS_certificate_rotation/` with a disposable test database. The fixture trusts both synthetic regional signing certificates for the whole test. Only the certificates configured for the saved account change.

1. Start with the original certificate. After the single intercepted send times out, match a signed acceptance to its existing attempt.
2. Configure both certificates. Process a delivery twice under the same notification ID, once from each signer. Expect one delivery receipt.
3. Remove the original certificate. Expect its late complaint to return 403 with no receipt or suppression. Submit the same complaint ID with the replacement certificate. Expect 204 and one address suppression. A later delivery must leave the complaint in effect. Run the job again and check for exactly one attempt, one intercepted send overall and no certificate fetch.

WORK-20261224-02 · Cloud Linux amd64, Ruby 4.0.10, seed 48241. The rotation case passed 22 assertions. The marketing delivery, sequence dispatch and SES preflight files passed 164 tests and 2,962 assertions. The Rails suite passed 617 tests and 13,490 assertions with no skips. This checks the receipt path with in-memory configuration changes. Live trust material, rollout across processes and actual SNS delivery still need independent checks.

## Review the local marketing settings

After saving a channel, an instance operator who administers that workspace can open **Email channel** and read **Marketing email checks**. Other workspace administrators retain their existing channel controls without this operator panel. A setup email is independent of the marketing profile.

The panel uses the approval checks for the workspace and saved sender revision, postal address, DKIM attestation, unsubscribe origin, SES configuration set and regional SNS topic. It also warns when there is no signing certificate material for receipts. This additional warning has no effect on approval rules. Presence alone cannot prove that a certificate is valid or that a message is signed. Check dispatch pause, receipt processing, the selected signing certificates and an independent original message before any authorized trial. Opening the panel makes no provider request and never displays operator configuration values.

Run `bin/rails test test/marketing_delivery_test.rb test/ses_channel_test.rb` and `bin/test-browser-s0 --ses-channel` with rebuilt assets. Verify disabled settings, a changed channel, each missing attestation and the separately intercepted account and test actions.

## Check what the account status button reads

Opening **Email channel** reads local settings only. **Check SES account status** uses the saved sender settings to request GetAccount from Amazon SES. It sends no email. The button remains available during a dispatch pause or restore review, when both the full preflight and test email are unavailable. For an offline review, leave the button alone. Only run it with permission to contact the account.

On 2026-12-18 the Cloud run of `bin/rails test test/ses_channel_test.rb test/smtp_channel_test.rb test/ses_preflight_test.rb test/ses_setup_test_email_test.rb test/marketing_delivery_test.rb` passed 107 cases and 1,566 assertions. With each hold set separately the page made no request. Each button action made one intercepted account read and added no delivery, attempt or job. With rebuilt assets, `bundle exec bin/test-browser-s0 --ses-channel` and `--ses-channel-zh` checked the saved sender and the button description at 360 px in both languages. No live account was used.

## Run a read-only SES preflight

With permission to read the intended AWS account, save the sender and region and choose **Run read-only SES checks** in **Email channel**. Only an instance operator who also administers the selected workspace sees this action. Opening the page does not contact SES. A dispatch pause prevents the preflight. Do not resume dispatch just to run it. An outdated channel form or a rotation during the check discards the report. Review the current sender before trying again.

1. [GetAccount](https://docs.aws.amazon.com/ses/latest/APIReference-V2/API_GetAccount.html) checks sending and sandbox status. [SendQuota](https://docs.aws.amazon.com/ses/latest/APIReference-V2/API_SendQuota.html) gives a regional snapshot. RelayMill rounds remaining capacity down to whole recipients. A positive number neither reserves capacity nor overrides restrictions.
2. [GetEmailIdentity](https://docs.aws.amazon.com/ses/latest/APIReference-V2/API_GetEmailIdentity.html) checks the exact domain after the saved From address's @ sign, DKIM signing status and [custom MAIL FROM](https://docs.aws.amazon.com/ses/latest/APIReference-V2/API_MailFromAttributes.html) subdomain and fallback behavior. No parent domain or individual address is substituted. Compare the specific subdomain and DNS records with your plan separately.
3. An operator can stage the encrypted SES profile with `enabled: false`. Its workspace, sender, region and channel revision must match, with a valid set name and a topic ARN for that region. Otherwise the two route checks are skipped. [GetConfigurationSet](https://docs.aws.amazon.com/ses/latest/APIReference-V2/API_GetConfigurationSet.html) checks the set's sending flag. [GetConfigurationSetEventDestinations](https://docs.aws.amazon.com/ses/latest/APIReference-V2/API_GetConfigurationSetEventDestinations.html) checks whether enabled destinations on the configured SNS topic together cover send, delivery, bounce and complaint events. Verify subscriptions, certificate trust and actual receipt handling separately.

Each lookup uses the saved regional client once, with a two-second connect timeout and a three-second read timeout. If one fails, review the remaining results independently. No report is stored. The checks cannot validate DNS or signed message headers, approve a broadcast, send a message or establish inbox placement.

Repeat the [offline tests](../../RE_ENTRY.md#inspect-a-saved-ses-sender) with synthetic credentials. Expect only intercepted reads during preflight, no job or delivery, separate findings for access failures, and a cleared report after leaving the page. The browser scenario then tests the existing message action with a simulated timeout.

### Stop a preflight between SES reads

A preflight can make up to four separate requests. Before each one and before showing the results, RelayMill checks the saved channel revision and both the operator pause and restore review. If a hold starts, the operator sees the pause message. If the sender changes, the page returns a conflict. Review the current settings before running a new check. A request already in flight can finish. The next check discards all findings and stops further reads if the hold or change is visible to this process.

The same checks apply to the saved identity preview. The separate **Check SES account status** action can still make its single request during a hold. A provider error on its own still allows the remaining preflight checks.

Run on a disposable test database with the test assets prepared. All SES requests in these tests are intercepted.

```sh
bin/rails test test/ses_preflight_test.rb --seed 48241
bin/rails test test/ses_channel_test.rb test/ses_setup_test_email_test.rb test/smtp_channel_test.rb test/ses_preflight_test.rb test/marketing_delivery_test.rb test/diagnostic_sender_test.rb --seed 48241
bin/rails test --seed 48241
```

WORK-20261224-01 · Cloud Linux amd64, Ruby 4.0.10. The first five regression cases failed before the fix. When the first read triggered a hold or rotation, all four requests still ran. The updated tests interrupt each read under both holds, rotate or remove a sender, reject a stale account before any request and discard an identity lookup error during review. The focused run passed 23 tests and 290 assertions. The channel run passed 157 tests and 2,514 assertions. The Rails suite passed 616 tests and 13,468 assertions, with no skips. These tests used synthetic messages and local fixtures. They provide no evidence of live SES configuration or delivery.

### Identify missing SNS events

In **Email channel**, open the preflight results and check **SNS events** alongside **Configuration set**. SES can report a complete set of event routes even when sending is disabled. Keep the saved sender and revision fixed during the check.

- Coverage combines enabled destinations on the configured topic. A route for another topic or a disabled route contributes nothing. If only `SEND` and `DELIVERY` are covered, the report names bounce (`BOUNCE`) and complaint (`COMPLAINT`) in the selected language. Check those event types on the intended topic.
- An empty list leaves all four events uncovered. An omitted destination list, a matching route with no enabled flag, or a matching enabled route without an event list leaves the result unavailable. Check the read result before changing routing.
- An unmatched local profile skips the configuration set and event reads. A stale sender invalidates the report. Coverage alone cannot confirm that the application receives or processes signed feedback.

To reproduce with intercepted SES responses, use isolated test storage and rebuilt test assets. Run the two browser checks separately.

```sh
bin/rails test test/ses_channel_test.rb test/ses_preflight_test.rb test/ses_setup_test_email_test.rb test/marketing_delivery_test.rb
bundle exec bin/test-browser-s0 --ses-channel
bundle exec bin/test-browser-s0 --ses-channel-zh
```

For the full suite with `RELAYMILL_TEST_SMTP_DKIM=1`, install the [offline receiver dependencies](SMTP_QUALIFICATION.md) in the test checkout as well. The first full run lacked that separate install. After installing the locked dependencies, all five receiver tests passed.

On 2026-12-19, Cloud Linux amd64 passed 107 focused tests with 1,572 assertions and the full suite with 437 tests and 9,276 assertions. Chromium 159 checked both languages at 360 pixels. The first preflight skipped the unmatched profile. With a disabled synthetic profile bound to the saved revision, the second showed exactly the two missing events. No topic identifier, configuration set name or unrecognized event was displayed. The preflight made no delivery attempt. No live provider, DNS change or email delivery was involved.

## Compare the expected Easy DKIM records

An operator interface can separately request `public_identity(account:, revision:)` from the registered SES adapter. This reads only [GetEmailIdentity](https://docs.aws.amazon.com/ses/latest/APIReference-V2/API_GetEmailIdentity.html) for the saved domain. The result contains the sender domain, region, custom MAIL FROM child domain and three selector-to-target pairs. The targets use the [hosted zone returned for this identity](https://docs.aws.amazon.com/ses/latest/dg/creating-identities.html), including a regional suffix when present. Records may be expected before verification succeeds.

The adapter requires three distinct Easy DKIM tokens, the SES signing zone and a dedicated envelope subdomain. A missing or unsupported configuration produces no partial record set. The method does not query public DNS or expose policies, keys or the SDK client. Use the same operator and workspace checks as for preflight. Any interface that compares DNS must identify the resolver and obtain authorization for those queries separately.

Run `bin/rails test test/ses_preflight_test.rb`. Check pending identities, missing and repeated selectors, mismatched envelopes, timeouts and rotation with intercepted requests only.

## Review a broadcast after a layout change

When the submitted studio letter uses an earlier template revision, the review shows the submitted source and explains that the layout has changed. Open the draft to check the new preview. Verify the original deliveries before requesting fresh approval. Do not resend an unconfirmed message.

The stored approval can still read **Approved** until the next eligibility check. Viewing the report does not supersede it. The old revision offers no scheduling or retry control. A reviewer with revocation rights can still revoke it. A scheduled report keeps its original attempts and rejection evidence when refreshed.

Keep dispatch paused during a rollback. When the original approval is still active, restoring the earlier layout can make saved work eligible again. Review outstanding deliveries before switching versions. Have an authorized reviewer revoke the approval if the work should stop. A revocation cannot recall a message that already reached the sender.

From prepared, disposable test storage, run `bin/rails test test/marketing_delivery_test.rb -i /earlier_layout/`. Exercise the pending and approved screens, then check the full and refreshed reports in both languages after a temporary refusal on loopback SMTP. Verify the unchanged-layout scheduling and retry controls as positive controls. Simulate the earlier revision again without dispatching. The saved schedule should still match before revocation. A plain text approval should match across both layout revisions. With the browser dependencies prepared, run `bundle exec bin/test-browser-s0 --marketing` and `bundle exec bin/test-browser-s0 --retry-delivery` for the ordinary paths.

## Check the studio letter at narrow widths

**Upgrade check.** The template revision changes when the compiled layout changes. Before upgrading, review queued studio letters and active sequences. A claim approved with the previous layout cannot send the revised HTML. Review the new rendering and obtain fresh approval for affected work. Check enrollment and delivery history before scheduling again. Do not replay uncertain attempts.

Use a private, disposable test directory with the [test dependencies](../../RE_ENTRY.md), prepared Rails test stores and Playwright Chromium. Run these checks from the repository root. The layout check needs no sender. The two approval checks use synthetic records and block external requests.

```sh
RAILS_ENV=test node test/studio-letter-layout.mjs
RAILS_ENV=test bundle exec bin/rails test test/marketing_delivery_test.rb test/sequence_dispatch_test.rb -i '/previous_layout|layout_change/'
```

The browser renders an actual marketing message with synthetic contact data, a long code line, a long linked label and a long address. It verifies the code text, the address and the unsubscribe target against the one-click header. Check both the complete message and the variant with style sheets removed at 320, 390, 600 and 1024 CSS pixels. No element under test should widen the document. The approval checks must supersede the old broadcast and sequence with no submission.

On Cloud Linux amd64 on 2026-12-19 the previous layout failed at 320 pixels. Separate probes measured 1,254 pixels for code and 1,447 for an unbroken address. After rebuilding twice with the locked MJML compiler, each probe fit 320 pixels. Both browser modes passed without a request. The sample subject, plain text and unsubscribe headers matched the prior rendering byte for byte. This covers Chromium only. Actual inboxes, remote delivery and provider acceptance remain unverified.

### Read the letter after SMTP transport

Use prepared, disposable Rails test storage, Python 3.12 with its standard library, Node and the locked Playwright Chromium. The synthetic SMTP server listens on loopback only. Run both paths from the root of the test checkout.

```sh
RAILS_ENV=test node test/studio-letter-layout.mjs
RAILS_ENV=test RELAYMILL_TEST_SMTP_LAYOUT=1 bin/rails test test/marketing_delivery_test.rb -n /bilingual_studio_letter/
```

The second check submits a reviewed letter once to a local SMTP fixture using STARTTLS. Python reads the received MIME bytes from a pipe. Check that the long personalized subject decodes intact, the second address is the only recipient and each UTF-8 part has exactly one copy of the one-click target. Removing the one-click declaration must fail the receiver check without printing the message or its links.

Both paths check a full document, inline styles alone and a reading pane in a 1440 px viewport. At widths 320, 390, 600 and 1024 px, check that code and the postal address fit and that the unsubscribe link stays inside the reading area. From the notes link, Tab must reach **Unsubscribe**. In the received copy also check both query parameters on the notes link. Keep Chromium offline throughout.

WORK-20261224-17 · Cloud Linux amd64. Both paths passed all three modes with no browser requests. The unmodified SMTP run also passed with the optional receiver disabled. The 187 delivery, sequence and channel tests passed 3,306 assertions with seed 16335 and the optional SMTP layout and local signature checks enabled. These checks cover synthetic mail in Chromium. Actual inboxes and external delivery still need verification.

## Review a recorded attempt after an interruption

Open **Recipient results** on a marketing approval and select **Show only unconfirmed**. The application records an attempt before contacting the sender. [A hold at that boundary](#hold-a-message-while-recording-the-attempt) can leave an attempt without a request ever reaching the provider. Keep the attempt for reconciliation. Resuming dispatch will not retry it.

For a handoff, record the workspace, request number and attempt number. A late receipt can move one recipient out of the list while other people remain unconfirmed.

1. Open the linked attempt number in **Recipient results**. If the row has left the list or a colleague gave you the number, open the original request, choose **Find by attempt number** and enter the digits after the `#`. Both paths open the same history without the current filter or page position.
2. Check the highlighted number against your notes. Read the local response and later notifications together. A later retry appears under its own number. The totals still include everyone on the request.
3. Use **Refresh report** to follow the same attempt or **All results** to leave the read-only lookup. If there is no match, check the request number and, on a restored copy, the [source checkpoint](../../RE_ENTRY.md#read-a-restored-report-against-the-source). Never resend based on a missing or uncertain result.

Use prepared test assets and disposable databases. Run `bin/rails test test/marketing_delivery_test.rb -n /unconfirmed_reports_distinguish/`. Check the English and Chinese status messages and the filtered explanation, then refresh the report. There should be one unchanged attempt, no retry form and no provider call. The filter should not describe a recorded attempt as proof of submission.

On Cloud Linux amd64 on 2026-12-19 the previous report lacked this guidance. The regression passed 36 assertions after the text change. The marketing, sequence dispatch, order sequence and broadcast approval tests passed 133 tests and 2,164 assertions. The full suite passed 444 tests and 9,373 assertions. Chromium also passed `bin/test-browser-s0 --marketing` and `--retry-delivery` on disposable loopback instances. This text change is newer than the [offline attempt check](LOCAL_PREVIEW.md#reopen-an-uncertain-attempt-without-replaying-it).

## Separate unconfirmed submissions from missing delivery feedback

On a scheduled marketing approval, open **Recipient results**. **Show only unconfirmed** lists attempts for which acceptance is unknown. **Show only accepted without feedback** lists messages already accepted by SES without a recorded delivery, hard bounce or complaint. A Send notification can establish acceptance. A later delivery, bounce or complaint moves the row out of this second filter. A late Send notification cannot undo a stronger result. Counts above the list always cover the whole approval. Neither filter sends or retries a message. Missing feedback alone is not evidence of failure.

Rebuild the host assets as described in [the browser setup](../../RE_ENTRY.md) after switching revisions. Run `bin/rails test test/marketing_delivery_test.rb` and `bin/test-browser-s0 --marketing` with the local browser. Check the 360 px layout, the suppression and the single accepted row, open the filtered view and return to the full results. The test intercepts submissions. A server's acceptance of a message does not establish inbox placement.

## Find every recipient accepted at least once

Open the acceptance count in the broadcast summary or choose **Show recipients accepted at least once** under **Recipient results**. For SMTP, a positive response can count even without a message ID. For SES, a later complaint or delivery receipt changes the current result while the recipient stays on this list. A retry does not add a second row. Check the current result and the attempt history before drawing conclusions. Acceptance alone does not confirm delivery.

Use **Show only accepted without feedback** for the narrower SES list. Refresh or return to the first filtered page to keep the same selection. If the link leads to another workspace, sign in and confirm the workspace before viewing recipients.

On an isolated test instance run `bin/rails test test/marketing_delivery_test.rb test/workspace_switch_test.rb`. Check a page of 25 followed by one more accepted recipient, one unconfirmed submission excluded, and a sign-in followed by a workspace switch. With compiled test assets run `bin/test-browser-s0 --first-broadcast`, `--retry-delivery` and `--marketing` separately. Check both languages, the current receipt and opt-out, and one intercepted submission throughout the first broadcast flow.

## Find recipients by SES receipt

Open the broadcast summary or **Recipient results** on the associated approval. Choose recipients with a delivery receipt, a hard bounce or a complaint. The heading for each recipient shows the current status. The attempt history shows when each event was first recorded. A contact whose mail server accepted the message and who later complained appears in both filtered lists. Never add the counts together to estimate audience size. Repeated events for one delivery do not create extra rows. The SMTP report has no SES receipt filters.

Run `bin/rails test test/marketing_delivery_test.rb` against isolated test storage. Check overlapping events, a complaint on a retry, viewer access and a second page after 25 distinct deliveries. Run `bundle exec bin/test-browser-s0 --first-broadcast` with the compiled assets. The browser completes the invited review flow, then refreshes the delivery filter and switches to unsubscribes at 360 px. Check that the same recipient appears once in each view and the submission count stays at one. The local test intercepts SES.

## Check ambiguous SES responses

The [SES SendEmail response](https://docs.aws.amazon.com/ses/latest/APIReference-V2/API_SendEmail.html) identifies an accepted submission with HTTP 200 and a string `MessageId`. RelayMill checks the original JSON before the SDK converts values. It requires 1–256 visible ASCII bytes without spaces for both the response ID and the [SES notification ID in mail.messageId](https://docs.aws.amazon.com/ses/latest/dg/event-publishing-retrieving-sns-contents.html). This is a local matching rule. Acceptance does not establish delivery.

If a submission returns unreadable JSON, an unusable ID or an ID already assigned to another attempt on that topic, inspect **Show only unconfirmed**. Keep the original assignment. A separately authenticated notification matching the attempt, recipient and a free ID can reconcile the result. Never resend solely because confirmation is missing. A refusal type paired with an unexpected HTTP status cannot authorize a retry. Check any historical suspect IDs independently because this change does not rewrite prior records.

With disposable test storage and compiled assets, run the following checks. All provider calls are intercepted.

```sh
bin/rails test test/ses_setup_test_email_test.rb test/ses_preflight_test.rb test/marketing_delivery_test.rb test/sequence_dispatch_test.rb
for flow in --ses-channel --first-broadcast --marketing --retry-delivery; do
  bundle exec bin/test-browser-s0 "$flow" || exit 1
done
```

Check that a malformed account or identity field prevents a positive finding for that read while independent checks continue. In each three-recipient example the last submission succeeds, the batch makes exactly three requests and a later valid signed event can resolve one held attempt without another request. The browser flows cover the existing operator controls. Keep live account verification and delivery testing separate.

## Check permission after the attempt commits

A worker saves an unknown attempt before contacting the sender. A reader can unsubscribe as soon as that transaction releases its lock. The worker now reads the committed state again before handing off the prepared message. It checks the current attempt, sender, permission and approval, including the operator's rights on a manual retry. The sender runs outside the transaction. A withdrawal after that check cannot recall a request already in transit.

**If an attempt stays unknown, keep it on hold.** An unknown result alone cannot tell you whether the sender received a request. Check for matching evidence before acting. Restarting the worker must never repeat that attempt. A changed address or another eligible contact cannot replace the original recipient.

Run in disposable test storage with synthetic readers and intercepted requests. The commit callback changes the saved state before the worker can call the adapter.

```sh
REPORT_DISPATCH_QUERIES=1 bin/rails test test/marketing_delivery_test.rb test/sequence_dispatch_test.rb --seed 49258 -i '/between_commit_and_transport|second_submission_batch|sharing_a_backlog|pause_during_submission/'
```

| Change after commit | Expected result |
|---|---|
| Unsubscribe the broadcast reader, change the sender or withdraw tracking consent for a rendered message | Keep the attempt unknown. Make no request. |
| Edit a personalized field | Hold only that reader. Submit the second reader once. |
| Revoke approval on a broadcast retry | The first refusal stays linked. Do not call the adapter again. |
| Unsubscribe during a sequence step | Stop the enrollment and keep one unknown attempt. |
| Remove the sequence retry operator's rights | Keep the retry linked to the refusal. Do not submit or advance the step. |

WORK-20261225-02 · Linux amd64, Ruby 4.0.10. Before the fix, intercepted requests reached the stub after broadcast and sequence withdrawals and after revocation on a retry. The seven changes above and three batch controls passed together (10 tests, 134 assertions). The [53-reader case](#check-withdrawals-between-submission-batches) counted 1,666 SELECTs including 51 direct permission reads and 51 targeted permission joins at handoff. The latter are counted separately. The full suite passed 649 tests with 14,238 assertions and no skips. These checks exercise local decisions only.

## Check withdrawals between submission batches

Use disposable test storage with the locked dependencies and precompiled assets. The SDK requests are intercepted. The first command counts uncached SELECTs during two submission scans, excluding fixture setup, scheduling and the due scan.

```sh
REPORT_DISPATCH_QUERIES=1 bin/rails test test/marketing_delivery_test.rb -i '/second_submission_batch|editing_another/' --seed 11182
bin/rails test test/broadcast_approval_test.rb
```

With 53 synthetic readers, the first 50 submissions trigger a withdrawal for reader 51 and removal of their name. Reader 52 remains eligible. Revocation at that point stops reader 53. Repeating the job leaves 51 distinct attempts. A separate test changes a different eligible reader's name before the first claim and requires the whole approval to be superseded. The approval suite checks personalized inputs across the 500-row read boundary.

On Linux amd64 with Ruby 4.0.10 and Rails 8.1.4.1, running the same marketing test file on Core `062eca6` counted 31,097 SELECTs, including 5,508 permission reads. With the change, the same seed counted 1,103 and 51 respectively. Counts can vary with schema caches and test order. These counts describe that earlier version.

## Check the first persisted broadcast attempt

Use disposable test storage and compiled assets. Run the following with provider requests intercepted.

```sh
bin/rails test test/marketing_delivery_test.rb test/broadcast_approval_test.rb test/mcp_broadcast_test.rb test/broadcast_approval_access_test.rb test/broadcast_recipient_test.rb --seed 61249
```

Before the first recorded attempt, changing another eligible reader's personalized inputs or adding a segment member invalidates the approval. A due scan can create local rows without making an attempt. Rolling back the first attempt keeps this full check in force.

After the first recorded attempt, even one awaiting confirmation, each claim checks the original sender, message, segment rule, schedule and approval. A new segment match cannot join the approved list. Open **Check frozen recipients** and **Recipient results** to see who left the segment or whose personalized content changed. Those readers are skipped. A withdrawal, address change or suppression still blocks submission. Rechecking eligibility does not reopen a skipped delivery.

In the three-reader fixture, the first attempt can be accepted or remain unknown. A new fourth reader gets no delivery. When the second reader leaves, changes a field used in the message or withdraws, the third can still proceed. A changed segment rule or revocation blocks further submissions. A refused attempt keeps its result if a personal edit blocks manual retry. Never replay an unknown outcome.

This check covers synthetic behavior and the bilingual explanations. It does not establish throughput or provider acceptance.

### Retry after a segment member is replaced

Use the disposable setup above. Run `bin/rails test test/marketing_delivery_test.rb -n /segment_replacement_after_rejection/ --seed 49554` with provider requests intercepted. Start with three approved readers. Record a confirmed refusal for the first reader. Replace one segment member, leaving the preview count at three.

1. If the first reader left, retrying that attempt must return no new attempt. Keep the refusal and let the other two proceed once each.
2. If the second reader left, the first reader can receive one explicit retry. Verify the operator and the original attempt ID on the retry. Submitting the old request again must do nothing. Skip the second reader and submit the third once.

Run the submission job twice. In each case expect three intercepted calls including the initial refusal, the original three delivery records and an unchanged approval snapshot. The newcomer must have no delivery.

WORK-20261226-18 · Cloud Linux amd64, Ruby 4.0.10. The two cases passed 41 assertions. With seed 49554 the five files in [the first-attempt check](#check-the-first-persisted-broadcast-attempt) passed 221 tests and 3,782 assertions. The full suite passed 684 tests and 14,780 assertions. Separate Chromium checks with `bin/test-browser-s0 --marketing` and `bin/test-browser-s0 --retry-delivery` passed the suppression and confirmed retry flows. Segment replacement was exercised by the integration tests only.

## Measure broadcast write contention

Run one case per process from the project root with the test assets built. The script creates disposable SQLite files and disables network calls. It claims the first two attempts without calling a sender. Use the same script for both builds and keep the data sets separate.

```sh
for size in 500 2000 5000; do
  for shape in fixed personalized letter; do
    bundle exec ruby test/performance/broadcast_review.rb "$size" "$shape" || echo "Check $size $shape"
  done
done
```

Each operation starts three in-process requests as soon as the primary writer acquires its first immediate transaction. A separate reader unsubscribes, a signed fixture records a receipt and an operator signs in. Check the response **and** the write. Each case needs six JSON rows and a successful exit. A request may start too late to compete. Check `*_contended` before attributing any delay to the writer. There are no real provider requests.

### Include the last permission check

In WORK-20261225-03 the two claim rows include the final check after each attempt commits. For each row, `handoff_ms` measures the check itself. `handoff_writer_ms` measures time inside its immediate write transactions, which is also part of `writer_ms`. A zero here means the check did not reserve a writer. The earlier claim still has to write. The historical measurements below used the original claim-only script.

For a broadcast the worker now opens a deferred snapshot. It compares SQLite `PRAGMA data_version` on the same connection before and after the snapshot. If another connection committed during an otherwise successful check, the worker reads current state once more while holding the writer lock. This extra check cannot resubmit a message. An ineligible result stays on hold. Sequence checks still need a writer because they can stop an enrollment.

Run these cases with intercepted requests and disposable storage. They also cover a withdrawal that commits from a second connection while the worker is checking permission. A plain snapshot alone missed that withdrawal in a local control. The revised worker blocked the request. An unrelated commit allowed exactly one request. Without competition the check opened one deferred transaction.

```sh
REPORT_DISPATCH_QUERIES=1 bin/rails test test/marketing_delivery_test.rb test/sequence_dispatch_test.rb --seed 49268 -i '/handoff_snapshot|between_commit_and_transport|second_submission_batch|sharing_a_backlog|pause_during_submission/'
```

The focused run passed 13 tests and 154 assertions. The initial quiet-read check treated SQL keyword case as significant. With a case-insensitive comparison, the full suite passed 652 tests and 14,258 assertions with no skips.

For the timing comparison, run the nine cases above with the updated measurement script on Core `e5d0b79` and on this revision. Each row totals two handoffs, in milliseconds, in one process per version. The check ran on Cloud Linux amd64 with Ruby 4.0.10 and SQLite WAL.

| Readers | Body | Prior writer | Prior elapsed | New writer | New elapsed |
|---|---|---|---|---|---|
| 500 | fixed | 16.306 | 17.728 | 0.000 | 21.801 |
| 500 | personalized | 18.881 | 20.685 | 0.000 | 52.422 |
| 500 | letter | 23.671 | 28.495 | 0.000 | 30.101 |
| 2000 | fixed | 20.779 | 22.360 | 0.000 | 23.289 |
| 2000 | personalized | 31.742 | 33.054 | 0.000 | 36.399 |
| 2000 | letter | 31.304 | 33.552 | 0.000 | 28.083 |
| 5000 | fixed | 22.153 | 23.349 | 0.000 | 27.727 |
| 5000 | personalized | 50.866 | 52.180 | 0.000 | 60.024 |
| 5000 | letter | 61.342 | 63.199 | 0.000 | 58.172 |
| Total | 18 handoffs | 277.044 | 294.602 | 0.000 | 338.018 |

Both runs wrote all 162 expected changes. Each observed 76 requests trying to write while the measured operation held the writer. The new checks did not need an immediate transaction in these 18 samples. The forced overlap test above covers the fallback. No external sender was called.

There is no demonstrated end-to-end speedup. The longest competing unsubscribe, receipt and login requests during the two claim phases took 353, 352 and 347 ms before and 523, 501 and 494 ms after, respectively. The longest primary write window across all phases was 1,178 ms before and 1,042 ms after. The 5,000-reader letter still took about 26 seconds to submit for review. Repeat under sustained load before setting latency expectations.

### Recheck the rendered inputs under the write lock

A submission renders every personalized copy before taking the write lock. Under the lock it checks the editor’s role, sender, draft and audience again. For the second pass over personalized inputs, read only the contact and identity IDs, the referenced name or locale and the address digest if the template uses email. Recompute the inputs for every reader in batches of 500. A changed value must prevent saving an outdated review. A missing identity or blank value still goes through the full check. Only an existing approval can retain an old input when the reader has lost permission. Delivery checks permission separately.

Run the [edits during rendering](#change-a-draft-during-rendering) tests with compiled assets and isolated storage. The column check in `test/broadcast_approval_test.rb` failed on the original full row read. It now checks fresh reviews and existing approvals, including email alone and all fields together. The focused run passed 29 tests and 413 assertions. The full suite passed 662 tests and 14,368 assertions. Chromium exercised scheduling, a later edit, suppression, simulated acceptance, a manual retry at 360 px and revocation.

For a separate count, use the [article fixture](#check-a-longer-personalized-newsletter) with 5,000 readers. In a disposable copy of the runner, after `seed_segment`, build the snapshot and call `Broadcasts::Intent.input_digests` with a rendering block. Inside `@draft.with_lock`, repeat the call uncached with the same snapshot and no block or prior inputs. Compare every digest with the rendered result. Count uncached SELECTs and sum `record_count` by model from `sql.active_record` and `instantiation.active_record` on that thread only during the second call. Stop before timing any requests. All 5,000 digests matched on each version. This second call went from 20 queries and 5,000 instances each of Contact and ChannelIdentity to 10 queries and zero instances of either model.

For timing, use the unmodified [six-phase runner](#measure-broadcast-write-contention) on `f1504aca8d6c5a62531d562474b9db27bc10bd18` and this version. Run each pair twice with a fresh database per process, alternating which version runs first in the second round. Include all four shapes.

```sh
for n in 500 2000 5000; do
  for shape in fixed personalized letter article; do
    bundle exec ruby test/performance/broadcast_review.rb "$n" "$shape" || exit 1
  done
done
```

Values are means in milliseconds. Submit covers the entire submission. Lock is the longest primary write transaction during submission. Claim is the first local attempt including the final permission check.

| Readers | Message | Submit before | Submit after | Lock before | Lock after | Claim before | Claim after |
|---:|---|---:|---:|---:|---:|---:|---:|
| 500 | fixed | 129.253 | 76.111 | 61.764 | 33.481 | 55.087 | 27.706 |
| 500 | personalized | 151.581 | 293.552 | 71.619 | 115.779 | 51.507 | 52.760 |
| 500 | letter | 572.744 | 485.343 | 140.802 | 48.734 | 59.338 | 55.766 |
| 500 | article | 1536.842 | 1439.466 | 161.080 | 134.234 | 69.974 | 68.630 |
| 2000 | fixed | 347.976 | 414.698 | 186.685 | 247.418 | 68.557 | 99.210 |
| 2000 | personalized | 816.208 | 716.727 | 405.928 | 366.106 | 131.993 | 81.070 |
| 2000 | letter | 1943.138 | 1911.757 | 368.216 | 245.062 | 148.668 | 158.555 |
| 2000 | article | 5161.028 | 5473.135 | 317.014 | 265.519 | 176.000 | 160.945 |
| 5000 | fixed | 927.794 | 1105.932 | 460.875 | 578.734 | 65.942 | 70.515 |
| 5000 | personalized | 1674.320 | 1783.057 | 793.165 | 728.703 | 433.315 | 308.594 |
| 5000 | letter | 4343.054 | 3725.718 | 879.731 | 613.874 | 327.035 | 351.916 |
| 5000 | article | 12977.620 | 11881.963 | 1103.027 | 758.988 | 276.701 | 297.777 |

Across 18 personalized submissions per version, the mean of the longest write transactions fell from 471 to 364 ms. For the 5,000-reader article, the two lock windows were 1,311 and 895 ms before, then 906 and 612 ms after. The second article submission took longer overall. The 500-reader personalized plain message also held the lock longer on average. Fixed messages bypass this change and their times also varied.

Each version completed 432 writes across all six phases. Of those, 176 before and 183 after tried to write while the primary writer held the lock. The longest competing request took 1,238 ms before and 1,233 ms after. All 96 local claims passed. This synchronous review can still take several seconds. Two rounds on one machine leave sustained load and actual provider delivery untested.

### Check a longer personalized newsletter

The [article](../../test/performance/studio_article.md) has 2,038 characters including its final newline. It contains English and Chinese text, three links, a quote and a list. It uses the reader’s name twice, email address and language. Keep both files in `test/performance` together. To compare versions, copy just the [runner](../../test/performance/broadcast_review.rb) and article from this commit into asset-ready, disposable checkouts of `89ce62b8611ce32a17d26e77b31980e18f7d314a` and `e970990d5fe7e3d70c7da41a251802323c304daa`. From each root, run each size once per process.

```sh
for n in 500 2000 5000; do
  bundle exec ruby test/performance/broadcast_review.rb "$n" article || exit 1
done
```

Use the [six concurrent phases](#measure-broadcast-write-contention). Require six rows and exit status zero. After timing, the runner checks the first and last readers and positions 500 and 501 where present, counting each position once. It compares the selected fingerprints to the original approval and the messages to separate delivery renders. Reversing the message list or omitting one fingerprint in disposable copies both caused a final `check_article` failure even though the six rows had been printed.

Each row shows one pair in milliseconds. Run 1 used the older host first and run 2 used the newer host first. Submit includes both rendering and the locked check. Lock measures the longest primary write transaction within that submission. Other isolated tests shared the Cloud machine during part of this comparison.

| Readers | Run | Submit before | Submit after | Lock before | Lock after |
|---:|---:|---:|---:|---:|---:|
| 500 | 1 | 8366.216 | 1488.009 | 130.414 | 228.942 |
| 500 | 2 | 7095.282 | 1516.173 | 138.920 | 72.329 |
| 2000 | 1 | 28117.157 | 5753.661 | 478.652 | 520.424 |
| 2000 | 2 | 27734.032 | 5285.020 | 551.778 | 433.975 |
| 5000 | 1 | 73251.970 | 12250.426 | 956.616 | 989.309 |
| 5000 | 2 | 71547.701 | 12765.662 | 920.942 | 957.600 |

For 5,000 readers the mean submission time was 72.40 seconds before and 12.51 seconds after. Across those two submissions, the mean of the longest primary write windows increased from 939 to 973 ms. The time saved was largely outside that lock.

Each build completed 108 competing writes over six runs. Of those, 60 before and 55 after tried to write while the writer held its lock. The longest unsubscribe, receipt and login requests across all phases took 1055, 1035, 1014 ms before and 984, 967, 969 ms after, respectively.

This fixture needs more time than the [short greeting](#measure-personalized-studio-letters-during-review). The request remains synchronous. Timing two runs on this machine cannot set a safe timeout on another host. No worker or provider ran.

### Measure personalized studio letters during review

Use a disposable checkout with test assets built. Run the following checks with the locked dependencies.

```sh
bin/rails test test/broadcast_approval_test.rb test/broadcast_approval_access_test.rb test/mcp_broadcast_test.rb test/marketing_delivery_test.rb -n '/letter|rendering|personalized|invisible_field|control_character_in_a_later_body|later_reader|fixed_subject|input_checks_cover|Chinese_submission|web_submission|draft_during|approval_preview_rejects/' --seed 61251
bundle exec bin/test-browser-s0 --approval
bundle exec bin/test-browser-s0 --marketing
bundle exec bin/test-browser-s0 --retry-delivery
```

For four readers, compare each subject, HTML body and plain-text part with an independent render. Change the last name and repeat. Each review should inline the styles once. Check a heading, a long name, Chinese text, a link label equal to its destination, markup in a name and a contact field in a link destination. A missing field on a later reader must still block review. Changing a draft or a permission during rendering must still be caught at the locked check.

The review uses a fresh document per scan. Only matching text nodes can receive values. The original placeholders are restored after each reader. If the document does not round-trip, if no text slot survives or if a placeholder appears outside the allowed text, review renders the letter independently. An input with a control character also gets an independent render. Each subject and both message parts are still produced for every personalized reader. Single-reader previews, delivery and the approved template revision are unchanged.

The four-reader test first measured four style passes. With the change, all 30 focused tests passed with 428 assertions. The full suite passed 661 tests and 14,349 assertions. Chromium verified a saved schedule, invalidation on editing, competing workers, suppression, simulated acceptance, an authorized retry and revocation. No provider was contacted.

For the timing comparison, run the [six concurrent phases](#measure-broadcast-write-contention) without `--page` on `89ce62b8611ce32a17d26e77b31980e18f7d314a` and this version. Run each pair twice, reversing the order. Use separate databases for each process. Values are means in milliseconds. Submit includes rendering and the final locked check. Lock measures the longest primary write transaction during submission. Claim includes the final permission read for the first local attempt.

| Readers | Message | Submit before | Submit after | Lock before | Lock after | Claim before | Claim after |
|---:|---|---:|---:|---:|---:|---:|---:|
| 500 | fixed | 141.887 | 83.754 | 64.395 | 33.404 | 41.097 | 37.349 |
| 500 | personalized | 267.602 | 303.097 | 78.706 | 155.923 | 46.544 | 59.229 |
| 500 | letter | 3757.055 | 560.749 | 89.755 | 75.153 | 77.346 | 66.002 |
| 2000 | fixed | 420.729 | 367.709 | 263.135 | 163.062 | 57.787 | 35.227 |
| 2000 | personalized | 702.264 | 687.808 | 310.661 | 330.483 | 125.794 | 188.048 |
| 2000 | letter | 13030.530 | 1871.548 | 383.471 | 350.171 | 126.059 | 158.608 |
| 5000 | fixed | 578.930 | 671.498 | 307.872 | 335.908 | 91.169 | 52.592 |
| 5000 | personalized | 1630.562 | 1685.414 | 733.686 | 867.511 | 194.886 | 198.763 |
| 5000 | letter | 29992.805 | 3632.072 | 789.736 | 683.548 | 275.239 | 234.154 |

For 5,000 readers, letter submission took 29723.652 and 30261.958 ms before, then 4043.984 and 3220.159 ms after. The mean fell about 88%. The letter fixture is a short personalized greeting. Longer letters and templates that fall back to individual rendering can take longer. The review remains synchronous. Both control formats had slower samples. Neither the timing nor the first claim measures delivery throughput.

Across all shapes and phases each version completed 324 competing writes for unsubscribe, receipt and login. Of those, 125 before and 124 after tried to write while the primary writer held its lock. The longest individual request took 955 ms before and 1,016 ms after. No request failed. Two runs per case do not bound tail latency under sustained load.

### Recheck personalized inputs before the first attempt

Run `bin/rails test test/broadcast_approval_test.rb test/marketing_delivery_test.rb --seed 61250`. For a draft that uses a name, locale or email, render every personalized message before submission. An unchanged review should select just the contact and identity IDs, the referenced contact fields and, for email, the address digest. Keep workspace and channel filters on every batch. Check both sides of the 500-row boundary.

The check recomputes every input digest. If one is missing, blank or different, recheck the whole affected batch with the existing permission rules. When one reader withdraws and loses their name and another eligible reader changes their name, the old approval must still fail. A withdrawal alone must keep the submitted fingerprint and block that reader. Sender, audience and permission checks still run. Each claim makes its own eligibility decision.

Compare `fedcbccb786462db53658065253e92661ce6344a` and this change. Use the [six concurrent phases](#measure-broadcast-write-contention) without `--page` and fresh databases for each case. Run each pair twice in opposite orders. Each row shows means in milliseconds. The first claim includes the final permission read. The two lock columns per operation measure the longest primary write transaction within each run.

| Readers | Message | Claim before | Claim after | Claim lock before | Claim lock after | Approval lock before | Approval lock after |
|---:|---|---:|---:|---:|---:|---:|---:|
| 500 | fixed | 42.911 | 33.104 | 16.288 | 16.316 | 27.139 | 9.486 |
| 500 | personalized | 76.581 | 67.139 | 54.459 | 46.522 | 52.081 | 37.028 |
| 500 | letter | 80.478 | 64.546 | 63.120 | 46.691 | 82.070 | 33.709 |
| 2000 | fixed | 53.108 | 73.962 | 32.294 | 55.060 | 12.927 | 16.809 |
| 2000 | personalized | 252.359 | 122.296 | 223.732 | 72.325 | 223.440 | 72.909 |
| 2000 | letter | 184.425 | 162.472 | 160.831 | 81.243 | 200.471 | 67.978 |
| 5000 | fixed | 70.319 | 64.203 | 38.434 | 38.552 | 31.629 | 35.056 |
| 5000 | personalized | 599.344 | 358.629 | 558.125 | 195.455 | 414.925 | 178.617 |
| 5000 | letter | 555.021 | 316.070 | 493.353 | 253.268 | 478.594 | 190.137 |

Across the 12 personalized and letter samples per build, total first-claim time was 3496.416 ms before and 2182.304 ms after. The longest single write window in those first claims was 652.446 ms before and 288.621 ms after. The longest competing unsubscribe, receipt and login requests in the first claims across all shapes took 517.223, 495.821, 481.477 ms before and 352.695, 356.924, 352.381 ms after, respectively.

First claims in those 12 samples took about 38% less time in total. Second claims in the same samples took 513.725 ms before and 574.418 ms after. They do not use the new input read. The 2,000-reader fixed message also had a slower mean first claim.

Each build recorded 36 local attempts and 324 successful competing writes across all phases. Of those requests, 157 before and 123 after tried to write while the primary writer held its lock. The 5,000-reader letter took 27.6–36.2 seconds before and 30.4–33.3 seconds after to submit for review. Rendering is still synchronous. Two samples per case do not establish sustainable throughput or an upper bound on request latency. No provider ran.

### Run a queued broadcast with a separate writer

Use Ruby 4.0.10 with built test assets and the matching files under `test/performance` and `test/support`. This mode needs two processes on the same host. Each run prepares new SQLite databases. WebMock blocks network requests. Only the worker can invoke the local sender substitute. The benchmark gives its synthetic signing certificate one hour for long scans. Other tests keep their five-minute default.

```sh
bundle exec ruby test/performance/broadcast_review.rb 500 fixed --queue-scan || exit 1
for readers in 500 2000 5000; do
  bundle exec ruby test/performance/broadcast_review.rb "$readers" article --queue-scan || exit 1
done
```

Require one `queue_scan` row and a successful exit per command. The parent schedules a Solid Queue recurring job and a second Rails process claims and performs it. Recurring times advance in simulated one-minute steps. Check these outcomes for each list of 50-row pages.

1. Pause the worker after its first attempt commits. Withdraw that reader and add a separately approved delivery above the scan boundary. Resume. The first attempt stays unknown with no call to the sender.
2. On each page except the last, enqueue another tick and require its rejection while the job is active. Withdraw the next page’s first reader, record a signed receipt outside the segment and sign in on the first five pages. These requests run in sequence alongside the worker. Each next-page withdrawal must suppress exactly one delivery before it gets an attempt.
3. Compare all contacts, identities and address versions with the original approval. Each other position must have one attempt and one matching simulated acceptance. The later arrival must still be pending.
4. Run one tick under dispatch pause and another under restore review, each on its own. Require zero attempts for the arrival until both holds clear. Resume, accept it once and scan again. Recheck the original list and require no replay.

WORK-20261226-14 · Cloud Linux amd64, one run per row. Elapsed time covers the first job including the deliberate first pause and queue completion. Writer time estimates the worker’s primary SQLite write windows. Requests exclude the first withdrawal during the pause. Overlap counts requests spanning a write window. Contended counts requests whose own immediate transaction started inside a window, measured on the shared monotonic clock. This does not measure time spent waiting for a lock.

| Readers | Body | Accepted | Held before claim | Requests | Overlap | Contended | Elapsed s | Writer s | Longest write ms | Longest request ms |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 500 | fixed | 490 | 9 | 23 | 23 | 19 | 13.22 | 7.75 | 214.6 | 46.8 |
| 500 | article | 490 | 9 | 23 | 23 | 20 | 26.30 | 18.75 | 304.9 | 190.9 |
| 2000 | article | 1960 | 39 | 83 | 83 | 67 | 104.17 | 73.79 | 492.9 | 98.7 |
| 5000 | article | 4900 | 99 | 203 | 200 | 169 | 229.41 | 163.08 | 647.6 | 164.1 |

The three article cases covered 7,500 positions. The local sender accepted 7,350. Another 147 were suppressed before an attempt and three stayed unknown. All 309 competing requests succeeded, including 147 withdrawals, 147 receipts and 15 logins. In all, 256 began a write during a worker write window. All 147 competing ticks were discarded. The three later arrivals are separate from these lists. The fixed control is also separate.

The five earlier modes passed at 500 readers. With seed 49537 the focused checks passed 15 tests and 194 assertions, four related files passed 174 tests and 2,687 assertions, and the full Rails suite passed 678 tests and 14,709 assertions with no skips. These are finite local runs with a single queue worker. Sustained production load, scheduler timing, provider latency and actual delivery remain unverified.

### Reconcile every position in the approved list

Run with built test assets. Use a fresh process and disposable databases for each case. The script intercepts requests, forbids transport and stops after the last local permission check.

```sh
bundle exec ruby test/performance/broadcast_review.rb 500 fixed --full-scan || exit 1
for readers in 500 2000 5000; do
  bundle exec ruby test/performance/broadcast_review.rb "$readers" article --full-scan || exit 1
done
```

Start with the [six measured phases](#measure-broadcast-write-contention). Keep a separate copy of the list at submission. Use the same page size as the [ten-page sample](#check-ten-pages-with-next-page-withdrawals) and continue through the final position. Each page except the last starts two withdrawals for the next page and two receipts outside the segment. Include one login on each of the first five pages. Even 99 boundaries plus warmup and six initial phases use only 205 withdrawal requests, within the existing limit of 240 per minute.

Require a successful exit and one final `complete` row. Check `checked` against the approved count. The list must still be approved and unchanged. Match each contact, channel identity and address version in order. The two withdrawn readers at the start of each subsequent page must have reason `unsubscribed` and no attempt. Everyone else must have exactly one local attempt of unknown outcome with the matching address digest. Nothing remains ready to claim. No addresses or message contents appear in the report.

WORK-20261226-13 · Core `cbdbb4f` with this test change, Cloud Linux amd64, Ruby 4.0.10. Each page times 48 claims and handoff checks. The first two attempts ran in the initial phases. Later pages start after the two separate suppression checks. The attempt column includes the first two. Timings, write counts and contention cover the page rows only. The control runs shared the host for part of this check.

| Readers | Body | Local attempts | Suppressed | Writes | Contended | CPU s | Writer s | Longest write ms | Longest request ms |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 500 | fixed | 482 | 18 | 41 | 11 | 12.11 | 7.04 | 45.2 | 514.6 |
| 500 | article | 482 | 18 | 41 | 21 | 22.46 | 16.39 | 296.9 | 963.0 |
| 2000 | article | 1922 | 78 | 161 | 53 | 92.10 | 67.28 | 446.7 | 1034.0 |
| 5000 | article | 4802 | 198 | 401 | 148 | 226.80 | 163.00 | 578.1 | 1549.7 |

The three long letters covered 150 pages. All 603 page requests wrote successfully. Of these, 223 overlapped a primary write window and 222 tried to begin a write during one. The initial phases added 54 verified writes. All 7,206 eligible positions and 294 withdrawals matched the original lists. The 500-reader fixed message is a separate control.

For four independent negative checks, repeat the fixed run on disposable copies. Just before iterating over the final joined rows, swap two attempt address digests, attach an attempt ID to the first suppressed row, clear the last attempt ID or exchange the final two rows. Each run completed ten page measurements and then exited unsuccessfully during reconciliation. The shorter six-phase, quiet page, single busy page and ten-page modes still passed. These runs exercise local writes in one process. Sustained multi-process load, remote latency and actual delivery remain open.

On the same application revision with built test assets, run the browser fixtures separately. All six Chromium checks passed on `cbdbb4f`. They covered the second-page personalization difference in both languages at 360, 768 and 1440 px, both held reports, a local claim under contention, a simulated acceptance, a single authorized retry and subsequent revocation.

```sh
for check in approval-comparison held-broadcasts held-broadcasts-independent approval marketing retry-delivery; do
  bundle exec bin/test-browser-s0 "--$check" || exit 1
done
```

### Reuse unchanged audience columns during a scan

The first durable claim still requires a full review. For later claims and the last permission check, one scan keeps one immutable copy of the audience, its input fingerprints and their digests. Each lookup compares the approval ID and both fresh SQLite columns in full. Rebuild when either differs. A caller that has already read or edited a decoded column must use the current model values directly.

A cache hit supplies only the approved data. Recheck the approval, sender, content, schedule, reviewer rule, membership, address version, personal fields and permission. A withdrawal after the attempt commits still stops handoff. The attempt remains unknown and automatic scans leave it alone.

Run with built assets, intercepted requests and isolated test databases. To reproduce the old decode count, also run the first command on Core `efc0a9a` with just the revised test file.

```sh
bundle exec bin/rails test test/marketing_delivery_test.rb -n '/one_scan_decodes|a_loaded_audience|a_different_stored_audience/' --seed 49533
bundle exec bin/rails test test/marketing_delivery_test.rb test/marketing_scan_test.rb test/broadcast_approval_test.rb test/broadcast_approval_access_test.rb --seed 49533
bundle exec bin/rails test --seed 49533
```

WORK-20261226-12 · Cloud Linux amd64, Ruby 4.0.10. With three readers, each stored column was decoded six times on the earlier application and twice with this change, at the first claim and first handoff. Changing an equal-sized stored list after the second attempt committed blocked that handoff and the next claim. In-memory edits to either column failed the freshness check and left the clean entry usable. The four focused files passed 198 tests and 3,302 assertions. The full suite passed 678 tests and 14,709 assertions, with no skips.

For a separate allocation sample, measure the change in `GC.stat(:total_allocated_objects)` around the [quiet page](#measure-later-claims-in-one-submission-scan), including its post-run counts. Use `5000 article --page`. In the same disposable process count JSON deserializations above 5,000 bytes by result type. The 48 later claims and handoffs went from 96 large arrays and 96 large maps to zero of each. The process allocated 3,218,956 objects before and 820,183 after in those instrumented samples. Peak memory was outside this measurement.

Repeat the [ten-page check](#check-ten-pages-with-next-page-withdrawals) on `efc0a9a` and this change. Use the same script for both. CPU is the scan thread’s CPU time. Writer is the sum of its primary writer windows. Both cover 354 timed claims and handoff checks per row. Exclude the first two claims and the separate suppression checks.

The initial runs shared the host with other test suites. All six revised cases passed with 1,758 successful page writes and 864 withdrawals without attempts. Five cases used more thread CPU and all six spent longer in writer windows.

| Readers | Body | CPU before ms | CPU after ms | Writer before ms | Writer after ms |
|---:|---|---:|---:|---:|---:|
| 500 | fixed | 9699 | 14363 | 5982 | 8512 |
| 500 | article | 18231 | 21758 | 13238 | 16131 |
| 2000 | fixed | 10368 | 12285 | 6524 | 8000 |
| 2000 | article | 18154 | 19795 | 13227 | 14857 |
| 5000 | fixed | 11339 | 13119 | 6843 | 7965 |
| 5000 | article | 27122 | 24784 | 17982 | 19037 |

Repeat without overlapping the other test suites. Run one pair at a time with the revised application first, then reverse the order for both 5,000-reader cases. Use fresh databases for every run.

| Readers | Body | CPU before ms | CPU after ms | Writer before ms | Writer after ms |
|---:|---|---:|---:|---:|---:|
| 500 | fixed | 8437 | 9921 | 5302 | 6048 |
| 500 | article | 18451 | 16534 | 12956 | 12156 |
| 2000 | fixed | 13429 | 12072 | 8079 | 7613 |
| 2000 | article | 20789 | 21464 | 14278 | 15596 |
| 5000 | fixed | 13330 | 10375 | 7676 | 6377 |
| 5000 | article | 23739 | 19443 | 15808 | 13680 |
| 5000 | fixed (reversed) | 13254 | 11338 | 8079 | 7072 |
| 5000 | article (reversed) | 20120 | 16104 | 13708 | 11511 |

All 4,688 page requests in the eight pairs wrote successfully. Of those, 694 overlapped a write window and 465 attempted a write during one. All 2,304 withdrawals stopped the corresponding claim without an attempt. The 5,000-reader samples in both orders used 14.5% to 22.2% less thread CPU and 12.5% to 16.9% less cumulative writer time. The 500-reader fixed case and the 2,000-reader article were slower. The longest request in the reversed 5,000-reader article pair rose from 1,050 to 1,573 ms. These samples support the reduction in repeated decoding. They give no latency guarantee.

### Check ten pages with next-page withdrawals

Use disposable test databases and built test assets. Run each combination in a new process. The script blocks external requests and stops at the final local permission check.

```sh
for body in fixed article; do
  for readers in 500 2000 5000; do
    bundle exec ruby test/performance/broadcast_review.rb "$readers" "$body" --busy-scan || exit 1
  done
done
```

After the [six initial phases](#measure-broadcast-write-contention), expect ten `scan_page` rows numbered 1 through 10. Follow one approval and one audience cache across the first 500 positions, in order. Two claims already ran in the initial phases. Time 48 more on page one and 34 on each subsequent page.

On pages one through nine, start 16 one-click withdrawals for the next page and 16 receipts for separate attempts outside the segment. Add one login on each of the first five pages within the existing limit. Check request counts, responses and database writes for each stream. After each group finishes, check the exact 16 waiting deliveries outside the timer. All must have reason `unsubscribed`, no attempt and an unchanged approval. The tenth page has no competing requests. Each case must finish with 356 local attempts of unknown outcome, 144 suppressed deliveries and any positions beyond 500 still waiting.

WORK-20261226-11 · Cloud Linux amd64, Ruby 4.0.10, Core `d89cb84` with this measurement script. Each row sums thread CPU and primary writer windows across the ten timed pages (354 claims with handoff checks). Longest write is one window. A contended request tried to start a primary write during a measured window. Count it once even on retry. Exclude fixture setup, the earlier phases and the separate suppression checks.

| Readers | Body | Thread CPU ms | Writer sum ms | Longest write ms | Contended requests | Longest request ms |
|---:|---|---:|---:|---:|---:|---:|
| 500 | fixed | 9699.095 | 5981.925 | 174.780 | 25 | 962.450 |
| 500 | article | 18230.730 | 13238.063 | 245.302 | 33 | 1282.173 |
| 2000 | fixed | 10368.273 | 6524.010 | 352.263 | 19 | 782.199 |
| 2000 | article | 18154.154 | 13227.452 | 357.967 | 34 | 1398.573 |
| 5000 | fixed | 11339.207 | 6842.946 | 212.566 | 22 | 814.322 |
| 5000 | article | 27121.872 | 17982.322 | 238.094 | 26 | 1322.111 |

All 1,758 page requests wrote successfully. Of these, 236 overlapped a primary writer window and 159 attempted a write during one. The six initial phases added 108 verified writes. All 864 withdrawals prevented an attempt. At 500 readers the six phases alone, [quiet page](#measure-later-claims-in-one-submission-scan) and [single busy page](#withdraw-next-page-permissions-during-a-scan) also passed. These are single runs on a shared host. Larger lists exercise approval size while covering the same 500 positions. Full queue drain, sustained service latency and provider delivery remain open.

### Withdraw next-page permissions during a scan

Use disposable test storage with the test assets built. Run each case in its own process. No external traffic or delivery worker is needed.

```sh
for body in fixed article; do
  for readers in 500 2000 5000; do
    bundle exec ruby test/performance/broadcast_review.rb "$readers" "$body" --busy-page || exit 1
  done
done
```

Each run starts with the [six measured phases](#measure-broadcast-write-contention). For claims 3 through 50, three threads start at the first primary write window. Each immediately starts its next request when the prior one returns. Use 16 one-click withdrawals for readers waiting on the next page, 16 receipts for distinct local attempts outside the segment and five successful logins. Warmup and the six phases already use seven of the 12 identity submissions allowed per minute. No rate limits change.

Read the final `busy_page` row. Require the expected request, response and database counts for each stream. Recheck the 16 waiting deliveries with the same audience cache after the requests finish. Each must record `unsubscribed` as the suppression reason without an attempt. The approval stays valid and the other waiting readers remain queued. The post-run check is outside the timing window.

WORK-20261226-10 · Cloud Linux amd64, Ruby 4.0.10. Each example ran once alongside other Cloud tests. Page time covers 48 local claims and final permission checks. Longest write measures a single primary writer window. The three request columns count requests that tried to start a primary write during one of those windows. A request with several attempts counts at most once.

| Readers | Body | Page ms | Longest write ms | Opt-outs | Receipts | Logins | Longest request ms |
|---:|---|---:|---:|---:|---:|---:|---:|
| 500 | fixed | 2397.855 | 238.124 | 1 | 1 | 4 | 573.151 |
| 500 | article | 3957.717 | 282.748 | 1 | 2 | 2 | 531.562 |
| 2000 | fixed | 3990.527 | 393.663 | 1 | 2 | 2 | 1577.919 |
| 2000 | article | 4130.072 | 145.993 | 0 | 3 | 3 | 537.406 |
| 5000 | fixed | 2744.386 | 77.095 | 1 | 1 | 3 | 522.195 |
| 5000 | article | 5379.965 | 147.938 | 1 | 1 | 2 | 1173.686 |

All 222 requests in the page rows wrote successfully. Of these, 52 overlapped a writer window and 31 attempted a write during one. The six preceding phases added 108 verified writes. All 96 next-page withdrawals stopped the individual delivery without an attempt. This short run does not establish sustained throughput, a latency target or provider delivery.

For a negative control, use a disposable copy and replace the first request in one stream with a lambda returning its expected HTTP status without writing. Repeat separately for each stream. All three controls failed the run on the missing write. The standard six phases and [quiet page](#measure-later-claims-in-one-submission-scan) also passed at 500 readers. The full Rails suite passed 675 tests and 14,685 assertions.

### Measure later claims in one submission scan

The first durable claim still requires the full review. Once a persisted attempt exists, the worker compares the entire stored recipient list and all stored personalization fingerprints with the last pair it read in this scan. Only an exact match can reuse the two computed digests. The worker keeps one independent copy for the lifetime of the scan. It still rechecks current approval, sender, schedule, segment, personal fields and permission. An unchanged approved list cannot authorize a withdrawn address.

Use the measurement script from WORK-20261225-04 on both Core `7029598` and the revised application. Use an isolated checkout with test assets built. Run each case in a fresh process. In addition to the [six concurrent phases](#measure-broadcast-write-contention), `--page` measures the next 48 claims and final permission reads in the same scan. For this last row no competing requests are started. Confirm `phase` is `page`, `claims` is 48 and `audience_cache` is false on the control and true on the revised application. Check all six earlier rows for three successful writes each. No sender runs.

```sh
for n in 500 2000 5000; do
  for form in fixed personalized letter; do
    bundle exec ruby test/performance/broadcast_review.rb "$n" "$form" --page || exit 1
  done
done
```

With disposable test databases and intercepted requests, run the focused cases and both browser checks separately.

```sh
REPORT_DISPATCH_QUERIES=1 bundle exec bin/rails test test/marketing_delivery_test.rb test/sequence_dispatch_test.rb --seed 49317 -i '/each_audience_digest|after_the_first_handoff|unchanged_stored_audience|handoff_snapshot|between_commit_and_transport|second_submission_batch|sharing_a_backlog|pause_during_submission|first_claim|after_the_first_attempt|after_the_first_accepted_submission|committed_unknown_freezes|rolled_back_first_attempt/'
bundle exec bin/test-browser-s0 --marketing
bundle exec bin/test-browser-s0 --retry-delivery
```

The three-reader control computed each digest six times. The revised worker computed each twice. A change to either stored collection stopped the remaining claims even when its size stayed the same. A late withdrawal on the second attempt held that reader while the third proceeded. The focused run passed 23 tests and 249 assertions. Run `bin/rails test test/marketing_scan_test.rb --seed 49317` to verify scan boundaries. The first suite run caught a test double with the old signature. The updated double also verifies that each scan uses its own cache across pages at 500, 2,000 and 5,000 deliveries. All six scan tests passed with 129 assertions. The two-page check saw 51 final grant reads for 51 simulated requests. Chromium checked suppression, a message-specific withdrawal, a refusal and one authorized retry. The full suite passed 656 tests and 14,299 assertions with no skips.

On Cloud Linux amd64 with Ruby 4.0.10, each version recorded 450 local attempts. All 162 concurrent writes per version succeeded. Each line below shows elapsed time and total primary writer time for **claims 3 through 50**, in milliseconds.

| Readers | Body | Prior elapsed | Revised elapsed | Prior writer | Revised writer |
|---|---|---:|---:|---:|---:|
| 500 | fixed | 1039.093 | 997.855 | 619.411 | 620.487 |
| 500 | personalized | 1618.932 | 1415.378 | 955.956 | 881.751 |
| 500 | letter | 1822.391 | 1781.618 | 1203.104 | 1216.789 |
| 2000 | fixed | 1529.502 | 1363.765 | 863.993 | 727.524 |
| 2000 | personalized | 2943.949 | 1691.496 | 1699.314 | 1045.732 |
| 2000 | letter | 3393.993 | 3047.210 | 1962.773 | 1509.306 |
| 5000 | fixed | 2276.872 | 1682.004 | 1333.830 | 918.797 |
| 5000 | personalized | 4543.709 | 2558.015 | 2607.809 | 1213.325 |
| 5000 | letter | 5101.912 | 2473.652 | 2641.429 | 1506.382 |
| Total | 432 later claims | 24270.353 | 17010.993 | 13887.619 | 9640.093 |

Across nine independent cases the later claims took about 30% less time in total. Two small cases held the writer slightly longer. The nine first claims together took 2486.736 ms before and 2789.634 ms after. The longest claim write window rose from 822.664 to 1146.872 ms. In the two runs, 84 and 76 competing requests respectively tried to write while the writer was held. These are single samples on a machine also running an isolated recovery drill. The 5,000-reader letter took approximately 35.3 seconds to submit for review. Rendering time, first-claim latency and sustained delivery capacity remain open.

### Before batching

Linux amd64, Ruby 4.0.10, test mode, Core `739b2de`, one sample per combination. Values are the longest observed primary write window in milliseconds from successful BEGIN completion through COMMIT or ROLLBACK. The last column counts failed requests out of 18. Other test processes shared the machine for part of this run.

| Readers | Body | Submit | Approve | Register | Due scan | First claim | Next claim | HTTP 5xx |
|---|---|---|---|---|---|---|---|---|
| 500 | fixed | 46 | 11 | 1154 | 1105 | 16 | 18 | 0 |
| 500 | personalized | 190 | 242 | 1127 | 1215 | 55 | 77 | 0 |
| 500 | letter | 3970 | 64 | 1137 | 1060 | 78 | 62 | 0 |
| 2000 | fixed | 230 | 28 | 4060 | 4275 | 32 | 22 | 0 |
| 2000 | personalized | 633 | 231 | 4372 | 4591 | 211 | 190 | 0 |
| 2000 | letter | 18252 | 298 | 5581 | 5160 | 226 | 301 | 8 |
| 5000 | fixed | 685 | 54 | 16272 | 15014 | 34 | 53 | 6 |
| 5000 | personalized | 1849 | 546 | 13556 | 17633 | 517 | 768 | 6 |
| 5000 | letter | 56704 | 821 | 23707 | 21087 | 742 | 1000 | 9 |

Of 162 requests, 29 returned 5xx without a write. Ten withdrawals, ten receipts and nine logins failed. The remaining 133 wrote successfully.

### Batched eligibility

The 501-reader regression checks for a withdrawal in the second batch, stable recipient order and at most 28 application SELECTs during recheck. Run `bin/rails test test/broadcast_approval_test.rb` with disposable storage. Both the due scan and registration use new permission reads. Each claim still checks its own identity and permission.

In the 5,000-reader fixed case registration took 512 ms of writer time and the due scan took 1,293 ms. All three competing writers contended in both operations and all 18 requests in the case committed. This does not establish a production capacity. The next run also changes personalized review.

### Render before acquiring the writer

Run the [same nine cases](#measure-broadcast-write-contention). The submit column includes validation and the final locked check. The six window columns show the longest primary write transaction in each phase. All times are milliseconds. Other tests shared the machine during part of this run.

| Readers | Body | Submit elapsed | Submit window | Approve | Register | Due scan | First claim | Next claim |
|---|---|---|---|---|---|---|---|---|
| 500 | fixed | 85 | 39 | 13 | 44 | 174 | 21 | 19 |
| 500 | personalized | 350 | 212 | 55 | 75 | 180 | 84 | 25 |
| 500 | letter | 4207 | 175 | 70 | 99 | 173 | 84 | 32 |
| 2000 | fixed | 513 | 298 | 39 | 212 | 557 | 41 | 35 |
| 2000 | personalized | 1099 | 444 | 284 | 371 | 625 | 194 | 39 |
| 2000 | letter | 21343 | 932 | 222 | 519 | 854 | 336 | 305 |
| 5000 | fixed | 1082 | 512 | 72 | 438 | 1073 | 41 | 30 |
| 5000 | personalized | 2714 | 1323 | 699 | 1152 | 2511 | 978 | 347 |
| 5000 | letter | 52666 | 1232 | 745 | 1303 | 1796 | 1074 | 81 |

All 162 in-process requests returned their expected status and committed the expected write. Of these, 87 attempted a primary write during the measured window. All three competed during submission of the 5,000-reader letter. The longest measured window across the nine cases was 2,511 ms. These are single samples, with no public endpoint or external sender. Letter rendering remains synchronous and can take tens of seconds. Allow for that delay when evaluating a proxy or client timeout.

### Change a draft during rendering

Use isolated test storage and compiled assets. Intercept all provider requests.

```sh
bin/rails test test/broadcast_approval_test.rb test/broadcast_recipient_test.rb test/mcp_broadcast_test.rb test/broadcast_approval_access_test.rb test/marketing_delivery_test.rb test/mcp_oauth_test.rb --seed 61251
```

A second connection changes data as the real letter renderer returns. Web submission must preserve the prior approval and schedule on a new opt-out, changed personal field or lost editing role. For MCP preview and submission, separately revoke access, replace the draft and create a competing review. Check the refusal without exposing a digest, contact or message. Reviewers must still approve in the application.

## Find recipients awaiting submission

In the broadcast summary, select the **awaiting submission** count. From an approval, expand **Recipient results** and choose **Show only recipients awaiting submission**. This view lists local claims before an attempt. Eligibility can still change. A withdrawal may suppress a pending submission.

**Show only unconfirmed** is for attempts already started without confirmed acceptance. Do not resend based on that status. With SES, an accepted submission awaiting delivery feedback is a third, separate state.

Refresh keeps the selected filter and page. If a page empties as work progresses, return to **All results** to start again. Counts above the list still cover the whole approval. Viewing or refreshing results never starts a send.

WORK-20261218-05 · FR-07-AC-02 and NFR-05 partial. On Cloud Linux amd64 with disposable test storage, built assets and intercepted provider requests, repeat these checks.

```sh
bin/rails test test/marketing_delivery_test.rb -n '/awaiting_submission_excludes|broadcast_summary_links/'
bundle exec bin/test-browser-s0 --first-broadcast
```

Both summary links were missing before the change. The two checks now pass 63 assertions. The SMTP fixture starts with 26 pending and one unknown. Only one pending row appears on page two. After it moves to unknown, the refreshed page is empty and the unconfirmed filter finds both attempts. The first-broadcast browser check opens the English and Chinese filters by keyboard and checks the layout at 360, 768 and 1440 pixels. The single intercepted SES submission clears the pending row. Receipt and opt-out checks still pass.

The marketing file passed 73 tests and 1,164 assertions. The full suite passed 414 tests and 8,715 assertions without failures, errors or skips. Both Ruby files passed RuboCop and Node checked the browser script.

## Hold a message while recording the attempt

Check the running worker's settings before resuming delivery. The worker checks both dispatch pause and restore review while recording the attempt and again before handing the message to the sender.

| When the worker sees the hold | What to check |
|---|---|
| Before the claim transaction commits | The worker rolls back the new attempt. The original broadcast claim remains available for a new permission check. A rejected attempt still needs an explicit retry. A new sequence delivery rolls back with its attempt. |
| After commit, before the sender call | The worker skips the call and keeps the durable `unknown` attempt. Verify the evidence before further action. Releasing the hold must never cause a replay. |
| After the sender call starts | A hold cannot recall the request. Review the original attempt and any later receipt. |

Run `bin/rails test test/marketing_delivery_test.rb test/sequence_dispatch_test.rb -n '/during_attempt_creation|after_attempt_commit/'` with prepared test assets and disposable test databases. The tests use intercepted requests and observe the attempt insert. They switch a hold on immediately or from the transaction's commit callback. Check that a later unsubscribe suppresses the pending broadcast, a rejected manual retry keeps its original evidence and the paused sequence can advance exactly once after resumption.

On 2026-12-19 all four cases initially reached the simulated sender despite the hold. With the two checks in place all four passed with 43 assertions on Cloud Linux amd64. Adding `test/order_sequence_test.rb` and `test/broadcast_approval_test.rb` and removing the name filter passed 132 tests and 2,128 assertions. The complete test suite passed 443 tests and 9,337 assertions with the [local SMTP checks](SMTP_QUALIFICATION.md) enabled. All five verifier tests passed. This exercise changes process-local settings. It does not establish a simultaneous stop across workers or actual provider delivery.

## Hold a due schedule during the audience check

A due worker can spend time verifying the approved audience. If dispatch pause or restore review becomes active during that work, the worker checks again before changing the schedule to `sending`. Leave the schedule in place while reviewing permissions. This check does not recall work already submitted to a provider.

Use disposable test storage, prepared test assets and synthetic data. Run `bin/rails test test/broadcast_approval_test.rb test/channel_campaigns_test.rb test/marketing_delivery_test.rb`. The two cases named `during_a_due_audience_check` exercise the real dispatch job. Each turns on one hold at a permission read for a two-person audience.

1. Expect the approved schedule to stay `scheduled` with no new delivery rows. Check both holds independently.
2. Record a topic unsubscribe for one reader during the hold. Clear the test hold and scan twice.
3. Expect exactly one suppressed row with reason `unsubscribed` and one `claiming` row for the other reader. This test stops before submission.

On 2026-12-19 both checks originally found `sending`. With the additional check, both passed with 18 assertions on Cloud Linux amd64. The focused run passed 100 tests and 1,415 assertions. With the [offline receiver](SMTP_QUALIFICATION.md) enabled, the full suite passed 439 tests and 9,294 assertions. All five offline receiver tests also passed. These results cover a change observed in one process. Verify effective settings separately on every running worker.

## Check consent before resuming

When dispatch is paused and a marketing broadcast still has local claims, the summary and approval report remind you to check current permissions and recent opt-outs. A recipient who withdrew after the due-time check can still appear under **awaiting submission**. The unsubscribe count only covers opt-outs attributed to that broadcast's links.

Keep dispatch paused while reconciling changes. Refresh the report to see the latest recorded results. Reading it leaves claims and permissions unchanged. A later submission scan rechecks eligibility and suppresses a withdrawn recipient before contacting the provider.

WORK-20261218-06 · FR-07-AC-02 and NFR-05 partial. In disposable test storage, run the following checks with synthetic senders and intercepted requests.

```sh
bin/rails test test/marketing_delivery_test.rb -n '/paused_reports_explain|awaiting_submission_excludes/'
bundle exec bin/test-browser-s0 --first-broadcast
```

The two integration tests first reproduced the missing reminders. Both now pass 48 assertions. The English SES case verifies both refreshed views after a withdrawal, zero attempts and suppression on the next scan. The reminder stays hidden while dispatch is active or no claim remains. The Chinese SMTP case checks the reminder on the summary and the filtered report alongside a separate unknown attempt.

On Cloud Linux amd64 the marketing tests passed 74 cases and 1,185 assertions. The full suite passed 415 tests and 8,736 assertions without failures, errors or skips. RuboCop passed both Ruby files. The first-broadcast browser check still passed with one intercepted SES request. No external delivery or live restart was tested.

## Check all three dispatch scans under load

Broadcast starts, sequence steps and email submission each have an independent queue slot. A duplicate minute tick carries no recipient or schedule data. The next scan reads due work from the primary database and checks current permissions. An item that becomes due during an active scan may wait for the next tick.

Use fresh test storage, built assets, the locked bundle and loopback SMTP. Keep HTTP intercepted. Run these commands in Core.

```sh
bin/rails test test/dispatch_scan_test.rb test/recurring_hold_test.rb test/marketing_scan_test.rb --seed 49231
bin/rails test test/dispatch_scan_test.rb test/marketing_scan_test.rb test/recurring_hold_test.rb test/marketing_delivery_test.rb test/sequence_dispatch_test.rb --seed 49230
bin/rails test --seed 49230
```

1. Simulate 30 consecutive ticks per class before a worker claims any. Count persisted jobs in the three test queues. Claim them and repeat another 30 ticks per class. Expect three jobs in total at both checkpoints, no blocked backlog and one scan each. A fresh tick after completion must run.
2. Queue an older job with no concurrency key and a current job. Try both claim orders. Only the first claim may enter a scan. Repeat after expiring a semaphore, then check both dispatch pause and restore review.
3. Start two due sequence entries and one approved broadcast for those readers. Claim the two scan jobs, enqueue duplicate ticks and enable restore review. No new delivery should start. Withdraw both topics for one reader before clearing the hold. After two more scans, expect one suppressed and one waiting broadcast delivery. Only the other reader should have a sequence attempt, with one intercepted acceptance.

WORK-20261226-04 · Cloud Linux amd64, Ruby 4.0.10. Before the change the first checkpoint held 30 broadcast ticks, 30 sequence ticks and one submission tick. All five queue cases failed. After the change the focused checks passed 16 tests and 400 assertions. The wider checks passed 179 tests and 3,381 assertions. The full suite passed 672 tests and 14,644 assertions without failures, errors or skips. The fixture uses simulated minutes. It does not measure real delivery latency or sustained worker throughput.

Stop and upgrade all workers together. A worker running older code can bypass the ownership check. A stranded claim can delay its class until queue recovery. Inspect worker state before intervening. [Submission scan details](#check-overlapping-submission-scans) cover how pending deliveries survive interruptions.

## Check overlapping submission scans

The recurring submission job carries no recipient IDs. A second tick while a scan is waiting or running can be discarded. Pending delivery rows stay in the primary store. Once the scan finishes, the next tick can pick up outstanding work. Registration and due scans run separately.

With compiled assets and disposable storage, run the following checks.

```sh
bin/rails test test/marketing_scan_test.rb test/recurring_hold_test.rb test/marketing_delivery_test.rb
bin/rails test test/*test.rb --seed 61254
```

The queue fixture checks recurring ticks before and after a claim, semaphore expiry during a claim, both claim orders with a legacy unkeyed job and both pause settings. It counts reads of the first delivery page in an empty primary. The first outstanding claim takes precedence across queues. The delivery tests separately cover two processes sharing a real synthetic backlog and an interrupted attempt that must stay unknown after restart.

Upgrade all workers together. Old worker code does not check ownership. A stranded claim can delay later scans until queue recovery. Check the worker and claim history before resuming and never clear unknown attempts to restart the scan. This limits concurrent queued scans across the instance. It does not guarantee fair scheduling across workspaces or bound the duration of a large scan.

## When another broadcast starts during a scan

The recurring submission worker reads the highest existing delivery ID before paging. New deliveries above that ID stay ready for a later tick. A sustained stream of new broadcasts cannot keep the current scan open indefinitely. This limits which IDs the worker visits. Each claim still checks the current approval, recipient and pause state. The every-minute schedule is a polling interval. Queue ownership, an existing backlog and pauses can delay the next scan.

Run with disposable storage, compiled test assets and intercepted providers.

```sh
bin/rails test test/marketing_delivery_test.rb -i '/one_submission_scan_finishes|a_pause_during_submission|two_processes_sharing|second_submission_batch/' --seed 24988
bin/rails test test/marketing_scan_test.rb --seed 24988
```

In the concurrent writer test, start with 51 deliveries. During the first intercepted submission, a second thread queues two new broadcasts. The first scan must submit the original 51 across both pages and leave both arrivals without an attempt. Pause, record a topic opt-out and resume. One arrival is accepted once and the other is suppressed with no attempt. The repeated scan must leave the total at 52 requests.

The earlier worker submitted all 53 during the first scan. The revised job passed the four backlog and five tick checks on Cloud Linux amd64. This verifies the scan boundary under concurrent writes. It does not establish production throughput or a delivery deadline.

### Repeat the scan with a steady stream of new pages

With the same disposable test environment run the following commands.

```sh
bin/rails test test/marketing_scan_test.rb --seed 24989
bin/rails test test/marketing_scan_test.rb test/recurring_hold_test.rb test/marketing_delivery_test.rb --seed 24989
```

Each case uses 50 synthetic identities across multiple broadcasts. A real recurring job claims its queue entry. A local substitute retires each page of 50 and appends another 50 during the first scan. Insertion stops once the number of new deliveries matches the initial backlog. No delivery attempts are created in this volume check.

| Original deliveries | Pages added | First tick visits | Second tick visits | Ready after both |
| ---: | ---: | ---: | ---: | ---: |
| 500 | 10 | 500 | 500 | 0 |
| 2,000 | 40 | 2,000 | 2,000 | 0 |
| 5,000 | 100 | 5,000 | 5,000 | 0 |

The earlier job visited all 1,000 records on the first tick in the smallest case. The revised job matched the original ordered IDs first and the new ordered IDs second at all three sizes. On Cloud Linux amd64 the six queue tests passed 120 assertions and the grouped run passed 127 tests with 2,267 assertions, including the separate concurrent writer case. This exercise measures neither provider throughput nor concurrent sender capacity.

## Pause a submission scan with a backlog

Use the [same disposable test setup](#check-withdrawals-between-submission-batches). Keep all SDK requests intercepted. Run `bin/rails test test/marketing_delivery_test.rb -n /pause_during_submission/`.

1. Queue 52 synthetic deliveries. At the first intercepted request, set the pause in the test worker and return HTTP 503. The outcome is unknown. A second invocation while paused should leave 51 unclaimed submissions ready and the total number of queue page reads at one.
2. Withdraw the reader at position 51 while paused. Resume the test worker and invoke the job twice. Expect 50 accepted responses, one suppression for the withdrawal and the original unknown delivery with exactly one attempt. The queue should contain no more ready submissions. Expect 51 distinct intercepted addresses across 51 requests.

The job checks the pause after each submission so the batch reader can stop before fetching more work. The existing check before each claim still applies. A pause does not cancel a request already underway. This test changes the flag inside one process. It does not measure how quickly a configuration change reaches other workers.

WORK-20261218-03 · FR-07-AC-02 and NFR-05 partial. On Cloud Linux amd64 with Ruby 4.0.10, the previous job loaded two pages under this pause. The new job loaded one. The focused case passed 17 assertions. The marketing file passed 71 tests and 1,114 assertions. The full suite passed 412 tests and 8,665 assertions, with no failures, errors or skips. Both changed Ruby files passed RuboCop. No live provider was contacted.

## Interrupt one of two workers on the same page

Use disposable test storage and the same locked bundle for all processes. Run `bin/rails test test/marketing_delivery_test.rb -n /two_processes_sharing/`. The fixture starts two Ruby processes against the same test database. It passes synthetic settings over private sockets, disables network access through WebMock and intercepts each SES request.

1. Queue 52 synthetic recipients. Hold both workers after reading the first page, then allow each to claim in turn. Check that the two requests refer to different recipients. The first durable claim leaves 51 ready rows. The second leaves 50. Neither attempt has a local result yet.
2. Interrupt the first process at its intercepted request. Accept the second submission and pause that worker. Keep the remaining 50 rows ready. Apply a withdrawal at position 51 while the test supervisor is paused.
3. Resume in the supervisor and run the job twice. Expect 49 further requests. Across all processes, check 51 attempts for 51 distinct deliveries, 50 acceptances, one suppression and the original unknown attempt without a response. An empty ready queue does not resolve that unknown result.

WORK-20261218-04 · FR-07-AC-02 and NFR-05 partial. Cloud Linux amd64 with Ruby 4.0.10. The initial supervisor reused a cached count across a child commit. Reading the pending counts without the local query cache gave 51 then 50. Three seeds passed 20 assertions each. The marketing file passed 72 tests and 1,134 assertions. The full suite passed 413 tests and 8,685 assertions without failures, errors or skips. RuboCop passed both Ruby files. The test controls the order of overlapping scans. It does not measure sustained contention, configuration propagation or actual provider acceptance.

## Before a live trial

1. Record the approved workspace, sender identity and domain, region, configuration set, isolated test recipients, message count, budget and trial window. Any external submission needs explicit authorization. Confirm control of the recipient mailboxes and exclude customer audiences.
2. Verify the sender, postal address, SPF, DKIM, DMARC and HTTPS unsubscribe origin. Check that the regional SNS subscription delivers signed v2 notifications for the intended configuration set. Provision the signing certificates and confirm how rotations will be handled.
3. Obtain a separately authorized qualification message using the same sender, regional SES configuration and unsubscribe fields. A setup email or a draft test copy lacks the required marketing fields. If a representative sample is unavailable, leave the marketing profile off. Never attest to DKIM coverage just to enable the send.

## Inspect the original message locally

Use an original, unforwarded message from a controlled mailbox. Keep it in protected storage. Treat even the headers as private because they contain an actionable unsubscribe link. Use a trusted receiver's verification details or an independent DKIM verifier to establish a valid signature on this exact message. Identify its signing domain (`d=`) and selector (`s=`). Check sender alignment separately. A pasted authentication result can be misleading.

From the Core source checkout, pass the verified signing domain, selector and expected unsubscribe host. The following names are synthetic.

```sh
bin/check-one-click-headers sender.example.test key1 studio.example.test < sample.eml
```

The check reads up to 128 KiB of headers from standard input, stops at the blank line, makes no requests and prints no message fields. It expects RelayMill's single HTTPS URL and exact one-click POST value. The selected signature must list `From`, `List-Unsubscribe` and `List-Unsubscribe-Post` together in its `h=` list. Multiple signatures from the selected domain and selector require manual review. A match covers header structure only. The tool cannot verify a signature, inspect the message body, decrypt the token or test the endpoint.

## Verify a complete sample against a trusted public key

The optional command in the Core source tree runs the header check and verifies the selected DKIM signature and full canonicalized body using the pinned mailauth library. Prepare it on a private workstation with Node 24, npm and Ruby 4.0.10. Dependency installation needs registry access or a populated cache. It is separate from the Core application and preview image.

```sh
npm ci --prefix tools/verify-message --ignore-scripts --no-audit --no-fund
node --test tools/verify-message/test.mjs
```

For an approved sample, use the original message bytes with CRLF line endings. Retain the trusted public TXT value for the selected `SELECTOR._domainkey.DOMAIN` from an independent source, with the lookup time and any rotation history. Join chunks of one TXT value into one line, without DNS presentation quotes. Never supply a private key. Work outside shared directories. The names below are synthetic.

```sh
node tools/verify-message/verify.mjs sender.example.test key1 studio.example.test public-record.txt < sample.eml
```

The verifier uses the supplied key only for the exact selector and domain, with no network lookup. It checks the same signature covers From and both one-click fields. It rejects ambiguous selections, partial-body signatures, test keys, messages over 10 MiB and headers over 128 KiB. It does not visit the unsubscribe link. The result contains no message fields. Exit 0 records a cryptographic match with the supplied public key. Any other exit needs review. Keep marketing off when evidence is missing.

Verify the public key's origin, domain alignment, receiving system result and mailbox behavior independently. A synthetic pass does not establish any production sender or change the operator attestations.

## Confirm the approved trial

After the prerequisites and authorizations are in place, compare the [approval report](../../RE_ENTRY.md#verify-marketing-delivery-without-sending-real-mail) with provider evidence and the original received message. Record UTC times for SES acceptance, receiving server delivery and mailbox observation separately. Repeat the signed header check on the final message. Check the footer, both body parts and the one-click action with the designated test identity. Confirm that a subsequent eligibility check blocks the same topic. Keep any bounce or complaint exercise within the approved provider test facilities.

Stop on unexpected recipients, missing suppressions, uncertain submissions or missing evidence. Retain the attempt for reconciliation. [Pausing dispatch](UPGRADE_DRILL.md#pause-scheduled-broadcasts-during-recovery) holds future claims, due work and new SES test emails. Account diagnostics and requests in flight remain separate. Record the code versions, outcome counts, verification results, outstanding exceptions and cleanup in the private trial log. Keep addresses, raw messages, tokens, keys and provider identifiers out of Git.
