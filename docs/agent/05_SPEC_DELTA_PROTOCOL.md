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
