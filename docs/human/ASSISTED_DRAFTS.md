# Review a draft from an agent or a model

Create one editable newsletter draft without sharing a contact list or scheduling a delivery.

After reading this guide, you will know how to connect a workspace token, limit what a model sees, and review a suggestion before it changes the broadcast list.

## Use the four built-in skills

In **MCP access**, open **Download assistant skills in English and Chinese**. Each link saves one bilingual `SKILL.md`. Create a separate folder with the name shown next to each link. Save the file there before downloading another. Check the contents before you give a compatible assistant access to that folder. You can also read the instructions directly. Downloading a file needs no token and grants no permissions.

| Skill | Try this with synthetic data | Where to stop |
|---|---|---|
| [Check the audience](../../lib/relay_mill/skills/relaymill-audience/SKILL.md) | “How many contacts are in this workspace? How many are eligible for my saved draft?” | Counts alone cannot establish permission. A saved audience preview needs the separate submission grant. With counts only, return the totals and refer the editor to the draft. |
| [Prepare email copy](../../lib/relay_mill/skills/relaymill-draft/SKILL.md) | “The reading room reopens on 8 April. Prepare English and Chinese versions for topic notes.” | Check both versions. Only on request and with writing access, create separate suggestions. The author decides whether to save each one. |
| [Plan a segment](../../lib/relay_mill/skills/relaymill-segment/SKILL.md) | “I need Chinese readers tagged workshop. Which conditions should I check?” | Review the AND group, check the matching count locally and keep samples inside the workspace. An editor or administrator saves the rules. |
| [Review delivery results](../../lib/relay_mill/skills/relaymill-recap/SKILL.md) | “8 of 10 confirmed, previously 9 of 10 and 6 of 10. What changed?” | Expect a rise of 5 percentage points. Check unknown outcomes against receipts. Do not initiate retries. |

Keep the account and workspace separate from the instruction files. Share only approved facts and counts. The segment and delivery workflows use the existing web pages. The assistant cannot approve a broadcast. Remove the folder from the client to remove its instructions. Revoke any separate access grant in RelayMill.

在「MCP 访问」中展开「下载中英双语助手技能」。每份文件都叫 `SKILL.md`，请按页面列出的路径分别保存，阅读后再添加到兼容的客户端。下载不需要新建令牌。分群和复盘仍需在网页中核实。不要把凭据、名单、样本或单条回执交给助手。移除文件不会撤销已授权的连接，请在 RelayMill 中单独撤销。

### Verify the skill downloads

Use isolated test storage and test assets. Run `bin/rails test test/registry_test.rb test/draft_proposals_test.rb`, then `bundle exec bin/test-browser-s0 --assistant`. Check a viewer with no token, a different workspace and an unrelated extension. Open the disclosure with Enter in each language, download each file and compare its bytes with the corresponding source file. Check the access selector and tool list again. Client installation, model behavior and real desktop connections need separate evidence.

## Review a segment suggestion

Open **Segments** as an editor or administrator. The manual builder works without a model. When a workspace model is active, check the provider and model above the input before using **Suggest conditions**. Each request can incur provider charges. Recovery mode pauses suggestions. Viewer access and agent token permissions stay unchanged.

Try `English readers who subscribed to email and custom.plan is "pro" or "team"` or `选出中文读者，已订阅邮件，custom.plan 为“pro”或“team”`. Use a supported field such as language, email domain, tags, subscription status, creation time or `custom.key`. Quote text values, including identifiers such as `"001"`. Use numbers for comparisons and `true` or `false` for booleans. A description can have up to 1,000 characters, 100 recognized terms and 40 values. Rephrase unsupported language or build the rules manually.

The application sends only fixed structural terms, built-in field identifiers, numbered custom field references and typed value references to the selected model. The provider can infer the structure of the filter. The original wording, custom keys, values, saved names, counts and samples remain on the instance. No contact lookup is needed to construct the request. After inference, the server rechecks access, model selection and the recovery pause, restores references locally and runs the same predicate validation used for a manual segment. Each suggestion returns a count without examples. A response can still misinterpret your intent, particularly AND, OR and negation.

Read the groups and values. **Discard suggestion** keeps the current draft. **Use these conditions** replaces only the rules and refreshes the normal local sample. **Undo replacement** restores the previous rules, discarding edits to the replacement. The name stays editable. Only **Save segment** creates a segment. A matching subscription does not establish marketing permission. A timeout leaves the existing rules intact. Retry explicitly if needed.

Run `bin/rails test test/segment_suggestion_test.rb test/segment_test.rb test/post_send_review_test.rb test/draft_proposals_test.rb`, then `bin/test-browser-s0 --segment-ai` and `bin/test-browser-s0 --segment-ai-zh` after building the test assets. The fixtures intercept both model providers and use synthetic records. This checks the request boundary, validation and review flow. Live interpretation quality, streaming and additional MCP tools are outside these checks.

## Choose how to connect

Open **MCP access** in the intended workspace. Check the workspace ID and the sign-in instructions before creating a token.

| What the page says | What to do |
|---|---|
| OAuth is available | In a compatible app, [start the connection](#review-a-native-app-request), check its name and local callback address, and choose the workspace and permissions. Access lasts 15 minutes. Skip personal token creation. |
| OAuth is off on this instance | If your app accepts a personal token, [create one for this workspace](#start-with-an-agent). It expires after 30 days. |
| OAuth is unavailable at this address | Ask the operator for the correct address before starting a new authorization. You may still see existing grants. |
| Restore review | [Check the restored copy](#review-mcp-access-on-a-restored-copy). OAuth is suspended and changes here affect only this copy. |

A dispatch pause by itself leaves OAuth settings unchanged. The message describes whether the app can start authorization here. It does not test the client or the network.

## Start with an agent

1. Update the locked bundle and run `bin/rails db:prepare`. Sign in, select the intended workspace, then open **MCP access**. Note the displayed workspace ID.
2. Choose **Read counts** for reporting or **Read counts and suggest drafts** for writing. Only editors and administrators can request writing access. For suggestions alone leave both optional email permissions unchecked. Save the token once in your client's secret store. Each token expires after 30 days.
3. Use your instance's `/mcp` endpoint with Streamable HTTP and a bearer authorization header. Use HTTPS outside local tests. For a non-loopback installation, set `RELAYMILL_MCP_HOST` to the host name the application receives. Keep origin checks enabled.
4. Call `workspace_summary` with your own numeric `workspace_id`. It returns only the counts of contacts, segments and broadcasts. The total contact count includes people without marketing permission.
5. To suggest copy, call `suggest_email_draft`. Replace the example workspace number with yours. Supply a unique request ID for each new suggestion. This is the argument object from the loopback browser flow, using the first workspace in the fixture.

```json
{
  "workspace_id": 1,
  "request_id": "one",
  "topic": "notes",
  "subject": "First issue",
  "body_markdown": "Hello readers"
}
```

The response contains a proposal ID. Reusing the same token and request ID with identical content returns that ID. Changing copy under an existing ID is rejected. Use **MCP access → Revoke token** when the client no longer needs it. Removal of a membership invalidates its tokens. A read-only credential cannot write even if the user is an administrator.

## Write in the browser

An administrator can select an OpenAI or Anthropic preset under **Model settings**. In **Draft suggestions**, check the provider and model, choose English or Simplified Chinese, enter a local topic key and supply just the source facts. The request includes the brief, language instructions, model and output limit. The application reads no contact rows for this request. The brief itself goes to the provider, so exclude personal information and secrets. Provider charges may apply. Leave the model unconfigured to continue manually or use an external agent.

## Review before saving

Only the originating member sees their pending suggestions. Review dates, names, claims and template fields. **Discard** closes a suggestion. **Save as draft** creates a broadcast once, records the member and confirmation time, and opens the editor. The new draft has no sender, audience, approval or schedule. Select these separately and follow the [approval flow](../../RE_ENTRY.md#schedule-an-approved-contact-broadcast). A revoked or expired writing token can no longer confirm a pending suggestion.

### Check a suggestion after access changes

If the original MCP grant expires or you revoke it, you can keep the suggestion for reference or discard it. To save a draft, ask the assistant to submit a new suggestion with an active writing grant. Review that new copy before saving. Renewing access leaves the original copy unavailable for saving.

If a tab still offers **Save as draft**, the server checks again. On a conflict, read the alert and check the refreshed list before continuing. If another tab already saved the suggestion, look in broadcasts for the draft.

Run `bin/rails test test/draft_proposals_test.rb` with isolated test storage. Check expiry at the exact boundary, a replacement grant using the same request ID and a model suggestion. Run `bundle exec bin/test-browser-s0 --mcp-consent` with test assets. Open the pending suggestion in another tab, revoke the app and try the original save button. Expect one conflict, a refreshed list and no broadcast. Reopen the list and check that the suggestion still offers **Discard**.

## Reproduce the checks

### Check the connection instructions

With the test assets built and the optional issuer unset, run `bundle exec bin/test-browser-s0` with `--assistant`, `--mcp-consent` and `--restored-access` separately. Compare the personal token instructions, active OAuth prompt and restore warning. Run the OAuth integration test in an isolated test database to compare each hint with protected resource discovery. No configured address should appear in the hint.

WORK-20261222-02 reproduced a missing message before the change. The focused check passed 84 assertions across English and Chinese, including a different origin and a trailing slash. The six related suites passed 73 tests and 2,017 assertions. Chromium checked the disabled message in both languages, the active prompt during a Chinese consent flow and both restore warnings. These are source checks. Earlier images retain their original instructions.

### Review access in the workspace language

Open **MCP access** or **MCP 访问**. The list shows the effective permissions and UTC expiry for each active token. Changing an editor to a viewer suspends all write access, including broadcast operations. A write-only grant then has no effective permissions. The list retains the original choices and explains that they can resume if the role allows it again. A revoked token disappears from the list. The confirmation names its number. New tokens default to counts only.

Run `bin/rails test test/draft_proposals_test.rb` with disposable test databases, followed by `bundle exec bin/test-browser-s0 --assistant` with compiled assets and Playwright Chromium. The browser checks both languages at 320, 768 and 1280 pixels, follows the Chinese keyboard flow and verifies the empty list after revocation. Optional `RELAYMILL_SCREENSHOT_DIR` captures only the synthetic lists. The same trial makes loopback MCP calls, checks the broadcast count before and after confirmation and confirms a Chinese suggestion using an intercepted model response. No customer records, paid inference or sends are needed.

Third-party desktop clients, live model quality, streaming and provider-specific model compatibility require separate checks.

### Check the issued token and its current permissions

On the one-time save page, check the workspace name and ID, token number, base access and UTC expiry. **Submit for review** and **Schedule** are independent. **Granted** lists the action currently available. **Not granted** means it was never selected. **Granted, currently unavailable** preserves the selection while the current role, linked OAuth decision or recovery mode prevents the operation. An eligible editor can regain a role-dependent permission if the role is restored. Revoke the token to end that grant. An existing schedule needs separate action.

Use isolated test storage and compiled assets. Run `bin/rails test test/draft_proposals_test.rb test/mcp_oauth_test.rb`, then `bundle exec bin/test-browser-s0 --assistant` and `bundle exec bin/test-browser-s0 --mcp-consent`. Check all four combinations, then demote and restore the member. Confirm that a linked OAuth decision can withhold submission without affecting scheduling. A write-only grant with scheduling must show both suggestions and scheduling. A revoked token must disappear. Never take screenshots of the one-time value.

On 2026-12-17, three regression checks reproduced the unclear status or base label before the fix. Chromium checked the English personal token with scheduling as its only optional operation and the Chinese counts-only token at 320, 390, 768 and 1280 pixels. Both fit without horizontal scrolling. Keyboard navigation, the separate native consent test and the bilingual token list passed. The [five focused files](#check-simultaneous-submission-and-scheduling-requests) passed with 51 tests and 1,296 assertions. The full suite passed with 397 tests and 8,403 assertions. Its log check covered 189 synthetic values across 26 categories. This is source-host evidence. Installed releases retain their own screens.

### Review one submission with separate team accounts

Run `bundle exec bin/test-mcp-host --team-browser` after preparing test assets and the locked Playwright browser. The disposable host pauses dispatch and runs the [concurrent requests](#check-simultaneous-submission-and-scheduling-requests). The decision takes place in a separate Chromium context with a designated reviewer account. Both MCP clients must wait for that decision.

1. Submit the same saved draft twice concurrently as the author. Find one pending request. The scheduler must be unable to proceed before review.
2. In English, open **Approval requests** as the author at 1280 pixels. Check the submitted source and the absence of approval and rejection buttons. In Chinese at 390 pixels, open the same request as a viewer with separate approval rights. Verify the message preview, one eligible contact, topic and local preparation. Approve with the keyboard. Check the pause notice and absence of a scheduling button for the reviewer.
3. Reload the author's page. Follow **Approval requests** in the request details. The workspace menu also has a link with this name and opens the default queue. Check that the detail link selects **Review history** and lists the same approved request once. Only then run both scheduling calls. Check the single saved transition, three distinct user IDs, the [waiting schedule after revocation](#check-saved-schedules-after-revoking-access) and zero delivery jobs or attempts.

WORK-20270101-01 · On the source host at `47b8e5df2224`, the Python team check stopped after approval because the browser found both links. With the check scoped to the detail page’s main content, Chromium passed ten isolated runs. These covered the concurrent team, two Python clients, both [mixed SDK assignments](#switch-the-author-and-scheduler-between-sdks), and submission, scheduling and reconnection separately for each SDK. The MCP and broadcast approval access tests passed 136 cases and 3964 assertions. All ten browser runs used synthetic data with dispatch paused. Two Rails tests that exercise dispatch start and sender setup initially failed under that global pause. The isolated Rails suite passed with its own synthetic test settings.

On 2026-12-17 three fresh loopback runs passed. Each log check covered eight synthetic values in five categories. Regression runs with `--concurrent`, `--schedules` and `--python-browser` passed. The fixture creates distinct members locally. It does not test onboarding, require different people on every workspace or give agents approval rights.

### Preview the tools before granting access

In **MCP access** or on the native app consent page, expand **Tools for this selection** before creating a token or allowing access. This preview requires JavaScript. Review the workspace and app separately. Expanding the list or changing a checkbox does not issue a token.

With both counts and suggestions selected, use the [method names below](#check-callable-tools-for-one-token) to check the list.

| Optional email permissions | Tools in the preview |
|---|---|
| Neither | 2 for counts and suggestions |
| Submission only | 4 including recipient count and review request |
| Scheduling only | 3 including scheduling at the approved time |
| Both | 5 including all three additional methods |

A native app requesting only counts gets one method. A request for writing alone shows suggestions and can add scheduling. It cannot include the count or submission methods. On a personal grant, switching back to **Read counts** clears both choices. A restored copy offers neither operation. No choice gives an agent approval authority.

After a role change, refresh the page and check **Available tools** on the issued token. The server checks the current membership on every call. Without JavaScript, use the requested permissions and checkbox labels and check the issued token separately.

For a local check, [build the frontend](../../RE_ENTRY.md) and run the following with isolated test storage.

```sh
bin/rails test test/mcp_registration_test.rb test/draft_proposals_test.rb test/mcp_oauth_test.rb \
  test/mcp_broadcast_test.rb test/workspace_guide_test.rb test/mcp_consent_test.rb test/mcp_choice_migration_test.rb
bundle exec bin/test-browser-s0 --mcp-consent
bundle exec bin/test-browser-s0 --assistant
bundle exec bin/test-browser-s0 --restored-access
bundle exec bin/test-mcp-host --python-browser
```

The last command uses the [optional Python SDK](#check-a-second-sdk-with-native-oauth). Require both language checks, keyboard denial and approval, all four combinations, and no horizontal scrolling at 320, 390, 768 and 1280 pixels. Match the submission preview to the issued grant and recheck personal choices as a viewer and an editor.

### Compare discovery with effective permissions

For an existing connection, check **MCP access → My active tokens → Available tools**. The two original methods for counts and draft suggestions remain in the client discovery list for compatibility. A client that lists both may have access to just one. An app with only write access loses both when its editor becomes a viewer. The two extra operations are independent and require explicit choices.

| Base permissions | Additional email permissions | Client lists | Editor can use | Viewer can use |
|---|---|---:|---:|---:|
| Counts | None | 2 | 1 | 1 |
| Counts and suggestions | None | 2 | 2 | 1 |
| Counts and suggestions | Submission | 4 | 4 | 1 |
| Counts and suggestions | Scheduling | 3 | 3 | 1 |
| Counts and suggestions | Both | 5 | 5 | 1 |
| Suggestions only, native app | None | 2 | 1 | 0 |
| Suggestions only, native app | Scheduling | 3 | 2 | 0 |

Client counts above apply before the role change. A viewer discovers only the original pair. Submission includes both preview and request. Scheduling never grants approval. [Review the method names](#check-callable-tools-for-one-token) and confirm the workspace before connecting.

With test assets built, run `bundle exec bin/test-mcp-host --grants`. The loopback check creates the first five combinations through personal forms and all seven through native registration, consent and S256 exchange. It matches the selected preview entries and the active list with an independent set of method names. It checks discovery before, during and after a role change, then expects HTTP 401 after revocation. Each connected editor tries both base methods. Missing scope returns 403. An unconfirmed full-list request and a schedule without approval both stop before saving an approval or registering a schedule.

On 2026-12-18 the Cloud run passed all 12 combinations with ten synthetic draft proposals and no approvals, jobs or deliveries. All six other host modes passed, including separate team approval and the Python browser callback. The [seven-file regression](#preview-the-tools-before-granting-access) passed 69 tests and 1,671 assertions. The consent, assistant and restored access browser runs passed. These checks use disposable local clients and do not qualify third-party desktop clients.

### Compare tool definitions in Python and Node

A read-only connection can list both `workspace_summary` and `suggest_email_draft`. Only counts are available. Check **MCP access → My active tokens → Available tools** for the connection and workspace in use. Changing a role can change what that connection can do without changing the two names.

To exercise [the grant matrix](#compare-discovery-with-effective-permissions) on a disposable source host, build the test assets and put Python with `mcp==1.29.0` and Node 22.12 or later on `PATH`. Install the optional Node client in its own directory.

```sh
npm ci --prefix tools/verify-mcp --ignore-scripts --no-audit --no-fund
bundle exec bin/test-mcp-host --grant-sdks
bundle exec bin/test-mcp-host --schedules
```

For each personal or native grant, the host reads `tools/list` as an editor, as a viewer and again as an editor. Each SDK opens a fresh connection to the loopback host at each step. Compare the complete decoded response, including descriptions, input schemas and annotations. The host handles issuance, calls and revocation. The SDKs only list tools. Allow several minutes because the test pauses after each group of three grants to respect the request limit. Use `--grants` for the host checks alone.

WORK-20270101-02 · On the source host at `44395ad959e0` with these test changes, an unpaced run reached HTTP 429. After pacing, Python MCP 1.29.0 and Node MCP 1.32.3 each matched 36 responses containing 98 tool definitions across five personal and seven native grants. Dropping a description in Python or a read-only hint in Node failed the comparison. The separate Ruby schedule check rejected a missing approval ID after human approval and audience confirmation. The focused Rails run passed 185 tests and 6,079 assertions. All fixtures were synthetic. Desktop presentation remains unverified.

To repeat the focused suite, let the tests set dispatch state in isolated test storage.

```sh
bin/rails test test/mcp*test.rb test/broadcast_approval_test.rb test/broadcast_approval_access_test.rb test/public_request_limit_test.rb test/log_privacy_test.rb test/draft_proposals_test.rb --seed 46238
```

### Check the scheduling tool before calling it

When `tools/list` includes `schedule_broadcast`, read its description and the `approval_id` field under `inputSchema.properties`. Use the positive integer from the [approved request in the application](#find-the-ids-for-a-saved-broadcast). The number returned at submission identifies a pending request. Wait for a person to approve it.

The schema requires the workspace and broadcast IDs to make a call. **A successful schedule also requires the matching approval ID.** This distinction lets existing clients receive a specific refusal. Without a segment, review the frozen list first. Missing confirmation returns `confirmation_required`. With `confirm_all_contacts: true` but no approval ID, expect `approval_required`. Neither response changes the schedule. If the time has arrived and no schedule was saved, ask a person to review it in the application.

With isolated storage and compiled assets, run the following checks.

```sh
bin/rails test test/mcp*test.rb --seed 61279
bundle exec bin/test-mcp-host --grants
bundle exec bin/test-mcp-host --schedules
```

The [grant matrix](#compare-discovery-with-effective-permissions) checks that editors with scheduling access see the ID guidance. Switching to viewer hides the tool and returning to editor restores it. The schedule check covers approval, registration and withdrawal. For independent clients, inspect the tool after connecting with scheduling alone and again after restoring editor access. Check for a positive integer ID, a boolean confirmation field and `additionalProperties: false`. The annotations should have `readOnlyHint: false` and `destructiveHint: true`.

### Check callable tools for one token

On the save page or under **MCP access → My active tokens**, expand **Available tools**. Match the method names to the client you connected. Refresh the page after a role change. The client may discover both default methods even when the token can use only one. Each request still needs the right workspace, permissions and inputs.

| When access is effective | Methods shown |
|---|---|
| Counts | `workspace_summary` |
| Draft suggestions | `suggest_email_draft` |
| Submission | `preview_broadcast_approval` and `request_broadcast_approval` |
| Scheduling | `schedule_broadcast` |

For example, a write-only OAuth grant with scheduling has two methods. If the member becomes a viewer, the count drops to zero. A restored review hides the submission and scheduling methods even for a member who originally selected both. No method can approve a broadcast.

With compiled test assets and isolated storage, run `bin/rails test test/draft_proposals_test.rb test/mcp_oauth_test.rb test/mcp_broadcast_test.rb test/workspace_guide_test.rb test/mcp_consent_test.rb test/mcp_choice_migration_test.rb`. Run `bundle exec bin/test-browser-s0` separately with `--assistant`, `--mcp-consent` and `--restored-access`. Use the keyboard to expand the list. Check method names, the translated descriptions and page width. Keep the one-time value out of screenshots.

On 2026-12-17, nine checks failed on the previous screens. After the change, all 59 focused tests passed with 1,520 assertions. Chromium verified personal grants at issuance and on return, a submission-only optional choice in OAuth, and the two default methods on a restored review. English and Chinese pages fit at 320 pixels. The source suite passed with 400 tests and 8,516 assertions, including log checks for 195 synthetic values in 26 categories. This check did not rebuild an installer.

### Identify a grant before revoking it

Open **MCP access** in the intended workspace. Find the token number and compare the source, issue time, expiry and permissions. Both times use UTC. A personal token shows the same times when you first save it and when you return to the list. OAuth entries show the name provided by the app. Names can repeat. Use the number and times to distinguish two grants for the same app. Keep token values out of messages and screenshots.

During [restore review](#review-mcp-access-on-a-restored-copy), the page warns that hidden OAuth grants can work again after review if OAuth is enabled. Check revocations since the snapshot on the original instance before switching. A hidden entry gives no evidence of revocation.

Use disposable storage and compiled test assets. Run the following checks with the local SDK and browser dependencies installed.

```sh
bin/rails test test/mcp_oauth_test.rb test/draft_proposals_test.rb
bundle exec bin/test-browser-s0 --assistant
bundle exec bin/test-browser-s0 --restored-access
bundle exec bin/test-mcp-host --python-browser
bundle exec bin/test-mcp-host --grants
bundle exec bin/test-mcp-host --team-browser
```

On 2026-12-18 two checks failed before the changes. The focused suite passed with 31 tests and 915 assertions. Chromium compared both times on creation and return in English and Chinese. The restored list showed the warning in both languages at widths from 320 to 1280 pixels. The Python SDK check distinguished a personal token from a native app grant after a role change. All twelve grant combinations passed. The full suite passed with 424 tests and 8,969 assertions, including a log check for 212 synthetic values in 26 categories. These results cover source with synthetic accounts. They do not establish a production cutover.

### Review MCP access on a restored copy

Use **MCP access** in the workspace you are reviewing. During restore review, a personal token can still read counts and, if permitted, suggest drafts. The list hides native OAuth grants and the server refuses their requests. Personal grants for submission or scheduling appear as unavailable. Revoking a token on this copy affects only this copy. To remove access on the original instance, use the original instance's MCP page. [Check existing schedules separately](#check-saved-schedules-after-revoking-access).

During review you can [return to waiting schedules and outstanding delivery reports](UPGRADE_DRILL.md#review-access-and-outstanding-work-together) even when your list is empty. Check each workspace separately.

A dispatch pause alone leaves native access available when configured. Before ending review, [check for later revocations and role changes](UPGRADE_DRILL.md#check-oauth-decisions-after-a-snapshot). An unexpired grant in the snapshot can become usable again when review ends.

On 2026-12-18 the first check found no distinction between the two kinds of access in the warning. With the updated English and Chinese text, 70 focused tests passed with 1,713 assertions. The full suite passed 421 tests with 8,841 assertions. The OAuth integration test verified rejection of tool listing, counts and suggestions with the native credential during review. The personal token retained only counts and suggestions. With the dispatch pause still set, both retained their original five methods after review. Chromium passed `--restored-access`, `--assistant` and `--mcp-consent`.

To reproduce with synthetic data, use the [isolated test setup](../../RE_ENTRY.md) and compiled browser assets. Run `bin/rails test test/draft_proposals_test.rb test/mcp_oauth_test.rb test/mcp_broadcast_test.rb test/workspace_guide_test.rb test/mcp_consent_test.rb`. Then run `bundle exec bin/test-browser-s0 --restored-access`. The browser fixture starts with a personal grant in a temporary database, pauses dispatch and enters review mode. It never submits the token form or revokes the grant. Check the English and Chinese explanation, both unavailable states, the empty waiting list link and widths from 320 to 1280 pixels. The integration test also compares ordinary paused access with review mode.

On 2026-12-17 the initial page check reproduced the ordinary dispatch guidance on a review copy. The focused suite passed 55 tests and 1,454 assertions. The full Rails run passed 400 tests and 8,483 assertions. Chromium passed `--restored-access`, `--workspace-guide`, `--assistant` and `--mcp-consent`. This evidence covers the source checkout. Test a newly built archive separately.

### Check saved schedules after revoking access

If you belong to more than one workspace, select the workspace you authorized on the home page. Choosing a workspace in the OAuth form does not switch the website to that workspace.

Revoking a personal token or an app from **MCP access** leaves saved schedules in place. Eligible broadcasts may still start when due. Choose **Review saved broadcast schedules** in the confirmation or return to **MCP access** later. The link opens the same workspace even after the last grant expires, you revoke it or your role changes. You do not need a new token.

The guide lists approved broadcasts with saved schedules, including those saved by other members. Check the UTC times and open the approval records. If a schedule shows **Independent approval missing**, [check the current reviewer requirement](UPGRADE_DRILL.md#check-saved-schedules-against-the-current-review-rule) before resuming dispatch. If the request is missing, open **Review history** below the list. Match the request number and scheduled UTC time. A reviewer can withdraw approval while a broadcast is still waiting. If work has started, check the delivery report with the operator. An empty list alone cannot tell you whether anything went out. Keep dispatch paused for rehearsals.

In an isolated instance, run `bin/rails test test/workspace_guide_test.rb test/mcp_oauth_test.rb` and the compiled browser checks `bundle exec bin/test-browser-s0 --assistant` and `bundle exec bin/test-browser-s0 --workspace-guide`. Check both a personal token after a role change and a scheduling app revoked from the workspace. Check a counts-only token and a suggestion-only app separately. After the confirmation, expect one link and no revocation warning if no scheduling grants remain. On a [restored copy](UPGRADE_DRILL.md#check-sessions-and-waiting-broadcasts-before-reopening) keep the separate warning about the original instance.

WORK-20261228-04 · Two tests reproduced the missing link after personal revocation and OAuth expiry. On Cloud Linux amd64 with Ruby 4.0.10 and seed 61229, both files passed 40 tests and 1,575 assertions. The full suite passed 699 tests and 15,670 assertions. Chromium passed both checks and `--restored-access`. The [keyboard checks](#withdraw-access-and-approval-by-keyboard) used synthetic accounts and paused dispatch.

On 2026-12-17 two regression checks first reproduced the missing guidance. After the change, the original schedule and another workspace's schedule survived revocation. Only the current workspace's request appeared in its guide. The tests recorded no new delivery or attempt. Chromium followed both language links by keyboard at 320 pixels, including the empty state. The full suite passed 399 tests and 8,455 assertions. The log check covered 195 synthetic values. The checks used synthetic data and local services.

### Check native client registration in the application

The main Rails host can now register a public MCP client in a disposable instance. Registration stores the issuer, display name, supported scopes and exact callback list. A client ID gives no user, workspace, token or tool access. Existing workspace tokens continue to work. The host advertises the native authorization-code flow only at its configured issuer. The separate S0 fixture still uses probe tools.

Keep `RELAYMILL_MCP_ORIGIN` unset on existing instances. For an isolated test use the exact origin with no trailing slash, for example `http://127.0.0.1:43211`. The request origin must match. Only HTTPS and the IPv4 loopback HTTP exception qualify. This setting is separate from `RELAYMILL_MCP_HOST`, which controls the MCP transport. Use a separate issuer per installation. Register only against a disposable test database.

Send a JSON object to `POST /oauth/register`. The current native profile accepts one to eight distinct HTTP callback URLs on 127.0.0.1, a public authorization-code client and the `code` response type. No credentials are required or returned. The default requested scope is `mcp:read`. The only additional supported scope is `mcp:write`. The app limits the body to 16 KiB and registration to 12 requests per minute per IP. Do not use a personal email address, token or other private value in a client name or URL.

Run `bin/rails test test/mcp_registration_test.rb test/public_request_limit_test.rb test/draft_proposals_test.rb` with built assets and isolated test storage. Check creation, no account or grant side effects, exact issuer handling, callback validation, malformed metadata, rate limits and existing workspace access. Rehearse migration down and up in a fresh disposable store with no registrations. With registered clients the down migration refuses to discard them. Retain the database and use the matching pre-upgrade backup for an independent rollback.

### Review a native app request

With native registration enabled, open the client's authorization request on the exact issuer. Sign in to RelayMill. Check the app name and local callback origin. The name comes from the app itself. Deny requests you did not start. The page lists the requested permissions. No workspace is selected for you. Select one membership explicitly or deny without selecting anything. A viewer may grant counts only. Suggestions require an editor or admin. Changing a role or removing a member before submission takes effect immediately. Only a person with approval rights can decide. Review both [optional broadcast choices](#choose-email-operations) before allowing access.

For the local protocol check, use `GET /oauth/authorize` with the public client ID, exact registered callback, response type `code`, resource equal to the issuer plus `/mcp`, requested registered scopes, a fresh state and an S256 challenge. Keep the verifier in the client. The server retains one pending consent per browser session for five minutes. The same signed-in session must submit the form. The callback includes the issuer, the original state and either an authorization code or `access_denied`. A code alone gives no access. A successful exchange creates a 15-minute token with no refresh token. Restored review instances disable the native OAuth flow.

Run `bin/rails test test/mcp_consent_test.rb test/mcp_registration_test.rb test/log_privacy_test.rb test/identity_test.rb` with private test storage, then `bundle exec bin/test-browser-s0 --mcp-consent` with compiled assets and Chromium. The browser starts a second loopback listener on a temporary port, signs in, denies in English, grants in Chinese and checks four widths. Optional `RELAYMILL_SCREENSHOT_DIR` records only the synthetic consent screens. Never copy callback URLs or browser state into logs or support messages.

### Reconnect after an interrupted request

Review the request within five minutes. The 15 minutes of access start when the app exchanges the code. Keep only one request open in a browser session. Opening a second one replaces the first. Submitting an old form also clears the pending request, so the other tab may no longer work.

If RelayMill says the request is invalid, close all consent pages. If the page mentions workspace permissions, first check your role with the workspace administrator. Start a new connection in the original app, verify the local destination again and select only the permissions you need. A failed submission grants no new access. It does not revoke access already granted. Review existing grants under **MCP access**.

Run the [local consent tests](#review-a-native-app-request). The Rails tests advance the clock to five minutes, submit two overlapping requests, and change the editor role while a form is open. Check that the browser receives a non-cacheable explanation with HTTP 400 or 403 and no callback or new grant. Explicit JSON requests keep their previous responses. The Chromium check replaces a pending request before submission, reads the recovery instructions in both languages at 320, 390, 768 and 1280 pixels, then starts over. Confirm that neither optional permission is preselected and that only fresh decisions reach the local listener.

### Change workspaces before allowing access

Choose the workspace first. With JavaScript enabled, changing the workspace on the native consent page clears any checked email operations. The tool list updates immediately. If you still need submission or scheduling in the new workspace, select each one again. Returning to the first workspace leaves both unchecked. Always check the workspace and the selected operations before allowing access. Changing the selection does not revoke an existing grant.

In the isolated test checkout, build the assets with `RAILS_ENV=test bin/rails tailwindcss:build` and `RAILS_ENV=test bin/vite build`, then run `bundle exec bin/test-browser-s0 --mcp-consent`. The temporary operator belongs to two workspaces.

1. With both base scopes, select the first workspace and check both operations. Expand **Tools for this selection** and confirm five tools.
2. Move to the other workspace with the keyboard. Verify the reset message, two unchecked boxes and two base tools. Select scheduling alone. The message should clear and the preview should show three tools.
3. Move back to the first workspace. Check that both options cleared again. Select submission, return to the blank choice and check the base tools. No change should submit the form. In a write-only request the preview should return to one tool.
4. Deny in English. In Chinese select only submission in the first workspace. Verify the callback, the four available tools and revocation. Keep callback URLs and one-time values out of diagnostics.

WORK-20261221-05 passed in Chromium with both languages and widths of 320, 390, 768 and 1280 pixels. The original page retained the selections. The new page cleared them in both directions. The personal token and restored access checks passed separately. The local SDK exercised five personal and seven native grants with twelve role changes and revocations. The focused suite passed 68 tests and 1,702 assertions. The first browser run lacked the Tailwind build. The first Rails run lacked the [offline mail verifier dependencies](SMTP_QUALIFICATION.md#check-synthetic-dkim-on-loopback-smtp) in the temporary checkout. After adding them, the five verifier tests and 16 SMTP tests passed. A fresh Rails run with seed `26481` and offline SMTP checks enabled passed 482 tests and 10,532 assertions with no skips. Independent desktop clients remain unverified.

### Verify workspace choices in the offline image

Use a private Linux Docker engine, Node 24 and the Playwright Chromium installation for the locked frontend. Verify the [archive and both image IDs](LOCAL_PREVIEW.md#check-the-compiled-files-before-opening-an-offline-preview) before loading. With the current test scripts run `ruby test/upgrade/packaged_consent.rb "$APP_IMAGE_ID"`. Supply the full application image ID. The check uses disposable, disconnected containers and an offline browser. No service or client needs to be listening.

1. The first boot renders two native consent requests. Only the stripped pages and their own compiled application script and stylesheet go to Chromium. The browser checks the available tools in English and Chinese, selects both optional operations and switches workspaces with the keyboard. Both operations must clear and the preview must return to the two base tools.
2. In English, move back to the first workspace and choose scheduling alone. Expect three tools. In Chinese, stay in the second workspace and select submission alone. Expect four. The browser captures the workspace selection, the one operation and the decision from each form.
3. A second clean boot uses those selections with new sessions, dynamic registrations, consent requests and S256 exchanges. Verify each tool list, the bound membership, a count in the selected workspace and refusal in the other workspace. Both grants must be revoked at the end. There must be no approvals, delivery attempts or queued jobs.

WORK-20261221-07 reproduced retained choices in [the earlier image](LOCAL_PREVIEW.md#check-cache-policy-with-an-approved-schedule) at `61213ce317ab`. The image from `88e660bb0816` passed both paths. The two boots deliberately use fresh temporary credentials. This checks how the packaged interface and server interpret the same choices. A continuous browser session with an independent desktop client remains unverified.

WORK-20261221-09 repeated both image checks after separating the container setup from the consent assertions. The earlier page kept both operations. Both languages passed on `88e660bb0816`. The container probe still checks the storage directory, key file, dispatch pause and local origin before loading the application. The reusable assertions require a paused production build and an empty installation. Use the command above on disposable storage only. For the [direct SDK callback](#follow-an-sdk-redirect-through-chromium), use the source checkout.

### Complete one SDK callback through the packaged proxy

Use a disposable Linux Docker engine with the two full image IDs from the [verified offline build](#verify-workspace-choices-in-the-offline-image). Read them in application, proxy order from `deploy/local/images` in that kit. Install the [optional Python client](#check-a-second-sdk-with-native-oauth) and the locked Playwright with Chromium in a separate test checkout. Run `ruby test/upgrade/packaged_mcp.rb "$web" "$proxy"` from that checkout. Use ordinary Ruby outside the application bundle.

The check creates a fresh database, keys and socket in memory. The application has no network. Its proxy uses the kit's Caddyfile and publishes only on IPv4 loopback. The test verifies the local issuer certificate before opening Chromium. The SDK uses the temporary CA and a second loopback port for its callback. No system trust changes are required. Existing previews remain stopped.

1. Require one native registration, one sign-in, an explicit workspace choice, one S256 exchange and a 15-minute grant. The browser first selects both operations in Studio. It then changes to Gallery, verifies both choices cleared and selects submission alone.
2. The SDK should refuse the other workspace and keep a single suggestion after two identical requests in Gallery. The same connected client and the access page must agree when the member changes to viewer and back to editor. Scheduling must stay unavailable.
3. Check that revoking the Gallery grant preserves the separate personal token in Studio. Require paused dispatch with no approvals, jobs, attempts or deliveries. Check that the test containers, temporary socket volume and network have been removed.

WORK-20261222-01 passed twice on Linux amd64 using the application from `88e660bb0816` and its original proxy. The source checks `bundle exec bin/test-mcp-host --python` and `bundle exec bin/test-mcp-host --python-browser` also passed with the shared client. This exercise uses a test process inside the image and an official Python SDK. Independent desktop clients and production endpoints remain unverified.

### Check scheduling through the packaged proxy

Use the [same local proxy and browser setup](#complete-one-sdk-callback-through-the-packaged-proxy). Start each command with fresh test storage. Use all test files from this checkout together. The client and the in-image server exchange the requested choice through a private pipe.

```sh
ruby test/upgrade/packaged_mcp.rb "$web" "$proxy"
ruby test/upgrade/packaged_mcp.rb --schedule "$web" "$proxy"
```

The first command checks submission alone. The second checks [scheduling alone](#check-scheduling-alone-in-one-sdk-session). Require one registration and exchange per run. Compare the selected operation on the code, OAuth grant and local record. Verify the same operation returns after the role change and the other operation stays unavailable. The SDK only reads counts and suggests a draft. Keep the application disconnected and dispatch paused.

WORK-20261222-04 used the Linux amd64 application from `f97d993148da` and its matching proxy. Two submission-only runs with the earlier test checkout `bc5f62f0809a` passed. Both commands above passed with the updated test files on the same image. Each run left one unconfirmed suggestion in the chosen workspace. The personal grant survived application revocation. No approval, job, attempt or delivery was created. Temporary containers, socket volumes and networks were removed. This checks the packaged application with the Python SDK and Chromium on loopback.

### Submit and schedule through the packaged proxy

Follow the [isolated proxy setup](#complete-one-sdk-callback-through-the-packaged-proxy). Use the test files together from this checkout. Keep both image IDs fixed and give each command fresh storage.

```sh
ruby test/upgrade/packaged_mcp.rb --team "$web" "$proxy"
ruby test/upgrade/packaged_mcp.rb "$web" "$proxy"
ruby test/upgrade/packaged_mcp.rb --schedule "$web" "$proxy"
```

The first command exercises the [two-client workflow](#submit-and-schedule-with-two-independent-sdk-clients). An author grants only submission. A second editor grants only scheduling to a different application. Check both registrations, browser choices and S256 exchanges against their workspace and user. A third member approves by keyboard in a separate browser session. The SDK cannot approve. A pending request cannot be scheduled, and a separate overdue request needs human review.

After the scheduling client confirms, read the saved approval again. Require one transition and three distinct actors. Check the original UTC time and eligibility at that time. Revoking the scheduler's grant in the browser leaves the author's grant and the schedule intact. When the reviewer withdraws approval, the schedule loses eligibility and the decision history remains. Keep dispatch paused and require zero jobs, delivery attempts and deliveries. The other two commands repeat the [individual choices](#check-scheduling-through-the-packaged-proxy) without submitting or scheduling.

WORK-20261225-01 · Cloud Linux amd64, Ruby 4.0.10, Python MCP SDK 1.29.0 and Chromium. All three commands passed on the application from `7695f2daf4ba88cdb24347ba291a99bfa194e60f` and its proxy. The initial team check stopped with a stale in-memory approval. The corrected check reads the committed row at each step. Six source checks also passed with `bundle exec bin/test-mcp-host` using `--python-team-browser`, `--python-segment-browser`, `--team-browser`, `--python-browser`, `--python-browser-schedule` and `--python-reconnect-browser` separately. All callbacks were local. A desktop client and live delivery remain unverified.

### Revisit a withdrawn request through the packaged proxy

Use the [isolated proxy setup](#complete-one-sdk-callback-through-the-packaged-proxy) with the Python SDK, Playwright and Chromium. Use an image with the [saved schedules link](#check-saved-schedules-after-revoking-access) and take all test files from the same checkout. Set `web` and `proxy` to the verified application and proxy image IDs. Run outside Bundler with synthetic accounts, fresh storage and dispatch paused.

```sh
ruby test/upgrade/packaged_mcp.rb --team-revisit "$web" "$proxy"
```

1. After the [two clients and a separate reviewer](#submit-and-schedule-through-the-packaged-proxy) save one schedule, revoke the scheduler’s grant. At 390 CSS pixels, reload **MCP access**. With no active tokens, **Review saved broadcast schedules** should still open the same link. Match the request number and UTC time. The request remains eligible at that time.
2. Have the reviewer withdraw approval. Sign in again as the scheduler at 320 CSS pixels. From **MCP access**, open the empty schedule list and follow **Review history**. Expect the same request number and UTC time, a withdrawn decision and no control to revoke approval again.
3. After sign-in the history check must use only GET requests. Confirm the approval record stayed unchanged during the visit, the request is no longer eligible and the author’s grant remains active. Check for zero jobs, attempts and deliveries. Verify cleanup of both containers, the network and the temporary volume.

The fourth output line must read `PASS scheduler reloaded saved schedules and revisited the withdrawn request without changes`. The original `--team` mode still checks the link in the revocation notice and omits this extra visit.

WORK-20261228-05 · Cloud Linux amd64, Ruby 4.0.10 and Chromium. The command passed on the Core image built from `74c0a71bd4cd8a1ba49ac8168e344f3dc146528e`. The other nine modes also passed with fresh storage on the same image pair, covering [Python](#submit-and-schedule-through-the-packaged-proxy), [TypeScript](#use-the-typescript-sdk-through-the-packaged-proxy) and [reconnection](#decline-scheduling-and-reconnect-through-the-packaged-proxy). The callbacks stayed on loopback. Independent desktop clients, public HTTPS and live delivery remain unverified.

### Use the TypeScript SDK through the packaged proxy

Start with the [disposable proxy, Python SDK and Chromium](#complete-one-sdk-callback-through-the-packaged-proxy). Set `web` and `proxy` to the verified local image IDs. Use Node 24.5 or newer for the optional HTTPS client. Install the locked dependencies before starting the local checks. Keep the client, server and browser files from one test checkout together.

```sh
npm ci --prefix tools/verify-mcp --ignore-scripts --no-audit --no-fund
ruby test/upgrade/packaged_mcp.rb --node-submit "$web" "$proxy"
ruby test/upgrade/packaged_mcp.rb --node-schedule "$web" "$proxy"
ruby test/upgrade/packaged_mcp.rb --node-author "$web" "$proxy"
ruby test/upgrade/packaged_mcp.rb --node-scheduler "$web" "$proxy"
```

The test verifies the proxy certificate for `localhost`. It passes the temporary issuer over a private pipe. Only the Node client process uses this trust setting. Keep the system trust store unchanged. Leave hostname verification enabled.

1. In the first two runs, grant only the requested operation in Gallery. Reconnect with the same grant. A repeated suggestion must keep its original ID. Check the viewer and editor tools in the browser, then revoke access and verify the separate personal grant.
2. In the last two runs, give the selected role to the TypeScript SDK and the other role to the Python SDK. Check the registered client name on each grant. Require a third person to approve by keyboard. Keep the overdue example under human review. Confirm one future schedule, then revoke access and withdraw approval separately.
3. Repeat the [three Python checks](#submit-and-schedule-through-the-packaged-proxy) on the same images. Use a fresh instance each time. Require paused dispatch and verify that the original Docker inventory returns after cleanup.

WORK-20261226-09 · Linux amd64, Ruby 4.0.10, Node 24.22.3, TypeScript SDK 1.32.3, Python SDK 1.29.0 and Chromium. All seven commands passed on the Core image built from `e0902725fb8131a5db0a567f7bf1cb111dbfa685` with its original proxy. The 28 output lines in command order, including final newlines, had SHA-256 `7cb6ab19b3562eb8fadb4676630c1683a23c80237afee1a4c0c9bcaaedf9d753`. The ten source host checks passed, including both client assignments with a changed segment. The Rails suite passed 675 tests and 14,685 assertions. These tests cover synthetic loopback clients. Real desktop interoperability and delivery remain unverified.

### Decline scheduling and reconnect through the packaged proxy

Use the [verified offline image pair](#verify-workspace-choices-in-the-offline-image) with [the two SDKs and Chromium](#use-the-typescript-sdk-through-the-packaged-proxy) on a disposable Linux host. Use a clean test checkout containing these options. Keep the original images and system trust store unchanged.

```sh
ruby test/upgrade/packaged_mcp.rb --python-reconnect "$web" "$proxy"
ruby test/upgrade/packaged_mcp.rb --node-reconnect "$web" "$proxy"
```

1. In each run the SDK listens on its own loopback port. Chromium selects scheduling alone and declines. Before the SDK can reconnect, the application checks for one registered client, no code, no OAuth token and no suggestion. The separate Studio personal grant must still work.
2. A second connect action keeps the client and callback address. Require new state and an S256 challenge different from the first one. A fresh browser session must start with no workspace and both operations unchecked. Grant submission alone in Gallery.
3. Require two decisions and one exchange. Verify one suggestion, role changes, revocation and the original personal grant. Dispatch stays paused. Expect no approvals, queued jobs, attempts or deliveries. Check that both temporary hosts, their network and volume are gone after each run.

WORK-20261226-17 · Cloud Linux amd64, Ruby 4.0.10, Python MCP SDK 1.29.0, Node 24.22.3, TypeScript SDK 1.32.3 and Chromium. Both commands passed with the image built from `ea463a0ab32cbd245c4991e796fd15740bf65ea8` and its original proxy. The commands above produced nine lines in order, including final newlines, with SHA-256 `f85dabf7265777cb7039b5fa7779919b608e90989b58afea893886f4e87c9abb`. The earlier test launcher rejected both options. The separate source checks also passed. Third-party desktop clients and public HTTPS remain open.

### Check native OAuth with the host tools

The protected resource is the exact issuer plus `/mcp`. Its bearer challenge links to `/.well-known/oauth-protected-resource/mcp`. Follow the advertised authorization server to `/.well-known/oauth-authorization-server`. Both documents require the configured origin. Keep the origin unset on other installations. The test profile accepts an IPv4 loopback client with no client secret. No third-party desktop integration or managed redirect service has been qualified.

After approval, the client checks the returned issuer and state. It posts the authorization code, S256 verifier, client ID, exact redirect URI, grant type `authorization_code` and the same resource as a URL-encoded form to `/oauth/token`. Keep the result in protected client storage. Never paste these values into a URL, a command argument or the application log. Exchange and revocation accept form bodies up to 8 KiB. Authorization, exchange and revocation each have a separate limit of 60 requests per minute per IP.

- `mcp:read` permits counts. `mcp:write` permits personal draft suggestions. A write-only grant cannot read counts. Neither scope by itself allows a submission or a schedule. Membership and role restrictions still apply. Save any intended suggestion before its credential expires or is revoked.
- Revoke from **MCP access** in the selected workspace. The list shows the app's self-reported name, effective permissions and expiration. A native client can also submit its own client ID and token to `/oauth/revoke`. Deleting and rejoining the workspace cannot restore an earlier grant.
- Before upgrading, retain a verified backup and the original application and keys. A down migration will refuse to discard linked token history. For rollback use a separate instance with matching pre-upgrade data. Keep native OAuth disabled on restore copies. [Reconcile decisions made after the snapshot](UPGRADE_DRILL.md#check-oauth-decisions-after-a-snapshot) before restoring access.

Run `bin/rails test test/mcp_oauth_test.rb test/mcp_consent_test.rb` with disposable storage. Then run `bundle exec bin/test-mcp-host`, `bundle exec bin/test-browser-s0 --mcp-consent` and `bundle exec bin/test-browser-s0 --assistant`. The first command after the Rails tests starts the real host on ephemeral loopback and uses the locked Ruby SDK. It exercises the two default tools, different memberships for personal and OAuth credentials, discovery, registration, S256, repeat submissions and workspace isolation. Consent uses an in-process browser in that check. Chromium separately verifies the local return, exchange, proposal and member revocation. No live model or delivery service is involved.

### Check a second SDK with native OAuth

Use an isolated local test checkout with the locked Ruby bundle, prepared assets and a Unix socket pair. For this optional check, put a Python environment containing `mcp==1.29.0` on `PATH`. Verify it with `python3 -I -B -c 'import importlib.metadata as m; print(m.version("mcp"))'`. The application does not require Python. Run the following from the repository root.

```sh
bundle exec bin/test-mcp-host --python
```

1. The test host binds an ephemeral IPv4 loopback port and pauses dispatch. The Ruby client checks a personal credential in the first workspace. The official Python client starts at the protected resource, completes discovery, registers a public native app and requests both base scopes. The Ruby harness handles sign-in, consent for the second workspace and the callback in process. It leaves both optional operations unchecked. The callback travels over a private socket. The Python client keeps registration and tokens in memory.
2. Require a successful S256 exchange without a refresh token and protocol `2025-11-25`. Expect only `workspace_summary` and `suggest_email_draft`. Check empty counts, denial of both tools in the other workspace and one proposal after two matching requests. Verify no broadcast, approval or delivery. Stop the listener before the separate snapshot and revocation check.
3. On 2026-12-17 three fresh runs passed on Linux amd64 with Python 3.12.14 and HTTPX 0.28.1. Each log check covered four synthetic values across three categories. The initial test bridge read the callback too early on a nonblocking socket. A bounded wait fixed the fixture. The default Ruby SDK run, `--schedules` and `--concurrent` also passed. This covers the SDK and an in-process consent form. Desktop integration and a deployed issuer still need independent verification.

For the [focused Rails tests](#check-simultaneous-submission-and-scheduling-requests), use a fresh test database and let the tests set the dispatch state. An inherited pause initially hid the two external-material forms expected by the draft tests. With the same seed (42734) and the normal test environment, all 51 tests and 1,228 assertions passed. The log check covered 147 synthetic values across seven categories. Leave deployed instances and the SDK harness paused during rehearsals.

### Reconnect the TypeScript SDK with the original grant

Use a disposable Core checkout with the locked Ruby bundle, prepared test assets, Node 22.12 or later and a Unix socket pair. Install this optional test client in its own directory. Keep the application dependencies unchanged.

```sh
npm ci --prefix tools/verify-mcp --ignore-scripts --no-audit --no-fund
bundle exec bin/test-mcp-host --node
```

1. Start with an empty test store. The command pauses dispatch and starts the Rails host on IPv4 loopback. The official TypeScript SDK discovers the protected resource and authorization server, registers a public client and starts S256 authorization. The in-process form chooses the second workspace and leaves both broadcast operations off. The harness checks the issuer and relays the callback through a private socket. The client checks state and performs the exchange.
2. Open two SDK connections in sequence with the same grant. Each lists only `workspace_summary` and `suggest_email_draft`, sees empty counts in the selected workspace and gets a refusal for both calls in the other workspace. Repeat the original draft request after reconnecting. Both responses must identify the same suggestion. Expect one registration, one exchange, one suggestion for this grant and a separate suggestion for the personal credential.
3. Verify zero jobs, approvals, deliveries and attempts. After stopping the host, check that an older isolated snapshot holds the native grant and its suggestion until the later revocation is applied. Use the [Chromium check](#follow-an-sdk-redirect-through-chromium) for an actual loopback redirect.

WORK-20261226-01 · Linux amd64, Node 24.22.3, TypeScript SDK 1.32.3, protocol `2025-11-25`. Two new stores passed after fixing the client shutdown to close the private socket after the last write. Each log check covered four synthetic values in three categories. The Ruby and Python clients, twelve grant combinations and explicit scheduling also passed. The six `test/mcp*_test.rb` files and `test/log_privacy_test.rb` passed 100 tests and 3,074 assertions with seed 71326. This covers the source host. Packaged and desktop TypeScript clients remain open.

### Follow the TypeScript SDK redirect through Chromium

Use the same [optional Node installation](#reconnect-the-typescript-sdk-with-the-original-grant), built test assets and Playwright Chromium. Run each command twice on the source host. Each run creates a new store and binds the application and the client callback to separate ephemeral IPv4 loopback ports.

```sh
bundle exec bin/test-mcp-host --node-browser
bundle exec bin/test-mcp-host --node-browser-schedule
```

1. In Chromium, verify the name **Local Node SDK** and the exact callback origin. Check that both boxes are clear. Select both in Studio and change the workspace to Gallery. Both choices must clear. Select only submission in the first command and only scheduling in the second.
2. Let the client receive the redirect directly. It checks the issuer and state before the S256 exchange. Reconnect with the same grant. Verify counts, the original draft suggestion and both cross-workspace refusals. Confirm the chosen tools in the application and SDK. Neither command invokes submission or scheduling.
3. Keep the second connection open through an editor to viewer to editor role change. A viewer can still count records. Discovery retains the two legacy names, but repeating the draft request must return HTTP 403. The SDK proposes another authorization for `mcp:write`. The test client declines it without opening a second consent page. Check that the original grant and suggestion return with the editor role and that only the initial operation is available.
4. Require one registration, one consent decision and one exchange. Compare the personal grant separately. Check zero approvals, jobs, attempts and deliveries. Stop the host before reviewing the isolated snapshot.

WORK-20261226-02 · Cloud Linux amd64, Ruby 4.0.10, Node 24.22.3, TypeScript SDK 1.32.3. The first browser run exposed the second authorization request after the role change. The updated client checks that request and stops there. Both choices passed twice, with four synthetic values checked against the log per run. The Python consent, scheduling and decline workflows, Ruby client, grant combinations and explicit scheduling also passed. The six MCP test files and log privacy test passed 100 tests and 3,074 assertions. Desktop and packaged TypeScript clients remain open.

### Follow an SDK redirect through Chromium

Use the [Python client environment](#check-a-second-sdk-with-native-oauth) with the locked Playwright dependency, Chromium and prepared assets. Run `bundle exec bin/test-mcp-host --python-browser` from Core. Use an isolated test checkout. The host and the Python client each choose a separate temporary IPv4 loopback port. The client owns the callback listener. Chromium receives the test inputs through a private pipe and starts signed out. Do not enable browser traces, screenshots or request logging.

1. Require discovery and registration by the official Python SDK. Follow its S256 request through login and back to consent. Check the application name, local callback origin, blank workspace selection and two unchecked choices. In Studio select submission and scheduling. Expect five tools. Change to Gallery without leaving the form. Require two empty boxes, the reset message and just the two base tools. Select submission again, check that the message clears and confirm four tools before allowing access.
2. The browser must return directly to the Python listener. Check the issuer and original state before exchanging the code. Require a 15-minute grant for the selected membership, no refresh token and exactly four tools. These are counts, draft suggestions, approval preview and submission. The fixture only reads counts and proposes copy. It never submits a broadcast.
3. Verify a single proposal for repeated matching inputs, denial in the other workspace and no schedule, approval, job or delivery. Stop the listeners and check that the isolated snapshot keeps the older OAuth grant inactive until the later revocation is reconciled.

On 2026-12-17 three fresh Linux amd64 runs passed using Python 3.12.14 and MCP 1.29.0. The Rails log check covered four generated values in three categories each time. The in-process Python check, Ruby SDK, scheduling and concurrent checks also passed. This verifies a native SDK using Chromium. Third-party desktop applications and a deployed issuer still need separate checks.

WORK-20261221-08 repeated this check on 2026-12-21 with the same SDK and Python versions. The earlier application passed when the browser went straight to Gallery. It kept both Studio selections after a switch and failed the new check. Three fresh runs with the updated application passed through discovery, a single registration and exchange, the direct callback, role changes and the isolated restoration check. Each log check covered four synthetic values in three categories. The separate in-process Python flow still listed only the two default tools. This check uses the source checkout. The [offline image check](#verify-workspace-choices-in-the-offline-image) uses separate boots.

### Decline and reconnect in one SDK process

Use the [Python SDK environment](#check-a-second-sdk-with-native-oauth), built test assets and Chromium. Run `bundle exec bin/test-mcp-host --python-reconnect-browser` in a disposable source checkout.

1. The app starts a loopback listener and makes its first request through the SDK’s OAuth provider. In Chromium, choose the second workspace and select scheduling, then deny the request. The listener must receive the refusal with the original state and issuer. Check that the provider stops without a code exchange and the workspace has no new grant.
2. The fixture simulates a new user action over a private pipe. The same process keeps its in-memory registration and listener. Check that the new request uses a fresh state and S256 challenge. The second browser starts with no workspace or optional permissions selected. Choose the second workspace and allow submission only.
3. Check one registration, two decisions and one exchange. The SDK lists submission and preview, with no scheduling tool. Repeat the role and restoration checks. Require no approvals, deliveries or jobs.

Two independent runs passed on Cloud Linux amd64 with Python MCP 1.29.0. The client and both browser sessions use synthetic data. A third-party desktop app still needs its own compatibility check.

### Decline scheduling and reconnect with the TypeScript SDK

Use the [isolated TypeScript client](#reconnect-the-typescript-sdk-with-the-original-grant), Chromium and compiled test assets. Run `bundle exec bin/test-mcp-host --node-reconnect-browser` twice. Each run uses a fresh test database and pauses dispatch.

1. In Gallery, select scheduling and deny access. The SDK listener checks the issuer, state and `access_denied` response. The host checks that there is one registered application, no authorization code, no OAuth access token and no grant for Gallery.
2. Wait for a separate connect action over the private pipe. The same process keeps its registration and callback port. Both state and the S256 challenge must change. Chromium starts signed out. Check for a blank workspace and two unchecked options, then allow submission alone in Gallery.
3. Expect one registration, two decisions and one code exchange. Check the four tools, including approval preview and submission. The scheduling tool stays absent. Repeat the viewer, editor, personal access and [restoration checks](#decline-and-reconnect-in-one-sdk-process). Require one Gallery suggestion and zero approvals, jobs, attempts or deliveries.

WORK-20261226-15 · Cloud Linux amd64, Ruby 4.0.10, Node 24.22.3 and TypeScript SDK 1.32.3. The previous host declined the new command. Both runs passed with five synthetic values checked against the Rails log in each run. Python 1.29.0 passed the same refusal flow. Node also passed the default, submission, scheduling and both mixed team checks. With isolated storage, `bin/rails test test/mcp*_test.rb test/log_privacy_test.rb --seed 49547` passed 100 tests and 3,074 assertions. The full Rails suite at the same seed passed 678 tests and 14,709 assertions. This exercises the source host on loopback. Packaged refusal and third-party desktop apps remain unverified.

### Submit and schedule with two independent SDK clients

Use the [local Python client and Chromium setup](#follow-an-sdk-redirect-through-chromium). Run `bundle exec bin/test-mcp-host --python-team-browser` twice. Each run uses fresh test storage, paused dispatch and two separate Python SDK registrations on loopback. Temporary user and callback data stay in private pipes and memory.

1. An editor grants submission alone. In that same session the client previews one recipient and checks that a missing confirmation creates no request. Explicit confirmation creates one pending request. A repeat returns `review_active`.
2. A second editor grants scheduling alone. Before approval, the confirmed call returns `approval_required`. Both clients also check that the other workspace returns `unavailable`.
3. In distinct Chromium sessions, the author sees no approval action. A third synthetic member uses the Chinese review page to approve by keyboard. The scheduling client stays connected throughout.
4. A separate overdue control is approved through the test model. Scheduling it returns `human_review_required` and leaves it unscheduled. The future version approved in the browser still needs confirmation. Two confirmed replies correspond to a single recorded change, attributed to the second editor. Check for zero jobs, deliveries and attempts.

WORK-20261224-04 · Cloud Linux amd64, Ruby 4.0.10, Python 3.12.14, MCP 1.29.0 and Node 24.22.3. Both runs passed with seven synthetic log values checked per run. Also passed the default mode and `--python`, `--python-browser`, `--python-browser-schedule`, `--team-browser`, `--grants`, `--schedules` and `--concurrent`. Combining the new flag with `--python` returned usage only. The six MCP test files passed 96 tests and 2,962 assertions with seed 48249. This is a source test. Packaged callbacks still check optional tool discovery only. Desktop clients and live delivery remain separate checks.

### Switch the author and scheduler between SDKs

Install the [optional TypeScript client](#reconnect-the-typescript-sdk-with-the-original-grant) and [Python client](#check-a-second-sdk-with-native-oauth). Use Chromium and a disposable source host with built assets. Run each command twice. Each run starts with empty storage and dispatch paused.

| Author | Scheduler | All contacts | Changed segment |
|---|---|---|---|
| Node | Python | `bundle exec bin/test-mcp-host --node-author-browser` | `bundle exec bin/test-mcp-host --node-author-segment-browser` |
| Python | Node | `bundle exec bin/test-mcp-host --node-scheduler-browser` | `bundle exec bin/test-mcp-host --node-scheduler-segment-browser` |

1. Verify the application name and callback in each consent screen. Changing workspaces clears both optional boxes. Grant submission to the author and scheduling to the other editor. Check exactly one registration, consent and exchange per application. Both clients must reject the other workspace.
2. For all contacts, omit confirmation first and check that neither operation goes ahead. For a segment, [replace one reader](#replace-a-segment-member-between-sdk-previews) without changing its size. Only the new preview can be submitted. A repeat must leave one pending review.
3. Try scheduling before a decision. Only the third user approves in Chromium. A separate overdue control must return `human_review_required`. Submit the future schedule twice and check one transition, the approved UTC time and three distinct users.
4. [Revoke scheduler access, then withdraw approval](#check-saved-schedules-after-revoking-access). Only withdrawal removes the plan from the due list. Check that the author keeps access and that no jobs, attempts or deliveries exist.

WORK-20261226-03 · Cloud Linux amd64, Ruby 4.0.10, Node 24.22.3, TypeScript SDK 1.32.3, Python SDK 1.29.0. The original test expected one discovery read per endpoint from each client. The pinned Node client reads each endpoint twice. The revised check counts reads and verifies the ordered OAuth writes separately for each client. All eight mixed runs passed, with seven synthetic log values checked per run. Both Python team runs, the single-client checks, grant combinations and schedule checks also passed. The MCP and log privacy suite passed 100 tests and 3,074 assertions. Installed desktop and packaged TypeScript clients remain unverified.

### Replace a segment member between SDK previews

With the [same Python and browser setup](#submit-and-schedule-with-two-independent-sdk-clients), run `bundle exec bin/test-mcp-host --python-segment-browser` twice. Use a separate run of `--python-team-browser` for the unsegmented confirmation checks.

1. The first editor previews a one-person segment. The fixture moves that contact out of the segment and adds a different eligible reader without editing the draft. Submitting the first digest must return only `review_changed`. No approval should exist.
2. The second preview still counts one reader but returns a different digest. Neither preview returns the message or a contact identifier. Check that the text and structured responses agree. A separate decision to request review creates a single pending version.
3. The second editor still cannot schedule before approval. The reviewer approves in a separate browser session. Only the replacement contact, identity and address version may appear in the approved snapshot. Repeating the future schedule must register it once. The overdue control still requires a person.

WORK-20261224-11 · Cloud Linux amd64, Ruby 4.0.10, Python 3.12.14, MCP 1.29.0 and Chromium. Both segment runs and the unsegmented run passed, each with seven synthetic log values checked. The three other Python modes passed and combining the two team modes returned usage only. Six MCP test files passed 96 tests with 2,962 assertions and 223 synthetic log values checked. All team runs stayed paused with no jobs, deliveries or attempts. This source check does not exercise a desktop application or an installed package.

### Withdraw access and then approval

Revoking the scheduling app leaves an existing schedule in place. To stop that approved version, ask the reviewer to withdraw approval. Check the scheduled broadcasts and approval history in the workspace.

Run `bundle exec bin/test-mcp-host --python-team-browser` and `bundle exec bin/test-mcp-host --python-segment-browser` with the [two-client setup](#submit-and-schedule-with-two-independent-sdk-clients). After the browser approval and scheduling checks, use [separate browser sessions for both withdrawals](#withdraw-access-and-approval-by-keyboard).

1. Check the due list at the agreed UTC time without starting a worker. Revoke the scheduler's grant. Only the author's grant should remain active. The OAuth access token for scheduling should be revoked. The approval record should be unchanged and still due at that time.
2. Withdraw approval as the original reviewer. The request must leave the due list and keep its approval and scheduling history. The overdue control stays unscheduled. Check for zero jobs, deliveries and attempts.

WORK-20261224-15 · Cloud Linux amd64, Python MCP SDK 1.29.0. Two fresh runs per workflow passed the log check for seven synthetic values each. The separate `--concurrent` and `--team-browser` controls passed. All hosts used disposable source checkouts with dispatch paused.

### Withdraw access and approval by keyboard

Repeat each [two-client workflow](#withdraw-access-and-then-approval) twice with fresh synthetic storage. Keep dispatch paused. Record the saved UTC time before the first preview. Check it again on submission, after the browser decision, after both scheduling replies and after each withdrawal.

1. In the scheduler's session, open **MCP access**. The revoke button must refer to the warning that revoking a token does not cancel existing schedules. Revoke only this grant. Check the confirmation link. Reload the page, then use **Review saved broadcast schedules** to find the original request and time. The scheduler cannot withdraw approval.
2. In the reviewer's Chinese session, open **审批请求**, then **审批历史**. Find the same request and time. Choose **撤回批准**. Check for **已撤回** with the time still visible.
3. Check eligibility at the saved time before and after each action. The request stays due after the first action and leaves the due list after the second. Its actors, approval time and schedule record stay intact. The author's separate grant stays active.
4. Sign in as the scheduler in a fresh browser. Follow the same link to the empty list. Open **Review history** and match the withdrawn request and original UTC time. Expect only reads after sign-in and no approval action.

WORK-20261228-04 · On the source host, `--python-team-browser`, `--node-author-browser` and `--node-scheduler-browser` each passed twice with Python MCP 1.29.0, TypeScript SDK 1.32.3 and Chromium. The scheduler checked the waiting request at 390 pixels and found its history at 320 pixels. Seven synthetic log values checked per run. No jobs, deliveries or attempts. Installed versions and independent desktop clients require separate checks.

WORK-20261224-26 · Cloud Linux amd64, Python MCP SDK 1.29.0 and Chromium. Both workflows passed twice, each with seven synthetic log values checked. The separate `--team-browser` and `--concurrent` controls passed. Running `bin/rails test test/mcp*test.rb --seed 49265` passed 99 tests and 3,068 assertions with 237 synthetic log values checked. No delivery jobs, attempts or sends in the two-client workflows. This checks the source host. Installed images and desktop clients need separate evidence.

### Check scheduling alone in one SDK session

Use the same [test host, Chromium and Python SDK](#follow-an-sdk-redirect-through-chromium) with empty storage. Run `bundle exec bin/test-mcp-host --python-browser-schedule` twice. Start a fresh process for each run. Repeat with `--python-browser` to check submission alone.

Choose both operations in Studio, switch to Gallery and confirm both checkboxes clear. Choose only scheduling in Gallery. Compare the preview, the authorization code record, the 15-minute access grant and the local record for that membership. The SDK should list `workspace_summary`, `suggest_email_draft` and `schedule_broadcast`. Neither submission tool should appear. Use only counts and synthetic suggestions. Do not schedule a message.

Keep the same session open through the [two role changes](#follow-a-role-change-in-the-same-sdk-session). As a viewer, check that scheduling is temporarily unavailable and submission remains ungranted. The access page should show counts alone. The SDK still advertises its two default names for compatibility. After restoring the editor role, check the three original tools. Revoke the Gallery application. The personal Studio grant should still allow counts and suggestions without either optional permission. Compare the stopped copy before and after that revocation.

WORK-20261222-04 passed on 2026-12-22 in Cloud on Linux amd64. The earlier CLI rejected the new flag before boot. Two scheduling-only runs and one submission-only run passed with Chromium and Python MCP 1.29.0. Each used a single registration and exchange, checked four synthetic log values in three categories and left no approvals, broadcasts, attempts, jobs or deliveries. The Python and Ruby defaults and all twelve grant combinations also passed. The first Rails run inherited a global dispatch pause that hid the form in two material-source tests. With the suite controlling its own holds and external requests intercepted, all 91 MCP, draft and log checks passed with 2,493 assertions. The browser checks kept dispatch paused throughout. See [the packaged check](#check-scheduling-through-the-packaged-proxy) for the application image. Independent desktop applications remain unverified.

### Follow a role change in the same SDK session

Run [the Chromium callback check](#follow-an-sdk-redirect-through-chromium) with `bundle exec bin/test-mcp-host --python-browser`. Use an isolated source checkout with the updated [token list](#check-callable-tools-for-one-token). After the first suggestion the fixture keeps the SDK session open. It changes a synthetic Gallery member from editor to viewer and back. Each time, a fresh Chromium session opens **MCP access** in Studio, switches to Gallery and expands the app's tool list.

| Gallery role | SDK discovery | Available tools in Gallery | Personal token in Studio |
|---|---|---|---|
| Viewer | Two default names | Counts only, submission temporarily unavailable | Counts and suggestions |
| Editor again | Four names | Counts, suggestions, preview and submission | Counts and suggestions |

Require successful count calls in both roles. Keep the original grant, one registration, one exchange and no scheduling permission. Discovery still advertises the two default names for compatibility. The viewer's list excludes suggestions. The fixture does not ask the SDK to write as a viewer.

On 2026-12-17 three independent Linux amd64 runs passed with Python 3.12.14 and MCP 1.29.0. Each included the later isolated revocation check and a log check covering four generated values in three categories. Separate runs with `--python`, no flag, `--schedules` and `--concurrent` passed. No jobs or deliveries were created. These are test-host results. External desktop applications remain unverified.

### Choose email operations

Use **MCP access** for a new personal token or the app consent page for a new OAuth authorization. Older grants, outstanding authorization codes and unselected boxes keep the original permissions. To change access, revoke the earlier credential and create a new one. Client registration, callback parameters, code exchange and tool arguments cannot select either option.

| Selection | Additional tools | Required access |
|---|---|---|
| Neither | None | Counts and suggestions still follow the base access |
| Submit for review | `preview_broadcast_approval`, `request_broadcast_approval` | Read and write |
| Schedule | `schedule_broadcast` | Write |
| Both | All three | Read and write |

Both boxes start unchecked. Personal tokens require **Read counts and suggest drafts** to enable the boxes. A read-only OAuth request offers neither choice. A write-only request offers scheduling alone. The SDK lists and resolves tools for the current credential. Granting either choice requires an editor or administrator in the selected workspace. There is no tool for approval.

**A saved schedule can start delivery.** When dispatch is enabled, a worker can pick up a scheduled broadcast as soon as it is due. Revoking access blocks future calls but leaves [saved schedules](#check-saved-schedules-after-revoking-access) in place. To stop a waiting broadcast, give its request number and scheduled UTC time to a member who currently has approval rights in that workspace. Ask them to withdraw approval and [verify the result in history](#withdraw-access-and-approval-by-keyboard). If delivery has started, check the individual attempts. Withdrawal cannot recall an accepted message. Keep dispatch paused for all rehearsals.

### Find the IDs for a saved broadcast

1. Save the subject, body, sender and audience. On the draft, open **IDs for MCP review submission**. Copy the workspace and broadcast IDs into a connection with submission access. Editing the form hides the IDs until you save or reload. Only saved changes reach the tools.
2. Call `preview_broadcast_approval`. Check the current audience and message. Use that preview on the same connection for `request_broadcast_approval`. A person must decide in the application.
3. Open the approved request. **IDs for MCP scheduling** adds the approval ID. Check the connection’s scheduling permission and the saved time. Use `schedule_broadcast` for a new schedule only while that time is still in the future. If the time arrives before registration, a workspace editor or administrator must [review and confirm in the web application](../../RE_ENTRY.md#schedule-an-approved-contact-broadcast).

The two panels depend on separate grants for your current workspace. One of your connections may have a permission another lacks. Check the [tools for the selected connection](#check-callable-tools-for-one-token). If there is no segment, both operations require explicit confirmation of the entire selected audience. The IDs contain no such confirmation. Opening a panel never submits or schedules anything.

Submission IDs require a saved sender, subject, body and audience, with no current request awaiting review or already approved. A nonempty manual list still requires the live preview. Scheduling IDs require a matching approved version, a saved time and no recorded schedule. During restore review both panels stay hidden.

### Verify the saved broadcast IDs

Use an isolated test store with the [host dependencies](../../RE_ENTRY.md) and compiled test assets. Keep all delivery integrations disconnected. The host commands use synthetic data and temporary loopback listeners.

```sh
RAILS_ENV=test bin/rails db:prepare
bin/rails test test/mcp*test.rb test/broadcast_approval_test.rb test/broadcast_approval_access_test.rb test/log_privacy_test.rb test/draft_proposals_test.rb --seed 46238
bundle exec bin/test-mcp-host --team-browser
bundle exec bin/test-mcp-host --concurrent
bundle exec bin/test-mcp-host --grants
bundle exec bin/test-mcp-host --schedules
```

The three new integration cases first failed the draft cache check. After the change they passed 373 assertions. They used the displayed IDs with the existing tools, checked the independent confirmation at each step and kept the human reviewer distinct from the scheduler. The wider run passed 130 tests and 3,383 assertions, including those three cases. Check both languages, switched membership, changed role, expiry, revocation, failed edits, stale approval and restore review.

In Chromium, use the keyboard at 320 pixels to expand the author’s draft panel. Editing the subject must hide it and prompt a save. Reload to restore the saved subject without a write. The separate English author and Chinese reviewer sessions then checked the same request without scheduling access. The host checks covered concurrent submissions, separate scheduling access, 12 grant and role combinations and revocation. No delivery jobs or outbound messages were produced. This exercise uses the source checkout. Packaged clients and live delivery require separate checks.

### Check the IDs in the offline image

Use the [verified Core archive](LOCAL_PREVIEW.md#verify-the-reference-panel-build) and the matching application image. Run this check from the Core checkout containing WORK-20261223-02, with Ruby 4.0.10, Node 24, the locked dependencies, Chromium and a local Docker engine. The command takes the full loaded image ID. It needs no running installation.

```sh
ruby test/upgrade/packaged_reference.rb "$IMAGE_ID"
```

The container has a read-only root, temporary stores and no network. Dispatch stays paused and OAuth stays off. A synthetic editor with submission access can see the saved draft IDs. A second editor with scheduling access sees the third ID only after a separate reviewer approves the request. Check both languages, the full-list reminder and access after revocation. No schedule is recorded.

Offline Chromium receives only the panel examples and compiled assets. It expands each panel by keyboard at 320 pixels. Editing a blank replacement for the subject hides the draft IDs until reload. The [full form and tool checks](#verify-the-saved-broadcast-ids) run separately. This check never invokes a tool or contacts a provider.

### Check scheduling in the isolated MCP candidate

For the historical test-only registry see [the earlier host check](https://github.com/yorzi/relaymill/blob/f0c0d2c814de6e2a7fbda614cdc7ba73e5ac810d/docs/human/ASSISTED_DRAFTS.md#check-scheduling-in-the-isolated-mcp-candidate). The current checks use the application endpoint in a disposable instance.

Run these commands from the Core checkout with the locked dependencies. Use a fresh private `RELAYMILL_STORAGE_DIR` and unset database URL overrides for the Rails tests. The SDK commands create their own disposable stores and ephemeral loopback listener. They start no workers.

```sh
RAILS_ENV=test bin/rails db:prepare
bin/rails test test/mcp_broadcast_test.rb test/mcp_oauth_test.rb test/draft_proposals_test.rb test/broadcast_approval_test.rb test/broadcast_approval_access_test.rb test/review_events_test.rb
bundle exec bin/test-mcp-host
bundle exec bin/test-mcp-host --schedules
```

The first SDK run must list exactly the two existing tools. The second uses two fresh credentials with both choices, the official client and two workspaces. It exercises preview, submission, human review, scheduling and revocation under pause. The Rails suite separately checks all four combinations on both types of credential, including scope and role changes. With compiled assets run both browser checks above. Select scheduling alone on the English token form and submission alone on the Chinese consent screen. Verify each resulting permission in the active list and revoke it.

1. Run `preview_broadcast_approval` with the matching `workspace_id` and `broadcast_id`. This uses the saved draft and the same validation and audience selection as the web form. The response contains a count, whether explicit confirmation is required and a review digest. It cannot supply an address, subject, body, sender or contact list. Missing consent, incomplete settings or an empty selection produce `review_unavailable`.
2. Use the same credential and draft with `request_broadcast_approval`. Include the returned `review_digest` and explicitly confirm an unsegmented list. The operation creates one pending request for a person to decide. An active decision or request blocks replacement with `review_active`. A changed draft, sender, audience or intervening review can invalidate the digest with `review_changed`. Preview again. A review digest carries no independent authority.
3. An authorized reviewer must decide in the application. There is no approval tool. After approval, the separately permitted `schedule_broadcast` operation requires the matching `workspace_id`, `broadcast_id` and `approval_id`. Submission and registration have destructive hints.

The preview checks read scope, current editing rights and the separate submission permission. Both mutations require write scope and their specific operation permission.

- Without the corresponding grant the SDK omits that tool and treats a direct call as unknown. Restore review also hides these operations. If permissions change after discovery, the handler checks scope, grant and membership again. Expect HTTP 403 for lost scope, `action_not_granted` for a missing operation decision or `unavailable` for a different workspace or restore review.
- Without a segment, supply the JSON boolean `confirm_all_contacts: true`. Omission or false returns `confirmation_required` before examining the approval. The SDK rejects malformed argument types. Confirmation cannot add anyone to a saved list. An empty selection never expands to the workspace.
- At or after the approved time, a new registration returns `human_review_required` and saves no schedule, including for saved segments. The Rails test retries an existing valid schedule as a second authorized editor. The tool returns `scheduled` with the same approval ID. The database keeps the original scheduler and time. Once processing starts, expect `already_started`.
- A missing, pending, rejected, revoked, mismatched or superseded decision returns `approval_required`. A saved time is required. The tool never accepts a replacement time or makes an approval decision. It calls the same scheduling service as the web application, which checks the frozen scope, content and sender under lock. A stale approval can become superseded.
- For business refusals, compare `structuredContent.code` with the JSON text and check `isError`. Responses must omit recipients and message content. Check for no dispatch attempts or jobs. Both synthetic approvals are revoked before the test finishes. Registration in the test records a schedule while dispatch is paused. This does not verify third-party clients, production deployment or delivery.

### Check simultaneous submission and scheduling requests

Run `bundle exec bin/test-mcp-host --concurrent` with the same dependencies. The test creates fresh stores under dispatch pause. It uses a separate Ruby HTTP client on loopback, with no proxy or redirects. It checks discovery, dynamic registration, S256 exchange, protocol negotiation and the host tool lists. The test harness handles the consent form and callback in memory. Desktop integration still needs its own check.

1. Give a synthetic author submission only through a new workspace token. Give a different editor scheduling only through a new native grant. Pair the two list requests at the server. Each list must contain just the base tools and its own operations. Neither credential may operate on the other workspace.
2. Preview one unsegmented draft. Release two confirmed submissions together. Expect one pending request and one `review_active` result. Scheduling before review must return `approval_required`.
3. Have a separate reviewer approve the frozen version in the test fixture. Release two scheduling requests together. Check both responses against the same approval, one committed transition to `scheduled`, three distinct actors, no queue jobs, no deliveries and no attempts.
4. In the test browser, use the home page to select the workspace authorized for the native app. Revoke the app from the member's token list. Follow the confirmation link to the waiting broadcasts. Check the original request link and UTC time, unchanged approval record and saved time, the author's remaining access, and no new jobs or delivery attempts.

On 2026-12-17 the first attempt to open the second workspace directly did not reach its token list. Using the normal workspace selector fixed the test. Three fresh concurrent runs passed through revocation and schedule review. The Ruby and Python SDK checks and the separate scheduling check also passed. Each log check covered eight synthetic values in five categories. The browser steps here use an in-process Rails client. The [separate keyboard checks](#check-saved-schedules-after-revoking-access) use Chromium.

On 2026-12-16 all three fresh runs passed. Each log check covered eight synthetic values in five categories. Both official SDK runs above also passed. In a separate test store, run `bin/rails test test/mcp_broadcast_test.rb test/mcp_consent_test.rb test/mcp_oauth_test.rb test/mcp_registration_test.rb test/draft_proposals_test.rb`. The result was 51 tests and 1,228 assertions with no failures, errors or skips. The log check covered 147 values in seven categories.

## Record the separate approval workflow

After preparing the development browser checks, run the following from Core. Playwright starts recording in a fresh signed-in context. It leaves the login screen and the recipient's private opt-out tab out of the video. Use only the synthetic fixture.

```sh
RELAYMILL_WALKTHROUGH_DIR="$PWD/tmp/walkthrough" bundle exec bin/test-browser-s0 --marketing
ffprobe -v error -show_entries format=duration -of default=nw=1 tmp/walkthrough/walkthrough.webm
```

The recorded run creates a manual draft and uses a preconfigured approver, two consenting readers, a past UTC time and an intercepted provider. One reader unsubscribes in a second tab before dispatch. Look for one suppression, one simulated acceptance and zero confirmed deliveries. Run the browser command without the recording variable for the phone viewport checks.

Keep the original until you have checked the final report. On a slower machine the report can appear after 90 seconds. For a 90-second cut, shorten idle waits while preserving the order of the review, schedule confirmation and results. Recheck captions against the edited timeline. Verify that login, private links and the opt-out tab are absent throughout. Compare the result with the [recipient status and history checks](../../RE_ENTRY.md#follow-a-broadcast-from-today-to-recipient-results).
