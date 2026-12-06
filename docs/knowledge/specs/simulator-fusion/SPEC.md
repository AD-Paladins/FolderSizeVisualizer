# SPEC — Fusión: lectura de simuladores en la lista de artefactos (A)

> Nuevo SDD. Alcance acordado: **A (lista de artefactos) adopta la LECTURA + RECOMENDACIÓN de B**,
> y agrupa los artefactos de simuladores en su lista como hace B. **B conserva su flujo propio intacto.**

Contexto y comparación face-to-face: `COMPARISON.md`.

## Reglas (Specs)

### Lectura (A reutiliza la capa de B)

- **S1.** La lista de artefactos obtiene la información de simuladores de la **capa de lectura de B**
  (`SimulatorCleanerSourceRunner` + `SimulatorCleanerSizeMeasurement` + `SimulatorCleanerSourceParser`),
  no de la lógica propia anterior de `SimulatorArtifactDetector`.
- **S2.** El parseo usa los DTOs `Decodable` de B (`SimulatorCleanerSourceParser`), ejecutando los tres comandos:
  `xcrun simctl list devices --json`, `xcrun simctl list runtimes --json`, `xcrun simctl runtime list --json`,
  y fusiona runtimes por versión con `mergeRuntimes(listRuntimes:images:)`.
- **S3.** A detecta **datos sin dispositivo** (huérfanos) con
  `SimulatorCleanerSourceParser.findDataWithoutDevice(knownUDIDs:)`: carpetas en
  `~/Library/Developer/CoreSimulator/Devices` cuyo nombre no es un UDID de `simctl list devices`.
- **S4.** A mide tamaños con `SimulatorCleanerSizeMeasurement` (`du -sk`): `withDeviceSizes(devices)` y
  `cacheSize()`.

### Recomendación (reglas verbatim de B)

La recomendación se calcula igual que en `SimulatorCleanerGrouping.toCleanupElements()` y se mapea a
`DeveloperArtifact.safeToDelete` / `riskLevel`:

- **S5.** Dispositivo huérfano (`CleanerDevice.isOrphan == !isAvailable`) → `CleanupRecommendation.recommended`,
  motivo `"Sin usar: Xcode ya no lo reconoce"`.
- **S6.** Datos sin dispositivo → `CleanupRecommendation.recommended`, motivo `"No pertenece a ningún simulador"`.
- **S7.** Runtime viejo (no el más reciente de su plataforma) → `CleanupRecommendation.optional`,
  motivo `"No es la versión más reciente de su plataforma"`.
- **S8.** Dispositivo disponible (`!isOrphan`) → `CleanupRecommendation.none` (sin etiqueta).
- **S9.** Caché de simuladores → `CleanupRecommendation.optional`, motivo `"Se regenera sola"`.
- **S10.** Mapeo a `DeveloperArtifact`: `recommended` y `optional` → `safeToDelete: true`, `riskLevel: .safe`;
  `none` → `safeToDelete: false` (y `riskLevel: .unsafe` si el dispositivo está `booted`, `.safe` si no).

### Salida y vista (A)

- **S11.** La salida sigue siendo `DeveloperArtifact` (unificado con todas las herramientas).
- **S12.** A enriquece cada `DeveloperArtifact` de simuladores con su `recomendation`
  (`CleanupRecommendation?`) para mostrarla en la lista.
- **S13.** En la lista de la herramienta `.iosSimulator`, los artefactos se muestran **agrupados** como en B:
  **devices / runtimes / caches / dataWithoutDevice**. Cada grupo tiene un encabezado y usa el diseño
  existente `ArtifactCard`.
- **S14.** La información extra (tamaño de runtime, huérfano, recomendación) se muestra en
  `ArtifactDetailView`; la celda (`ArtifactCard`) no se sobrecarga.

### B intacto

- **S15.** El flujo propio del Limpiador (VM + 5 pantallas, conservar 1+1, cancelar en progreso,
  GB liberados, "No hay simuladores sobrantes") **no se toca**. Solo se comparte la capa de lectura.
