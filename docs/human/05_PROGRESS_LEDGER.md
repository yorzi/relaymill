# Progress ledger

### WORK-20261206-02 — Verify workspace and OAuth credentials on one MCP endpoint

Added a test-only Rails host backed by SQLite and Doorkeeper. The official Ruby SDK drives both ends of the loopback MCP exchange. The client follows discovery and dynamic registration, the member approves a workspace, and both credential types exercise the same tools and authorization checks. The demo records only request methods, paths and status codes.

`bin/test-mcp-s0` passed 15 tests and 126 assertions on macOS. The [matrix](../agent/06_ACCEPTANCE_MATRIX.md) records which requests crossed TCP, the denial cases, and the outstanding checks against application models and desktop clients.

### WORK-20261206-01 — Adopt the RelayMill Core 1.0.0 baseline

Recorded the immutable content and registration commits in the [baseline receipt](../../SPEC_BASELINE.md). The [acceptance matrix](../agent/06_ACCEPTANCE_MATRIX.md) assigns the first checks to this repository. This handoff records the scope and pins; runtime checks are pending.
