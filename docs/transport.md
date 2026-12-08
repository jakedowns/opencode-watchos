# Transport, battery, and push

## Transports

The Watch has two ways to reach the same snapshot:

1. **Direct** (`OpenCodeAPI`): LAN or cellular, using the server address and token
   stored on the Watch. This is the fallback and the independent path. It works
   when the iPhone is off, out of range, or has no route.
2. **Phone relay** (`Watch/PhoneRelay.swift` + `App/WatchSync.swift`): when
   `WCSession.isReachable`, the Watch asks the iPhone for a `WatchSnapshot` over
   WatchConnectivity. The iPhone builds it with the same `SnapshotService` the
   Watch uses, so the UI cannot diverge. The Watch radio stays asleep.

The relay has a 4-second budget; no answer, an error, or an unreachable phone
falls straight through to the direct client. Actions (approve, answer, reply,
stop) are still sent directly today, so a relay timeout can never double-apply a
mutation. 409 responses are treated as “already settled”.

## WatchConnectivity threading

`WCSession` delivers delegate callbacks and message replies on its own utility
operation queue, never on the main thread. Closures written inside a
`@MainActor` type inherit main-actor isolation, and Swift 6 then asserts the
executor at runtime — the app dies with `EXC_BREAKPOINT` (SIGTRAP) inside
`dispatch_assert_queue_fail` the first time the phone answers.

So: every `sendMessage` reply/error handler, timer and completion closure in
`PhoneRelay` lives in a `nonisolated` function, and every `WCSessionDelegate`
method is `nonisolated` and hops to the main actor with `Task { @MainActor in }`.
Keep new callbacks in that shape.

## Cadence

The active cadence is a setting, 15 / 25 / 30 seconds, on both screens. The iPhone
sends its choice to the Watch over WatchConnectivity.

- Active run or pending request: the chosen cadence.
- Idle: at least 60 seconds.
- Low Power Mode: 120 seconds.
- Backgrounded: the app is suspended; no timer runs.

The Watch server sheet shows the last refresh’s request count and duration, or
“via iPhone” when the relay answered.

## What was deliberately reduced

- **Previews:** only working or waiting sessions (max 3) are fetched on a poll.
  An idle session’s preview is fetched when it is opened. Previous previews are
  kept in the cache.
- **Pending requests:** reads are still directory-scoped, at most four
  directories, because each one boots that directory’s service graph. The phone
  relay performs the same bounded read.
- **Complication:** reads the glance the app wrote; it performs no network
  requests. The app reloads timelines after a poll. Freshness therefore follows
  the app/push, not a background timer.
- **Cache:** the last snapshot is persisted per server and shown while
  reconnecting or offline; “No sessions yet” only appears after a successful
  empty response.

## APNs options

The existing OpenCode notify relay (`anomalyco/opencode-mobile/relay`) is a
stateless Cloudflare Worker. It registers a device token with
`POST /v2/register` and turns a server callback into an APNs alert. Its
`APNS_TOPIC` is a single bundle ID, and the event it currently forwards is
“session finished”.

That means the iOS relay cannot deliver to the Watch as-is: APNs requires the
topic to match the receiving app’s bundle ID. The options are:

### A. Second relay deployment (watch topic)

Deploy the same Worker with `APNS_TOPIC=com.jakedowns.ocwatch.watchkitapp` and
`environment=development` for the sandbox. The Watch registers its own APNs token,
and pairs its callback with the server plugin using its own key.

- No changes to the existing relay or iOS app.
- Independent of the phone; works over cellular.
- Costs a second Worker, URL, secrets and rate limiter.
- Still only receives the events the server plugin sends.

### B. Per-registration topic in the existing relay

Add a topic to the sealed registration payload, allow-list the two bundle IDs,
and send APNs with that topic. One deployment serves the iPhone and Watch.

- One Worker, one rate limiter, no duplicate secrets.
- Requires a change to the shared relay repo and a deploy.
- More validation/security surface; test both clients.

### C. Phone-forwarded push

Leave the relay and iOS app untouched. The iPhone receives the push (or detects
a change while active) and forwards it to the Watch over WatchConnectivity.

- Zero new APNs or relay work; works with the current relay.
- Phone must be online/awake; iOS background limits apply; not independent on
  cellular. Best as a stopgap, not the final path.

### D. Session-finish alerts only

Register the Watch with a watch-topic relay and accept the relay’s current
“session finished” event.

- Smallest backend change.
- Does not solve “needs you”: a pending permission or question needs a server
  event. Add a plugin hook on `permission.asked` / `form.created` that POSTs to
  the relay (the existing box format can carry a title, body, session ID and
  status). Without that hook, push only says a run ended.

## App Store impact

- **Development builds:** no App Store. Enable Push Notifications on the Watch
  app (`aps-environment=development`), use a development profile, and send to
  the APNs sandbox with the team’s `.p8` key.
- **TestFlight:** an App Store Connect app record and uploaded build are needed;
  internal testers do not need Beta App Review, external testers do. Use
  production APNs.
- **Public App Store:** App Review and production APNs.

The relay is server-side; it does not require the app to be on the App Store.
Development push only requires the sandbox key and a device token.

## Recommendation

For a genuinely independent Watch: **Option A + a permission/form event hook**.
For a single deployment and if the relay can be changed: **Option B**. Use
**Option C** only as a stopgap while the watch-topic relay is set up.

The Watch client work needed for A or B is the same: request notification
authorization, register with APNs, POST the token to `/v2/register` with the
right environment, pair the callback with the server, handle the notification,
and deep-link to the session.
