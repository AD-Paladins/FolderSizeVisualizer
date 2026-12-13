# Plan de Tareas y Hallazgos (Findings & Backlog)

> Estado: backlog activo. Priorizar por valor para el usuario.
> Prioridad = severidad × impacto. Marcar ✅ cuando se resuelva.

---

## Contexto del repo

- App macOS 15+ / Swift 6 / SwiftUI 5, MVVM + actores. Analiza disco por **herramientas de desarrollo** (Xcode, Simuladores, Docker, Node, Python/Venv, Rust, LLMs locales).
- ~5,700 líneas en `FolderSizeVisualizer/` + tests unitarios y UI.
- PR #19 (merged): `FileSystemHelperRunProcessTests` — coverage del timeout/termination.
- PR #20 (open, en review): `scanAll()` corre detectores en paralelo con `withTaskGroup`.
- C2 resuelto: dual-mode es intencional, no cambiar nada.
- Pipeline externo `~/Developer/ios/codegraph/` (tree-sitter → Neo4j → GraphRAG), skill `codegraph-first`.

---

## Hallazgos por severidad

### 🔴 Críticos (bug / riesgo de build o datos)

| # | Área | Finding |
| --- | --- | --- |
| C1 | `FileSystemHelper.runProcess` | Timeout 15s con escalada terminate→kill. **Resuelto por PR #19** (coverage agregado). Verificar que el timeout se aplique a todos los detectores y no cause falsos "tool not found". Ver `tools/codegraph-diagnostics.md`. |
| C2 | `ScanViewModel` / `ContentView.swift` | **Arquitectura dual-mode** (RESUELTO 2026-09-06): `ContentView.swift` + `ScanViewModel` (normal) y `ArtifactContentView` + `ArtifactScanViewModel` (developer) son dos stacks paralelos, ambos activos vía toggle `isDeveloperMode`. **No es código muerto.** Decisión del usuario: *ambos modos son intencionales, no cambiar nada.* |
| C3 | `runProcess` con `skip-hidden-files` toggle | El fix `96d945b` respeta el toggle. **Resuelto por PR #19.** Verificar que los detectores no escanean ocultos cuando está desactivado (consumo de tiempo en macOS). |

### 🟠 Altos (calidad / consistencia)

| # | Área | Finding |
| --- | --- | --- |
| A1 | `patterns/swiftui-view.md` | Documenta `@StateObject` pero la app usa `@Observable` (confirmado en `ScanViewModel`, `ArtifactScanViewModel`). Doc desactualizado. |
| A2 | `architecture/swiftui-uikit-bridge.md` y docs relacionados | El doc se llama uikit-bridge pero es **macOS puro (AppKit)**. Múltiples docs loheredan como "legacy". Normalizar terminología. |
| A3 | `specs/navigation-bridge/` | Specs/DESIGN/TASKS/TESTS existen en disco pero el índice marca N/A (SwiftUI puro, sin UIKit). Limpiar o archivar. |
| A4 | `standards/accessibility.md` | Refleja estado limitado: sin `.accessibilityLabel/Hint`, sin Dynamic Type infra, sin identifiers de test. El doc es honesto pero no hay plan de mejora. |

### 🟡 Medios (mejora / tech debt)

| # | Área | Finding |
| --- | --- | --- |
| M1 | `README.md` TODO | Pendiente: actualizar `install-ai-commands.sh` para leer estructura del repo y seguir SDD. |
| M2 | `workflows/feature.md` y `bugfix.md` | Referencian `/sdd-new` (no disponible en OpenCode) y bridge specialist (AppKit, no UIKit). Corregir referencias. |
| M3 | `agents/bridge-specialist.md` | Descripción genérica "SwiftUI ↔ AppKit"; ajustar a macOS/AppKit real del repo. |
| M4 | `docs/ux-design/specifications.md` | Referenciado en README como spec Figma-ready; confirmar que existe y está vigente. |

### 🟢 Bajos (cosmético / follow-up)

| # | Área | Finding |
| --- | --- | --- |
| B1 | `README.md` | Badge macOS dice 15.6 pero AGENTS/index dice 15+. Unificar versión. |
| B2 | `handoff-2026-08-25.md` | F4 pendiente en macOS; actualizar estado real tras los fixes recientes. |

---

## Propuesta de ejecución (orden sugerido)

1. **A1/A2/A3** — limpiar docs desactualizados (bajo costo, alto valor para futuros agentes).
2. **C2** — decidir si se elimina el escáner legacy o se marca como deprecated.
3. **A4/M2/M3** — actualizar estándares y workflows.
4. **T1** — benchmark de velocidad (ver abajo).
5. **B1/B2/M1** — cosméticos y follow-up final.

---

## Tareas nuevas

### T1 — Benchmark de velocidad de scan

**Objetivo:** Medir el tiempo real de `scanAll()` antes/después del parallel-scan (PR #20) para validar el mejora.

**Qué implementar:**

- Un `@MainActor` helper en tests que cronetee `Date()` around `scanService.scanAll(...)`.
- Reportar tiempo por detector y total en ms.
- Ejecutable via `xcodebuild test` con un `@Test` dedicado.

**Dependencias:** `ArtifactScanService`, `DeveloperTool`, `FileSystemHelper`.

---

### T2 — Reporte de dependencias Homebrew instaladas

**Objetivo:** Generar un reporte de **todas las dependencias homebrew instaladas** (no solo el cache/cellar).

**Qué implementar:**

- Nuevo detector o extensión que corra `brew list --formula` y `brew list --cask`.
- Parsear salida en `[HomebrewDependency]` (nombre, version, cask/formula, deps).
- View en la UI (DashboardView o ToolDetailView) que muestre el listado.
- Opcional: export a JSON/PDF del reporte.

**Dependencias:** `DeveloperTool.homebrew`, `FileSystemHelper.runProcess`, `CommonArtifactDetectors.swift`.

**Status:** done — commit `192f2b7` en la rama `feat/homebrew-report`. Build verde + 9/9 tests del parser.

**Cómo quedó:**

- Nuevo modelo `Models/HomebrewDependency.swift` (`nonisolated`, tipo puro) + parser
  puro `parseBrewOutput(_:kind:)` (trim, ignora enblancos/`#`, dedup por nombre
  exacto — los nombres de Homebrew son case-sensitive —, ordena case-insensitivamente),
  con `displayText` y `kind.systemImage`.
- `DeveloperArtifact`: campo propio `homebrewDependencies: [HomebrewDependency]?` (nil)
  - método `applying(homebrewDependencies:)` que añade conteo al `explanationText`.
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

---

## Tarea descartada (no implementar)

### PDF Export (`feat/export-pdf_report`) — INACTIVA

Rama creada por error. Idea: exportar el scan a PDF con `ImageRenderer`/`PDFPageRenderer`. **No era parte de la solicitud del usuario.** La rama quedó vacía (sin commits). Se puede eliminar o dejar como referencia.

---

## Estado

- [ ] C1/C3: verificación final pendiente (ver los "Verificar que..." abiertos en la tabla); C2 resuelto
- [x] T2: Reporte de dependencias Homebrew — implementado ✅
- [ ] T1: Benchmark de velocidad
- [ ] Docs actualizados (A1–A4)
- [ ] Workflows/agents corregidos (M2/M3)
- [ ] Cosméticos (B1/B2/M1)
- [ ] PDF export: descartado

---

## Follow-ups de la review manual — lentes 3 (resilience) y 4 (readability)

Rango revisado: `cf4ad8d..origin/main` (merge de #26, #20, #25 + hardening de CI).
Las lentes 1 (reliability) y 2 (risk) ya reportaron sus hallazgos (RL-M-*, RS-M-*);
los follow-ups RL-M-001/002 y RS-M-001/002 quedaron cerrados en #31.

Fortalezas observadas en la lente 3: `MonotonicProgress` evita que la barra retroceda;
`withThrowingTaskGroup` propaga cancelación en vez de commitear un scan parcial como
éxito; el orden determinista de summaries está pineado por test.

### RES-M-001 (SUGGESTION) — fallos por detector invisibles en la UI

`ArtifactScanService.scanAll` traga los errores por detector (`print` + `nil`): un
detector que falla deja el resultado parcial como éxito silencioso; el usuario no puede
distinguir "no instalado" de "el escaneo falló". El comportamiento es intencional
(JD-20-002, cubierto por test). Propuesta: exponer errores por detector en `ScanResult`
(p. ej. `detectorErrors: [String]`) para que la UI pueda mostrarlos.

### RES-M-002 (SUGGESTION) — canal de diagnóstico solo stdout

Todos los diagnósticos del scan van a `print`; en una máquina de usuario no queda log
post-mortem de un scan fallido. Propuesta (baja prioridad): canal de log estructurado
mínimo (OSLog o archivo) si algún día se quiere depurar scans ajenos.

### Lente 4 (readability): sin findings

Los modificadores de accesibilidad usan literales ingleses y `accessibilityHidden` en
elementos decorativos; el árbol de docs quedó normalizado y linheado; el ratchet de
lint está documentado en `standards/ci.md`.

## Pendientes operativos (registrados 2026-12-13)

- **Baseline de seguridad (verificar en UI)**: secret scanning, push protection y
  Dependabot security updates quedaron verificados habilitados vía API el 2026-12-13;
  el toggle de dependency graph no tiene endpoint REST para repos públicos y debe
  confirmarse en Settings → Code security and analysis. El endpoint
  `security_and_analysis` devuelve 404 con los scopes actuales del token; re-verificar
  con `gh api repos/AD-Paladins/FolderSizeVisualizer/security_and_analysis` tras
  `gh auth refresh` con scope de admin.
- **JD-25-008**: decidir si `docs/knowledge/standards/accessibility.md:5` sobreestima la
  cobertura de accesibilidad; cerrar el ítem o corregir el documento.
- **Próximo release**: commit de bump de `MARKETING_VERSION` → `git tag vX.Y.Z` →
  `git push origin vX.Y.Z`; el workflow de release construye, zippea y publica con notas
  generadas + preámbulo. Mantenerlo sin `--prerelease` para que sea el "Latest".
- **Nota cross-repo (2026-12-13)**: la sesión de SwiftyCitizen quedó cerrada — CI endurecido
  (PR #31), integración de SwiftyCitizenCore (PR #30) y Judgment Day APPROVED (PRs #33/#34).
  Pendientes de ese repo: toggles de security baseline en UI (`docs/standards/security-baseline.md`)
  y follow-ups informativos del JD (`docs/audit/judgment-day-pr30-ledger.md`). FSV sigue limpio:
  0 PRs abiertos, un solo worktree en `main`.
