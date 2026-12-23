# Lightning push alerts (APNs)

The Worker checks lightning every minute (cron in `wrangler.jsonc`) and pushes an alert to every registered
iPhone when the state changes: lightning within 20 miles, closer (under 10 mi, then under 5 mi), and all clear
after 30 minutes with no strike that close. Same rule as the app (`ios/MGGKit/Sources/MGGKit/Lightning.swift`).
Code: `worker/push.js`. Tables: `migrations/0003_push_devices.sql`.

**Status 2026-12-22:** all five setup steps below are done. Apple answered 200 to a push from the Worker, so a Worker
`fetch()` does reach APNs. Arrival on a real iPhone is still to be confirmed.

## What Richard needs to do (once)

1. **Create an APNs key** in the Apple Developer portal: Certificates, Identifiers & Profiles > Keys > "+".
   Name it "MGG APNs", tick **Apple Push Notifications service (APNs)**, choose "Sandbox & Production",
   Continue > Register > **Download** the `AuthKey_XXXXXXXXXX.p8` (Apple lets you download it only once).
   Note the **Key ID** (the 10 characters in the file name). Keep the `.p8` with the other secrets
   (`~/.config/cloudflare/`, chmod 600, and the password manager). Never commit it.
   (The existing Sign in with Apple key can't send pushes unless APNs was ticked when it was made, so a new key is simplest.)
2. **Turn on Push Notifications for the App ID** `golf.milesgrant.app` (Identifiers > the app > Capabilities >
   Push Notifications). Xcode's automatic signing usually does this on the next signed build.
3. **Add two Worker secrets** (APPLE_TEAM_ID is already set):
   ```
   npx wrangler secret put APNS_KEY_ID          # the 10-character Key ID
   npx wrangler secret put APNS_KEY_P8 < ~/.config/cloudflare/AuthKey_XXXXXXXXXX.p8
   ```
   The whole file, including the BEGIN/END lines, is fine.
4. **Apply the database migration** (a remote D1 schema change, so it needs your OK):
   `npx wrangler d1 migrations apply miles-grant-golf --remote`
5. Merge the server PR (deploys the cron and the `/api/push/register` route).

Until the secrets exist the cron still tracks lightning but logs "APNs secrets not set" and sends nothing.

## API

- `POST /api/push/register` `{ "token": "<hex>", "env": "sandbox"|"production", "platform": "ios", "alertsEnabled": true }`
  Signed in or not. With `Authorization: Bearer <session>` the device is linked to the account
  (deleting the account sets it back to null). Debug builds use `sandbox`; TestFlight and App Store use `production`.
- `DELETE /api/push/register` `{ "token": "<hex>" }`

## How it behaves

- State lives in D1 (`push_state`: `lightning` = alert state, recent strikes within 20 mi and the current event;
  `apns_jwt` = the provider token, reused for 50 minutes as Apple requires).
- Each event has a sequence number; each device remembers the last one it was sent (`push_devices.last_event`).
  A run sends to at most 30 devices (Workers subrequest limit); the rest get it on the next minute's run.
  Events older than 30 minutes are not sent. A new device starts at the current event (no stale alert).
- If the satellite data is unavailable or more than 10 minutes old, the state is held (no false "all clear").
- APNs answers 410, `BadDeviceToken` or `DeviceTokenNotForTopic` remove the device. 429/5xx retry next minute.
  A rejected provider token is discarded and rebuilt on the next run.
- Pushes use `apns-collapse-id: lightning`, the same id as the app's own local notification, so the newer one
  replaces the older one in Notification Center.

## Checking it

- Unit checks for the pure parts: `node worker/push.test.js`. On a Mac with no Node: copy `worker/` somewhere,
  replace `from 'jsfive'` in `lightning.js` with a stub module, add `atob`/`btoa`/`TextEncoder` shims and run
  `jsc -m` on a file that imports them and then `push.test.js`.
- Simulator: `xcrun simctl push <device> golf.milesgrant.app ios/tools/lightning-push.apns`.
- After deploy: Workers dashboard > the Worker > Logs, filter "push:".

## HTTP/2

APNs only speaks HTTP/2. This was an open risk; on 2026-12-22 a push sent from the Worker got a 200 and an apns-id from Apple.
Plain pushes log Apple's answer (`push: plain <env> <status> <reason>`).
