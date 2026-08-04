# Churn Analysis

> Owned by: CS — root-cause analysis of user drop-offs

## Churn Events
- None recorded (framework pre-launch; 1 founder user, active daily on Moto G84).

## Root Causes
- **Platform gap (observed):** Android/mobile users could not use the dashboard because the File
  System Access API is unsupported — a real retention risk for the Android-first target segment.
- **Local-first constraint (watch):** single-user, on-device state; multi-device sync only via
  manual snapshot — SaaS control tower (Q4) addresses this.

## Retention Actions
- **Shipped:** HTTP-first dashboard loading — Android users now see the board with zero clicks.
- **In progress:** founder device confirmation + desktop FS-API regression pass (EPIC on board).
- **Planned:** zero-click ops (ceremonies 3001-3004 running), update check on cadence, feedback
  loop closed within same day (1/1 resolved same-day).
