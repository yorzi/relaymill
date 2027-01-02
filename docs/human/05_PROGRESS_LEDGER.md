# Progress ledger

### WORK-20270102-14 — Record the Core build rehearsal and application regression

[Repeat the January 2 checks](../../RE_ENTRY.md#recheck-core-release-preparation) at the exact source revisions. Keep the plan digest separate from the matching amd64 preview archives and retain the [open qualification requirements](RELEASE.md#s6-candidate-qualification).

### WORK-20270102-13 — Compare two Core release exports offline

[Verify both independent builds](INSTALL_STAGING.md#compare-independent-core-builds) against their recorded indexes and one source revision. Distinguish layer, configuration, manifest and index differences. [Repeat the synthetic checks](INSTALL_STAGING.md#reproduce-the-checks) without loading images or writing an installation receipt.

### WORK-20270102-12 — Verify Bundler before installing release dependencies

[Check the installer against the reviewed archive and lockfile](RELEASE.md#check-the-bundler-installer) and install it with networking disabled. Repeat with a mismatched lock and confirm no install occurs. Recheck the plan on an amd64 builder.

### WORK-20270102-11 — Verify the intended commit in both offline Core previews

[Compare two independent amd64 rebuilds](LOCAL_PREVIEW.md#check-the-revision-of-a-rebuilt-preview) and reject the same pair against another checkout. Check application and proxy order, all four skills, installer files and compiled assets. Record the exact results separately from release qualification.

### WORK-20270102-10 — Pin the Core release image and system package inputs

[Review the two image indexes and signed Debian snapshot](RELEASE.md#review-the-release-inputs), then [replay the embedded Dockerfile](RELEASE.md#prepare-a-local-build-plan). Both architectures resolved the tools and encryption packages. A changed Dockerfile or mismatched package index stopped preparation. Final image comparisons remain open.

### WORK-20270102-09 — Prepare the two-platform Core build without publishing

[Render and replay a local OCI build plan](RELEASE.md#prepare-a-local-build-plan) with the required labels and source timestamp. Verify the output has no tag or registry target. [Repeat the registration and membership checks](RELEASE.md#s7-release-decision) with the invitation requirement still in place. No image built or published.

### WORK-20270102-08 — Derive Core installation receipts from a verified OCI index

[Check release metadata and ordered layers](INSTALL_STAGING.md#verify-an-offline-release-index) against an independent index digest, then [repeat the fixture checks](INSTALL_STAGING.md#reproduce-the-checks). Record the [GitHub and GHCR release criteria](RELEASE.md#s7-release-decision) without changing registration, publishing an image or authorizing a deployment.

### WORK-20270102-07 — Provide four bilingual assistant skills from MCP access

[Download the skills](ASSISTED_DRAFTS.md#use-the-four-built-in-skills) for audience checks, copy, segment rules and delivery review. [Verify the files and access boundaries](ASSISTED_DRAFTS.md#verify-the-skill-downloads). The instructions use existing tools and web workflows. Token permissions stay unchanged. [Desktop and tool qualification](RELEASE.md#desktop-and-tool-qualification) remains open.

### WORK-20270102-06 — Check the loaded Core image before database preparation

[Check the staged image](INSTALL_STAGING.md#check-the-loaded-image) against a trusted revision and receipt without pulling or starting it. [Repeat the checks](INSTALL_STAGING.md#reproduce-the-checks) for a fresh directory, an upgrade and a rollback. Thirteen staging tests and eight local preview groups passed. Docker CLI 29.9.2 also accepted both synthetic platforms and refused a missing revision on a disposable Unix socket. Real release artifacts remain unverified.

### WORK-20270102-05 — Register independent release decisions with Core first

[Read the amendment](../../SPEC_BASELINE.md#registered-amendment-of-2027-01-02) and [check the release order](../agent/05_SPEC_DELTA_PROTOCOL.md#independent-release-decisions). Track the outstanding [Core qualification, publication and rollback checks](RELEASE.md) separately. This records the owner's decision on sequencing only.

### WORK-20270102-04 — Detect missing email withdrawals before a rollback

[Compare the stopped stores](INSTALL_STAGING.md#compare-email-withdrawals-before-a-switch) at address and contact scope, including manual records. [Rehearse the schema transition](../../RE_ENTRY.md#rehearse-installation-staging) and leave both copies untouched. A successful file restore can still lack later withdrawals.

### WORK-20270102-03 — Stage a stopped installation and restore a separate rollback copy

[Select a Linux image, check the four stores and take a cold snapshot](INSTALL_STAGING.md). Verify the independent digest and key fingerprint before staging an upgrade or restoring the original version in a new directory. [Reproduce the isolated checks](../../RE_ENTRY.md#rehearse-installation-staging). The local preview is unchanged.

### WORK-20270102-02 — Find older unconfirmed broadcasts on Today

[Follow all 11 requests with the keyboard](../../RE_ENTRY.md#follow-a-broadcast-from-today-to-recipient-results). Keep three requests per page and skip settled recipients. Return to the latest requests even when a late receipt clears an older page.

### WORK-20270102-01 — Open an attempt number from the recipient report

[Follow one recipient](../../RE_ENTRY.md#find-the-same-attempt-while-another-recipient-is-unconfirmed) even after a late receipt moves them off a filtered page. The number opens the existing read-only history. [Keep the manual lookup](SES_QUALIFICATION.md#review-a-recorded-attempt-after-an-interruption) for handoffs and check both paths with and without JavaScript.

### WORK-20270101-02 — Check the tool instructions that Python and Node receive

[Compare both clients across twelve grants](ASSISTED_DRAFTS.md#compare-tool-definitions-in-python-and-node) without changing app permissions or request limits. Check that a read-only user can distinguish tool discovery from actual access. [Keep the approved request ID mandatory for scheduling](ASSISTED_DRAFTS.md#check-the-scheduling-tool-before-calling-it) after confirming the full audience.

### WORK-20270101-01 — Follow the approval detail link back to the same review

[Check the author’s return to review history](ASSISTED_DRAFTS.md#review-one-submission-with-separate-team-accounts) after a separate reviewer approves the broadcast. Verify the destination and request before scheduling. [Distinguish app access from approval](ASSISTED_DRAFTS.md#withdraw-access-and-approval-by-keyboard) when stopping a waiting broadcast.

### WORK-20261231-01 — Navigate the workspace and reconcile each broadcast request

[Follow a broadcast from Today to recipient results](../../RE_ENTRY.md#follow-a-broadcast-from-today-to-recipient-results). The workspace shows dispatch state, unconfirmed requests, pending reviews and saved schedules separately. A five-step guide links the saved message and audience to human review, scheduling and results. [Current and historical counts](../agent/06_ACCEPTANCE_MATRIX.md#implementation-acceptance) distinguish recipients without records, retries and late receipts. Existing access rules and delivery actions remain in force.

### WORK-20261230-01 — Find the original delivery attempt after a late receipt changes the list

[Find a recipient by attempt number](SES_QUALIFICATION.md#review-a-recorded-attempt-after-an-interruption) on the original request, even when other people remain unconfirmed. The report highlights the recorded attempt, keeps the recipient’s full history and shows totals for the whole request. Lookup and refresh offer no retry. [Check the first refresh, later receipts and workspace switch](../../RE_ENTRY.md#find-the-same-attempt-while-another-recipient-is-unconfirmed).

### WORK-20261229-07 — Distinguish a missed MCP schedule from a retry by another editor

[Check the approval ID and time before scheduling](ASSISTED_DRAFTS.md#find-the-ids-for-a-saved-broadcast). Only a saved schedule can run when dispatch resumes. A second authorized editor retrying a valid schedule after the deadline leaves the original scheduler and time intact. The test also checks that the retry creates no approval, delivery, attempt or job. Scheduling rules and grants are unchanged.

### WORK-20261229-06 — Reach the right email permission section without crossing another form

[Move to the intended section](../../RE_ENTRY.md#jump-between-email-permission-forms) from the email address. Reuse the displayed permission states for draft eligibility. Keyboard navigation preserves separate consent and withdrawal inputs. The links follow the existing access and opt-out rules.

### WORK-20261229-05 — Match topic permissions to the intended broadcast before choosing an address

[Match the number and topic](../../RE_ENTRY.md#match-a-topic-to-the-intended-broadcast) when names repeat. Explain the fixed topic at creation and link back to broadcasts if the intended draft is missing. Distinguish an address choice within a segment from adding a manual recipient. Reuse the existing permission checks and load just the four fields the chooser uses.

### WORK-20261229-04 — Show the human approval ID requirement when discovering the scheduling tool

[Read the scheduling tool description](ASSISTED_DRAFTS.md#check-the-scheduling-tool-before-calling-it) before making a call. Identify the approved request and confirm a manual audience explicitly. Preserve the existing grants, parameter types and refusal order. The application still requires a human decision.

### WORK-20261229-03 — Explain how to preview a draft before choosing a broadcast sender

[Preview a letter for two eligible readers](../../RE_ENTRY.md#preview-a-saved-draft-before-choosing-a-sender) while dispatch is paused. The sender field and disabled submission button share a hint. It distinguishes an empty list from a choice still to save. Keep the existing server checks and diagnostic sender restriction.

### WORK-20261229-02 — Identify broadcasts that need another reviewer before opening the request

[Check who can review the submitted version](../../RE_ENTRY.md#follow-approval-requests-across-accounts) in the guide and next to the pending request. Read the workspace policy once per page and associate the hint with the author’s link. Sequence reviews, decisions and access are unchanged.

### WORK-20261229-01 — Match the approval label across both guide languages

[Follow the original attempt from the guide](../../RE_ENTRY.md#review-the-workspace-broadcast-guide). Keep the sending scope in the account language and explain unknown results, acceptance and delivery in the selected reading language. The help note, saved language and dispatch behavior are unchanged.

### WORK-20261228-05 — Check schedule history after both withdrawals in the Core image

[Reopen the original request](ASSISTED_DRAFTS.md#revisit-a-withdrawn-request-through-the-packaged-proxy) after the scheduler revokes access and the reviewer withdraws approval. The new browser check verifies the UTC time and the read-only route from an empty list. The nine existing modes also passed. This changes the test tools and documentation only.

### WORK-20261228-04 — Keep the schedule link after the last grant ends

[Reopen the saved schedules](ASSISTED_DRAFTS.md#check-saved-schedules-after-revoking-access) after revocation or expiry. Follow review history by request number when the list clears. [Six two-client browser runs](ASSISTED_DRAFTS.md#withdraw-access-and-approval-by-keyboard) checked the original time after a reload and a fresh sign-in. Access rules, approvals and delivery eligibility are unchanged.

### WORK-20261228-03 — Identify the source boundary inside a restored email report

[Keep the request number and snapshot or replay checkpoint visible](../../RE_ENTRY.md#read-a-restored-report-against-the-source) beside the results. Describe the receipts recorded here and reload the whole page when its copy marker changes. Reuse the same restore check and checkpoint formatting as the page banner. Dispatch holds are unchanged.

### WORK-20261228-02 — Keep the whole request’s attempt count visible

[Count each attempted delivery once](../../RE_ENTRY.md#count-attempted-deliveries-across-filters) on the approval, summary and comparison. Reuse the existing count and share the explanation for overlapping receipts. Keep the SMTP limit explicit. No changes to counting queries or dispatch.

### WORK-20261228-01 — Help a reviewer find an attempt after a late receipt clears the list

[Follow the original attempt](../../RE_ENTRY.md#find-the-attempt-after-a-filter-clears) from an empty report filter. Point to the first page or the existing acceptance filter when available. Keep the full list accessible and warn against resending. No delivery or retry policy changed.

### WORK-20261227-07 — Check a later app revocation against one waiting broadcast

[Take the synthetic backup before the scheduler revokes the app](../human/UPGRADE_DRILL.md#check-sessions-and-waiting-broadcasts-before-reopening). Clear copied sessions, compare again and follow the workspace link after a fresh sign-in. A matching revocation still leaves the same schedule waiting. Check the reviewer’s withdrawal separately. This changes the drill only.

### WORK-20261227-06 — Identify the copy when revoking personal access

During [restore review](../human/UPGRADE_DRILL.md#review-access-and-outstanding-work-together), the list and empty state name personal tokens on this copy. The confirmation directs the member to check the original. Compare issue times there, then check the workspace’s request numbers and UTC times separately. Existing schedules and access rules are unchanged.

### WORK-20261227-05 — Show readers’ withdrawal scopes on the contact page

Group each [withdrawn topic](../../RE_ENTRY.md#check-which-addresses-a-withdrawal-covers) by the addresses it covers. Viewers can distinguish an earlier address request from one covering all of the contact’s emails. Keep the exact keys. Stack the channel and address on small screens so the permission link fits on one line. Delivery and permission rules are unchanged.

### WORK-20261227-04 — Explain failed results before submission in both delivery reports

[Reconcile the failed count with the attempt rate](../../RE_ENTRY.md#reconcile-failures-before-submission). Show the preparation count consistently in the summary, recipient report and comparison. Retain the complete failure list and existing retry requirements. Verified in Rails and four Chromium flows with synthetic data.

### WORK-20261227-03 — Hide permission entry for email addresses with an all-topic withdrawal

Hide the grant form where all marketing email has been withdrawn. [Verify the remaining controls](../../RE_ENTRY.md#check-permission-entry-after-an-all-email-withdrawal) for a single topic, a legacy address-only request and contact-wide withdrawal. Keep server enforcement and tracking revocation intact.

### WORK-20261227-02 — Show the exact withdrawn topic key next to the contact label

Keep the readable topic label and show its exact key so staff can distinguish a hyphen from an underscore. The [contact checks](../../RE_ENTRY.md#distinguish-withdrawn-topics-on-the-contact) cover same-label topics, address replacement, all-email withdrawals and browser layout.

### WORK-20261227-01 — Compare failure rates only across attempted deliveries

Exclude failures without attempts from the current and historical failure rates. Keep those failures visible in both local views and in the operational report. The [regression and browser checks](../../RE_ENTRY.md#compare-current-and-historical-failures) cover both languages, pooled rates and aggregate-only advice.

### WORK-20261226-21 — Link the withdrawal count to skipped recipients

[Find an earlier opt-out](../../RE_ENTRY.md#find-opt-outs-before-submission) from the report even when no one has unsubscribed through this broadcast. The shortcut opens the first page for the same request and disappears inside that filter. Delivery decisions and counts are unchanged.

### WORK-20261226-20 — Track the same two readers from approval to a late delivery receipt

[Reconcile the report in Chromium](../../RE_ENTRY.md#follow-two-readers-through-a-late-receipt). One reader opts out before submission. The other has one inconclusive attempt through a second scan, three failed refreshes and a mismatched notification. Two copies of a late acceptance and a later delivery update the same attempt. The sender and notifications are synthetic.

### WORK-20261226-19 — Reconcile the first letter from approval to recipient results

[The two-reader scenario](../../RE_ENTRY.md#reconcile-the-first-letter) covers withdrawal, timeout, wrong recipient, duplicate acceptance and a later delivery receipt. An approval screenshot cannot settle a submission. Link scheduled requests directly to their report, keep each render on one review policy read and recheck the rule on a manual retry.

Reproduced a missing completion hint after an earlier schedule suppressed the entire audience. [Committed delivery rows](../../RE_ENTRY.md#observe-committed-reviews) now decide completion even when a later eligibility check differs. Prior suppressions and attempts are unchanged.

Local synthetic verification on Ruby 4.0.10 used isolated SQLite and intercepted providers. The focused approval access, review events and marketing tests passed 61 tests and 1,203 assertions with seed 61226. Chromium passed `--first-broadcast`, `--retry-delivery`, `--held-broadcasts-independent` and `--approval`. The first flow uses a separate single-reader fixture. No live send, installation claim or release.

### WORK-20261226-18 — Verify an explicit retry after an equal-size audience change

[Replace one of three readers after a confirmed rejection](SES_QUALIFICATION.md#retry-after-a-segment-member-is-replaced). A departed reader keeps the original rejection. An eligible reader can receive one authorized retry. Neither scan adds the newcomer. The existing delivery behavior passed both cases with intercepted requests.

### WORK-20261226-17 — Verify consent after declining scheduling through the offline proxy

[Reconnect Python and Node](ASSISTED_DRAFTS.md#decline-scheduling-and-reconnect-through-the-packaged-proxy) only after the issuer and client confirm the refusal. Each consent request starts in a fresh browser session. Both SDKs passed on the original image. With seed 49552 the focused MCP and log checks passed 103 tests and 3,088 assertions. The full Rails suite passed 682 tests and 14,739 assertions. No production authorization behavior changed.

### WORK-20261226-16 — Keep explicit prefetches out of estimated email engagement

Count [declared prefetches](EMAIL_ENGAGEMENT.md#distinguish-prefetches-from-reader-clicks) as automated even after two seconds. [Verify the redirect and the report](../../RE_ENTRY.md#review-email-engagement) with delayed synthetic requests and a separate navigation on a retry. Tracking stays off by default.

### WORK-20261226-15 — Start a fresh consent request after declining scheduling in Node

[Reconnect the same TypeScript client](ASSISTED_DRAFTS.md#decline-scheduling-and-reconnect-with-the-typescript-sdk) after a separate user action. Both Chromium runs reused the registration and listener, cleared the earlier choice and issued only the requested submission permission. No application defaults changed.

### WORK-20261226-14 — Follow one queued broadcast across two processes

[Run the complete submission job](SES_QUALIFICATION.md#run-a-queued-broadcast-with-a-separate-writer) while another process writes withdrawals, signed receipts and sessions. Verify every approved position, a withdrawal just after commit and a new arrival through pause, restore review and resumption.

### WORK-20261226-13 — Match every local attempt to the original approved list

[Scan all pages of a synthetic broadcast](SES_QUALIFICATION.md#reconcile-every-position-in-the-approved-list). Keep each next-page withdrawal within the existing limits, then check each recipient, address version and attempt through the last row. Reject mismatched rows even when totals agree.

### WORK-20261226-12 — Reuse only an exact copy of the approved audience during one scan

[Compare the current approval and both stored columns](SES_QUALIFICATION.md#reuse-unchanged-audience-columns-during-a-scan) before reusing the decoded rows and personalization fingerprints. Check each reader’s eligibility again at claim and handoff. Exercise changes after commit, compare both run orders and record the limits of the timing results.

### WORK-20261226-11 — Follow the first 500 readers of one approval through ten pages

[Run ten pages with concurrent writes](SES_QUALIFICATION.md#check-ten-pages-with-next-page-withdrawals). Check the next 16 withdrawals on each of nine page boundaries, count committed writes separately from responses and report the final page without competitors. Keep all three shorter runs available.

### WORK-20261226-10 — Recheck the next 16 withdrawals while three request streams share a broadcast scan

[Measure the first page under concurrent writes](SES_QUALIFICATION.md#withdraw-next-page-permissions-during-a-scan). Keep each request’s write timing separate. Confirm all three write types in the database and check that the next 16 opt-outs suppress those exact deliveries without attempts. Leave the normal six phases and quiet page available.

### WORK-20261226-09 — Exercise separate TypeScript grants through the packaged HTTPS proxy

[Run the TypeScript client](ASSISTED_DRAFTS.md#use-the-typescript-sdk-through-the-packaged-proxy) for submission or scheduling alone, then swap it with the Python client around a human approval. Keep the original image and the three Python checks. Verify each application name, role and workspace in a fresh paused instance.

### WORK-20261226-08 — Check Docker storage separately before a Linux trial

[Read both storage figures](LOCAL_PREVIEW.md#read-both-storage-figures-before-transfer) before moving a kit. The source probe reports VFS copy costs, flags a full filesystem and marks a hidden Docker root as unchecked. No image or installation changed.

### WORK-20261226-07 — Recheck due work after a paused queue reopens

[Exercise the two holds in the packaged worker](UPGRADE_DRILL.md#check-withdrawals-and-expired-steps-after-a-backlog). Claim real scan jobs, enqueue 30 duplicates of each, then reopen with a withdrawal and an expired step. Both runs left one eligible broadcast claim and made zero transport calls. Scope and unconfirmed-attempt comparisons also passed under both holds.

### WORK-20261226-06 — Rehearse dispatch rollback in two installed Core images

[Run the same five checkpoints in disconnected containers](UPGRADE_DRILL.md#repeat-the-dispatch-drill-with-two-core-images). Verify the 50,000 background jobs, the incoming scan records and the two branches from the stopped upgrade. Both the packaged and source runs passed. Five focused tests also passed, including rejection of a substituted fallback checkpoint.

### WORK-20261226-05 — Carry pending dispatch scans across a restart and a fallback

[Verify five paused boots with the original and updated workers](UPGRADE_DRILL.md#carry-scan-jobs-across-a-stopped-upgrade). Check older unkeyed ticks, newer queue slots, an independent four-store restore and 50,000 unrelated jobs. The original worker used twice fails the upgrade control. Both complete source runs passed without delivery attempts.

### WORK-20261226-04 — Keep one waiting scan for each kind of dispatch

[Run the three recurring jobs against a backlog](SES_QUALIFICATION.md#check-all-three-dispatch-scans-under-load). Broadcast and sequence ticks now use the same claim-order check as submission, with separate slots. Check old unkeyed jobs, expiry, both holds and a withdrawal before the next tick. Existing schedules and sequence steps remain in the primary database. Upgrade workers together.

### WORK-20261226-03 — Pass a reviewed broadcast between Python and TypeScript clients

[Switch the author and scheduler SDKs](ASSISTED_DRAFTS.md#switch-the-author-and-scheduler-between-sdks) on four disposable hosts and repeat with fresh data. Both clients required a human decision. A same-size audience change invalidated the old preview. Repeating the schedule created one plan. Removing access preserved that plan until the reviewer withdrew approval. No delivery jobs or attempts.

### WORK-20261226-02 — Follow both TypeScript SDK choices through the browser

[Check the direct callback and a temporary role change](ASSISTED_DRAFTS.md#follow-the-typescript-sdk-redirect-through-chromium). Test submission and scheduling independently on a disposable host. The client declines another authorization after a viewer write is refused. Returning to editor restores only the original choice and the same suggestion. Python and Ruby regressions passed.

### WORK-20261226-01 — Reconnect a native TypeScript client without repeating consent or drafts

[Check the second connection](ASSISTED_DRAFTS.md#reconnect-the-typescript-sdk-with-the-original-grant) using the optional SDK and a disposable host. Both runs retained one grant and one suggestion across two connections. Submission and scheduling stayed off. The other workspace refused both tools. Ruby, Python, grant and scheduling checks passed. The client runs outside the application bundle.

### WORK-20261225-09 — Show changed personalization on the submitted audience

[Review saved changes by page](../../RE_ENTRY.md#compare-personalized-values-across-requests). A reader’s name can change without changing the template, audience, first sample or address versions. The bilingual comparison now counts matching contacts with changed values and links to the affected pages. It distinguishes different template fields from missing evidence. The approval and dispatch rules are unchanged.

### WORK-20261225-08 — Read only the fields used by the final review

[Check the inputs again under the write lock](SES_QUALIFICATION.md#recheck-the-rendered-inputs-under-the-write-lock). The new review still recomputes every personalized input and rejects stale copies. For 5,000 article readers this check used 10 queries instead of 20. Across two runs the mean longest write transaction during article submission fell from 1,103 to 759 ms. Some smaller cases took longer.

### WORK-20261225-07 — Measure a bilingual newsletter across the first batch boundary

[Run the longer article against both hosts](SES_QUALIFICATION.md#check-a-longer-personalized-newsletter). The 5,000-reader mean changed from 72.40 to 12.51 seconds. Each run also checks sampled copies and approval inputs after timing. All 216 competing requests committed. The benchmark changes only test files and documentation.

### WORK-20261225-06 — Inline letter styles once per personalized review

[Compare each reader’s copy and the cost of submitting for approval](SES_QUALIFICATION.md#measure-personalized-studio-letters-during-review). Review restores the original text nodes between readers and falls back to an independent render when necessary. In two 5,000-reader trials, the mean for a short studio letter fell from 29.99 to 3.63 seconds. The final locked check, delivery renderer and approved template revision are unchanged.

### WORK-20261225-05 — Read only the approved fields for unchanged personalized inputs

[Compare the first claim and the approval locks](SES_QUALIFICATION.md#recheck-personalized-inputs-before-the-first-attempt). Each batch still checks every contact and identity pair. A difference triggers the full eligibility check for that batch. All 14 focused checks and 658 suite tests passed, including a change beside a withdrawal and a second batch with a changed locale. Each build completed 18 isolated runs. No sender ran in the comparison.

### WORK-20261225-04 — Reuse unchanged audience digests within a submission scan

[Compare claims 3 through 50](SES_QUALIFICATION.md#measure-later-claims-in-one-submission-scan). The worker keeps one pair of digests and checks the latest stored values in full. Permission still comes from a fresh read. In nine synthetic cases 432 later claims took about 30% less time in total. The first claims were slower. All 23 focused tests and both browser flows passed.

### WORK-20261225-03 — Let a withdrawal commit during the final broadcast check

[Read the grant on a deferred snapshot](SES_QUALIFICATION.md#include-the-last-permission-check) and check again under the writer lock if another connection committed. The two 9-case runs each wrote all 162 expected changes. Three additional controls cover a quiet read, a withdrawal during the read and an unrelated write. The 13 focused tests passed with 154 assertions.

### WORK-20261225-02 — Recheck permission before handing off a saved marketing attempt

[Seven changes after commit](SES_QUALIFICATION.md#check-permission-after-the-attempt-commits) held the affected messages without replay. The unaffected reader was submitted once. [Sequence checks](SEQUENCES.md#check-a-step-after-its-attempt-is-saved) covered withdrawal and lost retry authority. The focused suite passed 10 tests and 134 assertions using intercepted requests.

### WORK-20261225-01 — Exercise separate SDK grants and a human decision in the packaged application

[Run the team check and both individual choices](ASSISTED_DRAFTS.md#submit-and-schedule-through-the-packaged-proxy). Two applications, three browser users and a separate overdue request verified a single saved schedule and its withdrawal. Six source browser checks passed. This adds test tools only.

### WORK-20261224-27 — Default joint Core and Pro work to RelayMill Cloud

The [joint development instructions](../../AGENTS.md#joint-core-and-pro-development) cover revision checks, dependency reuse and isolated host tests. Both repositories use the same instructions. Checked the links and Bash syntax against the published workflow. This change affects documentation only.

### WORK-20261224-26 — Verify both withdrawals in the browser after SDK scheduling

[Revoke scheduling access and withdraw approval separately](ASSISTED_DRAFTS.md#withdraw-access-and-approval-by-keyboard). Four paused runs checked the saved time from the draft through both decisions. Both concurrency controls and 99 MCP tests passed. No change to grants or dispatch behavior.

### WORK-20261224-25 — Identify blocked schedules in the broadcast guide

[Check the original request and time](UPGRADE_DRILL.md#check-saved-schedules-against-the-current-review-rule) after a workspace requires independent approval. The [return link from MCP access](ASSISTED_DRAFTS.md#check-saved-schedules-after-revoking-access) now describes saved schedules. The guide initially omitted two warnings. Passed 24 focused tests with 666 assertions, five loopback browser flows and 642 Rails tests with 14,167 assertions. Approval and delivery behavior are unchanged.

### WORK-20261224-24 — Check two successive ticks with a continuous backlog

[Replace each 50-row page with another](SES_QUALIFICATION.md#repeat-the-scan-with-a-steady-stream-of-new-pages). Exercise Solid Queue and SQLite at 500, 2,000 and 5,000 initial deliveries. Verify each ordered ID once and check that the second tick drains only arrivals. The earlier scan visited 1,000 in the first 500-row case. Six scan tests with 120 assertions and 127 grouped tests with 2,267 assertions passed. The volume check substitutes a local sink for submissions.

### WORK-20261224-23 — Bound a submission scan while other broadcasts arrive

[Check the last delivery ID for a scan](SES_QUALIFICATION.md#when-another-broadcast-starts-during-a-scan). A recurring job finishes the pages already in range. A later tick checks new deliveries using current consent. Reproduced 53 submissions instead of 51. Four backlog tests with 76 assertions, five ownership tests with 89 assertions, 640 Rails tests with 14,102 assertions and three Chromium flows passed. Synthetic mail only.

### WORK-20261224-22 — Include missing independent decisions in the workspace reminder

[Follow the inactive schedule count to individual results](../../RE_ENTRY.md#find-inactive-email-schedules). The current reviewer rule now applies to home counts and filtered history for the latest stopped schedule or incomplete submission. A past decision and the pending queue stay unchanged. Nine workspace review tests passed 272 assertions. All 639 Rails tests with 14,081 assertions and four Chromium flows passed with synthetic data, including 11 results reachable by keyboard at 360 px. No provider traffic.

### WORK-20261224-21 — Explain why an earlier approval cannot authorize a broadcast

[Check the broadcast list, history and refreshed summary](../../RE_ENTRY.md#recognize-an-approval-without-an-independent-reviewer). A missing independent decision now flags the original request when the workspace rule requires it. The page keeps the original decision and actual outcomes. Three focused tests passed 82 assertions, including a failed rule lookup and a page of 50. All 638 Rails tests with 14,034 assertions and five loopback Chromium flows passed. No change to approval rights or dispatch.

### WORK-20261224-20 — Trace provider acceptance to individual recipients

[Find recipients accepted at least once](SES_QUALIFICATION.md#find-every-recipient-accepted-at-least-once). SMTP and SES now use the same delivery records for the count and the list. Later receipts, retries and opt-outs stay visible. Signing in and confirming a workspace change preserves the filter. Passed 635 Rails tests with 13,952 assertions and three loopback Chromium flows. No external delivery.

### WORK-20261224-19 — Decline a native app request and reconnect explicitly

[Retry from the same SDK process](ASSISTED_DRAFTS.md#decline-and-reconnect-in-one-sdk-process). On two fresh hosts the client kept its registration after denial and waited for a new user action. Only the second request exchanged a code. The grant allowed submission alone. Rechecked five other Python modes and four Ruby modes on loopback.

### WORK-20261224-18 — Explain how to reconnect after an interrupted consent

[Review an interrupted browser request](ASSISTED_DRAFTS.md#reconnect-after-an-interrupted-request). Explained the five-minute decision window, changed permissions and how to restart in the app. Checked English and Chinese at four widths, four SDK flows and all 633 Rails tests with 13,888 assertions. The grant lifetime and the optional permissions are unchanged.

### WORK-20261224-17 — Read a bilingual studio letter after SMTP transport

[Check the message received on loopback](SES_QUALIFICATION.md#read-the-letter-after-smtp-transport). A separate MIME parser verifies the subject, selected address, both body parts and one-click headers before an offline browser checks the message at four widths. Verified 187 delivery, sequence and channel tests.

### WORK-20261224-16 — Return to the first page without clearing a delivery filter

[Refresh a filtered report after a result moves](../../RE_ENTRY.md#review-delivery-results). Later pages now offer a direct route back to the first matching recipients, even when no rows remain on the current page. Verified 629 tests and three Chromium flows including keyboard navigation in English and Chinese.

### WORK-20261224-15 — Distinguish scheduler access from approval in both SDK workflows

[Recheck an existing schedule after two withdrawals](ASSISTED_DRAFTS.md#withdraw-access-and-then-approval). Both Python SDK workflows now check the due list after the scheduler revokes app access and again after the reviewer revokes approval. Repeated both workflows and checked the concurrent and team browser controls on loopback.

### WORK-20261224-14 — Explain why a pending suggestion can no longer be saved

[Review suggestions after access changes](ASSISTED_DRAFTS.md#check-a-suggestion-after-access-changes). An expired or revoked MCP grant leaves its pending suggestions readable and discardable. Confirming from an old tab shows the current list with an explanation. Verified 629 tests, both drafting and consent in Chromium, and three Python SDK checks.

### WORK-20261224-13 — Report the retry recorded just before a dispatch hold

[Review the original refusal and the new uncertain attempt](../../RE_ENTRY.md#authorize-one-retry). Broadcast and sequence reports now acknowledge the saved attempt when a hold prevents the provider call. A stale form cannot repeat it. Verified 628 tests and seven Chromium flows using synthetic accounts.

### WORK-20261224-12 — Keep verified email links working when measurement writes fail

[Reproduce both SQLite failures](../../RE_ENTRY.md#review-email-engagement). A failed statistics transaction leaves verified destinations and pixel responses available. Invalid destinations remain blocked. Passed 626 Rails tests with 13,667 assertions and three Chromium flows.

### WORK-20261224-11 — Require a fresh SDK preview after a segment member changes

[Check the same count with a different reader](ASSISTED_DRAFTS.md#replace-a-segment-member-between-sdk-previews). Replayed both official Python clients with independent human approval in Chromium. Two runs passed alongside the original confirmation checks and 96 Rails tests. No delivery or live client.

### WORK-20261224-10 — Keep status and stop available with incomplete startup settings

[Check both maintenance commands](LOCAL_PREVIEW.md#inspect-or-stop-a-preview-with-incomplete-startup-settings). Both retain the local engine and project checks. Verified eight installer groups, 22 host checks and offline Compose parsing. No live services changed.

### WORK-20261224-09 — Recheck Compose project ownership during local setup

[Verify the original directory before continuing](LOCAL_PREVIEW.md#check-the-project-directory-during-reinstall). The installer checks again before changing a running preview, preparing stores, starting services and bootstrapping. Seven simulated installer groups and 22 host checks passed.

### WORK-20261224-08 — Respect browser language preferences on unsubscribe links

[Check the reader’s language choice](../../RE_ENTRY.md#topic-unsubscribe-links). Weighted preferences select the supported language and the explicit switch still takes precedence. Chromium verified both confirmation steps. Passed 624 Rails tests with 13,636 assertions and no skips.

### WORK-20261224-07 — Check for a Linux loopback conflict before creating preview storage

[Check port reuse and the manual fallback](LOCAL_PREVIEW.md#check-a-busy-address-before-first-use). The optional probe closes before Docker runs. Verified six installer groups and 22 host checks with command doubles. No hosted preview or deployment.

### WORK-20261224-06 — Keep segment previews consistent while contacts change

[Check both preview snapshots](../../RE_ENTRY.md#build-a-dynamic-contact-segment). A contact can leave while the sample loads and a reader can opt out during a draft check. Submission still verifies current permission. Passed three browser flows and 622 Rails tests with 13,557 assertions. No live traffic.

### WORK-20261224-05 — Allow late receipts during delivery reports and post-send comparisons

[Reproduce the overlapping receipt](../../RE_ENTRY.md#review-delivery-results). Both pages hold a consistent read without reserving the SQLite writer. Verified refresh, four browser flows and 620 Rails tests with 13,543 assertions. Synthetic feedback only.

### WORK-20261224-04 — Exercise submission and scheduling from separate Python SDK clients

[Run both actions with an independent browser reviewer](ASSISTED_DRAFTS.md#submit-and-schedule-with-two-independent-sdk-clients). Both loopback runs checked the author, approver and scheduler separately. Repeated calls produced one future schedule. Eight existing host modes and 96 MCP tests passed. The source check leaves dispatch paused and adds no product permissions.

### WORK-20261224-03 — Check a one-click withdrawal from a reconstructed SES message

[Reconstruct an intercepted SDK request](SES_QUALIFICATION.md#check-a-synthetic-ses-mailbox), verify both MIME parts and follow the header link twice while another copy is queued. Checked topic scope and suppression with the SMTP and SES receiver options enabled. The full Rails run passed 618 tests and 13,521 assertions. No live signing, external send or provider access.

### WORK-20261224-02 — Verify late SES feedback through an SNS certificate change

[Exercise the original signer, overlap and retirement](SES_QUALIFICATION.md#rehearse-sns-certificate-rotation) with a timed-out submission. Checked deduplication, attribution and suppression without another send. Passed 164 channel tests and the Rails suite of 617 tests with 13,490 assertions. Only fixtures, tests and evidence changed.

### WORK-20261224-01 — Stop SES preflight when a hold starts or the saved sender changes

[Repeat the interrupted checks](SES_QUALIFICATION.md#stop-a-preflight-between-ses-reads). Recheck the saved sender and both holds before each provider read and before returning a report or identity preview. The channel tests passed 157 cases. The Rails suite passed 616 tests and 13,468 assertions with synthetic fixtures. No live provider access.

### WORK-20261223-25 — Verify two offline builds of the review controls

[Check the archive and images](LOCAL_PREVIEW.md#verify-the-review-controls-build). Two clean Linux amd64 builds from `b5e3fc223c66` matched byte for byte. Verified 357 committed files, 23 generated public files, both image IDs and recovery of the archive from a retained delta. No release or deployment.

### WORK-20261223-24 — Align review actions and keyboard focus on broadcasts and sequences

[Check the review controls](../../RE_ENTRY.md#check-the-review-controls). Six synthetic browser flows passed with the same UI and browser checks, including both languages and eleven native 200% layout checks on isolated static copies. Kept zoom diagnostics separate from the first-use output. The first Ruby run exposed two stale assertions. Updated the paused email heading and required the token receipt to explain future schedules, human confirmation and existing registrations. All 58 top-level Ruby test files then passed with seed 61278, 610 tests, 13368 assertions and no skips. The log check covered 309 synthetic values across 28 categories.

### WORK-20261223-23 — Enforce an optional independent broadcast reviewer policy

[Check independent decisions](../../RE_ENTRY.md#verify-independent-broadcast-decisions) without changing the default reviewer rule. Preserve earlier evidence and the revocation path. Verified 210 tests with 4,462 assertions and the synthetic log check.

### WORK-20261223-22 — Separate current channel records from the email schedule summary

[Read the paused guide](../../RE_ENTRY.md#check-other-channels-while-dispatch-is-paused). Show visible workspace counts and mark incomplete information. Verified 57 tests with 1,342 assertions, the guide browser and the synthetic log check.

### WORK-20261223-21 — Confirm the approved time and audience for every web schedule

[Confirm both audience modes](../../RE_ENTRY.md#schedule-an-approved-contact-broadcast) within five minutes. Show UTC and local time and recheck if the approved time has arrived. The [agent](ASSISTED_DRAFTS.md#check-scheduling-in-the-isolated-mcp-candidate) refers new elapsed registrations to a human. Verified 186 tests, 3,385 assertions, three browser flows including Shanghai time, and the synthetic log check.

### WORK-20261223-20 — Compare a request with the previous approved email audience

[Check the workspace, settings and saved recipients](../../RE_ENTRY.md#compare-an-email-approval). Show additions, removals, identity and address version changes, incomplete evidence and a paged snapshot. Verified 62 tests with 1,079 assertions, the first broadcast, approval and marketing browser flows and the log check.

### WORK-20261223-19 — Preview the eligible audience and identify a broken personalized subject

[Review an actual selection or an explicitly marked example](../../RE_ENTRY.md#preview-an-eligible-reader). The web error links the relevant contact, while the agent response remains generic. Verified 178 tests with 3,211 assertions, draft and approval browsers and the synthetic log check.

### WORK-20261223-18 — Link visible pending work from the workspace home page

[Count pending reviews](../../RE_ENTRY.md#count-visible-pending-reviews) across the host and participating campaign adapters. Keep totals separate from decision rights. Verified 65 tests and 1,444 assertions, plus guide, first broadcast and approval browsers. A failed count cannot produce a zero total.

### WORK-20261223-17 — Show review and submission status in the email broadcast list

[Check both languages and a full page](../../RE_ENTRY.md#read-the-email-broadcast-list). Show a later withdrawal alongside started results and keep unknown outcomes visible. Verified 43 tests with 1,031 assertions and seven browser checks. The draft test now selects the exact consent topic label after the addition of a separate withdrawal field.

### WORK-20261223-16 — Hold a switch on outstanding invitations or different staff evidence

[Compare stopped copies](UPGRADE_DRILL.md#check-invitations-and-staff-withdrawals-on-stopped-copies) before granting access or resuming delivery. Checked unrevoked codes, different local withdrawal IDs, changed staff attribution and missing migrated tables. All 33 comparison tests passed with 1,062 assertions. No snapshot changes or live switch.

### WORK-20261223-15 — Record a reader's email opt-out with the staff source

[Review one topic or all marketing email](../../RE_ENTRY.md#record-an-email-opt-out-received-by-staff) for the selected contact. Capture the source and staff ID in the withdrawal transaction. Verified 167 tests, then 91 overlapping checks with cancellation and rollback cases. The Chinese keyboard exercise verified two email addresses without affecting the other channel. Tested primary migration reversal and reapplication on an empty table.

### WORK-20261223-14 — Confirm an authorized workspace change on a review link

[Open the original review](../../RE_ENTRY.md#open-a-review-link-in-another-workspace) after sign-in. Revalidate the selected link on confirmation and leave other requests closed. Verified 89 tests with 2,093 assertions, plus the guide and first broadcast browser flows. An intermittent 404 for the previous workspace led to a hover regression check and a stop to prefetching home navigation links.

### WORK-20261223-13 — Invite one workspace member without sending mail

[Issue, accept and revoke an invitation](../../RE_ENTRY.md#invite-a-workspace-member) separately from approval rights. The first broadcast browser exercise now provisions the viewer through both accounts in the UI. Verified 104 tests and 2,012 assertions, plus migration reversal on an empty table and a refusal with invitation history. The recovery copy invalidates outstanding invitations without changing the source.

### WORK-20261223-12 — Manage approval rights from the workspace

[Check grants and removals](../../RE_ENTRY.md#manage-approval-rights) for the operator and a viewer, including conflicts and audit rollback. Verified 81 tests with 1,733 assertions and the first broadcast and guide browser checks. The first broadcast still uses a fixture for joining the workspace. The audit events are stored in the primary database.

### WORK-20261223-11 — Link inactive email schedules from the workspace home page

[Follow the reminder to the original approval](../../RE_ENTRY.md#find-inactive-email-schedules). A later review retires the reminder. Revoking approval after full acceptance does not create an incomplete submission. Verified the link in the browser and both languages across 70 tests with 1,274 assertions.

### WORK-20261223-10 — Coalesce recurring email submission scans

[Check duplicate ticks, lease expiry and legacy claims](SES_QUALIFICATION.md#check-overlapping-submission-scans). The earliest active queue claim scans the primary store. The worker retains the original per-delivery checks and honors both holds. All 523 tests passed with 11,684 assertions across 51 top-level files. No external requests were authorized.

### WORK-20261223-09 — Warn before cancelling a schedule and show partial submissions

[Check the approval, editor and delivery report](../../RE_ENTRY.md#edit-a-scheduled-broadcast-and-check-partial-results). The first regression exposed a false cancellation when the browser hid fractional seconds. The corrected form preserves the stored time and line endings. Changed saves require the displayed approval number. Both reports distinguish incomplete submission from a fully submitted list. 190 checks and four browser flows passed with synthetic data.

### WORK-20261223-08 — Render review candidates before acquiring the writer

Rebuild the audience, inputs, sender and authorization under the lock before saving or returning a review. [Web and MCP changes during rendering](SES_QUALIFICATION.md#change-a-draft-during-rendering) passed in a 193-test run. The [repeat contention check](SES_QUALIFICATION.md#render-before-acquiring-the-writer) recorded 54 successful withdrawals, 54 receipts and 54 logins. Large personalized letters can still take tens of seconds.

### WORK-20261223-07 — Read frozen recipient permissions in batches

[Reproduce the nine contention cases](SES_QUALIFICATION.md#measure-broadcast-write-contention) and [check the 501st reader](SES_QUALIFICATION.md#batched-eligibility). Registration and the due scan now read up to 500 selected identities at a time. The 5,000-reader fixed case passed with three concurrent writers. All 161 regression checks passed across two runs. Large personalized letters remain a separate check.

### WORK-20261223-06 — Freeze the broadcast audience after the first persisted attempt

[Check eligibility and delivery results](SES_QUALIFICATION.md#check-the-first-persisted-broadcast-attempt) before and after an attempt. On the previous implementation five of six focused cases failed. The updated [acceptance checks](../agent/06_ACCEPTANCE_MATRIX.md) passed across 161 tests and 2,754 assertions. A withdrawal takes priority over changed personal inputs. No live provider was used.

### WORK-20261223-05 — Register the approved delivery and access requirements

[Read the amendment](../../SPEC_BASELINE.md#registered-amendment-of-2026-12-23) and [verify the decision boundaries](../agent/05_SPEC_DELTA_PROTOCOL.md#delivery-and-access-decisions). This records product intent only.

### WORK-20261223-04 — Check the rendered email before requesting approval

[Verify a fixed draft and a personalized audience](../../RE_ENTRY.md#check-email-content-before-submitting-for-approval). The web form explains how to repair the draft. MCP returns a generic refusal. A failed request keeps the previous review and its original freshness checks.

### WORK-20261223-03 — Check the rendered subject and message before offering a test copy

[Review the content checks](../../RE_ENTRY.md#check-the-rendered-test-copy) and [repeat the operator preview](../../RE_ENTRY.md#review-a-test-copy-before-sending). Both previews and direct submissions explain how to correct the saved draft. The test prefix cannot supply a missing subject.

### WORK-20261223-02 — Verify the saved broadcast IDs in the offline image

[Compare the two Core builds](LOCAL_PREVIEW.md#verify-the-reference-panel-build) and [check both reference panels](ASSISTED_DRAFTS.md#check-the-ids-in-the-offline-image) in a disconnected container and offline Chromium. No user installation or credentials are required.

### WORK-20261223-01 — Show saved broadcast IDs for the permitted MCP operation

[Find submission IDs on a saved draft and scheduling IDs on an approved request](ASSISTED_DRAFTS.md#find-the-ids-for-a-saved-broadcast). [Check independent grants, human review and editing at narrow widths](ASSISTED_DRAFTS.md#verify-the-saved-broadcast-ids). Existing authorization choices and tool behavior are unchanged.

### WORK-20261222-04 — Verify scheduling alone in a native SDK session

[Compare both choices through consent, role changes and revocation](ASSISTED_DRAFTS.md#check-scheduling-alone-in-one-sdk-session). Repeat [both choices in the packaged application](ASSISTED_DRAFTS.md#check-scheduling-through-the-packaged-proxy) with dispatch paused. The test never calls the scheduling tool.

### WORK-20261222-03 — Check the packaged access message after reopening the preview

[Compare the two builds and repeat the access check](LOCAL_PREVIEW.md#check-the-connection-instructions-after-a-restart). The original operator could still sign in and the setup route remained closed.

### WORK-20261222-02 — Explain when to start OAuth or use a personal token

[Choose the connection method](ASSISTED_DRAFTS.md#choose-how-to-connect) in the selected workspace. [Compare both languages with discovery and restore review](ASSISTED_DRAFTS.md#check-the-connection-instructions). Existing permissions and issuer settings are unchanged.

### WORK-20261222-01 — Follow the same SDK authorization through the packaged proxy

[Run the Python client and Chromium against the paired images](ASSISTED_DRAFTS.md#complete-one-sdk-callback-through-the-packaged-proxy). The selected workspace, permitted tools, role changes and revocation were checked in one disposable boot.

### WORK-20261221-09 — Separate the offline consent checks from container setup

[Repeat the image comparison](ASSISTED_DRAFTS.md#verify-workspace-choices-in-the-offline-image) using the same entry point. The probe checks its environment before loading Rails. Chromium receives stripped pages and public assets and returns the selected form values.

### WORK-20261221-08 — Change workspaces during a native SDK request

[Follow the browser back to the Python listener](ASSISTED_DRAFTS.md#follow-an-sdk-redirect-through-chromium). Three isolated runs verified the selected workspace, four tools, role changes and reconciliation of a later revocation on an isolated copy. The earlier page kept both choices.

### WORK-20261221-07 — Verify workspace choices using the packaged consent form

[Exercise the compiled application in offline Chromium](ASSISTED_DRAFTS.md#verify-workspace-choices-in-the-offline-image) and apply its form choices to fresh native requests. Both grants were limited to the selected workspace and operation. Both were revoked.

### WORK-20261221-06 — Verify compiled files referenced by each offline preview

[Check both manifests against the packaged files](LOCAL_PREVIEW.md#check-the-compiled-files-before-opening-an-offline-preview). Independent builds matched. Repeat the local installation, guide and schedule checks with the recorded application image.

### WORK-20261221-05 — Clear optional email operations when the consent workspace changes

[Check the two-workspace flow in both languages](ASSISTED_DRAFTS.md#change-workspaces-before-allowing-access). The preview returns to the requested base tools, and the member can choose submission and scheduling independently for the new workspace.

### WORK-20261221-04 — Verify cache policy while returning to an approved schedule

[Check the guide, access list and waiting delivery](LOCAL_PREVIEW.md#check-cache-policy-with-an-approved-schedule) on the rebuilt image. The older control failed the storage check. The updated image preserved the viewer's account language, the schedule and both withdrawal scopes under each hold.

### WORK-20261221-03 — Check the guide in a reopened offline image

[Compare both builds and repeat the language switch](LOCAL_PREVIEW.md#verify-the-guide-language-after-reopening-the-image). Two synthetic accounts followed the links to access review and back to schedules after a second database preparation. The original account languages persisted under both holds.

### WORK-20261221-02 — Prevent HTTP storage of the MCP access list

[Open access from the workspace and the restored guide](UPGRADE_DRILL.md#check-cache-control-on-the-access-page). The page now sends `no-store` for each account, including after role changes. Both browser paths passed in two languages. Token issuance and operation choices were unchanged.

### WORK-20261221-01 — Explain which language opens after a temporary guide switch

[Check the notice and keyboard return](UPGRADE_DRILL.md#check-the-language-before-leaving-the-guide). Access checks and delivery reports still use the saved account language. The guide identifies it when the temporary choice differs.

### WORK-20261220-07 — Rebuild the offline kit and verify restored schedules and withdrawals

[Run the disconnected checks and local restart](LOCAL_PREVIEW.md#check-restored-navigation-and-withdrawals-in-the-offline-image). The same scheduled broadcast remained visible under both holds. A tracking change alone left withdrawal scopes unchanged. The later topic withdrawal appeared once on each affected scope.

### WORK-20261220-06 — Keep waiting schedules reachable during restore review

[Follow the review links](UPGRADE_DRILL.md#review-access-and-outstanding-work-together) even when no scheduling grant appears. The guide links to this member's access warning and the workspace's outstanding broadcast and sequence reports. Reviewing them leaves approval and delivery state intact.

### WORK-20261220-05 — Distinguish later withdrawals from reassigned row IDs

[Compare stopped copies by address and contact](UPGRADE_DRILL.md#compare-withdrawal-scopes-after-replay). The optional report shows which side lacks a decision and checks block reasons on matching targets. Row differences still hold the switch.

### WORK-20261220-04 — Rebuild the paused trial kit and check the loaded image

[Compare two packages and verify dispatch holds](LOCAL_PREVIEW.md#verify-the-paused-local-kit). All six disconnected comparisons passed. The browser reopened the original contact after installation from this archive. Web and worker stayed paused.

### WORK-20261220-03 — Keep the local preview paused through a restart

[Check the resolved configuration and running services](LOCAL_PREVIEW.md#check-the-local-dispatch-pause). A new shell and an explicit zero both leave local web and worker paused. The encrypted contact survived reinstallation.

### WORK-20261220-02 — Reopen a held schedule after separate consent changes in the image

[Rebuild and compare the stopped snapshots](LOCAL_PREVIEW.md#distinguish-tracking-revocation-from-a-topic-withdrawal). Revoking tracking and opting out of a topic affected separate readers. Neither comparison changed the copies.

### WORK-20261220-01 — Compare recipient consent and deletions on stopped copies

[Include consent metadata with withdrawals](UPGRADE_DRILL.md#compare-recipient-consent-after-a-snapshot). A tracking revocation alone held the switch. The command reports counts and leaves both snapshots intact.

### WORK-20261219-23 — Stop recurring scans and roll back an interrupted sequence refresh

[Pause each worker during its scan](SEQUENCES.md#stop-a-recurring-scan-during-a-hold). Check one unknown step, a withdrawal, pending schedules and the period boundary before resuming.

### WORK-20261219-22 — Check for withdrawals before a held schedule makes its first claim

[Run the offline image checks](LOCAL_PREVIEW.md#check-for-a-withdrawal-before-the-first-delivery). Two builds matched. Adding suppressions detected a repeated topic unsubscribe that the delivery records alone could not show. Both hold settings preserved the snapshots.

### WORK-20261219-21 — Keep identity limit tests in one minute

[Check the shared registration and recovery budget](../../RE_ENTRY.md#check-public-request-limits) under a controlled test clock. Both workflows require the expected wait header as well as a throttled response.

### WORK-20261219-20 — Explain block and withdrawal changes on stopped copies

[Read the three additional counts](UPGRADE_DRILL.md#explain-changes-to-blocks-and-withdrawals) when comparing delivery details and suppression records together. Different write times still require review. A simultaneous decision change takes precedence.

### WORK-20261219-19 — Compare withdrawals on stopped primary copies

[Check address blocks and both withdrawal scopes](UPGRADE_DRILL.md#compare-withdrawals-and-address-blocks) before resuming delivery. The optional check retains the hold on either side and reports aggregate differences without printing addresses, digests, contacts or topics.

### WORK-20261219-18 — Explain changed delivery rows on stopped copies

[Compare aggregate counts](UPGRADE_DRILL.md#explain-changed-delivery-rows) for changed status, update time alone and other fields. A difference in update time still holds the switch. Existing reports keep their format when the option is absent.

### WORK-20261219-17 — Find unresolved sequence email in a paused workspace

[Open the recorded step](UPGRADE_DRILL.md#review-sequence-email-in-the-paused-workspace) even if its enrollment has stopped. The guide shows current claims and unconfirmed outcomes separately from broadcasts. The existing sequence review retains its role checks.

### WORK-20261219-16 — Verify the delivery comparison inside a rebuilt application image

[Rebuild and compare the two stopped snapshots](LOCAL_PREVIEW.md#compare-delivery-history-inside-a-disconnected-image). An interrupted insert left a waiting claim. An interrupted submission after commit kept one unconfirmed result through restart.

### WORK-20261219-15 — Find outstanding broadcasts in a paused workspace

[Review waiting claims and unconfirmed results](UPGRADE_DRILL.md#find-started-broadcasts-in-the-paused-workspace) even when the schedule list is empty. Report links show current counts per approval in the selected workspace. The local support note stays free of identifiers.

### WORK-20261219-14 — Compare started email on two stopped copies

[Check delivery history before switching](UPGRADE_DRILL.md#compare-started-email-before-switching). The optional delivery review includes access, restored sessions and scheduled broadcasts. Pending claims and unconfirmed results hold the switch even on matching copies.

### WORK-20261219-13 — Explain earlier studio letter approvals before scheduling or retrying

[Review a broadcast after a layout change](SES_QUALIFICATION.md#review-a-broadcast-after-a-layout-change). Keep the original refusal visible on refresh. Reading an earlier approval does not change the stored decision or grant new permissions.

### WORK-20261219-12 — Wrap long code and postal addresses in studio letters

[Recheck email width and approvals across layout changes](SES_QUALIFICATION.md#check-the-studio-letter-at-narrow-widths). The original message text, indentation and opt-out target are preserved. Review pending studio letters before upgrading.

### WORK-20261219-11 — Explain why a recorded attempt can still be unconfirmed

[Check the status and recipient filter in both languages](SES_QUALIFICATION.md#review-a-recorded-attempt-after-an-interruption). Keep the original evidence visible and explain what happens when dispatch resumes.

### WORK-20261219-10 — Reopen held attempts in a rebuilt offline image

[Compare the builds and run both checks](LOCAL_PREVIEW.md#reopen-an-uncertain-attempt-without-replaying-it). The extended test follows a withdrawal, a rolled-back attempt and a committed unknown across five application processes per hold.

### WORK-20261219-09 — Stop sending when a hold starts while recording an attempt

[Exercise the two transaction boundaries](SES_QUALIFICATION.md#hold-a-message-while-recording-the-attempt) with a broadcast, an explicit retry and a sequence. Preserve the original claim or rejection before commit and keep any committed unknown out of the submission queue.

### WORK-20261219-08 — Verify held schedules across two application boots

[Check the Linux archive and both holds](LOCAL_PREVIEW.md#reopen-a-held-schedule-in-the-application-image) in disposable containers. A reader withdrew between the hold and restart in each case. Repeated scheduling prepared only the remaining reader.

### WORK-20261219-07 — Preserve a pending schedule when a hold starts during audience checks

[Check dispatch pause and restore review](SES_QUALIFICATION.md#hold-a-due-schedule-during-the-audience-check) after the worker has begun verifying permissions. The next eligible scan checks the audience again and respects an intervening unsubscribe.

### WORK-20261219-06 — Identify missing events in the SES preflight

[Review enabled routes to the configured topic](SES_QUALIFICATION.md#identify-missing-sns-events) in both languages. Check missing events separately from an inconclusive response. Sending and account permissions are unchanged.

### WORK-20261219-05 — Verify the Linux image against the stopped source checks

[Check the two archive builds and five offline comparisons](LOCAL_PREVIEW.md#verify-the-offline-access-comparison). The same approved schedule remained after access revocation. No services were started.

### WORK-20261219-04 — Include the stopped comparison in the runtime tree

[Compare the source and standalone executable](UPGRADE_DRILL.md#run-the-comparison-in-an-offline-image). The existing command now points at the same file shipped under the runtime directory.

### WORK-20261219-03 — Check restored sign-ins and waiting broadcasts before switching

[Compare the stopped copies](UPGRADE_DRILL.md#check-sessions-and-waiting-broadcasts-before-reopening) before sign-in. Hold any carried session and review every waiting broadcast independently of application access.

### WORK-20261219-02 — Compare separate access decisions after SDK sessions

[Reproduce the three snapshot comparisons](UPGRADE_DRILL.md#compare-separate-decisions-after-an-sdk-session) with each SDK path. Keep the source unchanged when a personal grant has been revoked only on the review copy.

### WORK-20261219-01 — Compare stopped MCP access metadata before switching copies

[Check two primary snapshots](UPGRADE_DRILL.md#compare-access-metadata-before-switching-copies) without starting the application or changing access. [Reproduce the fallback comparison](UPGRADE_DRILL.md#reproduce-the-stopped-comparison) and keep dispatch paused while reconciling the remaining decisions.

### WORK-20261218-18 — Check grant times across upgrade and fallback

[Compare the original OAuth issue time with the later local record](UPGRADE_DRILL.md#compare-existing-grant-times-after-an-upgrade) on source and two pinned images. Both languages showed the earlier time. The fallback copy needed the later native revocation and sign-out applied again.

### WORK-20261218-17 — Compare two builds of the grant identification preview

[Check the Linux amd64 preview](LOCAL_PREVIEW.md#grant-identification-build--2026-12-18) against its committed runtime files and generated assets. Both archives matched, including the installer and image digests.

### WORK-20261218-16 — Identify grants before revoking access

[Compare personal and OAuth grants](ASSISTED_DRAFTS.md#identify-a-grant-before-revoking-it) by source, token number and UTC times. During restore review the list explains when hidden grants may resume. The change preserves current permissions, expiry and revocation behavior.

### WORK-20261218-15 — Rebuild the retry report preview twice

[Check the Linux amd64 preview](LOCAL_PREVIEW.md#retry-report-build--2026-12-18) against its committed runtime files and generated assets. Both archives matched, including the installer and image digests.

### WORK-20261218-14 — Find recipients with retries from the delivery summary

[Review retries in the original history](SMTP_QUALIFICATION.md#find-recipients-with-retries) across SES and SMTP. The count covers distinct deliveries in one approval and the filter keeps all attempts together. Checked a second page, viewer access, paused reports and keyboard refresh.

### WORK-20261218-13 — Check the complete loopback message against a synthetic relay signature

[Qualify broadcast and sequence messages](SMTP_QUALIFICATION.md#check-synthetic-dkim-on-loopback-smtp) from captured SMTP DATA. Changed links, changed bodies and both operator messages failed qualification. The check leaves sender settings unchanged.

### WORK-20261218-12 — Verify membership fallback across two application images

[Compare the archive and image digests](LOCAL_PREVIEW.md#membership-fallback-build--2026-12-18) and [repeat the four-store checks](UPGRADE_DRILL.md#repeat-with-two-isolated-application-images). Ten offline boots covered the role change, removal and rejoining, separate revocation and explicit reconciliation.

### WORK-20261218-11 — Check membership changes after a four-store fallback

[Compare a role change with removal and rejoining](UPGRADE_DRILL.md#reconcile-membership-changes-on-fallback) for one account in two workspaces. The older snapshot retained both editor memberships until explicit reconciliation. Restarting the upgraded and fallback copies preserved the restrictions.

### WORK-20261218-10 — Distinguish personal and native access during restore review

[Read the restored access warning](ASSISTED_DRAFTS.md#review-mcp-access-on-a-restored-copy) in English and Chinese. The [snapshot check](UPGRADE_DRILL.md#check-oauth-decisions-after-a-snapshot) verifies that revoking a personal token on the copy leaves its source grant and suggestion intact.

### WORK-20261218-09 — Compare client discovery with effective MCP permissions

[Check all 12 personal and native grants](ASSISTED_DRAFTS.md#compare-discovery-with-effective-permissions) on a disposable server. The client can discover the original pair even with only one base permission. The workspace list tracks the current role, and every revocation ends access.

### WORK-20261218-08 — Explain the SES account check during a pause

[Review when a saved account is queried](SES_QUALIFICATION.md#check-what-the-account-status-button-reads). The English and Chinese channel pages now explain that checking status still contacts Amazon SES during a dispatch pause or restore review. The saved sender and explanation are linked to the button.

### WORK-20261218-07 — Keep dispatch paused throughout restore review

[Verify both recovery settings independently](UPGRADE_DRILL.md#hold-dispatch-throughout-restore-review). A missing or zero pause setting now leaves dispatch on hold during review. Leaving review preserves an explicit pause. After both holds clear, an intervening withdrawal still prevents submission.

### WORK-20261218-06 — Explain pending claims during a dispatch pause

[Check permission and withdrawal changes before resuming](SES_QUALIFICATION.md#check-consent-before-resuming). The summary and approval report now explain why a local claim can outlast consent. Viewing either report leaves the queue untouched.

### WORK-20261218-05 — Separate recipients awaiting submission from unconfirmed attempts

[Follow the count from a broadcast summary or filter its approval report](SES_QUALIFICATION.md#find-recipients-awaiting-submission). The pending list excludes attempts already in progress or awaiting confirmation. A refresh preserves the page as its rows change.

### WORK-20261218-04 — Check overlapping submission workers across interruption and pause

[Read one backlog with two Rails processes](SES_QUALIFICATION.md#interrupt-one-of-two-workers-on-the-same-page). Both saw the first page before either claimed a delivery. An interrupted attempt stayed unknown and a withdrawal on the next page suppressed the pending submission.

### WORK-20261218-03 — Stop reading the submission backlog when dispatch pauses

[Pause the first of 52 intercepted submissions](SES_QUALIFICATION.md#pause-a-submission-scan-with-a-backlog) and check the queue before and after resuming. The worker stopped after one page, respected a later withdrawal and left the uncertain attempt untouched.

### WORK-20261218-02 — Explain why retries are unavailable during a dispatch pause

[Check the recipient report](SMTP_QUALIFICATION.md#review-refusals-while-dispatch-is-paused). A temporary refusal now shows the pause in either language. Permanent refusals and uncertain outcomes keep their specific guidance. The original attempt remains unchanged after a stale form submission.

### WORK-20261218-01 — Preserve SMTP submission results when closing the connection fails

[Repeat the loopback relay checks](SMTP_QUALIFICATION.md#check-the-message-result-when-quit-fails). A closing failure preserves the submission outcome and its retry evidence. The regression tests also check attribution and repeated jobs.

### WORK-20261217-18 — Reopen a stopped queue on both sides of an image upgrade

[Run the six isolated boots](UPGRADE_DRILL.md#carry-a-stopped-queue-between-two-images) with the [verified Linux images](LOCAL_PREVIEW.md#stopped-queue-build--2026-12-17). Job, ready and claimed rows matched before and after reversing and reapplying the index. The same pair passed the permission fallback rehearsal.

### WORK-20261217-17 — Measure a stopped queue upgrade and reversal

[Run the synthetic migration drill](UPGRADE_DRILL.md#measure-the-index-on-a-stopped-queue) to time the index build, measure occupied pages and inspect the write-ahead log. Three runs preserved all 55,500 jobs and their ready and claimed rows across four migration passes. Production capacity remains unverified.

### WORK-20261217-16 — Rehearse the packaged queue upgrade

[Rebuild and check the Linux archive](LOCAL_PREVIEW.md#queue-and-installer-build--2026-12-17). The two copies matched. The network-isolated upgrade and restart kept the waiting job. The previous version restored both withdrawals with an empty queue.

### WORK-20261217-15 — Index open jobs by class and concurrency key

[Exercise a fresh queue, upgrade twice, reverse and reapply](UPGRADE_DRILL.md#check-the-open-job-index). The query used the new partial index. All five job records and their ready and claimed rows remained unchanged. Three concurrent storage checks passed. Only disposable test stores were used.

### WORK-20261217-14 — Explain storage errors before stopping a local preview

[Check disk capacity and the preview directory](LOCAL_PREVIEW.md#distinguish-a-full-disk-from-a-directory-error) without exposing daemon diagnostics. [The isolated reinstall](LOCAL_PREVIEW.md#reinstall-check-on-2026-12-17) preserved the running stack through both simulated failures and reopened the original workspace after restart.

### WORK-20261217-13 — Preview tools before personal issuance and native consent

[Check the selection before granting access](ASSISTED_DRAFTS.md#preview-the-tools-before-granting-access). The list uses the same method names as issued grants and adds no form fields. The focused tests passed 68 cases with 1,661 assertions. All 402 Rails tests passed with 8,554 assertions. Chromium checked both languages, keyboard navigation, four consent widths and five restored widths after asset compilation. The Ruby client, Python SDK with Chromium, scheduling and concurrent host checks passed under pause. No external delivery or change to scopes.

### WORK-20261217-12 — Rebuild the tool list and check it across fallback

[Rebuild the same archive twice](LOCAL_PREVIEW.md#callable-tools-build--2026-12-17) and [compare the two token displays](UPGRADE_DRILL.md#check-the-token-list-across-an-upgrade). Source and packaged runs each retained submission and applied the later scheduling revocation and sign-out to the older copy.

### WORK-20261217-11 — Follow one team approval through two browser sessions

[Check the same pending request](ASSISTED_DRAFTS.md#review-one-submission-with-separate-team-accounts) as its English author and Chinese reviewer. Three runs linked the decision to the original request and a third account's single schedule, with dispatch paused.

### WORK-20261217-10 — Check role changes during a running SDK session

[Compare discovery with callable tools](ASSISTED_DRAFTS.md#follow-a-role-change-in-the-same-sdk-session) after reducing and restoring the member’s role. Three loopback runs confirmed the original grant, separate personal access and a single exchange per run.

### WORK-20261217-09 — List the tools each token can call

[Check effective access](ASSISTED_DRAFTS.md#check-callable-tools-for-one-token) on the one-time page and active list. Personal and OAuth checks cover independent options, changes in role and restored copies. Discovery and grant rules are unchanged.

### WORK-20261217-08 — Keep submission separate from scheduling across fallback

[Rehearsed a selective revocation](UPGRADE_DRILL.md#keep-one-permission-during-fallback) on checkouts and in offline images. Both versions preserved the personal submission choice when the operator retired the app access, pending code and session. The [repeated Core build](LOCAL_PREVIEW.md#access-review-build--2026-12-17) also passed the earlier migration rehearsal.

### WORK-20261217-07 — Return from Chromium to the Python SDK listener

[Followed the SDK request through sign-in and workspace consent](ASSISTED_DRAFTS.md#follow-an-sdk-redirect-through-chromium) on two local ports. Checked submission alone, the exact tool list, isolated proposals and recovery after revocation in three fresh runs. Existing Python, Ruby, scheduling and concurrency checks also passed.

### WORK-20261217-06 — Explain MCP permissions on a restored copy

The [restored access page](ASSISTED_DRAFTS.md#review-mcp-access-on-a-restored-copy) explains why submission and scheduling are unavailable and where to revoke access on the original instance. Checked English and Chinese, existing grants, five widths and keyboard navigation. The change leaves token permissions and the original workspace unchanged.

### WORK-20261217-05 — Rebuild the private preview from a verified dependency archive

Added an [offline build path](LOCAL_PREVIEW.md#rebuild-with-retained-linux-dependencies) for an unchanged Linux amd64 dependency set. [Two builds matched](LOCAL_PREVIEW.md#retained-dependency-build--2026-12-17), and the fresh installation passed the browser and store checks after a disk space failure on the first attempt. The full build remains available for dependency changes.

### WORK-20261217-04 — Follow a concurrent schedule through workspace revocation

Extended the [independent client check](ASSISTED_DRAFTS.md#check-simultaneous-submission-and-scheduling-requests) to switch workspaces, revoke the scheduling app and verify the same waiting approval and UTC time. Three new runs preserved the author's separate access and created no delivery jobs. The original consent and dispatch behavior is unchanged.

### WORK-20261217-03 — Link revocation of scheduling access to waiting broadcasts

The token list and revocation confirmation explain why an existing schedule can still start. [Checked both types of grant](ASSISTED_DRAFTS.md#check-saved-schedules-after-revoking-access) and followed the link to the current workspace in English and Simplified Chinese. The guide now shows an empty list message even when dispatch is active. No approval, permission or scheduling behavior changed.

### WORK-20261217-02 — Show selected and available MCP operations separately

The one-time personal token page now confirms its workspace, access and expiry. [The shared summary](ASSISTED_DRAFTS.md#check-the-issued-token-and-its-current-permissions) distinguishes a suspended operation from one never granted. Corrected the label for draft suggestions alongside scheduling. Checked role changes, OAuth choices, four browser widths, the full suite and log privacy. Existing credentials and approval rules are unchanged.

### WORK-20261217-01 — Exercise native registration and default tools from the Python SDK

Added [an optional second SDK check](ASSISTED_DRAFTS.md#check-a-second-sdk-with-native-oauth). Fixed the fixture to wait for the consent callback on the inherited socket. Three runs passed with separate workspaces, one suggestion per credential and the restore check. The Ruby SDK and concurrent checks passed. After correcting the isolated test environment, 51 Rails tests passed with 1,228 assertions. No runtime dependency or consent changes.

### WORK-20261216-35 — Exercise concurrent MCP operations with independently granted permissions

A [loopback HTTP client](ASSISTED_DRAFTS.md#check-simultaneous-submission-and-scheduling-requests) completed discovery, registration and native authorization. Paired server requests kept the tool lists distinct and produced one human review request and one committed schedule. Repeated the check in three fresh stores and verified both official SDK profiles. No delivery or queue work was created.

### WORK-20261216-34 — Verify the corrected migration in a fresh native preview

The [five-boot replay](UPGRADE_DRILL.md#recheck-access-with-two-native-images) with the corrected image kept old choices intact and verified the reconciled snapshot after restart. Checked the [amd64 archive and two image IDs](LOCAL_PREVIEW.md#native-migration-correction--2026-12-16) against the clean revision. The four-store upgrade and separate fallback preserved both encrypted contacts and the later unsubscribe. Chromium reopened the paused loopback installation. No delivery or live OAuth integration.

### WORK-20261216-33 — Separate the optional permissions migration from earlier version records

An existing migration number could suppress the six choices. The [new migration](UPGRADE_DRILL.md#check-the-optional-permission-migration) preserves earlier history and valid opt-ins, adds absent columns and stops on partial or permissive definitions. Fixed the initial fixture to use the Rails connection lease. The focused 19 tests passed with 465 assertions. All 397 tests passed with 8,335 assertions and a clean log audit across 189 synthetic values. The five source boots and changed Ruby lint passed. New image checks remain separate.

### WORK-20261216-32 — Recheck access after native migration and fallback restart

Ran [five isolated boots](UPGRADE_DRILL.md#recheck-access-with-two-native-images) on both source and the recorded Linux amd64 images. Previous read and draft choices survived migration without adding either broadcast permission. A clean old snapshot still needed explicit revocation and sign-out reconciliation. A second boot verified the corrected copy. The existing packaged upgrade and four-file lint passed. No live accounts, network clients, jobs or deliveries.

### WORK-20261216-31 — Rehearse native upgrade and reinstall with optional permissions

Verified the [amd64 archive and two image IDs](LOCAL_PREVIEW.md#native-optional-permissions-build--2026-12-16) against the clean revision. The four-store upgrade and separate fallback preserved both encrypted contacts and the later unsubscribe. Chromium reopened the paused loopback installation. No delivery or live OAuth integration.

### WORK-20261216-30 — Offer separate opt-in submission and scheduling for new MCP credentials

Implemented the [owner-selected choices](ASSISTED_DRAFTS.md#choose-email-operations) for new personal and native grants. Discovery and execution follow the two choices independently. Existing choices stay off. Only a human can approve. Tested all four combinations, consent, revocation, demotion and restore review. Recompiled the production stylesheet after the first 320 px screenshot showed stale inline checkboxes. Both browser flows and both official SDK profiles passed. The [four-store upgrade](UPGRADE_DRILL.md#verify-older-access-decisions-during-upgrade) preserved old rights, restarted after revocation and sign-out, then reconciled the separate previous-version copy. All 393 tests passed with 8,300 assertions, no skips and a clean 189-value log check. Eager loading and 14 changed Ruby files passed. No live credentials or external delivery.

### WORK-20261216-29 — Verify the confirmation build through upgrade, reinstall and fallback

Recorded the [native amd64 archive and both image IDs](LOCAL_PREVIEW.md#native-confirmation-build--2026-12-16). Rehearsed the four-store upgrade from source and from the packaged image. Both fallback copies kept the later opt-out. The HTTPS loopback exercise reopened the encrypted sample, checked the paused worker and scheduler, and found no deliveries. Public provisioning and live credentials remain out of scope.

### WORK-20261216-28 — Bind isolated MCP submissions to an exact human review

The [isolated submission check](ASSISTED_DRAFTS.md#check-scheduling-in-the-isolated-mcp-candidate) now previews the eligible count and ties a pending review to the exact saved intent, sender, credential and prior review. The web form and candidate use the same preparation code. A submission cannot approve or schedule. The two official SDK runs and Chromium consent and first-broadcast flows passed. Focused checks passed 51 tests and 876 assertions. All 385 tests passed with 8,090 assertions, no skips and a clean log audit of 133 synthetic values in 26 categories. Eager loading and changed-file lint passed. The normal host still lists only the original two tools. No real submission or delivery.

### WORK-20261216-27 — Confirm the current approved audience before scheduling without a segment

The [unsegmented scheduling check](../../RE_ENTRY.md#schedule-an-approved-contact-broadcast) shows the frozen total and current eligible and blocked counts in both languages. Recheck each identity under lock and require another confirmation for changed outcomes even at the same totals. The 320 px preview exposed awkward wrapping in the count and time. Shorter labels and a separate UTC line passed at double text size. Chromium checked Chinese cancellation with no work, keyboard confirmation and an intercepted submission. The segment and isolated SDK runs passed. All 381 tests passed with 7,934 assertions, a clean 125-value log check and no skips. No external delivery or grant changes.

### WORK-20261216-26 — Check explicit confirmation and approved schedules on an isolated MCP host

The [scheduling candidate](ASSISTED_DRAFTS.md#check-scheduling-in-the-isolated-mcp-candidate) requires a separate synthetic operation grant and the existing scheduler. The normal host still lists only counts and suggestions. Omission or false yields a structured confirmation error for unsegmented broadcasts. Malformed booleans are SDK tool errors, as corrected in the fixture alongside a missing synthetic identity. Tested rejected, revoked and stale decisions, changed membership, duplicate registration and paused recovery. Both official SDK runs and two browser checks passed. Focused tests passed 44 runs and 766 assertions. All 376 tests passed with 7,825 assertions and a clean 118-value log audit. No dispatch or public scheduling access.

### WORK-20261216-25 — Rehearse an OAuth revocation recorded after a snapshot

Extended the [official SDK check](UPGRADE_DRILL.md#check-oauth-decisions-after-a-snapshot) with a separate test-only primary database copy. The source revocation happened after capture. Restore review withheld the old native credential and blocked confirmation of its outstanding suggestion. Explicitly applying the matching synthetic decision kept the credential revoked after review. The local SDK, two memberships, log audit and changed-file lint passed. This drill leaves production reconciliation and eventual reactivation to a separately authorized cutover.

### WORK-20261216-24 — Rehearse the host schema upgrade, packaged restart and rollback

Verified [the new amd64 image and digest](LOCAL_PREVIEW.md#native-host-upgrade--2026-12-16) against the same four-store fixture from source and an isolated container. Both runs kept the later opt-out. Reinstalled over trusted loopback HTTPS, retained the original encrypted contact and verified paused workers and zero deliveries. Native OAuth stayed off for the installation exercise. The empty VPS and public HTTPS checks remain open.

### WORK-20261216-23 — Connect native OAuth to the host MCP tools and member revocation

Added [resource discovery, S256 exchange and revocation](ASSISTED_DRAFTS.md#check-native-oauth-with-the-host-tools) behind the existing opt-in issuer. Linked each short-lived credential to a membership and the same personal review checks used by workspace tokens. The first form test caught an already-read Rack input stream. Reading the original form after rewind fixed both parsing and size checks. The isolated primary migration passed down and up. Linked history blocks rollback. The official Ruby client negotiated version 2025-11-25 and exercised both tools with two memberships. Chromium passed the native sign-in, denial, callback, exchange, suggestion and member revocation flow plus the existing assistant check. Targeted tests passed 14 runs and 389 assertions. All 368 tests passed with 7,637 assertions, no skips and a clean log audit across 107 synthetic values. Changed-file lint and Zeitwerk passed. No third-party client, hosted issuer or real delivery was exercised.

### WORK-20261216-22 — Request explicit workspace consent for a registered native client

Added [a bilingual consent page](ASSISTED_DRAFTS.md#review-a-native-app-request) with a bounded sign-in return, explicit workspace choice, role recheck, denial and hashed S256-bound authorization codes. The first browser trial found that suppressing the same-origin referrer also blocked genuine form submissions. Preserved the origin for same-site forms, retained Rails forgery protection and checked a real loopback callback. Chromium passed keyboard denial and approval at four widths. The focused set passed 22 tests and 335 assertions. A full run already in progress retained the older header expectation. Its clean rerun with seed 25945 passed all 359 tests and 7,355 assertions with zero skips and a clean synthetic log audit. Changed-file lint, production assets and Zeitwerk passed. Token exchange, MCP resource discovery and use of these grants remain pending.

### WORK-20261216-21 — Keep simulated model requests independent of environment proxy discovery

The ordinary assistant check in WORK-20261216-20 stalled before WebMock. Faraday asked URI for a proxy and waited for DNS before the test resolver ran. Disabled automatic proxy discovery only in the test helper with WebMock network access blocked. No application settings changed. The five model-related files passed 32 tests and 611 assertions. All 354 tests passed with 7,248 assertions, no skips and a clean log audit. Chromium 159 passed the assistant, Chinese model settings, segment suggestion and post-send review checks with the original deadlines and simulated responses.

### WORK-20261216-20 — Register native MCP clients on an explicitly configured host

Added [public client registration](ASSISTED_DRAFTS.md#check-native-client-registration-in-the-application) with an exact instance origin, limited callback profile, independent request budget and no workspace access. Pinned Doorkeeper 5.9.10. Rehearsed migration down and up on empty test storage and checked refusal after registration. A loopback Puma check returned 404 before configuration and 201 afterwards, with no grants or tokens and an unauthenticated MCP response of 401. Focused tests passed 20 runs and 1,747 assertions. The full suite passed 353 runs and 7,246 assertions with no skips. Zeitwerk and changed-file lint passed. Chromium completed the existing bearer and Chinese suggestion flow with Faraday proxy discovery disabled for the mocked run. The ordinary browser run timed out in proxy DNS lookup. Host discovery, consent, code exchange, revocation and client interoperability remain open.

### WORK-20261216-19 — Verify native amd64 packaging and a retained Core installation

Recorded [archive and image digests, three local starts and the Chromium reinstall check](LOCAL_PREVIEW.md#native-amd64-preview--2026-12-16). A missing Vite manifest initially broke page rendering. The relocated interpreter also loaded the earlier standard JSON implementation ahead of the lock, failing canonical hashing. After building assets and correcting the [Ruby search path](../../RE_ENTRY.md#run-the-host-checks), 346 tests passed with 7,143 assertions, zero failures, errors or skips. The log check covered 35 synthetic values. The separate MCP prototype passed 15 tests and 126 assertions. No public endpoint or delivery.

### WORK-20261216-18 — Verify each main update before starting the next iteration

Added a [single-commit push and recovery procedure](../../RE_ENTRY.md#confirm-each-main-update) for `yorzi/relaymill`. Checked both HTTPS targets, upstream tracking, a clean checkout, zero divergence and an up-to-date dry run on Cloud. A fresh remote read and containment check are required to confirm delivery.

### WORK-20261216-17 — Check for scheduled instance backups only through registered extensions

The [recurring check](../../RE_ENTRY.md#check-the-scheduled-backup-hook) passes only the current operator to registered backup extensions and skips recovery. Added a lazy S3 SDK dependency and an age binary to the Linux runtime. Passed 3 focused tests with 31 assertions, the autoloader check and 346 tests with 7,143 assertions overall, plus the log check. The isolated encryption stage reported age 1.1.1 as an unprivileged user without networking. No live bucket or configured schedule.

### WORK-20261216-16 — Reconcile an authenticated complaint before the provider ID arrives

Added a [complaint-only path](../../RE_ENTRY.md#reconcile-reference-only-complaints) for extensions returning the original reference. Tested missing or wrong identifiers, route, addresses, duplicate reports and later delivery with a realigned provider ID. The synthetic fixture initially failed on the missing method. Passed 129 focused tests with 2,089 assertions, 344 full tests with 7,132 assertions, eager loading and formatting. Signature verification stays with each adapter.

### WORK-20261216-15 — Distinguish fixed channel tests from draft copies

The first [fixed-template fixture](../../RE_ENTRY.md#separate-channel-tests-from-draft-copies) could not activate. The host now accepts a setup-only binding and checks draft support in the picker, update, preview, send and marketing qualification paths. The fixture cannot issue a preview revision or submit a campaign. Passed 74 focused tests with 1,177 assertions, 343 full tests with 7,108 assertions, eager loading and four-file formatting. Synthetic adapters only.

### WORK-20261216-14 — Navigate directly to the installed email senders

The [navigation check](../../RE_ENTRY.md#navigate-installed-senders) first found no labelled shortcuts. After rendering the extension slot once, standalone pages exposed SES and SMTP in both languages. With both private editions, the browser reached four visible targets at four widths in each language. The isolated stylesheet check used current assets. Core passed 73 focused tests and 342 total tests with 7,094 assertions. No sender or permission was activated by navigation.

### WORK-20261216-13 — Preserve the receipt order used by retained recovery engines

The original private recovery comparison failed on Core `6ba6231` because the shared receipt extraction removed `Ses::Receipt::PRIORITY`. Restored the original name as an alias to the single frozen order. [Regression and paired checks](../../RE_ENTRY.md#verify-a-mounted-broadcast-sender) passed with the retained private `22ed01c` source and the new engine. Both replayed the same synthetic changes twice. Core passed 341 tests, 7,084 assertions, eager loading and eight-file formatting. No production restore.

### WORK-20261216-12 — Bind approved broadcast extensions to a scoped feedback route

[The broadcast extension checks](../../RE_ENTRY.md#verify-a-mounted-broadcast-sender) passed 125 focused tests and 2,039 assertions. Hosted extensions default to tests only. Broadcast qualification binds feedback and channel revision to the submitted intent. SES and extensions share receipt ordering and suppression. Existing sequence restrictions remain. Full suite passed 340 tests with 7,082 assertions. Eager loading and formatting passed. No live service evidence.

### WORK-20261216-10 — Allow registered diagnostic senders for signed-in draft tests

The [sender extension checks](../../RE_ENTRY.md#check-a-test-only-sender-extension) covered the rendered test copy, invalid bindings, missing engine, approval refusal and sequence exclusion. Focused checks passed 29 tests and 299 assertions. The complete suite passed 339 tests and 7,054 assertions without skips. Zeitwerk and focused RuboCop passed. A mounted engine exercised the flow in Chromium with intercepted HTTP. No real delivery or expanded marketing eligibility.

### WORK-20261216-09 — Keep the checkpoint label together on small screens

The [review notice](LOCAL_PREVIEW.md#distinguish-a-snapshot-from-a-replay) split the Chinese label before its last character at 360 px. Five of ten measurements split a label in Chromium. After wrapping the label and UTC time independently, all ten passed with the Rails test view and rebuilt Tailwind CSS. The focused suite passed 13 tests with 251 assertions, the full suite passed 336 with 7,029 assertions, and Zeitwerk and local preview checks passed. Paired package verification follows separately.

### WORK-20261216-08 — Distinguish a snapshot from replayed changes in the review notice

The [review notice](LOCAL_PREVIEW.md#distinguish-a-snapshot-from-a-replay) defaults to a snapshot and shows the source checkpoint in UTC only when supplied by the paired host. Thirteen focused cases and 251 assertions passed. The full suite passed 336 tests and 7,029 assertions without skips. Zeitwerk, focused RuboCop and preview shell checks passed. Synthetic view checks only. No provider or cutover evidence.

### WORK-20261216-07 — Use the page language for a restored copy notice

A Chinese draft page and the paired setup page declared Chinese but rendered an English [review notice](LOCAL_PREVIEW.md#keep-a-review-copy-on-a-dedicated-volume) with Core 5ca466f. The layout now uses the declared page language when present. The added draft regression failed before the fix and passed after. The focused suite passed 13 tests and 236 assertions. All 336 Core tests and 7,014 assertions, Zeitwerk, focused RuboCop and preview shell checks passed without skips. Rebuild the paired image before repeating browser acceptance.

### WORK-20261216-06 — Keep a verified restore separate and identify it in the workspace

The [review copy](LOCAL_PREVIEW.md#keep-a-review-copy-on-a-dedicated-volume) preserves committed rows and the original operator, discards copied sign-ins and refuses occupied storage. It appears only after verification. The paused review banner is localized. Focused tests passed 13 cases and 233 assertions. All 336 tests and 7,011 assertions, Zeitwerk, focused RuboCop and the preview shell checks passed. Local fixtures only. Starting a paired web review requires the matching installer.

### WORK-20261216-05 — Distinguish a restored host from a normal reinstall

The [isolated restore check](LOCAL_PREVIEW.md#check-an-isolated-restore) requires a claimed operator and clean auxiliary stores. The focused suite passed 4 tests and 56 assertions including retained rows under normal reinstall. The preview shell checks, Zeitwerk and 334 Core tests with 6,984 assertions passed without skips. Synthetic SQLite only. Packaged restore and file recovery remain separate checks.

### WORK-20261216-04 — Return from a contact to an independent order search

Administrators can [look up a provider ID separately](../../RE_ENTRY.md#look-up-an-order-separately) from the directory and profile when an installed adapter offers a local path. The link supplies only the workspace and omits the referrer. The focused suite passed 21 tests and 349 assertions. Both standalone browser languages kept the original contact flow. Both paired editions opened an empty order search from the matched contact without carrying buyer details. The full Core suite passed 333 tests and 6,959 assertions with no skips. No customer data, external requests or authorization changes.

### WORK-20261216-03 — Probe the persistent preview directory across repeated installs

The live trial exposed a false refusal in `e53e211`. Docker could see a file alongside the original keys but not one in a recreated lock directory. The [repeat check](LOCAL_PREVIEW.md#reinstall-check-on-2026-12-16) used the corrected installer twice with the same instance, retained keys and browser state, and still refused a separate inaccessible directory. `test/preview-check.sh` failed with the old location and passed with the persistent parent, including empty file cleanup. Use this correction or a later installer for new trials.

### WORK-20261216-02 — Test directory sharing before starting the local installer

Docker could not see a file in a reused trial directory even though the host could. In the same directory, the [empty file check](LOCAL_PREVIEW.md#check-directory-sharing-before-a-start) now stopped the prebuilt installer before keys, databases or services were created. A fresh directory passed the mount check. `test/preview-check.sh` and `test/preview-host.sh` passed, including simulated refusal on reinstall before shutdown. The live reinstall exercise is in `test/local-preview.sh` and still needs a package from this revision. Configuration checks remain read-only. No public listener or target host was used.

### WORK-20261216-01 — Show effective MCP access in the member's language

The list previously showed the original permission after a role change. It now uses the endpoint's existing permission check and explains when suggestion access can return. The [English and Chinese checks](ASSISTED_DRAFTS.md#review-access-in-the-workspace-language) covered a viewer, a restored editor, revocation feedback, keyboard access and both lists at three widths. The focused suite passed 10 tests with 180 assertions. The full suite passed 332 tests with 6,938 assertions and no skips. Only loopback clients and intercepted model responses were used. Issuance, lifetime and authorization are unchanged.

### WORK-20261215-68 — Let instance operators return to mounted settings from the workspace

An operator could reach the workspace from instance settings and then had to remember a URL. The [workspace header](../../RE_ENTRY.md#return-to-instance-tools-from-the-workspace) now accepts optional navigation from an installed extension for the operator only. A viewer or an operator without a selected workspace retains the instance entry point without gaining workspace admin actions. Standalone, absent and unmounted checks showed no extra links. The focused tests passed 16 tests and 269 assertions. The full Core suite passed 330 tests and 6,896 assertions with no skips. The standalone browser and both private editions passed keyboard checks with synthetic data.

### WORK-20261215-67 — Record live port refusal and the same-port reinstall from the packaged installer

The [Linux ARM64 trial](LOCAL_PREVIEW.md#live-port-and-reinstall-trial--2026-12-15) used the committed `be02d24` installer from the archive. Two mismatched port attempts left the three containers, original keys and working HTTPS endpoint unchanged. The browser, store checks and paused reinstall passed. Trial resources were removed. Local synthetic data only.

### WORK-20261215-66 — Check the running HTTPS port before replacing a local preview

A fresh terminal without the selected port could stop an active preview and try the default port. The installer now compares the requested port with the running project's proxy mapping before setup and again before shutdown. The [reinstall checks](LOCAL_PREVIEW.md#keep-the-running-port-on-reinstall) cover restoring the setting and changing it after a deliberate stop. `sh test/preview-check.sh` passed absent, matching, changed, ambiguous and unavailable bindings with a Docker double. Shell syntax checks passed. The live package test requires a build from this commit.

### WORK-20261215-65 — Keep channel tests tied to the sender the operator reviewed

A second session changed the sender and the old test form submitted the replacement address to the local SES stub. [Saved sender checks](../../RE_ENTRY.md#verify-the-saved-sender) now reject stale or missing revisions before SES status or either channel test. A result returned after another edit keeps its original outcome with an explicit warning. English and Chinese two-tab checks at 360 px each observed a single stale response and one intentional simulated submission. The focused suite passed 92 tests with 1,339 assertions. All 329 Core tests passed with 6,882 assertions and no skips. The first-broadcast browser flow passed with one intercepted submission, one deduplicated receipt and one attributed opt-out. Zeitwerk and focused RuboCop passed. No external mail or provider access.

### WORK-20261215-64 — Show localized settings and the checked model in the active workspace

The [model settings checks](../../RE_ENTRY.md#use-model-credentials) reproduced a Chinese account receiving an English page and a successful HTML check that Turbo did not display. Both languages now show provider-specific results without dropping an unsaved model ID. Both flows exercised keyboard saves and default selection at 360 CSS pixels. Six viewport samples checked overflow and button sizes. Each language used two intercepted metadata responses. The HTML fallback, role restrictions and blank-key preservation passed. Core passed 35 focused tests with 673 assertions and 325 full tests with 6,840 assertions, zero skips. Asset compilation, Zeitwerk and focused RuboCop passed. No live provider or physical device was used.

### WORK-20261215-63 — Follow each member’s language through broadcast review and delivery reports

The [broadcast checks](../../RE_ENTRY.md#review-broadcasts-in-both-languages) passed across an English author and a Chinese reviewer. The same approval digest, permission checks and original message survived the language change. Chromium covered keyboard approval and both reports at 360, 768 and 1440 px, three failed refreshes and a successful retry per report. One intercepted SES request, a duplicate notification and an opt-out produced one receipt and one attributed withdrawal. Integration checks kept SMTP acceptance separate from delivery, required explicit retry confirmation and preserved disabled submission after 125 imports. Core passed 323 tests and 6,774 assertions, ten browser flows, asset compilation, JavaScript syntax, focused RuboCop and Zeitwerk. No external delivery or full accessibility review.

### WORK-20261215-62 — Carry the chosen language through setup, invitation, sign-in and password reset

The [entry checks](../../RE_ENTRY.md#choose-a-language-before-sign-in) passed for the first operator, an invited reviewer and a returning user. The forms keep the original return path and leave established account preferences intact. Local TLS SMTP verified English at 390 px and Chinese at 320 px, including message subject, reset confirmation, sign-in on the phone and sign-out on the original desktop. The two-account broadcast, workspace guide and admin navigation passed. Core passed 321 tests with 6,670 assertions, the synthetic log check, scoped RuboCop, Zeitwerk and Brakeman. No public inbox, external provider or live account was used.

### WORK-20261215-61 — Let each member choose the workspace language

The [workspace language checks](../../RE_ENTRY.md#change-the-workspace-language) passed on a 1280 px desktop and a 360 px viewport. A new reviewer saved Chinese before membership, kept it after joining and had no administrator links. The author stayed in English. The guide retained its temporary language switch. Both contact and post-send review languages, Chinese permissions and export, and desktop and touch admin navigation passed. Core passed 316 tests with 6,595 assertions, the synthetic log check, scoped RuboCop, Zeitwerk and Brakeman. No real delivery or full translation claim.

### WORK-20261215-60 — Find delivery, hard bounce and complaint receipts on the same report

The [receipt checks](SES_QUALIFICATION.md#find-recipients-by-ses-receipt) retained earlier delivery after a complaint, kept both attempts on a retry, deduplicated the 25-row page boundary and kept SMTP limited to its own results. Replaced an early browser navigation with a wait for the saved subject. The two-account browser drill passed twice, including a 360 px refresh and switching to attributed opt-outs. The previous marketing drill also passed. Core passed 313 tests and 6,535 assertions, the log check, scoped RuboCop, Zeitwerk and Brakeman. All provider events were synthetic.

### WORK-20261215-59 — Record the packaged reinstall and upgrade drill through a directory alias

The [packaged preview check](LOCAL_PREVIEW.md#repeat-the-acceptance-check) on `8dc0370` passed both refusal cases and recovered the original encrypted contact through loopback HTTPS. `bin/test-upgrade --image "$CORE_IMAGE_ID"` from `a2c7362` kept two opt-outs through upgrade, restart and rollback. One job remained paused during upgrade and restart. Rollback left none. Local synthetic evidence only.

### WORK-20261215-58 — Recognize the same preview directory through an absolute alias

The packaged Core trial on `cdfa221` passed first login but rejected a restart and stop when Compose recorded the macOS temporary directory alias. From the physical directory the same fixture rejected a missing or substituted primary, reopened its original workspace and verified its encrypted contact, worker, scheduler and zero deliveries. Updated [checkout ownership](../human/LOCAL_PREVIEW.md#resume-an-interrupted-installation) to compare directory identity. `test/preview-check.sh` accepted an alias and rejected another existing directory, a relative owner and conflicting labels. `test/preview-host.sh` passed. The fixture was local and loopback only.

### WORK-20261215-57 — Keep a missing store from becoming a new installation

Reproduced `db:prepare` creating an empty primary in isolated test storage after moving aside a database with one workspace and a bootstrap record. The [reinstall checks](../human/LOCAL_PREVIEW.md#resume-an-interrupted-installation) passed with a Docker double and real SQLite fixtures. A failed first prepare kept its keys. A missing file held before shutdown and swapped stores failed the schema check. The Core suite passed 311 tests with 6,471 assertions, the application log check, scoped RuboCop, Zeitwerk and Brakeman. Synthetic checks only. The packaged run and public host timing are separate.

### WORK-20261215-56 — Keep the all-email choice available after a topic withdrawal

Ran the [reader and delivery checks](../../RE_ENTRY.md#topic-unsubscribe-links) with synthetic data. The original link supported an English topic withdrawal, a Chinese keyboard confirmation at 320 px and a cookie-free revisit. Only the separate confirmation stopped the other sequence for that reader. A late receipt did not restart either series or affect the other reader. The retried message kept its first withdrawal time and single attribution. The four focused files passed 104 tests and 1,769 assertions. Core passed 308 tests and 6,440 assertions, the log check, five Chromium flows, scoped RuboCop, Zeitwerk and Brakeman. No external send, mailbox or provider qualification.

### WORK-20261215-55 — Find the exact channel identity across the contact directory

Ran the [workspace lookup checks](../../RE_ENTRY.md#find-a-contact-by-address). A secondary email outside the first page matched without changing consent. A replaced phone number lost its highlight. Viewers retained only existing read access. Wrong-channel, partial, cross-workspace and revoked access checks passed. Chromium confirmed English desktop and 360 px Chinese keyboard use, focus and address-free navigation, first-broadcast interception, a 502-row redacted report and withdrawal. The isolated suite passed 305 tests and 6,348 assertions without skips, with 31 log samples in 19 categories. RuboCop on five files, Zeitwerk and Brakeman passed. No live provider or device test.

### WORK-20261215-54 — Match draft selection and tracking notices to current permission

Ran the [topic permission checks](../../RE_ENTRY.md#record-marketing-consent). Reproduced a withdrawn topic retaining its draft button and an old form selecting a changed address with separate consent. The web action now requires the displayed address version inside the broadcast lock. The old version returned 422 with no recipient, a missing version returned 400 and a fresh form selected the new version. The bilingual view separates current eligibility from historical tracking consent and keeps revocation available. Focused Rails tests passed 74 runs and 937 assertions. The complete suite passed 301 runs and 6,271 assertions without skips. The log audit covered 27 values in 17 categories. Five Chromium flows, RuboCop on seven files, Zeitwerk and Brakeman passed. The 360 px test used separate operator and recipient contexts. All addresses and providers were synthetic.

### WORK-20261215-53 — Keep the segment query budget independent of schema cache order

Replayed the [501-member check](../../RE_ENTRY.md#check-a-segment-after-import) at seed 18091. Cold SQLite metadata contributed three SCHEMA reads from sqlite_master in addition to 16 application SELECTs. Count application reads only and keep the limit at 17. No change to audience selection or database access. The isolated test passed 14 assertions and the same seeded run with the in-progress permission page passed 63 tests and 709 assertions. RuboCop passed for the changed test.

### WORK-20261215-52 — Let workspace editors update contact profiles without changing permission

Ran the [profile checks](../../RE_ENTRY.md#edit-a-contact-profile). A repeated timestamp reproduced an old profile overwriting a newer edit. The form now compares a keyed revision while holding the row lock and rechecks the editor membership. Mismatched forms returned 409 with current details. Removing a tag stopped an enrolled member without restoring the slot or triggering delivery. The focused tests passed 69 runs and 938 assertions. The full Core suite passed 296 runs and 6,167 assertions with no skips. The log audit covered 27 synthetic values in 17 categories. Chromium passed English desktop and Chinese mobile-width edits, the two-account first broadcast with intercepted SES, Chinese export and opt-out. RuboCop on seven files, Zeitwerk and Brakeman passed. Browser launcher array spacing was normalized with an equivalent syntax tree. No real mail, provider or device checks.

### WORK-20261215-51 — Isolate ambiguous SES results within a delivery batch

Reproduced malformed SES JSON interrupting processing, typed values becoming false acceptance IDs and a duplicate ID raising a unique index error. Ran the [response checks](SES_QUALIFICATION.md#check-ambiguous-ses-responses) with intercepted requests. Each three-recipient fixture reached the final recipient exactly once. The first owner kept a conflicting ID and independent signed feedback could settle the held attempt. Only recognized refusal types paired with their expected status qualified for retry review. Focused Rails tests passed 104 runs and 1,640 assertions. The full suite passed 291 runs and 6,058 assertions with no skips and the log audit passed for 24 synthetic values across 16 categories. Four Chromium flows, RuboCop on ten files, Zeitwerk and Brakeman passed. No live provider, DNS or inbox verification.

### WORK-20261215-48 — Check locked npm inputs before fetching preview dependencies

Ran the [npm input checks](../human/LOCAL_PREVIEW.md#check-npm-inputs-before-packaging). Six simulated cache outcomes and seven invalid lockfile cases passed. Checked all 55, 199 and 39 entries. After populating the verifier cache, Node 24.21.0 and npm 11.19.0 installed 24, 199 and 39 packages offline in temporary directories with strict engine checks. Dependency trees passed, lockfiles and the compiled template matched and all five synthetic message tests passed. Node 24.14.0 was below two template dependencies' requirements. RuboCop and the local Docker preflight passed. The local Ruby advisory check returned zero results for both repositories at database revision `d11a2222ee41`. No npm advisory report, remote CI run or live delivery is claimed.

### WORK-20261215-46 — Pin each model request to an approved provider address

Ran the [model destination checks](../../RE_ENTRY.md#check-model-destinations) with synthetic answers for both presets. The focused suite passed 39/699 and the full suite passed 284/5,958 with 23 watched values across 15 log categories. All five loopback Chromium flows passed. Brakeman reported zero errors and warnings, and Zeitwerk passed. RuboCop passed for 13 files. The browser runner retained the same 80 array-spacing findings as its parent revision. No external model, account or custom endpoint was used. Other integrations need their own evidence.

### WORK-20261215-44 — Check attachment scope throughout the Core rollback drill

Ran both [upgrade checks](../human/UPGRADE_DRILL.md#check-attachment-scope) against Core `9d457d3` and its local ARM64 image `4b207937b3e2`. All eight phases passed with no attachment store, two withdrawals after replay and an empty rollback queue. In separate disposable copies of the probe an additional regular file and an empty Active Storage table each stopped the seed phase. RuboCop passed for the probe. The production image ran offline with dispatch paused. External file stores and live hosts were outside this check.

### WORK-20261215-41 — Limit public requests while keeping one-click withdrawal independent

The [limit tests](../../RE_ENTRY.md#check-public-request-limits) passed 14 cases with 1,808 assertions, including a recorded one-click suppression after exhausting tracking and view counters. Limits reset on the next minute and separated clients. Two lint checks, Brakeman, Zeitwerk and the full 279 tests with 5,834 assertions passed. The Rails log scan checked 23 synthetic values. No public proxy or provider trial.

### WORK-20261215-39 — Protect callback paths, transport credentials and job arguments in Rails logs

The [log regression](../../RE_ENTRY.md#check-application-log-privacy) detected synthetic webhook URLs, recipient fields, route identifiers, malformed payloads and job arguments before the change. Afterward 63 focused cases with 911 assertions and the 276-test suite with 4,370 assertions passed. The scan checked 22 generated values in 14 categories while retaining request and job outcomes. Eight lint checks, Zeitwerk and Brakeman passed with zero warnings. Local Rails file log only.

### WORK-20261215-36 — Require separate approval for expired checkouts

The [sequence checks](../../RE_ENTRY.md#admit-verified-orders-to-an-approved-sequence) passed 40 tests and 789 assertions. Reusing the same key and revision with a changed event type invalidated a paid approval. Earlier events, wrong evidence and lost proof produced no reminder. The empty primary migrated down and up, a recorded expiry approval blocked rollback, and 10 Ruby lint checks, Zeitwerk and 275 tests with 4,364 assertions passed. Synthetic evidence only.

### WORK-20261215-33 — Bind sequence approvals to verified order evidence

The [order admission checks](../../RE_ENTRY.md#admit-verified-orders-to-an-approved-sequence) passed 39 tests and 769 assertions. Two workers consumed a single slot, and a missing order stopped the second step. Isolated schema rollback and reapplication, Zeitwerk, 10 Ruby lint checks and 274 tests with 4,344 assertions passed. All order evidence and delivery responses were local fixtures.

### WORK-20261215-30 — Review workspace material in the bilingual draft writer

The [draft checks](../../RE_ENTRY.md#review-material-before-requesting-a-draft) passed 9 focused tests with 158 assertions and 270 overall with 4,300. Chromium 159 confirmed the MCP and simulated model path. Synthetic material stayed local on review, overlong copy required manual selection, and stale, paused and unrelated sources could not request a suggestion. No external provider, connector or send evidence.

### WORK-20261215-27 — Expose exact Easy DKIM targets for an authorized DNS comparison

The [identity projection](SES_QUALIFICATION.md#compare-the-expected-easy-dkim-records) passed 12 tests with 113 assertions and 268 overall with 4,257. It uses one intercepted regional identity request, requires a dedicated envelope and three unique Easy DKIM selectors and rejects stale revisions. No live provider or DNS verification.

### WORK-20261215-25 — Inspect the saved SES sender and receipt route without sending

The [operator preflight](../../RE_ENTRY.md#inspect-a-saved-ses-sender) passed 73 focused tests with 990 assertions and 265 overall with 4,235. Chromium 159 exercised the separate checks and test action at 360 px. WebMock intercepted regional account, quota, exact domain, DKIM, MAIL FROM, configuration set and SNS routing reads. Stale revisions, pauses and access errors cannot produce a fresh success. No live provider, DNS, inbox, certificate, send or release evidence.

### WORK-20261215-18 — Share the approval decision and schedule clock with optional channel extensions

The [extension checks](../../RE_ENTRY.md#check-optional-campaign-extensions) passed 90 focused tests with 1,203 assertions and 256 overall with 4,144. Workspace changes selected a different local link. Invalid paths and a failing extension left the host and other handlers available. The scheduling clock respected pause. The browser rehearsal completed the existing invited review, one intercepted email request, one deduplicated receipt and one opt-out. No external call or new role.

### WORK-20261215-13 — Expose committed review events to optional extensions

The [registry checks](../../RE_ENTRY.md#observe-committed-reviews) passed 90 focused tests with 1,155 assertions and 254 overall with 4,132. The callbacks ran outside transactions. Rollback emitted nothing. A broken listener exposed no exception text and the next listener still saw the committed request. Uncertain results held completion, a fully suppressed audience committed once and an empty registry required no lookup. The isolated index migration reversed and reapplied. SQLite used the covering index. Eager loading, lint of the eight changed Ruby files and the separate account browser drill passed. The browser used one intercepted provider call, a deduplicated synthetic receipt and an attributed opt-out. No provider connection or new approval authority.

### WORK-20261215-11 — Find and follow broadcast and sequence approval requests

The [workspace review checks](../../RE_ENTRY.md#follow-approval-requests-across-accounts) passed 45 focused tests with 629 assertions and 249 overall with 4,099. A newly invited user had no workspace access. The test operator explicitly assigned that member a viewer role with approval rights. At 360 × 640 the reviewer could inspect and approve the submitted copy without scheduling it. The author scheduled from history. Solid Queue ran the jobs, WebMock intercepted one marketing request, two identical receipt events yielded one record and a separate browser opt-out was attributed to that attempt.

English and Chinese sequence checks opened the superseded first revision through history and located the pending second revision. Both showed the first body at 340 pixels rounded. Guide, local approval, eager loading and lint for the new Ruby files passed. Workspace roles and approval policy are unchanged. No live provider, signed callback, end-user acceptance or external send.

### WORK-20261215-09 — Guide a first broadcast and review waiting schedules

The [workspace checks](../../RE_ENTRY.md#review-the-workspace-broadcast-guide) passed 34 focused tests with 448 assertions and 245 overall with 4,014. A paused synthetic request remained visible until revocation. The guide excluded other workspaces, broadcasts already started and withdrawn approvals. Chromium checked English at 1,280 pixels and Chinese at 360, keyboard navigation, channel and contact links, one saved draft, a local note without identifiers and zero deliveries. The approval drill observed one suppression and one local claim. Desktop and mobile emulation each completed three admin round trips. Eager loading and lint of the five changed Ruby controller and test files passed.

The notice reports this web process's pause flag. Review workers, other workspaces and outstanding delivery results independently. No new privileges, paid support channel, external delivery or production acceptance.

### WORK-20261215-07 — Prepare resumable redacted workspace contact reports

The [report checks](../../RE_ENTRY.md#export-a-redacted-contact-csv) passed 23 focused tests with 523 assertions and 240 overall with 3,914. Confirmed workspace, actor and membership version checks, unchanged generic export denial, interrupted preparation, duplicate jobs, changes and deletion, audit, expiry and no new permission or delivery. Chromium with Solid Queue checked 125 imported contacts in English and a 502-row Chinese report at 360 pixels. The full Chinese download matched both batches in order. The local volume drill checked 50,005 synthetic rows in 101 batches after resuming at 5,000. Preparation took 0.731 seconds and local writing 0.669 seconds in one run. These timings exclude network and queue delays.

With fresh disposable test storage containing a workspace, contact and identity, run `VERSION=20261215000100 bin/rails db:migrate:down:primary` then `VERSION=20261215000100 bin/rails db:migrate:up:primary`. Both directions preserved the three counts and passed SQLite integrity and foreign key checks. The schema matched the original candidate after reapplying. The migration down removes report metadata. This check does not authorize a live downgrade.

### WORK-20261215-05 — Recover an account password through a separate instance sender

The [recovery checks](../../RE_ENTRY.md#recover-an-account-password) passed 14 focused tests with 422 assertions and the Core suite passed 233 tests with 3,708 assertions. The browser check passed twice after waiting for the recovery form before entering the email. A 390-pixel Chromium window and a separate desktop exercised first-operator recovery through Solid Queue and loopback SMTP. Verified English and Chinese messages, no sender, paused dispatch, stale jobs, uncertain responses, throttling, code expiry, single use, unchanged roles and unrelated sessions. Recovery remains disabled without its separate configuration. Live mailbox delivery and rollout remain unverified.

### WORK-20261214-102 — Bind a test submission to the reviewed operator copy

[Test copy checks](../../RE_ENTRY.md#review-a-test-copy-before-sending) reproduced a stale preview submitting one edited message to intercepted SES. The same regression now expects zero submissions. English and Chinese previews separate the sample operator from contact rendering, including when no contact exists. Intercepted SES parts matched the preview. Loopback SMTP matched both decoded parts after normalizing transport line endings and outer whitespace. A pending approval stayed pending. Twelve operational counts remained stable, including attempts, links and jobs. Paused, changed and missing revisions did not send. A timeout made one call. Passed 72 focused tests with 1,108 assertions, 226 total with 3,424 and four Chromium workflows. No real email, inbox, DNS or credential change.

### WORK-20261214-99 — Review bilingual segment suggestions before applying filters

The [segment suggestion drill](ASSISTED_DRAFTS.md#review-a-segment-suggestion) passed 27 focused tests with 506 assertions, 221 overall with 3,283 and six Chromium scenarios including both locales, manual editing, CSV import and MCP draft review. Intercepted OpenAI and Anthropic requests carried structural tokens and typed references. Keys, values, contacts and counts stayed local. Lost access, a changed preset, recovery pause or invalid output stopped before counting. Timeout left manual preview available. At 360 px the operator discarded, applied, undid, edited two matches to one and explicitly saved. Test and production assets built. Synthetic data only. Live model quality, streaming and changes to MCP permissions are outside this check.

### WORK-20261214-96 — Refresh bilingual segment previews after a reviewed contact import

The [segment checks](../../RE_ENTRY.md#build-a-dynamic-contact-segment) passed 28 focused tests with 339 assertions and 214 overall with 3,117. Chromium 159 checked both languages, zero matches, presence checks without an operand, nested conditions and 360 px layout. Refreshing an unsaved filter after a reviewed CSV retained the name and condition and showed 125 matches and ten examples. Admin-only navigation reuses the mounted import policy. Malformed rules returned localized errors before a contact query. All data synthetic. Natural language authoring and live customer imports are outside this evidence.

### WORK-20261214-95 — Reconcile saved segment counts with topic permission before approval

The [import and draft check](../../RE_ENTRY.md#check-a-segment-after-import) passed 21 focused tests with 223 assertions. All 212 tests passed with 3,067 assertions. The nested preview matched all 501 approved IDs across two batches. Withdrawing the last address then blocked a fresh submission. The interrupted import showed 0, 25 and 125 matches, all without permission. Chromium 159 checked 125 additional synthetic rows through operator confirmation and Solid Queue, three aligned totals at 360 px, ten links and a disabled submission. The approval, marketing, retry and manual draft flows also passed. No external sends.

### WORK-20261214-92 — Dispatch ordered sequence steps and reconcile only the matching attempt

The [A/B/C dispatch drill](SEQUENCES.md#review-step-outcomes) passed 101 focused tests with 1,612 assertions. The complete suite passed 210 with 2,996. A timed-out first step left the second-step counts at 0, 1, 1. Revocation and expiry gave 0, 0, 1. A single topic withdrawal preserved C. Signed synthetic feedback, an early callback, concurrent workers and a loopback SMTP acceptance each advanced once. A retained synthetic SDK refusal and one authorized retry produced 2 then 1 calls for A. Earlier enrollment-only approvals could not dispatch. Eight Chromium checks passed, including both languages for review and retry. No live provider, inbox or external send. Unknown outcomes without evidence remain held.

### WORK-20261214-89 — Review bounded email sequences and enroll from verified broadcast deliveries

The [sequence drill](SEQUENCES.md) passed 77 focused tests with 1,043 assertions. All 186 Core tests passed with 2,427 assertions. Two simultaneous approvals produced one active version. Three concurrent events consumed exactly two places. Duplicate notifications, backdating, late arrivals, replacement, pause, exit, withdrawal and suppression did not replenish the period. A signed local SNS fixture distinguished acceptance, delivery and complaint. Chromium 159 showed both languages at 360 × 640 with the first body at 340 px, keyboard toggles, zoom, original links and no new attempts or engagement events. Approval, marketing and retry browser regressions passed. Only the first due intent is recorded. Sequence submission to providers and D-019 remain open.

### WORK-20261214-86 — Compare prior email broadcasts and rank grounded checks on request

The [comparison drill](../../RE_ENTRY.md#compare-earlier-broadcasts) passed 81 focused tests with 1,130 assertions and the complete suite passed 174 with 2,256. A first attempt fixes the order. Pending claims stay out. SMTP lacks server receipts. Local comparisons count distinct attempts by delivery, pool supported denominators and keep engagement estimates separate. Both intercepted presets received aggregate counts and fixed instructions. Invalid output, timeout, stale history, late evidence and lost authority could not publish stale recommendations. Chromium 159 covered English and Chinese keyboard requests at 360 px, expansion, reload without another call and four adjacent workflows. Only local evidence. No live mail, model usage, fees or authorization changes.

### WORK-20261214-83 — Measure consented email interactions separately from delivery receipts

[Engagement checks](../../RE_ENTRY.md#review-email-engagement) passed 83 tests with 1,032 assertions. The full suite passed 167 tests with 2,127 assertions. Chromium 159 at 360 px recorded separate consent and one qualifying click without a pixel request after a confirmed retry. Marketing without tracking and local approval still passed. A probe reclassified clicks on both attempts of one delivery while another reader stayed independent. Revocation removed events, expiry filtered them before cleanup, and registered links survived withdrawal. The isolated migration reversed and reapplied on empty tables and refused reversal with a grant. No live mail or public traffic. The throttle and classification rules need real-client validation. AI review and operator approval of live tracking remain open.

### WORK-20261214-80 — Attribute confirmed opt-outs to the original broadcast message

[Message withdrawals](../../RE_ENTRY.md#review-unsubscribes) use a digest of each existing encrypted link. The preference and first attribution commit together. Legacy links still withdraw, repeated or concurrent requests cannot inflate counts, and an unknown submission stays unknown. A retry, a changed address and a late complaint retained their distinct evidence. The migration preserved a retry chain and linked receipt. Chromium checked both filters and refreshed the summary at 360 px. The first full run exposed committed test sign-ins sharing the same Rack::Attack counter. Isolated the counter in the nontransactional marketing suite and kept the production rule. Seeds 6583 and 1186 each passed 151 tests and 1,927 assertions. No real mail or tracking traffic. Recovery of newer attempt fields needs matching tooling.

### WORK-20261214-77 — Authorize one refused broadcast attempt without reopening the audience

[One-recipient retries](../../RE_ENTRY.md#authorize-one-retry) require approval and scheduling permissions, confirmation of the latest refused attempt and fresh permission checks. Typed SES refusals and temporary SMTP submission refusals are eligible. Generic failures and unknown results remain held. The transaction preserves a linked history and its operator before the call. A signed event can close a retry opportunity or add suppression after a local refusal. The [migration check](UPGRADE_DRILL.md#preserve-attempt-history) retained a linked receipt and refused unsafe reversal. The suite passed 145 tests and 1,832 assertions. The first browser run waited for a link inside collapsed results. Opening that section reproduced the actual flow. Chromium 159 then passed all three approval modes. No provider was contacted. Sequence retries and live reconciliation remain open.

### WORK-20261214-74 — Activate a workspace SMTP sender and record acceptance without delivery claims

The [SMTP procedure](SMTP_QUALIFICATION.md) covers both TLS modes, single-mailbox activation, credential rotation, marketing checks and rollback. The existing permission and approval path selects the adapter. Timeout or disconnect after DATA held one attempt. Losing QUIT after acceptance preserved the result. Both MIME parts included the same working withdrawal link. A saved SMTP identity blocked destructive migration reversal. The isolated suite passed 134 tests and 1,681 assertions. Chromium exercised same-address sender selection, SES submission and local-only review. No external delivery, relay signature or inbox was tested.

### WORK-20261214-70 — Retain minimal contact deletion evidence in the destroy transaction

A contact destroy now stores its workspace, original ID, timestamp and keyed fingerprint of the persisted contact and dependents. The callback runs before associated rows disappear. No web role, endpoint or deletion permission changed. The [upgrade drill](UPGRADE_DRILL.md#preserve-contact-deletion-evidence) describes rollback and direct SQL limits. The full suite passed 124 tests and 1,508 assertions. In an empty isolated test store the migration reversed and reapplied, then refused to drop a populated table. Independent export and recovery require a compatible operator tool.

### WORK-20261214-67 — Keep the last read visible during a delivery report outage

The [marketing report](../../RE_ENTRY.md#review-delivery-results) has a UTC read time and a single read-only refresh link on the summary and recipient page. A short response omits the frozen list and recipient checks. A failed read keeps the last results. A change of approval or access returns to the regular GET. The first session-expiry test exposed fragment-only navigation that left the old page visible. Removing the fragment fixed both that case and the script-free fallback. Chromium 159 exercised both workflows and the paired engine checks passed. Core passed 120 tests and 1,486 assertions. SES was intercepted locally. Tracking, real receipts, sequence results and assistive technology remain open.

### WORK-20261214-65 — Check fifty simultaneous Solid Queue delivery jobs against foreground reads

The [storage rehearsal](../../RE_ENTRY.md) adds an explicit concurrent mode in temporary test databases. Each job reaches a barrier before the first writer starts. The foreground verifies that all original delivery states remain visible while the first write is held. Three consecutive concurrent runs and the default three-thread path passed. Application worker and database defaults are unchanged. No external provider was called.

### WORK-20261214-63 — Put the rendered email opening and sending scope together on mobile

The [pending review](../../RE_ENTRY.md#submit-a-core-broadcast-for-human-review) displays a plain-text sample for the authorized approver after rechecking the frozen inputs. Source remains available. Changed submissions hide approval controls and the decision still rechecks current inputs. Chromium 159 verified keyboard sign-in, collapse, expansion and approval on the two email paths. Core passed 120 tests and 1,468 assertions. Sequences, Omni, device testing and screen reader review remain open.

### WORK-20261214-60 — Show delivery evidence directly on a started broadcast

The [broadcast summary](../../RE_ENTRY.md#review-delivery-results) uses the started request and skips loading the recipient page. Local-only approvals show preparation counts. Segment selection is distinct from the manual address list. Eligible workspace members can follow status links to the existing report. The full suite passed with 118 tests and 1,414 assertions. Chromium checked the draft, local-only and intercepted marketing paths. No real sends or permission changes.

### WORK-20261214-57 — Check Linux build bindings before shipping the isolated npm cache

A successful npm install omitted the amd64 Rolldown binding and caused the container asset build to fail. The [packager](LOCAL_PREVIEW.md#on-the-build-machine) now includes optional packages explicitly, checks both GNU bindings against the lockfile and retries incomplete installs with a bounded, private cache. All six simulated cases and both installer preflight suites passed. The subsequent amd64 build compiled the production assets and passed the packaged upgrade and rollback. No application files or lockfiles changed.

### WORK-20261214-55 — Show local marketing setup findings to the instance operator

The [marketing checks](SES_QUALIFICATION.md#review-the-local-marketing-settings) reuse submission validation without exposing operator values. Missing receipt certificate material is an advisory only. The panel makes no network request, changes no settings and is absent for ordinary workspace administrators. Chromium exercised the 360 px channel view. Core passed 117 tests and 1,378 assertions with no skips. Settings alone never establish delivery.

### WORK-20261214-52 — Separate pending delivery feedback from unconfirmed submissions

The [approval report](SES_QUALIFICATION.md#separate-unconfirmed-submissions-from-missing-delivery-feedback) now filters confirmed SES acceptances without delivery feedback independently of inconclusive submissions. A late signed receipt removes the row without sending again. The first 360 px check loaded an older precompiled stylesheet. Recompiling the current assets restored the stacked layout. Both browser modes passed and 116 Rails tests made 1,352 assertions with no failures or skips. No live delivery or inbox evidence.

### WORK-20261214-48 — Exercise the read-only release image between legacy seed and rollback

The [packaged upgrade drill](UPGRADE_DRILL.md#rehearse-the-packaged-runtime) now runs the real production configuration with dispatch paused in an offline disposable container, then replays the withdrawal on the original schema. The image test exposed a schema write error before the fix. Both the source and image paths passed on 4c8ee52. No live volume, network, provider or operator credentials were used.

### WORK-20261214-47 — Keep production migrations from rewriting shipped schema files

The pre-fix 14da2b5 preview migrated both legacy versions and then failed writing db/schema.rb on its read-only root. Production now skips automatic schema dumps. In a disposable Core c438719 tree with this change and the a2c7362 primary schema, two production preparations completed without pending migrations or changes to any of the four read-only schema files. Development schema generation is unchanged. The image-level drill follows separately.

### WORK-20261214-46 — Exercise install and reinstall over a private browser tunnel

The [remote browser check](LOCAL_PREVIEW.md#check-a-remote-loopback-trial-from-a-browser) accepts bootstrap only on stdin and keeps host keys off the client. Both phases passed on the [shared trial](LOCAL_PREVIEW.md#shared-linux-trial--2026-12-14), including a fresh sign-in after reinstall. The original site stayed healthy. The trial stack was stopped. Local regression also passed 115 Rails tests with 1,329 assertions and the paired Pro browser check. No public listener or live mail.

### WORK-20261214-45 — Build single-platform Core previews on Docker Desktop

The [packager](LOCAL_PREVIEW.md#on-the-build-machine) now selects Linux dependencies, Caddy and immutable image IDs for the target. The original config-only export failed on the containerd image store. Two ARM64 to amd64 runs of Core 14da2b5 checked 138 gems and emitted the same image digests. The second run uses ustar to omit host metadata. Its outer digest differs from the archive used on the trial host. RuboCop and both preview preflight scripts passed. Classic-store export and an ARM64 target remain to retest.

### WORK-20261214-43 — Isolate preview checks across POSIX shells

On macOS, environment assignments before a shell function persisted into later cases. The invalid port reached the next installer check and the remote endpoint reached the next host check. Each override now runs in a subshell. Both scripts passed on the same host, including 22 host scenarios. The read-only host probe also found the intended loopback port free on the shared Linux server. No services were installed by the probe.

### WORK-20261214-42 — Reduce repeated audience queries during delivery

On Core 062eca6 the [53-reader rehearsal](SES_QUALIFICATION.md#check-withdrawals-between-submission-batches) counted 31,097 SELECTs across two submission scans. Loading pinned identities and contact inputs in slices and limiting the final eligibility decision to the current claim reduced this to 1,103 with the same seed. The full approval and target consent are checked again for each claim. A late withdrawal, revocation, replay and another reader's changed input all behaved as required. A separate test crossed the 500-row input boundary.

Core passed 115 tests and 1,329 assertions. Five Ruby files passed lint. Chromium 156 passed approval, simulated marketing and unsubscribe flows. Pro 54e8af6 passed all three host modes and the browser backup comparison. No live emails or production rate measurement.

### WORK-20261214-39 — Rehearse a fresh build without clearing shared Docker caches

The optional `--no-cache` flag requests fresh BuildKit steps without pruning the engine. The [rebuild](LOCAL_PREVIEW.md#rebuild-without-docker-step-caches) from 25b14a0 verified 138 gem archives on the host after two direct container attempts received HTTP 403. The package completed in 170 seconds. Default packaging was also exercised on ca486ae. Missing, duplicate and misplaced option forms were rejected. Ruby lint passed. The archive contains the same runtime files as the candidate checkout.

### WORK-20261214-38 — Check shared host resources before transferring a preview

Moved the handoff probe into the [Core source workflow](LOCAL_PREVIEW.md#check-the-shared-linux-host-before-first-transfer). It checks Linux prerequisites, an existing directory, loopback port availability, Docker locality, platform and conflicting trial resources. A blocked prerequisite returns a distinct status from items requiring ownership review. Both shell suites passed. On Linux amd64 the check identified the two retained trial volumes and an active loopback listener without modifying them. The ca486ae runtime stays unchanged.

### WORK-20261214-37 — Verify a full one-click sample with an independently supplied public key

The optional [verification command](SES_QUALIFICATION.md#verify-a-complete-sample-against-a-trusted-public-key) runs outside the application and uses its own npm lock. Five tests passed on Node 24 and inside the ca486ae container with networking off and the test tools supplied separately. The first container run could not launch the helper directly from temporary storage. Invoking Ruby explicitly worked in both environments. The header, marketing and unsubscribe suites passed 35 tests and 409 assertions. No real message, DNS lookup, provider action or operator attestation was involved.

### WORK-20261214-32 — Hold manual SES test messages during recovery

On 394a420 the simulator accepted a setup email with dispatch paused. The SES adapter now declines both kinds of test message before constructing a client. The Core settings and preview screens show the pause in the user's language. See the [recovery limits](UPGRADE_DRILL.md#pause-scheduled-broadcasts-during-recovery). Full Rails passed 112 tests and 1,301 assertions. Four changed Ruby files passed RuboCop. No live sends.

### WORK-20261214-23 — Check the one-click header list in a private mailbox sample offline

The [operator guide](SES_QUALIFICATION.md) distinguishes a DKIM signature verification from the source-only header inspection. The targeted synthetic suites passed 35 tests and 409 assertions. Full Rails passed 109 tests and 1,264 assertions. RuboCop passed all three changed Ruby files. No provider access, mailbox data, external send or activation was involved. The Core runtime image from 325cb2a is unchanged.

### WORK-20261214-22 — Explain delivery outcomes without losing earlier confirmations

The [approval report](../agent/06_ACCEPTANCE_MATRIX.md#delivery-results--2026-12-14--work-20261214-22) now counts distinct attempts per event and shows a read-only page of 25 recipient results, including an unconfirmed filter. The prior summary lost evidence after a complaint. Full Rails tests passed 106 tests and 1,194 assertions. Zeitwerk, RuboCop, asset precompilation and the marketing, approval and opt-out browser runs passed. The 360 px screenshot exposed overlapping labels, which now stack. Synthetic data only.

### WORK-20261214-21 — Keep local completion evidence after an early delivery notification

The [signed receipt race](../agent/06_ACCEPTANCE_MATRIX.md#early-delivery-evidence--2026-12-14--work-20261214-21) failed before the fix. Marketing and unsubscribe tests passed 30 tests and 265 assertions after it. RuboCop passed both changed Ruby files. The SDK result and verified receipt remain separate. Live SES and SNS are pending.

### WORK-20261214-16 — Build and transfer a paused Core trial by image ID

The [packaged trial](LOCAL_PREVIEW.md#transfer-a-private-core-preview) keeps compilation on the build host. A disposable Linux amd64 fixture on 15a9b56 verified 138 locked archives, installed from fresh host caches, exported both images without tags and loaded them on the same engine. Local HTTPS took 17 seconds and 24 seconds after import. Chromium, image identity, pause settings and zero deliveries passed. An altered gem and an existing archive path stopped packaging. The preflight suite rejected missing, invalid and mismatched images. Buildx checks and RuboCop passed. Recorded times exclude the build, transfer and image import.

### WORK-20261214-14 — Select a loopback port without moving another site

The [shared-port rehearsal](LOCAL_PREVIEW.md#linux-cloud-rehearsal--2026-12-14) held an independent HTTP fixture on 8443 while the local preview used 127.0.0.1:18443. The install and reinstall took 31 and 23 seconds to trusted local HTTPS with cached dependencies. Chromium and the operator data checks passed. The fixture responded before the run and after teardown. Both Compose port mappings and the read-only validation suite passed. No public listener or real VPS was used.

### WORK-20261214-11 — Hold recurring broadcast work while reconciling a restore

The [recovery switch](UPGRADE_DRILL.md#pause-scheduled-broadcasts-during-recovery) holds due schedules and existing marketing claims without marking them attempted. The full Core suite passed 103 tests and 1,107 assertions. The targeted marketing and approval suites passed 35 tests and 266 assertions. Zeitwerk and RuboCop passed. Compose rendered both values for web and worker. This process setting does not stop in-flight requests, manual tests or unrelated integrations.

### WORK-20261214-09 — Rehearse cross-version upgrades and replay a later withdrawal

The [upgrade drill](UPGRADE_DRILL.md) migrated a2c7362 to 8e4a0e6, repeated preparation and restored the old application from a separate primary snapshot with fresh auxiliary databases. Legacy claims produced no submission attempts. Replaying an independently supplied later unsubscribe twice retained exactly two opt-outs. A disposable copy with an empty event pipe failed at rollback as expected. Both Ruby files passed RuboCop and the approval and marketing suites passed 33 tests and 251 assertions. Only synthetic test stores were used.

### WORK-20261214-07 — Check local Docker prerequisites before starting the preview

`./install.sh --check` reported Docker 29.9.2 on Linux amd64 and Compose 2.40.3 without creating preview storage. The previous ownership pipeline could hide a Docker query failure. `test/preview-check.sh` passed with a Docker double, including failed queries in all four modes, context precedence, a conflicting owner and a failed Compose validation. The [guide](LOCAL_PREVIEW.md) distinguishes these checks from installation and public VPS qualification.

### WORK-20261214-06 — Check the closed bootstrap URL without navigating to an empty 404

Chromium 156 reported a navigation failure for the empty response. The test now checks the HTTP status in the same cookie context without following redirects. `test/local-preview.sh` passed in the [Linux cloud rehearsal](LOCAL_PREVIEW.md#linux-cloud-rehearsal--2026-12-14) with cached layers. The original synthetic contact remained readable after reinstall and no deliveries occurred. Registry access and public VPS testing remain separate.

### WORK-20261214-05 — Keep the runtime image usable with a private checkout

For S5 NFR-03-AC-01, a Linux archive extracted under `umask 077` reproduced `Permission denied -- bin/rails` during database preparation. After normalizing modes on the two final image copies, the non-root build check and `db:prepare` passed. The [preview guide](LOCAL_PREVIEW.md) records the BuildKit prerequisite. The isolated build used verified local gem and npm caches after a registry 403. This check covers file access only.

### WORK-20261213-09 — Record the signed-in browser workflow with synthetic recipients

The [recording option](ASSISTED_DRAFTS.md#record-the-separate-approval-workflow) uses a separate browser context after login. The real local UI submitted a two-person broadcast to an authorized reviewer and recorded a later opt-out. One simulated acceptance and zero confirmed deliveries remained. The mobile path also passed with recording turned off.

### WORK-20261213-08 — Test a local Core installation and persistent encrypted data

The [local preview](LOCAL_PREVIEW.md) builds Core, runs Caddy, Puma and Solid Queue, and keeps the SQLite stores and instance keys between runs. The [acceptance check](../agent/06_ACCEPTANCE_MATRIX.md) refused missing and mismatched keys and confirmed the original encrypted contact after rebuilding. The timings apply to a warm Docker cache.

### WORK-20261213-07 — Connect workspace tools and model suggestions to human review

Personal bearer tokens can read counts or suggest copy using the application MCP endpoint. Both that path and the two model presets feed an encrypted, private suggestion. Confirmation rechecks authority and saves one draft without an audience or sender. The [guide](ASSISTED_DRAFTS.md) covers credentials, limits and the [local checks](../agent/06_ACCEPTANCE_MATRIX.md). The full Rails suite passed 101 tests and 1,092 assertions. The Pro mounted recovery drill also passed.

### WORK-20261213-03 — Submit approved email claims once and reconcile signed SES events

Bound the marketing profile to human review, retained local-only claims by default and checked each frozen identity again at submission. The sender adds a postal footer and HTTPS one-click unsubscribe headers. The landing page also offers a separate workspace-wide email opt-out. The worker commits an uncertain attempt before network I/O. Signed, account-scoped SES events can resolve it without a second send. Permanent bounces and complaints suppress the original address. Address digests now retain their SQLite text binding immediately after a subscription update.

The [local checks](../agent/06_ACCEPTANCE_MATRIX.md#marketing-delivery--2026-12-13--work-20261213-03) used intercepted SDK calls, temporary stores and synthetic signing material. No live delivery, inbox verification, provider configuration or deployment was performed.

### WORK-20261213-01 — Recheck the admin candidate, MCP fixture and email compiler

Moved the host from Rails AI Admin 1.0.0.pre.2 to 1.0.0.rc1 and the isolated MCP fixture to 1.13.1. Updated Liquid, URI, REXML, net-imap and action_text-trix within their patch lines. The host has no resource named `tasks` and leaves the engine's assistant and MCP endpoints disabled. No host migration was needed.

On Ruby 4.0.10, `bin/rails test` passed 74 tests and 822 assertions. The [acceptance matrix](../agent/06_ACCEPTANCE_MATRIX.md) records the local browser and loopback checks. Bundler Audit found no matches in the host or fixture with advisory database `b1a41cd1`, and Brakeman reported zero warnings. Both npm audits returned zero findings after [isolating three overrides in the compiler](DEPENDENCY_FINDINGS.md#compiler-audit-follow-up--2026-12-13). Rebuilding preserved the studio letter HTML.

### WORK-20261210-01 — Render a studio letter and test it against the signed-in mailbox

Operators can save an HTML format, review an identity's HTML or plain text at desktop and phone widths, and request a test addressed to their own login. The MJML layout is compiled offline, Commonmarker renders the authored Markdown, Liquid provides scoped identity fields and Premailer inlines CSS. Request tests cover scope, permission and superseded approval. Chromium confirmed both message parts against synthetic SES with zero production deliveries and no additional contacts. Marketing dispatch, provider receipts and final DKIM verification remain open.

### WORK-20261208-05 — Adopt native mandatory contact CSV review

Updated the locked admin engine to 1.0.0.pre.2 and removed the contact import controller prepend. The conventional engine mount helper enables admin request log filtering, with the original URL helper retained for callers. The large-file check now offers review, the legacy submit action creates a draft, and the existing interruption and unsubscribe regressions pass. Chromium confirmed all 125 records through Solid Queue.

### WORK-20261208-03 — Review and resume workspace contact CSV imports

Workspace administrators review a mapped CSV before creating contacts. A local 125-row Chromium run with a Solid Queue worker reached the final receipt. Request tests lose a continuation after 25 rows, resume with the engine scan, replay completion, preserve an existing topic opt-out and stop the remaining rows after role loss. Imported identities have no marketing permission. The assistant portion of FR-12-AC-02 remains open.

### WORK-20261208-01 — Govern workspace records through the mounted admin

Registered eight operational resource types with scoped rows and explicit fields. The workspace name edit records its actor, workspace, changed field and UI origin. A two-workspace request suite exercised list and detail isolation, approval ownership through the broadcast, denied writes and revoked administrator access. Chromium renamed the active workspace and opened its history. The MCP fixture and storage qualification were rerun independently. Reviewed imports above 100 rows and assistant-confirmed changes remain open.

### WORK-20261207-05 — Preview personalized email for a specific workspace identity

The saved draft opens a read-only, plain-text preview with paginated identity selection. Liquid renders the selected name, email and locale in the subject and body. Editing checks syntax and supported fields, and approval fingerprints bind the referenced inputs. Verified a secondary address, a foreign identity, missing values, escaped text, changed consent and name, and both existing canonical digest vectors. Core passed 63 tests with 603 assertions. The browser journey covered desktop and mobile previews and the scheduling path. Responsive settings controls also constrain long inputs. HTML/MJML and provider delivery remain open.

### WORK-20261207-03 — Register approved schedules and prepare frozen deliveries when due

Scheduling an approved UTC broadcast records suppressed recipients immediately. The due worker rechecks the approval and frozen identity versions, atomically claims the schedule and persists one delivery per contact and channel. Verified early, repeated, revoked and superseded schedules, an interrupted write with successful replay, content locking and competing Rails processes. Local Chromium showed one suppressed and one locally claimed recipient. Core passed 60 tests and 576 assertions, Zeitwerk, RuboCop and Brakeman. Both browser workflows and the three Core/Pro host configurations passed. This slice ends before provider submission.

### WORK-20261207-02 — Recheck and revoke approved frozen audiences

Added an eligibility check for original address versions and an audited revocation that preserves the original decision. A synthetic Chromium session submitted and approved a two-contact segment, withdrew one permission, observed one eligible and one blocked, then revoked the approval. The browser also reran the draft path. The Core suite passed 56 tests and 541 assertions. Zeitwerk, RuboCop, Brakeman and the three Pro host boot modes passed. Mobile and desktop screenshots accompany the browser check. Recorded a minimal Ruby json canonical integer reproduction for upstream documentation. Coverage ends at local eligibility review.

### WORK-20261207-01 — Freeze workspace broadcast submissions and record human decisions

Operators can save plain Markdown content, a sender, a UTC schedule and a saved segment on a draft. Submission fixes the intended audience and content. A live workspace approver can accept or reject the identified request. Same-size membership replacement, changed content and sender edits invalidate earlier review. Isolated synthetic database qualification matched both adopted recipient and intent fingerprint vectors and blocked both unresolved identity cases. The full suite passed 54 tests with 529 assertions. Approval does not start delivery.

### WORK-20261206-22 — Isolate dependency findings from segment qualification

The dependency log includes two standalone reproductions, observed versions, upstream contribution leads and current project handling. Brakeman 8.1.1 reported a SQL warning on a class-local formatter and cleared after a name-only change. sqlite3-ruby 2.10.2 returned equality for adjacent out-of-range Ruby integers through SQLite REAL binding. Both examples contain only synthetic data. No issue or patch has been sent upstream.

### WORK-20261206-21 — Build, preview and save workspace contact segments

The visual editor previews nested AND/OR groups over contact columns, JSON attributes and subscribed channel identities. The saved view recomputes current membership and lists the first ten matches in contact ID order. Synthetic tests verified isolation, typed JSON comparisons, zero matches, role changes, and rejection of invalid predicates before querying contacts. Chromium saved and reopened a two-contact segment and captured the desktop editor and mobile result. Natural-language generation, MCP and broadcast approval integration remain open.

### WORK-20261206-20 — Pin an email identity when preparing a broadcast audience

A workspace editor can create an email broadcast draft and add a contact from the chosen address’s topic-permission page. Selection checks current consent and stores the contact, identity and address version. Refresh rechecks that exact selection. An opt-out, a change and reversal of the address, or deletion blocks the row. Duplicate submissions preserve the row. A replay of old consent cannot reactivate an inactive identity. Chromium exercised the real pages with a synthetic contact. Approval, both execution gates and suppressed Delivery records remain open.

### WORK-20261206-19 — Record marketing permission for a specific address version and topic

Editors and administrators can record the consent source and UTC grant time on a contact identity. The source is encrypted, and the saved record identifies the operator. Replays preserve the original evidence. Opt-outs take precedence, and an address change requires fresh evidence even if reverted. Viewers can read the evidence. The synthetic request suite passed 3 tests with 33 assertions.

### WORK-20261206-18 — Keep topic opt-outs across addresses on the same contact and channel

New recipient links bind the original contact and atomically record a channel/topic opt-out alongside the original address record. The contact detail page merges both scopes. Added addresses inherit the channel opt-out. Older address-only links retain their previous scope. Six synthetic request tests passed with 62 assertions, and the standalone contact/recipient browser flow passed.

### WORK-20261206-17 — Show each address’s unsubscribed topics on the contact page

The contact detail page lists saved topic opt-outs beside the matching channel identity. A loopback Chromium session opened a recipient link, submitted the email opt-out without cookies, then signed in and verified that only the email row displayed the topic. The browser also checked that the contact form fits desktop and mobile widths. Three synthetic screenshots accompany the re-entry instructions.

### WORK-20261206-16 — Record anonymous one-click topic opt-outs

The recipient landing page displays the authenticated topic and channel. A form-encoded one-click POST records one opt-out for the workspace, channel, address digest and topic. Replays preserve the initial timestamp. The stored scope survives contact recreation and follows the original address if an identity changes. Synthetic request tests covered GET, cookie-free POST, invalid tokens, isolation and persistence. The Core suite passed 32 tests with 335 assertions. Mail generation, DKIM and dispatch enforcement remain open.

### WORK-20261206-15 — Verify contact creation and binding in Chromium

Chromium 159.0.8154.6 signed in to a temporary host, created a Feishu contact, added email and Slack, then reopened the same record from the list and checked all three saved identities. The check uses synthetic data and loopback HTTP.

### WORK-20261206-14 — Attach multiple channel identities to a contact

The contact detail page accepts additional channel identities from workspace administrators and editors. The first email populates the contact email and domain in the same transaction. Additional email addresses preserve that choice. Synthetic requests attached email and Slack to one Feishu contact, verified duplicate rollback and denied writes after demotion or removal. The full suite passed 28 tests with 288 assertions. Delivery selection and per-topic suppression remain open.

### WORK-20261206-13 — Create contacts with a workspace channel identity

Administrators and editors can create a contact from the workspace and open its channel details. Synthetic request tests covered email-free creation, encrypted normalized email, duplicate rollback, cross-workspace isolation, live role changes and the composite foreign key. The full host suite passed 25 tests with 246 assertions on Ruby 4.0.10. Additional identity binding and channel opt-outs remain open.

### WORK-20261206-12 — Read regional SES account sending status

Workspace administrators can check a saved SES account before sending a test. The adapter signs a regional GetAccount request with the saved key. The synthetic responses covered production access, sandbox access, disabled sending, missing flags, denied access and timeout. The Rails suite passed 21 tests and 197 assertions. Chromium exercised the disabled result from the workspace form.

### WORK-20261206-11 — Verify the standalone channel form in Chromium

Chromium signed in, followed workspace navigation, saved the SES sender and region, and verified that both credential inputs were empty on return. The setup message produced one locally intercepted request and an unknown-outcome notice on simulated timeout.

### WORK-20261206-10 — Submit a fixed SES setup email to the signed-in administrator

The registered SES sender signs one request to the selected region outside database transactions. A provider message ID indicates acceptance. An ambiguous response or network failure leaves acceptance unknown. The HTTP substitute observed one request per submission and no retries. Core Rails passed 20 tests and 186 assertions. These results cover the local adapter and authorization paths.

### WORK-20261206-09 — Configure an encrypted Amazon SES channel per workspace

The workspace administrator can save sender, region and an encrypted credential pair. Blank credentials preserve the pair and incomplete rotation leaves the saved account intact. Core Rails passed 17 tests and 174 assertions. Synthetic configuration checks opened no provider connection.

### WORK-20261206-08 — Select the default workspace model

The first configured preset becomes active. Workspace administrators can switch the default atomically between saved presets. The upgrade selects an existing sole preset and leaves multiple existing presets for explicit selection. A temporary SQLite migration check covered both cases, rejected a duplicate active preset and reverted the column. The Rails suite passed 15 tests and 149 assertions.

### WORK-20261206-07 — Manage workspace model settings in Core

Workspace administrators can open Model settings from the workspace, save or rotate a key, and check a saved preset. Core scopes each request to the active membership. Invalid edits preserve the previous settings. The Rails suite passed 14 tests and 138 assertions. The mounted-host check exercised the metadata action with a stub provider.

### WORK-20261206-06 — Check saved model access through provider metadata

The SDK uses the saved workspace credential with the preset provider. The metadata check refuses network access inside a database transaction and returns bounded diagnostics. Core Rails passed 12 tests and 115 assertions. WebMock intercepted both providers and exercised denied, rate-limited, malformed, redirected, missing-model and timeout responses. Live provider access remains unverified.

### WORK-20261206-05 — Store encrypted model credentials per workspace

Added workspace-owned model settings for OpenAI and Anthropic. Each workspace can save one model per preset. Active Record encrypts keys with instance field encryption material and filters them from diagnostics. The database enforces uniqueness per workspace and provider.

On Ruby 4.0.10 the Rails suite passed 9 tests and 99 assertions, including 3 model storage tests and 14 assertions with synthetic keys. The [acceptance matrix](../agent/06_ACCEPTANCE_MATRIX.md) records the storage scope. Provider connectivity remains open.

### WORK-20261206-04 — Establish first-operator, session and workspace boundaries

Installed persistent bcrypt accounts, revocable sessions and member-scoped workspace switching. Only a short-lived credential issued on the local terminal can bootstrap the first operator. The two-claimant SQLite check observed one operator and one default workspace. The invite gate and request throttle apply to the live web paths. A workspace administrator loses admin access on demotion. The owner confirmed Ruby 4.0.10 as the shared runtime.

The Rails suite passed 6 tests and 85 assertions. Desktop Chromium and the touch profile each completed three admin round trips through the persistent sign-in path. Fixtures used disposable credentials. See the [acceptance matrix](../agent/06_ACCEPTANCE_MATRIX.md) for the remaining S1 scope.

### WORK-20261206-03 — Qualify the four SQLite databases and mounted admin in the Rails host

Added the Core Rails host, its four Solid component databases, distinct workspace and admin layouts, the outbound-call transaction guard and the four extension registries. Browser credentials and delivery fixtures are created inside local test runs. The production admin denied access without an operator context.

A clean checkout built the workspace bundle and production assets. The storage suite completed 50 jobs on 3 threads during 50 foreground reads and passed 98 assertions. Real loopback writes from both adapters ran at transaction depth zero. Desktop Chromium, touch-emulated Chromium and Mobile Safari on the iOS simulator exercised the workspace/admin boundary. The [acceptance matrix](../agent/06_ACCEPTANCE_MATRIX.md) records browser profiles, input methods and test scope.

Rails eager loading, registry tests, RuboCop, Brakeman and Bundler Audit passed. The independent MCP qualification passed its 126 assertions again. Application-level workspace authorization and real delivery adapters remain implementation work.

### WORK-20261206-02 — Verify workspace and OAuth credentials on one MCP endpoint

Added a test-only Rails host backed by SQLite and Doorkeeper. The official Ruby SDK drives both ends of the loopback MCP exchange. The client follows discovery and dynamic registration, the member approves a workspace, and both credential types exercise the same tools and authorization checks. The demo records only request methods, paths and status codes.

`bin/test-mcp-s0` passed 15 tests and 126 assertions on macOS. The [matrix](../agent/06_ACCEPTANCE_MATRIX.md) records which requests crossed TCP, the denial cases, and the outstanding checks against application models and desktop clients.

### WORK-20261206-01 — Adopt the RelayMill Core 1.0.0 baseline

Recorded the immutable content and registration commits in the [baseline receipt](../../SPEC_BASELINE.md). The [acceptance matrix](../agent/06_ACCEPTANCE_MATRIX.md) assigns the first checks to this repository. This handoff records the scope and pins; runtime checks are pending.
