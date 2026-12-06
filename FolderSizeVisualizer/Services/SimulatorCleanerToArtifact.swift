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
    ///  - disponible → .none, no borrable; .unsafe si está booted.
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

        // Dispositivos: huérfanos (borrables) + disponibles (no borrables).
        for device in devices {
            let isOrphan = device.isAvailable != true
            let isRunning = device.state == "booted"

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
                reason = "Sin usar: Xcode ya no lo reconoce"
                safeToDelete = true
                riskLevel = .safe
                rebuildCostEstimate = "Recreate anytime"
            } else {
                // S5/S10: disponible → .none, no borrable; booted → .unsafe.
                artifactType = "Simulator Device"
                recommendation = .none
                reason = nil
                safeToDelete = false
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
                    explanationText: reason ?? "",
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
                    explanationText: "No pertenece a ningún simulador",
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
                    explanationText: "No es la versión más reciente de su plataforma",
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
                    rebuildCostEstimate: "Regenera en segundos",
                    lastUsedDate: nil,
                    explanationText: "Se regenera sola",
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
