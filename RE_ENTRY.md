# Re-entry

Core is the first independent release priority. Read the [January 2 amendment](SPEC_BASELINE.md#registered-amendment-of-2027-01-02) and [S6 and S7 checklist](docs/human/RELEASE.md) before evaluating a candidate. Recheck every affected shared interface. Record gaps separately from the owner’s publication decision.

Core owns the Rails host, account sessions, workspace memberships and first-operator setup. Read the [baseline receipt](SPEC_BASELINE.md), [runtime decision](docs/agent/05_SPEC_DELTA_PROTOCOL.md#runtime-decision--2026-12-06) and [acceptance matrix](docs/agent/06_ACCEPTANCE_MATRIX.md). The application supports bearer-based draft suggestions. The opt-in native OAuth path supports registration, explicit workspace consent, S256 exchange and revocation. The locked Ruby client and an [optional Python client](docs/human/ASSISTED_DRAFTS.md#check-a-second-sdk-with-native-oauth) have been exercised locally. Independent desktop clients remain pending.

### Confirm each main update

Run these checks in this checkout at the start of each iteration. Stop on any failed command. Preserve unrelated edits. If only behind and clean, use `git merge --ff-only origin/main` and check again. Resolve any unpublished work before creating another commit.

```sh
(
  set -eu
  test "$(git branch --show-current)" = main
  test "$(git rev-parse --abbrev-ref '@{upstream}')" = origin/main
  for mode in --push ''; do
    test "$(git remote get-url $mode --all origin)" = https://github.com/yorzi/relaymill.git
  done
  git fetch --no-tags origin main
  git status -sb
  git rev-list --left-right --count HEAD...origin/main
  test "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)"
)
```

Verify the change, record its scope in the acceptance matrix and add one new progress ledger entry. Stage only those paths. Review `git diff --cached`, run `git diff --cached --check` and `node scripts/check-progress-ledger.mjs --staged`, then commit with the matching `Work-ID:` trailer. For an authorized main update, immediately run the following from the same checkout.

```sh
(
  set -eu
  git fetch --no-tags origin main
  test "$(git rev-parse HEAD^)" = "$(git rev-parse origin/main)"
  node scripts/check-progress-ledger.mjs --range origin/main..HEAD
  git -c push.followTags=false push --porcelain origin HEAD:refs/heads/main
  git rev-parse HEAD
  git ls-remote --exit-code origin refs/heads/main
  git fetch --no-tags origin main
  git merge-base --is-ancestor HEAD origin/main
  git rev-list --left-right --count HEAD...origin/main
  git status -sb
)
```

Compare the full local and remote IDs. Expect equal tips and zero ahead and behind. A dry run cannot confirm a write. On rejection or an interrupted push, preserve the commit and report the error without credentials. Repeat the remote read, fetch and ancestry check first. If remote main already contains the commit, reconcile any newer work. Otherwise retry only after access is confirmed and the parent still matches. On divergence, review both sides and rerun the checks after reconciliation. Never force push. Git synchronization does not authorize a release.

### Recheck Core release preparation

WORK-20270102-14 · On 2027-01-02, use `468f11e6a6efa4d1fee7363c600d94deb7fa6037` to repeat this Linux amd64 rehearsal. The plan and preview archive are separate outputs. Neither qualifies a release.

| Check | Recorded result |
|---|---|
| [Export the 1.0.0 build plan](docs/human/RELEASE.md#prepare-a-local-build-plan) twice with Buildx 0.31.0, then replay each | Both plans had SHA-256 `fe03b8b743c1ea3e75327498c0c9392262aae609d6a92d34816cb15ffdd77e9d`. The [BuildKit check](docs/human/RELEASE.md#check-the-bundler-installer) on 0.34.0 reported no warnings on amd64. |
| [Rebuild two private previews](docs/human/LOCAL_PREVIEW.md#rebuild-with-retained-linux-dependencies) in independent offline checkouts with Ruby 4.0.10, Node 24.22.3 and Python 3.12.14 | Each archive measured 181,800,030 bytes with SHA-256 `90b85631faab3f809a33a26dd2334a788ab87300e8692d752eec068c91812f91`. Both were refused under the parent revision. |
| [Check the packaged files and image IDs](docs/human/LOCAL_PREVIEW.md#check-the-revision-of-a-rebuilt-preview) | 380 committed files including four skills, 23 generated files, installer and all Docker and OCI layer checks passed. Application `sha256:9da1d80f90034187c1d8e989908ae7d7f73bb3acead1146edee84f6c2f30a6ed`, proxy `sha256:5813f7eb9b94fac4970f9f576695fe1ed1d53d41586fd3eaa350caf7c4627d9c`. |

Run `python3 -IB test/release-plan.py -v`, `python3 -IB test/stage-install.py -v`, `sh test/preview-check.sh` and `sh test/preview-npm.sh`. Three plan tests, 21 staging tests, eight preview groups and the simulated npm checks passed. Staging also passed with Python 3.13.5. The [two-export comparison](docs/human/INSTALL_STAGING.md#compare-independent-core-builds) used synthetic OCI layouts.

For the application regression use `6b4a5735df16616f9410ae6d3121380e9e8aaefe` with isolated SQLite stores, fresh test assets and `RAILS_ENV=test`. Run `bin/rails zeitwerk:check` and `bin/rails test --seed 61304`. All 721 tests and 16,500 assertions passed without skips. The runtime files, preview inputs, installer and Ruby tests were unchanged through `468f11e6`. Repeat on the actual release candidate.

The preview reused dependency layers. The release plan did not execute a full build. Keep [S6 and S7](docs/human/RELEASE.md) open for independent clean builds, provenance, both native hosts, installation, recovery and the remaining owner and service checks.

### Verify bilingual skills in MCP access

WORK-20270102-07 · Three tests failed on Core `a151383b` before adding the [four instruction files](docs/human/ASSISTED_DRAFTS.md#use-the-four-built-in-skills). With isolated stores, fresh test assets and seed 61302, run `bin/rails test test/{draft_proposals,registry,mcp_access_comparison,mcp_broadcast,mcp_consent,mcp_oauth,mcp_reconnect,mcp_registration,post_send_review,segment,segment_suggestion,workspace_switch}_test.rb --seed 61302`. The 153 tests and 4,391 assertions passed. Chromium 159 passed `--assistant`, `--mcp-consent` and `--restored-access` separately through `bundle exec bin/test-browser-s0`.

After clarifying the submission grant, request IDs and comparison window, repeat the [download checks](docs/human/ASSISTED_DRAFTS.md#verify-the-skill-downloads). The final 18 tests and 582 assertions passed. All eight keyboard downloads matched the source and both access pages fit 320, 768 and 1280 CSS pixels. [Real client and tool checks](docs/human/RELEASE.md#desktop-and-tool-qualification) remain open.

### Rehearse installation staging

Use [the stopped installation guide](docs/human/INSTALL_STAGING.md#reproduce-the-checks). Run `python3 -IB test/stage-install.py -v` and `sh test/preview-check.sh`. The latter uses a Docker double. Keep real instance keys, live stores and preview files out of the exercise.

WORK-20270102-03 · Cloud Linux amd64 on Core `b9f5560dc686` plus the new staging command. A real Rails check initially rejected empty SQLite WAL files. A separate fixture reproduced an unwritable restored directory from a read-only snapshot. After the fixes all eight tests passed, including both platform selections, an attachment with the same basename as a WAL, and read-only media. The preview checks passed. On three isolated directories, Compose parsed the generated configuration and Ruby 4.0.10 prepared and verified the production schema with dispatch paused and external sockets blocked. The synthetic attachment survived both copies. This was a same-source rehearsal with example image IDs. No image, host, public entry point or cross-version migration was exercised.

WORK-20270102-04 · [Compare withdrawals before a switch](docs/human/INSTALL_STAGING.md#compare-email-withdrawals-before-a-switch) with `python3 -IB test/stage-install.py -v`. All ten tests passed, including different topics, addresses, contacts and workspaces with unchanged counts. The isolated source rehearsal above also ran across the manual opt-out migration on Linux amd64 with Ruby 4.0.10. The two copies initially matched. A new all-email withdrawal on the upgraded copy blocked a match with the fallback. The original and fallback still matched. No attempts were created. Both commits used the same dependency lock. The check did not run published images or exercise an actual cutover.

### Follow a broadcast from Today to recipient results

[Desktop workspace](docs/human/screenshots/workspace/today-en.png) · [Phone directory in Chinese](docs/human/screenshots/workspace/today-zh.png) · [Broadcast editor](docs/human/screenshots/email-preview/editor.png) · [Phone approval](docs/human/screenshots/broadcast-approval/submitted-mobile.png)

Use a disposable workspace with synthetic contacts. Keep dispatch paused for manual checks. The isolated browser fixtures simulate provider responses and must never use a live account.

1. On **Today**, check the workspace, role, review rights and dispatch notice. A saved schedule can run when dispatch resumes. On a restored copy, compare the snapshot checkpoint with the source before acting. The UTC reading in the normal header is the page time, not evidence of a send.
2. At desktop width, use **Skip to content** or the workspace navigation. On a phone, **Menu** jumps to the home directory. From a detail screen it opens the menu. Escape returns focus to the button. A workspace switch still requires its own action. The standalone guide keeps names and account controls off the help sheet.
3. Choose **Start a draft** as an editor or administrator. The shortcut only opens the form. Check the exact topic key before creating the draft. On **Contacts**, search with the entire address or channel ID. Adding an address alone grants no permission.
4. Follow **Write**, **Audience**, **Review**, **Schedule** and **Results**. Confirm the saved audience and any exclusions. Compare each request with its own submitted copy. An approval leaves the schedule unset. Canceling the confirmation must leave the request unchanged. A withdrawn or superseded request cannot silently reactivate its schedule.
5. For **unconfirmed** mail, open the request-specific results on Today and match the attempt number and UTC time against the provider's records. Today lists three requests per page, newest request number first. Choose **Show older broadcasts** to continue. A late receipt can clear an older page. Choose **Back to latest** to check recent requests again. Do not resend while an outcome is unknown.
6. Read **Current status** against the submitted audience. A recipient without a delivery row has no recorded result. The history below can count the same person under acceptance, a receipt and a later complaint. Never add these totals. A late receipt can remove someone from a filter. Look up the original attempt on the same request. SMTP acceptance alone cannot establish delivery.

With isolated test storage and the test assets built, run the following from the Core root. The browser checks bind to loopback. The first-letter exercise creates separate synthetic author and reviewer sessions.

```sh
bin/rails test test/{workspace_guide,workspace_reviews,channel_campaigns,post_send_review,broadcast_approval_access,report_summary,workspace_switch}_test.rb --seed 61301
bundle exec bin/test-browser-s0 --workspace-guide
bundle exec bin/test-browser-s0 --contacts-zh
bundle exec bin/test-browser-s0 --paused-draft-zh
bundle exec bin/test-browser-s0 --approval-comparison
bundle exec bin/test-browser-s0 --first-broadcast
bundle exec bin/test-browser-s0 --late-receipt
bundle exec bin/test-browser-s0 --held-broadcasts-independent
bundle exec bin/test-browser-s0 --held-broadcasts
bundle exec bin/test-browser-s0 --restored-access
bundle exec bin/test-browser-s0 --held-steps-zh
bundle exec bin/test-browser-s0 --post-send-review-zh
bundle exec bin/test-browser-s0 --mcp-consent
bundle exec bin/test-browser-s0 --model-settings
bundle exec bin/test-browser-s0 --model-settings-zh
bundle exec bin/test-browser-s0
```

For the whole Rails suite, use `bin/rails test --seed 61301` on a separate disposable database. In the independent-review browser run, use the keyboard to open the inactive schedule from the guide. Confirm the saved time matches and neither scheduling nor retry is offered. In the model settings checks, include the menu in the tap-target checks when visible and verify it hides on the desktop.

WORK-20270102-02 · On Core `3c716cb563c1` two of the three Today tests failed with the new expectations. On Cloud Linux amd64 with Ruby 4.0.10, run `bin/rails test test/{workspace_guide,workspace_switch,post_send_review,broadcast_approval_access,report_summary}_test.rb --seed 61301`. With paging, 79 tests passed with 1,888 assertions. Check the viewer role, both languages, invalid cursors, another workspace and a late receipt with dispatch paused and enabled in synthetic fixtures. Both held broadcast browser variants and the workspace guide passed in Chromium 159. At 360 CSS pixels, Enter traversed 11 distinct requests in groups of 3, 3, 3 and 2 and returned to the latest page with focus on the heading. No external requests or deliveries were needed.

### Check the review controls

On a pending review, read the status, then use Tab and Shift+Tab to check the focus ring and move between approval and rejection. Destructive actions have a distinct outline and a text label. On an approved broadcast, start the schedule check. Cancel receives focus first. If the approved time has arrived, check the separate acknowledgment before confirming. Inspect the state after revoking a sequence version.

Run `bin/test-browser-s0` with each of `--first-broadcast`, `--marketing`, `--retry-delivery`, `--approval`, `--sequence` and `--sequence-zh` in a synthetic checkout. The shared checks exercise the live controls and reflow at 360, 768 and 1440 CSS pixels with normal and doubled text. They also check a 720 by 450 viewport. With full Chromium installed, set `RELAYMILL_TEST_ZOOM=1` to check native 200% page zoom in a fresh profile using only a sanitized static copy of each review panel and its styles. The zoom copy cannot submit decisions.

### Verify independent broadcast decisions

Core retains the existing approval rule. A trusted host extension can require a separate reviewer through `RelayMill::Reviews::DecisionRules`. The rule receives the workspace ID. Only an explicit negative answer opts out. A failed policy read cannot give the author a second role. The policy is independent of notification availability and applies to broadcast decisions, including rejection. Sequence decisions retain their existing rules.

When this restriction applies, another designated member must decide. An earlier self-approval remains visible but cannot authorize a new registration, due start, claim or retry. Check historical outcomes before an authorized reviewer revokes the decision. An unstarted broadcast can then be submitted again. The agent continues to treat an existing active decision as occupied. Do not repeat a delivery whose outcome is unknown.

In isolated storage run `bin/rails test test/{broadcast_approval_access,broadcast_approval,mcp_broadcast,mcp_oauth,marketing_delivery,registry}_test.rb --seed 61275`. Check both policies, a failing rule, an already registered broadcast, an old claim, a refusal and an independent reviewer who loses access. Check the human-only decision boundary and both separate agent grants.

### Recognize an approval without an independent reviewer

When a workspace requires another reviewer, **Independent approval missing** flags an earlier approval by the author or a decision without a reviewer or decision time. Open **Email broadcasts** or **Approval requests → Review history**. The history keeps the recorded decision. Follow the request link to review the evidence. A scheduled broadcast cannot start under that decision. If a submission has already started, check the actual results, including any still awaiting confirmation. Do not resubmit an unknown result.

工作区要求异人审批时，请在「邮件广播」或「审批请求 → 审批历史」查看「缺少独立审批」。旧单仍保留原批准记录。原排期不会执行，已开始的广播请先核对每次尝试和回执。结果未知时切勿重发。

Use isolated storage and compiled test assets. Run `bin/rails test test/broadcast_index_test.rb test/workspace_reviews_test.rb test/broadcast_approval_access_test.rb`, then run `bin/test-browser-s0 --held-broadcasts-independent` and `bin/test-browser-s0 --held-broadcasts` separately. The first browser fixture enables the test rule after recording 11 started broadcasts and one saved schedule. Check history, open a broadcast by keyboard, refresh the summary and follow the original request at 360 px. Both fixtures check the paused guide at 360 and 1280 px. The approvals, attempts, delivery results and queue must remain unchanged.

### Check other channels while dispatch is paused

Open the broadcast guide in the selected workspace. The waiting list covers email. When other channels supply recovery counts, review the records visible to your current membership. A channel can report approved scheduled and processing versions alongside unresolved deliveries. A registration history instead shows all recorded versions, including inactive ones, the subset without attempts and the number of unresolved attempts.

The guide reads the current copy. Check a retained snapshot and later provider records separately. Missing figures require manual verification. A zero count or a version without attempts cannot establish that delivery never happened. Keep dispatch paused and do not retry an unknown result.

Run `bin/rails test test/{workspace_guide,channel_campaigns,broadcast_approval_access,workspace_switch}_test.rb --seed 61273` and `bundle exec bin/test-browser-s0 --workspace-guide` in isolated storage. Test both pause modes, a hidden list, an old scheduler, invalid totals and paths. Switching workspaces requires confirmation while membership exists. Removing that membership must make the link unavailable.

### Compare an email approval

Check the workspace and the request number before deciding. Open the previous approved request to compare saved content. The comparison uses the last earlier approval of this broadcast with a recorded decision and actor, including a later withdrawal or replacement. A rejected or undecided request cannot become the comparison base. Missing history is labelled separately.

Review additions, removals and changes of identity or address version. The page shows up to five removed contact IDs. Open the earlier request for the complete original list. Expand the saved recipients to page through 50 rows at a time. These identifiers describe the request at submission. They do not report current contact names, today’s eligibility or delivery status.

Run `bin/rails test test/{broadcast_scope,broadcast_approval_access,workspace_switch,broadcast_approval}_test.rb --seed 61271` with isolated test storage. With 128 synthetic recipients, replace one, change an identity and update an address version. Check all three pages, previous and next links, settings, missing data, prior decisions and workspace boundaries. Run `bundle exec bin/test-browser-s0` separately with `--first-broadcast`, `--approval` and `--marketing` after building test assets.

### Compare personalized values across requests

If the first sample looks unchanged, check **Submitted audience** before deciding. The summary counts recipients on both lists whose saved personalization values changed. Follow the page link to see the marked contact IDs. If changes span several pages, the link advances to the next page with changes and wraps to the first. Newly added and removed contacts are counted separately. The comparison never displays individual fingerprints or looks up current names or addresses.

A change in the set of fields, such as replacing the reader’s name with their language, is listed under **Personalization fields**. In that case there is no per-reader count. If the saved values for the same fields are incomplete or inconsistent, review both requests separately. The comparison cannot establish current permission.

Run these checks with isolated test storage and compiled assets.

```sh
bin/rails test test/broadcast_scope_test.rb --seed 61273
bundle exec bin/test-browser-s0 --approval-comparison
```

Approve the original letter for 51 synthetic readers, change only the last reader’s name and submit again. Both lists and the first sample stay the same. The earlier page missed the change. Now the keyboard link opens page two and returning to page one clears the row marker. Check English and Chinese at 360, 768 and 1,440 pixels. Reverting the live name must preserve the historical difference. The additional 102-reader check skips an unchanged middle page. Viewing the comparison leaves the decision and delivery records untouched.

### Jump between email permission forms

Open **Topic permissions** for one email address as an editor or administrator. Check the address, then use **Email opt-outs** to record a withdrawal or **Consent form** to record evidence of permission. **Broadcast drafts** appears only when a topic is eligible. Opening a section moves focus within the page and leaves both forms untouched. Saving a form is a separate action.

Run the checks with compiled test assets and isolated storage.

```sh
bin/rails test test/marketing_permissions_test.rb -n /email_permission_shortcuts/
bundle exec bin/test-browser-s0 --permissions-zh
bundle exec bin/test-browser-s0 --paused-draft
bundle exec bin/test-browser-s0 --paused-draft-zh
```

At 360 pixels, type a topic into the consent form. Use the keyboard to jump to opt-outs and back. Check that the opt-out topic stayed empty, the original value survived and the jumps sent no requests. Withdraw the last eligible topic to remove the drafts link. Withdrawing all email removes the shortcuts. A viewer or an address on another channel has no email shortcuts.

### Match a topic to the intended broadcast

Copy the exact topic key from **Topic permissions**. Creating a draft fixes its key. If you mistype it, create the right draft and keep the consent evidence unchanged. In Chinese, copy **主题标识** into **主题键**. A hyphen and an underscore identify different topics.

For an email address with a current permission, follow **Email broadcasts** from the draft section to check the key. Compare the broadcast number by **Choose a contact** with the numbered link next to the action. Open that link to check the draft without adding a recipient. The list omits broadcasts that have started or already have a selection for this contact at any address.

For a manual list, add the address. For a segment, choosing the address only tells RelayMill which one to use if the contact matches. It cannot expand the segment. Adding a selection invalidates pending or existing approval, so check the number even when names and keys match.

Use isolated test storage and compiled test assets.

```sh
bin/rails test test/marketing_permissions_test.rb -n /choosing_a_broadcast/
bundle exec bin/test-browser-s0 --paused-draft
bundle exec bin/test-browser-s0 --paused-draft-zh
bundle exec bin/test-browser-s0 --permissions-zh
```

Check the missing key, another workspace, viewer access, two identical names and an address outside the segment. The first two browser checks start with an empty workspace. The third compares the two actions for identical names and verifies that both disappear after withdrawal.

### Preview a saved draft before choosing a sender

In an empty test workspace, keep dispatch paused. Add two fictional email contacts and record consent for each address with the same topic key. Create a draft with that key. Use **Choose a contact** and **Topic permissions** to add each reader. Select **Studio letter**, write a greeting with `{{ contact.name }}`, leave the sender and time blank and save.

Open **Preview saved email**. For each reader, check the address, [current eligibility](#preview-an-eligible-reader) and greeting in both HTML and plain text. The draft explains why submission is unavailable. If the sender list is empty, configure an email channel before seeking approval. Otherwise choose a broadcast sender and save successfully. A failed save must not enable submission on a draft that still lacks a sender.

Run with isolated test storage and built test assets.

```sh
bin/rails test test/broadcast_approval_access_test.rb -n /missing_saved_sender/
bundle exec bin/test-browser-s0 --paused-draft
bundle exec bin/test-browser-s0 --paused-draft-zh
```

Each browser run starts with a claimed instance and no contacts, channels or drafts. Expect two manual recipients and no schedule, personal token, approval, delivery, attempt, queued job or external request. The request test also checks a direct submission and the first successful sender save. These checks stop before approval.

### Preview an eligible reader

Choose the broadcast preview. The default list uses eligible selections or eligible segment members in contact order, eight at a time. After submission starts, the lookup stays inside the original snapshot and checks the stored inputs. A preview can show a qualifying subset even when another contact blocks the whole request. Eligibility is checked again before delivery.

**Workspace addresses** lets a reviewer check a sample, including when the eligible list is empty. An address outside the current eligible audience is labelled as a sample. Opening a sample never adds it to a broadcast. A test copy still has its own separate recipient and permission checks.

For a personalized subject containing a control character, follow the web error to the affected contact in the selected workspace. Check the input before submitting again. A fixed subject error must not point to an unrelated contact. The agent interface retains its generic response.

Run `bin/rails test test/{broadcast_approval,broadcast_approval_access,mcp_broadcast,marketing_delivery}_test.rb --seed 61269` with isolated test storage. Exercise off-page selections, segment exclusions, a changed started audience, an empty result and a tab in the second reader's name. Check that an error never echoes the contact's name or address. After building test assets run `bundle exec bin/test-browser-s0 --broadcast-draft` and `bundle exec bin/test-browser-s0 --approval` separately. Confirm the consent field, preview modes, existing withdrawal and the review flow.

### Count visible pending reviews

Use the pending requests section on the workspace home page to open the relevant list. The total covers only queues visible to this member. A pending record still needs a check of the actual version and time. Viewing the count does not grant authority to decide. Open a different workspace and check its counts independently. A warning replaces the total if a participating channel fails to return a usable count.

首页按当前成员可查看的范围汇总待审批请求。点击各类数量可打开对应的待审批列表。待审数量不代表本人有审批权。若部分数量暂时无法读取，请逐一核对。

The host counts pending email broadcasts and sequence revisions. A registered campaign adapter may implement `pending_reviews(membership, locale)` and return `RelayMill::Channels::Campaigns::Pending.new(link, count)`. The link uses the existing localized `Link` type. Return a nonnegative integer and an exact local workspace collection path ending in `?view=pending`. Reapply the same workspace and role checks on the destination before filtering and paginating. Return nil for an inaccessible queue. Existing adapters without the method remain outside the summary. Never call a provider to populate these counts.

Run `bin/rails test test/{workspace_guide,workspace_reviews,channel_campaigns,workspace_switch,broadcast_approval_access,identity}_test.rb --seed 61268` in isolated storage. Check three visible pending requests, one in each of three queues, then a different workspace with none. Verify the direct links, the sequence replacement and unavailable counts in both languages. Use compiled assets to run `bundle exec bin/test-browser-s0` with `--workspace-guide`, `--first-broadcast` and `--approval` individually.

### Read the email broadcast list

Choose **Email broadcasts** on the home page. Each row links to one broadcast and shows the topic and the latest review or submission state. A started submission takes precedence. When an approval is withdrawn after work started, check both the decision and the recorded results. **Submission complete** describes provider acceptance. Check receipts separately for delivery. An unconfirmed result still requires investigation.

在首页打开「邮件广播」，核对每行的主题和状态。已开始提交的广播也可能被撤回，请同时核对审批结论和已记录的提交结果。收件情况请查看回执。结果不明时请先核实。

Run `bin/rails test test/{broadcast_index,broadcast_recipient,broadcast_approval_access,workspace_guide}_test.rb --seed 61267`. Verify the two queries for a page of 50 broadcasts, including a single state query. Check a previous suppression with and without its contact in the started snapshot. Test a pause with an unresolved claim, an unknown result and a revocation after full acceptance. The list must not load each approval or delivery separately.

Compile the test assets and run `bundle exec bin/test-browser-s0` once per option. Use `--workspace-guide`, `--first-broadcast`, `--approval`, `--broadcast-draft`, `--contact-import`, `--ses-channel` and `--post-send-review`. Confirm the renamed navigation opens the same workspace. The draft flow must distinguish the exact consent topic field from the staff opt-out topic field. Use only intercepted provider fixtures.

### Check which addresses a withdrawal covers

In **Contacts**, open a reader with two email addresses. Under **Unsubscribed topics**, read both the scope and the exact topic key.

- **All email addresses for this contact** covers both addresses and a replacement email. Other channels have their own records.
- **Recorded for this address only** applies to that address. Check the other address separately. A missing withdrawal never grants permission.
- **All marketing email** covers every topic within the indicated scope. A specific topic can still appear in the history. When both records carry the same key, the contact group shows it once per email address.

Use isolated storage and run `bin/rails test test/contacts_flow_test.rb test/topic_unsubscribe_test.rb test/marketing_permissions_test.rb --seed 61277`. A viewer can read both groups in English and Chinese without an edit form. Compare the two similar labels for `product-updates` and `product_updates`. Change one address and recheck the current records. For the browser checks, run `bundle exec bin/test-browser-s0 --unsubscribe` and `bundle exec bin/test-browser-s0 --permissions-zh` separately.

WORK-20261227-05 · IMPLEMENTATION_BUG · FR-02 and FR-07. The previous page merged scopes. Both new viewer checks failed against that page. Cloud Linux amd64 passed 47 tests with 838 assertions after the fix. Chromium verified the operator view after a reader request and after a staff request affecting two addresses. An additional isolated viewer check used two addresses, one Slack identity and an 80-character key. At 320, 360, 768 and 1440 pixels in both languages, the headings identified the two scopes and the page had no edit form. The permissions link stayed on one line at the two smallest widths. Only synthetic data was used.

### Distinguish withdrawn topics on the contact

Run `bin/rails test test/contacts_flow_test.rb` in isolated test storage. Record withdrawals for `product-updates` and `product_updates` on the same contact. Both labels read “Product updates”. Copy the exact key displayed beside each label when recording a request. The all-email choice keeps its translated name. When an address changes, keep contact-wide withdrawals visible and exclude choices specific to the previous address.

WORK-20261227-02 · IMPLEMENTATION_BUG · FR-02 and FR-07. The previous labels hid the difference between the keys. Cloud Linux amd64 passed 16 tests with 279 assertions, including an 80-character key. Chromium ran `bundle exec bin/test-browser-s0 --unsubscribe` with synthetic data and checked the key, the all-email label and the contact layout at 390 and 1040 px.

### Check permission entry after an all-email withdrawal

Run `bin/rails test test/marketing_permissions_test.rb` in isolated storage. An editor can still record a different topic after a single-topic opt-out. After withdrawal from all marketing email, hide the grant form wherever the withdrawal applies. Keep prior records and tracking revocation available. An earlier address-only request still allows a separate contact-wide opt-out. Check a replacement address and a phone identity independently.

WORK-20261227-03 · IMPLEMENTATION_BUG · FR-02 and FR-07. The page offered a grant that the server would refuse. The page now follows the existing opt-out check. The server still refuses a direct submission and no permission is restored. Cloud Linux amd64 passed 17 tests with 285 assertions. In `bundle exec bin/test-browser-s0 --permissions-zh`, Chromium checked the form after one-topic and all-email requests using synthetic identities.

### Record an email opt-out received by staff

On the contact's email address choose **Topic permissions**. An editor or administrator can record a request received by email, phone, in person or through support. Select one topic and its key, or all marketing email and leave the key empty. Check the workspace, contact, addresses and source. Cancel to return without changing permission history. To proceed, tick the confirmation and submit. The last ten staff records show the scope, source, staff account ID and UTC time. Keep any correspondence outside this form.

The withdrawal covers the contact's emails, including future addresses, within the selected scope. It also suppresses each current email address and stops matching sequence enrollments. It does not alter the phone or other channel permissions, re-enable a subscription, erase earlier consent or credit a delivery link. There is no undo action. If an address, scope or membership changes during confirmation, return to the contact and review again.

在联系人邮箱的「主题许可」中登记线下收到的退订。请核对工作区、联系人、所有邮箱、来源和退订范围。选择全部营销邮件时请留空主题键。确认后无法在这里重新订阅。

In isolated storage run `bin/rails test test/{marketing_permissions,contact_deletion,sequence_dispatch,topic_unsubscribe,workspace_switch,broadcast_approval_access}_test.rb --seed 61263`. Include a failed attribution write, two addresses, repeated requests, a workspace round trip, changed staff role, anonymous withdrawal and deletion. With compiled assets run `bundle exec bin/test-browser-s0 --permissions-zh`. At 360 pixels cancel the first review and use the keyboard to record one topic and then all email. Expect two staff records, one independent anonymous withdrawal, five address suppressions and no external requests.

Apply primary migration `20261223000200`. Check down and up on an empty disposable table. Preserve recorded attribution and the paired snapshot when rolling back. A prior application may understand the withdrawal scope without understanding staff attribution. Keep dispatch paused while matching evidence across recovery copies.

### Open a review link in another workspace

A member following a link to the guide, approval list, specific broadcast approval or versioned sequence review can compare the current and linked workspace names. Stay on the home page or confirm the switch. A person with no membership or access to the requested resource gets no target details. The confirmation itself contains no message, audience or report content. A switch only opens a page. Review the original request before making any decision.

A normal HTML view can carry supported filters through sign-in and the switch. A named route reconstructs the destination. A cross-workspace report refresh, unsupported query, prefetch, unversioned sequence or write request cannot request a switch. The most recent prompt is tied to this login, both membership versions and the exact link for five minutes. Switching rechecks the destination and clears any earlier broadcast review. A registered extension must supply a route builder, permitted filters and resource access check together.

In isolated storage run `bin/rails test test/{workspace_switch,workspace_reviews,workspace_guide,identity,sequence_dispatch,broadcast_approval_access}_test.rb --seed 61261`. Check both denial paths and successful navigation after login with the same history filter. With fresh test assets run `bundle exec bin/test-browser-s0 --workspace-guide` and `bundle exec bin/test-browser-s0 --first-broadcast` separately. Hover over Contacts as you change workspaces. The home navigation disables speculative requests so a delayed lookup cannot be sent under the newly selected workspace. Verify the English stay option and Chinese keyboard confirmation at 360 pixels. Check that neither action changes approvals or submits a delivery.

### Invite a workspace member

Apply the primary migration and select the intended workspace. An administrator can open **Members and approvers** → **Invite members**. Confirm the recipient's address and select Viewer or Editor. Copy the one-time code on the result page and provide it privately to the verified recipient. The page shows the expiry in UTC, 24 hours after creation. No mail is sent. To cancel or replace a lost code, open **Pending invitations** and revoke that specific code. Existing memberships are unaffected. A fresh invitation does not change someone's existing role.

An existing user signs in with the invited address and chooses **Join with a workspace code** on the home page. They select the new workspace separately. A new user chooses the same link on the sign-in page, enters the invited address, sets a password and joins in one transaction. The workspace code grants no approval rights. The operator can [manage those separately](#manage-approval-rights). Ordinary **Create account** registration codes remain independent of membership.

在工作区首页打开「成员与审批人」→「邀请成员」，核对受邀邮箱和角色后创建工作区邀请码。请通过安全渠道交给本人。已有账号先登录，再从首页选择「使用工作区邀请码加入」。新用户从登录页选择该入口。邀请码 24 小时内仅可使用一次。审批权由实例运营者另行授予。

Run `bin/rails test test/{workspace_invitation_flow,workspace_invitation,preview_stores,workspace_review_access,workspace_members,workspace_reviews,workspace_guide,identity,broadcast_approval_access,review_events,password_recovery}_test.rb --seed 61260` and the two browser checks below. Exercise expired and withdrawn codes, wrong address, demoted issuer, occupied addresses, stale sessions, failed audit and closed registration. The log check covers generated addresses, codes and passwords. Invitation events retain actor, tenant and record references. The invitation stores an encrypted address and a digest of the code. Inspecting a pending list cannot recover the code.

In a disposable database test primary migration `20261223000100` down and up before issuing any code. Once there is history, preserve it and the paired backup. Reversal refuses to drop those rows. Retaining a recovery review copy clears its sessions and revokes unused codes in that copy, including expired ones. Earlier snapshots without the table are supported. Recovery review blocks issuing and accepting invitations. Check any other restoration procedure separately before enabling access.

### Manage approval rights

On the workspace home page, open **Members and approvers**. Administrators can inspect the current list. To change a grant, the instance operator must also be a member of this workspace. Expand the grant or removal for one person, check the workspace, address and role together and type the operator's current password. This includes grants to the operator. Check the new status from the other account. Removal prevents future decisions and leaves earlier decisions and schedules in place. Cancel a schedule separately if necessary.

Run `bin/rails test test/{workspace_review_access,workspace_members,workspace_reviews,workspace_guide,identity,broadcast_approval_access,review_events,password_recovery}_test.rb --seed 61258` in isolated test storage. Check for a single `memberships` audit event per change in the primary database with actor, workspace, membership and `REVIEW_GRANTED` or `REVIEW_REVOKED`. This resource has no audit list in the admin UI. Verify that a lost session, changed password, stale decision, other workspace or failed audit leaves the grant unchanged. On a recovery review copy only removal is available.

After compiling test assets run `bundle exec bin/test-browser-s0 --first-broadcast` and `bundle exec bin/test-browser-s0 --workspace-guide` separately. The first exercise uses two accounts, keyboard navigation and intercepted delivery. Confirm the operator can grant and remove their own authority, then grant only the intended viewer through the unassigned reminder. The viewer keeps the original role and cannot open the member controls.

### Check the scheduled backup hook

In isolated test storage run `bin/rails test test/check_scheduled_backups_job_test.rb test/registry_test.rb`. The production Solid Queue schedule checks the backup registry every 15 minutes. An empty registry is inert. An extension can enqueue work for the current instance operator only after bootstrap and outside the dispatch pause. The extension must recheck authorization and settings in its own worker. No bucket, retention policy or upload is enabled by the host.

The Linux image provides the age encryption binary and the locked S3 SDK without loading the SDK at boot. On a local Docker engine check `docker run --rm --pull never --network none --read-only --entrypoint /usr/bin/age "$IMAGE_ID" --version` after packaging. A version check does not establish an off-site backup.

### Reconcile reference-only complaints

Run `bin/rails test test/diagnostic_sender_test.rb test/marketing_delivery_test.rb test/sequence_dispatch_test.rb test/sequence_test.rb test/smtp_channel_test.rb test/broadcast_approval_test.rb` with isolated storage. After authenticating an extension's complaint and checking the original Message-ID, an adapter can call `Broadcasts::ProviderReceipt.record_reference_complaint` with the UUID from that ID, its signed route, account, event identity, frozen sender and recipient. The host verifies those against the original attempt. Expect no invented provider ID, one suppression and no downgrade when a late delivery supplies the provider ID. Other receipt types still require a provider ID. The host fixture does not verify provider signatures.

### Separate channel tests from draft copies

Run `bin/rails test test/diagnostic_sender_test.rb test/smtp_channel_test.rb test/marketing_delivery_test.rb` with isolated storage. A registered adapter with a valid binding and only `setup_test` may send a fixed test from channel settings. Only adapters implementing `test_message` can appear in draft choices. With a retained draft, expect no revision, preview submission or marketing approval for a setup-only adapter. An optional `display_name` supplies the adapter label. Existing adapters without a custom label still use the humanized provider key.

### Navigate installed senders

Run `bin/rails test test/smtp_channel_test.rb test/diagnostic_sender_test.rb test/marketing_delivery_test.rb` with isolated storage. In both languages the standalone page must link directly to SES and SMTP. A mounted `ses_channels/additional_senders` partial can append a local link to `content_for(:sender_shortcuts)` for each section that it actually renders. Give the target a unique ID and `tabindex="-1"`. Links must never activate or submit a sender.

Repeat the private host browser check in both editions. At 320, 390, 768 and 1280 pixels, enter each link by keyboard, require a visible focused target and check for horizontal overflow. Each link must measure at least 44 pixels in both dimensions. Rebuild styles for the test and use a disposable asset manifest so a stale local production build cannot mask styling changes.

### Verify a mounted broadcast sender

Skip Core `6ba6231` for paired installations. The first provider-neutral implementation removed the constant retained private engines use for comparing receipt states after a snapshot. Run `bin/rails test test/diagnostic_sender_test.rb`, then run the private checkout's `bin/check-core-host` against this Core using both the retained private revision `22ed01c` and the proposed revision. Require the isolated recovery to replay the late acceptance and refusal history twice without queuing work. A green host-only test cannot establish engine recovery compatibility.

In isolated storage, run `bin/rails test test/diagnostic_sender_test.rb test/marketing_delivery_test.rb test/sequence_dispatch_test.rb test/sequence_test.rb test/smtp_channel_test.rb test/broadcast_approval_test.rb`. The same binding used for a test copy must also supply `marketing_settings(account)` and `submit_marketing(account:, payload:)`. A matching channel revision, explicit enablement, verified postal address, HTTPS origin, DKIM attestation and verified feedback route are required. The adapter returns a non-secret 64-character hexadecimal fingerprint for the receipt scope. No extension becomes eligible for sequence steps or triggers through this contract.

An approval freezes only the public profile and qualified receipt route. The attempt uses the existing receipt namespace column, `topic_arn`. SES keeps its original ARN, SMTP keeps the empty value and the extension route includes provider, workspace, channel and fingerprint. Before calling `Broadcasts::ProviderReceipt.record`, the adapter must verify the original provider notification for that route and normalize the address, sender, attempt reference, message ID and event. Repeat with the private engine to check its signed events, exact payload and suppression. Never count a local receipt fixture as provider verification.

### Check a test-only sender extension

Run `bin/rails test test/diagnostic_sender_test.rb test/smtp_channel_test.rb test/ses_channel_test.rb test/broadcast_approval_test.rb test/registry_test.rb` with isolated test storage. Core continues to provide SES and SMTP. A mounted engine may register an additional adapter with `RelayMill::Senders::Registry` and supply `ses_channels/_additional_senders.html.erb` for the workspace administrator. The extension owns its protected configuration and must hide the controls when unmounted.

An adapter must implement `valid_binding?(account)` and `test_message(account:, user:, subject:, text:, html:)`. The host stores an encrypted binding, an empty region and a sender address. Keep keys outside the record. The rendered draft test uses the signed-in member's mailbox and an exact copy revision. A missing adapter or changed binding prevents testing. Labels indicate test-only scope in both languages. Verify the server refuses campaign approval and excludes these accounts from sequence choices even when a draft still references one. Production dispatch, receipt handling and campaign eligibility require separate qualification.

### Return to instance tools from the workspace

Run `bin/rails test test/workspace_guide_test.rb test/identity_test.rb` in isolated test storage, then run `bundle exec bin/test-browser-s0 --workspace-guide` with compiled assets. The standalone home has no instance shortcuts. An installed extension can supply `workspaces/_instance_navigation.html.erb`. Render it only for the instance operator, even if that user has no current membership. The extension must verify its routes are mounted before offering any links.

In a paired installation, use the operator account to follow the shortcuts from the workspace header in both languages. The backup shortcut should focus the backup section without creating or downloading anything. A workspace administrator without the operator role must have neither link. Existing controller checks still govern every action.

### Check public request limits

For a repeatable check of the shared identity budget, run the three files below with `--seed 26481`. The registration and password recovery tests hold the test clock at second 58 of one minute. The next over-limit submission must return 429 with `Retry-After` equal to 2. The existing public request tests exercise the next minute separately.

On 2026-12-19 one full run returned 303 on the last registration instead of 429. The same seed passed on a fresh run before this test change. Rack::Attack uses the current minute for its cache key. The previous test could cross a minute boundary, although the failed run did not record its exact request times. With the clock held, the three files passed 20 tests and 1,889 assertions. The full suite with test assets and `RELAYMILL_TEST_SMTP_DKIM=1` passed 466 tests and 10,004 assertions. Both runs used seed 26481 and had no skips. The application limits and registration settings are unchanged.

Run `bin/rails test test/identity_test.rb test/password_recovery_test.rb test/public_request_limit_test.rb` with isolated test storage. The application uses Rack::Attack and Solid Cache. Default one-minute buckets are per client IP. Identity submissions share 12 requests, MCP operations share 120, tracking allows 240, unsubscribe page views and submissions have separate allowances of 240 each, and SES notifications share 600 across account IDs. A 429 includes the seconds until the next window in `Retry-After`.

Check that exhausting views and tracking still permits a valid one-click withdrawal, another client remains independent, and the next minute admits requests. These are initial application limits. Rehearse expected peak traffic and check client IP attribution through the target proxy before enabling a live integration. Avoid caching a throttled response for other clients.

### Check application log privacy

Use a fresh test storage directory with database overrides unset. Keep the directory private. Run `RAILS_ENV=test bin/rails db:prepare`, `bin/rails test test/log_privacy_test.rb test/model_settings_flow_test.rb test/ses_channel_test.rb test/marketing_delivery_test.rb`, then `bin/rails test` and `bin/brakeman --no-pager`. Set `RELAYMILL_STORAGE_DIR` to that directory for all Rails commands. The test environment places its log there too. Check for both a passing suite and the log check summary. A failed scan sets a nonzero status even if the assertions passed.

The scan follows a random marker in the Rails log and compares the exact synthetic values registered by each exercise. It checks real configuration requests, an SMTP rejection, a malformed notification, a hook route, credentials and a job argument. The log must retain request results and job completion. Keep Rails at info level. Debug output can include raw request bodies and SQL values before filtering. The built-in formatter also removes hook path identifiers and bearer values from exception text. Review any replacement logger separately. The test does not cover a reverse proxy, external log collectors, existing files or arbitrary provider errors.

### Admit verified orders to an approved sequence

Only mounted order adapters can offer payment connections. Administrators configure them in the selected workspace. Each approval binds a single event type, connection and revision. A paid order cannot authorize a reminder for an expired checkout. An adapter offering both must supply distinct keys and use `ExpiredSource`, `expired_checkout` and `ExpiredEvent` for expiration. Withdraw that proof on a linked purchase to stop unsent reminders. Provider-specific validation and durable pending work live in the private edition. A one-minute scan asks installed adapters to requeue pending work. Neither the scanner nor a queue payload can grant marketing permission.

Run `bin/rails test test/order_sequence_test.rb test/sequence_test.rb test/sequence_dispatch_test.rb` in isolated test storage. Verify the connection in the localized review, replay under concurrent workers, consent and withdrawal, timing, period limits, and loss of evidence between steps. The fixture intercepts provider requests. These checks do not test a live purchase. For a migration rehearsal run `bin/rails db:prepare`, then on an empty disposable primary run `bin/rails db:migrate:down:primary VERSION=20261215001100` followed by `bin/rails db:migrate:up:primary VERSION=20261215001100`. A recorded expiration approval prevents this rollback. To check the prior order migration too, step down in reverse order (1100 then 0900) and up in forward order on a fresh empty database. Keep a matched pre-upgrade copy and the later history separately.

### Review material before requesting a draft

An installed source can register a local `draft_source_link(workspace_id, locale)` and `draft_material(workspace_id, reference)` with `RelayMill::Connectors::Registry`. Use the link and material types in `RelayMill::Connectors::DraftSources`. Return only authorized material for the requested workspace and change the revision when the item or its binding changes. Only current editors and administrators see these links. Pass the registered `connector` key and opaque `material` reference to the workspace draft suggestions route. Never put notes or credentials in links.

Opening material only renders escaped text. Check the source, edit the brief, choose a topic and language and review the selected model before explicitly requesting a suggestion. Material over 4,000 characters stays available for selection with an empty brief. A changed source or model stops the stale request. Paused instances can inspect source text locally. Saving a suggestion makes an editable draft without recipients, sender, approval or schedule.

Run `bin/rails test test/draft_proposals_test.rb test/registry_test.rb` with test storage and `bundle exec bin/test-browser-s0 --assistant` with precompiled assets. The former exercises optional sources and stale forms. The browser uses MCP and a simulated model. No external connector or real model is required.

### Inspect a saved SES sender

In **Email channel**, an instance operator who administers the selected workspace can run the [read-only SES checks](docs/human/SES_QUALIFICATION.md#run-a-read-only-ses-preflight) separately from the local marketing checks and test email. Obtain authorization for provider access first. Leave marketing disabled during qualification. For offline verification use `bin/rails test test/ses_preflight_test.rb test/ses_setup_test_email_test.rb test/ses_channel_test.rb test/marketing_delivery_test.rb` and, with compiled assets, `bundle exec bin/test-browser-s0 --ses-channel`.

### Check optional campaign extensions

An installed channel may register through `RelayMill::Channels::Registry`. Its optional `campaign_link(workspace_id, locale)` returns a `RelayMill::Channels::Campaigns::Link` with a label and an absolute local path for the selected workspace. Only use this for navigation. The destination must authenticate the session and check current workspace membership and permissions. The recurring broadcast job also calls `dispatch_campaigns_due(now)` on participating channels with its UTC clock. Extensions must recheck the pause, permission, frozen request and unique claim before any external operation. A failing extension emits a fixed warning and leaves other handlers available.

Channel approval records can include `Broadcasts::ApprovalDecision` and implement `matches_draft?`. The shared code checks current approver status while holding the broadcast lock and records who decided or revoked the request and when. The extension owns its records and submitted scope. Core loads without an extension.

Run `bin/rails test test/channel_campaigns_test.rb test/registry_test.rb test/broadcast_approval_test.rb test/broadcast_approval_access_test.rb test/review_events_test.rb test/marketing_delivery_test.rb` and `bundle exec bin/test-browser-s0 --first-broadcast` with isolated test stores. Check navigation after switching workspaces, absent and broken handlers, pause, login and the existing email flow. The browser uses intercepted requests.

### Reconcile the first letter

Use a disposable Core checkout with [host dependencies](#run-the-host-checks) and no database URL overrides. In the test shell, export `RAILS_ENV=test`. Set `RELAYMILL_STORAGE_DIR` to a fresh private directory for the test databases and log, and export it for all commands. Run `bin/rails db:prepare`, `bin/rails tailwindcss:build` and `bin/vite build --mode test` before the checks below. Use only synthetic data.

```sh
bin/rails test test/broadcast_approval_access_test.rb test/review_events_test.rb test/marketing_delivery_test.rb -i '/BroadcastApprovalAccessTest|ReviewEventsTest|first_letter_keeps|signed_SES_notifications|transport_timeout|a_committed_unknown|a_signed_late_acceptance|a_receipt_racing|segment_growth_after_a_rolled_back|one_review_policy_read|separate_reviewer_policy|refused_attempt_stays|earlier_layout_keeps|segment_replacement_after_rejection|concurrent_retries|revocation_blocks|unknown|timeout_on_a_plain/' --seed 61226
bundle exec bin/test-browser-s0 --first-broadcast
```

The two-reader fixture uses the `notes` topic. Follow [the approved snapshot](app/models/broadcast_approval.rb) through [scheduling](app/services/broadcasts/schedule.rb), [claim](app/services/broadcasts/submit_delivery.rb), [receipt matching](app/services/broadcasts/provider_receipt.rb) and [the report](app/services/broadcasts/delivery_report.rb). The [test](test/marketing_delivery_test.rb) submits once to an intercepted endpoint. Reject a receipt for Alder against Birch's attempt. A matching late acceptance settles uncertainty. A duplicate changes no count. A later delivery receipt raises the delivered count from zero to one.

The browser uses a separate one-reader fixture. Before scheduling, there is no report shortcut. After scheduling, follow **View delivery report** or **查看投递报告** beside the request number. Focus must move to the report without losing the current filter. Refresh reads the reviewer policy once for the displayed report. An actual retry must check it again under lock. [Only a confirmed rejection can be considered for a manual retry](#authorize-one-retry).

#### Follow two readers through a late receipt

From the [disposable checkout](#reconcile-the-first-letter), run `bundle exec bin/test-browser-s0 --late-receipt`. This separate scenario uses the two studio readers and the `studio-notes` topic. The operator test copy and the single marketing request are intercepted separately. The original `--marketing` walkthrough and the single-reader bootstrap remain available.

1. Approve both readers. Alder opts out before scheduling. Confirm one eligible and one blocked reader. Follow **View delivery report** with Enter. Use the [shortcut beside the zero opt-out count](#find-opt-outs-before-submission) to see the withdrawal without an attempt.
2. Use **Show only unconfirmed** to find Birch’s inconclusive attempt. Open the attempt number with Enter. Check the highlighted number in the read-only history. Return to **Show only unconfirmed** and keep the number for comparison. A simulated disconnect, HTTP 503 and response without a report must preserve the last read time and the visible result. A second submission scan while approval is valid must create no new attempt. There is no retry form.
3. A synthetic signed notification for the wrong reader returns 422. The original attempt stays unconfirmed. When the matching acceptance arrives, refresh the same filter. It now has no matching row. Choose **Find by attempt number** and enter the original digits. Check the highlighted number, then compare **Show recipients accepted at least once**. Repeat the lookup and refresh with JavaScript disabled. Repeating the notification must leave one acceptance and zero deliveries.
4. After the delivery notification, select **Show only recipients with a delivery receipt**. The same attempt retains its inconclusive local response and now shows one receiving-server confirmation. Revoke the approval. Neither acceptance nor delivery establishes inbox placement or readership.

WORK-20261226-20 · Cloud Linux amd64, Ruby 4.0.10 and Chromium on Core `057ae1479d44` with the browser fixture. Checked widths of 360, 768 and 1440 CSS pixels. The approval, marketing, retry, bootstrap and late receipt browser paths passed. The full Rails suite passed 687 tests and 14,827 assertions with seed 61227. After tightening the final revocation check in the test driver, the late receipt path, Ruby style and five focused files passed again (206 tests, 3,320 assertions). See [the browser steps](test/s0/late_receipt.mjs) and [the notification driver](test/support/late_receipt.rb).

##### Find the same attempt while another recipient is unconfirmed

Follow [the handoff steps](docs/human/SES_QUALIFICATION.md#review-a-recorded-attempt-after-an-interruption). Use the isolated test databases and rebuild Tailwind and Vite before running these checks.

```sh
bin/rails test test/marketing_delivery_test.rb test/workspace_switch_test.rb -n '/test_(unconfirmed_reports_distinguish|attempt_numbers_stay|acceptance_follows_the_same|acceptance_awaiting_feedback_is_separate|retry_history_counts|retry_requires_an_explicit_confirmation|restored_reports_keep_the_source|first_letter_keeps|empty_receipt_filters)/' --seed 61301
bundle exec bin/test-browser-s0 --late-receipt
bundle exec bin/test-browser-s0 --first-broadcast
bundle exec bin/test-browser-s0 --retry-delivery
```

Start with two unconfirmed recipients. Save the link on the first attempt number. After a signed acceptance only the other person remains on that list. Open the saved link, then refresh it after delivery. Require one recipient, the original highlighted number, a whole-request count of one still unconfirmed and no retry form. Check a historical attempt after a retry, a recipient beyond the first page, restore markers in both languages and an explicit workspace switch. A number from another request must reveal no matching row. The browser uses the separate opt-out fixture above. Wait for the scheduled page to show the first attempt by partial refresh. Open the linked number with Enter. After acceptance, use **Find by attempt number** and compare the two destinations. Both must identify the same request and attempt without a filter or cursor. Repeat both paths with JavaScript disabled.

WORK-20270102-01 · Cloud Linux amd64, Ruby 4.0.10 and Chromium 159. On Core `21cdcc50c464` four of the ten focused tests failed with the new expectations. With linked numbers all ten passed with 919 assertions. The full suite passed 716 tests and 16,267 assertions with seed 61301. The log check covered 333 synthetic values. Late receipt, first broadcast and retry passed in Chromium. The late receipt check used Enter and compared both lookup paths with and without JavaScript. These checks cover synthetic source fixtures. Existing installers have not been rebuilt.

WORK-20261230-01 · Cloud Linux amd64, Ruby 4.0.10. Six of nine focused tests failed on the previous host with the new expectations. The first browser check also caught a missing input when an open page changed from scheduled to sending. After the fix, all nine tests passed with 850 assertions. The full suite passed 706 tests and 16,106 assertions with seed 61301, including the eligibility rows after the lookup form. The log check covered 331 synthetic values. Chromium passed late receipt, retry, approval, marketing, first broadcast and both held broadcast paths. The late receipt check covered 360, 768 and 1440 CSS pixels. These results cover the source checkout with synthetic data. Installed builds, live delivery and an independent operator still need verification.

##### Read a restored report against the source

Follow the same request number and original attempt on both installations. **Last read** is when this page read its own database. **Snapshot only** excludes later changes. If changes were replayed, compare the source checkpoint in UTC. A refresh on the copy cannot fetch newer receipts from the source. Keep dispatch paused and treat an inconclusive attempt as unresolved until reconciled.

In an isolated checkout run `bin/rails test test/marketing_delivery_test.rb test/workspace_guide_test.rb -n '/restored_reports_keep_the_source|empty_receipt_filters|restore_review|paused_restore|first_letter_keeps|retry_history_distinguishes_SMTP/' --seed 61230`. Check the summary and a bookmarked approval in English and Simplified Chinese. Ordinary pauses have no copy marker. Compare a base snapshot with a replay checkpoint. Verify that neither full nor partial reads create another attempt. Run `bundle exec bin/test-browser-s0 --late-receipt`. A simulated stale copy marker must trigger a full navigation before the matching receipt arrives.

WORK-20261228-03 · The original report lacked the copy marker. With the fix, the nine focused tests passed 637 assertions and the full Rails suite passed 698 tests and 15,638 assertions with seed 61230. The log check covered 324 synthetic values. Chromium passed the late receipt, restored access and first broadcast paths. These source checks cover simulated state changes. A separate exercise is required to compare independently restored installations.

##### Count attempted deliveries across filters

Use the total above the approval’s recipient list to answer how many deliveries had at least one attempt. It covers the whole request, even on an empty page. Each retry belongs to its original delivery. Someone skipped before sending or blocked by a preparation error has no attempt. One recipient can count in both acceptance and delivery. Do not add the event totals.

With isolated storage, run `bin/rails test test/marketing_delivery_test.rb -n '/a_preparation_failure_has|retry_history_distinguishes_SMTP|retry_history_counts_each|first_letter_keeps/' --seed 61230`. Follow the [late receipt steps](#follow-two-readers-through-a-late-receipt) and run `bundle exec bin/test-browser-s0` separately with `--post-send-review` and `--post-send-review-zh`.

WORK-20261228-02 · Four missing totals reproduced on the old approval page. All four tests passed with 137 assertions after the change. The two-reader example showed one attempt in the summary and on the approval, even after a repeated acceptance and a delivery. The retry filter kept 27 attempted deliveries across both pages. Chromium passed the intercepted late receipt flow and both review languages. No provider or model was contacted.

##### Find the attempt after a filter clears

An empty page can mean a receipt changed the list or the cursor passed the last matching recipient. Check that the first line of guidance warns against resending. On a later page, open **First page of filtered results**. When **Show recipients accepted at least once** is available on the first page, check there. Otherwise select **All results**, expand **Recipient results** and compare the request ID and original attempt number. Leave an unknown outcome on hold.

From the same isolated checkout, run `bin/rails test test/marketing_delivery_test.rb -n '/empty_receipt_filters/' --seed 61229` and the [late receipt browser check](#follow-two-readers-through-a-late-receipt). Exercise **Show only unconfirmed** after acceptance and **Show only accepted without feedback** after delivery. Check full pages and report refreshes in English and Simplified Chinese. A page with no attempts or an unrelated filter keeps its usual empty message. Only point to choices available for the provider.

WORK-20261228-01 · The two checks failed on the old view and passed with the hint. In isolation, the focused set passed 8 tests and 352 assertions. The full Rails suite passed 697 tests and 15,283 assertions with seed 61229. Chromium followed the same attempt from timeout to late acceptance and delivery, checking the empty state at 360, 768 and 1440 CSS pixels. First broadcast and manual retry also passed. Test requests were intercepted. Independent user handoff and live delivery remain unverified.

#### Find opt-outs before submission

**Unsubscribed through this broadcast** counts withdrawals through this message. A reader who opted out before submission can have zero attempts. If the report has skipped recipients, follow **Check skipped recipients for earlier opt-outs** or **在已跳过的收件人中查找发送前的退订** next to the count. Read the reason for each row. A skipped reader may have left the segment or lost permission for another reason. On earlier versions open **Recipient results** and select **Show only suppressed**.

Run `bin/rails test test/marketing_delivery_test.rb -n /the_report_links_to_pre/ --seed 61228` and [the two-reader browser check](#follow-two-readers-through-a-late-receipt). Start from a filtered page with an expired cursor. The shortcut must reset the cursor and keep the same approval. Check the full page and refreshed report in both languages. With no skipped readers or while already showing them, the shortcut should be absent.

WORK-20261226-21 · On Core `33f59190ecea` the new check failed to find the link. On Cloud Linux amd64 with Ruby 4.0.10 the change passed all 44 assertions, 207 focused tests with 3,364 assertions and 688 Rails tests with 14,871 assertions (seed 61228). Chromium passed `--late-receipt`, `--marketing`, `--retry-delivery`, `--approval` and `--first-broadcast`. No provider contact or change to dispatch.

### Observe committed reviews

Extensions can register a callable once with `RelayMill::Reviews::Registry.register(:observer, listener)` in both the web and worker processes. Each immutable event contains only `kind` (broadcast or sequence), `request_id` (approval or sequence version ID) and `stage`. A new pending record emits `requested` after commit. Reusing a pending broadcast does not create a record. A marketing broadcast can emit `processed` once no claiming or uncertain rows remain, including when all addresses were suppressed. Later delivery receipts may change results. Ongoing sequences have no single completion event.

An earlier suppression stays final for the same broadcast, contact and channel, even after a new review. [The observer check](test/review_events_test.rb) verifies that a second request can finish with only earlier suppressions, zero attempts and one completion hint for that request. A remaining claim or unknown result must keep the hint on hold.

Listeners run after commit, so other writers can change state before a listener runs. Treat events as hints. Isolate work by the original workspace and submitted version, check eligibility again, deduplicate overlapping events and honor the dispatch pause. Keep external calls out of the listener. The in-app request remains authoritative if a listener fails or an event is missed. No listener is required for approval, scheduling or viewing results.

Apply the primary migration. Run `bin/rails test test/review_events_test.rb test/registry_test.rb test/broadcast_approval_test.rb test/marketing_delivery_test.rb test/sequence_test.rb` and `bundle exec bin/test-browser-s0 --first-broadcast` with compiled assets. In a disposable test database only, roll migration `20261215000200` down and up. Use `EXPLAIN QUERY PLAN SELECT 1 FROM deliveries WHERE broadcast_id=1 AND status IN ('claiming','unknown') LIMIT 1` to check the lookup index.

### Find inactive email schedules

Check the reminder on the current workspace home page. Follow it to filtered broadcast history and open the original approval. Check whether its schedule is inactive or individual submissions need attention. Review each uncertain result before considering another message. Never resend to the full list to make up for a partial submission.

The reminder covers only the latest review for a broadcast. It includes revoked and superseded approvals. When the workspace requires independent review, it also includes [earlier decisions missing that review](#recognize-an-approval-without-an-independent-reviewer). The original decision stays visible. In each case the schedule must be stopped or the exact dispatch must have pending, unknown, failed or skipped marketing deliveries. A newer review replaces the old reminder. Fully accepted submissions and unscheduled drafts are excluded. The counts are separate from pending review counts. The page makes no new decision, dispatch or notification and does not infer the cause of an old invalidation.

With compiled test assets, synthetic fixtures and disposable storage, run the following checks.

```sh
bin/rails test test/workspace_reviews_test.rb test/workspace_guide_test.rb test/broadcast_approval_access_test.rb test/review_events_test.rb test/broadcast_approval_test.rb --seed 61255
bundle exec bin/test-browser-s0 --approval
```

Check both languages, both pages of a 21-item history, another workspace, a viewer and the schedule editor. In the browser, follow the reminder back to the exact approval made inactive by a saved edit.

Run `bundle exec bin/test-browser-s0 --held-broadcasts-independent` to follow the reminder by keyboard at 360 px. Check 11 incomplete broadcasts and one [blocked schedule in the guide](docs/human/UPGRADE_DRILL.md#check-saved-schedules-against-the-current-review-rule). Open one incomplete report and verify that it has no retry action. Repeat with `--held-broadcasts` under the default rule. These records should produce no reminder. The workspace review tests cover two pages of 21 records, missing decision fields, a separate valid reviewer and one policy lookup per page.

工作区要求异人审批后，从首页提醒进入「核对失效排期和未完成的提交」。原批准记录仍可查看。原排期不会执行时，先核对最新版审批。已经开始提交时，逐一核对收件人结果，切勿整批重发。

### Follow approval requests across accounts

Select the intended workspace and choose **Approval requests**. The two counters show pending records for broadcasts and sequences. Switch between pending requests and history for each type. Each page lists up to 20 submissions, newest first. Open a request number or a sequence revision to check the submitted version. The list includes no message preview or audience. A pending record may have changed or passed its validity period. The detail screen and decision handler check whether a decision is still possible.

When the workspace requires a different reviewer, open **Broadcast guide and help** before submitting. Ask another member with approval rights in the same workspace to review your broadcast. In the pending list, focus the request link. Your own submission names the next step beside its status. You can still follow the request. Check sequence revisions separately.

Run `bin/rails test test/workspace_guide_test.rb test/workspace_reviews_test.rb`. Compare `bundle exec bin/test-browser-s0 --held-broadcasts-independent` with `--held-broadcasts` on isolated test data. Check the policy in both guide languages and the description associated with the pending link at 360 px. Switch to history and verify the earlier schedule warnings. The requests and delivery records must stay unchanged.

If the administrator sees the unassigned warning, have the operator verify the intended reviewer and their membership in that workspace. A registration code alone gives no workspace access. [Invite the member](#invite-a-workspace-member) if needed. Use the [existing operator procedure](#submit-a-core-broadcast-for-human-review) for the separately authorized approval capability. Use **Review history** to follow a decision. The author can open an approved broadcast, recheck eligibility and schedule it only after the sender, UTC time and actual delivery have been authorized.

With compiled assets, run `bundle exec bin/test-browser-s0 --first-broadcast` in the isolated test environment. This starts with an unclaimed database, a disposable invitation and a loopback browser. The author uses the UI to initialize the instance, save a synthetic sender, compose a draft, record synthetic consent and submit it. A second browser registers without workspace access. The administrator creates a workspace code and the second user joins as a viewer. A test-only process supplies the sender profile. The operator then grants approval rights through the UI. A real queue worker processes the scheduled broadcast. WebMock intercepts SES and blocks external HTTP. The fixture replays a synthetic receipt through the local receipt handler and a third browser uses the captured unsubscribe path. This does not exercise signed inbound notifications or an external mailbox.

Run `bin/rails test test/workspace_reviews_test.rb test/workspace_guide_test.rb test/broadcast_approval_access_test.rb test/broadcast_approval_test.rb test/sequence_test.rb` and repeat the browser runner with `--sequence`, `--sequence-zh`, `--workspace-guide` and `--approval`. Use `RELAYMILL_SCREENSHOT_DIR` with separate private directories to retain synthetic screenshots.

### Change the workspace language

On the workspace home page, choose **简体中文** or **English** beside **Sign out**. This saves the language for your account across workspaces, even before you join one. Check the workspace name, your role and your separate review permission before opening a task. To visit another workspace, use **Switch workspace** below the task links. Changing the language inside the broadcast guide affects only that visit. When it differs from your account language, a note below the title tells you which language to expect on access checks and delivery reports. Some destinations still use English.

在工作区首页选择「退出登录」旁的「English」或「简体中文」，即可保存个人语言偏好。尚未加入工作区时也可设置。进入工作区后，请先核对名称、角色和审批权限。要进入其他工作区，请在任务列表下方选择「切换工作区」。在「广播操作与帮助」内切换语言只影响本次阅读。如果所选语言与账号语言不同，标题下方会提示核对权限和查看投递报告时使用的语言。部分页面仍使用英文。

Run `bin/rails test test/workspace_guide_test.rb test/identity_test.rb` against isolated test storage. After building the assets, run `bundle exec bin/test-browser-s0 --workspace-guide`, then repeat with `--first-broadcast` and `--contacts-zh`. The invited reviewer chooses Chinese by keyboard before accepting the workspace code. The author stays in English. The operator grants approval rights through the member list. The delivery request is intercepted locally.

### Review the workspace broadcast guide

After sign-in, choose the intended workspace and open **Broadcast guide and help** from home, a draft or an approval request. The guide follows the account language. Use **简体中文** or **English** for a temporary switch. Only administrators see the channel shortcut. Check the approval capability separately from the workspace role. With no current workspace, select an existing workspace or check membership before creating another.

For a private trial, keep dispatch paused on both web and worker processes. Use synthetic contacts, leave the UTC schedule blank and avoid test sends. A pause still allows a schedule to be saved. Review the waiting approvals under the dispatch notice, ten per page, newest request first. Open the request number to check its actual audience, UTC schedule and delivery settings. Have the designated reviewer revoke unwanted approvals before resuming. Refresh the list after any change. The waiting list covers only approved, scheduled broadcasts in the selected workspace.

While dispatch is paused, also check **Broadcasts that need a delivery check**. This separate list appears when marketing email is awaiting submission or confirmation. Select a count beside the request number to open its filtered delivery report. Look under **Sequence email that needs a delivery check** for individual steps, including stopped enrollments. [Open a step and compare attempts](docs/human/UPGRADE_DRILL.md#review-sequence-email-in-the-paused-workspace). Check earlier pages, other workspaces, upcoming steps, jobs and worker settings separately. [Reconcile started email on a restored copy](docs/human/UPGRADE_DRILL.md#find-started-broadcasts-in-the-paused-workspace) before resuming.

Open **Did the email go out?** with Enter. Match the request number and the sending scope on the approval. On an English account the quoted label stays **Local preparation only** even when the guide is in Chinese. On a Chinese account it stays **仅在本地准备**. The explanation follows the guide language. For an unknown result, keep dispatch paused and check receipts against the original attempt number. Never resend an unknown attempt. Provider acceptance alone cannot confirm delivery. A delivery receipt confirms that the recipient’s mail server received the message. Inbox placement and readership remain unknown.

Open **How do I ask for help?** and copy only the local note to your agreed private channel. Add UTC time, short reproduction steps and expected and observed behavior. Keep identifiers, recipient data, credentials, logs and screenshots out. The page sends no support request.

Run `bin/rails test test/workspace_guide_test.rb test/broadcast_approval_access_test.rb test/identity_test.rb test/broadcast_approval_test.rb`. With compiled assets run `bundle exec bin/test-browser-s0 --workspace-guide`, repeat with `--held-broadcasts`, `--held-steps`, `--held-steps-zh` and `--approval`, then run without flags to check workspace and admin navigation.

### Choose a language before sign-in

Choose **简体中文** or **English** at the top of the page before entering anything. Switching languages opens an empty form. The first operator and invited users start with the selected language. Invitations still require separate membership and approval assignment. On an existing account, signing in or requesting a reset uses the selected form language without changing your saved preference. Reset mail uses the language stored on the account.

填写表单前，先在页面顶部选择「简体中文」或「English」。切换后会打开空白表单。首次初始化和邀请注册会将所选语言保存到新账号。注册后仍需单独分配工作区和审批权。已有账号登录或重置密码时，页面语言不影响已保存的偏好。重置邮件按账号语言发送。

Run `bin/rails test test/identity_test.rb test/password_recovery_test.rb` with isolated storage. Use `bundle exec bin/test-browser-s0 --first-broadcast` for Chinese bootstrap, invitation and separate reviewer assignment. Run the two [local reset checks](#recover-an-account-password) for the existing account path.

### Recover an account password

Recovery is off by default. Keep it off until the instance owner has verified the account addresses, approved the dedicated sender and authorized delivery. An enabled deployment uses the separate `password_recovery` section of encrypted Rails credentials. It requires `enabled` set to true, `from_address`, `host`, `ipv4`, `port` (465 or 587), `username` and `password` with the same connection checks as [workspace SMTP](docs/human/SMTP_QUALIFICATION.md). Keep credentials outside the source tree. Workspace senders and marketing settings cannot enable recovery. Run the default queue worker. During recovery drills set `RELAYMILL_PAUSE_DISPATCH=1` in both Web and Worker. Requests, password changes through this form and mail submission stop while paused.

在登录页选择「忘记密码？」。输入账号邮箱，保留原页面，从邮件复制完整重置码，并输入两次新密码。重置码在 15 分钟内有效。重置成功后，所有设备都要重新登录。若看不到入口，请联系实例运营者确认是否已启用密码恢复、投递是否暂停。

From **Sign in**, choose **Forgot your password?**. Enter the account email. Paste the entire code from the message into the form and enter the new password twice. The code lasts 15 minutes. Request a new one if it expires. A successful reset ends this account's browser sessions, then requires a fresh sign-in. It leaves workspace roles, registration, operator status and independent API access unchanged. The form uses the same response for known and unknown email addresses. A delayed, stale or paused job can finish without sending. An uncertain submission is not automatically retried.

Use disposable test storage and run `bin/rails test test/password_recovery_test.rb test/identity_test.rb test/smtp_channel_test.rb`. With the host assets and Chromium installed, run `bundle exec bin/test-browser-s0 --password-recovery` and repeat with `--password-recovery-zh`. The browser drill uses an independent temporary database directory, an instance operator, a live Solid Queue worker and a TLS SMTP fixture bound to loopback. It passes the synthetic code in memory to a second browser context, checks that the original desktop must sign in again and confirms the operator still has access. No provider or public inbox is involved.

### Initialize an instance

Before restoring a snapshot, read the [dispatch pause and reconciliation procedure](docs/human/UPGRADE_DRILL.md#pause-scheduled-broadcasts-during-recovery). Set `RELAYMILL_PAUSE_DISPATCH=1` before any recovery process starts.

For the loopback Docker build, follow the [local preview guide](docs/human/LOCAL_PREVIEW.md). For a trial without compiling on the target, [package a Core preview](docs/human/LOCAL_PREVIEW.md#transfer-a-private-core-preview) on a matching Linux builder. The following steps apply to the standalone Rails checkout.

Prepare the databases with `bin/rails db:prepare`. On a private local terminal, run `bin/rails relaymill:bootstrap` and submit the displayed credential at `/bootstrap/new` within 15 minutes. Reissuing it invalidates the previous credential. Successful setup creates the operator, first workspace and administrator membership together and closes the bootstrap path.

Ordinary accounts use `/registration/new` and `/session/new`. Configure `INVITE_CODES` as comma-separated operator-issued invitations, or explicitly enable open registration with `REGISTRATION_OPEN=true`. A new account created this way can create a workspace. To join an existing team use a [workspace code](#invite-a-workspace-member). Workspace selection and admin access recheck current membership.

### Review email sequences

Follow the [sequence review and dispatch drill](docs/human/SEQUENCES.md) after migrating the primary. New approvals can send scheduled emails through a configured marketing sender. Approvals from the enrollment-only preview cannot authorize dispatch. Keep all production senders disconnected during a synthetic rehearsal.

### Create contacts

Run the primary database migrations and provision Rails Active Record encryption, including its deterministic key for contact email. Preserve the instance secret key base with the field encryption material across restarts and restores. The workspace-and-channel address index uses an HMAC derived from that secret, so changing the key requires reindexing existing addresses.

Open **Contacts** in the active workspace. Administrators and editors can create contacts with a channel address or ID. Viewers can open the list and detail pages. Email addresses are normalized to lowercase. Phone identities use international E.164 format. A new identity starts without a marketing subscription.

From the contact detail page, use **Add channel identity** to attach another address. The first email identity sets the contact email and domain. Subsequent addresses remain separate identities on that contact.

With Chromium and the host assets installed, run `bundle exec bin/test-browser-s0 --contacts` to create a synthetic contact, bind email and Slack, and reopen the saved record from the list.

### Find a contact by address

Open **Contacts**, select a channel and enter the full address or account ID. Lookups cover the current workspace, including older contacts and secondary addresses. Email is lowercased. Other IDs retain their case. The highlighted row identifies the address version that matched. If the address changes before you open the link, repeat the lookup. A match says nothing about marketing permission or purchase history.

Run `bin/rails test test/contacts_flow_test.rb test/log_privacy_test.rb` in isolated storage. Check the secondary address outside the first 50 rows, changed addresses, read-only access, a revoked membership and another workspace. Run `bundle exec bin/test-browser-s0 --contacts` and `bundle exec bin/test-browser-s0 --contacts-zh` with compiled assets. Submit a wrong-case account ID and verify the channel stays selected, the field is empty and focus returns to it. Submit the exact ID and verify only the correct row is highlighted. The form sends a POST body. Neither the search nor its redirect puts the address in the URL.

### Look up an order separately

An installed order adapter may provide `order_lookup_path(workspace_id)`. Only an administrator sees **Find order by ID** on the contact directory and profile. The link opens an empty search. It passes no address, contact ID, order number or referring page. Use an independently verified provider ID. A matching email address cannot establish an order link. The mounted controller checks the workspace and role again.

Run `bin/rails test test/order_sequence_test.rb test/contacts_flow_test.rb` and both [contact browser checks](#find-a-contact-by-address). Expect no link with a standalone host, an older adapter that only offers settings, a viewer or an editor. With a compatible adapter, verify a local path without query or fragment in both languages. In a paired trial, navigate from order search to a contact and back. Verify a blank form, no results and an empty browser referrer.

### Edit a contact profile

Open **Contacts**, choose a contact in the active workspace and select **Edit contact**. An administrator or editor can change the display name, the contact's language and tags. The interface follows the signed-in user's language. Enter one tag per line. The form removes surrounding spaces and duplicate lines, preserves commas and case, and accepts an empty field to remove all tags. To discard changes, choose **Cancel**.

Before saving, check whether a segment uses those fields or a pending broadcast uses the name or language. Leaving a segment stops the contact's remaining steps for that enrollment. Restoring the tag does not restart the sequence. A change to a referenced message input may require a new approval. Channel identities, topic consent, opt-outs and custom attributes have separate workflows. If another edit or connector update intervenes, review the current profile and reapply the intended changes.

Use isolated test storage and run `bin/rails test test/contacts_flow_test.rb test/sequence_test.rb test/segment_test.rb test/marketing_permissions_test.rb test/contact_export_test.rb test/broadcast_approval_test.rb test/topic_unsubscribe_test.rb test/log_privacy_test.rb`. Check the stale write with identical timestamps, validation retry, cross-workspace and viewer denials, topic withdrawal, segment count and stopped enrollment. With compiled assets, run `bundle exec bin/test-browser-s0 --contacts` and `bundle exec bin/test-browser-s0 --contacts-zh`. Use keyboard controls to save and cancel. Check the same three channel addresses, zero new permission records, no delivery attempts and no horizontal overflow at the tested widths.

### Import a contact CSV

In the active workspace, open **Administration → Contacts**, expand the list tools and choose the CSV import. Upload a header row with `email` and optionally `name` and `locale` (`en` or `zh-CN`). Choose review, inspect the column mapping and selected rows, then confirm. An address already registered in the workspace cannot create another identity. Exclude the row and refresh the review, or correct the file. Use a distinct address for each new contact. Imports create unsubscribed email identities. Topic consent is recorded separately.

For more than 100 selected rows, run a Solid Queue worker listening on `rails_ai_admin`. Refresh the draft for created, waiting, failed and skipped counts. If a queued continuation is lost, run `bin/rails rails_ai_admin:imports:scan` with the worker running. Each chunk rechecks the admitting membership and resumes from queued rows. The interrupted-run request test is `bin/rails test test/admin_contact_import_test.rb`. A complete browser run with a local worker is `bundle exec bin/test-browser-s0 --contact-import`. [Review screen](docs/human/screenshots/admin/contact-import-review.png) · [Completed import](docs/human/screenshots/admin/contact-import-result.png)

### Export a redacted contact CSV

From **Contacts** or **Administration → Contacts** in the active workspace, choose **Export a redacted contact CSV**. Check the workspace and total, then choose **Prepare CSV**. The report covers all contacts through the final contact ID at request time. Page filters do not carry over. A later insert is excluded. Only the requesting workspace administrator with the original membership version can view, resume or download it.

Use the `rails_ai_admin` queue worker. Return to the report list to check progress. If preparation stops, choose **Resume preparation** to continue after the last 500-row checkpoint. Download one UTF-8 CSV or individual numbered batches. Each batch includes the same header. Keep the header only once when joining the files. If the source changed, discard earlier batches and start again.

Each row has a report-local ordinal, language, creation month in UTC, counts for seven channel types and a count of identities marked subscribed. There are no names, raw IDs, addresses, tags, custom attributes, event details or free-text fields. It is a business report and cannot be used as a recipient list, evidence of permission, a personal record disclosure or an instance backup. General resource CSV exports stay disabled. Keep downloaded files private.

The worker records batch boundaries and checksums. The server recalculates the requested rows before serving a file and rejects a mismatch. Changes outside those fields do not invalidate the report. The file exists only during the response. Requests expire after 24 hours. Keep the recurring scheduler running for hourly metadata cleanup. The administration audit retains the requester, workspace, event, columns and correlation reference. A download event records server preparation and cannot confirm that the browser saved the file.

Run the following checks with isolated test storage and the browser assets installed.

```sh
bin/rails test test/contact_export_test.rb test/admin_resources_test.rb test/admin_contact_import_test.rb test/contacts_flow_test.rb
bundle exec bin/test-browser-s0 --contact-import
bundle exec bin/test-browser-s0 --contact-export-zh
bundle exec ruby test/s0/contact_export_volume.rb
```

The browser checks exercise a 125-row reviewed import and a 502-row mobile-width report. The standalone volume script creates temporary SQLite stores, pauses after 5,000 contacts and verifies all 50,005 rows. It runs the job in process and writes to a local file. Use separate evidence for network speed and host capacity.

### Use model credentials

A workspace administrator can open **Model settings** from their active workspace, configure either preset and check saved model metadata.

The page uses the administrator’s account language. The first saved provider becomes the workspace default. To change it, save another provider and choose **Use … by default** or **将 … 设为默认**. Leave the replacement key blank to keep the saved key. Saving and switching defaults are local actions. **Check saved … model** queries the provider with the saved ID and key. Run that check only with authorized provider access. The result names the ID that was checked. In the browser, edits made since the last save stay in the form.

With isolated test storage and compiled assets, run `bin/rails test test/model_settings_flow_test.rb test/model_connection_check_test.rb`, then `bundle exec bin/test-browser-s0 --model-settings` and `bundle exec bin/test-browser-s0 --model-settings-zh`. The browser fixtures exercise keyboard saves and default selection at 360 CSS pixels, then check overflow and button sizes at 360, 390 and 1280 CSS pixels. Expect one intercepted metadata request per provider. A successful response and a rate limit must appear next to the appropriate provider, with no prior diagnostic left on screen. Reload to verify the unsaved ID did not persist and key fields are empty.

Provision the instance's `active_record_encryption.primary_key` and `active_record_encryption.key_derivation_salt` in Rails encrypted credentials before configuring models. Keep the encryption material with the instance's protected backup credentials and reuse it across restarts. The test environment generates disposable encryption material in each process.

### Check model destinations

The two workspace presets use direct HTTPS on port 443. Only provider-specific model metadata and completion paths are supported. A model ID cannot specify a URL. The transport checks every address returned by the system resolver for that call, connects to the first approved address and keeps the provider name for certificate verification. It does not use an HTTP proxy, retry another address or follow a redirect. Plan for direct egress before enabling a preset. Resolver and connection timeouts are five seconds each. Request timeouts are five seconds for metadata and 25 seconds for completions.

Review address exclusions against the IANA [IPv4](https://www.iana.org/assignments/iana-ipv4-special-registry/) and [IPv6](https://www.iana.org/assignments/iana-ipv6-special-registry/) special-purpose registries and [IPv6 address space](https://www.iana.org/assignments/ipv6-address-space/). The model transport confines IPv6 to a subset of global unicast space. SMTP continues to use the operator's explicit IPv4 pin. Address classification cannot establish actual reachability.

Run `bin/rails test test/model_transport_test.rb test/model_connection_check_test.rb test/model_settings_flow_test.rb test/llm_setting_test.rb test/draft_proposals_test.rb test/post_send_review_test.rb test/segment_suggestion_test.rb test/smtp_channel_test.rb` with isolated test storage. Check the selected socket address and TLS options, single resolution per request, zero HTTP on mixed or invalid answers, no credential forwarding and an unchanged preset after a rejected update. Use `bundle exec bin/test-browser-s0` separately with `--assistant`, `--segment-ai`, `--segment-ai-zh`, `--post-send-review` and `--post-send-review-zh`. Model DNS and provider responses are simulated. These checks do not demonstrate live DNS, TLS or account access.

### Verify the saved sender

SES account status and the SES and SMTP test buttons use the channel revision from the displayed form. Save changes first and confirm the saved sender. A missing or changed revision returns HTTP 409 and reloads the current settings without a provider request. Review those settings before deciding whether to proceed. If the settings changed after submission, the page keeps the original outcome and identifies it as belonging to the earlier settings. An unknown outcome can mean that the provider accepted the message. Reconcile before sending another test.

In isolated test storage run `bin/rails test test/ses_channel_test.rb test/smtp_channel_test.rb test/ses_preflight_test.rb test/ses_setup_test_email_test.rb test/marketing_delivery_test.rb`. With Chromium and the host assets installed run `bundle exec bin/test-browser-s0 --ses-channel` and `bundle exec bin/test-browser-s0 --ses-channel-zh`. Check two sessions with different saved addresses, two tabs across a key rotation, and a settings change before the result is displayed. Each browser run expects one stale rejection, two intercepted account reads including preflight, one identity read and one simulated timeout. The SMTP test uses a loopback server. None of these checks confirm access to a real provider.

### Configure a workspace email channel

Open **Email channel** in a workspace you administer. Save the SES region, sender address and access key pair with instance field encryption provisioned. Both blank keys preserve an existing pair. **Check SES account status** reads the regional account flags using `ses:GetAccount`. The diagnostic distinguishes disabled sending, sandbox access, production access and an unavailable result. **Send test email to me** submits one fixed message to the signed-in account. An unknown outcome needs provider-side reconciliation before another submission. Use [the saved sender checks](#verify-the-saved-sender) after changing the sender, the credentials or the active SMTP profile.

For a second sender, follow [SMTP qualification](docs/human/SMTP_QUALIFICATION.md). The workspace administrator can activate the operator's preset and select the sender marked **SMTP** in a draft. This adapter records acceptance without provider feedback. Keep the connection disabled until authorized.

### Run the host checks

Use the Ruby version in `.ruby-version` and Node 22.12 or newer. From the Core repository root:

```sh
bundle install
npm ci --include=dev
npx playwright install chromium
bin/rails zeitwerk:check
bin/vite build
RAILS_ENV=production SECRET_KEY_BASE_DUMMY=1 bin/rails assets:precompile
bin/rails test
bin/test-storage-s0
bin/test-upgrade
bundle exec bin/test-browser-s0
```

For changes to recurring dispatch, [reopen the queue across a restart and a fallback](docs/human/UPGRADE_DRILL.md#carry-scan-jobs-across-a-stopped-upgrade) with `bin/test-dispatch-upgrade`. For packaged changes, [repeat with both verified Core image IDs](docs/human/UPGRADE_DRILL.md#repeat-the-dispatch-drill-with-two-core-images). Then [check due work and withdrawals after the hold](docs/human/UPGRADE_DRILL.md#check-withdrawals-and-expired-steps-after-a-backlog).

If you set `RELAYMILL_TEST_SMTP_DKIM=1`, install the [separate offline verifier dependencies](docs/human/SMTP_QUALIFICATION.md#check-synthetic-dkim-on-loopback-smtp) in this checkout before running the Rails suite.

On a relocated Ruby installation, verify the loaded JSON implementation before running approval tests. A standard library directory placed first in `RUBYLIB` can load JSON 2.18.3 even when Bundler selected 3.2.0. Correct the runtime load path if this check fails. Build Vite assets before running the browser-facing Rails tests. The test host does not build a missing manifest automatically.

```sh
bundle exec ruby -rjson -e 'abort unless JSON::VERSION == Gem.loaded_specs.fetch("json").version.to_s && JSON.generate({y: 2, x: 1}, rfc8785: true) == %q({"x":1,"y":2})'
```

The storage check creates disposable SQLite files and runs the Solid Queue worker. The [upgrade drill](docs/human/UPGRADE_DRILL.md) runs against committed HEAD and requires the historical Core revision in Git. The browser check starts Puma on a loopback port, signs in a temporary test operator and exercises the precompiled assets on desktop and touch viewports. The commands clean up their own resources. The browser fixture claims its operator using the same service as the web form.

Use `bin/test-storage-s0 --concurrent` for the 50-worker storage check. The test worker starts 50 threads and uses a 56-connection pool limit per store in its own test process. It waits for all 50 jobs to read their rows. One writer then holds a transaction while other writers compete and the foreground reads 50 uncached segment counts. The foreground must see all 50 deliveries in their original state. The worker must finish all jobs with no open transaction at the synthetic sender, failed job or unhandled worker error. Run this separately from other heavy checks. Production concurrency and actual provider capacity require their own measurements.

To exercise Apple's mobile browser on macOS, use a booted iOS Simulator with Safari WebDriver enabled. With the same precompiled assets, set `RELAYMILL_SIMULATOR_UDID` to that simulator's identifier and run `bundle exec bin/test-browser-s0 --ios-safari`.

### Run the MCP check

Run `bundle exec bin/test-mcp-host --grants` after building the test assets to [compare discovery with the actual permissions](docs/human/ASSISTED_DRAFTS.md#compare-discovery-with-effective-permissions) for personal tokens and native apps.

Check [native client registration](docs/human/ASSISTED_DRAFTS.md#check-native-client-registration-in-the-application), [member consent](docs/human/ASSISTED_DRAFTS.md#review-a-native-app-request) and [the SDK against the actual tools](docs/human/ASSISTED_DRAFTS.md#check-native-oauth-with-the-host-tools) in a disposable test store. See [assisted drafts](docs/human/ASSISTED_DRAFTS.md) for the application endpoint. The host test is `bundle exec bin/test-browser-s0 --assistant`.

Use [the optional TypeScript client](docs/human/ASSISTED_DRAFTS.md#reconnect-the-typescript-sdk-with-the-original-grant) to check dynamic registration and a second connection with the original grant and draft request.

[Exercise the TypeScript client through the local HTTPS proxy](docs/human/ASSISTED_DRAFTS.md#use-the-typescript-sdk-through-the-packaged-proxy). Test each grant alone and both assignments around an independent review. [Decline scheduling and reconnect through the same proxy](docs/human/ASSISTED_DRAFTS.md#decline-scheduling-and-reconnect-through-the-packaged-proxy) with each SDK. Require a fresh request and only the newly selected operation.

[Switch the author and scheduler SDKs](docs/human/ASSISTED_DRAFTS.md#switch-the-author-and-scheduler-between-sdks) to verify a changed segment, human approval, one future schedule and both withdrawals in Chromium.

Use the [direct TypeScript SDK callback](docs/human/ASSISTED_DRAFTS.md#follow-the-typescript-sdk-redirect-through-chromium) to check each optional operation through Chromium and the original grant after a role change.

The S0 MCP qualification runs in a test-only Rails host with a temporary SQLite database. From the repository root, install the locked dependencies and run the checks:

```sh
BUNDLE_GEMFILE=spike/s0/Gemfile bundle install
bin/test-mcp-s0
```

The runner starts Puma on an OS-assigned loopback port and stops it after the official Ruby SDK client finishes. It generates credentials and synthetic data locally.

See the [progress ledger](docs/human/05_PROGRESS_LEDGER.md) for changes since adoption.

### Topic unsubscribe links

Apply the primary database migration. A trusted caller can issue an opaque token for a saved channel identity and a stable, lowercase topic key using `TopicUnsubscribe.issue(identity, topic: "product-updates")`. Put the token in the query parameter of the HTTPS `/unsubscribe` URL. GET shows the topic and channel. The recipient form and a form-encoded POST with `List-Unsubscribe=One-Click` both record the same opt-out without login or cookies. Suppression stays with the workspace, channel, address digest and topic if the contact is recreated.

Retain the instance secret key base when restoring the database. It protects both tokens and address indexing. A one-click POST applies only to the topic in the signed token. A reader who already used one-click can reopen the original link, check the exact topic key, expand **Stop all marketing email from this workspace** and confirm separately. Opening the page, switching between English and Simplified Chinese and expanding the explanation leave preferences unchanged. After confirmation the link shows all topics stopped. The first withdrawal time on that delivery remains unchanged.

The link opens in the reader's preferred supported language. The page honors an explicit English or Simplified Chinese choice first, then considers the browser’s language weights. Equal weights keep the request order. English is the default. The form keeps the explicit choice through confirmation without storing a cookie.

WORK-20261224-08 · Cloud Linux amd64. Both new tests reproduced an English page for a preferred Simplified Chinese entry before the fix. The two tests passed with 79 assertions. The four suites below passed 172 tests with 3,174 assertions. Chromium opened the page with a higher-ranked unsupported language and weighted Chinese and English entries. Switching to English left the form ready for a separate confirmation. The `--first-broadcast` browser run also attributed an opt-out via a simulated provider message. The two offline receiver checks were enabled for the full run of 624 tests with 13,636 assertions and no skips. No external sends.

With isolated test storage run `bin/rails test test/topic_unsubscribe_test.rb test/sequence_dispatch_test.rb test/marketing_delivery_test.rb test/marketing_permissions_test.rb` for link scope, late receipts, delivery attribution and independent consent. With the host assets compiled run `bundle exec bin/test-browser-s0 --unsubscribe` to verify the anonymous form, keyboard confirmation, cookie-free revisit and both withdrawals on the contact's email identity. Set `RELAYMILL_SCREENSHOT_DIR` to a local directory to capture [these synthetic views](docs/human/screenshots/topic-unsubscribe/).

New links also bind the original contact. An opt-out applies to that contact's current and future addresses on the same channel and topic. The migration associates existing address records with a contact where the address still matches. Previously issued address-only links remain usable and retain their address scope.

### Record marketing consent

Open a contact and choose **Topic permissions** for the relevant identity. Administrators and editors can record a topic key, consent source and the actual UTC consent time. Viewers can inspect the evidence. Permission is specific to the address version and topic. An opt-out takes precedence, and changing an address invalidates its earlier permissions even if the original spelling is later restored.

Check **Current status** for each topic. Only topics with current permission offer an eligible broadcast. If the contact already has an address selected or dispatch has started, the page omits that broadcast. Review the address again after any change. The web form requires its displayed address version. A stale version returns 422 and a missing version returns 400. Refresh pages opened before this change.

Open **Open and click tracking** for an email topic to review its separate consent. A retained record can be expired or blocked by the topic status. Consent alone does not guarantee measurement. Revocation removes the related interaction records and leaves the subscription unchanged. A withdrawn topic remains withdrawn.

Use isolated storage and run `bin/rails test test/marketing_permissions_test.rb test/contacts_flow_test.rb test/engagement_test.rb test/broadcast_recipient_test.rb test/topic_unsubscribe_test.rb test/broadcast_approval_test.rb test/broadcast_approval_access_test.rb`. With compiled assets run `bundle exec bin/test-browser-s0 --permissions-zh`. At 360 px record both permissions in Chinese, withdraw anonymously in a separate browser context, then reload and revoke tracking. Verify no new selection or delivery, no revived subscription and no draft button for the withdrawn topic. Run `--broadcast-draft`, `--first-broadcast`, `--retry-delivery` and `--contact-import` individually for the related English workflows.

### Review the audience of an email broadcast draft

Open **Broadcast drafts** in the active workspace and create an email draft with its topic key. Choose a contact, open **Topic permissions** beside the intended email address, and add it to a draft on that topic. The draft stores the selected contact, identity and address version. Refresh the draft to inspect current permission. Changes, deletion or an opt-out block the saved selection, even when the contact has another email address.

This flow covers draft audience preparation. For human approval and eligibility checks, see the review workflow below. Run `bin/rails test test/broadcast_recipient_test.rb` for recipient selection and authorization. With compiled assets, run `bundle exec bin/test-browser-s0 --broadcast-draft` for the browser workflow. Set `RELAYMILL_SCREENSHOT_DIR` to save [screenshots of consent, selection and the subsequent opt-out](docs/human/screenshots/broadcast-draft/).

### Check a segment after import

Select a saved segment in **Audience**, then save the draft details. **Matches** counts the whole segment. **Eligible for topic** counts contacts with one usable destination under the current selection rules. **Needs review** counts the remaining contacts once each. Review up to ten examples and follow their contact links. An address block takes precedence over an opt-out, then missing permission, when several automatic choices all fail. Explicit choices never fall back to another identity.

Save any edits before selecting **Refresh saved audience**. An empty segment or an unresolved contact blocks approval submission. Recheck the source of consent before recording it. An import creates no marketing permissions. A draft count does not approve delivery or alter a previous request. Each submission resolves the whole audience again, including changes since preview.

Run `bin/rails test test/broadcast_approval_test.rb test/admin_contact_import_test.rb` in isolated test storage. The 501-member fixture compares every ID across two batches, then withdraws the last address. The worker fixture checks 0, 25 and 125 matches as an interrupted import resumes. With assets precompiled, run `bin/test-browser-s0 --contact-import` for the independent operator flow through review, the Solid Queue receipt, the blocked draft, ten matching samples and the first permission page. No external mail is needed.

### Build a dynamic contact segment

For optional English or Chinese instructions, follow [Review a segment suggestion](docs/human/ASSISTED_DRAFTS.md#review-a-segment-suggestion). Check the destination, review the proposed groups and count, then apply or discard. Saving is separate.

Open **Segments** in the active workspace. Combine conditions with **All (AND)** or **Any (OR)**. The live preview counts the full match set and lists the first ten contacts in ID order. Administrators and editors can save a named predicate. Opening a saved segment evaluates it against current contact data. Viewers can preview and read.

Custom keys start with a lowercase letter and contain up to 64 lowercase letters, digits or underscores. For list comparisons, enter a JSON array. Custom values can be text, numbers or booleans. Quote a numeric-looking text value. Use an explicit time zone for a creation timestamp. An active channel matches a subscribed identity in the current workspace. Marketing permission still depends on the destination and topic.

Operators see the builder, saved rules, samples and validation messages in their account language. Administrators can open the native CSV review in a new tab. The builder keeps unsaved rules and requests another preview when the tab becomes visible again. Select **Refresh matches** to check progress manually. A saved page refreshes by reopening the saved rules. Zero matches can be saved for later but cannot be submitted for broadcast approval.

Run `bin/rails test test/segment_test.rb` and `bin/test-browser-s0 --segments`, then repeat with `--segments-zh` and `--contact-import` using compiled assets. Check the language, zero state, presence controls, nested matches, 360 px layout and unsaved rules after import. Set `RELAYMILL_SCREENSHOT_DIR` to capture the builder and saved result. [Earlier synthetic screenshots](docs/human/screenshots/segments/).

[Dependency findings and upstream reproduction steps](docs/human/DEPENDENCY_FINDINGS.md) include the scanner and SQLite binding behavior encountered during segment qualification.

Segment counts and samples reflect the same read. A draft checks current eligibility separately. Refresh after a contact edit or withdrawal. Submitting a broadcast checks permission again, even if the earlier preview showed every address as eligible.

Run `bin/rails test test/marketing_delivery_test.rb -i /segment_preview/` in isolated storage. Change a contact's language between the count and sample queries. In another test, commit an opt-out after reading the email addresses. The first read stays consistent and the next read reflects the change. Verify that the old preview cannot create a request or delivery.

WORK-20261224-06 · Cloud Linux amd64, SQLite WAL. Both writes originally timed out. The two regressions passed with 14 assertions. The segment, suggestion, approval, access, marketing and post-send suites passed 190 tests with 3,316 assertions. Chromium passed `--segments`, `--segments-zh` and `--approval`. With both offline receiver checks enabled, the Rails suite passed 622 tests with 13,557 assertions and no skips. Synthetic data only.

### Review broadcasts in both languages

Choose 简体中文 or English in the workspace and open **邮件广播** or **Email broadcasts**. The draft, saved recipient checks, approval request, summary and recipient report use the member’s language. Keep the topic key, submitted text, Liquid fields and sender unchanged when comparing views. A reviewer with a viewer membership can approve the same version without being able to schedule it. A saved change to that version still requires fresh approval.

Use isolated test storage and run `bin/rails test test/broadcast_approval_access_test.rb test/admin_contact_import_test.rb test/marketing_delivery_test.rb`. With compiled assets run `bundle exec bin/test-browser-s0 --first-broadcast` and repeat with `--broadcast-draft`, `--approval`, `--marketing` and `--retry-delivery`. Use synthetic records only. The first flow pairs an English author with a Chinese reviewer, intercepts SES and records one opt-out. In the delivered filter, verify that the recorded receipt and later events remain visible. On both report screens, check that offline, 503 and incomplete responses retain the previous values and read time. A successful keyboard retry keeps focus and the selected filter. SMTP acceptance alone provides no delivery or inbox confirmation.

### Submit a Core broadcast for human review

Apply the primary migrations. In a draft, save the subject, Markdown body, workspace SES sender, optional UTC schedule and optional saved segment. With no segment, submission uses the explicitly selected contacts. Within a segment an explicit selection wins, otherwise a single eligible email or the eligible primary email is required. Submission fails on an empty or unresolved audience. A submitted request preserves the sorted contact/identity/version tuples, exact message, sender and SHA-256 fingerprints using RFC 8785 JSON.

A workspace administrator or editor can submit. The operator can [grant a named member approval rights](#manage-approval-rights) after confirming their identity. Existing memberships start without this capability. Approve or reject the individual request from its review page. The decision rechecks current membership. Core allows the submitter to decide if explicitly granted review authority. Two-person policy belongs to the commercial workflow.

Changing submitted details supersedes the old request. Resubmission evaluates the segment again. Matching requests reuse the existing pending or approved record. Recipient withdrawal reduces eligibility within the frozen audience. A request with an approved UTC time can proceed to scheduling.

On a pending request, an approver can read the subject and rendered plain text for the first frozen identity under **Sending scope**. The sample uses the submitted renderer before any marketing footer is added. Check the sender, footer settings and schedule under **Delivery settings**. Expand **Submitted source** to inspect the original variables. If the first identity is no longer eligible, the page shows the source without substituting another recipient. A changed submission displays a warning and hides approval controls. Decisions revalidate the request independently. Other members and completed requests show the source only.

Open an approved request and select **Check frozen recipients** to see the current eligibility of each original address version. A subsequent topic opt-out blocks that identity. A reviewer can **Revoke approval**. Revocation preserves the original decision and records the revoking user and time. The revoked request no longer permits an eligibility check.

Run `bin/rails test test/broadcast_approval_test.rb test/broadcast_approval_access_test.rb` and, with compiled assets, `bundle exec bin/test-browser-s0 --approval`. The browser submits a synthetic two-contact segment, approves it, withdraws one contact's permission, checks both original identities and revokes the approval. Repeat with `--marketing` for the intercepted SES flow. Both runs check login, editor and approval widths, the greeting in the initial 360 × 640 viewport and keyboard operation. Set `RELAYMILL_SCREENSHOT_DIR` to a private directory to inspect the current sample. [Earlier review screens](docs/human/screenshots/broadcast-approval/) predate the rendered sample.

### Edit a scheduled broadcast and check partial results

Open a scheduled broadcast as an editor. Check the approval linked from the warning before choosing **Save changes and cancel schedule**. Saving the same values keeps the approval and the exact scheduled time, including any fraction of a second hidden by the browser. An invalid edit must leave both in place. If the schedule changed in another tab, review the current approval before trying again.

Change the subject and save. Expect a cancellation message, a link to the inactive approval and the option to request approval again. The old schedule cannot run. Check the saved subject after refreshing.

If a broadcast started, check individual results. **Partially submitted** means some messages were submitted and some recipients were skipped. A submission does not confirm arrival. A revoked or superseded approval prevents new attempts. Review unconfirmed results individually and never repeat the entire broadcast to make up for skipped recipients.

With compiled test assets, synthetic fixtures and disposable storage, run the following checks.

```sh
bin/rails test test/marketing_delivery_test.rb test/broadcast_approval_access_test.rb test/mcp_oauth_test.rb test/broadcast_approval_test.rb test/broadcast_recipient_test.rb test/post_send_review_test.rb test/workspace_reviews_test.rb --seed 61253
for flow in --approval --marketing --retry-delivery --broadcast-draft; do
  bundle exec bin/test-browser-s0 "$flow" || exit 1
done
```

Check the saved version after an unchanged save, a real edit and a conflicting submission. The summary must use the current approved list. An older suppression for a contact outside that list must not change this result. Check that both pages show a withdrawn decision after refresh. The decision by itself does not establish why an earlier approval was superseded.

### Schedule an approved contact broadcast

Save a UTC time before submitting the draft. After approval, a workspace editor or administrator can choose **Schedule broadcast** on the request. The first click opens **Confirm recipients** for both saved segments and manual selections. Compare the workspace, request number, broadcast name, topic, saved UTC time, browser local time, list size and current eligible and blocked counts. Check the UTC time if local time is unavailable. Confirming cannot add later contacts.

Review within five minutes. If the approved time has arrived, acknowledge that processing could start immediately when dispatch is enabled. A review that crosses the due time must be repeated. An agent cannot grant this acknowledgement.

**Cancel** returns to the approval without scheduling. **Confirm schedule** checks the approval and each frozen identity again under the registration lock. If the eligible identities change, even at the same totals, review the new counts and confirm again. A stale or revoked approval cannot be scheduled. A paused installation can still save schedules. Due work can begin when dispatch resumes.

Registration persists in the primary database with the scheduling user. It also records a suppressed delivery for each blocked frozen address. Changing the approved time requires a fresh approval and an explicit schedule action.

Run `bin/rails test test/broadcast_approval_access_test.rb test/broadcast_approval_test.rb test/mcp_broadcast_test.rb` with fresh private test storage. After compiling the assets run `bundle exec bin/test-browser-s0 --first-broadcast` for Chinese cancellation and English keyboard confirmation. Check that no work started at cancellation and that the only later request was intercepted. Use `--marketing` to check the saved-segment path after an opt-out. Run `bundle exec bin/test-mcp-host --schedules` separately for the [isolated agent checks](docs/human/ASSISTED_DRAFTS.md#check-scheduling-in-the-isolated-mcp-candidate). These exercises use synthetic data.

The Solid Queue production schedule checks for due broadcasts every minute. In a disposable local instance, run `bin/rails runner 'DispatchScheduledBroadcastsJob.perform_now'` to process due schedules. The job validates the approval again and records the original contact, identity and address version. The approval page shows counts under **Delivery preparation**. Each eligible recipient gets a single local claim. Each blocked recipient retains a suppression reason. After processing begins, create a new draft for message or audience changes.

An approval marked **Local preparation only** stops at local claims even after marketing is enabled. A new marketing submission requires an operator-configured profile and fresh human approval. [Due-time check with synthetic recipients](docs/human/screenshots/broadcast-approval/due-time-checks.png).

### Verify marketing delivery without sending real mail

Run `bin/rails test test/marketing_delivery_test.rb test/topic_unsubscribe_test.rb` against a disposable test database. With assets built, run `bundle exec bin/test-browser-s0 --marketing`. The browser signs in to a synthetic workspace, tests a letter, approves two recipients and withdraws one. A local Solid Queue worker prepares both rows and submits one message to intercepted SES. The approval page distinguishes provider acceptance from delivery. Use `--approval` for the separate local-only race.

The operator controls marketing through production Rails credentials. The default is off. Test and development ignore production profiles. Never use a real account to run these checks. Do not enable a live profile until the operator has confirmed the sender and postal address, inspected the final received message for a valid DKIM signature covering both unsubscribe headers, and verified SNS publishing, signing and routing for this account. The local tests cannot establish those facts.

Follow the [SES qualification guide](docs/human/SES_QUALIFICATION.md) to check a separately authorized mailbox sample. Use the standalone header check for field structure and the [optional full-message verifier](docs/human/SES_QUALIFICATION.md#verify-a-complete-sample-against-a-trusted-public-key) with an independently obtained public key. Confirm provenance and alignment separately. Neither command authorizes a send.

Under `ses_marketing`, each `channel_<id>` entry is scoped to one channel. Use the following fields only in the protected credentials store.

| Fields | Meaning |
|---|---|
| `workspace_id`, `region`, `from_address`, `channel_revision` | Match the workspace ID, SES channel and its `updated_at.utc.iso8601(6)` string exactly. Requalify after rotating credentials. |
| `public_origin`, `postal_address` | The instance's HTTPS origin without a path and the operator-verified mailing address for the footer. |
| `configuration_set`, `topic_arn` | The SES configuration set and account's regional SNS topic. Limit the topic's publish policy to the expected SES account and identity. |
| `signing_certificates` | Map each exact regional SNS signing certificate URL to its independently verified PEM chain. Provision rotations before removing older keys. The callback never downloads a certificate or follows a confirmation URL. |
| `postal_address_verified`, `dkim_headers_verified`, `enabled` | Boolean operator attestations and activation. An enabled profile with missing evidence blocks submission. The flags record the operator's checks. They cannot validate a physical address or a delivered signature. |

The approved fingerprint includes the footer, origin, sender revision, configuration set and topic. `SubmitMarketingDeliveriesJob` checks each marketing claim again, persists a unique attempt as `unknown` and commits before calling SES. A timeout, interruption or missing message ID leaves it awaiting reconciliation. The worker never retries a failed or uncertain submission. See [authorizing one retry](#authorize-one-retry) for explicit refusals. Keep workers paused on a restored instance until later provider activity, deletions and consent changes have been reconciled.

### Authorize one retry

Open the original broadcast approval, expand **Recipient results** and select **Show only failed**. Check the refusal and resolve its cause. A workspace member must have both the existing scheduling role (administrator or editor) and approval permission. If eligible, confirm the specific contact and choose **Retry this delivery**. This is an immediate submission. It is subject to the same external-send authorization and cost limits as the original.

Only typed SES refusals (`MessageRejected`, `SendingPausedException`, `TooManyRequestsException`) on a handled client error or SMTP 450, 451 or 452 during message submission qualify. A generic error, timeout, missing response, old failure without evidence, or any acceptance does not. Keep ambiguous submissions on hold. No operation here can manually declare them rejected. A verified SES event can still establish acceptance or a complaint after a local refusal.

One confirmation applies to the latest refused attempt only. A short transaction checks authority, the current approval, frozen recipient and address, current permission and suppressions. It commits a new uncertain attempt with the operator ID, time and preceding attempt before contacting the provider outside the transaction. No new audience or delivery is created. A stale form or a repeated worker cannot authorize another attempt. If this request loses its response, refresh the report. Keep all references together when reconciling with the provider.

If dispatch pauses while you confirm a retry, check the attempt history. A hold before commit leaves the original refusal alone. A hold just after commit can show **One new attempt recorded** with an unconfirmed result even when the adapter never ran. The message confirms the saved record only. Keep that attempt on hold and check provider evidence. This also applies to a refused sequence step. The next step waits until the prior outcome is resolved.

Run `bin/rails test test/marketing_delivery_test.rb test/sequence_dispatch_test.rb -n /after_retry_commit/` in isolation. Both tests pause after the database commit, refresh the result and submit the old form again. Expect two attempts for the original delivery and one intercepted provider call for the original refusal. Check the sequence history and its recovery view with `bin/test-browser-s0` using `--steps`, `--steps-zh`, `--held-steps` and `--held-steps-zh` separately.

Run `bin/rails test test/marketing_delivery_test.rb test/delivery_retry_migration_test.rb` with isolated test storage, then `bin/test-browser-s0 --retry-delivery` after building assets. See [recovery limits](docs/human/UPGRADE_DRILL.md#preserve-attempt-history).

### Review delivery results

Use **Refresh report** on a marketing summary or its recipient results to read the latest records. **Last read** is the UTC time RelayMill read the report. Receipt times are shown separately. If the read fails, the page keeps the previous results and time. Try the same link again when connected. A refresh preserves the current filter and page, and cannot schedule or retry a delivery. With JavaScript disabled the link reloads the full page.

A later page can become empty as submissions and receipts arrive. Choose **First page of filtered results** to keep the current filter and start again on the same approval. Choose **All results** to clear the filter.

To reproduce this with synthetic data, run `bin/rails test test/marketing_delivery_test.rb -n '/shrinking_second_page|delivery_receipt_pagination/'`. In the SMTP case, refresh page two after its last pending delivery is claimed. Return to the 25 still awaiting submission. In the SES case, check the same navigation while the second page still contains a receipt. Run `bundle exec bin/test-browser-s0 --first-broadcast` with compiled assets to follow both language links by keyboard before the first submission.

After the due-time job starts a broadcast, open it from **Email broadcasts**. **Delivery summary** counts accepted, delivered, bounced, complained, failed and suppressed recipients for that approval. Follow a count link to isolate uncertain submissions, missing feedback, failures or suppressions. **Local preparation** shows only claims and suppressions. For segment audiences, the manual address list can be empty even when the approval includes contacts. Check the approved count and snapshot before interpreting results.

Choose **View delivery report** or open the request in **Approval history** and expand **Recipient results**. Each row shows the frozen contact, identity and version, the current result and, when available, the suppression reason, local attempt and first receipt of each type in UTC. Receipt times reflect arrival at RelayMill. The receiving mail server can accept a message that later generates a complaint. The report counts each event once per delivery across all attempts, so adding the event totals can exceed the audience size. SES acceptance alone gives no evidence of mailbox delivery or inbox placement.

Use **Show only unconfirmed** to find a missing or inconclusive local result with no matching provider evidence. A missing local result can also mean an in-flight request. An authorized instance operator can match the recorded contact and identity version in this approval to the attempt's `relaymill_attempt` tag in private provider logs. Hold further submissions while the outcome remains uncertain. Check current consent separately before any future mailing.

A delivery report reads its counts and recipients from one snapshot. A post-send review uses one snapshot across the current and earlier broadcasts. If a receipt arrives during either read, refresh to include it.

To repeat the overlap in isolated test storage, run `bin/rails test test/post_send_review_test.rb -i /late_receipt/`. Commit a synthetic delivery receipt from another connection after reading the totals. The delivered filter should show two rows and then three on refresh. On the comparison page the delivered counts for the current and prior broadcasts should move together from 2/7 and 5/7 to 3/7 and 6/7.

WORK-20261224-05 · Cloud Linux amd64, SQLite WAL. The original reads blocked both writes until the busy timeout. With deferred transactions the two request tests passed with 22 assertions. The [comparison suite](#compare-earlier-broadcasts) passed 154 tests with 2,737 assertions. Chromium covered both review languages, marketing and retry. The Rails suite with both [offline receiver checks](docs/human/SES_QUALIFICATION.md) enabled passed 620 tests with 13,543 assertions and no skips. All receipts were synthetic.

### Reconcile failures before submission

Open **Delivery summary** and follow the failed count to **Recipient results**. A recipient can have a failed result without a recorded attempt. The summary and report show how many failures occurred before the first attempt. Check the individual row for **Failed before submission**. That row has no retry action. For an attempted delivery, check for a confirmed refusal and the required authorization before considering a retry. Leave an uncertain submission on hold.

WORK-20261227-04 · IMPLEMENTATION_BUG · FR-05-AC-02 and FR-11-AC-02. The failed filter described every failure as a submission. The new test reproduced the missing explanation with zero attempts. Both report views now share the [comparison note](#compare-current-and-historical-failures). The failed filter preserves all rows and the existing retry rules.

On Cloud Linux amd64 run `bin/rails test test/marketing_delivery_test.rb test/post_send_review_test.rb --seed 49248` in isolated test storage. The two suites passed 149 tests with 2,511 assertions. The full suite passed 692 tests with 14,961 assertions. With compiled assets run `bundle exec bin/test-browser-s0` once per option. In `--post-send-review` and `--post-send-review-zh`, Chromium showed two failed results, one preparation failure and one failed delivery out of seven attempted. The `--marketing` and `--retry-delivery` checks passed with simulated provider responses. No external deliveries or model requests were made.

### Compare current and historical failures

Run `bin/rails test test/post_send_review_test.rb` using an isolated test database. In the preparation failure case one submission succeeded and two messages failed before an attempt. Both failures must remain visible in Recipient results. The comparison should show zero failed attempts out of one, and one out of two in the earlier pool. A broadcast with no attempts stays outside that pool.

WORK-20261227-01 · IMPLEMENTATION_BUG · FR-11-AC-02 and FR-05-AC-02. Before the fix, including preparation failures produced rates of 200% and 100%. The corrected rates were 0% and 50%. The local comparison displays preparation failures separately. The model receives the corrected aggregate and no extra fields. Cloud Linux amd64 passed 10 tests with 176 assertions. Run `bundle exec bin/test-browser-s0` separately with `--post-send-review` and `--post-send-review-zh`. Chromium verified both languages, keyboard navigation and the two local counts at 360 px. Model responses were simulated.

### Compare earlier broadcasts

Use isolated test storage and prepared databases. Run `bin/rails test test/post_send_review_test.rb test/engagement_test.rb test/draft_proposals_test.rb test/model_settings_flow_test.rb test/marketing_delivery_test.rb`. After building assets, run `bin/test-browser-s0` separately with `--post-send-review`, `--post-send-review-zh`, `--assistant`, `--retry-delivery`, `--marketing` and `--approval`. Model calls use synthetic WebMock responses. Check keyboard submission at 360 px, earlier SMTP results without receipts, and a reload without a second request. Follow [the comparison guide](docs/human/EMAIL_ENGAGEMENT.md#compare-earlier-broadcasts) before any separately authorized provider test.

### Review email engagement

Use isolated test storage and prepared databases. Run `bin/rails test test/engagement_test.rb test/marketing_permissions_test.rb test/marketing_delivery_test.rb test/topic_unsubscribe_test.rb test/contact_deletion_test.rb`. Run `bin/test-browser-s0` separately with `--retry-delivery`, `--marketing` and `--approval`. Check one estimated reader with images blocked at 360 px, then refresh the withdrawal filter. The [operator guide](docs/human/EMAIL_ENGAGEMENT.md) explains the separate consent, scanner adjustments and retention controls.

WORK-20261226-16 · FR-11-AC-01/02 · IMPLEMENTATION_BUG. Run `bin/rails test test/engagement_test.rb -n /explicit_prefetches/` with isolated test storage. At four seconds, three explicit prefetch headers produced one estimated opener, one estimated clicker and no automated requests on `b4caac6`. The corrected result is zero estimated readers, three automated image requests and three automated link requests. Only the subsequent ordinary click should enter the top links. [Interpret prefetches](docs/human/EMAIL_ENGAGEMENT.md#distinguish-prefetches-from-reader-clicks) separately from delivery and consent.

In `bin/test-browser-s0 --retry-delivery`, check the two redirects on the same retry at 360 px. Refresh after each. Expect zero estimated clicks after prefetch and one after navigation. Both requests target the registered link. On Cloud Linux amd64 with Ruby 4.0.10, the five files above plus `test/post_send_review_test.rb` passed 192 tests with 3,057 assertions. All three browser paths, both comparison languages, first broadcast, workspace guide and MCP consent passed. The [offline layout check](docs/human/SES_QUALIFICATION.md#check-the-studio-letter-at-narrow-widths) passed four widths in three modes. The full Rails suite passed 679 tests with 14,725 assertions and no skips. No live tracking or provider delivery.

WORK-20261224-12 · Cloud Linux amd64. Run `bin/rails test test/engagement_test.rb -n /measurement_.*failure/` with disposable test storage and dispatch enabled only for the intercepted fixture. Two temporary SQLite triggers independently refused inserts and updates. Before the fix, the verified click and probe returned HTTP 500. Afterward the two tests passed with 31 assertions, including an unchanged verified destination, working pixel, rejected replacements, probe rollback and normal measurement after recovery.

The five files above passed 163 tests with 2,669 assertions. All three Chromium runs passed. The full suite with both offline mail verifiers passed 626 tests with 13,667 assertions and no skips. [Review the limits on estimated totals](docs/human/EMAIL_ENGAGEMENT.md#keep-links-working). No external mail or real tracking.

### Review unsubscribes

**Unsubscribed** counts deliveries whose link recorded a new topic or workspace-wide email opt-out. Open **Show only unsubscribed** in the recipient results to see the time against the specific message, including a retry. The report counts at most one withdrawal per delivery. **Suppressed** includes recipients skipped before sending. The same withdrawal can block a future mailing without adding to that future mailing’s unsubscribe count.

The link in both message bodies and the one-click header is the same for one attempt. Only a confirmed POST changes preferences. Visiting the page, repeating the request or using another message for an already withdrawn scope adds no attribution. The original address and contact rules still apply if the address changes. The attempt stores a digest of the encrypted token and the first attributed time. Old links and links missing from a restored snapshot still apply the opt-out without guessing an originating message. No pixels or link redirects are involved. A withdrawal alone establishes neither provider acceptance nor a human read.

Run `bin/rails test test/marketing_delivery_test.rb test/topic_unsubscribe_test.rb test/delivery_retry_migration_test.rb` with isolated test storage. After building assets, run `bin/test-browser-s0 --marketing` and `bin/test-browser-s0 --retry-delivery` to exercise the intercepted link and the two filters. See [upgrade and recovery](docs/human/UPGRADE_DRILL.md#preserve-unsubscribe-attribution).

The HTTPS endpoint `POST /ses/notifications/<channel_account_id>` accepts signed SNS v2 notifications using operator-provisioned certificates and the system trust store. Confirm the subscription separately. A known message ID or the original `relaymill_attempt` tag must match the account, sender and single destination. A verified delivery, permanent bounce or complaint can arrive before the SDK response. Late events cannot clear a suppression. For background see [RFC 8058](https://www.rfc-editor.org/rfc/rfc8058.html), [SNS signature verification](https://docs.aws.amazon.com/sns/latest/dg/sns-verify-signature-of-message-verify-message-signature.html) and [SES notifications](https://docs.aws.amazon.com/ses/latest/dg/notification-contents.html).

### Preview a saved email as a contact

Open **Preview saved email** from a broadcast and select an email identity. Each entry shows its contact and address. Use **More identities** to move through the workspace's addresses. Existing drafts use plain text. Choose **Studio letter · HTML and plain text** in the editor to render Markdown headings, lists, emphasis and HTTP(S) links with the built-in responsive layout. The preview lets you switch between both message parts for the same address. The current contact fields are `{{ contact.name }}`, `{{ contact.email }}` and `{{ contact.locale }}`. The email comes from the selected identity, including a secondary address. Missing values show an error identifying the field. Previewing leaves consent, approvals and deliveries untouched.

When a draft uses contact fields, submission fingerprints the referenced inputs per frozen recipient. A change to a referenced value for an eligible recipient requires fresh approval. Losing eligibility preserves the approved fingerprint for the blocked recipient. Existing static messages keep the empty-input fingerprint. The HTML layout and renderer revision are included in the approval intent. Changing email format requires a new approval.

### Review a test copy before sending

From **Preview saved email**, select **Review my test copy**. Editors and administrators can preview the operator copy before adding a contact. Review the actual subject with its `[Test]` prefix, sender, optional SMTP reply address and your sign-in address. Check both HTML and plain text for a studio letter. The preview uses “Test reader”, your email and your account language. **Return to contact preview** restores the previous identity and format.

Previewing is local. **Send test to me** requires a saved sender, subject and message and submits to the configured provider. Use it only with authorization for that channel and destination. Recheck the preview if the rendered parts, format, sender settings, login address or language have changed. An older or missing revision cannot send. Recovery mode still allows local preview. After an uncertain response check the provider before considering another test.

Test copies do not add marketing headers, tracking, unsubscribe links, approvals or delivery records. They do not check permission to send a campaign or confirm inbox delivery. The fixed channel check in setup uses a separate message.

Run `bin/rails test test/marketing_delivery_test.rb test/broadcast_approval_access_test.rb test/ses_setup_test_email_test.rb test/smtp_channel_test.rb`. With browser assets built, run `bin/test-browser-s0` separately with `--approval`, `--marketing`, `--retry-delivery` and `--broadcast-draft`. These use loopback SMTP and intercepted SES. Compare the submitted operator copy with the two preview parts, verify the original approval remains pending and check for unchanged business and queue counts. In the marketing scenario the later approved copy must still target the intended contact with the required headers.

The application uses the compiled MJML layout checked into `app/email_templates`. To revise it, use Node 24.21.0 or 22.22.3, run `npm ci --prefix scripts/email-template --engine-strict --ignore-scripts` and `npm --prefix scripts/email-template run build`, then review both the MJML and HTML changes. The optional compiler has a separate lockfile. See the [compiler audit and override checks](docs/human/DEPENDENCY_FINDINGS.md#compiler-audit-follow-up--2026-12-13).

Run `bin/rails test test/broadcast_approval_access_test.rb test/broadcast_approval_test.rb`. The Chromium approval workflow switches preview identity, checks the resolved values and continues through review and scheduling. Set `RELAYMILL_SCREENSHOT_DIR` to capture the working pages. [Workspace, editor and email previews](docs/human/screenshots/email-preview/).

#### Check email content before submitting for approval

Save the draft and select an eligible audience. If a subject is blank or contains a control character after personalization, check both the title and any contact fields it uses. For a studio letter, add visible text to the message. A Markdown link definition alone leaves the plain-text version empty. Correct the saved draft before requesting approval again. A [test copy](#check-the-rendered-test-copy) uses a sample reader and cannot check every recipient.

With disposable test storage, synthetic recipients and the [host assets](#run-the-host-checks), run the following checks.

```sh
bin/rails test test/broadcast_approval_test.rb test/broadcast_approval_access_test.rb test/mcp_broadcast_test.rb -i '/later_reader_can_invalidate|Chinese_submission_keeps|approval_preview_rejects_a_studio_letter|fixed_subject_with_a_tab|input_checks_cover_the_next_slice|studio_letter_without_a_body|shared_subject_never_reuses/' --seed 61248
bin/rails test test/*test.rb --seed 61248
bin/test-browser-s0 --approval
```

Try a tab in the second reader's name when the subject uses that field. The failed submission must leave the previous request intact. Its normal freshness checks still apply. Check that the 501 individualized messages match their readers across two batches. A fixed message needs one render. A personalized studio letter can take longer on a large list.

On the web, request approval for the empty letter, check the hint and correct it in the same draft. The MCP preview returns only `review_unavailable` with no review digest. Expect no new approval, delivery, attempt or job on refusal. Existing approval records keep their original fingerprints, and the final delivery check still applies. Recheck queued drafts separately. This change only prevents new submissions.

#### Check the rendered test copy

A subject must contain text before the `[Test]` prefix is added. Remove tabs, line breaks and other control characters from the subject. In a studio letter, a Markdown link definition on its own produces an empty plain-text part. Add visible text, save the draft and reopen the test copy. A missing subject or empty message prevents a test even when the sender is ready. You can still edit the draft.

Use disposable test storage and the [host assets](#run-the-host-checks). With synthetic data, run the following checks.

```sh
bin/rails test test/marketing_delivery_test.rb -i '/tab_in_the_subject|only_a_link_definition|test_prefix_cannot_replace/' --seed 61247
bin/rails test test/diagnostic_sender_test.rb test/marketing_delivery_test.rb \
  test/sequence_dispatch_test.rb test/sequence_test.rb \
  test/smtp_channel_test.rb test/broadcast_approval_test.rb \
  test/broadcast_approval_access_test.rb test/ses_setup_test_email_test.rb \
  test/ses_channel_test.rb test/one_click_headers_test.rb \
  test/topic_unsubscribe_test.rb test/log_privacy_test.rb --seed 61248
bin/test-browser-s0 --approval
```

In English and Chinese, check the reason shown on the preview and after a direct submission. Expect no revision, no request to the sender and no marketing or queue changes. In the browser check, a link definition alone should leave both preview formats without a test form. After adding the message, verify the intercepted operator copy and continue to the original approval flow.

### Govern records in the active workspace

Open **Administration** as a workspace administrator. The sidebar includes the current workspace, contacts, channel identities, broadcasts, deliveries, topic suppressions, address suppressions and broadcast approvals. The approval list follows workspace ownership through the broadcast. Record details show the declared operational fields. Addresses, credentials, approval payloads and recipient snapshots are excluded.

Open **Workspaces**, choose the active workspace and use **Edit** to rename it. **Save** commits the change. **History** shows the actor, time, operation and changed field. Consent, approval and delivery transitions continue through the application workflows. Run `bin/rails test test/admin_resources_test.rb` for two-workspace access checks and `bundle exec bin/test-browser-s0 --admin-resources` for the mounted browser workflow. [Workspace history screenshot](docs/human/screenshots/admin/workspace-history.png).
