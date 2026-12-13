# Tests: Limpiador de simuladores (Simulator Cleaner)

---

## Acceptance Criteria

- [x] Given the scan, the list shows groups in order: Huérfanos, Datos sin dispositivo, Runtimes viejos, Disponibles, Caché de simuladores
- [x] Given the scan, no row shows a UDID or a path outside "Detalles técnicos"
- [x] Given the scan, nothing comes preselected
- [x] Given "Marcar los recomendados", only huérfanos and datos sin dispositivo get marked
- [x] Given "Conservar solo 1 iPhone y 1 iPad", everything else is marked except the runtimes those two devices need
- [x] Given "Keep one per device type", the largest available device of each type (iPhone, iPad, Apple Watch, Apple TV, Vision) is conserved and everything else is marked except the runtimes the kept devices need
- [x] Given no selection, "Revisar" is disabled with the text "Marca algo para ver cuánto se libera"
- [x] Given "Se liberarán X GB" and the total "Recomendado borrar" of the header, they agree
- [x] There is no path to deletion that does not pass through Revisión
- [x] Canceling in Progreso stops at the end of the current element, never mid-element
- [x] A single failure does not stop the rest and appears in Resultado with its reason
- [x] In Simular mode nothing is deleted and the result says so
- [x] The GB released in Resultado match the real difference in free disk space
- [x] Without orphans or cache, the scan ends in "No hay simuladores sobrantes"

---

## Unit Tests

```text
SimulatorCleanerModelTests
├── test_cleanupElement_reasonAndRecommendation_mapping()
├── test_cleanupPlan_totalBytesToRelease_sumsSelectedElements()
└── test_cleanerDevice_isOrphan_true_whenNotAvailable()

SimulatorCleanerGroupingTests
├── test_group_order_huérfanos_datosSinDispositivo_runtimesViejos_disponibles_caché()
└── test_cleanerRuntime_isOld_recommendedOptional()

SimulatorCleanerSelectionTests
├── test_markRecommended_marksOnlyRecommended()
├── test_keepOnePerDeviceType_keepsRequiredRuntimes()
├── test_keepOnePerDeviceType_keepsLargestAvailableWatch()
├── test_keepOnePerDeviceType_independentRuleProbes()  // ties, orphans, nil sizes, A/B consistency
└── test_developerTool_simulatorCleaner_displayName()

SimulatorCleanerDecodingTests
├── test_decode_devices_toleratesMissingOptionalFields()
└── test_decode_schemaChangeBetweenXcodeVersions_doesNotCrash()
```

## Integration Tests

```text
SimulatorCleanerServiceTests
├── test_execute_simulateDoesNotDelete_freedIsRealDifference()
├── test_execute_cancellationStopsAtElementBoundary()
└── test_execute_selectedDeviceTreatedAsOrphanWhenSourcesEmpty()

SimulatorCleanerDiskTests
└── test_freed_beforeMinusAfter()

SimulatorCleanerFlowTests
├── test_hasCleanableContent_falseWhenOnlyAvailable()
├── test_hasCleanableContent_falseWhenEmpty()
├── test_hasCleanableContent_trueWhenSomethingCleanable()
└── test_cancellationFlag_setAndRead()
```

## What Is Not Tested Here

- Real `simctl` output of a specific Xcode version (manual test on a Mac).
- Actual free-space difference across an *actual* deletion on disk (the formula is tested in `SimulatorCleanerDiskTests/test_freed_beforeMinusAfter()`; the real-disk comparison is a manual check with `du -sh`).
- SwiftUI view layout (covered by the feature's snapshot/manual tests).
