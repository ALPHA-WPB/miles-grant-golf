# iOS build dashboard: `ios/STATUS.json`

The unlisted page **https://www.milesgrant.golf/build/** shows the progress of the native iOS + Apple Watch app.
Most numbers come straight from GitHub (commits touching `ios/`, Swift files and lines, Xcode targets read from the
`.xcodeproj`, branch vs main, PRs, GitHub checks). The rest comes from **`ios/STATUS.json`**, which whoever builds the app
updates and pushes with their work. The page refreshes itself; nothing else needs deploying.

Data feed: `GET /api/ios-progress` (`worker/iosProgress.js`), cached 5 minutes; `?refresh=1` skips the cache,
`?branch=<name>` watches a specific branch (the page passes its own `?branch=` through).

## Which branch is shown
1. `?branch=` on the page URL, else
2. the branch whose `ios/STATUS.json` has the newest `updated` (its `branch` field can point elsewhere), else
3. a branch with ios, watch, swift, xcode or iphone in its name, else `main`.

## Format (every field optional)
```json
{
  "updated": "2026-11-29T00:30:00Z",
  "branch": "claude/ios-app",
  "phase": "Build and run in the Simulator",
  "summary": "One or two sentences on where things stand.",
  "percent": 60,
  "eta": "TestFlight by mid-December",
  "milestones": [
    { "title": "Xcode project with iPhone + Watch apps", "state": "done" },
    { "title": "Build and run in the Simulator", "state": "doing", "note": "iPhone builds; Watch next" },
    { "title": "Worker change so the apps can sign in", "state": "blocked", "note": "needs Richard's OK" },
    { "title": "TestFlight build", "state": "todo" }
  ],
  "blockers": [
    { "title": "Approve the Worker sign-in change", "needs": "Richard", "since": "2026-11-29T00:15:00Z" }
  ],
  "build": {
    "ios":   { "result": "pass", "at": "2026-11-29T00:28:00Z", "detail": "iPhone 17 Pro simulator" },
    "watch": { "result": "fail", "at": "2026-11-29T00:28:00Z", "detail": "missing asset catalog" }
  },
  "tests": { "passed": 41, "failed": 0, "at": "2026-11-29T00:27:00Z" },
  "xcode": "26.6",
  "minimumOS": { "iOS": "18.0", "watchOS": "11.0" },
  "testflight": "Not uploaded yet",
  "next": ["Fix the Watch build", "Sign-in callback for the app"],
  "log": [ { "at": "2026-11-29T00:20:00Z", "text": "Created the Xcode project" } ]
}
```
- `state`: `done`, `doing`, `todo` or `blocked`. Percent complete = done + half of doing, over all milestones
  (`percent` is used only when there are no milestones).
- `result`: `pass`, `fail` or `running`. Blockers with `"resolved": true` are hidden.
- `log`: newest first; the page shows 12.
- The repo is public: no secrets, emails or personal details in this file.
