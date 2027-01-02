# Spec delta protocol

When observed behavior differs from the pinned contract, cite the acceptance ID and record the observed result, expected result, impact and smallest correction. Identify the affected work, any independent work that can continue, the decision owner and the evidence needed to close the finding. Keep evidence involving credentials, private code or personal data in a restricted channel.

| Classification | Action |
|---|---|
| IMPLEMENTATION_BUG | Fix the implementation and add a regression check for the observed behavior. |
| INTENTIONAL_DELTA | Record the technical reason, impact, owner, and condition for revisiting the choice. Reversible implementation details can be decided here. |
| PRODUCT_INTENT_CHANGE | Obtain the product owner's decision and a new registered baseline before implementing a change in scope, authorization, licensing, or entitlements. |

Track an unresolved delta against its affected row in the [acceptance matrix](06_ACCEPTANCE_MATRIX.md). When an authorization or data boundary is unclear, pause the affected operation and continue independent work.

### Runtime decision · 2026-12-06

The owner selected Ruby 4.0.10 for both repositories, including development, CI and deployment. This intentional implementation delta supersedes the Ruby 3.4.x selection in baseline 1.0.0's technical architecture for these builds. The host and engine already passed their S0 checks on 4.0.10. The Gemfile reads the repository's `.ruby-version`. Revisit the pin when the owner selects a runtime upgrade and repeat the host and engine checks together.

### MCP broadcast choices · 2026-12-16

FR-06-AC-02 and FR-10 require explicit full-list confirmation, an approved decision before scheduling and human-only approval. The earlier two-tool grant did not authorize either submission or scheduling. The product owner chose independent unchecked options for new credentials under those existing operations. Keep the same 1.0.0 workspace, role, consent and review rules. No existing authorization, protocol scope, license or release decision changes. An independent [grant matrix](../human/ASSISTED_DRAFTS.md#choose-email-operations) and [migration rehearsal](../human/UPGRADE_DRILL.md#verify-older-access-decisions-during-upgrade) check this implementation. Revisit before changing the defaults, actors or eligible operations.

### Delivery and access decisions

PRODUCT_INTENT_CHANGE · Owner approved 2026-12-23 · WORK-20261223-05. The following requirements amend the registered 1.0.0 baseline. They do not certify an implementation, enable a sender or authorize a release.

| Contract | Prior behavior and impact | Approved change and closure check |
|---|---|---|
| FR-04, FR-07, FR-10 · broadcast scope | A new segment match could invalidate every outstanding delivery after another reader already had an attempt. | Until the first persisted attempt, recheck the entire approval. After that point the original snapshot is an upper bound. Never add a new match. Skip an individual who leaves the segment or whose referenced input changes. Check the original identity, address version and permission at each claim. Changed message, sender, rules or revoked approval still block further claims. Test before and after the first attempt, including an unknown result, manual retries and withdrawals. Never resend an unknown outcome. |
| FR-01, FR-10, FR-12 · workspace review | An administrator could not invite a member into a particular workspace. Provisioning a reviewer required console access. | Workspace administrators can invite members. Only the instance operator can explicitly grant or remove review authority, including their own. Require fresh identity verification and an audit record. No role implies review authority. Exercise positive, denied and cross-workspace cases from an empty instance. |
| FR-02, FR-07 · requests received offline | Staff could revoke tracking consent but could not register a recipient's opt-out in the console UI. | Allow administrators and editors to record a topic or all-email opt-out, recording source and actor. Preserve permission history, apply the withdrawal to the contact's emails and matching sequences and leave other channels alone. No inverse action. |
| FR-04, FR-06, FR-10 · scheduling | A segment could be scheduled in one click even after its approved time. | Require a second web confirmation bound to the approved version and show local and UTC time. Make an elapsed time explicit. MCP must refer an elapsed schedule to a person without registering it. Keep separate opt-in grants and human-only approval. Test time crossing between review and submit, idempotency and workspace changes. |

Keep checks for the original behavior until the corresponding change is verified. Record remaining risks in the matrix. Product decisions outside these boundaries still require owner approval.

### Independent release decisions

PRODUCT_INTENT_CHANGE · Owner approved 2027-01-02 · WORK-20270102-05. This amends release sequencing under D-004, S6 and S7 of the registered 1.0.0 baseline.

| Contract | Previous dependency and impact | Approved change and closure check |
|---|---|---|
| D-004 · order | A single release decision could hold Core for unrelated work in other editions. | Give Core first priority and its own release decision. Core can ship independently of Pro, Omni, a store or an installation service. Pro development proceeds in parallel and its release does not depend on Omni. Omni requires its own acceptance and approval. |
| S6 · qualification | A common milestone could obscure which candidate actually passed a check. | Keep every applicable Must. Identify the exact candidate, platform, checks and unresolved issues for each edition. If shared code or a dependency changes, repeat the affected checks. A relevant failure or missing result blocks each affected candidate. Unaffected work can proceed. |
| S7 · publication | A shared launch could be mistaken for approval of every artifact. | Require separate owner approval, published artifact verification and a tested fallback for each release. Follow the [Core release checklist](../human/RELEASE.md). A main update, rehearsal or another edition's approval grants no release authority. |

The [delivery and access decisions](#delivery-and-access-decisions), runtime pin, licensing and authorization boundaries stand. No new registration, dispatch, external operation or publication is authorized here.
