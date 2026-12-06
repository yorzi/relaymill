# Implementation acceptance

| Stage / contract | Check and expected result | Status at handoff |
|---|---|---|
| S0 · FR-06-AC-01, local protocol | Negotiate the MCP version, list tools and call one tool at `/mcp` using a workspace token and an OAuth token issued through DCR, consent and PKCE S256. Each token can read only the permitted workspace and scopes. Revocation and a mismatched audience deny access. | NOT_RUN |
| S0 · NFR-01-AC-01 | Verify independent primary, queue, cache and cable SQLite files with WAL. Simultaneous delivery and reads must complete without unhandled busy errors. | NOT_RUN |
| S0 · NFR-01-AC-02 | Assert transaction depth is zero when a sender or model adapter performs network I/O. | NOT_RUN |
| S0 · NFR-02-AC-01 | Check autoloading and production asset compilation, then use a browser to transition between the workspace and admin pages on desktop and mobile. | NOT_RUN |

Record the revision, command, observed result and evidence scope for each run. FR-06-AC-01 also requires checks against the real application models in S1 and named desktop clients in S6.
