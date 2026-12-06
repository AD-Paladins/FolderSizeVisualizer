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
}

// MARK: - Servicio

actor SimulatorCleanerDeletionService {

    /// Ejecuta el borrado seguro en el orden fijo de la spec.
    /// Con `simulate == true` no borra nada, solo recorre el flujo.
    func execute(elements: [CleanupElement], simulate: Bool) async -> SimulatorCleanerDeletionOutcome {
        let log = DeletionLog()

        // 1. Re-escanear justo antes de empezar.
        let (freshDevices, freshRuntimes, freshDataWithoutDevice) = (try? await SimulatorCleanerSourceRunner().parseAll()) ?? ([], [], [])

        // 2. Apagar los dispositivos encendidos que se van a borrar.
        for udid in selectedDeviceUDIDs(in: elements) {
            if let device = freshDevices.first(where: { $0.udid == udid }), device.state == "booted" {
                await runCommand(["simctl", "shutdown", udid], log: log, simulate: simulate, name: "Apagar \(device.name)")
            }
        }

        // 3. Borrar dispositivos seleccionados (el grupo de huérfanos usa `delete unavailable`).
        let orphanUDIDs = Set(selectedDeviceUDIDs(in: elements).filter { udid in
            freshDevices.first(where: { $0.udid == udid })?.isAvailable != true
        })
        if !orphanUDIDs.isEmpty {
            await runCommand(["simctl", "delete", "unavailable"], log: log, simulate: simulate, name: "Borrar huérfanos (unavailable)")
        }
        for udid in selectedDeviceUDIDs(in: elements) where !orphanUDIDs.contains(udid) {
            await runCommand(["simctl", "delete", udid], log: log, simulate: simulate, name: "Borrar dispositivo \(udid)")
        }

        // 4. Borrar datos sin dispositivo: solo la carpeta exacta, y solo si su
        //    nombre sigue sin ser un UDID conocido.
        let knownUDIDs = Set(freshDevices.map { $0.udid })
        for url in freshDataWithoutDevice where !knownUDIDs.contains(url.lastPathComponent) {
            await deleteFolder(url, log: log, simulate: simulate, name: url.lastPathComponent)
        }

        // 5. Borrar runtimes seleccionados, solo si ningún dispositivo conservado los necesita.
        let preservedDevices = freshDevices.filter { device in
            !selectedDeviceUDIDs(in: elements).contains(device.udid)
        }
        for element in elements where element.kind == .runtime && element.isSelected {
            let runtimeID = element.id.replacingOccurrences(of: "runtime-", with: "")
            guard let runtime = freshRuntimes.first(where: { $0.id == runtimeID }) else { continue }
            if preservedDevices.contains(where: { $0.osVersion == runtime.version }) {
                continue // lo necesita un dispositivo conservado
            }
            await runCommand(["simctl", "runtime", "delete", runtimeID], log: log, simulate: simulate, name: "Borrar runtime \(runtimeID)")
        }

        // 6. Borrar la caché de simuladores si está seleccionada.
        if let cacheElement = elements.first(where: { $0.kind == .cache }), cacheElement.isSelected {
            let cacheURL = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Developer/CoreSimulator/Caches")
            await deleteFolder(cacheURL, log: log, simulate: simulate, name: "Caché de simuladores")
        }

        // 7. Medir de nuevo el espacio libre.
        let freeDiskBytes = DiskFreeSpace.availableBytes()

        return SimulatorCleanerDeletionOutcome(records: log.records, failures: log.failures, freeDiskBytes: freeDiskBytes)
    }

    // MARK: - Helpers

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
            log.addFailure("No se pudo ejecutar: \(arguments.joined(separator: " "))")
            return
        }
        guard result.exitCode == 0 else {
            log.addFailure("El comando falló: \(arguments.joined(separator: " "))")
            return
        }
        log.addRecord(name: name, path: nil)
    }

    /// Borra una carpeta exacta (los datos sin dispositivo y la caché).
    private func deleteFolder(_ url: URL, log: DeletionLog, simulate: Bool, name: String) async {
        guard isSafeToDelete(url) else {
            log.addFailure("Ruta no segura: \(url.path)")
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
            log.addFailure("No se pudo borrar: \(url.path)")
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
