//
//  SimulatorCleanerSourceParser.swift
//  FolderSizeVisualizer
//

import Foundation

// MARK: - DTOs for `simctl ... --json` outputs

private nonisolated struct DevicesResponse: Decodable {
    // La clave es el identificador del runtime (p. ej.
    // `com.apple.CoreSimulator.SimRuntime.iOS-18-2`); de ahí sale la versión
    // del dispositivo cuando `simctl` no incluye otro dato de versión.
    let devices: [String: [DeviceDTO]]
}

private nonisolated struct DeviceDTO: Decodable {
    let udid: String
    let name: String
    let state: String
    let isAvailable: Bool
    let dataPath: String?
}

private nonisolated struct RuntimesResponse: Decodable {
    let runtimes: [RuntimeDTO]
}

private nonisolated struct RuntimeDTO: Decodable {
    let identifier: String
    let version: String
    let name: String?
    let isAvailable: Bool
}

// `simctl runtime list --json` devuelve un diccionario { identificador: RuntimeImageDTO }
private nonisolated struct RuntimeImageDTO: Decodable {
    let identifier: String
    let version: String?
    let sizeBytes: Int64?
    let state: String?
}

// MARK: - Parsing

nonisolated enum SimulatorCleanerSourceParser {

    /// Decodifica `xcrun simctl list devices --json`.
    ///
    /// `osVersion` sale del identificador del runtime bajo el que `simctl`
    /// agrupa cada dispositivo (`SimRuntime.<Platform>-<major>[-<minor>]`,
    /// p. ej. `...SimRuntime.iOS-18-2` → "18.2"). Sin esto, las guardas de
    /// protección de runtimes ("un runtime lo necesita un dispositivo que se
    /// conserva") nunca podrían dispararse.
    static func parseDevices(from data: Data) throws -> [CleanerDevice] {
        let response = try JSONDecoder().decode(DevicesResponse.self, from: data)
        return response.devices.flatMap { runtimeIdentifier, dtos in
            let version = Self.runtimeVersion(from: runtimeIdentifier)
            return dtos.map { dto in
                CleanerDevice(
                    udid: dto.udid,
                    name: dto.name,
                    type: Self.deviceType(named: dto.name),
                    osVersion: version,
                    state: dto.state,
                    isAvailable: dto.isAvailable,
                    availabilityError: nil,
                    sizeBytes: nil
                )
            }
        }
    }

    /// Decodifica `xcrun simctl list runtimes --json`.
    static func parseRuntimes(from data: Data) throws -> [CleanerRuntime] {
        let response = try JSONDecoder().decode(RuntimesResponse.self, from: data)
        return response.runtimes.map { dto in
            CleanerRuntime(
                id: dto.identifier,
                name: dto.name ?? dto.identifier,
                version: dto.version,
                isAvailable: dto.isAvailable,
                sizeBytes: nil
            )
        }
    }

    /// Decodifica `xcrun simctl runtime list --json` (imágenes de runtime).
    static func parseRuntimeImages(from data: Data) throws -> [CleanerRuntime] {
        let images = try JSONDecoder().decode([String: RuntimeImageDTO].self, from: data)
        return images.values.map { dto in
            CleanerRuntime(
                id: dto.identifier,
                name: dto.version.map { "iOS \($0)" } ?? dto.identifier,
                version: dto.version,
                isAvailable: dto.state == "Ready",
                sizeBytes: dto.sizeBytes
            )
        }
    }

    /// Fusiona las runtimes de `list runtimes` con las imágenes de `runtime list`.
    /// Las imágenes aportan `sizeBytes`; el resto conserva los datos de `list runtimes`.
    static func mergeRuntimes(listRuntimes: [CleanerRuntime], images: [CleanerRuntime]) -> [CleanerRuntime] {
        var result = listRuntimes
        for image in images {
            // Vinculamos por versión (los identificadores pueden diferir
            // entre `simctl list runtimes --json` y `simctl runtime list --json`).
            if let index = result.firstIndex(where: { $0.version == image.version }) {
                result[index] = CleanerRuntime(
                    id: result[index].id,
                    name: result[index].name,
                    version: result[index].version,
                    isAvailable: result[index].isAvailable,
                    sizeBytes: image.sizeBytes ?? result[index].sizeBytes
                )
            } else {
                result.append(image)
            }
        }
        return result
    }

    /// Carpetas en ~/Library/Developer/CoreSimulator/Devices cuyo nombre
    /// no es un UDID conocido (es decir, no aparecen en `simctl list devices`).
    static func findDataWithoutDevice(knownUDIDs: Set<String>) -> [URL] {
        let devicesURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Developer/CoreSimulator/Devices")
        guard let contents = try? FileManager.default.contentsOfDirectory(atPath: devicesURL.path) else {
            return []
        }
        return contents
            .filter { name in
                guard !knownUDIDs.contains(name) else { return false }
                let url = devicesURL.appendingPathComponent(name)
                guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey]) else { return false }
                return values.isDirectory ?? false
            }
            .map { URL(fileURLWithPath: devicesURL.appendingPathComponent($0).path) }
    }

    // MARK: - Helpers

    /// Extrae la versión del identificador de runtime de `simctl`
    /// (`com.apple.CoreSimulator.SimRuntime.iOS-18-2` → "18.2").
    /// La versión son todos los segmentos tras el nombre de plataforma; se
    /// busca la primera coma seguida de dígitos para soportar runtimes cuyo
    /// nombre lleva coma (p. ej. `iOS Simulator,Runtime-18-2`).
    private static func runtimeVersion(from identifier: String) -> String? {
        guard let versionStart = Self.versionStart(in: identifier) else { return nil }
        let version = identifier[versionStart...].replacingOccurrences(of: "-", with: ".")
        guard !version.isEmpty else { return nil }
        return version
    }

    /// Índice del primer dígito que inicia el sufijo de versión: la primera
    /// coma seguida de un dígito ("…iOS-18-2": la coma antes de "18").
    private nonisolated static func versionStart(in identifier: String) -> String.Index? {
        var searchFrom = identifier.startIndex
        while let dash = identifier[searchFrom...].firstIndex(of: "-") {
            let next = identifier.index(after: dash)
            if next < identifier.endIndex, identifier[next].isNumber {
                return next
            }
            searchFrom = next
        }
        return nil
    }

    /// Mapeo simple de nombre de dispositivo a tipo, según el glosario de la spec.
    private static func deviceType(named name: String) -> SimulatorDeviceType {
        if name.contains("iPad") { return .ipad }
        if name.contains("Watch") { return .watch }
        if name.contains("TV") { return .tv }
        return .iphone
    }
}

// MARK: - Process runner

enum SimulatorCleanerSourceError: Error {
    case processFailed(String)
}

/// Ejecuta los comandos `simctl ... --json` y devuelve
/// dispositivos, runtimes (fusionados) y carpetas sin dispositivo.
actor SimulatorCleanerSourceRunner {
    private let fileHelper = FileSystemHelper()

    func parseAll() async throws -> (devices: [CleanerDevice], runtimes: [CleanerRuntime], dataWithoutDevice: [URL]) {
        let devicesData = try await runProcessOutput(arguments: ["simctl", "list", "devices", "--json"])
        let runtimesData = try await runProcessOutput(arguments: ["simctl", "list", "runtimes", "--json"])
        let imagesData = try await runProcessOutput(arguments: ["simctl", "runtime", "list", "--json"])

        let devices = try SimulatorCleanerSourceParser.parseDevices(from: devicesData)
        let listRuntimes = try SimulatorCleanerSourceParser.parseRuntimes(from: runtimesData)
        let images = try SimulatorCleanerSourceParser.parseRuntimeImages(from: imagesData)
        let runtimes = SimulatorCleanerSourceParser.mergeRuntimes(listRuntimes: listRuntimes, images: images)

        let knownUDIDs = Set(devices.map { $0.udid })
        let dataWithoutDevice = SimulatorCleanerSourceParser.findDataWithoutDevice(knownUDIDs: knownUDIDs)

        return (devices, runtimes, dataWithoutDevice)
    }

    private func runProcessOutput(arguments: [String]) async throws -> Data {
        guard let result = await fileHelper.runProcess(launchPath: "/usr/bin/xcrun", arguments: arguments),
              let data = result.output else {
            throw SimulatorCleanerSourceError.processFailed("xcrun \(arguments.joined(separator: " "))")
        }
        return data
    }
}
