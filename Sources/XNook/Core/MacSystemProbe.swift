import Darwin
import Foundation
import IOKit.ps

struct MacSystemReading: Equatable, Sendable {
    var cpuPercent: Double?
    var memoryUsedBytes: UInt64?
    var memoryTotalBytes: UInt64?
    var batteryPercent: Double?
    var charging: Bool?
    var downloadBytesPerSecond: Double?
    var uploadBytesPerSecond: Double?
}

actor MacSystemProbe {
    private var previous = Counters()

    func sample(_ metrics: Set<PanelSystemMetric>) -> MacSystemReading {
        var current = Counters()
        if metrics.contains(.cpu) {
            var load = host_cpu_load_info_data_t()
            if Self.readHost(HOST_CPU_LOAD_INFO, into: &load, through: \.cpu_ticks) {
                current.cpu = load.cpu_ticks
            }
        }
        if metrics.contains(.network) { current.network = Self.networkCounters() }
        var result = current.difference(from: previous)
        previous = current // 未请求或漏读的项同时丢弃基线。

        if metrics.contains(.memory) {
            var stats = vm_statistics64_data_t()
            if Self.readHost(HOST_VM_INFO64, into: &stats, through: \.internal_page_count) {
                let total = ProcessInfo.processInfo.physicalMemory
                result.memoryUsedBytes = Self.usedMemory(stats, pageSize: Self.pageSize(), total: total)
                if result.memoryUsedBytes != nil { result.memoryTotalBytes = total }
            }
        }
        if metrics.contains(.battery), let battery = Self.internalBattery() {
            result.batteryPercent = battery.percent
            result.charging = battery.charging
        }
        return result
    }

    struct Traffic {
        let index: UInt32
        let received: UInt64
        let sent: UInt64
    }

    struct Counters {
        var time: ContinuousClock.Instant = .now
        var cpu: (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)?
        var network: [String: Traffic] = [:]

        func difference(from old: Self) -> MacSystemReading {
            var result = MacSystemReading()
            let seconds = old.time.duration(to: time) / .seconds(1)
            guard seconds > 0, seconds <= 10 else { return result }
            if let cpu, let prior = old.cpu, cpu.user >= prior.user, cpu.system >= prior.system,
               cpu.idle >= prior.idle, cpu.nice >= prior.nice {
                let busy = Double(cpu.user - prior.user) + Double(cpu.system - prior.system)
                    + Double(cpu.nice - prior.nice)
                let total = busy + Double(cpu.idle - prior.idle)
                if total > 0 { result.cpuPercent = busy * 100 / total }
            }

            // 分接口做差，避免一张网卡的增长掩盖另一张的计数重置。
            guard !network.isEmpty, network.keys == old.network.keys else { return result }
            var download = 0.0, upload = 0.0
            for (name, value) in network {
                guard let prior = old.network[name], value.index == prior.index,
                      value.received >= prior.received, value.sent >= prior.sent else { return result }
                download += Double(value.received - prior.received)
                upload += Double(value.sent - prior.sent)
            }
            result.downloadBytesPerSecond = download / seconds
            result.uploadBytesPerSecond = upload / seconds
            return result
        }
    }

    // 较旧的系统可返回较短的 VM 结构，只要求包含实际读取的最后一项。
    private static func readHost<T, Field>(_ flavor: host_flavor_t, into stats: inout T,
                                           through field: KeyPath<T, Field>) -> Bool {
        guard let offset = MemoryLayout<T>.offset(of: field) else { return false }
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let capacity = MemoryLayout<T>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(capacity)
        let status = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                host_statistics64(host, flavor, $0, &count)
            }
        }
        return status == KERN_SUCCESS && Int(count) * MemoryLayout<integer_t>.size >= offset + MemoryLayout<Field>.size
    }

    private static func pageSize() -> UInt64 {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var size: vm_size_t = 0
        return host_page_size(host, &size) == KERN_SUCCESS ? UInt64(size) : 0
    }

    // 估算已用物理内存：匿名页扣除可清除页，加上锁定页和压缩器实际占页。
    static func usedMemory(_ stats: vm_statistics64_data_t, pageSize: UInt64, total: UInt64) -> UInt64? {
        guard stats.internal_page_count >= stats.purgeable_count, pageSize > 0 else { return nil }
        let pages = UInt64(stats.internal_page_count - stats.purgeable_count)
            + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        guard pages > 0, pages <= total / pageSize else { return nil }
        return pages * pageSize
    }

    // 仅计 en0、en1 等以太网和 Wi-Fi 接口，避免叠加 VPN、网桥和回环。
    static func isNetworkInterface(_ name: String) -> Bool {
        name.hasPrefix("en") && UInt32(name.dropFirst(2)) != nil
    }

    private static func networkCounters() -> [String: Traffic] {
        // 只取通用接口统计的 64 位计数，不读取地址。
        guard let interfaces = if_nameindex() else { return [:] }
        defer { if_freenameindex(interfaces) }
        var counters: [String: Traffic] = [:]
        let active = UInt32(IFF_UP | IFF_RUNNING)
        var cursor = interfaces
        while let rawName = cursor.pointee.if_name {
            let index = cursor.pointee.if_index
            cursor += 1
            let name = String(cString: rawName)
            guard isNetworkInterface(name), let id = Int32(exactly: index) else { continue }
            var mib = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, id, IFDATA_GENERAL]
            var record = ifmibdata()
            var size = MemoryLayout<ifmibdata>.size
            guard sysctl(&mib, UInt32(mib.count), &record, &size, nil, 0) == 0,
                  size == MemoryLayout<ifmibdata>.size else { return [:] }
            let currentName = withUnsafeBytes(of: &record.ifmd_name) {
                String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
            }
            guard currentName == name else { return [:] }
            let data = record.ifmd_data
            guard record.ifmd_flags & active == active, data.ifi_type == IFT_ETHER else { continue }
            counters[name] = Traffic(index: index, received: data.ifi_ibytes, sent: data.ifi_obytes)
        }
        return counters
    }

    private static func internalBattery() -> (percent: Double, charging: Bool?)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any]
            else { continue }
            if let value = battery(details) { return value }
        }
        return nil
    }

    static func battery(_ source: [String: Any]) -> (percent: Double, charging: Bool?)? {
        guard source[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              source[kIOPSIsPresentKey] as? Bool == true, source[kIOPSInternalFailureKey] as? Bool != true,
              let maximum = source[kIOPSMaxCapacityKey] as? Int, maximum > 0,
              let current = source[kIOPSCurrentCapacityKey] as? Int, (0...maximum).contains(current) else { return nil }
        return (Double(current) * 100 / Double(maximum), source[kIOPSIsChargingKey] as? Bool)
    }
}
