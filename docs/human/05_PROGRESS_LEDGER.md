# Progress ledger

### WORK-20261206-03 — Qualify the four SQLite databases and mounted admin in the Rails host

Added the Core Rails host, its four Solid component databases, distinct workspace and admin layouts, the outbound-call transaction guard and the four extension registries. Browser credentials and delivery fixtures are created inside local test runs. The production admin denied access without an operator context.

A clean checkout built the workspace bundle and production assets. The storage suite completed 50 jobs on 3 threads during 50 foreground reads and passed 98 assertions. Real loopback writes from both adapters ran at transaction depth zero. Desktop Chromium, touch-emulated Chromium and Mobile Safari on the iOS simulator exercised the workspace/admin boundary. The [acceptance matrix](../agent/06_ACCEPTANCE_MATRIX.md) records browser profiles, input methods and test scope.

Rails eager loading, registry tests, RuboCop, Brakeman and Bundler Audit passed. The independent MCP qualification passed its 126 assertions again. Application-level workspace authorization and real delivery adapters remain implementation work.

### WORK-20261206-02 — Verify workspace and OAuth credentials on one MCP endpoint

Added a test-only Rails host backed by SQLite and Doorkeeper. The official Ruby SDK drives both ends of the loopback MCP exchange. The client follows discovery and dynamic registration, the member approves a workspace, and both credential types exercise the same tools and authorization checks. The demo records only request methods, paths and status codes.

`bin/test-mcp-s0` passed 15 tests and 126 assertions on macOS. The [matrix](../agent/06_ACCEPTANCE_MATRIX.md) records which requests crossed TCP, the denial cases, and the outstanding checks against application models and desktop clients.

### WORK-20261206-01 — Adopt the RelayMill Core 1.0.0 baseline

Recorded the immutable content and registration commits in the [baseline receipt](../../SPEC_BASELINE.md). The [acceptance matrix](../agent/06_ACCEPTANCE_MATRIX.md) assigns the first checks to this repository. This handoff records the scope and pins; runtime checks are pending.
