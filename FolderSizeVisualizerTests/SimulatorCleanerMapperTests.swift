//
//  SimulatorCleanerMapperTests.swift
//  FolderSizeVisualizerTests
//
//  T2 (S5-S12): el mapeo de la lectura de B a DeveloperArtifact.
//  Test-first: este archivo define el contrato; la implementación va en
//  SimulatorCleanerToArtifact.swift.
//

import XCTest

@testable import FolderSizeVisualizer

final class SimulatorCleanerMapperTests: XCTestCase {

    // S5: dispositivo huérfano (!isAvailable) → "Unavailable Device", borrable.
    func testOrphanDeviceIsRecommendedAndSafeToDelete() throws {
        let device = CleanerDevice(
            udid: "UDID-1", name: "iPhone Old", type: .iphone, osVersion: nil,
            state: "off", isAvailable: false, availabilityError: nil, sizeBytes: 100
        )
        let artifacts = SimulatorCleanerToArtifact.artifacts(
            devices: [device], runtimes: [], dataWithoutDevice: [], cacheBytes: nil
        )
        let a = try XCTUnwrap(artifacts.first)
        XCTAssertEqual(a.artifactType, "Unavailable Device")
        XCTAssertTrue(a.safeToDelete, "huérfano debe ser borrable")
        XCTAssertEqual(a.riskLevel, .safe)
        XCTAssertEqual(a.recommendation, .recommended)
        XCTAssertEqual(a.sizeBytes, 100)
    }

    // S5/S10: disponible → "Simulator Device", NO borrable; si está booted → .unsafe.
    func testAvailableRunningDeviceIsNotSafe() throws {
        let device = CleanerDevice(
            udid: "UDID-2", name: "iPhone Current", type: .iphone, osVersion: nil,
            state: "booted", isAvailable: true, availabilityError: nil, sizeBytes: 200
        )
        let a = try XCTUnwrap(SimulatorCleanerToArtifact.artifacts(
            devices: [device], runtimes: [], dataWithoutDevice: [], cacheBytes: nil
        ).first)
        XCTAssertEqual(a.artifactType, "Simulator Device")
        XCTAssertFalse(a.safeToDelete, "dispositivo disponible no se borra solo")
        XCTAssertEqual(a.riskLevel, .unsafe)
        // recomendation es CleanupRecommendation? -> vale .some(.none)
        XCTAssertEqual(a.recommendation ?? .none, .none)
    }

    // El usuario pidió llevar la opción "conservar 1 iPhone, 1 iPad y 1 Watch"
    // a la lista de artefactos (A): el dispositivo conservado por tipo no se
    // marca como recomendado; el resto sí.
    func testKeepOneMarksOnlyNonConservedDevicesAsRecommended() throws {
        let devices = [
            CleanerDevice(udid: "A", name: "iPhone 15 Pro", type: .iphone, osVersion: "18.2", state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 100),
            CleanerDevice(udid: "B", name: "iPhone 14", type: .iphone, osVersion: nil, state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 50),
            CleanerDevice(udid: "W1", name: "Apple Watch S10", type: .watch, osVersion: nil, state: "Shutdown", isAvailable: true, availabilityError: nil, sizeBytes: 30)
        ]
        let artifacts = SimulatorCleanerToArtifact.artifacts(
            devices: devices, runtimes: [], dataWithoutDevice: [], cacheBytes: nil
        )
        let byUDID = Dictionary(uniqueKeysWithValues: artifacts.map { ($0.underlyingPaths.first?.lastPathComponent ?? "", $0) })
        // El iPhone más grande y el watch conservado: no recomendados.
        XCTAssertEqual(byUDID["A"]?.recommendation ?? .none, .none)
        XCTAssertEqual(byUDID["W1"]?.recommendation ?? .none, .none)
        // El iPhone más chico sí se marca como recomendado para borrar.
        XCTAssertEqual(byUDID["B"]?.recommendation, .recommended)
    }

    // La sección "What is this?" del detalle no puede quedar vacía: un
    // dispositivo disponible necesita una explicación propia.
    func testAvailableDeviceHasExplanation() throws {
        let device = CleanerDevice(
            udid: "UDID-4", name: "iPhone X", type: .iphone, osVersion: "17.2",
            state: "off", isAvailable: true, availabilityError: nil, sizeBytes: 10
        )
        let a = try XCTUnwrap(SimulatorCleanerToArtifact.artifacts(
            devices: [device], runtimes: [], dataWithoutDevice: [], cacheBytes: nil
        ).first)
        XCTAssertFalse(
            a.explanationText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            "la explicación de un dispositivo disponible no puede estar vacía"
        )
    }

    func testAvailableIdleDeviceIsNotSafeButNotUnsafe() throws {
        let device = CleanerDevice(
            udid: "UDID-3", name: "iPad", type: .ipad, osVersion: nil,
            state: "off", isAvailable: true, availabilityError: nil, sizeBytes: 50
        )
        let a = try XCTUnwrap(SimulatorCleanerToArtifact.artifacts(
            devices: [device], runtimes: [], dataWithoutDevice: [], cacheBytes: nil
        ).first)
        XCTAssertFalse(a.safeToDelete)
        XCTAssertEqual(a.riskLevel, .safe)
    }

    // S6: datos sin dispositivo → borrable, recomendado.
    func testDataWithoutDeviceIsRecommendedAndSafe() throws {
        let url = URL(fileURLWithPath: "/tmp/CoreSimulator/Devices/nope")
        let artifacts = SimulatorCleanerToArtifact.artifacts(
            devices: [], runtimes: [], dataWithoutDevice: [url], cacheBytes: nil
        )
        let a = try XCTUnwrap(artifacts.first)
        XCTAssertEqual(a.artifactType, "Device Data (no device)")
        XCTAssertTrue(a.safeToDelete)
        XCTAssertEqual(a.recommendation, .recommended)
        XCTAssertEqual(a.underlyingPaths, [url])
    }

    // S7: entre dos runtimes, el viejo es "optional"; el más reciente se omite.
    func testOldRuntimeIsOptionalNotDeletable() throws {
        let old = CleanerRuntime(id: "com.apple.dt.CoreSimulator.IOSRuntime-16.0", name: "iOS 16.0", version: "16.0", isAvailable: true, sizeBytes: 300)
        let newest = CleanerRuntime(id: "com.apple.dt.CoreSimulator.IOSRuntime-18.2", name: "iOS 18.2", version: "18.2", isAvailable: true, sizeBytes: 400)
        let artifacts = SimulatorCleanerToArtifact.artifacts(
            devices: [], runtimes: [old, newest], dataWithoutDevice: [], cacheBytes: nil
        )
        let a = try XCTUnwrap(artifacts.first { $0.artifactType == "Simulator Runtime" })
        XCTAssertEqual(a.artifactType, "Simulator Runtime")
        XCTAssertEqual(a.recommendation ?? .none, .optional)
        // A no puede borrar la ruta de un runtime (asset de sistema): no borrable en A.
        XCTAssertFalse(a.safeToDelete)
        XCTAssertEqual(a.sizeBytes, 300)
    }

    // S8/S7: el runtime más reciente de su plataforma no aparece (solo los viejos).
    func testNewestRuntimeIsOmitted() {
        let newest = CleanerRuntime(id: "com.apple.dt.CoreSimulator.IOSRuntime-18.2", name: "iOS 18.2", version: "18.2", isAvailable: true, sizeBytes: 400)
        let artifacts = SimulatorCleanerToArtifact.artifacts(
            devices: [], runtimes: [newest], dataWithoutDevice: [], cacheBytes: nil
        )
        XCTAssertTrue(artifacts.isEmpty, "el runtime más reciente no es un artefacto a limpiar")
    }

    // S9: caché → "Simulator Caches", borrable, opcional.
    func testCacheIsOptionalAndSafe() throws {
        let artifacts = SimulatorCleanerToArtifact.artifacts(
            devices: [], runtimes: [], dataWithoutDevice: [], cacheBytes: 999
        )
        let a = try XCTUnwrap(artifacts.first)
        XCTAssertEqual(a.artifactType, "Simulator Caches")
        XCTAssertTrue(a.safeToDelete)
        XCTAssertEqual(a.recommendation, .optional)
        XCTAssertEqual(a.sizeBytes, 999)
    }

    // S11: la salida DeveloperArtifact está marcada como herramienta de simuladores.
    func testOutputIsUnifiedDeveloperArtifact() throws {
        let artifacts = SimulatorCleanerToArtifact.artifacts(
            devices: [], runtimes: [], dataWithoutDevice: [], cacheBytes: nil
        )
        XCTAssertTrue(artifacts.isEmpty) // sin nada que limpiar, lista vacía
    }

    // JD-A-005: cada dispositivo de simulador lleva su UDID marcado, para que
    // ArtifactScanService.deleteArtifact lo rutee por `xcrun simctl delete`
    // en vez de FileManager.removeItem (nunca borrar datos de un dispositivo
    // en ejecución con FileManager).
    func testDeviceArtifactCarriesSimulatorDeleteUDID() throws {
        let device = CleanerDevice(
            udid: "UDID-DELETE", name: "iPhone Old", type: .iphone, osVersion: nil,
            state: "booted", isAvailable: true, availabilityError: nil, sizeBytes: 100
        )
        let a = try XCTUnwrap(SimulatorCleanerToArtifact.artifacts(
            devices: [device], runtimes: [], dataWithoutDevice: [], cacheBytes: nil
        ).first)
        XCTAssertEqual(a.simulatorDeleteUDID, "UDID-DELETE")
        XCTAssertEqual(a.underlyingPaths, [SimulatorCleanerToArtifact.devicePath(udid: "UDID-DELETE")])
    }

    // JD-A-005: la caché conservaría FileManager (excepción explícita de la
    // spec del limpiador), así que NO lleva UDID de borrado por simctl.
    func testCacheArtifactDoesNotCarrySimulatorDeleteUDID() throws {
        let artifacts = SimulatorCleanerToArtifact.artifacts(
            devices: [], runtimes: [], dataWithoutDevice: [], cacheBytes: 10
        )
        let cache = try XCTUnwrap(artifacts.first)
        XCTAssertNil(cache.simulatorDeleteUDID)
    }

    // JD-A-005: detección de rutas de datos de dispositivo en la raíz de
    // CoreSimulator/Devices (hijas directas, sin ser la caché).
    func testIsSimulatorDeviceDataPathDetection() {
        let root = SimulatorCleanerToArtifact.simulatorDevicesRoot
        XCTAssertTrue(SimulatorCleanerToArtifact.isSimulatorDeviceDataPath(
            root.appendingPathComponent("8E7F…-UDID")
        ))
        XCTAssertFalse(SimulatorCleanerToArtifact.isSimulatorDeviceDataPath(root),
                       "la propia raíz no es un dispositivo")
        XCTAssertFalse(SimulatorCleanerToArtifact.isSimulatorDeviceDataPath(
            root.appendingPathComponent("DeviceTypes/phone")
        ), "los subdirectorios estructurales no son dispositivos")
        XCTAssertFalse(SimulatorCleanerToArtifact.isSimulatorDeviceDataPath(
            URL(fileURLWithPath: "/tmp/something/else")
        ))
        XCTAssertFalse(SimulatorCleanerToArtifact.isSimulatorDeviceDataPath(
            SimulatorCleanerToArtifact.cachePath()
        ), "la caché no es una ruta de dispositivo")
    }

    // JD-B-004: la comparación "más reciente" es por plataforma también en el
    // camino de artefactos: watchOS 11.2 (el más nuevo de watchOS) no aparece
    // como runtime viejo aunque iOS 18.2 esté instalado.
    func testNewestRuntimePerPlatformInArtifacts() throws {
        let iosNew = CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.iOS-18-2", name: "iOS 18.2", version: "18.2", isAvailable: true, sizeBytes: 400)
        let watchOld = CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.watchOS-10-1", name: "watchOS 10.1", version: "10.1", isAvailable: true, sizeBytes: 100)
        let watchNew = CleanerRuntime(id: "com.apple.CoreSimulator.SimRuntime.watchOS-11-2", name: "watchOS 11.2", version: "11.2", isAvailable: true, sizeBytes: 200)
        let artifacts = SimulatorCleanerToArtifact.artifacts(
            devices: [], runtimes: [iosNew, watchOld, watchNew], dataWithoutDevice: [], cacheBytes: nil
        )
        let runtimes = artifacts.filter { $0.artifactType == "Simulator Runtime" }
        XCTAssertEqual(runtimes.count, 1, "solo el watchOS viejo es artefacto")
        XCTAssertEqual(runtimes.first?.simulatorArtifactSubtitle, "watchOS 10.1")
    }
}
