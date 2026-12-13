# iPhone change list 5: per-user performance and diagnostics in Admin

Owner sent this after the list 4 recode, then said "full recode now" (2026-12-13 3:20 PM ET): code it in the same
version as list 4, after the list 4 items. He makes no more changes until the final build.

## Server (done, live with PR "change list 5 server")
- `POST /api/diagnostics` (auth optional; admins' own phones are skipped):
  `{ device: { deviceModel, osVersion, appVersion, mode: "simple"|"pro", textSize, gfxLevel },
     reports: [ { kind, hole?, fpsAvg?, fpsMin?, frameMsP95?, memMb?, memPeakMb?, thermal? (0-3), lowPower?, gpsAccM?,
                  batteryUsed?, minutes?, roundId?, detail? } ] }` (max 50 reports a post).
  kind: `perf` (one per hole played: avg/low fps, p95 frame ms, memory, peak, worst thermal, GPS accuracy, Low Power 0/1),
  `round` (end of round: batteryUsed %, minutes, lowPower = minutes in Low Power Mode, gpsAccM average),
  `crash` / `hang` / `cpu` / `disk` (from MetricKit diagnostic payloads; detail = short summary, max 2000 chars),
  `launch` (once per day: device info only).
  Returns `{ok, saved}`; `pending: true` means the table isn't created yet (harmless; keep sending).
- `GET /api/admin/diagnostics?days=30&user=<id>` (admins only) returns `totals`, `by_device`, `by_app_version`,
  `by_hole`, `by_os`, `by_mode`, `by_text_size`, `recent_problems`, `users[]` (name, device, versions, mode, text size,
  fps_avg, fps_low, frame_ms_p95, mem_mb, mem_peak_mb, hot_share, worst_heat, rounds, battery_per_round, gps_acc_m,
  low_power_rounds, crashes, freezes, last_seen).

## iPhone
1. **Collect without any permission prompt.** fps and frame time from the existing Admin performance overlay counter
   (run it always, cheaply, not only when the overlay shows); memory via `task_vm_info` phys_footprint;
   `ProcessInfo.thermalState`; `ProcessInfo.isLowPowerModeEnabled`; `UIDevice.batteryLevel` with battery monitoring on
   during a round only (start/end); CLLocation `horizontalAccuracy` the app already gets; `UIApplication.preferredContentSizeCategory`;
   Simple/Pro mode; model id via `utsname`. MetricKit (`MXMetricManager` subscriber) for crash/hang/CPU/disk diagnostics,
   sent on the next open. Batch and send at hole change, round end and app background; never block the UI; drop on failure.
2. **Admin > Performance** (new big button on Admin, same white-outline style): totals at top (avg fps, low fps,
   memory, peak, % of time hot, crashes, freezes, battery per round), then By phone model, By hole (fps, memory, GPS
   accuracy), By app version, Recent crashes and freezes, and a Members list; tap a member for their own numbers.
   Colour fps (green 55+, yellow 40-54, red under 40) and heat (nominal/fair normal, serious orange, critical red).
3. **Privacy:** copy the new "Performance and diagnostics" paragraph from `src/components/PrivacyTerms.jsx` into
   InfoScreens.swift. Update `docs/` App Store privacy notes: Diagnostics > Crash Data, Performance Data, Other
   Diagnostic Data, linked to the user (signed in), used for App Functionality/Analytics, not tracking.
   Also update PrivacyInfo.xcprivacy collected data types to match (NSPrivacyCollectedDataTypeCrashData,
   ...PerformanceData, ...OtherDiagnosticData).
4. Tests for the batching/cleanup code; screenshot Admin > Performance with sample data.
