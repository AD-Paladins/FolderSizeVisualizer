//
//  SimulatorCleanerToArtifact.swift
//  FolderSizeVisualizer
//
//  T1+T2 (S2-S12): A reutiliza la lectura de B (SimulatorCleanerSourceRunner,
//  SimulatorCleanerSizeMeasurement) y mapea su salida a [DeveloperArtifact] para
//  la lista de artefactos, aplicando las reglas de recomendación de B (S5-S10).
//
//  Esta función es pura y nonisolated: recibe la lectura de B (los tipos de
//  SimulatorCleanerModels) y devuelve artefactos de la lista de A. Vive separada
//  del actor `SimulatorArtifactDetector` para poder testearla sola (ver
//  SimulatorCleanerMapperTests).
//

import Foundation

nonisolated enum SimulatorCleanerToArtifact: Sendable {

    /// Ruta de la carpeta de un dispositivo:
    /// ~/Library/Developer/CoreSimulator/Devices/<UDID>
    static func devicePath(udid: String) -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Developer/CoreSimulator/Devices")
            .appendingPathComponent(udid)
    }

    /// Ruta de la caché de simuladores:
    /// ~/Library/Developer/CoreSimulator/Caches
    static func cachePath() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Developer/CoreSimulator/Caches")
    }

    /// Convierte la lectura de B en la lista de artefactos de A.
    /// Reglas de recomendación (S5-S10):
    ///  - dispositivo huérfano (!isAvailable) → .recommended, borrable.
    ///  - disponible conservado (el de mayor tamaño de su tipo: 1 iPhone,
    ///    1 iPad, 1 Apple Watch, …) → .none, no borrable; .unsafe si booted.
    ///  - disponible no conservado → .recommended, borrable (según la regla
    ///    "keep one per device type"); .unsafe si está booted.
    ///  - datos sin dispositivo → .recommended, borrable.
    ///  - runtime viejo → .optional, no borrable en A (asset de sistema).
    ///  - runtime más reciente → no aparece.
    ///  - caché → .optional, borrable.
    static func artifacts(
        devices: [CleanerDevice],
        runtimes: [CleanerRuntime],
        dataWithoutDevice: [URL],
        cacheBytes: Int64?
    ) -> [DeveloperArtifact] {
        var artifacts: [DeveloperArtifact] = []
        // Regla de conservación compartida con B: se conserva el dispositivo
        // disponible de mayor tamaño de cada tipo (1 iPhone, 1 iPad, 1 Watch…).
        let keptUDIDs = SimulatorCleanerSelection.keptDeviceUDIDs(devices)

        // Dispositivos: huérfanos (borrables) + disponibles conservados (no
        // borrables) + disponibles no conservados (borrables).
        for device in devices {
            let isOrphan = device.isAvailable != true
            let isRunning = device.state == "booted"
            let isKept = !isOrphan && keptUDIDs.contains(device.udid)

            let artifactType: String
            let recommendation: CleanupRecommendation
            let reason: String?
            let safeToDelete: Bool
            let riskLevel: ArtifactRiskLevel
            let rebuildCostEstimate: String

            // Identifica el dispositivo en la celda (nombre + OS, o
            // nombre + motivo si no está disponible): la celda no puede
            // decir sólo "Simulator Device" sin saber qué simulador es.
            let subtitle: String
            if isOrphan {
                subtitle = device.name + (device.availabilityError.map { " — \($0)" } ?? "")
            } else {
                subtitle = device.osVersion.map { "\(device.name) · \($0)" } ?? device.name
            }

            if isOrphan {
                // S5: huérfano → borrable, "No está disponible".
                artifactType = "Unavailable Device"
                recommendation = .recommended
                reason = "Unused: Xcode no longer recognizes it"
                safeToDelete = true
                riskLevel = .safe
                rebuildCostEstimate = "Recreate anytime"
            } else if isKept {
                // S5/S10: disponible conservado → .none, no borrable; booted → .unsafe.
                artifactType = "Simulator Device"
                recommendation = .none
                reason = nil
                safeToDelete = false
                riskLevel = isRunning ? .unsafe : .safe
                rebuildCostEstimate = isRunning ? "Cannot delete while running" : "Recreate in seconds"
            } else {
                // No conservado por "keep one per device type" → borrable.
                artifactType = "Simulator Device"
                recommendation = .recommended
                reason = "Not the largest \(device.type.displayLabel) available — keep one per device type"
                safeToDelete = true
                riskLevel = isRunning ? .unsafe : .safe
                rebuildCostEstimate = isRunning ? "Cannot delete while running" : "Recreate in seconds"
            }

            artifacts.append(
                DeveloperArtifact(
                    toolName: .iosSimulator,
                    artifactType: artifactType,
                    sizeBytes: device.sizeBytes ?? 0,
                    safeToDelete: safeToDelete,
                    riskLevel: riskLevel,
                    rebuildCostEstimate: rebuildCostEstimate,
                    lastUsedDate: nil,
                    // La explicación alimenta la sección "What is this?" del
                    // detalle: un dispositivo disponible no puede quedar vacío.
                    explanationText: reason ?? "Registered in Xcode. Not deleted from the artifact list; remove it from Xcode's Simulators.",
                    underlyingPaths: [devicePath(udid: device.udid)],
                    recommendation: recommendation,
                    simulatorArtifactSubtitle: subtitle
                )
            )
        }

        // Datos sin dispositivo: carpeta huérfana en Devices/.
        for url in dataWithoutDevice {
            artifacts.append(
                DeveloperArtifact(
                    toolName: .iosSimulator,
                    artifactType: "Device Data (no device)",
                    sizeBytes: 0, // B no mide las carpetas de datos huérfanas
                    safeToDelete: true,
                    riskLevel: .safe,
                    rebuildCostEstimate: "Recreate anytime",
                    lastUsedDate: nil,
                    explanationText: "Does not belong to any simulator",
                    underlyingPaths: [url],
                    recommendation: .recommended
                )
            )
        }

        // Runtimes viejos (el más reciente de todos no aparece). Regla de B, versión a versión.
        for runtime in runtimes where !isNewestRuntime(runtime, among: runtimes) {
            artifacts.append(
                DeveloperArtifact(
                    toolName: .iosSimulator,
                    artifactType: "Simulator Runtime",
                    sizeBytes: runtime.sizeBytes ?? 0,
                    // Recomendación de B (.optional) pero A no borra la ruta del
                    // runtime (asset de sistema): no borrable en A.
                    safeToDelete: false,
                    riskLevel: .unknown,
                    rebuildCostEstimate: "Reinstallable in minutes",
                    lastUsedDate: nil,
                    explanationText: "Not the latest version for its platform",
                    underlyingPaths: [],
                    recommendation: .optional,
                    simulatorArtifactSubtitle: runtime.name
                )
            )
        }

        // Caché de simuladores: borrable, opcional.
        if let cacheBytes {
            artifacts.append(
                DeveloperArtifact(
                    toolName: .iosSimulator,
                    artifactType: "Simulator Caches",
                    sizeBytes: cacheBytes,
                    safeToDelete: true,
                    riskLevel: .safe,
                    rebuildCostEstimate: "Regenerates in seconds",
                    lastUsedDate: nil,
                    explanationText: "Regenerates on its own",
                    underlyingPaths: [cachePath()],
                    recommendation: .optional
                )
            )
        }

        return artifacts
    }

    /// Regla de B: un runtime es el más reciente si ningún otro runtime tiene
    /// versión mayor. (Comparación de versión pura, igual que Grouping.)
    private static func isNewestRuntime(_ runtime: CleanerRuntime, among runtimes: [CleanerRuntime]) -> Bool {
        let current = versionComponents(of: runtime.version)
        return !runtimes.contains { other in
            other.id != runtime.id && versionIsNewer(other.version, current)
        }
    }

    private static func versionComponents(of version: String?) -> [Int] {
        guard let version else { return [] }
        return version.split(separator: ".").compactMap { Int($0) }
    }

    private static func versionIsNewer(_ a: String?, _ b: [Int]) -> Bool {
        let aComponents = versionComponents(of: a)
        guard !aComponents.isEmpty else { return false }
        var index = 0
        while index < aComponents.count && index < b.count {
            if aComponents[index] != b[index] {
                return aComponents[index] > b[index]
            }
            index += 1
        }
        return aComponents.count > b.count
    }
}
