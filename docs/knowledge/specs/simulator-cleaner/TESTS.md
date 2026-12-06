# Tests: Limpiador de simuladores (Simulator Cleaner)

---

## Acceptance Criteria

- [x] Given the scan, the list shows groups in order: Huérfanos, Datos sin dispositivo, Runtimes viejos, Disponibles, Caché de simuladores
- [x] Given the scan, no row shows a UDID or a path outside "Detalles técnicos"
- [x] Given the scan, nothing comes preselected
- [x] Given "Marcar los recomendados", only huérfanos and datos sin dispositivo get marked
- [x] Given "Conservar solo 1 iPhone y 1 iPad", everything else is marked except the runtimes those two devices need
- [x] Given no selection, "Revisar" is disabled with the text "Marca algo para ver cuánto se libera"
- [x] Given "Se liberarán X GB" and the total "Recomendado borrar" of the header, they agree
- [x] There is no path to deletion that does not pass through Revisión
- [ ] Canceling in Progreso stops at the end of the current element, never mid-element
- [x] A single failure does not stop the rest and appears in Resultado with its reason
- [x] In Simular mode nothing is deleted and the result says so
- [ ] The GB released in Resultado match the real difference in free disk space
- [ ] Without orphans or cache, the scan ends in "No hay simuladores sobrantes"

---

## Unit Tests

```
SimulatorCleanerModelTests
├── test_cleanupElement_reasonAndRecommendation_mapping()
├── test_cleanupPlan_totalBytesToRelease_sumsSelectedElements()
└── test_cleanerDevice_isOrphan_true_whenNotAvailable()

SimulatorCleanerGroupingTests
├── test_group_order_huérfanos_datosSinDispositivo_runtimesViejos_disponibles_caché()
└── test_cleanerRuntime_isOld_recommendedOptional()

SimulatorCleanerSelectionTests
├── test_marcarLosRecomendados_marksOnlyRecommended()
└── test_conservarSolo1iPhoneY1ipad_keepsRequiredRuntimes()

SimulatorCleanerDecodingTests
├── test_decode_devices_toleratesMissingOptionalFields()
└── test_decode_schemaChangeBetweenXcodeVersions_doesNotCrash()
```

## Integration Tests

```
SimulatorCleanerServiceTests
├── test_scan_readsSimctlJson_sources()
├── test_measure_sizes_usesDuSk_forDevicePaths_andDu_forCache()
└── test_execute_deletionOrder_shutdown_delete_runtime_delete_cache()

SimulatorCleanerFlowTests
├── test_revisión_isOnlyPathToDeletion()
└── test_simulate_mode_doesNotDeleteAnything()
```

## What Is Not Tested Here

- Real `simctl` output of a specific Xcode version (manual test on a Mac).
- Actual disk space differences (manual comparison with `du -sh`).
- SwiftUI view layout (covered by the feature's snapshot/manual tests).
