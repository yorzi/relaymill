# Working in this repository

Start with [the adopted baseline](SPEC_BASELINE.md), [re-entry notes](RE_ENTRY.md) and the [acceptance matrix](docs/agent/06_ACCEPTANCE_MATRIX.md). Record a reproducible check and its evidence scope for each completed acceptance item. Keep credentials, tokens, recipient data and machine-specific paths out of Git.

Use the [delta protocol](docs/agent/05_SPEC_DELTA_PROTOCOL.md) for contradictions. The product owner decides changes to product scope, authorization boundaries and release. Use synthetic fixtures for local checks. External sends, production deployments and paid operations require separate authorization.

Every authored commit adds a section to [the progress ledger](docs/human/05_PROGRESS_LEDGER.md) and a matching `Work-ID:` trailer. After staging, run `node scripts/check-progress-ledger.mjs --staged`.

## Joint Core and Pro development

Use the private **RelayMill** Cloud environment by default for joint development and testing. Keep `relaymill` (Core) and `relaymill-pro` (Pro) side by side. Ask before moving write-intensive work to a local machine if Cloud is unavailable.

1. Check both repositories' branches, upstreams, HEADs and working trees against the intended revisions and changes. Cloud may start on `work` without an upstream. Follow each repository's [main update checks](RE_ENTRY.md#confirm-each-main-update) before updating `main`. Preserve existing edits.
2. From the shared parent directory in Bash, run `source .onboarding/activate` and `bash .onboarding/preflight` before editing a clean checkout. Reuse installed dependencies. Run `bash .onboarding/install` only when dependencies, assets or database schemas need refreshing.
3. Use synthetic data and isolated SQLite databases. Run focused tests, then `bash .onboarding/smoke` from the shared parent. Add `bash .onboarding/browser` for UI or mounting changes. Report both tested SHAs, the changes tested, results and any gaps.
