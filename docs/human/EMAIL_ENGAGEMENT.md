# Email engagement

## Before enabling

Tracking starts off. Keep it off until the operator has reviewed the disclosure, consent collection, retention, backup access, logs and public origin. The local checks use synthetic recipients only. They grant no permission to send or track live messages.

1. For an already verified sender, the optional boolean `tracking_enabled: true` belongs in that SES marketing entry or the SMTP account's nested `marketing` settings. Use protected instance configuration. Keep keys and real settings out of Git. The setting is part of the approved sender profile. Review a fresh submission after a change.
2. In the contact's email topic permissions, an admin or editor opens **Open and click tracking**. Record the source of the separate permission, grant time and absolute event retention deadline in UTC. Confirm the disclosed purpose and duration. Use a short reference to the evidence. Do not enter secrets. A marketing permission alone never enables measurement.
3. Check the approval for the Studio Letter HTML format. Only consent recorded before submission for that topic and address version can be used. A later grant needs a new submission. The plain part, previews, local preparation and unsubscribe controls stay direct. Use public, non-personalized content URLs. Report labels show the host and path, omitting query and fragment. Avoid personal data in paths.

## Read the report

Refresh delivery results to see retained image and link requests, automated subsets and the five leading links. An estimated opener has at least one qualifying pixel request or link click. A qualifying click counts even if images are blocked. Totals count each delivery once across attempts. Suppression, provider responses, delivery receipts and unsubscribe evidence are independent. No request establishes inbox placement, identity or an actual read.

One invisible, non-focusable probe in each measured HTML message flags clicks on that delivery within five seconds either side of a probe. Probe requests do not count as ordinary clicks. Requests under two seconds from the start of the attempt count as automated unless the browser indicates a user-initiated navigation. Recognized user-agent markers for Apple Mail Privacy Protection, GoogleImageProxy, Proofpoint, Mimecast and Barracuda also count as automated. These are heuristics. Forwarding, caching, shared networks and unrecognized scanners can distort the result. Recent estimates can fall after a probe arrives.

### Distinguish prefetches from reader clicks

A browser can fetch a link or image before someone opens a message. An explicit `prefetch` directive in `Sec-Purpose`, `Purpose` or `X-Sec-Purpose` counts as an automated request even after the first two seconds. A combined `prefetch;prerender` also qualifies. The image or redirect still works. The report includes the request in raw totals and excludes it from estimated readers and top links.

For example, a prefetch followed by an ordinary click on the same link can show two link requests, one automated request and one estimated reader. Counts still depend on valid tracking consent and retention. This classification applies to new events. Previous records have no saved request headers to recheck. Clients that omit these signals can still inflate estimates.

## Stop or erase measurement

- **Revoke tracking consent** stops recording and deletes that grant's events in the same transaction. This leaves email subscription status unchanged. Revoke an expired record before entering a fresh, later grant. Restoring a prior grant must never reactivate old links for measurement.
- The report excludes expired events immediately. The production scheduler runs `ExpireEngagementEventsJob` every minute. Verify workers are running. In a paused maintenance copy, run `bin/rails runner 'ExpireEngagementEventsJob.perform_now'` before taking the comparison checkpoint. The deadline governs interaction rows. Consent evidence and registered message destinations serve separate purposes and survive event expiry.
- Topic withdrawal, changed address, unavailable sender profile and dispatch pause stop new measurements. Existing events remain until the deadline or separate revocation. Deleting the contact removes dependent consents and events.
- Event rows have no raw IP or user agent. Treat URL tokens, proxy logs, request logs, throttle storage and snapshots separately. Exclude query strings from access logs, restrict access and apply the agreed retention policy to each copy. The initial throttle is 240 requests per IP per minute across `/mail/`. Shared proxies may be limited, including clicks.

## Keep links working

The click endpoint requires a matching encrypted token, message attempt and URL identifier. It uses the registered HTTP or HTTPS destination and returns a 302 without accepting a reader-supplied URL. A valid registered link still resolves after tracking stops. Preserve the original public origin, key material, attempt references and link registry when [rolling back](UPGRADE_DRILL.md#preserve-engagement-links). Never use the report to authorize a resend.

If the link has already been verified and the database cannot save engagement, readers can still follow the original destination. The pixel and scanner probe can also respond without recording an event. A failed probe update rolls back the probe itself. Reports may undercount interactions or miss a scanner adjustment. The warning `Could not record email engagement` carries no address, destination or link token. Check database health before interpreting totals. Events are not queued for later collection.

The initial lookup still requires a readable database and the original link registry. If a click cannot be verified, the service does not redirect the reader.

For local reproduction follow the [engagement checks](../../RE_ENTRY.md#review-email-engagement). Live clients and provider behavior remain unverified.

## Compare earlier broadcasts

Open a started email broadcast and choose **Compare recent emails**. Local comparison needs no model. The report becomes available once at least one attempt exists and no submission remains locally queued for that campaign. An uncertain result stays visible and requires separate reconciliation.

RelayMill selects up to five earlier marketing emails in this workspace by first attempted submission, breaking ties by broadcast ID. A retry keeps the original place. Previews, drafts, wholly suppressed audiences and campaigns with pending claims do not enter the comparison. Expand the earlier rows to check each campaign and sender. All counts are as of this read. Late callbacks, opt-outs, consent changes and the age of each broadcast can affect comparisons.

- The denominator is the number of distinct deliveries with at least one attempt. It includes uncertain outcomes and failures. Suppression before an attempt is separate. Acceptance, server delivery and inbox placement are different facts. SMTP has no delivery, hard bounce or complaint receipts here.
- Each earlier rate pools supported counts over the matching attempted deliveries. For example, two SES campaigns with 1 of 3 and 4 of 4 server deliveries give 5 of 7. Two additional SMTP acceptances enter the acceptance rate but leave that server delivery rate unchanged. Differences use unrounded rates in percentage points.
- The report keeps interaction estimates and request counts separate. A dash means unavailable. An enabled campaign can have zero retained observations. Comparing rates of automated requests uses the corresponding raw requests as the denominator. Avoid inferring engagement for recipients without permission.

### Request AI priorities

With three to five prior campaigns and an active workspace model, admins and editors can choose **Run AI review** on the broadcast or comparison page. Check the provider, model and potential cost before requesting it. A paused instance keeps the local comparison available and declines this model call. The test suite contacts no live provider.

The request contains fixed instructions, available checks and per-campaign aggregate counts for attempted, accepted, delivered, bounced, complained, failed, unknown, suppressed, unsubscribed and measured interactions. It omits identifiers, audience rows, message text, dates, links and tool output. The selected provider receives its own authentication material through the configured client. The model ranks up to three applicable checks. RelayMill validates the choices and renders local figures and fixed wording in English or Simplified Chinese. A recommendation never changes the audience, approvals or delivery state.

Changed membership, selection or history can prevent a request. A stale result, unsupported reply or timeout leaves the local comparison available. Reloading does not repeat a paid call. Review choices are transient. They are not a stored transcript or part of a recovery checkpoint. The live provider's quality, load limits and fees require independent review.

Reproduce the [synthetic checks](../../RE_ENTRY.md#compare-earlier-broadcasts) before release.
