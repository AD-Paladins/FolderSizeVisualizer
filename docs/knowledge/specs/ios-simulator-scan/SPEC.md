# iOS Simulator Scanner - Spec Document

## Overview
A new SwiftUI navigation section identifying and helping users clean up old iOS Simulator artifacts created for Xcode 26 and 27, which become inaccessible after Xcode updates and accumulate wasted disk space.

## Problem Statement
When upgrading to Xcode 26 or 27, Xcode creates new simulator device types with runtimes. Old simulators (from Xcode 25 and earlier) remain:
- **Location**: `/Library/Developer/CoreSimulator/Volumes`
- **Status**: Inaccessible from Xcode, not self-cleaning
- **Impact**: Accumulate over time (~several GB), wasting valuable space
- **Detection challenge**: Hidden in complex directory structures

## Success Criteria
- [ ] Users can identify iOS Simulator artifacts specifically
- [ ] Old simulators (Xcode 26/27+) are detectable and flaggable
- [ ] Clear distinction between safe-to-delete vs. unsafe artifacts
- [ ] Safety badge shows rebuild cost estimation

## Scope

### Out of Scope
- [x] General simulator detection (already implemented)
- [x] Device profile scanning (existing)

### In Scope
- New "iOS Simulators" navigation section
- Detect all CoreSimulator volumes and device type profiles
- Categorize old vs. new simulators by Xcode version
- Safety analysis with rebuild cost estimation

## Related Specs
- `/specs/navigation-bridge/` - N/A (pure SwiftUI)

## Dependencies
- `docs/knowledge/agents/architect.md` - Design architecture
- `FolderSizeVisualizer/Services/ArtifactDetectors/SimulatorArtifactDetector.swift` - Base detector pattern

## Status
- [ ] Spec created
- [ ] Design created
- [ ] Tasks defined
- [ ] Implementation pending
