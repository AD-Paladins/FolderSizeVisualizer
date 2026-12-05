# iOS Simulator Scanner - Technical Design

## Architecture Overview

### Core Components

```
┌─────────────────────────────────────────────────────────────┐
│                     ArtifactScanViewModel                       │
│                     (SwiftUI observable)                        │
└─────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────┐
│                   ArtifactScanService                          │
│                      (Scanner)                                │
└─────────────────────────────────────────────────────────────┘
                              │
                      ┌───────┴───────┐
                      ▼               ▼
        ┌──────────────┐   ┌──────────────┐
        │   ArtifactTypes   │   │  DetectVolumes   │
        └──────────────┘   └──────────────┘
```

### New Artifact Types

#### `ISimulatorArtifact` (Core Model)
```swift
enum ArtifactType: String, CaseIterable {
    case coreSimulatorVolume = "Core Sim Volume"
    case deviceTypeProfile = "Device Type Profile"
    case simulatorLogs = "Simulator Logs"
    case deviceSupport = "Device Support"
}

struct IOSSimulatorArtifact: Codable, Sendable, Identifiable {
    let id = UUID()
    let artifactType: ArtifactType
    
    // Device info (for volumes)
    var udid: String?
    var name: String?
    var state: String?  // "booted", "poweredOff", etc.
    
    // Size and timing
    var sizeBytes: Int64
    var lastUsedDate: Date?
    
    // Xcode version detection
    var xcodeVersion: String?  // e.g., "Xcode 26.2.1"
    var isOld: Bool              // true if from Xcode 26/27+ (previously active)
    
    // Safety metadata
    var isSafeToDelete: Bool
    var isCurrentlyRunning: Bool
    var isAvailable: Bool
    
    // Rebuild cost
    var rebuildCostMinutes: Int
    
    // Paths
    var underlyingPaths: [URL]
}
```

#### `SimulatorVolumeArtifact` (Specialized)
```swift
struct SimulatorVolumeArtifact: Codable, Sendable, Identifiable {
    let id = UUID()
    var udid: String
    var name: String
    var version: String  // e.g., "Xcode 26.2.1"
    var state: SimulatorDeviceState
    var xcodeVersion: String?
    
    // Size
    var sizeBytes: Int64
    var lastUsedDate: Date?
    
    // Safety
    var isSafeToDelete: Bool
    var isCurrentlyRunning: Bool
    var rebuildCostMinutes: Int
    
    var underlyingPaths: [URL]
}
```

#### `SimulatorDeviceTypeArtifact`
```swift
struct SimulatorDeviceTypeArtifact: Codable, Sendable, Identifiable {
    let id = UUID()
    var deviceTypeName: String
    var version: String  // e.g., "Xcode 26.2.1"
    var sizeBytes: Int64
    var lastUsedDate: Date?
    var isSafeToDelete: Bool
    var underlyingPaths: [URL]
}
```

### Detection Pipeline

#### Step 1: Parse Simulator Config
```swift
func parseSimulatorDevices() async -> [SimulatorDevice] {
    // Uses /usr/bin/xcrun simctl list devices -j
    // Returns device metadata with udid, name, state
}

func parseSimulatorRuntimes() async -> [SimulatorRuntime] {
    // Uses /usr/bin/xcrun simctl list runtimes -j
    // Returns runtime version info
}
```

#### Step 2: Detect Volumes (New Logic)
```swift
func detectSimulatorVolumes() async -> [SimulatorVolumeArtifact] {
    // Path: /Library/Developer/CoreSimulator/Volumes
    // For each volume:
    //   - Check if assigned to any active device
    //   - Detect Xcode version from directory metadata
    //   - Calculate rebuild cost
    //   - Determine if safe to delete
    
    for volumeDir in directoryContents {
        let device = await detectVolumeDevice(volumeDir)
        if let artifact = createVolumeArtifact(volumeDir, device) {
            return [artifact]
        }
    }
}

func detectVolumeDevice(_ url: URL) async -> SimulatorDevice? {
    // Check if this volume is assigned to any simulator
    let devices = await parseSimulatorDevices()
    return devices.first { device in
        // Match volume udid to device udid
        return device.udid == url.udid
    }
}

func createVolumeArtifact(_ volumeDir: URL, _ device: SimulatorDevice) -> SimulatorVolumeArtifact {
    // Determine if old/new Xcode
    let isOld = device.xcodeVersion?.prefix("Xcode 25") == nil && 
                 device.xcodeVersion?.suffix("25") != nil
    
    return SimulatorVolumeArtifact(...)
}
```

#### Step 3: Detect Device Type Profiles
```swift
func detectDeviceTypeProfiles() async -> [SimulatorDeviceTypeArtifact] {
    // Path: /Library/Developer/CoreSimulator/Profiles/DeviceTypes
    // Scan for device type definition files
}

func detectDeviceTypeProfile(_ profileDir: URL) async -> SimulatorDeviceTypeArtifact {
    let profileName = profileDir.lastPathComponent
    let xcodeVersion = await detectProfileXcodeVersion(profileName)
    
    return SimulatorDeviceTypeArtifact(...)
}
```

#### Step 4: Safety Assessment
```swift
func assessSafety(_ device: SimulatorDevice) async -> (isSafe: Bool, isRunning: Bool) {
    // Check if any device is currently running in this version
    let isRunning = device.state.lowercased() == "booted"
    
    // Check if this device type is in current usage
    let activeDevices = await parseSimulatorDevices()
    let isCurrentlyUsed = activeDevices.contains { $0.udid == device.udid }
    
    return (isSafe: !isRunning && !isCurrentlyUsed, isRunning: isRunning)
}
```

### UI Implementation

#### Navigation Structure (SidebarView.swift)
```swift
var body: some View {
    VStack(alignment: .leading, spacing: 16) {
        Toggle("Developer mode: ", isOn: $isDeveloperModeEnabled)
            .font(.headline)

        Text("Scan")
            .font(.headline)

        Button { selectFolder() } label: {
            Label("Select Folder", systemImage: "folder")
        }
        .buttonStyle(.borderedProminent)

        Divider()

        Text("iOS Simulators")
            .font(.headline)
            .foregroundColor(.blue)

        if let urls = await findSimulatorVolumes() {
            // Display volume list with badges
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160))]) {
                    for volume in urls {
                        SimulatorVolumeCard(volume: volume)
                            .padding(12)
                            .background(volume.isSafeToDelete ? Color.green.opacity(0.1) : Color.red.opacity(0.1))
                            .cornerRadius(8)
                    }
                }
            }
        }

        // ... existing toggles and controls
    }
}
```

#### New Artifact Card Component
```swift
struct SimulatorVolumeCard: View {
    let volume: SimulatorVolumeArtifact
    let onRemove: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                VolumeAvatar()
                    .frame(width: 60, height: 60)
                    .frame(maxWidth: .infinity)
                
                VStack(alignment: .leading, spacing: 4) {
                    Label(name, systemImage: "circle.fill")
                        .font(.headline)
                    
                    Text(name + " (Xcode \(xcodeVersion ?? "unknown"))")
                        .font(.subheadline)
                        .foregroundColor(volume.isOld ? .primary : .secondary)
                    
                    // Safety badges
                    HStack(spacing: 4) {
                        if volume.isCurrentlyRunning {
                            Label("Running", systemImage: "play.circle.fill")
                                .foregroundStyle(.red)
                                .font(.caption)
                                .padding(4)
                                .background(Color.red.opacity(0.2))
                                .cornerRadius(4)
                        }
                        
                        if volume.isSafeToDelete {
                            Label("Safe", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                                .font(.caption)
                                .padding(4)
                                .background(Color.green.opacity(0.2))
                                .cornerRadius(4)
                        }
                    }
                }
                
                Text("\(formatSize(sizeBytes)) - \(formatTime(rebuildCostMinutes))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            
            Spacer()
            
            Button(action: { onRemove() }) {
                Label("Delete", systemImage: "trash.circle.fill")
                    .font(.subheadline)
                    .foregroundColor(volume.isSafeToDelete ? .green : .red)
            }
            .padding(8)
            .background(volume.isSafeToDelete ? Color.green.opacity(0.1) : Color.red.opacity(0.1))
            .cornerRadius(6)
            .padding(8)
        }
        .frame(maxWidth: .infinity)
        .padding(8)
    }
}
```

### Xcode Version Detection Logic

```swift
func detectProfileXcodeVersion(_ profileName: String) async -> String? {
    // Extract version from profile path/name
    // Common patterns:
    //   - /Library/Developer/CoreSimulator/Profiles/DeviceTypes/iPhone 14 Pro Xcode 26.x.x
    //   - Profile data embedded with version string
    
    if profileName.contains("Xcode ") {
        let version = profileName.components(separatedBy: " ").dropLast(1).first
        return version
    }
    
    // Check profile metadata for version info
    let metadata = try? FileManager.default.attributesOfItem(atPath: profileDir.path)
    // Parse any embedded version strings
}

func detectVolumeXcodeVersion(_ directoryName: String) async -> String? {
    // Scan volume directory for version indicators
    // Look for files/directories containing version numbers
    // Common patterns in Xcode 26/27 volumes
}

func detectOldXcode(_ volume: SimulatorDevice) -> Bool {
    let xcodeVersion = volume.xcodeVersion
    
    // Xcode 26 and 27 are considered "old" if no newer version is installed
    if let version = xcodeVersion {
        let parts = version.components(separatedBy: ".")
        return (
            parts.count >= 1 &&
            parts[0] == "26" || 
            parts[0] == "27"
        )
    }
    
    // Default: if no version detected, assume older
    return true
}
```

### File System Paths

```swift
// New paths to scan
let simulatorVolumes = "/Library/Developer/CoreSimulator/Volumes"
let deviceTypeProfiles = "/Library/Developer/CoreSimulator/Profiles/DeviceTypes"

// Existing paths (for completeness)
let simulatorLogs = "/Library/Developer/Xcode/iOS Device Logs"
let simulatorDeviceSupport = "/Library/Developer/Xcode/iOS Device Support"
```

## Implementation Dependencies

- [ ] `ArtifactTypes.swift` - New enum for artifact types
- [ ] `IOSSimulatorArtifact.swift` - New artifact model
- [ ] `SimulatorVolumeDetector.swift` - Detection logic
- [ ] `VolumeCardView.swift` - New UI component
