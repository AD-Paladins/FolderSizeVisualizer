# iOS Simulator Scanner - UI Design Specifications

## Navigation Structure

### Main App Layout
```
┌─────────────────────────────────────────────────────────────┐
│                     NavigationSplitView                         │
├─────────────────────────────────────────────────────────────┤
│  Left Panel                          Right Panel               │
│  ┌─────────────┐                    ┌─────────────────────┐  │
│  │ Sidebar     │                    │                      │  │
│  │             │                    │                      │  │
│  │ - Scan      │                    │  iOS Simulator List   │  │
│  │ - Select    │                    │  [Volume 1]            │  │
│  │ - Options   │                    │  [Volume 2]            │  │
│  │ - Progress │                    │  [Volume 3]            │  │
│  └─────────────┘                    └─────────────────────┘  │
└─────────────────────────────────────────────────────────────┘
```

### Sidebar Items (in order)
1. **Developer Mode Toggle** - Controls developer-specific detection
2. **Scan Button** - Initiates new scan
3. **iOS Simulators** - New section (added after developer mode toggle)
4. **Advanced Options** - Hidden behind options menu

## Component Specifications

### Volume Card Component

```
┌────────────────────────────────────────────────────────────┐
│                                                             │
│   [Avatar] Name (Xcode 25)         Safe  - 2 min         │
│   [Icon] "Xcode 26.2.1"  [Green Badge] [Red Badge]        │
│                                                             │
│   Size: 2.3 GB | Rebuild: 2 min                          │
│   Action: [Delete]                                         │
│                                                             │
└────────────────────────────────────────────────────────────┘
```

### Badge System

| Badge | Icon | Color | Text | Meaning |
|-------|------|-------|------|---------|
| Safe | ✅ | Green | "Safe to Delete" | Can be safely removed |
| Running | ▶️ | Red | "Currently Running" | Active device, cannot delete |
| Safe (Warning) | ⚠️ | Orange | "Safe - Verify" | Safe but verify impact |
| Unknown | ❓ | Gray | "Unknown" | Detection failed |

### Rebuild Cost Display

```
Estimated rebuild time: 1-5 minutes per device
- Device types: iOS 14+ (faster)
- Device types: iOS 20+ (slower)
- Device types: Custom (variable)
```

### File Structure for New Components

```
FolderSizeVisualizer/
├── Views/
│   ├── iOS Simulators/
│   │   ├── VolumeCardView.swift
│   │   ├── VolumeListContent.swift
│   │   └── SimulationListView.swift
│   └── Utils/
│       ├── RebuildEstimator.swift
│       └── BadgeRenderer.swift
├── Models/
│   ├── IOSSimulatorArtifact.swift
│   ├── SimulatorVolumeArtifact.swift
│   └── VolumeDetector.swift
├── Services/
│   ├── VolumeScanner.swift
│   └── SimulatorDetector.swift
```
