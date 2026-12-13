# App Store Connect: App Privacy answers (iPhone app)

Keep this in step with `ios/MilesGrantGolf/PrivacyInfo.xcprivacy` and the Privacy & Terms text
(`src/components/PrivacyTerms.jsx`, copied into `ios/MilesGrantGolf/InfoScreens.swift`). Tracking: **No** for everything.

| App Store category | Data type | Linked to the user | Used for |
|---|---|---|---|
| Contact Info | Name, Email Address | Yes | App Functionality |
| Location | Precise Location | Yes | App Functionality |
| User Content | Gameplay Content (rounds, scores, shots) | Yes | App Functionality |
| Identifiers | User ID (account id) | Yes | App Functionality (see ios/QUESTIONS.md 22) |
| Diagnostics | Crash Data | Yes (signed in) | App Functionality, Analytics |
| Diagnostics | Performance Data | Yes (signed in) | App Functionality, Analytics |
| Diagnostics | Other Diagnostic Data | Yes (signed in) | App Functionality, Analytics |

Diagnostics (change list 5, 2026-12-13): frame rate and frame time, app memory, thermal level, Low Power Mode,
battery used per round, GPS accuracy per hole, text size, Simple/Pro mode, phone model, iOS and app version, and
MetricKit crash, freeze, CPU and disk reports. No permission prompt is involved. Sent to POST /api/diagnostics,
shown only to admins (Me > Admin > Performance) and deleted with the account. Guests' reports carry no account.
