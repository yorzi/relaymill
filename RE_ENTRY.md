# Re-entry

This checkout owns the Core Rails host and its S0 verification. Start with the [baseline receipt](SPEC_BASELINE.md) and [acceptance matrix](docs/agent/06_ACCEPTANCE_MATRIX.md). S1 will integrate the workspace models and persistent operator authentication.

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
bundle exec bin/test-browser-s0
```

The storage check creates disposable SQLite files and runs the Solid Queue worker. The browser check starts Puma on a loopback port, signs in a temporary test operator and exercises the precompiled assets on desktop and touch viewports. Both commands clean up their own resources. The application enables this operator fixture only in the Rails test environment.

To exercise Apple's mobile browser on macOS, use a booted iOS Simulator with Safari WebDriver enabled. With the same precompiled assets, set `RELAYMILL_SIMULATOR_UDID` to that simulator's identifier and run `bundle exec bin/test-browser-s0 --ios-safari`.

### Run the MCP check

The S0 MCP qualification runs in a test-only Rails host with a temporary SQLite database. From the repository root, install the locked dependencies and run the checks:

```sh
BUNDLE_GEMFILE=spike/s0/Gemfile bundle install
bin/test-mcp-s0
```

The runner starts Puma on an OS-assigned loopback port and stops it after the official Ruby SDK client finishes. It generates credentials and synthetic data locally.

See the [progress ledger](docs/human/05_PROGRESS_LEDGER.md) for changes since adoption.
