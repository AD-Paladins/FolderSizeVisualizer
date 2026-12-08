# TASKS — Fusión: lectura de simuladores en la lista de artefactos (A)

Desglose del trabajo. Cada tarea es una unidad conmutable. Test-first por defecto.

- **T1** — `S2-S4` — **Reutilizar la lectura de B desde A**. `ArtifactScanService.scanTool(.iosSimulator)` (y su VM) obtienen dispositivos/runtimes/datos-sin-dispositivo de `SimulatorCleanerSourceRunner` + tamaños de `SimulatorCleanerSizeMeasurement`, en vez de la lógica anterior de `SimulatorArtifactDetector`.
- **T2** — `S5-S11,S12` — **Mapeo B → `DeveloperArtifact`**. Conversor que toma la lectura de B (dispositivos, runtimes, caches, huérfanos + recomendaciones) y produce `[DeveloperArtifact]` aplicando S5-S10 y añadiendo `recomendation` (S12). Salida unificada (S11).
- **T3** — `S13` — **Agrupar en la lista**. `ToolDetailView` para `.iosSimulator` muestra los artefactos agrupados: devices / runtimes / caches / dataWithoutDevice, con encabezados de grupo y `ArtifactCard` existente.
- **T4** — `S12,S14` — **Mostrar recomendación**. `ArtifactCard` muestra la etiqueta de recomendación; `ArtifactDetailView` muestra el extra (tamaño de runtime, huérfano, recomendación) sin sobrecargar la celda.
- **T5** — todas — **Tests**. Reglas de recomendación (S5-S10), mapeo (S11-S12) y agrupación (S13), test-first.
- **T6** — todas — **Construir y verificar**. `xcodebuild` + suite; 0 fallos.
- **T7** — `S15` — **Docs y commit**. Actualizar `docs/knowledge/index.md`; commit aparte en la rama `wip/simulator-scanning-alternate`. B queda intacto (S15).

### Extensión post-fusión (S16-S19)

- **T8** — `S16-S18` — **Conservación por tipo de dispositivo**. Regla compartida
  `SimulatorCleanerSelection.keptDevices`/`keptDeviceUDIDs`; botón y pantalla de conservación con
  Apple Watch en B; mapeo A marca no conservados como `.recommended`. Test-first
  (`test_keepOnePerDeviceType_keepsLargestAvailableWatch`, probes de la regla,
  `testKeepOneMarksOnlyNonConservedDevicesAsRecommended`). Commit `d9112f2`.
- **T9** — `S19` — **UI en inglés**. Barrido completo de cadenas visibles de simuladores
  (flujo, VM, servicio de borrado, grouping, mapper, progreso del detector, `displayName`).
  Commit `d9112f2`; fixes de UI de cards en `3d4352a`.
