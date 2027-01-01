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

// Shadows the system function to act like the moment after mounting, when the path is not published yet.
var volumePathsArePublished = true
func DADiskCopyDescription(_ disk: DADisk) -> CFDictionary? {
    guard let description = DiskArbitration.DADiskCopyDescription(disk) else { return nil }
    guard !volumePathsArePublished, let copy = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, description) else { return description }
    CFDictionaryRemoveValue(copy, Unmanaged.passUnretained(kDADiskDescriptionVolumePathKey).toOpaque())
    return copy
}
