import Cocoa
import DiskArbitration

// Stand-ins for the Kit parts used by the disk models and the activity reader.
var showRemovableDisks = false
extension Store {
    func bool(key: String, defaultValue: Bool) -> Bool { key == "Disk_removable" ? showRemovableDisks : defaultValue }
}

public protocol RemoteType {
    func remote() -> String?
}

enum disk_s {
    static let startupVolumeGroupID: String? = nil
}

func localizedString(_ key: String) -> String { key }

// Shadows the system function to count how often the volumes are looked up.
var volumeLookups = 0
func DASessionCreate(_ allocator: CFAllocator?) -> DASession? {
    volumeLookups += 1
    return DiskArbitration.DASessionCreate(allocator)
}
