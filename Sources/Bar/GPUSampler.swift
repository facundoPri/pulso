import Foundation
import IOKit

/// Uso de toda la GPU. Crear y consultar en una misma cola serial.
final class GPUSampler {
    private var accelerator: io_service_t = 0

    deinit {
        if accelerator != 0 { IOObjectRelease(accelerator) }
    }

    func read() -> Int? {
        if accelerator != 0 {
            if let value = utilization(of: accelerator) { return value }
            // El servicio puede haber cambiado al volver del reposo.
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
