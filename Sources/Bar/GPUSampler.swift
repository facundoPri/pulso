import Foundation
import IOKit

/// GPU utilization. Create and sample on the same serial queue.
final class GPUSampler {
    private var accelerator: io_service_t = 0

    deinit {
        if accelerator != 0 { IOObjectRelease(accelerator) }
    }

    func read() -> Int? {
        if accelerator != 0 {
            if let value = utilization(of: accelerator) { return value }
            // The accelerator may have changed after wake.
            IOObjectRelease(accelerator)
            accelerator = 0
        }

        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("IOAccelerator"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }

        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { return nil }
            if let value = utilization(of: service) {
                accelerator = service
                return value
            }
            IOObjectRelease(service)
        }
    }

    private func utilization(of service: io_service_t) -> Int? {
        guard let stats = IORegistryEntryCreateCFProperty(
            service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() as? NSDictionary,
              let value = stats["Device Utilization %"] as? Int,
              (0...100).contains(value)
        else { return nil }
        return value
    }
}
