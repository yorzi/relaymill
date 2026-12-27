# Rehearse a Core database upgrade and rollback

Run `bin/test-upgrade` from a Core Git checkout with Ruby 4.0.10, Git, tar and the locked test gems installed. Invoke the executable directly so each child selects its own bundle. Git must contain the historical commit `a2c736249ed964ccf678c891e64a2f5d5cd403d1`. The script prints both revisions. The candidate application comes from committed HEAD. Uncommitted application changes are excluded.

The drill uses temporary Git archives and SQLite databases, synthetic keys, no workers and no live provider. It removes the temporary directories on exit. It accepts no path to a live database. Never substitute customer data.

| Phase | Expected result |
|---|---|
| Seed | The old application approves a two-reader broadcast. One reader withdraws. One legacy claim and one suppressed row remain. A pending dispatch job marks the old queue. SQLite writes a consistent primary snapshot. |
| Upgrade | The candidate runs `db:prepare`. The legacy claim remains ineligible for marketing submission. Running the submission job creates zero attempts or receipts. The first reader now opts out too. |
| Restart | A fresh candidate process repeats preparation and checks both encrypted addresses, consent records and opt-outs. The same pending job remains. |
| Rollback | The old application opens a copy of the original primary snapshot alongside fresh queue, cache and cable stores. It confirms the later withdrawal is initially missing, then replays it twice from an independent pipe. Both withdrawals must remain, with no duplicate rows or queued jobs. |

All four probes validate the database paths, SQLite integrity, foreign keys, migration state, closed bootstrap and delivery history. WebMock checks for zero HTTP requests during each probe. Require all four phase summaries and a successful exit.

The candidate also creates and destroys one extra synthetic contact after the seed snapshot. Both candidate boots must see the deletion evidence and only the two original contacts. The historical code lacks the deletion table. That additional contact never existed in its snapshot, so this test does not demonstrate replay of an earlier contact deletion on an old build.

## Check invitations and staff withdrawals on stopped copies

Use two independent [stopped primary snapshots](#compare-access-metadata-before-switching-copies). With dispatch held, compare each direction separately. The second argument identifies the copy being evaluated for use.

```sh
bundle exec bin/compare-mcp-access --restore-review "$SOURCE_PRIMARY" "$REVIEW_PRIMARY"
bundle exec bin/compare-mcp-access --delivery-review --include-suppressions --compare-scopes "$SOURCE_PRIMARY" "$REVIEW_PRIMARY"
bundle exec ruby test/mcp_access_comparison_test.rb --seed 61264
```

Both review modes hold the switch if the proposed copy has **any** unused, unrevoked invitation. This includes expired codes. Expect `review_invitations present=N` only when the count is positive. The source may still contain pending invitations. Retain a fresh review copy with the old codes invalidated. Do not edit either snapshot to force a match.

The delivery check with `--include-suppressions` also reports differences in `manual_email_opt_outs` even without `--compare-scopes`. The key is workspace, contact, channel and topic. The comparison uses staff account ID, source category and original creation time. Reassigning local withdrawal IDs alone leaves attribution unchanged. The independent comparison of raw withdrawal rows can still report different IDs. Keep dispatch paused on any discrepancy. Verify account identity and history independently. A shared numeric ID alone does not identify the same person on unrelated databases.

These additional lines are absent at zero. Older stores without the corresponding migration are readable. A table missing after its migration, ambiguous evidence or an unreadable reference stops the check without partial results. Expect exit 1 for reported differences and exit 2 for an invalid comparison. The command never issues invitations, changes permissions or merges withdrawals.

## Check the open job index

Queue migration `20261217010000` adds a non-unique index for unfinished jobs with a concurrency key. It supports looking up several keys for the same job class. It does not grant a lock or decide whether to retry. Building it takes disk space and can delay writers. Check capacity and stop workers and schedulers before preparing a disposable copy.

1. Run `bin/test-storage-s0` and repeat with `--concurrent`. On a fresh test queue, the lookup must use the open job index and return both matching keys. Exclude a completed job and an unkeyed job.
2. For an upgrade, use a separate checkout of `6150750e` and a new private test storage directory. Set `RAILS_ENV=test` and `RELAYMILL_STORAGE_DIR`, unset database URL and schema overrides and run `bin/rails db:prepare`. Use synthetic jobs only. Record three ready rows, one claimed row and one completed job, including a repeated key and a missing key. Save the full job, ready and claimed rows ordered by ID outside the database.
3. In a disposable checkout of the new version, keep the same storage path and run `bin/rails db:prepare` twice. Compare the rows after each boot. Check SQLite integrity and foreign keys. Confirm the class and key lookup uses `index_solid_queue_jobs_on_open_keys`.
4. Only in this disposable checkout, run `bin/rails db:migrate:down:queue VERSION=20261217010000`. Repeat the comparisons with the index absent. Run `bin/rails db:prepare` again and confirm the index returns. Discard the test checkout and stores. This rollback check covers the queue index alone. Keep restored queues empty in the separate recovery drill.

On 2026-12-17, all five snapshots matched on Linux amd64 with Ruby 4.0.10 and SQLite. Fresh storage passed four tests with 107 assertions. Three consecutive concurrent runs passed four tests with 109 assertions each. The application suite passed 402 tests with 8,554 assertions. These results do not establish production throughput or the space required for a live upgrade.

## Carry scan jobs across a stopped upgrade

Run `bin/test-dispatch-upgrade` directly from a Core checkout with the locked gems, Git, tar and history back to `ec14d4422afcc57deedae69935a7559f63b4fddd`. The command uses that revision and the committed HEAD. It creates fresh SQLite databases in a temporary directory, holds dispatch on every boot and removes the copies on exit. No background worker is needed.

Each phase compares the pending job records with the previous checkpoint. Only the three dispatch scan classes in the test queue are claimed. After those jobs finish, the drill checks that their concurrency slots are available. It then enqueues 30 more ticks per class. The counts below include only pending scan jobs.

| Boot | Incoming | After 30 ticks per class | Expected behavior |
|---|---:|---:|---|
| Previous | 0 | 61 | Broadcast starts and sequence steps each queue 30 jobs. Email submission keeps one. |
| Upgrade | 61 | 3 | The new worker accepts earlier jobs without a key. All three classes now keep one tick each. |
| Restart | 3 | 3 | The same revision reopens the live copies. |
| Fallback | 3 | 61 | The previous revision opens a separate copy of all four closed stores from the upgrade. It releases the newer slots. |
| Reapply | 61 | 3 | The new worker reads the fallback queue and limits each class again. |

WORK-20261226-05 · Cloud Linux amd64 with Ruby 4.0.10, earlier Core `ec14d44` and updated worker `c855784`. Both runs passed all five boots. Background records for 45,000 waiting and 5,000 claimed jobs retained the same digest. No deliveries or attempts were created. Running the old revision in both roles stopped at the upgrade check because it retained the old tick counts.

Keep workers stopped together during a version change. These are synthetic, paused source boots. They do not exercise a rolling update, recover a lost worker or authorize resuming delivery. [Check due work and opt-outs after a hold](SES_QUALIFICATION.md#check-all-three-dispatch-scans-under-load) separately.

### Repeat the dispatch drill with two Core images

Load the two trusted Core images on the same local Docker engine. Use complete image IDs from the verified builds. Both must target the same Linux architecture. With Ruby 4.0.10 run the following from the checkout containing the drill.

```sh
bin/test-dispatch-upgrade --images "$PREVIOUS_ID" "$CANDIDATE_ID"
bin/rails test test/packaged_upgrade_test.rb --seed 2632
```

Each phase uses a fresh read-only container with networking disabled, no host mount and no scheduler. The drill supplies fresh synthetic key material through standard input. The child prepares four databases, verifies their paths, integrity and foreign keys, then runs only the three named scan jobs under dispatch pause. After the child exits, a nonempty journal or WAL stops the transfer. The driver keeps the closed upgrade snapshot outside both containers. Restart and fallback receive independent copies of that snapshot. Reapplication must consume the jobs returned by fallback.

WORK-20261226-06 · Cloud Linux amd64. The images below passed all five rows in the preceding table. The source run at the same revisions matched. Each branch retained all 45,000 ready and 5,000 claimed background jobs with identical row digests. No delivery or attempt was created. The five focused tests passed with 52 assertions. They cover invalid stores, ambiguous results, nonmatching scan counts and a restart checkpoint substituted for the fallback input.

| Core revision | Local image ID |
|---|---|
| `ec14d4422afcc57deedae69935a7559f63b4fddd` | `sha256:f8e0a11dd993066f265403268c960095e333acb6e654c717c93e9b49808b98a6` |
| `e0902725fb8131a5db0a567f7bf1cb111dbfa685` | `sha256:51f4659906282e32d6885317dca9937dcd53f753af451b2ab572ba5c272e1568` |

Keep dispatch paused when switching workers. The fixture has no live audience and does not establish safe mixed-version operation or permission to resume delivery.

### Check withdrawals and expired steps after a backlog

Use the verified candidate ID from the preceding table on a local Docker engine. Keep any real installation paused. The commands below create separate disconnected containers. Only the synthetic test processes inside the containers change hold settings or advance their clocks.

```sh
ruby test/upgrade/packaged_due.rb "$CANDIDATE_ID"
ruby test/upgrade/packaged_schedule.rb "$CANDIDATE_ID" --scope-review
ruby test/upgrade/packaged_schedule.rb "$CANDIDATE_ID" --delivery-review
```

Each command covers operator pause and restore review separately. The due work check creates three historical mock acknowledgments, uses two of them to start a sequence and schedules a broadcast for the same two readers. Both scan jobs are already claimed when 30 duplicate ticks per class arrive. Only those two jobs may remain. Applying the hold before execution must leave both sequence entries open and the broadcast scheduled.

On the next boot, advance beyond the first step's deadline. Withdraw both topics for the first reader while the hold is still in place. Allow two fresh rounds of scans inside the test only. Expect the first entry to stop for suppression and the second for expiry. No sequence delivery may exist. The first broadcast recipient must be suppressed for unsubscription. The other recipient must have exactly one waiting claim. The drill does not run a submission worker. Any call to the mail adapter fails the check.

WORK-20261226-07 · Cloud Linux amd64, Ruby 4.0.10, Core `e090272`. All six combinations passed. In the due work runs the three historical attempt rows were unchanged and there were zero transport calls. The prior image `ec14d44` failed the new probe under operator pause. In separate scope checks both withdrawal scopes survived reopening. The guide and access pages prohibited storage. The delivery checks distinguished a waiting claim from an unconfirmed attempt after restart. These checks do not confirm any provider outcome or authorize a retry.

## Measure the index on a stopped queue

Run `bin/test-queue-upgrade` on a development checkout. Without arguments it runs the source rehearsal. It creates private test databases, clears database URL and schema overrides, and starts no workers. It first reverses queue migration `20261217010000` on an empty database. It then creates 50,000 unfinished jobs with long keys (45,000 ready and 5,000 claimed), 5,000 completed jobs and 500 ready jobs without keys. These synthetic rows have no executable payloads.

Check the first upgrade, another migration pass, reversal and reapplication. Each pass must preserve the ordered contents of all three tables, SQLite integrity and foreign keys. The lookup must find one ready and one claimed key and exclude a completed one. Only the indexed passes should use `index_solid_queue_jobs_on_open_keys`. A successful run prints the counts and removes the test stores.

On 2026-12-17 three runs on shared Linux amd64 with Ruby 4.0.10 gave the following times in milliseconds. The timer covers the Rails migration call, excluding application startup, fixture creation, checkpoints and verification.

| Run | First upgrade | Reversal | Reapply |
|---|---:|---:|---:|
| 1 | 65.72 | 4.63 | 45.31 |
| 2 | 50.19 | 13.16 | 46.46 |
| 3 | 61.40 | 8.52 | 73.38 |

All rows matched in each run. Both builds of the index increased space in use by 5,050,368 bytes per build, measured as the change in occupied SQLite pages multiplied by the page size. Reversal freed those pages for reuse. The database file can stay the same size. After a checkpoint and truncation before each timed migration, the write-ahead log measured 5,096,472 bytes immediately after each build and 28,872 after each reversal.

These figures omit temporary sort space, backup space and concurrent writes. Measure the actual key lengths, peak filesystem usage and writer delays on an isolated copy before scheduling downtime. Keep the pre-upgrade backup until the application and queue checks pass.

## Carry a stopped queue between two images

Use a local Docker engine and two independently verified Core images of the same architecture. Match the older [access review build](LOCAL_PREVIEW.md#access-review-build--2026-12-17) and the [stopped queue build](LOCAL_PREVIEW.md#stopped-queue-build--2026-12-17). Set the two variables to the full application image IDs including the `sha256:` prefix.

```sh
bin/test-queue-upgrade --images "$PREVIOUS_IMAGE_ID" "$CANDIDATE_IMAGE_ID"
bin/test-mcp-upgrade --tool-lists --images "$PREVIOUS_IMAGE_ID" "$CANDIDATE_IMAGE_ID"
```

The queue command creates the [synthetic backlog](#measure-the-index-on-a-stopped-queue) in the older image. Each container boots with dispatch paused, no network and no host directory mounted. The runner passes the four closed SQLite files in memory. It rejects missing, duplicate, invalid or extra entries. A pending write-ahead log or rollback journal stops the transfer. No worker consumes the jobs.

| Phase | Application | Expected queue |
|---|---|---|
| Seed | Previous | 55,500 jobs without the new index |
| Upgrade and restart | Candidate, two separate boots | The migration and partial index are present. The lookup uses the index. |
| Reverse | Candidate | Only the queue index migration is reversed. |
| Fallback | Previous | The old code reopens the same rows without the index. |
| Reapply | Candidate | The index and query plan return. |

At each boot compare ordered row digests for jobs, ready executions and claimed executions against the initial values held outside the containers. Require SQLite integrity and foreign keys, the expected migration history and the same two open keys. This tests an in-place schema change while writers are stopped. Restoring a backup still requires fresh auxiliary stores and an empty queue.

On 2026-12-17 all six boots passed on Linux amd64 with 55,500 jobs, 45,500 ready executions and 5,000 claimed executions. Swapping the image order failed during seed. The [separate permission rehearsal](#check-the-token-list-across-an-upgrade) passed on the same pair. The source drill also passed. The application suite passed 404 tests with 8,565 assertions. Live writer delays, peak disk use and an actual host cutover remain open.

## Check attachment scope

Expect `no attachment store` during seed, upgrade, restart and rollback. Run both `bin/test-upgrade` and `bin/test-upgrade --image CORE_IMAGE_ID`. Each phase checks for the Active Storage engine and model API, looks for Active Storage tables in all four SQLite databases and inspects only the disposable storage directory. The four databases, their SQLite sidecars and a local test log are the only allowed regular files. An unexpected file, directory or symlink stops the drill.

This covers the standard installation and the operations above. It cannot establish the contents of a separate object store or a custom host path. If a build adds file storage, freeze an independent inventory with checksums, restore those files and compare them before accepting rollback. Never point the probe at an existing installation.

## Preserve engagement links

Migration `20261214000500` can be reversed only while all three new tables are empty. After any grant or issued link, keep a compatible application, schema, public origin and keys serving existing redirects with dispatch paused. Older builds cannot resolve these links. Preserve registered URLs and attempt references. Reconcile later revocations, deletion records and event expiry before opening a restored copy. Do not replace current permission state with a stale snapshot. Check a synthetic redirect without following it and confirm paused requests record nothing. See [email engagement](EMAIL_ENGAGEMENT.md).

## Preserve unsubscribe attribution

The migration adds the optional link digest and first attributed withdrawal time to delivery attempts. Old attempts remain unassigned. The existing encrypted unsubscribe link continues to work on the previous application. Reversing this migration stops once a digest or withdrawal time exists. Never discard the newer primary to bypass this check.

During a rollback retain the newer records separately and reconcile all withdrawals, including those arriving while the old version is active. Older versions can enforce an opt-out but cannot identify its originating attempt. Keep dispatch paused until the recipient preferences and post-snapshot delivery history have been checked. Use the [report checks](../../RE_ENTRY.md#review-unsubscribes) and the migration test on a disposable database.

## Preserve sequence deliveries

Migration `20261214000700` retains broadcast targets and adds distinct version, enrollment and step references to deliveries. An older enrollment-only approval lacks the dispatch terms. Its outstanding work must stop, and later approval cannot claim its due steps or reset period usage. Recheck the current UTC period before resubmission.

Keep dispatch paused in every process on both sides. Preserve each delivery, original attempt reference, provider evidence and linked retry with the exact sequence version and next due time. A receipt can still update the original delivery during the pause. It cannot start a new step until dispatch resumes and the original terms are checked again. Do not resume from a primary that lacks evidence of later attempts. The migration refuses reversal when any sequence delivery exists. Use the earlier application with its own original snapshot, isolate all outbound traffic and reconcile separately before any cutover.

## Preserve attempt history

Migration `20261214000300` keeps existing attempt and receipt IDs. It allows one original attempt per delivery and one authorized successor per rejected attempt. It refuses reversal after storing refusal evidence or an authorization. Exercise this separately with `bin/rails test test/delivery_retry_migration_test.rb` against an isolated test environment. The migration test uses a disposable in-memory database with existing linked rows.

Keep dispatch paused during upgrade and rollback. A release that assumes one attempt per delivery cannot interpret a newer chain. Use a matching snapshot and reconcile every later submission, rejection, withdrawal and complaint. Any recovery tool must retain the previous attempt ID, authorizing user ID and refusal code alongside each original attempt and compare this evidence before cutover. Treat missing history as unresolved. An old snapshot alone cannot authorize a retry.

## Preserve contact deletion evidence

When the application destroys a contact, the same transaction records the workspace, original contact ID, deletion time and a keyed fingerprint of the persisted contact, identities, permission records and contact-specific opt-outs. Recovery uses these fields to reject changes to a candidate for deletion. The record contains no copy of the deleted address or message. Keep it private. The original instance keys and a matching application version are required. Workspace removal also removes its deletion records. Direct SQL, callback-free deletes and removals before this migration leave no such proof.

Never infer a deletion from a missing row or an address match. Preserve independent evidence before retiring a source. A schema downgrade refuses to discard a populated deletion table. For a rollback use a separate copy of the earlier snapshot, reconcile later changes and keep dispatch paused if evidence is missing.

## Rehearse the packaged runtime

Use the first full image ID from a trusted [Core preview](LOCAL_PREVIEW.md#transfer-a-private-core-preview) already loaded on a local Docker engine. Match it to the recorded revision and archive digest. No image is pulled. On a builder with a different CPU, configure target emulation first.

```sh
bin/test-upgrade --image "$CORE_IMAGE_ID"
```

The old code still creates the synthetic seed and later reopens the rollback snapshot locally. The selected image replaces the candidate checkout for both intermediate boots. It receives only the four closed synthetic stores, newly generated key material and the test probe over stdin. A nonempty write-ahead log stops the transfer. The image runs as UID 1000 with read-only application files, temporary writable stores, dispatch paused, no network and no host bind mounts. It must migrate the stores, preserve the legacy job, record the later withdrawal and pass a second preparation and probe. Only the synthetic withdrawal token travels back over a private pipe. The sender and scheduler never start.

On 2026-12-14 the amd64 image from `14da2b5` applied the two migrations and then failed trying to overwrite `db/schema.rb`. Verify the actual migration state before retrying any failed install. Production schema dumps are disabled from `4c8ee52`. The new archive SHA-256 was `c97468483d5f0a97167662b609ecd37b7f27ad24222002781c915d9e14d999c8`. Image `sha256:50e7ea0370f61c9e92c859dd165756b9c8f29a45ce94c60624102ea4cc22e71c` passed both production boots. The old application reopened the primary snapshot with two decryptable contacts, replayed the later opt-out twice and ended with two opt-outs and an empty queue. This local test covers one historical schema and a synthetic later event. It does not measure an in-place production upgrade, failover or a live recovery time.

## Pause scheduled broadcasts during recovery

An empty queue cannot prevent a new scheduler from finding approved broadcasts and pending marketing deliveries in the primary database. Keep workers stopped and isolate outbound traffic before restoring. On a host running this version, set `RELAYMILL_PAUSE_DISPATCH=1` in the environment of every recovered web, job and runner process before starting it. The preview Compose file forwards the setting to web and worker. Changing a shell variable does not change existing processes.

With the pause enabled, the recurring dispatch and submission jobs leave schedules and claims untouched. SES and SMTP also decline setup emails and preview copies, including submissions from pages opened before the pause. Check the selected process environment with `bin/rails runner 'abort "Dispatch pause missing" unless Broadcasts.dispatch_paused?'`. This checks the runner only. Verify each service's actual configuration before starting workers.

Keep outbound traffic isolated. Requests already in flight, account diagnostics and other external integrations remain separate. Older builds through Core 394a420, including the 325cb2a trial image, allow manual tests during a pause. Use a matching Core and Pro release and verify the pause on the actual web process.

Keep a record of the snapshot time, later deletions, withdrawals, address suppressions and provider activity. Reconcile against an independent source before resuming. Preserve unknown results for review. After operator approval, leave [restore review](#hold-dispatch-throughout-restore-review), unset `RELAYMILL_PAUSE_DISPATCH` or set it to exactly `0`, then recreate the affected processes. Every other value of the pause switch, including an empty string, pauses dispatch. The next scan can process overdue work immediately and checks consent again.

## Hold dispatch throughout restore review

Set both `RELAYMILL_RESTORE_REVIEW=1` and `RELAYMILL_PAUSE_DISPATCH=1` for every process inspecting a restored instance. Keep workers stopped and outbound traffic isolated. The review banner identifies a restored copy. A routine dispatch pause alone leaves that banner off.

Starting with WORK-20261218-07 the review flag independently holds dispatch. A process still under review will stay paused if the separate pause setting is absent or `0`. Ending review leaves a separate pause in force. Check each process before cutover. The hold does not terminate in-flight requests or isolate other integrations. Older builds, including `6ec6a9e`, need the explicit pause.

### Reproduce the recovery hold

Use the test environment with isolated stores and synthetic fixtures.

```sh
bin/rails test test/workspace_guide_test.rb test/channel_campaigns_test.rb test/marketing_delivery_test.rb -n '/restore_review/'
```

WORK-20261218-07 · IMPLEMENTATION_BUG · FR-07-AC-02 and NFR-03-AC-02 partial. With only the review flag set, a due schedule previously advanced to sending. The extension clock also ran, and the banner could be absent. The shared dispatch check now holds schedules, outstanding claims and extension scans for the entire review. Both the workspace and sign-in page identify the held copy. A later withdrawal suppresses the claim after review with no provider submission.

Cloud Linux amd64, Ruby 4.0.10. Four reproductions failed before the fix and passed with 32 assertions afterward. Related integration tests passed 134 cases and 2,658 assertions. The full suite passed 419 tests and 8,768 assertions with no failures, errors or skips. This covers the source host and simulated services. Repeat with the final image before cutover.

## Check OAuth decisions after a snapshot

Run `bundle exec bin/test-mcp-host` with the locked development dependencies. The SDK fixture stops its local server, captures the disposable primary SQLite store with a live native credential and records a subsequent member revocation in the source. It opens a separate copy under dispatch pause and restore review. The stored token in that older copy still predates the decision. The issuer is unavailable, the native credential is excluded from active access and its outstanding suggestion cannot be saved. The test explicitly reapplies one matching synthetic revocation in the isolated copy and checks that it remains revoked after review. No broadcast or delivery is created.

In the same snapshot, the personal token remains active. Revoke it on the review copy and check that its suggestion can no longer be saved there. Reconnect to the source and verify that the personal token is still active and its suggestion remains unconfirmed. On 2026-12-18 the default Ruby check and the optional `--python` and `--python-browser` checks all passed with two suggestions per source and no broadcasts or deliveries.

**Reconcile later changes before restoring access.** A snapshot alone cannot supply revocations or role changes made after capture. Keep the target isolated, keep dispatch paused, leave native OAuth unconfigured and retain later decisions separately. Compare workspace, member, client and credential history with the stopped source in a protected environment. Do not put credential values or database extracts in a handoff. Hold the cutover if any change remains unresolved. Review personal workspace tokens and signed-in sessions separately. Dispatch pause by itself only addresses delivery.

This check covers a same-version synthetic primary copy and one explicit reconciliation. It does not replay revocations automatically, test a customer restore, or replace the four-store upgrade and rollback checks above.

## Compare access metadata before switching copies

Use two trusted standalone SQLite primary snapshots from the same installation. The first represents the stopped source at the cutoff. The second represents the restored or fallback copy. Keep the stores private and dispatch paused. Verify the installation, backup, cutoff and signing material independently. Use a consistent SQLite backup of each stopped store. Never discard a journal or WAL to make a live file pass.

```sh
bundle exec bin/compare-mcp-access "$SOURCE_PRIMARY" "$REVIEW_PRIMARY"
```

The command opens both snapshots read-only without starting Rails. It prints aggregate counts by table. `source_only` and `review_only` count IDs missing on the other side. `changed` counts IDs present on both sides with different selected fields. It compares all rows, including expired grants and those hidden by review mode or disabled OAuth.

| Exit | Meaning and action |
|---|---|
| 0 | No differences in the selected metadata. Keep dispatch paused until the separate checks below are complete. |
| 1 | At least one difference. Reconcile the affected memberships, applications, personal or linked grants and pending authorization codes against the source, then compare new snapshots. |
| 2 | Comparison unavailable. Check the two distinct regular files, sidecars, original operator and current schema. No partial counts are printed. |

The comparison includes membership role and approver status, the association between local and native grants, write and broadcast choices, issuance, expiry, scopes, resource, registration issuer and revocation state where recorded. Applying a revocation later can record a different time for the same decision. A restored copy missing a newer grant needs review even if the omission is deliberate. Never recreate a credential simply to match counts.

An operator ID and creation time mismatch stops the check. Matching values do not establish common origin. The command does not select token material, passwords or client secrets. Separately verify user identity, application identity and redirect configuration, credential rotation, sessions, post-cutoff events, permissions outside MCP and existing scheduled work. Revoking an app does not cancel its prior schedules. The command cannot authorize a switch or resume dispatch.

### Check sessions and waiting broadcasts before reopening

Use the same [two stopped primary snapshots](#compare-access-metadata-before-switching-copies). Run this check **before the first sign-in** on the restored copy. Keep outbound traffic isolated and dispatch paused.

```sh
bundle exec bin/compare-mcp-access --restore-review "$SOURCE_PRIMARY" "$REVIEW_PRIMARY"
```

The usual five access checks still run. Two additional rows cover risks that survive an access decision.

| Row | What requires attention |
|---|---|
| `review_sessions` | Any row on the restored copy holds the switch, even if the source still has the same session. Use a fresh isolated restore with prior sign-ins invalidated. Never copy a session back to reconcile a count. |
| `scheduled_broadcasts` | Compare approved broadcasts waiting for dispatch, including overdue work. The totals count each side. Differences cover approval IDs, workspace and broadcast associations, submission, decision and scheduling actors, decision time, intent digest and scheduled time. |

Exit 1 means at least one access difference, a retained session or a schedule difference. A broadcast waiting only on the review side may already have started on the source, or the reviewer may have withdrawn approval. Keep the hold and check the approval and delivery history on both copies. Exit 2 means the comparison could not finish. No partial counts are valid.

Exit 0 can still include waiting broadcasts. Review each entry in the workspace guide before a separate decision to resume. Revoking application access leaves an existing schedule in place. [Compare started email](#compare-started-email-before-switching). Check audience and permission changes, follow-up sequences, jobs, receipts and events after the cutoff separately. No output from this command authorizes sending.

To reproduce, run `bundle exec ruby test/mcp_access_comparison_test.rb`, then `bundle exec bin/test-mcp-host --concurrent` and `bundle exec bin/test-mcp-host --team-browser` with the locked browser dependencies. On 2026-12-19 the nine comparison tests passed with 253 assertions. Both isolated host runs stopped their listeners before checking three pairs each. After application revocation the raw copy held sign-ins. Clearing only the disposable copy left the same approved schedule. The separate reviewer's cancellation then exposed one schedule waiting only on the older copy. The original schedule and sign-ins remained intact. Both log audits passed, with zero jobs, deliveries or attempts. The full test run with the locked message verifier and `RELAYMILL_TEST_SMTP_DKIM=1` passed 433 tests and 9,222 assertions with no skips.

WORK-20261227-07 · IMPLEMENTATION_BUG in the drill. The older exercise took both snapshots after revocation. Repeat the same three commands above to check a backup that predates it. After the listener stops, the scheduler revokes the application on the source through the workspace form. The raw snapshot stays untouched.

| Check on disposable data | Result while dispatch stays paused |
|---|---|
| Compare the newer source with the backup | Copied sessions and one changed record each in local tokens and OAuth access. Both sides still have one approved schedule. |
| Clear only the working copy’s sessions | Comparing against the raw backup isolates the session change. Comparing against the newer source still shows both access differences. |
| Sign in afresh on the copy | In the app’s workspace the personal list is empty and the warning explains hidden grants. Follow the link to the same request and UTC time, then sign out. |
| Model the matching revocation on the working copy | Exit 0 with one schedule on each side. This fixture applies a decision explicitly. The comparison never writes it. |
| Model the original reviewer withdrawing approval on that copy | Exit 1 against the preceding snapshot. Only the earlier snapshot still has a waiting schedule. The source remains unchanged. |

Cloud Linux amd64 passed 33 comparison tests with 1,062 assertions. Both isolated host modes checked five pairs each. The team mode used Chromium for the separate author and reviewer. The fresh sign-in on the copy used Rails requests in process. The ordinary SDK exercise also passed. All three log checks passed. No jobs, deliveries or attempts were created.

### Compare started email before switching

A schedule leaves the waiting list when processing starts. A restored copy may still contain email ready to submit, even when access and scheduled broadcasts match. Keep workers stopped and outbound traffic isolated. Use the [same stopped primary copies](#compare-access-metadata-before-switching-copies) before signing in to the restored copy.

```sh
bundle exec bin/compare-mcp-access --delivery-review "$SOURCE_PRIMARY" "$REVIEW_PRIMARY"
```

This mode includes `--restore-review`. It also reads delivery, attempt and receipt history in ID order. Allow time for both histories and their foreign key checks. Only aggregate counts leave the comparison.

| Result | What to review |
|---|---|
| `deliveries` | Workspace, broadcast approval or sequence step, sender, contact and identity references, address version, status, suppression and times |
| `delivery_attempts` | Delivery and retry links, authorization, attempt and provider references, route, response, rejection and withdrawal times |
| `delivery_receipts` | Attempt, event reference, event type and receipt time |
| `source_email` and `review_email` | Current marketing delivery counts on each copy, across broadcasts and sequences. A later receipt can settle an unknown response. A retry does not add another delivery. |

**Exit 1 holds the switch** for any selected difference, a restored session, or either count below on either copy. Identical copies can still require review.

- `awaiting_submission` counts claims. A worker may submit them after resumption. A claim on the restored copy may already have a recorded attempt on the source. Reconcile both histories and the cutoff first.
- `unconfirmed` counts deliveries whose current result is unknown. Preserve the attempts and compare provider activity and late receipts. Do not resend, clear rows or turn an unknown result back into a claim.

Exit 2 means the comparison failed. Discard incomplete output. Older tools may lack this mode. Use a verified checkout that supports it. Exit 0 only clears the selected checks. Review matching schedules, sequence enrollments, permission changes, suppressions, credentials, queues and events beyond both snapshots separately. The tool never resumes dispatch or repairs history.

**Reproduce with synthetic data.** Run `bundle exec ruby test/mcp_access_comparison_test.rb` and `bundle exec bin/rails test test/marketing_delivery_test.rb -i /stopped_review/` in fresh test storage. Require the older copy to have one pending claim, the next one unconfirmed delivery and the final one a signed delivery receipt despite the original unknown response. No submission reaches the transport.

On 2026-12-19 the standalone checks passed 14 tests and 370 assertions, including equal totals with changed history, an orphan receipt and unchanged input files. The Rails scenario passed 47 assertions. For the full suite, install the locked frontend and message verifier dependencies, build test Tailwind and run `RAILS_ENV=test bundle exec bin/vite build --mode test`. The first run omitted the Vite build and page requests failed. With those assets in a fresh copy, `RELAYMILL_TEST_SMTP_DKIM=1 bundle exec bin/rails test` passed 455 tests and 9,622 assertions with no skips. All five verifier tests passed. This is a source check with simulated feedback.

### Explain changed delivery rows

When the [delivery comparison](#compare-started-email-before-switching) reports changed rows, rerun it with the same stopped snapshots and a checkout that supports `--explain-updates`. Keep both copies isolated and dispatch paused.

```sh
bundle exec bin/compare-mcp-access --delivery-review --explain-updates "$SOURCE_PRIMARY" "$REVIEW_PRIMARY"
```

Read `delivery_updates` beside `deliveries`. Its three counts add up to `changed`. Each counts matching IDs once. Rows present in only one copy stay in `source_only` or `review_only`.

| Count | Meaning |
|---|---|
| `updated_at_only` | Only `updated_at` differs among the selected delivery fields. Check the timing and origin of both writes. |
| `status_changed` | The delivery status differs. Other fields may have changed too. Check the attempt, receipt and provider history before acting. |
| `other_changed` | The status matches and another selected field differs, such as the sequence step or creation time. The update time may also differ. |

An update time alone still requires review and returns **exit 1**. The counts cannot establish that the same event was applied twice. Review attempts, receipts and outstanding email separately, even when all three counts are zero. Never resend an unconfirmed attempt. Exit 2 means the check failed. Use no partial results. Omitting the extra option retains the original output.

On 2026-12-19, `bundle exec ruby test/mcp_access_comparison_test.rb` passed 16 tests and 434 assertions. A timestamp change alone held the switch. A mix of three changed rows and two unpaired IDs separated all three categories without reporting the values. `bundle exec bin/rails test test/marketing_delivery_test.rb -i /stopped_review/` passed 51 assertions. The held attempt and subsequent simulated delivery receipt each changed the delivery status. No request reached the provider. In fresh test storage with the [test assets](#compare-started-email-before-switching) and `RELAYMILL_TEST_SMTP_DKIM=1`, 461 tests and 9,825 assertions passed with no skips. All five message verifier tests passed.

### Compare withdrawals and address blocks

An opt-out can arrive without a linked attempt. A manual address block can leave the delivery history unchanged. While both primary snapshots remain [stopped and isolated](#compare-access-metadata-before-switching-copies), compare these records across all workspaces before allowing any delivery.

```sh
bundle exec bin/compare-mcp-access --delivery-review --include-suppressions "$SOURCE_PRIMARY" "$REVIEW_PRIMARY"
```

For [delivery change counts](#explain-changed-delivery-rows) as well, put `--explain-updates` before `--include-suppressions`. The extra comparison reads the three tables in ID order and reports aggregate differences. Digest values, topic names and contact IDs stay inside the process.

| Table | Check when a row differs |
|---|---|
| `address_suppressions` | Workspace, channel, address digest and reason for a manual block, complaint or hard bounce |
| `suppressions` | Workspace, channel, address digest and topic, including all topics |
| `contact_topic_opt_outs` | Workspace, contact, channel and topic, including a withdrawal that follows a contact to another address |

Creation and update times count in all three tables. The report compares raw rows. A replacement with a different ID appears on each side. A source-only block may be missing on the review copy. A review-only withdrawal may also need to be retained. **Keep dispatch paused for either direction.** Preserve both copies, reconcile later withdrawals with the original records and verify the corrected snapshot independently. Never delete a withdrawal to make the counts match.

Exit 1 still holds the switch. Missing tables or a broken foreign key stop the check with exit 2 and no counts. Exit 0 checks only the selected data. Verify identity changes, erasures, permission grants, keys, provider records and the cutoff separately.

On 2026-12-19, `bundle exec ruby test/mcp_access_comparison_test.rb` passed 18 tests and 510 assertions. A reason change, an address change and an all-topics withdrawal were detected with equal row counts. `bundle exec bin/rails test test/marketing_delivery_test.rb -i "/stopped_(suppression_)?review/"` passed two tests and 79 assertions. A repeated topic withdrawal and one manual block produced one source-only row in each table with unchanged delivery and attempt history. In fresh test storage with the [test assets](#compare-started-email-before-switching) and `RELAYMILL_TEST_SMTP_DKIM=1`, 464 tests and 9,929 assertions passed with no skips. All five message verifier tests passed. No provider was contacted.

### Explain changes to blocks and withdrawals

An import can write a new insertion time for a block. To distinguish a timing difference from a change to the recipient or reason, keep both copies paused and use the two options together. Use the [same isolated snapshots](#compare-withdrawals-and-address-blocks).

```sh
bundle exec bin/compare-mcp-access --delivery-review --explain-updates --include-suppressions "$SOURCE_PRIMARY" "$REVIEW_PRIMARY"
```

| Detail line | Compare with `changed` on |
|---|---|
| `address_block_updates` | `address_suppressions` |
| `address_withdrawal_updates` | `suppressions` |
| `contact_withdrawal_updates` | `contact_topic_opt_outs` |

Each pair of counts sums to the changed rows with matching IDs in its table. `timestamps_only` means only creation or update times differ. Check the backup window and the write history. `decision_changed` means a workspace, channel, address digest, contact, topic or reason differs, even if a timestamp also changed. Preserve both copies and check the withdrawal or block against the original evidence.

A missing row has no matching ID. Always read `source_only` and `review_only` on the original line as well. Older tools may omit the detail lines. An absent line gives no evidence about the underlying changes. **Exit 1 still holds the switch**, including when only timestamps differ. No fields are rewritten and the report contains only counts.

On 2026-12-19, `bundle exec ruby test/mcp_access_comparison_test.rb` passed 20 tests and 570 assertions. Tests covered time changes alone, a changed block reason, a different target, a wider withdrawal scope, unpaired IDs and a missing table. `bundle exec bin/rails test test/marketing_delivery_test.rb -i "/stopped_(suppression_)?review/"` passed two tests and 92 assertions. Changing insertion times on a disposable copy affected one address block and neither withdrawal scope. The first full run had one failure in the separate open registration request limit check. With the same code and seed 26481, a [fresh run](#compare-started-email-before-switching) passed 466 tests and 10,002 assertions with no skips. All five message verifier tests passed.

### Compare withdrawal scopes after replay

Keep both [stopped primary snapshots](#compare-access-metadata-before-switching-copies). Record which one you put first. The older application may have the later withdrawal. Use a checkout that supports `--compare-scopes` and place it last, after `--include-suppressions` and optional `--include-consents`.

```sh
bundle exec bin/compare-mcp-access --delivery-review --explain-updates --include-suppressions --include-consents --compare-scopes "$SOURCE_PRIMARY" "$REVIEW_PRIMARY"
```

Read the three additional lines alongside [the original row counts](#explain-changes-to-blocks-and-withdrawals). Each comparison includes the workspace and channel. These counts ignore row IDs and insertion times.

| Line | What must match |
|---|---|
| `address_block_scopes` | Address digest. For matched targets, `reason_changed` counts differences in the reason. |
| `address_withdrawal_scopes` | Address digest and exact topic |
| `contact_withdrawal_scopes` | Contact ID and exact topic |

`source_only` counts decisions missing from the second copy. `review_only` counts decisions missing from the first. If both withdrawal lines show `review_only=1`, the second copy has one extra record of each kind. One unsubscribe can create both. The counts alone cannot link the records, date them or identify a person. An all-topics withdrawal and a specific topic remain separate even when both block the same email.

If IDs changed on replay, the original rows can differ while the scopes match. **Exit 1 still holds the switch.** Preserve both histories, check the source of each difference and reconcile on a separate isolated copy. Never remove a withdrawal to make a comparison pass. Check the result against the latest trusted source and check again for later changes. Investigate any unconfirmed attempt without resending.

Repeated scope keys or incomplete scope values stop the check with exit 2 and no counts. Exit 0 covers only the selected comparisons. It cannot confirm events absent from both snapshots or authorize sending.

On 2026-12-20, `bundle exec ruby test/mcp_access_comparison_test.rb` passed 27 tests and 794 assertions. `bundle exec bin/rails test test/marketing_delivery_test.rb -i "/stopped_(consent_|scope_|suppression_)?review/"` passed four tests and 179 assertions on fresh stores. Both directions identified a later withdrawal despite reused IDs. Reassigning IDs alone left the scope counts at zero and held the switch. Snapshot hashes remained unchanged. The [full test run](#compare-started-email-before-switching) with SMTP qualification enabled passed 479 tests and 10,398 assertions with no skips. All five message verifier tests passed.

### Compare recipient consent after a snapshot

A reader can revoke tracking without creating a new delivery or an opt-out. An address change can also leave the old permission in place for the earlier address version. On two [stopped primary copies](#compare-access-metadata-before-switching-copies), put the last trusted source first. Include withdrawals as well as consent.

```sh
bundle exec bin/compare-mcp-access --delivery-review --explain-updates --include-suppressions --include-consents "$SOURCE_PRIMARY" "$REVIEW_PRIMARY"
```

| Additional line | Check on the original records |
|---|---|
| `channel_identities` | Workspace, contact, channel, address digest, address version and subscription flag |
| `marketing_permissions` | Identity, address version, topic, grant time and person recording it |
| `tracking_consents` | Permission, reference, grant and retention dates, revocation time and people recording or revoking it |
| `contact_deletions` | Workspace, contact, deletion fingerprint and deletion time |

The command compares all workspaces by row ID. It prints counts without addresses, topics, identities, fingerprints or references. In particular, a source-only deletion with a review-only identity can indicate that the old copy would restore someone who has since been removed. Preserve both copies and verify the deletion against the original evidence before correcting the restored data.

`--explain-updates` adds `identity_updates`, `permission_updates` and `consent_updates`. Only changes limited to creation and update timestamps count as `timestamps_only`. A grant, retention or revocation date affects the evidence and counts as `decision_changed`. Check unpaired IDs separately. All changes, including time differences, keep the switch on hold with exit 1. Missing tables and broken foreign keys stop the check with exit 2 and no counts.

**Keep dispatch paused even on exit 0.** This comparison does not authorize a send, restore a permission or erase a contact. It skips the encrypted address and consent source text. Check those separately, along with consent expiry at the intended switch time, interaction retention, contact profiles, sequences, provider records and changes after the last snapshot. Matching copies cannot reveal a change missing from both.

On 2026-12-20, `bundle exec ruby test/mcp_access_comparison_test.rb` passed 24 tests and 683 assertions. `bundle exec bin/rails test test/marketing_delivery_test.rb -i "/stopped_(consent_|suppression_)?review/"` passed three tests and 154 assertions on fresh test storage. With no delivery or withdrawal change, the withdrawal check alone returned 0 after a tracking revocation. Including consents returned 1. A later copy also exposed an address change, a new permission, a missing identity and a deletion. No provider call or cutover. The [full test run](#compare-started-email-before-switching) with SMTP qualification enabled passed 475 tests and 10,262 assertions with no skips. All five message verifier tests passed.

### Check cache control on the access page

The MCP access list shows the current member’s grants and available operations. Open it from the workspace, then follow the review link from the guide on a restored copy. Each successful GET should return `Cache-Control: no-store`. This applies to an empty list as well. Revocation and changes to the member’s role still require separate checks.

On a disposable test copy with prepared databases, assets and Chromium, run the following checks.

```sh
bundle exec bin/rails test test/workspace_guide_test.rb test/identity_test.rb test/broadcast_approval_access_test.rb test/broadcast_approval_test.rb test/mcp_oauth_test.rb
bundle exec bin/test-browser-s0 --restored-access
```

WORK-20261221-02 · 2026-12-21. The first checks on `cf27c56` found `max-age=0, private, must-revalidate` for the list. The page already opted out of Turbo snapshots. With HTTP storage disabled on the list too, 78 tests and 1616 assertions passed. Chromium verified all four responses from the workspace and the guide in English and Simplified Chinese, then followed the schedule reminder. The checks used synthetic accounts on loopback. Earlier images keep their original headers.

### Check the language before leaving the guide

The guide can display a different language for one visit. Look under its title before following a review link. The access warning, return to schedules and delivery reports use the [saved account language](../../RE_ENTRY.md#change-the-workspace-language). To change that preference, go back to the workspace home page. The change applies across workspaces.

On an isolated test copy with built assets, run the three exercises below. Use synthetic data and leave dispatch paused. From the restore guide, choose the other language. Check the note, follow the access link, then press Tab and Enter to return to the schedule list. The note should disappear. On an older page of paused broadcasts, switch languages and check both the page position and the language of the delivery report.

```sh
for mode in restored-access workspace-guide held-broadcasts
do
  bundle exec bin/test-browser-s0 "--$mode" || exit 1
done
```

WORK-20261221-01 · FR-06-AC-01/02, FR-07-AC-02 and NFR-05 partial. Chromium on Linux checked both language directions at 320, 360 and 1280 px, the keyboard return path and both delivery filters. Switching the guide left the account preference unchanged. The focused Rails tests passed 78 tests and 1,612 assertions. Three SMTP tests errored in the first full run because the optional verifier dependencies were missing. After installing the locked dependencies, all five [verifier checks](SMTP_QUALIFICATION.md#check-synthetic-dkim-on-loopback-smtp) and three loopback SMTP checks passed. With test assets, fresh isolated storage and `RELAYMILL_TEST_SMTP_DKIM=1`, `bin/rails test --seed 26481` passed 482 tests and 10,522 assertions without skips. These results cover the source checkout. Previously built archives retain their original interface.

### Check saved schedules against the current review rule

In **Broadcast guide and help**, look for **Approved email broadcasts with saved schedules**. Open each request beside its original UTC time. **Independent approval missing · Schedule will not run** means the recorded decision lacks an independent reviewer or a decision time required by the current workspace rule. A self-approval remains on record. Keep dispatch paused while checking earlier attempts and later changes. For an unstarted broadcast, a reviewer can revoke the old decision before a new submission. Other checks still apply to every schedule.

在「广播操作与帮助」中找到「已批准并保存排期的邮件广播」。看到「缺少独立审批 · 原排期不会执行」时，请保持停发，根据审批单号和 UTC 时间核对原记录及后续变化。尚未开始的广播可先由审批人撤回原批准，再重新提审。已开始的广播请逐一核对收件人结果。

WORK-20261224-25 · FR-04, FR-10 and NFR-05 partial · IMPLEMENTATION_BUG. On Cloud Linux amd64 the guide initially showed zero warnings for two blocked schedules. With isolated storage and built test assets, run `bin/rails test test/workspace_guide_test.rb test/workspace_reviews_test.rb`. The 24 tests passed 666 assertions. Check another workspace, a missing reviewer, a missing decision time, a self-approval on the next page, eight independent approvals and the default rule. The guide checks the rule at most once per displayed page.

Run `bundle exec bin/test-browser-s0 --held-broadcasts-independent`, then repeat with `--held-broadcasts`, `--restored-access`, `--workspace-guide` and `--assistant`. All five Chromium checks passed on loopback. The 360 px restored guide identified the same blocked request in both languages and linked the warning to the request. The fixture retained approvals and outstanding outcomes without queuing work. Two offline email checks stopped on missing receiver dependencies in the first suite run. After restoring the pinned files, all five receiver tests and the full 642 Rails tests passed. The Rails suite recorded 14,167 assertions. Synthetic data only.

### Review access and outstanding work together

After the [offline comparison](#compare-access-metadata-before-switching-copies), keep both dispatch and outbound connections blocked. Sign in to the isolated review copy with a fresh session. Open **Broadcast guide and help** (广播操作与帮助) in each workspace.

1. Choose **Review my MCP access** (核对我的 MCP 访问权限). The link focuses the warning about hidden OAuth grants. An empty personal list cannot establish that all grants were revoked. For each personal token, check its number and issue time against the original instance. A later revocation there may be missing here. A revocation here affects only this copy. Leave the creation form alone.
2. Press Tab, then Enter on **Review saved broadcast schedules** (核对已保存的广播排期). This opens the latest schedules in the same workspace, even for a viewer without a token. Access and the return trip use the account language. Match each request number and UTC time against the same workspace on the original. Never match a request by token number. Revocation leaves existing schedules in place.
3. Even if the schedule list is empty, follow **Check broadcast deliveries** (核对广播投递) or **Check sequence email** (核对序列邮件) when shown. Each shortcut stays on the current guide page. Check the [broadcast reports](#find-started-broadcasts-in-the-paused-workspace) and the original sequence attempts. A stopped sequence may still have an unconfirmed submission. Do not resend it.

WORK-20261220-06 · FR-06-AC-01/02, FR-07-AC-02 and NFR-05 partial · IMPLEMENTATION_BUG. The schedule link disappeared during review when no visible personal grant allowed scheduling. A reviewer could miss work that survived the snapshot. The link now depends on review mode even if the only grant is hidden. The shortcut reveals no grant details and grants no permissions. A regular pause keeps the existing guidance.

Use [isolated storage and built test assets](../../RE_ENTRY.md). Run the following with synthetic accounts.

```sh
bundle exec bin/rails test test/workspace_guide_test.rb test/mcp_oauth_test.rb -i "/restore.*(path|grant|link|schedule|checks)|revoking scheduling/"
for mode in restored-access held-steps held-steps-zh held-broadcasts workspace-guide
do
  bundle exec bin/test-browser-s0 "--$mode" || exit 1
done
```

Two regression checks failed before the fix. All four focused tests then passed with 131 assertions. Chromium checked English and Chinese, including five widths from 320 to 1280 px for restored access, keyboard focus on the stopped step and preservation of the older broadcast page. The ordinary pause still showed the trial instructions. The full source suite with `RELAYMILL_TEST_SMTP_DKIM=1` passed 481 tests and 10,479 assertions with no skips. All five message verifier tests passed. These results cover source only.

WORK-20261227-06 · IMPLEMENTATION_BUG. The revocation notice previously omitted which instance changed. With isolated test storage, run `bin/rails test test/workspace_guide_test.rb test/mcp_oauth_test.rb test/mcp_broadcast_test.rb --seed 61277`, then repeat the restored access and workspace guide browser modes above. The new revocation test failed on the previous page. All 62 tests passed with 2,085 assertions after the fix. Chromium checked the restored warning and personal list heading in both languages at five widths. A separate disposable review fixture used different token and request numbers. After revocation, keyboard navigation at 360 px led from the focused notice to the same approval and UTC time. The pages fit at 320, 360, 768 and 1440 px. No job or delivery was created. These checks used synthetic source fixtures.

### Find started broadcasts in the paused workspace

After the [offline comparison](#compare-started-email-before-switching), keep the restored instance isolated and dispatch paused. Use a fresh authorized sign-in. Open **Broadcast guide and help** in each workspace. The waiting schedule list can be empty even while messages from earlier broadcasts remain outstanding.

1. Look for **Broadcasts that need a delivery check**. Each request appears once. Choose **awaiting submission** to check claims against current permissions, withdrawals and the source's attempts before they can run.
2. Choose **unconfirmed** to inspect the recorded attempts. Keep them on hold. Compare late provider receipts against both copies and refresh after reconciliation. Do not resend.
3. Use **Older delivery reports** to check the rest, ten requests per page. The schedule list has its own page. A temporary language switch preserves both positions. The report itself follows the account language.

The list uses current marketing delivery states for broadcasts only. The offline counts also cover [sequence email](#review-sequence-email-in-the-paused-workspace) and other workspaces. An absent list does not clear either of those checks. No recipient names or message text appear in the list or support note.

With test assets built, run `bundle exec bin/rails test test/workspace_guide_test.rb` and `bundle exec bin/test-browser-s0 --held-broadcasts`. Repeat the browser command with `--workspace-guide` and `--restored-access`. On 2026-12-19 the 12 guide tests passed 272 assertions, including workspace isolation, viewer access, both cursors and settled rows. Chromium opened the two unconfirmed results on an older request at 360 px and one waiting claim at 1280 px. Keyboard navigation and both languages passed with no queued jobs or change to delivery outcomes. The other two browser checks passed. Separate browser runs covered the first broadcast, approval and Chinese contact lookup. The trial request was intercepted locally. The isolated suite with the offline message verifier passed 457 tests and 9,676 assertions with no skips. No provider was contacted for this check.

### Review sequence email in the paused workspace

An empty broadcast list can still leave unresolved email. While dispatch is paused, open **Broadcast guide and help** in each workspace and look for **Sequence email that needs a delivery check**.

1. Read the enrollment state beside the delivery number. A stopped enrollment can still have an earlier attempt awaiting confirmation. Do not resend it.
2. Select the step to open the saved version and the exact delivery. Expand its history to compare the original response with later receipts and provider records. A late receipt can settle the delivery even when the original attempt remains unconfirmed.
3. Return to the guide and check **Older sequence deliveries**. Each page shows up to ten outstanding deliveries. Switching the guide language keeps the schedule, broadcast and sequence pages. The details page follows the account language.

A settled delivery leaves this list. Its evidence stays in the sequence history. This view does not cover upcoming steps, every failure or new activity after the snapshot. Keep dispatch paused until those checks are complete.

With test assets built, run `bundle exec bin/rails test test/sequence_dispatch_test.rb -n /paused_guide/`. Run `bundle exec bin/test-browser-s0 --held-steps` and repeat with `--held-steps-zh`. The fixture intercepts the initial timeout and rejection locally before opening the paused guide as a viewer.

On 2026-12-19 the two tests first reproduced the missing list. They then passed 81 assertions covering a stopped enrollment, a late receipt, ten other claims, separate pages, viewer access and workspace selection. In Chromium the link focused the correct step at 360 px. Tab and Enter opened its original response. Reload at 1280 px kept the target in both languages. No attempt, receipt, enrollment or queued job changed during these visits. Browser checks also passed for `--held-broadcasts`, `--workspace-guide`, `--restored-access`, `--steps` and `--steps-zh`. The isolated suite passed 459 tests and 9,757 assertions with no skips. Five offline message checks passed. No external delivery was attempted.

### Run the comparison in an offline image

With an image that contains `lib/relay_mill/compare-mcp-access`, the host needs Docker only. Use a trusted local daemon. Verify the archive and the exact application image ID independently. Prepare a new private directory containing only the two [standalone snapshots](#compare-access-metadata-before-switching-copies), named `source.sqlite3` and `review.sqlite3`. Keep their original sidecars with their source stores. Never copy just the main file from a live store.

```sh
docker run --rm --pull=never --network=none --read-only --cap-drop=ALL \
  --security-opt=no-new-privileges --user "$(id -u):$(id -g)" \
  --mount "type=bind,src=$SNAPSHOTS,dst=/copies,readonly" \
  --entrypoint bundle "$CORE_IMAGE_ID" exec ruby lib/relay_mill/compare-mcp-access \
  --restore-review /copies/source.sqlite3 /copies/review.sqlite3
```

Use the [same exit rules](#check-sessions-and-waiting-broadcasts-before-reopening). Any failure to launch or incomplete output is a hold. Do not mount a running installation, the instance keys or a writable production directory. No port, service or Rails boot is needed. Older images may lack this file. Use the verified source checkout for those snapshots.

On Linux the original `bin/compare-mcp-access` entry links to this standalone file. Both runtime build paths already include `lib`. Run `bundle exec ruby test/mcp_access_comparison_test.rb`. On 2026-12-19 the missing runtime entry failed the new check. After moving the executable, the source command and a standalone copy agreed. Ten checks passed with 266 assertions. The full offline test run passed 434 tests and 9,235 assertions with no skips. This source check is separate from verifying a specific image.

### Reproduce the stopped comparison

Run `bundle exec ruby test/mcp_access_comparison_test.rb` and the source form of `bundle exec bin/test-mcp-upgrade --grant-times` with the [earlier revision available](#compare-existing-grant-times-after-an-upgrade). After restart, the source has revoked native access, its local link and the pending code. The first comparison must find one changed row in each of the three tables. The synthetic operator repeats the revocation during fallback. New snapshots must show zero differences. The image-only probe runs separately.

On 2026-12-19 both source comparisons passed through all five phases with dispatch paused. Five standalone tests passed with 105 assertions, including filenames with reserved characters, missing files, links, sidecars, an unrelated operator and a missing table. An additional three-snapshot Rails check combined a role change with revocation and detected four changed rows. File checksums and the directory listing were unchanged. These checks used synthetic data only.

For full regression coverage, install the locked dependencies for `tools/verify-message` as well as the application. With that subdirectory missing its dependencies, three offline SMTP checks stopped. After installing the locked verifier and rerunning `RELAYMILL_TEST_SMTP_DKIM=1 bundle exec bin/rails test` in fresh test storage, all 429 tests and 9,074 assertions passed with no skips. The log audit covered 212 synthetic values in 26 categories.

### Compare separate decisions after an SDK session

From a disposable test checkout, prepare the browser assets and both SDKs as in [the Chromium callback check](ASSISTED_DRAFTS.md#follow-an-sdk-redirect-through-chromium). Run these tests one at a time. Each closes its listener before capturing the three comparisons. The synthetic source revokes application access after the initial snapshot. Only the review copy revokes the independent personal grant.

```sh
bundle exec bin/test-mcp-host
bundle exec bin/test-mcp-host --python
bundle exec bin/test-mcp-host --python-browser
```

| Review copy compared with the stopped source | Changed local grants | Changed OAuth access records |
|---|---:|---:|
| Original snapshot before reconciliation | 1 | 1 |
| Personal grant revoked on the copy | 2 | 1 |
| Application revocation also applied to the copy | 1 | 0 |

The remaining difference is intentional. Never undo a revocation to force a clean report. Memberships, applications and pending codes were unchanged. On 2026-12-19 all nine comparisons reported differences and kept the hold. The original personal grant remained available and its proposal stayed unconfirmed. No approval, job or outbound delivery was requested. All three log audits passed.

## Compare existing grant times after an upgrade

Before a switch, check the source, issue time and expiry of [each active grant](ASSISTED_DRAFTS.md#identify-a-grant-before-revoking-it). The original app may show only the expiry. An older snapshot can bring a revoked native grant, pending authorization code and session back into the restored data. Keep that environment isolated while reconciling later decisions. Check that personal access still matches each member's choices.

Run the first command from the checked-out source. For the second, load the verified [previous](LOCAL_PREVIEW.md#retry-report-build--2026-12-18) and [updated](LOCAL_PREVIEW.md#grant-identification-build--2026-12-18) Linux amd64 preview images on an isolated Docker engine. Use the complete application image IDs from those records. No working instance or operator keys are needed.

```sh
bin/test-mcp-upgrade --grant-times
bin/test-mcp-upgrade --grant-times --images "$PREVIOUS_IMAGE_ID" "$CANDIDATE_IMAGE_ID"
```

The synthetic access token was issued one minute before the local record was attached. The new English and Chinese details must use the original OAuth issue time. The personal token uses its own creation time. Check each expiry and the effective tools. The operator revokes scheduling access, the pending code and the login session after capture. Restart must leave personal submission access alone. On fallback, the test first observes the old state and explicitly applies those later revocations again. Restart that reconciled copy and verify the same survivor.

On 2026-12-18, all five phases passed on source and in separate disconnected containers with four SQLite stores. The source checks for legacy grants, independent choices, tool lists and membership changes also passed. There were no deliveries or queued jobs. This rehearsal checks synthetic records under a dispatch pause. Live revocations still require independent reconciliation.

## Reconcile membership changes on fallback

With the locked Ruby bundle and revision `3e31a706e7e545520b44caa707c25b474288f98c` available locally, run `bundle exec bin/test-mcp-upgrade --memberships`. This uses disposable SQLite stores, a dispatch pause and synthetic model records. There is no listener. It does not inspect an installed instance.

1. Start with one signed-in user editing two workspaces. In each, create a personal grant with submission, a native grant with scheduling, a pending authorization code and one suggestion per grant. Capture the primary, queue, cache and cable stores.
2. On the upgraded stores, reduce the first membership to viewer. Remove the second membership and add the user back as an editor. End the session. The viewer retains counts only. The original permission selections remain recorded. The new membership inherits neither credential nor the pending code. None of the four earlier suggestions can be saved.
3. Restart the upgraded application and confirm these decisions. Boot the prior application on independent copies of the older stores. Verify that both editor memberships and the session still exist at that cutoff. Explicitly repeat the changes on that isolated copy. Restart it and check the same restrictions again.

**Before switching back**, reconcile membership changes as well as [explicit revocations](#check-oauth-decisions-after-a-snapshot) against the stopped source. Check each workspace separately, including removals followed by a new membership for the same account. A matching user and role alone cannot establish continuity. Keep the copy isolated if any decision is unresolved.

On 2026-12-18 all five boots passed in each source mode (default, `--choices`, `--tool-lists` and `--memberships`). Each boot checked SQLite integrity and foreign keys for all four stores. The new scenario created no broadcast, approval, queued job or delivery. A separate transport simulation checked the two probe files and the four-store paths through all five phases.

### Repeat with two isolated application images

Load the [verified archives](LOCAL_PREVIEW.md#membership-fallback-build--2026-12-18) on the same local Docker engine. Assign the two application IDs, each with its `sha256:` prefix, to the variables below. Run from the candidate checkout.

```sh
bundle exec bin/test-mcp-upgrade --memberships --images "$PREVIOUS_IMAGE_ID" "$CANDIDATE_IMAGE_ID"
bundle exec bin/test-mcp-upgrade --choices --images "$PREVIOUS_IMAGE_ID" "$CANDIDATE_IMAGE_ID"
```

On 2026-12-18 both runs passed five separate Linux amd64 container boots with a read-only root, no network, no host directory mounts and dispatch paused. All four SQLite stores passed integrity and foreign key checks on each boot. The first run reproduced the two workspace decisions and rejected confirmation of all four old suggestions after reconciliation. The second retained personal submission access while closing native scheduling access, its pending code and the session. Neither run queued work or created a delivery.

The older stores still contained the earlier decisions on first fallback. The fixture reapplied later changes explicitly. This exercise checks a stopped instance with synthetic records. It measures neither live cutover time nor changes made by concurrent writers.

## Verify older access decisions during upgrade

Run `bin/test-mcp-upgrade` with the locked Ruby dependencies and Core history including `f0c0d2c814de6e2a7fbda614cdc7ba73e5ac810d`. The command uses test databases, synthetic model records and no listener. It does not require any real access values.

1. The old checkout creates an editor, a session row, a personal token, a pending OAuth code and a linked native token. With writers stopped, the drill captures all four SQLite stores separately.
2. The current checkout runs migrations and checks database integrity and foreign keys. Both existing credentials must retain read and draft access. Both broadcast permissions must remain off for every existing row, including the pending code. The fixture records revocation of the pending code and both credentials and removes the session. Restart must preserve all four decisions.
3. The old checkout opens independent pre-upgrade stores. The fixture confirms the later decisions are absent there, applies them explicitly and checks for no active records. A separate boot of the old checkout checks that the decisions persist. No job, delivery or HTTP request is expected. This checks model state only. It does not resume a browser session or transfer client credentials.

The migration refuses to remove the new columns once any recorded choice would be lost, even after revocation. Keep the original stores and keys. Preserve decisions made after capture independently, hold all writes and dispatch, and use a separate matching copy for any rollback. The synthetic reconciliation is specific to a single test member. Production reconciliation and cutover remain separate work.

## Check the optional permission migration

FR-06 and FR-08 · IMPLEMENTATION_BUG · 2026-12-16. An earlier preview used migration version `20261216000300`. A database with this number in its migration history could skip the permission columns, even if the row came from another migration. The version alone cannot confirm the schema. Use `20261216000400` for the six optional columns. Keep the earlier history intact.

1. Stop writers, keep dispatch paused and work on an independent copy with the matching keys. Inspect the primary migration history and verify the migrations of any mounted extensions separately. Do not delete version rows or run a downgrade on the live store.
2. Run `bin/rails db:prepare` on the copy. With all six columns absent, existing records receive false defaults. If the six non-null booleans already exist with false defaults, retain the recorded choices, including opt-ins and revocations. A partial set or an unexpected definition stops the migration for operator review. Keep the original database and inspect its schema before proceeding.
3. Run `bin/rails test test/mcp_choice_migration_test.rb test/mcp_oauth_test.rb` in fresh test storage and repeat `bin/test-mcp-upgrade`. A synthetic older marker survived upgrade both with and without existing columns. Missing columns, invalid defaults and existing decisions have independent regression coverage. The source rehearsal verified the old credentials and a second boot of the reconciled fallback. Repeat the native exercise with newly verified images before accepting a new package.

The following two-image record covers only the earlier standalone builds.

## Recheck access with two native images

Use the [confirmation build](LOCAL_PREVIEW.md#native-confirmation-build--2026-12-16) and the [optional permissions build](LOCAL_PREVIEW.md#native-optional-permissions-build--2026-12-16) in that order. Compare each trusted archive, its revision, platform and both image IDs before loading the images. Use the application IDs below with a local Docker Unix socket. Never supply installation keys, an existing volume or a live account.

```sh
previous=sha256:aed2b99797d5e665b3992e3d5bc43e36da94ab3a5ff4cb4383648448b805150e
candidate=sha256:cb48519fd9f1877df11d2b402c30d26e1ccabad80795bece66877beffc7aac9d
bin/test-mcp-upgrade --images "$previous" "$candidate"
```

Each phase uses a fresh read-only application image, temporary storage, no network and paused dispatch. The rehearsal generates its own keys. Four SQLite copies travel in memory between containers. The command prints only the phase outcome. It does not mount any host directories or start a worker, listener or client.

| Phase | Expected result |
|---|---|
| `seed` | Old schema with an active personal credential, linked native credential, pending code and one session |
| `upgrade` | New columns default to false, existing read and draft access still works at the model level, then the synthetic operator revokes both credentials and the code and signs out |
| `restart` | Candidate reloads the updated copies with all four decisions intact |
| `fallback` | Original image opens the untouched pre-upgrade snapshot. The later revocations and sign-out are missing until explicitly reapplied |
| `reconciled` | Original image reloads the reconciled copy. No active credential, pending code or session remains |

On 2026-12-16 both the checkout and Linux amd64 image paths passed all five phases. Each boot checked the four databases, foreign keys, no pending primary migrations and empty broadcasts, deliveries and queue jobs. Equal image IDs and invalid arguments were rejected. The existing `bin/test-upgrade --image "$candidate"` exercise also passed after sharing the isolated Docker runner. The access drill verifies synthetic model state. It cannot automatically identify post-snapshot decisions for a real instance.

## Keep one permission during fallback

Use `bin/test-mcp-upgrade --choices` with the locked Ruby dependencies and local history including `64d3d59346c0054ca7be81ba1553026c137f3e87`. This is a synthetic model check on four temporary SQLite stores. Both checkouts must already support separate permissions. The original command without `--choices` still checks the migration from the older schema with both permissions initially off.

For the packaged check, verify the [previous archive](LOCAL_PREVIEW.md#retained-dependency-build--2026-12-17) and the [candidate](LOCAL_PREVIEW.md#access-review-build--2026-12-17). Load both sets of images on a local Linux amd64 engine. Supply the two distinct application IDs from the records, each with the `sha256:` prefix.

```sh
bin/test-mcp-upgrade --choices
bin/test-mcp-upgrade --choices --images "$previous" "$candidate"
```

| Phase | Expected decision |
|---|---|
| `seed` | One editor has a personal token for submission and a linked app token for scheduling. A pending app code has the scheduling choice. Each record lacks the other permission. |
| `upgrade` | Check the exact choices before changing anything. Revoke the app token and pending code, then sign out. Keep the personal token active for submission only. |
| `restart` | The candidate still has only the personal token active. The app access and pending code are revoked and the session is gone. |
| `fallback` | Open the original pre-change snapshot in separate stores. The app access, code and session are still present. Apply the same explicit decisions to this copy. |
| `reconciled` | The original application sees the same surviving personal permission and no active app access, pending code or session. |

On 2026-12-17 both paths passed all five phases with separate choices. The legacy paths also passed against the [confirmation build](LOCAL_PREVIEW.md#native-confirmation-build--2026-12-16), where neither broadcast permission existed. The offline containers used read-only application images, temporary storage, no network and paused dispatch. Each phase checked database integrity, foreign keys and empty broadcasts, deliveries and jobs. Nine invalid argument sets were refused. The Rails suite passed 400 tests and 8,483 assertions without failures, errors or skips.

The drill knows which decisions the synthetic operator made. It does not discover or replay later changes automatically. Keep a restored instance isolated until an operator has reconciled the independent record of later decisions. A passing database comparison alone cannot authorize reopening access.

### Check the token list across an upgrade

Use the test runner containing this section. Prepare an [access review build](LOCAL_PREVIEW.md#access-review-build--2026-12-17) and a [callable tools build](LOCAL_PREVIEW.md#callable-tools-build--2026-12-17) on the same architecture. Check each archive against its recorded digest before loading the images locally. Run from Core with the locked Ruby dependencies and local Git history.

```sh
previous=sha256:57a8b3c1a5d7f97e835d55786dc45872ac6da9bc583aea6f81e7e1fb63730605
candidate=sha256:95a4865487ff426f6e03e7ddd2bc4082224b4ca2317b654326e930d361e1117e
bin/test-mcp-upgrade --tool-lists
bin/test-mcp-upgrade --tool-lists --images "$previous" "$candidate"
```

1. Seed separate choices on `05abf7a2`. Keep the personal submission permission. The linked app has scheduling only. Verify both original operation summaries in English and Chinese.
2. On upgrade, check four callable methods for the personal token and three for the app. Revoke the app grant and pending code, then sign out. Restart and verify only the personal token and its four methods remain.
3. On fallback, open the untouched earlier copy. Both grants appear in the older display again. Keep dispatch paused. Repeat the known revocations and sign-out there. Boot once more and check the surviving personal choice.

On 2026-12-17 the source and network-disabled image runs each passed five boots. Every boot checked integrity and foreign keys for all four databases. No broadcast, delivery or job was created. The source runs with no option and `--choices` also passed. The tool-list check renders token details inside Rails. It cannot discover missing revocations or replace a record of operator decisions.

## Limits for a real cutover

The test deliberately assumes the later unsubscribe can be obtained independently and the original keys remain available. A snapshot alone cannot establish who unsubscribed or received a message after it was taken. The pipe is temporary test evidence. A production recovery needs a durable independent source of these events.

Before any authorized upgrade, record the code and image versions, stop writers and dispatch, retain the original instance keys separately, and verify a recoverable snapshot. Test the candidate against a copy. If recovery is needed, preserve the failed state, restore into an isolated directory and reconcile later deletions, opt-outs and provider outcomes before deciding whether to resume. Keep uncertain sends held and workers stopped when evidence is incomplete. Do not run a blind migration reversal or replay an archived queue.

This drill does not demonstrate host replacement, production key custody, external event retention, attachment recovery, public HTTPS or provider delivery. Those require separate evidence.
