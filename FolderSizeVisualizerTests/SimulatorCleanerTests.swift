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
            kind: .data, // los datos sin dispositivo NO son dispositivos (no aportan UDID)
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
        let oldRuntime = CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.iOS-17-0", name: "iOS 17.0", version: "17.0", isAvailable: true, sizeBytes: 1)
        let newRuntime = CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.iOS-18-2", name: "iOS 18.2", version: "18.2", isAvailable: true, sizeBytes: 2)
        let scan = CleanerScan(devices: [], runtimes: [oldRuntime, newRuntime], cacheElement: nil, dataWithoutDeviceElements: [], freeDiskBytes: nil)
        let elements = scan.toCleanupElements()
        #expect(elements.count == 1)
        #expect(elements[0].id == "runtime-com.apple.CoreSimulator.SimRuntime.iOS-17-0")
        #expect(elements[0].recommendation == .optional)
        #expect(elements[0].reason == "Not the latest version for its platform")
    }

    // JD-B-004: "runtime viejo" es POR PLATAFORMA. Con iOS 18.2 instalado, el
    // runtime más nuevo de watchOS NO se marca como viejo, aunque su versión
    // ("11.2") sea numéricamente menor que "18.2".
    @Test("newest runtime of each platform is not marked old even across platforms")
    @MainActor
    func test_group_newestRuntimePerPlatform_notMarkedOld() {
        let iosNew = CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.iOS-18-2", name: "iOS 18.2", version: "18.2", isAvailable: true, sizeBytes: 2)
        let watchOld = CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.watchOS-10-1", name: "watchOS 10.1", version: "10.1", isAvailable: true, sizeBytes: 1)
        let watchNew = CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.watchOS-11-2", name: "watchOS 11.2", version: "11.2", isAvailable: true, sizeBytes: 1)
        let scan = CleanerScan(devices: [], runtimes: [iosNew, watchOld, watchNew], cacheElement: nil, dataWithoutDeviceElements: [], freeDiskBytes: nil)
        let elements = scan.toCleanupElements()
        #expect(elements.map(\.id) == ["runtime-com.apple.CoreSimulator.SimRuntime.watchOS-10-1"])
    }

    // JD-B-004: la derivación de plataforma sale del identificador de simctl.
    @Test("runtime platform derived from simctl identifier")
    @MainActor
    func test_runtimePlatform_derivedFromIdentifier() {
        #expect(CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.iOS-18-2", name: "iOS 18.2", version: "18.2", isAvailable: true, sizeBytes: nil).platform == .ios)
        #expect(CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.watchOS-11-2", name: "watchOS 11.2", version: "11.2", isAvailable: true, sizeBytes: nil).platform == .watchOS)
        #expect(CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.tvOS-18-2", name: "tvOS 18.2", version: "18.2", isAvailable: true, sizeBytes: nil).platform == .tvOS)
        #expect(CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.visionOS-2-2", name: "visionOS 2.2", version: "2.2", isAvailable: true, sizeBytes: nil).platform == .visionOS)
        #expect(CleanerRuntime(id: "mystery", name: "mystery", version: nil, isAvailable: true, sizeBytes: nil).platform == .unknown)
    }

    // JD-A-001: los datos sin dispositivo tienen kind .data, así que la
    // selección de dispositivos nunca los ve como UDIDs.
    @Test("data-without-device elements use kind .data, never .device")
    @MainActor
    func test_dataWithoutDevice_kindIsData() {
        let url = URL(fileURLWithPath: "/tmp/CoreSimulator/Devices/folder-without-udid")
        let elements = SimulatorCleanerDataWithoutDevice.elements(from: [url])
        #expect(elements.count == 1)
        #expect(elements[0].kind == .data)
        #expect(elements[0].id == "data-folder-without-udid")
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
            CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.iOS-18-2", name: "iOS 18.2", version: "18.2", isAvailable: true, sizeBytes: nil),
            CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.iOS-17-0", name: "iOS 17.0", version: "17.0", isAvailable: true, sizeBytes: nil)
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
        // JD-B-001: el runtime que necesita el iPad conservado (iOS 17.0)
        // ahora SÍ está protegido, porque el parser real rellena osVersion.
        #expect(selectedIDs.contains("runtime-com.apple.CoreSimulator.SimRuntime.iOS-17-0") == false)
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
            CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.watchOS-11-2", name: "watchOS 11.2", version: "11.2", isAvailable: true, sizeBytes: nil)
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
        #expect(selectedIDs.contains("runtime-com.apple.CoreSimulator.SimRuntime.watchOS-11-2") == false)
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
        let rts = [CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.iOS-18-2", name: "r1", version: "18.2", isAvailable: true, sizeBytes: nil),
                   CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.watchOS-11-2", name: "r2", version: "11.2", isAvailable: true, sizeBytes: nil)]
        let els4 = CleanerScan(devices: ds, runtimes: rts, cacheElement: nil, dataWithoutDeviceElements: [], freeDiskBytes: nil).toCleanupElements()
        let sel = Set(SimulatorCleanerSelection.applyKeepOnePerDeviceType(els4, devices: ds, runtimes: rts).filter(\.isSelected).map(\.id))
        let kept = SimulatorCleanerSelection.keptDeviceUDIDs(ds)
        #expect(kept == ["a1", "a5"])
        #expect(Set(ds.filter { $0.isAvailable && sel.contains("device-\($0.udid)") }.map(\.udid)) == Set(ds.filter(\.isAvailable).map(\.udid)).subtracting(kept))
        #expect(!sel.contains("runtime-com.apple.CoreSimulator.SimRuntime.iOS-18-2") && !sel.contains("runtime-com.apple.CoreSimulator.SimRuntime.watchOS-11-2")) // runtimes of kept devices conserved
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

    // JD-A-003 / JD-B-001: parseDevices rellena osVersion desde la forma REAL
    // del JSON de `simctl list devices --json` (dispositivos agrupados por el
    // identificador del runtime). Las guardas de protección de runtimes
    // dependen de esto; los tests no pueden fabricar osVersion a mano.
    @Test("parseDevices populates osVersion from the real simctl JSON shape")
    @MainActor
    func test_parseDevices_populatesOSVersion_fromRealSimctlJSON() throws {
        let json = """
        {"devices": {
          "com.apple.CoreSimulator.SimRuntime.iOS-18-2": [
            {"udid": "C3E2", "name": "iPhone 16 Pro", "state": "Booted", "isAvailable": true, "dataPath": "/x/y"},
            {"udid": "A1B2", "name": "iPhone 15", "state": "Shutdown", "isAvailable": true}
          ],
          "com.apple.CoreSimulator.SimRuntime.iOS-17-0": [
            {"udid": "OLD1", "name": "iPhone 13 mini", "state": "Shutdown", "isAvailable": false, "availabilityError": "iOS 17.0 is not installed"}
          ],
          "com.apple.CoreSimulator.SimRuntime.watchOS-11-2": [
            {"udid": "W1", "name": "Apple Watch Series 10", "state": "Shutdown", "isAvailable": true}
          ]
        }}
        """
        let data = try #require(json.data(using: .utf8))
        let devices = try SimulatorCleanerSourceParser.parseDevices(from: data)
        #expect(devices.count == 4)
        let byUDID = Dictionary(uniqueKeysWithValues: devices.map { ($0.udid, $0) })
        #expect(byUDID["C3E2"]?.osVersion == "18.2")
        #expect(byUDID["A1B2"]?.osVersion == "18.2")
        #expect(byUDID["OLD1"]?.osVersion == "17.0")
        #expect(byUDID["W1"]?.osVersion == "11.2")
        #expect(devices.allSatisfy { $0.osVersion != nil })
    }

    // La guarda de runtimes debe funcionar con dispositivos parseados del JSON
    // real (no con osVersion fabricado): el runtime del dispositivo conservado
    // se conserva al aplicar "Keep one per device type".
    @Test("runtime protection works with parser-produced osVersion")
    @MainActor
    func test_parseDevices_osVersion_protectsKeptDeviceRuntime() throws {
        let devicesJSON = """
        {"devices": {
          "com.apple.CoreSimulator.SimRuntime.iOS-18-2": [
            {"udid": "KEEP", "name": "iPhone 16 Pro", "state": "Shutdown", "isAvailable": true}
          ],
          "com.apple.CoreSimulator.SimRuntime.iOS-17-0": [
            {"udid": "OLD", "name": "iPhone 13", "state": "Shutdown", "isAvailable": true}
          ]
        }}
        """
        let devices = try SimulatorCleanerSourceParser.parseDevices(from: Data(devicesJSON.utf8))
        // Sizes explícitos: la regla de conservación es "el disponible de
        // MAYOR tamaño por tipo"; el fixture del parser deja sizeBytes nil.
        let sized = devices.map { device -> CleanerDevice in
            CleanerDevice(
                udid: device.udid, name: device.name, type: device.type,
                osVersion: device.osVersion, state: device.state,
                isAvailable: device.isAvailable, availabilityError: nil,
                sizeBytes: device.udid == "OLD" ? 100 : 50
            )
        }
        let runtimes = [
            CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.iOS-18-2", name: "iOS 18.2", version: "18.2", isAvailable: true, sizeBytes: nil),
            CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.iOS-17-0", name: "iOS 17.0", version: "17.0", isAvailable: true, sizeBytes: nil)
        ]
        let elements = CleanerScan(devices: sized, runtimes: runtimes, cacheElement: nil, dataWithoutDeviceElements: [], freeDiskBytes: nil).toCleanupElements()
        let kept = SimulatorCleanerSelection.applyKeepOnePerDeviceType(elements, devices: sized, runtimes: runtimes)
        let selectedIDs = Set(kept.filter(\.isSelected).map(\.id))
        // El iPhone conservado (mayor, OLD) y el runtime que necesita
        // (iOS 17.0, parseado del JSON real, no fabricado) se conservan.
        #expect(!selectedIDs.contains("device-OLD"))
        #expect(!selectedIDs.contains("runtime-com.apple.CoreSimulator.SimRuntime.iOS-17-0"))
        // El dispositivo más chico se marca para borrado.
        #expect(selectedIDs.contains("device-KEEP"))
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
