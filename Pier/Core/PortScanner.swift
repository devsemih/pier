import Darwin
import Foundation

/// One process that is listening on at least one TCP port, as read straight from the kernel.
nonisolated struct ProcessSnapshot: Sendable {
    let pid: pid_t
    var ports: [UInt16]
    /// True when at least one port is bound to a non-loopback address (reachable from your network).
    var exposed: Bool
    let name: String
    let executable: String
    let arguments: [String]
    let workingDirectory: String?
    let startedAt: Date
    let residentBytes: UInt64
    /// Total CPU time the process has used, in nanoseconds.
    let cpuNanoseconds: UInt64
}

/// Reads listening TCP sockets with libproc, without shelling out to `lsof`.
/// Only processes owned by the current user are visible, the same as `lsof` without sudo.
nonisolated enum PortScanner {
    static func scan() -> [ProcessSnapshot] {
        listeners().compactMap { pid, listener in
            describe(pid: pid, ports: listener.ports.sorted(), exposed: listener.exposed)
        }
    }

    // MARK: Sockets

    private struct Listener {
        var ports: Set<UInt16> = []
        var exposed = false
    }

    private static func listeners() -> [pid_t: Listener] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [:] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard count > 0 else { return [:] }

        let me = getpid()
        var result: [pid_t: Listener] = [:]
        for pid in pids.prefix(Int(count)) where pid > 0 && pid != me {
            if let listener = listener(for: pid) { result[pid] = listener }
        }
        return result
    }

    private static func listener(for pid: pid_t) -> Listener? {
        let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytes > 0 else { return nil }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / stride + 8)
        let filled = fds.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count)) }
        guard filled > 0 else { return nil }

        var listener = Listener()
        for fd in fds.prefix(Int(filled) / stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size else { continue }
            guard Int(info.psi.soi_kind) == Int(SOCKINFO_TCP) else { continue }
            let tcp = info.psi.soi_proto.pri_tcp
            guard Int(tcp.tcpsi_state) == Int(TSI_S_LISTEN) else { continue }

            let port = UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport))
            guard port > 0 else { continue }
            listener.ports.insert(port)
            if !isLoopback(tcp.tcpsi_ini) { listener.exposed = true }
        }
        return listener.ports.isEmpty ? nil : listener
    }

    private static func isLoopback(_ ini: in_sockinfo) -> Bool {
        if Int32(ini.insi_vflag) & Int32(INI_IPV4) != 0 {
            let address = UInt32(bigEndian: ini.insi_laddr.ina_46.i46a_addr4.s_addr)
            return address >> 24 == 127
        }
        return withUnsafeBytes(of: ini.insi_laddr.ina_6) { raw in
            let bytes = Array(raw.prefix(16))
            // ::1, or an IPv4-mapped 127.x address
            if bytes.dropLast().allSatisfy({ $0 == 0 }) && bytes.last == 1 { return true }
            return bytes.prefix(10).allSatisfy { $0 == 0 } && bytes[10] == 0xff && bytes[11] == 0xff && bytes[12] == 127
        }
    }

    // MARK: Process details

    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    private static func describe(pid: pid_t, ports: [UInt16], exposed: Bool) -> ProcessSnapshot? {
        var bsd = proc_bsdinfo()
        let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, bsdSize) == bsdSize else { return nil }

        var task = proc_taskinfo()
        let taskSize = Int32(MemoryLayout<proc_taskinfo>.size)
        let hasTask = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, taskSize) == taskSize

        var vnode = proc_vnodepathinfo()
        let vnodeSize = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        var cwd: String?
        if proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &vnode, vnodeSize) == vnodeSize {
            let path = string(from: vnode.pvi_cdir.vip_path)
            cwd = path.isEmpty ? nil : path
        }

        var pathBuffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let pathLength = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        let executable = pathLength > 0 ? String(cString: pathBuffer) : ""

        var name = string(from: bsd.pbi_name)
        if name.isEmpty { name = string(from: bsd.pbi_comm) }

        let ticks = hasTask ? task.pti_total_user + task.pti_total_system : 0
        let nanos = ticks &* UInt64(timebase.numer) / UInt64(max(timebase.denom, 1))

        return ProcessSnapshot(
            pid: pid,
            ports: ports,
            exposed: exposed,
            name: name,
            executable: executable,
            arguments: arguments(of: pid),
            workingDirectory: cwd,
            startedAt: Date(timeIntervalSince1970: TimeInterval(bsd.pbi_start_tvsec) + TimeInterval(bsd.pbi_start_tvusec) / 1_000_000),
            residentBytes: hasTask ? task.pti_resident_size : 0,
            cpuNanoseconds: nanos
        )
    }

    /// The process's argv, read with KERN_PROCARGS2. Reflects `process.title` changes (e.g. "next-server (v15)").
    private static func arguments(of pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > 4 else { return [] }

        let argc = buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        var index = 4
        // Skip the executable path and the padding after it
        while index < size, buffer[index] != 0 { index += 1 }
        while index < size, buffer[index] == 0 { index += 1 }

        var args: [String] = []
        var start = index
        while index < size, args.count < Int(argc) {
            if buffer[index] == 0 {
                args.append(String(decoding: buffer[start..<index], as: UTF8.self))
                start = index + 1
            }
            index += 1
        }
        return args
    }

    private static func string<T>(from tuple: T) -> String {
        withUnsafeBytes(of: tuple) { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            let end = bytes.firstIndex(of: 0) ?? bytes.count
            return String(decoding: bytes[..<end], as: UTF8.self)
        }
    }
}
