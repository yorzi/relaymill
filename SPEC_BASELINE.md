# RelayMill Core baseline receipt

| Field | Adopted value |
|---|---|
| Baseline version | 1.0.0 |
| Adoption date | 2026-12-06 |
| Status | BASELINED |
| Registration commit R | `61d799bf3b7f47b4f2c405676d95e46079e36b35` |
| Content commit C | `eb57fc4bfb1736b7f93dd23eac9d8a3286a6c1ca` |

C identifies the approved product intent. R records C and the baseline version. This repository owns the Core source, tests and runtime evidence. Use the [delta protocol](docs/agent/05_SPEC_DELTA_PROTOCOL.md) when implementation evidence calls the contract into question.

## Registered amendment of 2026-12-23

The product owner approved [the delivery and access decisions](docs/agent/05_SPEC_DELTA_PROTOCOL.md#delivery-and-access-decisions) for the 1.0.0 baseline. WORK-20261223-05 registers the amendment before implementation. The original registration and content commits remain the historical references. Track each implementation and its checks in the [acceptance matrix](docs/agent/06_ACCEPTANCE_MATRIX.md).

## Registered amendment of 2027-01-02

The product owner approved [independent release decisions](docs/agent/05_SPEC_DELTA_PROTOCOL.md#independent-release-decisions) under D-004, S6 and S7. WORK-20270102-05 registers Core as the first release priority. The original C and R commits, all applicable Must requirements, the [December amendment](#registered-amendment-of-2026-12-23) and existing permissions remain in force. [Core release evidence](docs/human/RELEASE.md) and publication approval are still pending.
