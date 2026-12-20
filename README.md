# RelayMill Core

RelayMill is a self-hosted newsletter and outreach application. The Core is intended to let workspace members manage a permissioned audience, review campaigns and use MCP tools within their assigned workspace.

Start a [local Docker preview](docs/human/LOCAL_PREVIEW.md) with `./install.sh --local`. It uses a local certificate and synthetic data. Both web and worker keep dispatch paused.

The Rails host serves the workspace at `/` and mounts the administration engine at `/admin`. See the [setup and verification commands](RE_ENTRY.md), [acceptance matrix](docs/agent/06_ACCEPTANCE_MATRIX.md) and [baseline receipt](SPEC_BASELINE.md). Core is distributed under the [MIT license](LICENSE).

[Review an agent or model suggestion](docs/human/ASSISTED_DRAFTS.md) using a workspace token or the browser. Saving a suggestion creates an unaddressed draft.
