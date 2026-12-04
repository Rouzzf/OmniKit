import Foundation

public struct USBDeviceRecord: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let manufacturer: String
    public let speedRaw: String
    public let speedTierLabel: String
    public let speedColorHex: String
    public let busType: String
    public let currentMa: String?
    public let vendorID: String?
    public let productID: String?

    public init(
        id: String,
        name: String,
        manufacturer: String,
        speedRaw: String,
        speedTierLabel: String,
        speedColorHex: String,
        busType: String,
        currentMa: String? = nil,
        vendorID: String? = nil,
        productID: String? = nil
    ) {
        self.id = id
        self.name = name
        self.manufacturer = manufacturer
        self.speedRaw = speedRaw
        self.speedTierLabel = speedTierLabel
        self.speedColorHex = speedColorHex
        self.busType = busType
        self.currentMa = currentMa
        self.vendorID = vendorID
        self.productID = productID
    }
}

public struct PowerAdapterInfo: Codable, Sendable, Equatable {
    public let isConnected: Bool
    public let watts: Int?
    public let adapterName: String?

    public init(isConnected: Bool, watts: Int? = nil, adapterName: String? = nil) {
        self.isConnected = isConnected
        self.watts = watts
        self.adapterName = adapterName
    }
}

public struct HardwareConnectivitySnapshot: Sendable, Equatable {
    public let usbDevices: [USBDeviceRecord]
    public let thunderboltDevices: [USBDeviceRecord]
    public let powerAdapter: PowerAdapterInfo

    public init(
        usbDevices: [USBDeviceRecord],
        thunderboltDevices: [USBDeviceRecord],
        powerAdapter: PowerAdapterInfo
    ) {
        self.usbDevices = usbDevices
        self.thunderboltDevices = thunderboltDevices
        self.powerAdapter = powerAdapter
    }
}

/// Pure parser & scanner for USB cable negotiation speed, Thunderbolt links, and USB-C PD wattage (WhatCable-style).
public enum USBInspectorEngine {
    public static func classifySpeed(_ raw: String) -> (label: String, colorHex: String) {
        let lower = raw.lowercased()
        if lower.contains("80 gb") || lower.contains("40 gb") || lower.contains("20 gb") {
            return (OmniL10n.locf("USB4 / 雷电高速 (%@)", "\(raw)"), "#10B981")
        }
        if lower.contains("10 gb") {
            return ("USB 3.2 Gen2 · 10 Gbps", "#06B6D4")
        }
        if lower.contains("5 gb") {
            return ("USB 3.0 · 5 Gbps", "#3B82F6")
        }
        if lower.contains("480 mb") {
            return (OmniL10n.loc("USB 2.0 · 480 Mbps (仅低速/充电线)"), "#F59E0B")
        }
        if lower.contains("12 mb") || lower.contains("1.5 mb") {
            return ("USB 1.1 · \(raw)", "#EF4444")
        }
        return (raw.isEmpty ? OmniL10n.loc("未知速率") : raw, "#64748B")
    }

    public static func parseSystemProfilerJSON(usbData: Data?, thunderboltData: Data?, powerData: Data?) -> HardwareConnectivitySnapshot {
        var usbDevices: [USBDeviceRecord] = []
        var tbDevices: [USBDeviceRecord] = []
        var adapter = PowerAdapterInfo(isConnected: false)

        if let usbData,
           let root = try? JSONSerialization.jsonObject(with: usbData) as? [String: Any],
           let buses = root["SPUSBDataType"] as? [[String: Any]] {
            for bus in buses {
                let items = bus["_items"] as? [[String: Any]] ?? []
                collectUSBItems(items, busName: (bus["_name"] as? String) ?? "USB Bus", into: &usbDevices)
            }
        }

        if let tbData = thunderboltData,
           let root = try? JSONSerialization.jsonObject(with: tbData) as? [String: Any],
           let buses = root["SPThunderboltDataType"] as? [[String: Any]] {
            for bus in buses {
                let name = (bus["_name"] as? String) ?? "Thunderbolt Bus"
                let mode = (bus["mode_key"] as? String) ?? (bus["speed_key"] as? String) ?? "40 Gb/s"
                let speedInfo = classifySpeed(mode)
                tbDevices.append(USBDeviceRecord(
                    id: "tb:\(name):\(tbDevices.count)",
                    name: name,
                    manufacturer: (bus["vendor_name_key"] as? String) ?? "Apple Silicon",
                    speedRaw: mode,
                    speedTierLabel: speedInfo.label,
                    speedColorHex: speedInfo.colorHex,
                    busType: "Thunderbolt / USB4"
                ))
                if let subItems = bus["_items"] as? [[String: Any]] {
                    for dev in subItems {
                        let dName = (dev["_name"] as? String) ?? OmniL10n.loc("雷电设备")
                        let dVendor = (dev["vendor_name_key"] as? String) ?? OmniL10n.loc("第三方")
                        let dSpeed = (dev["current_speed_key"] as? String) ?? (dev["link_speed_key"] as? String) ?? "40 Gb/s"
                        let dInfo = classifySpeed(dSpeed)
                        tbDevices.append(USBDeviceRecord(
                            id: "tb_dev:\(dName):\(tbDevices.count)",
                            name: dName,
                            manufacturer: dVendor,
                            speedRaw: dSpeed,
                            speedTierLabel: dInfo.label,
                            speedColorHex: dInfo.colorHex,
                            busType: OmniL10n.loc("Thunderbolt 外设")
                        ))
                    }
                }
            }
        }

        if let powerData,
           let root = try? JSONSerialization.jsonObject(with: powerData) as? [String: Any],
           let sections = root["SPPowerDataType"] as? [[String: Any]] {
            for sec in sections {
                let secName = (sec["_name"] as? String) ?? ""
                if secName == "sppower_ac_charger_information" || sec["sppower_ac_charger_watts"] != nil || sec["sppower_battery_is_charging"] != nil {
                    let connected = ((sec["sppower_ac_charger_connected"] as? String) == "TRUE")
                        || ((sec["sppower_ac_charger_connected"] as? Bool) == true)
                        || (sec["sppower_ac_charger_watts"] != nil)
                    let watts = (sec["sppower_ac_charger_watts"] as? Int)
                        ?? (sec["sppower_ac_charger_watts"] as? String).flatMap(Int.init)
                    let adapterName = (sec["sppower_ac_charger_name"] as? String) ?? (sec["sppower_ac_charger_manufacturer"] as? String)
                    if connected || watts != nil {
                        adapter = PowerAdapterInfo(isConnected: true, watts: watts, adapterName: adapterName)
                    }
                }
            }
        }

        return HardwareConnectivitySnapshot(usbDevices: usbDevices, thunderboltDevices: tbDevices, powerAdapter: adapter)
    }

    public static func scanLiveHardware() -> HardwareConnectivitySnapshot {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        proc.arguments = ["SPUSBDataType", "SPThunderboltDataType", "SPPowerDataType", "-json"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return parseSystemProfilerJSON(usbData: data, thunderboltData: data, powerData: data)
        } catch {
            return HardwareConnectivitySnapshot(usbDevices: [], thunderboltDevices: [], powerAdapter: PowerAdapterInfo(isConnected: false))
        }
    }

    private static func collectUSBItems(_ items: [[String: Any]], busName: String, into out: inout [USBDeviceRecord]) {
        for item in items {
            let name = (item["_name"] as? String) ?? OmniL10n.loc("USB 设备")
            let vendor = (item["manufacturer"] as? String) ?? "—"
            let speed = (item["device_speed"] as? String) ?? ""
            let current = (item["bus_power_used"] as? String) ?? (item["Extra_Current_Required"] as? String)
            let vid = item["vendor_id"] as? String
            let pid = item["product_id"] as? String
            let tier = classifySpeed(speed)

            if !name.lowercased().contains("root_hub") && !speed.isEmpty {
                out.append(USBDeviceRecord(
                    id: "usb:\(name):\(vid ?? ""):\(out.count)",
                    name: name,
                    manufacturer: vendor,
                    speedRaw: speed,
                    speedTierLabel: tier.label,
                    speedColorHex: tier.colorHex,
                    busType: busName,
                    currentMa: current,
                    vendorID: vid,
                    productID: pid
                ))
            }

            if let nested = item["_items"] as? [[String: Any]] {
                collectUSBItems(nested, busName: name, into: &out)
            }
        }
    }
}
