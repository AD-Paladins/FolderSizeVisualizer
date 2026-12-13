# Comparación face-to-face: dos formas de obtener info de simuladores

> Artefacto de **exploración** del nuevo SDD. Base para decidir el camino de la fusión.
> No fusiona nada todavía: solo compara las dos formas **actuales** de leer simuladores.

Las dos formas leen **la misma fuente de verdad** (`xcrun simctl`, CoreSimulator) pero
con modelos, comandos y salida distintos.

## 1. Las dos formas

| | Camino A — Lista de artefactos (actual) | Camino B — Nuevo lector (Simulator Cleaner) |
| --- | --- | --- |
| Módulo | `ArtifactScanService` + `SimulatorArtifactDetector` | módulo nuevo `SimulatorCleaner*` |
| ¿Dónde se usa | lista de artefactos de la app | flujo propio del Limpiador (escaneo→lista→conser→borrado) |
| Definición explícita | — | SPEC línea 27: *"No se fusiona con el scanner actual ni con el módulo de archivos."* |
| Orquestador | `ArtifactScanService` (actor) | `SimulatorCleanerFlowViewModel` (@MainActor) |
| Primitiva de ejecución | `FileSystemHelper.runProcess` | `FileSystemHelper.runProcess` (**compartida**) |
| Parseo JSON | `JSONSerialization` sobre `[String: Any]` | DTOs `Decodable` (tipados) |
| Comandos `simctl` | 2: `list devices -j`, `list runtimes -j` | 3: + `runtime list --json` |
| Tamaño de runtimes | No | Sí (`mergeRuntimes`) |
| Datos sin dispositivo (huérfanos fuera de `simctl`) | No | Sí (`findDataWithoutDevice`) |
| Recomendación / selección | No (solo `safeToDelete: Bool`) | Sí (`.recommended/.optional/.none`) |
| Conservar (1 iPhone + 1 iPad + 1 Apple Watch; mayor disponible por tipo) | Sí (S18, post-fusión) | Sí |
| Cancelar en progreso | No | Sí (flag entre operaciones) |
| GB liberados reales | No (borrado directo) | Sí (`freedBytes` = diferencia de disco) |
| Estado "No hay simuladores sobrantes" | No | Sí |
| UI en inglés | Sí | Sí (post-fusión, S19) |
| Salida | `DeveloperArtifact` (unificado con todas las herramientas) | `CleanupElement` (específico del módulo) |

## 2. Flujos de dependencias

### Camino A — `ArtifactScanService`

```text
ArtifactScanService.scanAll / scanTool (actor)
  └─ ensureDetectorsInitialized()  // construye [Xcode, Simulator, Android, ...] por protocolo
       ├─ SimulatorArtifactDetector: ArtifactDetector  (actor)
       │     └─ FileSystemHelper (actor)  runProcess / exists / directorySize / lastAccessDate / delete
       └─ ... otros detectores
  ├─ isToolInstalled?  →  detect(progress:) → [DeveloperArtifact]
  └─ agrupa en ToolArtifactSummary → ScanResult
```

- El detector es **uno más** de la lista; se dispara por protocolo.
- La salida se mezcla con la de las demás herramientas en `ScanResult`.

### Camino B — `SimulatorCleanerFlowViewModel`

```text
SimulatorCleanerFlowViewModel (@MainActor)
  ├─ startScan()
  │    ├─ SimulatorCleanerSourceRunner.parseAll() (actor)
  │    │     └─ FileSystemHelper (compartida)
  │    ├─ SimulatorCleanerSizeMeasurement (actor)  // sizes
  │    ├─ SimulatorCleanerDataWithoutDevice (helpers)
  │    └─ build CleanerScan → [CleanupElement]
  ├─ selección: SimulatorCleanerSelection
  └─ startProgress() → SimulatorCleanerDeletionService.execute() → FlowResult
```

- El módulo es **propio y cerrado**: fuente → selección → borrado → resultado, en flujo lineal con etapas.

## 3. Flujos de datos

### Camino A — dentro de `SimulatorArtifactDetector.detect`

```text
xcrun simctl list devices -j ──JSONSerialization──▶ [SimulatorDevice]
xcrun simctl list runtimes -j ──JSONSerialization──▶ [SimulatorRuntime]
   ├─ detectSimulatorDevices(devices, runtimes)  // dataPath existe → size/lastUsed/sizeBytes
   ├─ detectUnavailableDevices(devices)           // !isAvailable
   └─ detectSimulatorCaches()                     // simulatorVolumes
   └─▶ [DeveloperArtifact]   (sin recomendación, sin selección, sin orrfanos fuera de simctl)
```

### Camino B — dentro de `SimulatorCleanerFlowViewModel`

```text
startScan():
  SimulatorCleanerSourceRunner().parseAll():
     xcrun simctl list devices --json  ──Decodable──▶ [CleanerDevice]
     xcrun simctl list runtimes --json ──Decodable──▶ [CleanerRuntime]
     xcrun simctl runtime list --json  ──Decodable──▶ [CleanerRuntime]
     mergeRuntimes(list, images)                          ──▶ runtimes con sizeBytes
     findDataWithoutDevice(knownUDIDs)                    ──▶ [URL] huérfanos
  SimulatorCleanerSizeMeasurement.withDeviceSizes(devices) + cacheSize()
  CleanerScan.toCleanupElements() ──▶ [CleanupElement] + recommendation
  !hasCleanableContent ──▶ nadaToClean = true  (estado "No hay simuladores sobrantes")

startProgress():
  steps: rescan → shutdown → deleteDevices → deleteData → deleteRuntimes → deleteCache → remeter
  SimulatorCleanerDeletionService.execute(elements, simulate, isCanceled)
  └─▶ FlowResult(freedBytes, failures, isSimulated) + freeDiskBytes actualizado
```

## 4. Objetos usados

### Camino A (lista de artefactos)

- `ArtifactScanService` (actor): `PathConfig`, `ScanResult`, `ToolArtifactSummary`, cache, `deleteArtifact(s)/deleteSafeArtifacts`.
- `ArtifactDetector` (protocolo): `tool`, `detect(progress:)`, `isToolInstalled()`.
- `SimulatorArtifactDetector` (actor): `SimulatorDevice`, `SimulatorRuntime` (privados).
- `FileSystemHelper` (actor): **primitiva runProcess compartida**.
- `DeveloperArtifact`, `ArtifactRiskLevel`, `DeveloperTool.iosSimulator`.

### Camino B (Nuevo lector)

- `SimulatorCleanerFlowViewModel` (@MainActor): `Stage`, `FlowResult`.
- `SimulatorCleanerSourceRunner` (actor) + `SimulatorCleanerSourceParser` (enum `nonisolated`).
- DTOs: `DeviceDTO`, `RuntimeDTO`, `RuntimeImageDTO`.
- `SimulatorCleanerSizeMeasurement`, `SimulatorCleanerDataWithoutDevice`, `SimulatorCleanerSelection`, `SimulatorCleanerDeletionService` (actores/helpers).
- Modelos: `CleanerDevice`, `CleanerRuntime`, `CleanupElement`, `CleanupPlan`, `CleanerScan`, `CleanupRecommendation`, `CleanupElementKind`, `SimulatorDeviceType`.
- `CancellationFlag` (nonisolated, thread-safe), `DiskFreeSpace`.

## 5. Divergencias de datos (críticas para una fusión)

1. **Granularidad del dispositivo**: `SimulatorDevice` (A) trae `lastBootedAt`, `runtime` (string), `dataPath`. `CleanerDevice` (B) trae `type` (enum), `osVersion`, `availabilityError`, `sizeBytes`. No son el mismo objeto.
2. **Agrupación**: A agrupa solo por dispositivo + caches; B separa `devices / runtimes / caches / dataWithoutDevice`.
3. **Runtimes con tamaño**: B los mide (comando `runtime list`); A no.
4. **Huérfanos**: B detecta carpetas sin dispositivo en `Devices/`; A no.
5. **Recomendación**: A usa un bool `safeToDelete`; B usa enum + selección + conservación.
6. **Salida**: A produce `DeveloperArtifact` (unificado con todo); B produce `CleanupElement` (del módulo).

## 6. Puntos en común (para la fusión)

- `FileSystemHelper.runProcess` — **compartida** entre A y B.
- Misma fuente: `xcrun simctl` (CoreSimulator).
- Mismas rutas físicas: `~/Library/Developer/CoreSimulator/Devices`, `…/Caches`, `simulatorVolumes`.
- `DeveloperTool` enum compartido.
