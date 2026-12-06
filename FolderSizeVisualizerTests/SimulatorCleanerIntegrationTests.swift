//
//  SimulatorCleanerIntegrationTests.swift
//  FolderSizeVisualizer
//

import Foundation
import Testing
@testable import FolderSizeVisualizer

// MARK: - Servicio de borrado (194, 197)

@MainActor
@Suite("SimulatorCleanerServiceTests")
struct SimulatorCleanerServiceTests {

    /// Caja contadora Sendable para usarla dentro de cierres @Sendable sin
    /// carreras sobre un `var` capturado.
    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var _value = 0
        var value: Int { lock.lock(); defer { lock.unlock() }; return _value }
        func increment() { lock.lock(); _value += 1; lock.unlock() }
    }

    private func orphanElement() -> CleanupElement {
        CleanupElement(id: "device-ORPHAN", kind: .device, name: "fantasma", bytes: nil, reason: nil, recommendation: .recommended, isSelected: true, isBlocked: false)
    }

    private func cacheElement() -> CleanupElement {
        CleanupElement(id: "cache", kind: .cache, name: "Caché de simuladores", bytes: 1_000, reason: nil, recommendation: .optional, isSelected: true, isBlocked: false)
    }

    @Test("execute: en modo simular se recorre el flujo pero NO bor nada (registro 196/197)")
    func test_execute_simulateDoesNotDelete_freedIsRealDifference() async {
        let service = SimulatorCleanerDeletionService()
        let elements = [ orphanElement(), cacheElement() ]
        let totalSelected = elements.reduce(0) { $0 + ($1.bytes ?? 0) } // 1_000 (proyectado)

        let outcome = await service.execute(elements: elements, simulate: true) { false }

        #expect(outcome.records.count == 2) // huérfano + caché se recorre
        #expect(outcome.records.map(\.name) == ["Borrar huérfanos (unavailable)", "Caché de simuladores"])
        #expect(outcome.freedBytes != totalSelected) // 197: no es la suma proyectada
        #expect(outcome.freedBytes == 0)             // nada se borró de verdad (antes == después)
    }

    @Test("execute: cancela al fin del elemento en curso, no a la mitad (194)")
    func test_execute_cancellationStopsAtElementBoundary() async {
        let service = SimulatorCleanerDeletionService()
        let elements = [ orphanElement(), cacheElement() ]

        // Baseline: sin cancelar, el flujo recorre todas las verificaciones.
        let baseline = Counter()
        let full = await service.execute(elements: elements, simulate: true) { baseline.increment(); return false }
        let totalChecks = baseline.value // verificaciones totales del flujo completo

        #expect(full.records.count == 2)
        #expect(full.records.map(\.name) == ["Borrar huérfanos (unavailable)", "Caché de simuladores"])

        // Cancel en la última verificación: la caché (última operación) se salta,
        // pero el elemento en curso (huérfanos) ya se completó.
        let cancel = Counter()
        let cancelled = await service.execute(elements: elements, simulate: true) {
            cancel.increment()
            return cancel.value >= totalChecks
        }

        #expect(cancelled.records.count == 1)
        #expect(cancelled.records.first?.name == "Borrar huérfanos (unavailable)")
        #expect(!cancelled.records.contains { $0.name == "Caché de simuladores" })
    }

    @Test("execute: en el entorno de pruebas parseAll() devuelve vacío: el dispositivo seleccionado se trata como huérfano")
    func test_execute_selectedDeviceTreatedAsOrphanWhenSourcesEmpty() async {
        let service = SimulatorCleanerDeletionService()
        let elements = [ orphanElement() ]

        let outcome = await service.execute(elements: elements, simulate: true) { false }

        #expect(outcome.records.map(\.name) == ["Borrar huérfanos (unavailable)"])
    }
}

// MARK: - Espacio libre (197)

@MainActor
@Suite("SimulatorCleanerDisk Tests")
struct SimulatorCleanerDiskTests {

    @Test("freed: la diferencia real (después - antes); 0 si falta una medición")
    func test_freed_beforeMinusAfter() {
        #expect(SimulatorCleanerDisk.freed(before: 1000, after: 1300) == 300)
        #expect(SimulatorCleanerDisk.freed(before: 1000, after: 1000) == 0)
        #expect(SimulatorCleanerDisk.freed(before: nil, after: 700) == 0)
        #expect(SimulatorCleanerDisk.freed(before: 1000, after: nil) == 0)
    }
}

// MARK: - Consulta de escaneo (198) y cancelación

@MainActor
@Suite("SimulatorCleanerFlowTests")
struct SimulatorCleanerFlowTests {

    private func el(id: String, rec: CleanupRecommendation, bytes: Int64? = nil) -> CleanupElement {
        CleanupElement(id: id, kind: .device, name: id, bytes: bytes, reason: nil, recommendation: rec, isSelected: false, isBlocked: false)
    }

    @Test("hasCleanableContent: false cuando solo hay dispositivos disponibles (recomendación .none)")
    func test_hasCleanableContent_falseWhenOnlyAvailable() {
        let elements = [
            el(id: "device-A", rec: .none, bytes: 10),
            el(id: "device-B", rec: .none, bytes: 20)
        ]
        #expect(elements.hasCleanableContent == false)
    }

    @Test("hasCleanableContent: false con lista vacía")
    func test_hasCleanableContent_falseWhenEmpty() {
        let elements: [CleanupElement] = []
        #expect(elements.hasCleanableContent == false)
    }

    @Test("hasCleanableContent: true con huérfano, datos sin dispositivo, runtime viejo o caché")
    func test_hasCleanableContent_trueWhenSomethingCleanable() {
        #expect([ el(id: "device-O", rec: .recommended) ].hasCleanableContent == true)
        #expect([ el(id: "data-x", rec: .recommended) ].hasCleanableContent == true)
        #expect([ el(id: "rt-old", rec: .optional) ].hasCleanableContent == true)
        #expect([ el(id: "cache", rec: .optional, bytes: 1_000) ].hasCleanableContent == true)
    }

    @Test("CancellationFlag: set/value seguros entre hilos")
    func test_cancellationFlag_setAndRead() {
        let flag = CancellationFlag()
        #expect(flag.value == false)
        flag.set(true)
        #expect(flag.value == true)
        flag.set(false)
        #expect(flag.value == false)
    }
}
