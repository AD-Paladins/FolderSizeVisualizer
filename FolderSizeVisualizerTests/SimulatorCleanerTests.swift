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
            reason: "Unused: Xcode no longer recognizes it",
            recommendation: .recommended,
            isSelected: false,
            isBlocked: false
        )
        #expect(orphan.recommendation == .recommended)
        #expect(orphan.reason == "Unused: Xcode no longer recognizes it")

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
            reason: "Does not belong to any simulator",
            recommendation: .recommended,
            isSelected: false,
            isBlocked: false
        )
        let oldRuntime = CleanerRuntime(id: "rt-old", name: "iOS 17.0", version: "17.0", isAvailable: true, sizeBytes: 1)
        let newRuntime = CleanerRuntime(id: "rt-new", name: "iOS 18.2", version: "18.2", isAvailable: true, sizeBytes: 2)
        let cacheElement = CleanupElement(
            id: "cache",
            kind: .cache,
            name: "Simulator caches",
            bytes: 3,
            reason: "Regenerates on its own",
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
        #expect(elements[0].reason == "Not the latest version for its platform")
    }
}

// MARK: - Selection tests

@Suite("SimulatorCleaner Selection Tests")
struct SimulatorCleanerSelectionTests {

    @Test("Mark recommended marks only recommended")
    @MainActor
    func test_markRecommended_marksOnlyRecommended() {
        let orphan = CleanupElement(id: "device-ORPHAN", kind: .device, name: "fantasma", bytes: nil, reason: "Unused: Xcode no longer recognizes it", recommendation: .recommended, isSelected: false, isBlocked: false)
        let available = CleanupElement(id: "device-AVAIL", kind: .device, name: "iPhone 15", bytes: 10, reason: nil, recommendation: .none, isSelected: false, isBlocked: false)
        let selected = SimulatorCleanerSelection.applyRecommendedMarks([orphan, available])
        #expect(selected[0].isSelected == true)
        #expect(selected[1].isSelected == false)
    }

    @Test("Keep one per device type keeps required runtimes")
    @MainActor
    func test_keepOnePerDeviceType_keepsRequiredRuntimes() {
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
        let conserved = SimulatorCleanerSelection.applyKeepOnePerDeviceType(elements, devices: devices, runtimes: runtimes)
        let selectedIDs = Set(conserved.filter(\.isSelected).map(\.id))
        #expect(selectedIDs.contains("device-B") == true)
        #expect(selectedIDs.contains("device-D") == true)
        #expect(selectedIDs.contains("device-E") == true)
        #expect(selectedIDs.contains("device-A") == false)
        #expect(selectedIDs.contains("device-C") == false)
        #expect(selectedIDs.contains("runtime-rt2") == false)
    }
    @Test("DeveloperTool simulatorCleaner displayName is English 'Simulator Cleaner'")
    @MainActor
    func test_developerTool_simulatorCleaner_displayName() {
        #expect(DeveloperTool.simulatorCleaner.displayName == "Simulator Cleaner")
    }

    // La opción de conservación ahora cubre también el Apple Watch:
    // conserva el watch disponible más grande junto con el iPhone y el iPad.
    @Test("Keep one per device type also keeps the largest available Watch")
    @MainActor
    func test_keepOnePerDeviceType_keepsLargestAvailableWatch() {
        let devices = [
            CleanerDevice(udid: "A", name: "iPhone 15 Pro", type: .iphone, osVersion: "18.2", state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 100),
            CleanerDevice(udid: "B", name: "iPad Air", type: .ipad, osVersion: "18.2", state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 200),
            CleanerDevice(udid: "W1", name: "Apple Watch Series 10", type: .watch, osVersion: "11.2", state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 30),
            CleanerDevice(udid: "W2", name: "Apple Watch SE", type: .watch, osVersion: nil, state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 10),
            CleanerDevice(udid: "W3", name: "watch fantasma", type: .watch, osVersion: nil, state: "Shutdown", isAvailable: false, availabilityError: nil, sizeBytes: 5)
        ]
        let runtimes = [
            CleanerRuntime(id: "rt1", name: "watchOS 11.2", version: "11.2", isAvailable: true, sizeBytes: nil)
        ]
        let scan = CleanerScan(devices: devices, runtimes: runtimes, cacheElement: nil, dataWithoutDeviceElements: [], freeDiskBytes: nil)
        let elements = scan.toCleanupElements()
        let conserved = SimulatorCleanerSelection.applyKeepOnePerDeviceType(elements, devices: devices, runtimes: runtimes)
        let selectedIDs = Set(conserved.filter(\.isSelected).map(\.id))
        // Se conservan los tres dispositivos disponibles más grandes (uno por tipo).
        #expect(selectedIDs.contains("device-A") == false)
        #expect(selectedIDs.contains("device-B") == false)
        #expect(selectedIDs.contains("device-W1") == false)
        // El watch más chico sí se marca, igual que el watch huérfano.
        #expect(selectedIDs.contains("device-W2") == true)
        #expect(selectedIDs.contains("device-W3") == true)
        // El runtime que necesita el watch conservado se conserva también.
        #expect(selectedIDs.contains("runtime-rt1") == false)
    }

    @Test("Keep one per device type: ties keep first, orphans always marked, nil sizes = 0")
    @MainActor
    func test_keepOnePerDeviceType_independentRuleProbes() {
        // P1 tie: first kept
        let tie = [CleanerDevice(udid: "t1", name: "t1", type: .iphone, osVersion: nil, state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 100),
                   CleanerDevice(udid: "t2", name: "t2", type: .iphone, osVersion: nil, state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 100)]
        let els1 = CleanerScan(devices: tie, runtimes: [], cacheElement: nil, dataWithoutDeviceElements: [], freeDiskBytes: nil).toCleanupElements()
        #expect(Set(SimulatorCleanerSelection.applyKeepOnePerDeviceType(els1, devices: tie, runtimes: []).filter(\.isSelected).map(\.id)) == ["device-t2"])
        #expect(SimulatorCleanerSelection.keptDeviceUDIDs(tie) == ["t1"])
        // P2 orphan marked despite being largest of its type
        let orphan = [CleanerDevice(udid: "o1", name: "o1", type: .watch, osVersion: nil, state: "Shutdown", isAvailable: false, availabilityError: nil, sizeBytes: 999),
                      CleanerDevice(udid: "w1", name: "w1", type: .watch, osVersion: nil, state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 10)]
        let els2 = CleanerScan(devices: orphan, runtimes: [], cacheElement: nil, dataWithoutDeviceElements: [], freeDiskBytes: nil).toCleanupElements()
        #expect(Set(SimulatorCleanerSelection.applyKeepOnePerDeviceType(els2, devices: orphan, runtimes: []).filter(\.isSelected).map(\.id)) == ["device-o1"])
        // P3 nil sizes: positive wins; all-nil keeps first
        let nils = [CleanerDevice(udid: "n1", name: "n1", type: .ipad, osVersion: nil, state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: nil),
                    CleanerDevice(udid: "n2", name: "n2", type: .ipad, osVersion: nil, state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: nil)]
        let els3 = CleanerScan(devices: nils, runtimes: [], cacheElement: nil, dataWithoutDeviceElements: [], freeDiskBytes: nil).toCleanupElements()
        #expect(Set(SimulatorCleanerSelection.applyKeepOnePerDeviceType(els3, devices: nils, runtimes: []).filter(\.isSelected).map(\.id)) == ["device-n2"])
        // P4 A/B consistency: keptDeviceUDIDs == available devices not marked by selection
        let ds = [CleanerDevice(udid: "a1", name: "a1", type: .iphone, osVersion: "18.2", state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 300),
                  CleanerDevice(udid: "a2", name: "a2", type: .iphone, osVersion: nil, state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 100),
                  CleanerDevice(udid: "a4", name: "a4", type: .watch, osVersion: "11.2", state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 40),
                  CleanerDevice(udid: "a5", name: "a5", type: .watch, osVersion: "11.2", state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 90),
                  CleanerDevice(udid: "a8", name: "a8", type: .vision, osVersion: nil, state: "Shutdown", isAvailable: false, availabilityError: nil, sizeBytes: 1000)]
        let rts = [CleanerRuntime(id: "r1", name: "r1", version: "18.2", isAvailable: true, sizeBytes: nil),
                   CleanerRuntime(id: "r2", name: "r2", version: "11.2", isAvailable: true, sizeBytes: nil)]
        let els4 = CleanerScan(devices: ds, runtimes: rts, cacheElement: nil, dataWithoutDeviceElements: [], freeDiskBytes: nil).toCleanupElements()
        let sel = Set(SimulatorCleanerSelection.applyKeepOnePerDeviceType(els4, devices: ds, runtimes: rts).filter(\.isSelected).map(\.id))
        let kept = SimulatorCleanerSelection.keptDeviceUDIDs(ds)
        #expect(kept == ["a1", "a5"])
        #expect(Set(ds.filter { $0.isAvailable && sel.contains("device-\($0.udid)") }.map(\.udid)) == Set(ds.filter(\.isAvailable).map(\.udid)).subtracting(kept))
        #expect(!sel.contains("runtime-r1") && !sel.contains("runtime-r2")) // runtimes of kept devices conserved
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
