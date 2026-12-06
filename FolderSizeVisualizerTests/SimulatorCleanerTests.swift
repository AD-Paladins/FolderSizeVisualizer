//
//  SimulatorCleanerTests.swift
//  FolderSizeVisualizer
//

import Foundation
import Testing
@testable import FolderSizeVisualizer

// MARK: - Model tests

@Suite("SimulatorCleaner Model Tests")
struct SimulatorCleanerModelTests {

    @Test("cleanupElement reasonAndRecommendation mapping")
    @MainActor
    func test_cleanupElement_reasonAndRecommendation_mapping() {
        let orphan = CleanupElement(
            id: "device-1",
            kind: .device,
            name: "iPhone fantasma",
            bytes: nil,
            reason: "Sin usar: Xcode ya no lo reconoce",
            recommendation: .recommended,
            isSelected: false,
            isBlocked: false
        )
        #expect(orphan.recommendation == .recommended)
        #expect(orphan.reason == "Sin usar: Xcode ya no lo reconoce")

        let available = CleanupElement(
            id: "device-2",
            kind: .device,
            name: "iPhone 15",
            bytes: 1000,
            reason: nil,
            recommendation: .none,
            isSelected: false,
            isBlocked: false
        )
        #expect(available.recommendation == .none)
        #expect(available.reason == nil)
    }

    @Test("cleanupPlan totalBytesToRelease sums selected elements")
    @MainActor
    func test_cleanupPlan_totalBytesToRelease_sumsSelectedElements() {
        var elements = [
            CleanupElement(id: "a", kind: .device, name: "A", bytes: 100, reason: nil, recommendation: .none, isSelected: true, isBlocked: false),
            CleanupElement(id: "b", kind: .device, name: "B", bytes: 50, reason: nil, recommendation: .none, isSelected: false, isBlocked: false),
            CleanupElement(id: "c", kind: .runtime, name: "iOS 18.2", bytes: 7, reason: nil, recommendation: .optional, isSelected: true, isBlocked: false)
        ]
        let plan = CleanupPlan(elements: elements, preservedDeviceUDIDs: [])
        #expect(plan.totalBytesToRelease == 107)
    }

    @Test("CleanerDevice isOrphan true when not available")
    @MainActor
    func test_cleanerDevice_isOrphan_true_whenNotAvailable() {
        let device = CleanerDevice(
            udid: "UDID",
            name: "iPhone fantasma",
            type: .iphone,
            osVersion: nil,
            state: "Shutdown",
            isAvailable: false,
            availabilityError: nil,
            sizeBytes: nil
        )
        #expect(device.isOrphan == true)
    }
}

// MARK: - Grouping tests

@Suite("SimulatorCleaner Grouping Tests")
struct SimulatorCleanerGroupingTests {

    private func orphanDevice() -> CleanerDevice {
        CleanerDevice(udid: "ORPHAN", name: "iPhone fantasma", type: .iphone, osVersion: nil, state: "Shutdown", isAvailable: false, availabilityError: nil, sizeBytes: 5)
    }

    private func availableDevice() -> CleanerDevice {
        CleanerDevice(udid: "AVAIL", name: "iPhone 15", type: .iphone, osVersion: "18.2", state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 10)
    }

    @Test("group order: huérfanos, datos sin dispositivo, runtimes viejos, disponibles, caché")
    @MainActor
    func test_group_order_huérfanos_datosSinDispositivo_runtimesViejos_disponibles_caché() {
        let dataElement = CleanupElement(
            id: "data-x",
            kind: .device,
            name: "Carpeta sin UDID",
            bytes: nil,
            reason: "No pertenece a ningún simulador",
            recommendation: .recommended,
            isSelected: false,
            isBlocked: false
        )
        let oldRuntime = CleanerRuntime(id: "rt-old", name: "iOS 17.0", version: "17.0", isAvailable: true, sizeBytes: 1)
        let newRuntime = CleanerRuntime(id: "rt-new", name: "iOS 18.2", version: "18.2", isAvailable: true, sizeBytes: 2)
        let cacheElement = CleanupElement(
            id: "cache",
            kind: .cache,
            name: "Caché de simuladores",
            bytes: 3,
            reason: "Se regenera sola",
            recommendation: .optional,
            isSelected: false,
            isBlocked: false
        )
        let scan = CleanerScan(
            devices: [orphanDevice(), availableDevice()],
            runtimes: [oldRuntime, newRuntime],
            cacheElement: cacheElement,
            dataWithoutDeviceElements: [dataElement],
            freeDiskBytes: nil
        )
        let elements = scan.toCleanupElements()
        #expect(elements.map(\.id) == ["device-ORPHAN", "data-x", "runtime-rt-old", "device-AVAIL", "cache"])
    }

    @Test("older runtime is marked optional with reason")
    @MainActor
    func test_cleanerRuntime_isOld_recommendedOptional() {
        let oldRuntime = CleanerRuntime(id: "rt-old", name: "iOS 17.0", version: "17.0", isAvailable: true, sizeBytes: 1)
        let newRuntime = CleanerRuntime(id: "rt-new", name: "iOS 18.2", version: "18.2", isAvailable: true, sizeBytes: 2)
        let scan = CleanerScan(devices: [], runtimes: [oldRuntime, newRuntime], cacheElement: nil, dataWithoutDeviceElements: [], freeDiskBytes: nil)
        let elements = scan.toCleanupElements()
        #expect(elements.count == 1)
        #expect(elements[0].id == "runtime-rt-old")
        #expect(elements[0].recommendation == .optional)
        #expect(elements[0].reason == "No es la versión más reciente de su plataforma")
    }
}

// MARK: - Selection tests

@Suite("SimulatorCleaner Selection Tests")
struct SimulatorCleanerSelectionTests {

    @Test("Marcar los recomendados marks only recommended")
    @MainActor
    func test_marcarLosRecomendados_marksOnlyRecommended() {
        let orphan = CleanupElement(id: "device-ORPHAN", kind: .device, name: "fantasma", bytes: nil, reason: "Sin usar: Xcode ya no lo reconoce", recommendation: .recommended, isSelected: false, isBlocked: false)
        let available = CleanupElement(id: "device-AVAIL", kind: .device, name: "iPhone 15", bytes: 10, reason: nil, recommendation: .none, isSelected: false, isBlocked: false)
        let selected = SimulatorCleanerSelection.applyRecommendedMarks([orphan, available])
        #expect(selected[0].isSelected == true)
        #expect(selected[1].isSelected == false)
    }

    @Test("Conservar solo 1 iPhone y 1 iPad keeps required runtimes")
    @MainActor
    func test_conservarSolo1iPhoneY1ipad_keepsRequiredRuntimes() {
        let devices = [
            CleanerDevice(udid: "A", name: "iPhone 15 Pro", type: .iphone, osVersion: "18.2", state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 100),
            CleanerDevice(udid: "B", name: "iPhone 14 Pro", type: .iphone, osVersion: nil, state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 50),
            CleanerDevice(udid: "C", name: "iPad Air", type: .ipad, osVersion: "17.0", state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 200),
            CleanerDevice(udid: "D", name: "iPad mini", type: .ipad, osVersion: nil, state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 10),
            CleanerDevice(udid: "E", name: "fantasma", type: .iphone, osVersion: nil, state: "Shutdown", isAvailable: false, availabilityError: nil, sizeBytes: 5)
        ]
        let runtimes = [
            CleanerRuntime(id: "rt1", name: "iOS 18.2", version: "18.2", isAvailable: true, sizeBytes: nil),
            CleanerRuntime(id: "rt2", name: "iOS 17.0", version: "17.0", isAvailable: true, sizeBytes: nil)
        ]
        // Construir los elementos como lo haría la agrupación.
        let scan = CleanerScan(devices: devices, runtimes: runtimes, cacheElement: nil, dataWithoutDeviceElements: [], freeDiskBytes: nil)
        let elements = scan.toCleanupElements()
        let conserved = SimulatorCleanerSelection.applyConservarSolo1iPhoneY1ipad(elements, devices: devices, runtimes: runtimes)
        let selectedIDs = Set(conserved.filter(\.isSelected).map(\.id))
        #expect(selectedIDs.contains("device-B") == true)
        #expect(selectedIDs.contains("device-D") == true)
        #expect(selectedIDs.contains("device-E") == true)
        #expect(selectedIDs.contains("device-A") == false)
        #expect(selectedIDs.contains("device-C") == false)
        #expect(selectedIDs.contains("runtime-rt2") == false)
    }
    @Test("DeveloperTool simulatorCleaner displayName is 'Limpiador de simuladores'")
    @MainActor
    func test_developerTool_simulatorCleaner_displayName() {
        #expect(DeveloperTool.simulatorCleaner.displayName == "Limpiador de simuladores")
    }
}

// MARK: - Decoding tests

@Suite("SimulatorCleaner Decoding Tests")
struct SimulatorCleanerDecodingTests {

    @Test("decode devices tolerates missing optional fields")
    @MainActor
    func test_decode_devices_toleratesMissingOptionalFields() throws {
        let json = "{\"devices\": {\"u1\": [{\"udid\": \"u1\", \"name\": \"iPhone 15\", \"state\": \"Shutdown\", \"isAvailable\": true}]}}"
        let data = try #require(json.data(using: .utf8))
        let devices = try SimulatorCleanerSourceParser.parseDevices(from: data)
        #expect(devices.count == 1)
        #expect(devices[0].udid == "u1")
    }

    @Test("decode schema change between Xcode versions does not crash")
    @MainActor
    func test_decode_schemaChange_betweenXcodeVersions_doesNotCrash() throws {
        // Estructura vacía y con campos desconocidos.
        let empty = Data("{\"devices\": {}}".utf8)
        let devices = try SimulatorCleanerSourceParser.parseDevices(from: empty)
        #expect(devices.isEmpty)

        let withUnknown = Data("{\"runtimes\": [{\"identifier\": \"r1\", \"version\": \"18.2\", \"isAvailable\": true, \"unknownField\": 1}]}".utf8)
        let runtimes = try SimulatorCleanerSourceParser.parseRuntimes(from: withUnknown)
        #expect(runtimes.count == 1)
    }
}
