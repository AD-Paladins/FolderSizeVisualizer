# iOS Simulator Scanner - Implementation Tasks

## Task Breakdown

### Phase 1: Foundation (Priority: High)

#### [1.1] Create New Artifact Types
- [ ] **`artifact-types.swift`**
  - Create `ArtifactType` enum
  - Create `IOSSimulatorArtifact` model with properties
  - Create `SimulatorVolumeArtifact` model
  - Create `SimulatorDeviceTypeArtifact` model
  
- [ ] **`artifact-detector-extensions.swift`**
  - Add protocol conformance for simulator detection
  - Add volume scanning logic
  - Add device type profile scanning logic

#### [1.2] Create Volume Detection Logic
- [ ] **`volume-detection.swift`**
  - Implement `detectSimulatorVolumes()` function
  - Add udid matching to current devices
  - Calculate rebuild cost for each volume
  - Determine safety status

#### [1.3] Create Version Detection
- [ ] **`version-detection.swift`**
  - Extract Xcode version from volume/profile data
  - Implement `detectOldXcode()` logic
  - Return version string or `nil`

### Phase 2: Safety Assessment (Priority: High)

#### [2.1] Current Usage Check
- [ ] **`safety-assessment.swift`**
  - Check if device is currently assigned to a running simulator
  - Check device type profile current usage
  - Implement `assessSafety()` function

#### [2.2] Rebuild Cost Estimation
- [ ] **`rebuild-cost-estimation.swift`**
  - Implement formula for rebuild time (~1-5 minutes)
  - Factor in device type complexity
  - Return `Int` minutes

#### [2.3] Safety Badge Logic
- [ ] **`safety-badge.swift`**
  - Determine badge type based on state
  - Map to UI visual indicators
  - Generate display text

### Phase 3: UI Implementation (Priority: Medium)

#### [3.1] Sidebar Enhancement
- [ ] **`SidebarView.swift`**
  - Add "iOS Simulators" section
  - Add volume list display
  - Add delete controls

#### [3.2] New View Components
- [ ] **`volume-card-view.swift`**
  - Create `SimulatorVolumeCard` view
  - Add volume avatar
  - Add detail labels
  - Add delete button
  
- [ ] **`simulation-list-view.swift`**
  - Create `VolumeListContent` content view
  - Handle scrollable grid layout

#### [3.3] Navigation Updates
- [ ] **`ContentView.swift`**
  - Update sidebar navigation structure
  - Handle selected volume navigation
  - Add "Start Over" reset for simulator scan

### Phase 4: Integration & Testing (Priority: Medium)

#### [4.1] Scanner Service Update
- [ ] **`artifact-scan-service.swift`**
  - Add `scanSimulators()` method
  - Integrate with existing detection pipeline
  - Add progress callbacks for simulator detection

#### [4.2] ViewModel Update
- [ ] **`artifact-scan-viewmodel.swift`**
  - Add `simulateSimulators()` method
  - Handle volume data updates
  - Add safety badge display

#### [4.3] Unit Tests
- [ ] **`SimulatorVolumeArtifactTests.swift`**
  - Test artifact creation
  - Test version detection
  - Test safety assessment logic
  
- [ ] **`IntegrationTests.swift`**
  - Test volume detection end-to-end
  - Test UI flow scenarios

### Phase 5: Documentation & Refinement (Priority: Low)

#### [5.1] Documentation
- [ ] Update `docs/knowledge/specs/ios-simulator-scan/SPEC.md`
- [ ] Add implementation notes
- [ ] Document new paths

#### [5.2] Code Review
- [ ] Review artifact type design
- [ ] Review detection logic accuracy
- [ ] Review UI component patterns

#### [5.3] Performance Optimization
- [ ] Add caching for volume scanning
- [ ] Implement lazy loading for large volume lists
- [ ] Optimize safety assessment

## Task Dependencies

```
1.1 → 1.2 → 1.3
1.2 → 2.1 → 2.3 → 3.1 → 3.2 → 3.3
2.3 → 4.1 → 4.2
3.2 → 3.3
```

## Estimated Effort

| Phase | Tasks | Estimated Hours |
|-------|-------|-----------------|
| 1. Foundation | 3 | 6-8 |
| 2. Safety Assessment | 4 | 8-10 |
| 3. UI Implementation | 5 | 10-12 |
| 4. Integration & Testing | 3 | 6-8 |
| 5. Documentation | 2 | 2-4 |
| **Total** | **17** | **32-42** |

## Priority Matrix

| Priority | Impact | Effort | Task |
|----------|--------|--------|------|
| **High** | High | Medium | 1.1, 1.2, 2.1 |
| **High** | High | Medium | 2.2, 2.3 |
| **Medium** | Medium | Medium | 3.1, 3.2 |
| **Medium** | Low | Low | 4.1, 4.2 |
| **Low** | Low | Low | 5.1-5.3 |
