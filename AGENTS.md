# Working in this repository

Start with [the adopted baseline](SPEC_BASELINE.md), [re-entry notes](RE_ENTRY.md) and the [acceptance matrix](docs/agent/06_ACCEPTANCE_MATRIX.md). Record a reproducible check and its evidence scope for each completed acceptance item. Keep credentials, tokens, recipient data and machine-specific paths out of Git.

Use the [delta protocol](docs/agent/05_SPEC_DELTA_PROTOCOL.md) for contradictions. The product owner decides changes to product scope, authorization boundaries and release. Use synthetic fixtures for local checks. External sends, production deployments and paid operations require separate authorization.

Every authored commit adds a section to [the progress ledger](docs/human/05_PROGRESS_LEDGER.md) and a matching `Work-ID:` trailer. After staging, run `node scripts/check-progress-ledger.mjs --staged`.
