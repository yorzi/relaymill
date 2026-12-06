# Re-entry

The initial checkout records adoption of baseline 1.0.0. Start with the [baseline receipt](SPEC_BASELINE.md) and [acceptance matrix](docs/agent/06_ACCEPTANCE_MATRIX.md).

The S0 MCP qualification runs in a test-only Rails host with a temporary SQLite database. From the repository root, install the locked dependencies and run the checks:

```sh
BUNDLE_GEMFILE=spike/s0/Gemfile bundle install
bin/test-mcp-s0
```

The runner uses Ruby, Bundler and an available loopback TCP port. It starts Puma on an OS-assigned port and stops it after the official Ruby SDK client finishes. Credentials and synthetic data are generated locally. See the [acceptance matrix](docs/agent/06_ACCEPTANCE_MATRIX.md) for the results, remaining S0 checks and later client qualification.

See the [progress ledger](docs/human/05_PROGRESS_LEDGER.md) for changes since adoption.
