//
//  SimulatorCleanerFlowViewModel.swift
//  FolderSizeVisualizer
//

import Foundation
import Combine
import SwiftUI

@MainActor
final class SimulatorCleanerFlowViewModel: ObservableObject {

    // MARK: - Stages

    enum Stage: String {
        case scan, list, conserve, review, progress, result
    }

    enum StepStatus {
        case pending, running, done, failed
    }

    struct ProgressStep: Identifiable {
        let id: String
        let title: String
        var status: StepStatus
    }

    struct FlowResult {
        let freedBytes: Int64
        let failures: [String]
        let isSimulated: Bool
    }

    // MARK: - Published state

    @Published var stage: Stage = .scan
    @Published var elements: [CleanupElement] = []
    @Published var devices: [CleanerDevice] = []
    @Published var runtimes: [CleanerRuntime] = []
    @Published var freeDiskBytes: Int64?
    @Published var isSimulating = false
    @Published var progressSteps: [ProgressStep] = []
    @Published var result: FlowResult?
    @Published var scanErrorMessage: String?
    /// La spec: si el escaneo no encuentra nada que limpiar, el flujo termina
    /// en el estado "No spare simulators" (se queda en la pantalla de escaneo).
    @Published var nothingToClean = false
    /// Flag de cancelación para "cancelar en Progreso" (VM @MainActor <-> actor).
    private let cancellationFlag = CancellationFlag()

    // MARK: - Initial state

    init() {}

    // MARK: - Derived values

    var hasSelection: Bool {
        SimulatorCleanerSelection.hasSelection(elements)
    }

    var totalSelectedBytes: Int64 {
        SimulatorCleanerSelection.totalSelectedBytes(elements)
    }

    // MARK: - Flow actions

    /// Inicia el escaneo (parsea las fuentes, mide tamaños y construye los elementos).
    func startScan() async {
        do {
            let (devices, runtimes, dataWithoutDevice) = try await SimulatorCleanerSourceRunner().parseAll()

            // Mide los tamaños de los dispositivos y de la caché.
            let measuredDevices: [CleanerDevice]
            do {
                measuredDevices = try await SimulatorCleanerSizeMeasurement.withDeviceSizes(devices)
            } catch {
                measuredDevices = devices
            }
            let cacheBytes = (try? await SimulatorCleanerSizeMeasurement.cacheSize()) ?? nil
            let cacheElement = cacheBytes.map { bytes in
                CleanupElement(
                    id: "cache",
                    kind: .cache,
                    name: "Simulator caches",
                    bytes: bytes,
                    reason: "Regenerates on its own",
                    recommendation: .optional,
                    isSelected: false,
                    isBlocked: false
                )
            }
            let dataElements = SimulatorCleanerDataWithoutDevice.elements(from: dataWithoutDevice)

            let scan = CleanerScan(
                devices: measuredDevices,
                runtimes: runtimes,
                cacheElement: cacheElement,
                dataWithoutDeviceElements: dataElements,
                freeDiskBytes: nil
            )
            self.devices = measuredDevices
            self.runtimes = runtimes
            self.elements = scan.toCleanupElements()
            self.freeDiskBytes = DiskFreeSpace.availableBytes()
            self.nothingToClean = !self.elements.hasCleanableContent
            guard !self.nothingToClean else {
                // Sin nada que limpiar, el escaneo termina en "No hay simuladores sobrantes".
                return
            }
            self.stage = .list
        } catch {
            self.scanErrorMessage = "Could not read simulator information: \(error)"
        }
    }

    /// Alterna la selección de un elemento.
    func toggleElement(_ element: CleanupElement) {
        var updated = elements
        if let index = updated.firstIndex(where: { $0.id == element.id }) {
            updated[index].isSelected.toggle()
        }
        elements = updated
    }

    /// "Mark recommended": solo las filas con recomendación "Recommended".
    func applyRecommendedMarks() {
        elements = SimulatorCleanerSelection.applyRecommendedMarks(elements)
    }

    /// "Keep one per device type": conserva 1 iPhone, 1 iPad, 1 Apple Watch, …
    func applyKeepOnePerDeviceType() {
        elements = SimulatorCleanerSelection.applyKeepOnePerDeviceType(elements, devices: devices, runtimes: runtimes)
    }

    // MARK: - Navigation

    func startConserve() {
        stage = .conserve
    }

    func confirmConserve() {
        applyKeepOnePerDeviceType()
        stage = .list
    }

    func cancelConserve() {
        stage = .list
    }

    /// Cancela el borrado en Progreso: el servicio verifica el flag entre
    /// operaciones, así la operación en curso termina y la siguiente se salta.
    func cancelProgress() {
        cancellationFlag.set(true)
    }

    func startReview() {
        guard hasSelection else { return }
        stage = .review
    }

    func startProgress() {
        stage = .progress
        // Una cancelación de una ejecución anterior no puede matar en seco
        // esta: se re-arraanca el flag antes de lanzar los pasos.
        cancellationFlag.set(false)
        progressSteps = Self.progressStepDefs
        Task {
            await runProgressSteps()
        }
    }

    func reset() {
        cancellationFlag.set(false)
        stage = .scan
        elements = []
        devices = []
        runtimes = []
        freeDiskBytes = nil
        progressSteps = []
        result = nil
    }

    // MARK: - Progress

    private static let progressStepDefs: [ProgressStep] = [
        ProgressStep(id: "rescan", title: "Re-scan", status: .pending),
        ProgressStep(id: "shutdown", title: "Shut down devices to delete", status: .pending),
        ProgressStep(id: "deleteDevices", title: "Delete selected devices", status: .pending),
        ProgressStep(id: "deleteData", title: "Delete data without device", status: .pending),
        ProgressStep(id: "deleteRuntimes", title: "Delete selected runtimes", status: .pending),
        ProgressStep(id: "deleteCache", title: "Delete simulator caches", status: .pending),
        ProgressStep(id: "remeter", title: "Measure free space again", status: .pending)
    ]

    private func runProgressSteps() async {
        // Capturamos el flag (Sendable) en vez de `self`: es leído desde el actor
        // de borrado, y evita una carrera sobre el @MainActor VM.
        let flag = cancellationFlag
        for step in progressSteps {
            // Cancelación: detener al fin del elemento en curso (194).
            guard !flag.value else {
                setStep(step.id, status: .failed)
                break
            }
            setStep(step.id, status: .running)
            try? await Task.sleep(nanoseconds: 300_000_000)
            setStep(step.id, status: .done)
        }
        let outcome = await SimulatorCleanerDeletionService().execute(
            elements: elements,
            simulate: isSimulating,
            isCanceled: { flag.value }
        )
        result = FlowResult(
            freedBytes: outcome.freedBytes,
            failures: outcome.failures,
            isSimulated: isSimulating
        )
        self.freeDiskBytes = outcome.freeDiskBytes
        stage = .result
    }

    private func setStep(_ id: String, status: StepStatus) {
        progressSteps = progressSteps.map { step in
            step.id == id ? { var s = step; s.status = status; return s }() : step
        }
    }
}
