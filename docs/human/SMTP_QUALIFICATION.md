# SMTP sender qualification

Core accepts one operator-provisioned SMTP connection per workspace. An administrator can use the same sender address for SES and SMTP and choose between them in a draft. Setup, preview and marketing submissions are separate operations. A saved account gives no permission to send.

## Provision and activate

Keep dispatch paused until the operator has approved the intended activity. Run the primary migrations and provision Active Record encryption and the original instance secret. In the production Rails encrypted credentials, use the mapping `smtp_channels.workspace_<numeric workspace ID>`. Keep the keys and the encrypted credentials file outside source control and the recovery archive. Test and development boot with an empty mapping.

| Key | Required value |
|---|---|
| `enabled` | Boolean `true` only for an authorized connection. |
| `host` | Lowercase SMTP certificate hostname, with no protocol, port or path. |
| `ipv4` | One operator-confirmed public IPv4 address for that hostname. The connection uses this literal address with the configured hostname for TLS. Verify the provider still serves the address after changes. |
| `port` | Integer `587` for mandatory STARTTLS or `465` for implicit TLS. |
| `username`, `password` | Dedicated account with submission permission. The client uses AUTH PLAIN inside verified TLS. |
| `from_address`, optional `reply_to` | One authorized mailbox each. Omit Reply-To to use the sender. |

Restart web and worker processes consistently after credential changes. Open **Email channel → SMTP** in the active workspace. Check the address and reply destination, then choose **Activate SMTP sender**. Activation only saves the identity and an encrypted keyed fingerprint. A change to the endpoint, identity or credentials prevents the old connection from being used. Reactivation supersedes active approvals. The operator can read the new channel revision in the panel.

For an authorized controlled test, use **Send SMTP test to me**. For a saved broadcast, [review the operator copy](../../RE_ENTRY.md#review-a-test-copy-before-sending), including the SMTP sender and Reply-To, before a separately authorized test. A rotated connection or changed reply address requires a fresh preview. Both actions observe the dispatch pause. A setup message does not exercise the marketing footer, permissions or unsubscribe headers.

## Marketing gate

Leave the nested `marketing` mapping absent or disabled for local preparation. Before setting `marketing.enabled` to boolean `true`, use the operator's separately authorized qualification evidence to set all of these fields in that mapping.

| Key | Check |
|---|---|
| `channel_revision` | Exact UTC string displayed after activation, including fractional seconds. Quote this value in YAML. |
| `public_origin` | HTTPS origin for the instance's working public unsubscribe endpoint, with no path or trailing slash. |
| `postal_address`, `postal_address_verified` | Actual physical address for both message parts and boolean `true` after verification. |
| `dkim_headers_verified` | Boolean `true` only after verifying the relay signs both unsubscribe headers on a received sample. |

The relay must handle signing. Perform the [received-header check](SES_QUALIFICATION.md) and verify the actual signature independently. Confirm the provider accepts this sender, the signed one-click URL is usable, and withdrawals prevent subsequent sends. Local checks cannot establish these facts. Obtain explicit authorization for each external exercise and its recipients and limits.

Select the address marked **SMTP** in a draft, save it and review the submitted identity, footer and scheduled time. The worker checks the approved configuration and current permission again before writing an uncertain attempt. Only a final 250 response after the message body records acceptance. A later disconnect during QUIT keeps that result. A disconnect or timeout while waiting for the message result stays unknown. Review uncertain attempts with the provider before considering another send. Neither unknown nor rejected submissions are automatically retried.

## Review refusals while dispatch is paused

Open the approval report and expand **Recipient results**. For a recorded temporary refusal, such as `SMTP-451`, the English and Chinese views now explain why a paused host has no retry button. Check the provider response and the source of the pause. Resuming dispatch does not authorize a retry.

A permanent refusal still shows the provider verification instruction. If acceptance is uncertain, keep the attempt on hold and reconcile with the provider. A successful retry shows the original refusal, the new attempt and the operator who authorized it. SMTP acceptance alone cannot confirm delivery.

WORK-20261218-02 · FR-07-AC-02 and NFR-05 partial. With disposable test storage, the test assets built and database overrides unset, run `bin/rails test test/marketing_delivery_test.rb -n /paused_recipient_report/` and then `bin/rails test`. Use only the local TLS fixture and intercepted SES requests.

1. Load a retry form after the temporary refusal, then pause dispatch before submitting it. Require the original attempt only, the pause explanation and no new form. Switch to Chinese and repeat the read.
2. On the active synthetic source explicitly authorize one retry, then pause again. Check the accepted result and both attempts. Require no pending retry prompt.
3. Check the separate permanent and unknown paths and the confirmed SES refusal. Hide raw provider diagnostics.

Cloud Linux amd64, Ruby 4.0.10. Before the change both paused refusal checks failed on the missing explanation. All four focused cases passed with 56 assertions. The full suite passed 411 tests with 8,648 assertions and no skips. The retry policy, stored results and dispatch controls are unchanged.

## Check the message result when QUIT fails

WORK-20261218-01 · FR-07 partial · IMPLEMENTATION_BUG. A second error during QUIT used to hide a definitive DATA refusal or turn an unrecognized reply into a failure. This could hide an eligible operator retry or misstate an uncertain submission. The sender now preserves the message result before closing the connection. The retry policy is unchanged.

Use private, disposable test storage with database overrides unset. Prepare it with `RAILS_ENV=test bin/rails db:prepare`. Run `bin/rails test test/marketing_delivery_test.rb -n /SMTP_QUIT/` and then `bin/rails test`. The test client uses a synthetic loopback TLS relay. Run each ordinary job twice and check the single recorded attempt before any explicit retry.

| DATA reply | QUIT outcome | Expected record |
|---|---|---|
| 451 | Disconnect | Failed with `SMTP-451`. One operator-authorized retry links to the original attempt and operator. |
| 250 on that retry | 451 | Accepted by provider. No rejection code or further retry. |
| 550 | Disconnect | Failed with no retry code. |
| Unrecognized 399 | 451 | Unknown. No rejection code or retry. |

On Cloud Linux amd64 with Ruby 4.0.10 the original sender failed all three cases. The fix passed 3 tests with 27 assertions. The full Core suite passed 407 tests with 8,592 assertions, no skips. External relay behavior, signing and inbox delivery still require a controlled trial. Reconcile existing unknowns separately. This change does not rewrite earlier attempts.

## Verification and rollback

Run `bin/rails test test/smtp_channel_test.rb test/marketing_delivery_test.rb test/ses_channel_test.rb test/ses_setup_test_email_test.rb` with disposable test storage. The SMTP fixture binds only to loopback, trusts a disposable certificate in that client, and captures synthetic envelopes and MIME. With assets built, run `bin/test-browser-s0 --ses-channel` to check activation and switching providers for the same sender.

SMTP has no linked delivery, bounce or complaint feed here. Treat acceptance as distinct from delivery. Verify provider-side blocks and apply any outstanding withdrawals before resuming after a restore. This first implementation requires a fixed IPv4 destination and AUTH PLAIN. It has no DNS failover or IPv6 transport. The existing non-null SES region and topic fields are empty for SMTP and provider message IDs stay null.

For rollback, pause dispatch, preserve the current data and follow the [upgrade drill](UPGRADE_DRILL.md). The migration refuses to discard a saved SMTP account's Reply-To. A pre-SMTP application cannot safely process SMTP drafts or attempts. Reconcile later submissions and withdrawals separately before restoring older code and its matching snapshot.
