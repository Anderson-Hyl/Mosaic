import Darwin
import Foundation
import MosaicCore

enum ProcessTable {
  struct Image {
    var ppid: [pid_t: pid_t] = [:]
    var pgid: [pid_t: pid_t] = [:]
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

  static func arguments(of pid: pid_t) -> [String] {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
    var length = 0
    guard sysctl(&mib, 3, nil, &length, nil, 0) == 0, length > 4 else { return [] }
    var buffer = [CChar](repeating: 0, count: length)
    var filled = length
    guard sysctl(&mib, 3, &buffer, &filled, nil, 0) == 0 else { return [] }
    return parseArguments(buffer, size: filled)
  }

  private static func parseArguments(_ buffer: [CChar], size: Int) -> [String] {
    guard size >= 4 else { return [] }
    let argc = buffer.withUnsafeBytes { pointer -> Int32 in
      pointer.load(as: Int32.self)
    }
    guard argc > 0, argc < 256 else { return [] }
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
    return arguments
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
