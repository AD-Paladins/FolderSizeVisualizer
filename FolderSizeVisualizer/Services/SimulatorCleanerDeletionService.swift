//
//  SimulatorCleanerDeletionService.swift
//  FolderSizeVisualizer
//

import Foundation

// MARK: - Resultado del borrado

struct SimulatorCleanerDeletionRecord {
    let name: String
    let path: String?
    let ok: Bool
}

struct SimulatorCleanerDeletionOutcome {
    let records: [SimulatorCleanerDeletionRecord]
    let failures: [String]
    let freeDiskBytes: Int64?
    /// GB liberados reales: diferencia de espacio libre (antes - después).
    /// Ver 197: la spec exige que el Resultado muestre la diferencia real,
    /// no la suma proyectada de lo seleccionado.
    let freedBytes: Int64
}

// MARK: - Servicio

actor SimulatorCleanerDeletionService {

    /// Ejecuta el borrado seguro en el orden fijo de la spec.
    /// Con `simulate == true` no borra nada, solo recorre el flujo.
    ///
    /// `isCanceled` se verifica ENTRE operaciones (nunca a la mitad de una):
    /// la operación en curso termina y la siguiente se salta. Así se cumple
    /// el criterio "cancelar en Progreso se detiene al fin del elemento".
    func execute(
        elements: [CleanupElement],
        simulate: Bool,
        isCanceled: @Sendable @escaping () -> Bool = { false }
    ) async -> SimulatorCleanerDeletionOutcome {
        do {
            return try await runDelete(elements: elements, simulate: simulate, isCanceled: isCanceled)
        } catch {
            // El re-escaneo obligatorio falló (p. ej. xcrun/simctl no responde).
            // Se aborta TODO el borrado: con fuentes vacías cada dispositivo
            // seleccionado parecería huérfano y se borrarían cosas que el
            // usuario no revisó. Ningún paso se ejecuta.
            return SimulatorCleanerDeletionOutcome(
                records: [],
                failures: ["Re-scan failed before deleting; nothing was deleted."],
                freeDiskBytes: nil,
                freedBytes: 0
            )
        }
    }

    private func runDelete(
        elements: [CleanupElement],
        simulate: Bool,
        isCanceled: @Sendable @escaping () -> Bool
    ) async throws -> SimulatorCleanerDeletionOutcome {
        let log = DeletionLog()

        // 1. Re-escanear justo antes de empezar. Si falla, se propaga el error
        //    y se aborta el borrado completo (no se continúa con fuentes vacías).
        let (freshDevices, freshRuntimes, freshDataWithoutDevice) = try await SimulatorCleanerSourceRunner().parseAll()

        // Medir el espacio libre real antes de empezar (197).
        let freeBytesBefore = DiskFreeSpace.availableBytes()

        // 2. Apagar los dispositivos encendidos que se van a borrar.
        if !isCanceled() {
            for udid in selectedDeviceUDIDs(in: elements) {
                if let device = freshDevices.first(where: { $0.udid == udid }), device.state == "booted" {
                    await runCommand(["simctl", "shutdown", udid], log: log, simulate: simulate, name: "Shut down \(device.name)")
                }
            }
        }

        // 3. Borrar dispositivos seleccionados: SOLO los UDIDs que el usuario
        //    seleccionó, uno por uno con `simctl delete <UDID>`. Nunca
        //    `simctl delete unavailable`: ese comando borraria TODOS los
        //    huérfanos de la máquina, incluidos los que el usuario no vio ni
        //    seleccionó en la pantalla de revisión.
        if !isCanceled() {
            for udid in selectedDeviceUDIDs(in: elements) {
                await runCommand(["simctl", "delete", udid], log: log, simulate: simulate, name: "Delete device \(udid)")
            }
        }

        // 4. Borrar datos sin dispositivo: solo las carpetas seleccionadas por
        //    el usuario (`kind == .data`, `isSelected`), la carpeta exacta, y
        //    solo si su nombre sigue sin ser un UDID conocido.
        if !isCanceled() {
            let knownUDIDs = Set(freshDevices.map { $0.udid })
            let selectedFolderNames = Set(
                elements
                    .filter { $0.kind == .data && $0.isSelected }
                    .map { $0.id.replacingOccurrences(of: "data-", with: "") }
            )
            for url in freshDataWithoutDevice
            where selectedFolderNames.contains(url.lastPathComponent)
                && !knownUDIDs.contains(url.lastPathComponent) {
                await deleteFolder(url, log: log, simulate: simulate, name: url.lastPathComponent)
            }
        }

        // 5. Borrar runtimes seleccionados, solo si ningún dispositivo conservado los necesita.
        if !isCanceled() {
            let preservedDevices = freshDevices.filter { device in
                !selectedDeviceUDIDs(in: elements).contains(device.udid)
            }
            for element in elements where element.kind == .runtime && element.isSelected {
                let runtimeID = element.id.replacingOccurrences(of: "runtime-", with: "")
                guard let runtime = freshRuntimes.first(where: { $0.id == runtimeID }) else { continue }
                if preservedDevices.contains(where: { $0.osVersion == runtime.version }) {
                    continue // lo necesita un dispositivo conservado
                }
                await runCommand(["simctl", "runtime", "delete", runtimeID], log: log, simulate: simulate, name: "Delete runtime \(runtimeID)")
            }
        }

        // 6. Borrar la caché de simuladores si está seleccionada.
        if !isCanceled() {
            if let cacheElement = elements.first(where: { $0.kind == .cache }), cacheElement.isSelected {
                let cacheURL = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/Developer/CoreSimulator/Caches")
                await deleteFolder(cacheURL, log: log, simulate: simulate, name: "Simulator caches")
            }
        }

        // 7. Medir de nuevo el espacio libre.
        let freeBytesAfter = DiskFreeSpace.availableBytes()

        return SimulatorCleanerDeletionOutcome(
            records: log.records,
            failures: log.failures,
            freeDiskBytes: freeBytesAfter,
            freedBytes: SimulatorCleanerDisk.freed(before: freeBytesBefore, after: freeBytesAfter)
        )
    }

    // MARK: - Helpers

    /// UDIDs de dispositivos realmente seleccionados. Solo `kind == .device`:
    /// los datos sin dispositivo (`kind == .data`) NUNCA aportan UDIDs.
    private func selectedDeviceUDIDs(in elements: [CleanupElement]) -> [String] {
        elements
            .filter { $0.kind == .device && $0.isSelected }
            .compactMap { $0.id.replacingOccurrences(of: "device-", with: "") }
    }

    private func runCommand(_ arguments: [String], log: DeletionLog, simulate: Bool, name: String) async {
        guard !simulate else {
            log.addRecord(name: name, path: nil)
            return
        }
        guard let result = await FileSystemHelper().runProcess(launchPath: "/usr/bin/xcrun", arguments: arguments) else {
            log.addFailure("Could not run: \(arguments.joined(separator: " "))")
            return
        }
        guard result.exitCode == 0 else {
            log.addFailure("Command failed: \(arguments.joined(separator: " "))")
            return
        }
        log.addRecord(name: name, path: nil)
    }

    /// Borra una carpeta exacta (los datos sin dispositivo y la caché).
    private func deleteFolder(_ url: URL, log: DeletionLog, simulate: Bool, name: String) async {
        guard isSafeToDelete(url) else {
            log.addFailure("Unsafe path: \(url.path)")
            return
        }
        guard !simulate else {
            log.addRecord(name: name, path: url.path)
            return
        }
        do {
            try FileManager.default.removeItem(at: url)
            log.addRecord(name: name, path: url.path)
        } catch {
            log.addFailure("Could not delete: \(url.path)")
        }
    }

    /// La ruta debe ser una carpeta real, sin enlaces simbólicos.
    private func isSafeToDelete(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey]) else { return false }
        guard values.isSymbolicLink != true else { return false }
        guard values.isDirectory ?? false else { return false }
        return true
    }
}

// MARK: - Log auxiliar

private nonisolated final class DeletionLog {
    var records: [SimulatorCleanerDeletionRecord] = []
    var failures: [String] = []

    func addRecord(name: String, path: String?) {
        records.append(SimulatorCleanerDeletionRecord(name: name, path: path, ok: true))
    }

    func addFailure(_ message: String) {
        failures.append(message)
    }
}

// MARK: - Espacio libre

/// Utilidad pura para calcular GB liberados a partir de mediciones de espacio
/// libre real (197). Separada del actor para poder testearla sin dependencias.
enum SimulatorCleanerDisk {
    /// Diferencia de espacio libre (antes - después). Si falta alguna
    /// medición, no hay dato para informar y se reporta 0.
    nonisolated static func freed(before: Int64?, after: Int64?) -> Int64 {
        guard let before, let after else { return 0 }
        return after - before
    }
}
