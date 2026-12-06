# Implementation acceptance

| Stage / contract | Check and expected result | Current evidence |
|---|---|---|
| S0 · FR-06-AC-01, local protocol | Negotiate the MCP version, list tools, read and write within the selected workspace using a workspace token and OAuth authorization code with DCR and PKCE S256. Both credentials enforce scope, membership and workspace boundaries. | PASS locally, 2026-12-06. [Reproduce](../../RE_ENTRY.md). |
| S0 · NFR-01-AC-01 | Verify independent primary, queue, cache and cable SQLite files with WAL. Simultaneous delivery and reads must complete without unhandled busy errors. | NOT_RUN |
| S0 · NFR-01-AC-02 | Assert transaction depth is zero when a sender or model adapter performs network I/O. | NOT_RUN |
| S0 · NFR-02-AC-01 | Check autoloading and production asset compilation, then use a browser to transition between the workspace and admin pages on desktop and mobile. | NOT_RUN |

Record the revision, command, observed result and evidence scope for each run. FR-06-AC-01 also requires checks against the real application models in S1 and named desktop clients in S6.

### Local MCP qualification · 2026-12-06

Ran `bin/test-mcp-s0` on Ruby 4.0.10, Rails 8.1.4.1, Doorkeeper 5.9.10 and the official `mcp` gem 1.13.0. The Rails request suite passed 14 tests with 90 assertions. The loopback SDK client passed 1 test with 36 assertions. No skips or failures.

- The SDK client negotiated protocol `2025-11-25` with the SDK server at `/mcp`. Both credentials listed the same two probe tools, read and renamed their own workspace, and failed to read or change the other one even when the same user belonged to both. Authenticated GET returned 405 in the stateless configuration.
- The SDK followed the unauthorized response to protected-resource and authorization-server discovery, registered a public client and exchanged the PKCE authorization code over HTTP. A Rack test browser exercised the login and consent forms. The denial path returned the original state and issued no grant.
- The request suite observed HTTP 403 and an unchanged name on read-only write attempts. Expired or revoked tokens and a token bound to another resource returned HTTP 401. Both credential types respected the user's current role and membership. Rejoining the same workspace did not reactivate old credentials or an unused grant. Invalid PKCE and an unregistered redirect did not issue a token.

The host uses synthetic records and two probe tools. Application model, admin/Vite, deployment and desktop-client results belong to their own acceptance rows or later stages.
