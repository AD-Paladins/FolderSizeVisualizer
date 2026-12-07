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
}
