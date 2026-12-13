# Design: Limpiador de simuladores (Simulator Cleaner)

> Status: Implemented — open questions resolved and implementation started; three acceptance criteria (cancel in Progreso, GB released = real disk difference, "No hay simuladores sobrantes") and the integration tests of `TESTS.md` are deferred to a follow-up (tracked as open in `SPEC.md` / `TESTS.md`).

## Core Types

New, module-local types. They do not reuse `DeveloperArtifact`, `SimulatorDevice`, `SimulatorRuntime` or any other existing model.

```swift
// Dispositivo (CleanerDevice evita colisión con el SimulatorDevice existente)
enum SimulatorDeviceType: String, Codable, CaseIterable {
    case iphone, ipad, watch, tv, vision
}

struct CleanerDevice: Identifiable, Sendable {
    let udid: String
    let name: String
    let type: SimulatorDeviceType
    let osVersion: String?
    let state: String          // "booted" / "off"
    let isAvailable: Bool
    let availabilityError: String?
    let sizeBytes: Int64?
    var isOrphan: Bool { !isAvailable }
}

// Runtime (CleanerRuntime evita colisión con el SimulatorRuntime existente)
struct CleanerRuntime: Identifiable, Sendable {
    let id: String
    let name: String          // "iOS 18.2"
    let version: String?
    let isAvailable: Bool
    let sizeBytes: Int64?
}

// Elemento de limpieza
enum CleanupElementKind: String {
    case device, runtime, cache
}

enum CleanupRecommendation: String {
    case recommended, optional, none
}

struct CleanupElement: Identifiable, Sendable {
    let id: String
    let kind: CleanupElementKind
    let name: String          // visible name
    let bytes: Int64?
    let reason: String?       // motivo
    let recommendation: CleanupRecommendation
    var isSelected: Bool
    var isBlocked: Bool
}

// Plan de limpieza
struct CleanupPlan: Sendable {
    let elements: [CleanupElement]
    let preservedDeviceUDIDs: [String]
    var totalBytesToRelease: Int64 {
        elements.filter(\.isSelected).reduce(0) { $0 + ($1.bytes ?? 0) }
    }
}
```swift

// Resultado del escaneo del módulo
struct CleanerScan: Sendable {
    let devices: [CleanerDevice]
    let runtimes: [CleanerRuntime]
    let cacheElement: CleanupElement?
    let dataWithoutDeviceElements: [CleanupElement]
    let freeDiskBytes: Int64?
}

## Service Interfaces

```swift
actor SimulatorCleanerDeletionService {
    // Escaneo: reúne dispositivos, runtimes, caché, datos sin dispositivo y espacio libre
    func scan(progress: @Sendable @escaping (Double, String) async -> Void) async throws -> CleanerScan

    // Construye el plan a partir de la selección (nada preseleccionado)
    func makePlan(from selection: Set<String>) -> CleanupPlan

    // Borrado en el orden fijo de la spec; `simulate: true` no borra nada
    func execute(plan: CleanupPlan, simulate: Bool) async -> CleanupExecutionResult
}
```

Deletion operations (fixed order): re-scan → `simctl shutdown <UDID>` → `simctl delete <UDID>` (orphans: `simctl delete unavailable`) → delete data-without-device folders (only if UDID still absent) → `simctl runtime delete <id>` (only if no preserved device depends on it) → delete cache folder (exact path) → re-measure disk free.

> Estructura real en código (el diseño previo decía `SimulatorCleanerService`): `SimulatorCleanerDeletionService` (actor, borrado seguro) en `Services/SimulatorCleanerDeletionService.swift`; parseo y medición en `Services/SimulatorCleanerSourceParser.swift`, `Services/SimulatorCleanerSizeMeasurement.swift`, `Services/SimulatorCleanerGrouping.swift`, `Services/SimulatorCleanerSelection.swift`; y el flujo de 6 pantallas en `ViewModels/SimulatorCleanerFlowViewModel.swift` + `Views/SimulatorCleaner/SimulatorCleanerFlowScreens.swift`.

## Data Flow

```text
SwiftUI Views (6 screens: Escaneo, Lista, Elegir qué conservar, Revisión, Progreso, Resultado)
    │ ViewModel (@Observable, MainActor)
    ▼
SimulatorCleanerDeletionService (actor)
    │ Sources (own): Process + `simctl ... --json` (Codable, optional fields),
    │               du -sk / du (sizes), macOS volume API (free space)
    ▼
Model types (CleanerDevice, CleanerRuntime, CleanupElement, CleanupPlan)
```

Grouping rules: Huérfanos (device not available), Datos sin dispositivo (folders in Devices without UDID in simctl), Runtimes viejos (runtime not the newest of its platform), Disponibles, Caché de simuladores.

## Reuse decisions

**Reused (generic only):**

- SwiftUI patterns, @Observable ViewModels (per `standards/swiftui.md`).
- Process running utilities with timeout (pattern from existing `FileSystemHelper.runProcess`).
- System Swift utilities.

**Not reused (module-local):**

- `DeveloperArtifact`, `SimulatorDevice`, `SimulatorRuntime`, `SimulatorArtifactDetector`, existing deletion by `underlyingPaths`.

## Open Questions

- [x] Exact name of the new module entry in the module list of the developer mode: "Limpiador de simuladores".
- [x] Placement of the six screens: the "Limpiador de simuladores" item enters the tool list like the other tools (a `ToolArtifactSummary` with zero artifacts); the developer mode does **not** show the module's full flow in place of the standard tool detail (the flow files exist but are not wired into the developer mode).
- [x] Whether "Datos sin dispositivo" folders are individual rows or one aggregated row per folder: **una fila por carpeta** (cada carpeta sin UDID en `Devices` es una fila dentro del grupo "Datos sin dispositivo").
- [x] Naming of the model types in code: `CleanerDevice`, `CleanerRuntime`, `CleanupElement`, `CleanupPlan`, `CleanerScan` (module-local, to avoid collision with the existing `SimulatorDevice`/`SimulatorRuntime`).

## Disk free space

`DiskFreeSpace.availableBytes()` (`FolderSizeVisualizer/Utilities/DiskFreeSpace.swift`) es el fallback para obtener los bytes disponibles del volume raíz. La spec también menciona `volumeAvailableCapacityForImportantUsage` (propiedad de `URLResourceValues`, declarada en el interface de Foundation bajo `.../MacOSX.sdk/System/Library/Frameworks/Foundation.framework/Versions/C/Modules/Foundation.swiftmodule/arm64e-apple-macos.swiftinterface`); el cálculo por `statfs` se usa mientras esa API no esté disponible.
