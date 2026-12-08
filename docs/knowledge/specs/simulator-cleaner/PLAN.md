# Plan: Limpiador de simuladores (Simulator Cleaner)

> Status: Implemented — phases Explore → Spec → Design → Tasks → Implement / Test / Verify all complete. Three acceptance criteria (cancel in Progreso, GB released = real disk difference, "No hay simuladores sobrantes") and the integration tests of `TESTS.md` are deferred to a follow-up.

## Objective

Add the "Simulator Cleaner" module — implementing the "Limpiador de simuladores de Xcode" spec — as a new item in the module list of the developer mode, **coexisting** with the existing artifact scanner.

## Decisions (resolved)

1. **Conviven**: the existing scanner (models, detectors, views) is not modified.
2. **Separate models**: the new module defines its own entities — Dispositivo, Runtime, Elemento de limpieza, Plan de limpieza — and its own data sources (simctl `--json`, `du -sk`, disk free API) and its own deletion service (simctl commands in the fixed order).
3. **Reusable**: only generic infrastructure (SwiftUI, Foundation/Process, system Swift utilities).
4. Same target as the app.
5. Mode "Simular" and tolerant JSON decoding are requirements of this phase.
6. The new module is another item in the module list of the developer mode (like Xcode, Android, iOS Simulators, etc.).

## Scope

- Scan simulators via `xcrun simctl ... --json` (Codable, tolerant to schema changes between Xcode versions).
- Measure sizes (`du -sk` for device data paths; `du` for the cache), disk free space via the macOS volume API.
- Group elements by motivo: Huérfanos, Datos sin dispositivo, Runtimes viejos, Disponibles, Caché de simuladores.
- Selection and cleanup plan: nothing pre-selected; "Marcar los recomendados" marks only huérfanos and datos sin dispositivo; conservation preserves the largest available device of each type (iPhone, iPad, Apple Watch, Apple TV, Vision) and the runtimes the kept devices need. Shared with the iOS Simulators artifact list since the fusion (see `../simulator-fusion/SPEC.md` S16-S18). UI is in English since the fusion (S19).
- Safe deletion via `simctl` commands in the fixed order, with path safety rules; Simular mode walks the flow without deleting.

## Phases (SDD)

- [x] Explore
- [x] Spec (`SPEC.md`)
- [x] Design (`DESIGN.md`)
- [x] Tasks (`TASKS.md`)
- [x] Implement / Test / Verify
- [x] Archive (update `../../index.md`)

## Open questions

Resolved:

- Exact name of the new module entry in the module list of the developer mode: **"Limpiador de simuladores"**.
- Placement of the six screens: the "Limpiador de simuladores" item enters the tool list like the other tools (a `ToolArtifactSummary` with zero artifacts); the developer mode does not show the module's full flow in place of the standard tool detail (the flow files exist but are not wired into the developer mode).
