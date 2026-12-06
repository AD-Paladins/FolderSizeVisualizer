//
//  SimulatorArtifactDetector.swift
//  FolderSizeVisualizer
//
//  T1+T2 (S2-S12): la lista de artefactos de A reaprovecha la LECTURA de B
//  (SimulatorCleanerSourceRunner + SimulatorCleanerSizeMeasurement) y mapea su
//  salida a [DeveloperArtifact] (SimulatorCleanerToArtifact). B sigue con su
//  propio flujo de limpieza intacto.
//

import Foundation

/// Detector para la herramienta de simuladores de Xcode.
/// Reaprovecha la capa de lectura del módulo Limpiador de simuladores (B):
/// mismo parser `Decodable`, mismos comandos de Xcrun, mismas rutas. La salida
/// de B se mapea a la lista de artefactos de A con recomendación y agrupación.
///
/// Reglas:
///   1. Solo un dispositivo por vez (implementado en el ViewModel, no aquí).
///   2. Escaneo en segundo plano → `progressHandler` informa avance por % y estado.
///   3. Sin cancelación: no tiene flujo de cancelación.
///   4. Resultado en segundo plano → `[DeveloperArtifact]`.
nonisolated final class SimulatorArtifactDetector: @unchecked Sendable, ArtifactDetector {

    /// Herramienta que detecta: simuladores de Xcode.
    let tool: DeveloperTool = .iosSimulator

    /// El detector es reutilizable en toda la app (no depende de estado persistente).
    init() {}

    /// Un simulador instalado es un dispositivo presente o una caché de
    /// simuladores.
    func isToolInstalled() async -> Bool {
        let (devices, _, _) = (try? await SimulatorCleanerSourceRunner().parseAll()) ?? ([], [], [])
        return !devices.isEmpty || FileManager.default.fileExists(
            atPath: SimulatorCleanerToArtifact.cachePath().path
        )
    }

    /// Escanea el dispositivo, runtimes, datos sin dispositivo y caché de
    /// simuladores. Convierte la lectura de B a `[DeveloperArtifact]`.
    func detect(progress: @Sendable @escaping (Double, String) async -> Void) async throws -> [DeveloperArtifact] {
        // Escaneo.
        await progress(0.0, "Escaneando simuladores...")

        // 1. Leer dispositivos, runtimes y datos sin dispositivo desde B
        //    (mismo parser Decodable, mismos comandos).
        let (devices, runtimes, dataWithoutDevice) = (try? await SimulatorCleanerSourceRunner().parseAll())
            ?? ([], [], [])

        // 2. Medir el tamaño de los dispositivos y la caché desde B.
        await progress(0.3, "Obteniendo dispositivos, runtimes y datos...")

        let measuredDevices = (try? await SimulatorCleanerSizeMeasurement.withDeviceSizes(devices)) ?? devices
        let cacheBytes = try? await SimulatorCleanerSizeMeasurement.cacheSize()

        // 3. Mapear la lectura de B a la lista de artefactos de A.
        await progress(0.7, "Construyendo lista de artefactos...")
        let artifacts = SimulatorCleanerToArtifact.artifacts(
            devices: measuredDevices,
            runtimes: runtimes,
            dataWithoutDevice: dataWithoutDevice,
            cacheBytes: cacheBytes
        )

        await progress(1.0, "Listo")

        return artifacts
    }
}
