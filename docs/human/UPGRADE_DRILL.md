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

## Pause scheduled broadcasts during recovery

An empty queue cannot prevent a new scheduler from finding approved broadcasts and pending marketing deliveries in the primary database. Keep workers stopped and isolate outbound traffic before restoring. On a host running this version, set `RELAYMILL_PAUSE_DISPATCH=1` in the environment of every recovered web, job and runner process before starting it. The preview Compose file forwards the setting to web and worker. Changing a shell variable does not change existing processes.

With the pause enabled, the recurring dispatch and submission jobs leave schedules and claims untouched. The SES sender also declines setup emails and preview copies, including submissions from pages opened before the pause. Check the selected process environment with `bin/rails runner 'abort "Dispatch pause missing" unless Broadcasts.dispatch_paused?'`. This checks the runner only. Verify each service's actual configuration before starting workers.

Keep outbound traffic isolated. Requests already in flight, account diagnostics and other external integrations remain separate. Older builds through Core 394a420, including the 325cb2a trial image, allow manual tests during a pause. Use a matching Core and Pro release and verify the pause on the actual web process.

Keep a record of the snapshot time, later deletions, withdrawals, address suppressions and provider activity. Reconcile against an independent source before resuming. Preserve unknown results for review. After operator approval, unset the variable or set it to exactly `0` and recreate the affected processes. Every other value, including an empty string, pauses dispatch. The next scan can process overdue work immediately and checks consent again.

## Limits for a real cutover

The test deliberately assumes the later unsubscribe can be obtained independently and the original keys remain available. A snapshot alone cannot establish who unsubscribed or received a message after it was taken. The pipe is temporary test evidence. A production recovery needs a durable independent source of these events.

Before any authorized upgrade, record the code and image versions, stop writers and dispatch, retain the original instance keys separately, and verify a recoverable snapshot. Test the candidate against a copy. If recovery is needed, preserve the failed state, restore into an isolated directory and reconcile later deletions, opt-outs and provider outcomes before deciding whether to resume. Keep uncertain sends held and workers stopped when evidence is incomplete. Do not run a blind migration reversal or replay an archived queue.

This drill does not demonstrate host replacement, production key custody, external event retention, attachment recovery, public HTTPS or provider delivery. Those require separate evidence.
