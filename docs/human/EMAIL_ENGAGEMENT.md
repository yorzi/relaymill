# Email engagement

## Before enabling

Tracking starts off. Keep it off until the operator has reviewed the disclosure, consent collection, retention, backup access, logs and public origin. The local checks use synthetic recipients only. They grant no permission to send or track live messages.

1. For an already verified sender, the optional boolean `tracking_enabled: true` belongs in that SES marketing entry or the SMTP account's nested `marketing` settings. Use protected instance configuration. Keep keys and real settings out of Git. The setting is part of the approved sender profile. Review a fresh submission after a change.
2. In the contact's email topic permissions, an admin or editor opens **Open and click tracking**. Record the source of the separate permission, grant time and absolute event retention deadline in UTC. Confirm the disclosed purpose and duration. Use a short reference to the evidence. Do not enter secrets. A marketing permission alone never enables measurement.
3. Check the approval for the Studio Letter HTML format. Only consent recorded before submission for that topic and address version can be used. A later grant needs a new submission. The plain part, previews, local preparation and unsubscribe controls stay direct. Use public, non-personalized content URLs. Report labels show the host and path, omitting query and fragment. Avoid personal data in paths.

## Read the report

Refresh delivery results to see retained image and link requests, automated subsets and the five leading links. An estimated opener has at least one qualifying pixel request or link click. A qualifying click counts even if images are blocked. Totals count each delivery once across attempts. Suppression, provider responses, delivery receipts and unsubscribe evidence are independent. No request establishes inbox placement, identity or an actual read.

One invisible, non-focusable probe in each measured HTML message flags clicks on that delivery within five seconds either side of a probe. Probe requests do not count as ordinary clicks. Requests under two seconds from the start of the attempt count as automated unless the browser indicates a user-initiated navigation. Recognized user-agent markers for Apple Mail Privacy Protection, GoogleImageProxy, Proofpoint, Mimecast and Barracuda also count as automated. These are heuristics. Forwarding, caching, shared networks and unrecognized scanners can distort the result. Recent estimates can fall after a probe arrives.

## Stop or erase measurement

- **Revoke tracking consent** stops recording and deletes that grant's events in the same transaction. This leaves email subscription status unchanged. Revoke an expired record before entering a fresh, later grant. Restoring a prior grant must never reactivate old links for measurement.
- The report excludes expired events immediately. The production scheduler runs `ExpireEngagementEventsJob` every minute. Verify workers are running. In a paused maintenance copy, run `bin/rails runner 'ExpireEngagementEventsJob.perform_now'` before taking the comparison checkpoint. The deadline governs interaction rows. Consent evidence and registered message destinations serve separate purposes and survive event expiry.
- Topic withdrawal, changed address, unavailable sender profile and dispatch pause stop new measurements. Existing events remain until the deadline or separate revocation. Deleting the contact removes dependent consents and events.
- Event rows have no raw IP or user agent. Treat URL tokens, proxy logs, request logs, throttle storage and snapshots separately. Exclude query strings from access logs, restrict access and apply the agreed retention policy to each copy. The initial throttle is 240 requests per IP per minute across `/mail/`. Shared proxies may be limited, including clicks.

## Keep links working

The click endpoint requires a matching encrypted token, message attempt and URL identifier. It uses the registered HTTP or HTTPS destination and returns a 302 without accepting a reader-supplied URL. A valid registered link still resolves after tracking stops. Preserve the original public origin, key material, attempt references and link registry when [rolling back](UPGRADE_DRILL.md#preserve-engagement-links). Never use the report to authorize a resend.

For local reproduction follow the [engagement checks](../../RE_ENTRY.md#review-email-engagement). Live clients, provider behavior and AI-assisted campaign review remain unverified.
