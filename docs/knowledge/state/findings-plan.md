# Plan de Tareas (Findings & Backlog)

> Estado: backlog activo. Priorizar por valor para el usuario.

## Contexto del repo

- App macOS 15+ / Swift 6 / SwiftUI 5, MVVM + actores. Analiza disco por **herramientas de desarrollo**.
- PR #19 (merged): `FileSystemHelperRunProcessTests` — coverage del timeout/termination.
- PR #20 (merged): `scanAll()` corrie detectores en paralelo con `withTaskGroup`.
- C2 resuelto: dual-mode es intencional, no cambiar nada.

---

## Tareas nuevas

### T1 — Benchmark de velocidad de scan

**Objetivo:** Medir el tiempo real de `scanAll()` antes/después del parallel-scan (PR #20) para validar el mejora.

**Qué implementar:**
- Un `@MainActor` helper en tests que cronetee `Date()` around `scanService.scanAll(...)`.
- Reportar tiempo por detector y total en ms.
- Ejecutable via `xcodebuild test` con un `@Test` dedicado.

**Dependencias:** `ArtifactScanService`, `DeveloperTool`, `FileSystemHelper`.

**Status:** done — `FolderSizeVisualizerTests/ScanAllBenchmarkTests.swift`: helper `@MainActor` con `Date()` alrededor de `scanAll(progress:)`, grabación de mensajes de progreso con timestamps, reporte total + por detector (ms) impreso; test dedicado `scanAllReportsTotalAndPerDetectorTimingInMs`.

---

### T2 — Reporte de dependencias Homebrew instaladas

**Objetivo:** Generar un reporte de **todas las dependencias homebrew instaladas** (no solo el cache/cellar).

**Qué implementar:**
- Nuevo detector o extensión que corra `brew list --formula` y `brew list --cask`.
- Parsear salida en `[HomebrewDependency]` (nombre, version, cask/formula, deps).
- View en la UI (DashboardView o ToolDetailView) que muestre el listado.
- Opcional: export a JSON/PDF del reporte.

**Dependencias:** `DeveloperTool.homebrew`, `FileSystemHelper.runProcess`, `CommonArtifactDetectors.swift`.

**Status:** done. Commit con el mensaje `feat: add Homebrew installed-dependencies report (T2)` en `wip/simulator-scanning-audit`. Build verde + 9/9 tests del parser.

**Cómo quedó:**
- Nuevo modelo `Models/HomebrewDependency.swift` (`nonisolated`, tipo puro) + parser
  puro `parseBrewOutput(_:kind:)` (trimea, ignora enblancos/`#`, dedup por nombre
  exacto — los nombres de Homebrew son case-sensitive —, ordena case-insensitivamente),
  con `displayText` y `kind.systemImage`.
- `DeveloperArtifact`: campo propio `homebrewDependencies: [HomebrewDependency]?` (nil)
  + método `applying(homebrewDependencies:)` que añade conteo al `explanationText`.
  Se usó un campo **separado** de `installedPackages` para no disparar el gate
  `isVenv` (ese sigue dependiendo solo de venv), así no aparece UI de Backup para Homebrew.
- `CommonArtifactDetectors.detectHomebrewCache()` enriquece el Cellar con
  `fetchInstalledDependencies()` (corre `brew list --formula` y `brew list --cask`,
  timeout 20s, lista vacía si `brew` no es ejecutable) y `resolveBrewBinary()`.
- `ArtifactDetailView.swift`: sección nueva "Homebrew Dependencies" (botón *Copy List*,
  ≤15 filas inline sino scrollable), gata en `toolName == .homebrew`, antes del bloque venv.
- Tests: `HomebrewArtifactDetectorTests.swift` (9 tests del parser).

**Detalle menor:** `resolveBrewBinary` usa `DeveloperPaths.devToolPath(...)` con la
  categoría `devTool`; funciona (binarios en `/opt/homebrew/bin`, `/usr/local/bin`),
  pero conceptualmente un package manager no es `devTool`. Opcional: categoría
  `packageManager` en `DeveloperPaths`.

**Nota de verificación:** el `audit` automático no corre en esta sesión (necesita un
  modelo local en `localhost:8081`, caído). Se verificó con `xcodebuild build` +
  `xcodebuild test` — verdes.

---

### T3 — iOS Simulator Scanning: reimplementado ✅ done

**Status:** done (reimplemented). Commit `46909bf` en `wip/simulator-scanning-audit`. Build verde + 50/50 tests.

**Resolución:** se eligió reimplementar (no descartar). Se eliminaron los 7 archivos muertos/no compilables (`VolumeDetector`, `IOSimulatorScanner`, `IOSimulatorDetector`, `SafetyAssessment`, `IOSSimulatorArtifact`, `SimulatorVolumeArtifact`, `SimulatorDeviceTypeArtifact`), se implementó la detección de volúmenes huérfanos en `SimulatorArtifactDetector`, se añadieron los `PathConfig` simulador faltantes en `ArtifactScanService` y se incluyeron unit tests (`SimulatorArtifactDetectorTests`).

**Nota de audit:** el audit automático con Tiel no funcionó (el modelo alucina llamadas a herramientas en la API OpenAI-compatible plana); se hizo revisión manual — sin BLOCKER/MAJOR. Los `print` de diagnóstico en `SimulatorArtifactDetector`/`ArtifactScanService` son preexistentes (fuera de alcance T3).

**Contexto original (bloqueadores):** The current commit brings a new (uncommitted) feature for scanning iOS simulator devices/volumes: `VolumeDetector.swift`, `IOSimulatorScanner.swift`, `IOSimulatorDetector.swift`, `SafetyAssessment.swift`, `IOSSimulatorArtifact.swift`, `SimulatorVolumeArtifact.swift`, `SimulatorDeviceTypeArtifact.swift`, plus modifications to `SimulatorArtifactDetector.swift` and `ArtifactDetector.swift`.

**VERDICT: BLOCK** — 7 compilation-blocking errors + incomplete logic.

**BLOCKER (compilation):**
1. `VolumeDetector.swift:15` — `FileManager.default.fileURLs` does not exist. Use a real path (e.g. `/Library/Developer/CoreSimulator/Volumes`).
2. `VolumeDetector.swift:127,132-134,139` — `SimulatorDevice` has no `version`; `state` is `String`, not `SimulatorDeviceState`. Map with `rawValue` and resolve `version`.
3. `IOSimulatorScanner.swift:37` — assigned to `Configuration.progressCallback`, which is `static let` (and synchronous). Redesign (pass as a parameter to `scanVolumes`).
4. `IOSimulatorScanner.swift:64` — mutates `volume.rebuildCostMinutes` in a `for-in` (element is a `let`).
5. `IOSimulatorScanner.swift:76,92` — `state: volume.state` (`SimulatorDeviceState`) goes into `IOSSimulatorArtifact(state: String?)`. Missing `.rawValue`.
6. `IOSimulatorScanner.swift:10` + `IOSimulatorDetector.swift:10` — `import AsyncFlow` undeclared (no Package.swift/Podfile nor in pbxproj) and unused. Remove it.
7. `SafetyAssessment.swift:14` — `guard let` on `artifact.artifactType`, which is not optional.

**MAJOR (logic):**
- `VolumeDetector.swift:115-118` — `checkDeviceAssignment` always `return nil` → `scanVolumes` returns empty. Stub detector.
- `VolumeDetector.swift:82-111` — `extractUDID` dead/illogical code (`components`, `versionRegex`, `start` unused).
- `IOSimulatorDetector.swift:43-54` — duplicated fake artifacts (`placeholder-udid-1`), ignores loop variables.
- `IOSimulatorScanner.swift:13,48-56` — mutates `@Published` off the main actor (class without `@MainActor`).
- `VolumeDetector.swift:159-164` — `isOldXcode` returns `true` by default when there is no version.

**MINOR:**
- `ArtifactDetector.swift:374/383`, `368/385`, `370/387` — duplicate path constants (CORE-3).
- `SafetyAssessment.swift:20-21` — unlocalized UI strings (IOS-6).
- CORE-8: no tests for the feature.

**Pending decision:** finish implementing the detector (with `simctl`) or discard the feature? Fix the compilation BLOCKERs first in any case.

---

## Tarea descartada (no implementar)

### PDF Export (`feat/export-pdf_report`) — INACTIVA

Rama creada por error. Idea: exportar el scan a PDF con `ImageRenderer`/`PDFPageRenderer`. **No era parte de la solicitud del usuario.** La rama quedó vacía (sin commits). Se puede eliminar o dejar como referencia.

---

## Estado

- [x] **T1: Benchmark de velocidad — implementado (ScanAllBenchmarkTests)** ✅
- [x] **T2: Reporte de dependencias Homebrew — implementado** ✅
- [x] **T3: iOS Simulator Scanning — reimplementado (commit 46909bf)** ✅
- [ ] PDF export: descartado
