import Darwin
import Foundation
import MosaicCore

enum ProcessTable {
  struct Image {
    var ppid: [pid_t: pid_t] = [:]
    var pgid: [pid_t: pid_t] = [:]
    /// `p_comm`: the executable name, cut to 16 bytes by the kernel.
    var name: [pid_t: String] = [:]
  }

  static func load() -> Image {
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
    var length = 0
    guard sysctl(&mib, 4, nil, &length, nil, 0) == 0, length > 0 else { return Image() }
    let count = length / MemoryLayout<kinfo_proc>.stride
    let buffer = UnsafeMutablePointer<kinfo_proc>.allocate(capacity: count)
    defer { buffer.deallocate() }
    var filled = length
    guard sysctl(&mib, 4, buffer, &filled, nil, 0) == 0 else { return Image() }
    let actual = filled / MemoryLayout<kinfo_proc>.stride
    var image = Image()
    image.ppid.reserveCapacity(actual)
    image.pgid.reserveCapacity(actual)
    for index in 0..<actual {
      let info = buffer[index]
      let pid = info.kp_proc.p_pid
      guard pid > 0 else { continue }
      image.ppid[pid] = info.kp_eproc.e_ppid
      image.pgid[pid] = info.kp_eproc.e_pgid
      image.name[pid] = withUnsafeBytes(of: info.kp_proc.p_comm) { raw in
        String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
      }
    }
    return image
  }

  static func executableName(of pid: pid_t) -> String {
    var path = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
    let count = proc_pidpath(pid, &path, UInt32(path.count))
    guard count > 0 else { return "" }
    let bytes = path.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
    return URL(fileURLWithPath: String(decoding: bytes, as: UTF8.self)).lastPathComponent
  }

  /// The process's current directory, or nil.
  static func workingDirectory(of pid: pid_t) -> String? {
    var info = proc_vnodepathinfo()
    let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
    let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { raw in
      String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
    }
    return path.hasPrefix("/") ? path : nil
  }

  /// Paths of regular files the process holds open. Empty when it cannot be read.
  static func openFiles(of pid: pid_t) -> [String] {
    let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
    guard bytes > 0 else { return [] }
    let capacity = Int(bytes) / MemoryLayout<proc_fdinfo>.stride
    var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)
    let filled = fds.withUnsafeMutableBytes { raw in
      proc_pidinfo(pid, PROC_PIDLISTFDS, 0, raw.baseAddress, Int32(raw.count))
    }
    guard filled > 0 else { return [] }
    let count = Int(filled) / MemoryLayout<proc_fdinfo>.stride
    var paths: [String] = []
    for fd in fds.prefix(count) where fd.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
      var info = vnode_fdinfowithpath()
      let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
      guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, size) == size else { continue }
      let path = withUnsafeBytes(of: info.pvip.vip_path) { raw in
        String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
      }
      if path.hasPrefix("/") { paths.append(path) }
    }
    return paths
  }

  static func arguments(of pid: pid_t) -> [String] {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
    var length = 0
    guard sysctl(&mib, 3, nil, &length, nil, 0) == 0, length > 4 else { return [] }
    var buffer = [CChar](repeating: 0, count: length)
    var filled = length
    guard sysctl(&mib, 3, &buffer, &filled, nil, 0) == 0 else { return [] }
    return parseArguments(buffer, size: filled).arguments
  }

  /// One variable of the process's environment, as it was at exec. Readable
  /// for the user's own processes only — which is all a tile starts.
  static func environmentValue(_ key: String, of pid: pid_t) -> String? {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
    var length = 0
    guard sysctl(&mib, 3, nil, &length, nil, 0) == 0, length > 4 else { return nil }
    var buffer = [CChar](repeating: 0, count: length)
    var filled = length
    guard sysctl(&mib, 3, &buffer, &filled, nil, 0) == 0 else { return nil }
    let prefix = key + "="
    return parseArguments(buffer, size: filled).environment
      .first { $0.hasPrefix(prefix) }
      .map { String($0.dropFirst(prefix.count)) }
  }

  /// `KERN_PROCARGS2` is argc, the exec path, padding, argv, then the
  /// environment, each NUL-terminated, the environment ending at an empty one.
  static func parseArguments(_ buffer: [CChar], size: Int) -> (arguments: [String], environment: [String]) {
    let arguments = parseArgumentList(buffer, size: size)
    return (arguments.list, parseEnvironment(buffer, from: arguments.end, size: size))
  }

  private static func parseEnvironment(_ buffer: [CChar], from start: Int, size: Int) -> [String] {
    var environment: [String] = []
    var index = start
    while index < size {
      let begin = index
      while index < size, buffer[index] != 0 { index += 1 }
      guard index > begin else { break }
      let bytes = buffer[begin..<index].map { UInt8(bitPattern: $0) }
      if let entry = String(bytes: bytes, encoding: .utf8) { environment.append(entry) }
      index += 1
    }
    return environment
  }

  private static func parseArgumentList(_ buffer: [CChar], size: Int) -> (list: [String], end: Int) {
    guard size >= 4 else { return ([], size) }
    let argc = buffer.withUnsafeBytes { pointer -> Int32 in
      pointer.load(as: Int32.self)
    }
    guard argc > 0, argc < 256 else { return ([], size) }
    var index = 4
    while index < size, buffer[index] != 0 { index += 1 }
    index += 1
    while index < size, buffer[index] == 0 { index += 1 }
    var arguments: [String] = []
    arguments.reserveCapacity(Int(argc))
    for _ in 0..<argc {
      guard index < size else { break }
      let start = index
      while index < size, buffer[index] != 0 { index += 1 }
      if index > start {
        let bytes = buffer[start..<index].map { UInt8(bitPattern: $0) }
        if let argument = String(bytes: bytes, encoding: .utf8) {
          arguments.append(argument)
        }
      }
      index += 1
    }
    return (arguments, index)
  }
}

extension ProcessTable.Image {
  func relatedPids(shellPid: pid_t, foregroundGroup: pid_t) -> Set<pid_t> {
    var result: Set<pid_t> = []
    if shellPid > 0 { result.insert(shellPid) }
    var added = true
    while added {
      added = false
      for (pid, parent) in ppid where !result.contains(pid) && result.contains(parent) {
        result.insert(pid)
        added = true
      }
    }
    if foregroundGroup > 1 {
      for (pid, group) in pgid where group == foregroundGroup {
        result.insert(pid)
      }
    }
    return result
  }

  func snapshots(in pids: Set<pid_t>) -> [AgentHostDiscovery.ProcessSnapshot] {
    pids.sorted().map { pid in
      AgentHostDiscovery.ProcessSnapshot(
        pid: pid,
        executableName: ProcessTable.executableName(of: pid),
        arguments: ProcessTable.arguments(of: pid)
      )
    }
  }
}
