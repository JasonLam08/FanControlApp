import Foundation
import CoreFoundation
import IOKit

struct TemperatureSensorReading: Identifiable {
    let id: String
    let name: String
    let temperature: Double
    let locationID: Int64
}

private typealias IOHIDEventSystemClientRef = CFTypeRef
private typealias IOHIDServiceClientRef = CFTypeRef
private typealias IOHIDEventRef = CFTypeRef

@_silgen_name("IOHIDEventSystemClientCreate")
private func IOHIDEventSystemClientCreate(_ allocator: CFAllocator?) -> Unmanaged<IOHIDEventSystemClientRef>?

@_silgen_name("IOHIDEventSystemClientCopyServices")
private func IOHIDEventSystemClientCopyServices(_ client: IOHIDEventSystemClientRef) -> Unmanaged<CFArray>?

@_silgen_name("IOHIDServiceClientCopyProperty")
private func IOHIDServiceClientCopyProperty(_ service: IOHIDServiceClientRef, _ key: CFString) -> Unmanaged<CFTypeRef>?

@_silgen_name("IOHIDServiceClientCopyEvent")
private func IOHIDServiceClientCopyEvent(_ service: IOHIDServiceClientRef, _ type: Int64, _ matching: IOHIDEventRef?, _ options: UInt32) -> Unmanaged<IOHIDEventRef>?

@_silgen_name("IOHIDEventGetFloatValue")
private func IOHIDEventGetFloatValue(_ event: IOHIDEventRef, _ field: Int32) -> Double

final class HIDSensorService {
    private let temperatureEventType: Int64 = 15
    private let temperatureUsagePage = 0xFF00
    private let temperatureUsage = 5

    func readTemperatures() -> [TemperatureSensorReading] {
        guard let client = IOHIDEventSystemClientCreate(nil)?.takeRetainedValue(),
              let servicesArray = IOHIDEventSystemClientCopyServices(client)?.takeRetainedValue() else {
            return []
        }

        var readings: [String: TemperatureSensorReading] = [:]

        for serviceObject in servicesArray as [AnyObject] {
            let service = serviceObject as CFTypeRef

            guard intProperty(service, "PrimaryUsagePage") == temperatureUsagePage,
                  intProperty(service, "PrimaryUsage") == temperatureUsage,
                  let event = IOHIDServiceClientCopyEvent(service, temperatureEventType, nil, 0)?.takeRetainedValue()
            else { continue }

            let field = Int32(temperatureEventType << 16)
            let temperature = IOHIDEventGetFloatValue(event, field)
            guard temperature > -20, temperature < 150 else { continue }

            let name = stringProperty(service, "Product").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }

            let locationID = int64Property(service, "LocationID") ?? 0
            let id = "\(name)-\(locationID)"

            let reading = TemperatureSensorReading(
                id: id,
                name: name,
                temperature: temperature,
                locationID: locationID
            )

            if let existing = readings[id] {
                if reading.temperature > existing.temperature {
                    readings[id] = reading
                }
            } else {
                readings[id] = reading
            }
        }

        return readings.values.sorted {
            if $0.name == $1.name { return $0.locationID < $1.locationID }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private func copyProperty(_ service: IOHIDServiceClientRef, _ key: String) -> CFTypeRef? {
        IOHIDServiceClientCopyProperty(service, key as CFString)?.takeRetainedValue()
    }

    private func stringProperty(_ service: IOHIDServiceClientRef, _ key: String) -> String {
        guard let value = copyProperty(service, key) else { return "" }
        if CFGetTypeID(value) == CFStringGetTypeID() {
            return value as! String
        }
        return String(describing: value)
    }

    private func intProperty(_ service: IOHIDServiceClientRef, _ key: String) -> Int? {
        guard let value = copyProperty(service, key),
              CFGetTypeID(value) == CFNumberGetTypeID() else { return nil }
        var result: Int32 = 0
        CFNumberGetValue((value as! CFNumber), .sInt32Type, &result)
        return Int(result)
    }

    private func int64Property(_ service: IOHIDServiceClientRef, _ key: String) -> Int64? {
        guard let value = copyProperty(service, key),
              CFGetTypeID(value) == CFNumberGetTypeID() else { return nil }
        var result: Int64 = 0
        CFNumberGetValue((value as! CFNumber), .sInt64Type, &result)
        return result
    }
}
