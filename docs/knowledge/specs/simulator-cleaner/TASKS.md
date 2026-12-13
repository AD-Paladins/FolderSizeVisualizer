# Tasks: Limpiador de simuladores (Simulator Cleaner)

> Resolve all open questions in `DESIGN.md` before starting implementation.

---

## Order

Tasks must be completed in this order — each step depends on the previous.

- [x] 1. Resolve open questions in `DESIGN.md` and get sign-off
- [x] 2. Define module-local model types (`CleanerDevice`, `CleanerRuntime`, `CleanupElement`, `CleanupPlan`) with motivo/recomendación logic
- [x] 3. Implement source parsing: `simctl ... --json` via Process, `Codable` with optional fields; runtimes from `simctl list runtimes --json` and `simctl runtime list --json`; datos sin dispositivo (folders in `Devices` without UDID in simctl
- [x] 4. Implement size measurement: `du -sk` for device data paths, `du` for the cache, disk free space via the macOS volume API; async measurement with "calculando…" rows
- [x] 5. Implement grouping by motivo (Huérfanos, Datos sin dispositivo, Runtimes viejos, Disponibles, Caché) and recommendation labels
- [x] 6. Implement selection and plan logic: nothing preselected; "Marcar los recomendados"; "Conservar solo 1 iPhone y 1 iPad"; bottom bar "Se liberarán X GB"; "Revisar" disabled without selection
- [x] 7. Implement the six screens and ViewModels (Escaneo, Lista, Elegir qué conservar, Revisión, Progreso, Resultado)
- [x] 8. Implement safe deletion (fixed order, simctl commands, path safety rules, run record, modo Simular)
- [x] 9. Write tests (hand off to Tester agent)
- [x] 10. Update `../../index.md` — mark spec ✅
- [x] 11. Integrate the module into the tool list: append a `ToolArtifactSummary` for `.simulatorCleaner` (zero artifacts) in `ArtifactScanService.scanAll`, so the item appears like the others; do not wire the module's flow view into the developer mode (it is not merged into the standard tool detail style)

---

## Agent Assignments

| Tasks | Agent |
| --- | --- |
| 1 | Architect |
| 2–6 | Implementer |
| 7 | Implementer (pure SwiftUI, no Bridge Specialist) |
| 8 | Implementer |
| 9 | Tester |
| 10 | Planner or any agent closing the spec |
| 11 | Implementer |
