# Implementation acceptance

| Stage / contract | Check and expected result | Current evidence |
|---|---|---|
| S0 · FR-06-AC-01, local protocol | Negotiate the MCP version, list tools, read and write within the selected workspace using a workspace token and OAuth authorization code with DCR and PKCE S256. Both credentials enforce scope, membership and workspace boundaries. | PASS locally, 2026-12-06. [Reproduce](../../RE_ENTRY.md). |
| S0 · NFR-01-AC-01 | Verify independent primary, queue, cache and cable SQLite files with WAL. Simultaneous delivery and reads must complete without unhandled busy errors. | PASS locally · 2026-12-06 · [storage qualification](#storage-and-outbound-io--2026-12-06) |
| S0 · NFR-01-AC-02 | Assert transaction depth is zero when a sender or model adapter performs network I/O. | PASS locally · 2026-12-06 · [storage qualification](#storage-and-outbound-io--2026-12-06) |
| S0 · NFR-02-AC-01 | Check autoloading and production asset compilation, then exercise the workspace and admin Stimulus controls across repeated desktop and mobile navigation. | PASS locally · 2026-12-06 · [browser qualification](#browser-and-assets--2026-12-06) |
| S0 · extension interfaces | Register and resolve independent implementations in the sender, channel, connector and skill registries. | PASS locally · `bin/rails test test/registry_test.rb` · 1 test, 20 assertions. |
| S1 · FR-01-AC-01 | Gate ordinary registration independently of login and first-operator setup. Reject expired or replayed setup credentials and admit at most one concurrent claimant. | PASS locally · WORK-20261206-04 · `bin/rails test test/identity_test.rb test/first_operator_race_test.rb`. |
| S1 · FR-01-AC-02 / FR-12-AC-01 / NFR-04-AC-01, partial | Check workspace selection, admin access after a role change, and rate limiting on identity submissions. | LOCAL · WORK-20261206-04 · identity request tests. Business resources, MCP and outbound URL checks remain open. |
| S4 · FR-08-AC-01 / NFR-04-AC-01, model settings storage | Save a synthetic credential for a supported preset. Verify per-workspace uniqueness, ciphertext, decryption and filtered diagnostics. | PASS · LOCAL · WORK-20261206-05 · `bin/rails test test/llm_setting_test.rb` on Ruby 4.0.10. This covers persistence for two presets. Provider connectivity and outbound checks remain open. |
| FR-05-AC-01 / NFR-01-AC-02 · preset connection | Check saved model access through provider metadata. | PASS · LOCAL · WORK-20261206-06 · `bin/rails test test/model_connection_check_test.rb` with stubbed provider HTTP. Live credentials remain unverified. |
| FR-05-AC-01 · workspace administrator | Manage workspace model settings in Core. | PASS · LOCAL · WORK-20261206-07 · `bin/rails test test/model_settings_flow_test.rb`. OpenAI and Anthropic presets. Provider HTTP was stubbed. |
| FR-05-AC-01 · preset selection | Select the default workspace model. | PASS · LOCAL · WORK-20261206-08 · `bin/rails test test/model_settings_flow_test.rb`. Generation with the selected model remains open. |
| FR-07-AC-01 · SES configuration | Configure an encrypted Amazon SES channel per workspace. | PASS · LOCAL · WORK-20261206-09 · `bin/rails test test/ses_channel_test.rb`. Configuration and access control only. |
| FR-07-AC-01 / FR-08-AC-01 · setup message | Submit a fixed SES setup email to the signed-in administrator. | PASS · LOCAL · WORK-20261206-10 · `bin/rails test test/ses_setup_test_email_test.rb test/ses_channel_test.rb`. Local provider simulation. Live acceptance and mailbox delivery unverified. |
| FR-07-AC-01 · browser configuration | Verify the standalone channel form in Chromium. | PASS · LOCAL · WORK-20261206-11 · `bundle exec bin/test-browser-s0 --ses-channel`. Chromium 159.0.8154.6. No provider or mailbox delivery. |
| FR-07-AC-01 · SES account diagnostic | Read regional SES account sending status. | PASS · LOCAL · WORK-20261206-12 · `bin/rails test test/ses_setup_test_email_test.rb test/ses_channel_test.rb`. Local SDK transport and authorization evidence. No live provider access. |
| S1 · FR-01-AC-02 / FR-02-AC-01 · contact creation | Create contacts with a workspace channel identity. | PASS · LOCAL · WORK-20261206-13 · `bin/rails test test/contacts_flow_test.rb`. Synthetic requests and database checks, 4 tests and 49 assertions. |
| S1 · FR-02-AC-01 · multiple identities | Attach multiple channel identities to a contact. | PASS · LOCAL · WORK-20261206-14 · `bin/rails test test/contacts_flow_test.rb`. 7 tests and 91 assertions across the contact creation and binding flows. |
| S1 · FR-02-AC-01 · browser contact workflow | Verify contact creation and binding in Chromium. | PASS · LOCAL · WORK-20261206-15 · `bundle exec bin/test-browser-s0 --contacts`. Local Chromium against the standalone Core host. |
| S1 · FR-02-AC-02 · recipient endpoint and persistence | Record anonymous one-click topic opt-outs. | PASS · LOCAL · WORK-20261206-16 · `bin/rails test test/topic_unsubscribe_test.rb`. 4 tests, 47 assertions with synthetic Rails requests. |
| S1 · FR-02-AC-01/02 · recipient and workspace views | Show each address’s unsubscribed topics on the contact page. | PASS · LOCAL · WORK-20261206-17 · `bundle exec bin/test-browser-s0 --unsubscribe`. Local Chromium 159.0.8154.6 with disposable data. Dispatch suppression remains open. |
| S1 · FR-02-AC-01/02 · contact-channel preference | Keep topic opt-outs across addresses on the same contact and channel. | PASS · LOCAL · WORK-20261206-18 · `bin/rails test test/topic_unsubscribe_test.rb`. Includes later identities, legacy links and independent channels. |
| S1 · FR-02 · explicit marketing consent | Record marketing permission for a specific address version and topic. | PASS · LOCAL · WORK-20261206-19 · `bin/rails test test/marketing_permissions_test.rb`. Permission evidence, workspace authorization and address versioning. No marketing messages. |
| S1 · FR-02-AC-01/02 · draft audience selection and review | Pin an email identity when preparing a broadcast audience. | PASS · LOCAL · WORK-20261206-20 · `bundle exec bin/test-browser-s0 --broadcast-draft`. Local Chromium and 4 draft tests with 26 assertions. No delivery adapter invoked. |

Record the revision, command, observed result and evidence scope for each run. FR-06-AC-01 also requires checks against the real application models in S1 and named desktop clients in S6.

### Local MCP qualification · 2026-12-06

Ran `bin/test-mcp-s0` on Ruby 4.0.10, Rails 8.1.4.1, Doorkeeper 5.9.10 and the official `mcp` gem 1.13.0. The Rails request suite passed 14 tests with 90 assertions. The loopback SDK client passed 1 test with 36 assertions. No skips or failures.

- The SDK client negotiated protocol `2025-11-25` with the SDK server at `/mcp`. Both credentials listed the same two probe tools, read and renamed their own workspace, and failed to read or change the other one even when the same user belonged to both. Authenticated GET returned 405 in the stateless configuration.
- The SDK followed the unauthorized response to protected-resource and authorization-server discovery, registered a public client and exchanged the PKCE authorization code over HTTP. A Rack test browser exercised the login and consent forms. The denial path returned the original state and issued no grant.
- The request suite observed HTTP 403 and an unchanged name on read-only write attempts. Expired or revoked tokens and a token bound to another resource returned HTTP 401. Both credential types respected the user's current role and membership. Rejoining the same workspace did not reactivate old credentials or an unused grant. Invalid PKCE and an unregistered redirect did not issue a token.

The host uses synthetic records and two probe tools. Application model, admin/Vite, deployment and desktop-client results belong to their own acceptance rows or later stages.

### Storage and outbound I/O · 2026-12-06

`bin/test-storage-s0` created four temporary SQLite databases from the app configuration. It verified the path and WAL journal mode on each live connection, used Solid Cache to store and retrieve a value, and used Solid Cable to persist a broadcast. A three-thread Solid Queue worker completed 50 synthetic delivery jobs. The foreground connection ran 50 uncached workspace segment queries while a writer held a transaction. All reads saw committed data, all 50 deliveries completed, and no worker error or failed job was recorded.

The S0 sender and model call sites both pass through `OutboundCalls`. Each adapter wrote once to a real loopback TCP listener and observed zero open transactions. Starting a transaction on any of the four databases caused both paths to refuse the call before a socket was opened. The suite passed 3 tests and 98 assertions on SQLite 3.54.1. When production adapters arrive, repeat these checks against their call sites.

### Browser and assets · 2026-12-06

The workspace uses Vite with Stimulus 3.2.2. The mounted `rails_ai_admin` 1.0.0.pre.1 engine serves its own layout and assets on `/admin`. Both navigation links use full document visits across that boundary. `bin/rails zeitwerk:check`, `bin/vite build` and production `bin/rails assets:precompile` passed. The test-only operator route returned 404 under production settings, and the engine denied unauthenticated access with 401.

Chromium 159.0.8154.6 ran at 1440×900 and under Pixel 7 touch emulation at 412×839. Each profile completed three round trips between the two pages and twelve control state changes, exactly one per action. The desktop run exercised the engine's Overview Turbo navigation at full width and temporarily narrowed the window for its mobile menu. The workspace registered one Stimulus controller and the engine twelve, with no duplicate identifiers, crossed script bundles, import maps, page errors, failed requests or HTTP errors. [Reproduction commands](../../RE_ENTRY.md)

Mobile Safari 26.5 on an iPhone 17 Pro simulator (402×714 CSS pixels) completed three round trips and twelve single control state changes using WebDriver keyboard activation. SafariDriver cancelled touch input even on a plain HTML control page, so a separate native XCUITest drove the same Safari app through its accessibility controls. It signed in, opened and closed the workspace details, tapped Administration, opened and closed Menu, then tapped Workspace. Three rounds passed (one test, zero failures). The Rails host observed successful responses for both JavaScript bundles and stylesheets and no HTTP errors. The iOS result covers the simulator.
