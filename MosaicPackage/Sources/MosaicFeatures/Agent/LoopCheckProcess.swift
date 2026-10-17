import Darwin
import Foundation

/// One explicitly approved command. The worker owns a fresh process group;
/// cancellation never signals the Agent, a terminal, or another check.
final class LoopCheckProcess: @unchecked Sendable {
  struct Result: Sendable {
    var exitCode: Int?
    var output: String
    var interruption: String?
    var truncated: Bool
  }
  private let lock = NSLock()
  private var cancelled = false
  private var used = false

  func cancel() { lock.withLock { cancelled = true } }
  private var isCancelled: Bool { lock.withLock { cancelled } }

  func run(command: String, directory: String, environment: [String: String],
    timeout: TimeInterval = 600, outputLimit: Int = 128 * 1024) async throws -> Result {
    guard lock.withLock({ if used { return false }; used = true; return true }) else {
      throw ACPFailure(message: "The check process cannot be started twice.")
    }
    return try await withTaskCancellationHandler {
      try await Task.detached(priority: .utility) {
        try self.execute(command: command, directory: directory, environment: environment,
          timeout: timeout, outputLimit: outputLimit)
      }.value
    } onCancel: { self.cancel() }
  }

  private func execute(command: String, directory: String, environment: [String: String],
    timeout: TimeInterval, outputLimit: Int) throws -> Result {
    guard !isCancelled else { return .init(output: "", interruption: "The check was withdrawn.", truncated: false) }
    var descriptors: [Int32] = [0, 0]
    guard pipe(&descriptors) == 0 else { throw ACPFailure(message: "Could not create the check output pipe.") }
    let readFD = descriptors[0], writeFD = descriptors[1]
    defer { close(readFD) }
    _ = fcntl(readFD, F_SETFL, O_NONBLOCK)
    var actions: posix_spawn_file_actions_t?
    var attributes: posix_spawnattr_t?
    posix_spawn_file_actions_init(&actions)
    posix_spawnattr_init(&attributes)
    defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attributes) }
    var setup = posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
    setup |= posix_spawn_file_actions_adddup2(&actions, writeFD, STDOUT_FILENO)
    setup |= posix_spawn_file_actions_adddup2(&actions, writeFD, STDERR_FILENO)
    if #available(macOS 26, *) {
      setup |= posix_spawn_file_actions_addchdir(&actions, directory)
    } else {
      setup |= posix_spawn_file_actions_addchdir_np(&actions, directory)
    }
    setup |= posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT))
    setup |= posix_spawnattr_setpgroup(&attributes, 0)
    guard setup == 0 else { close(writeFD); throw ACPFailure(message: "Could not set up an isolated check process.") }
    // No login shell: startup scripts must not change the approved command.
    let argv = ["/bin/zsh", "-f", "-c", command].map { strdup($0) } + [nil]
    let envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
    defer { argv.forEach { free($0) }; envp.forEach { free($0) } }
    var pid: pid_t = 0
    let launched = argv.withUnsafeBufferPointer { args in
      envp.withUnsafeBufferPointer { env in
        posix_spawn(&pid, "/bin/zsh", &actions, &attributes, args.baseAddress!, env.baseAddress!)
      }
    }
    close(writeFD)
    guard launched == 0 else { throw ACPFailure(message: "The check could not start: \(String(cString: strerror(launched)))") }

    let deadline = ProcessInfo.processInfo.systemUptime + max(0.01, timeout)
    var bytes = Data(), clipped = false, eof = false
    var interruption: String?, exitCode: Int?
    var stoppedAt: TimeInterval?
    var observedExit = false
    func drain() {
      var chunk = [UInt8](repeating: 0, count: 8192)
      // Bound each drain so an output flood cannot starve cancellation.
      for _ in 0..<32 {
        let count = read(readFD, &chunk, chunk.count)
        if count == 0 { eof = true; return }
        if count < 0 { if errno == EINTR { continue }; return }
        let available = max(0, outputLimit - bytes.count)
        bytes.append(contentsOf: chunk.prefix(min(count, available)))
        if count > available { clipped = true }
      }
    }
    while !observedExit {
      drain()
      let now = ProcessInfo.processInfo.systemUptime
      if stoppedAt == nil, isCancelled || now >= deadline {
        interruption = isCancelled ? "The check was cancelled." : "The check timed out."
        stoppedAt = now
        _ = kill(-pid, SIGTERM)
      }
      if let stoppedAt, now - stoppedAt >= 0.25 { _ = kill(-pid, SIGKILL) }
      // Keep the leader unreaped until descendants have been inspected and
      // signalled. Its reserved PID prevents a group-ID reuse race.
      var info = siginfo_t()
      let waited = waitid(P_PID, id_t(pid), &info, WEXITED | WNOHANG | WNOWAIT)
      if waited == 0, info.si_pid == pid {
        observedExit = true
        if info.si_code == CLD_EXITED { exitCode = Int(info.si_status) }
        else { interruption = interruption ?? "The check was killed by signal \(info.si_status)." }
        var members = [pid_t](repeating: 0, count: 4096)
        let size = members.count * MemoryLayout<pid_t>.stride
        // proc_listpids returns bytes; convenience proc_list*pids wrappers
        // have different count units and must not be mixed here.
        let count = Int(proc_listpids(UInt32(PROC_PGRP_ONLY), UInt32(pid), &members, Int32(size)))
        if count <= 0 || count >= size || members.prefix(count / MemoryLayout<pid_t>.stride).contains(where: { $0 > 0 && $0 != pid }) {
          interruption = interruption ?? "The check still has background processes, or its process group could not be confirmed empty. Result unknown."
        }
        _ = kill(-pid, SIGKILL)
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
      } else if waited < 0, errno != EINTR {
        _ = kill(-pid, SIGKILL)
        interruption = "Could not read the check exit status."
        observedExit = true
      } else {
        var pollDescriptor = pollfd(fd: readFD, events: Int16(POLLIN), revents: 0)
        if eof { usleep(20_000) } else { _ = poll(&pollDescriptor, 1, 20) }
      }
    }
    // Drain the finite remainder after every member of the owned group has
    // been killed. Do not wait forever for a daemon that escaped the group.
    let drainDeadline = ProcessInfo.processInfo.systemUptime + 0.5
    while !eof, ProcessInfo.processInfo.systemUptime < drainDeadline {
      drain()
      if !eof { usleep(5_000) }
    }
    if !eof { interruption = interruption ?? "The check output is still held by another process. Result unknown." }
    if isCancelled { interruption = interruption ?? "The check was cancelled." }
    var output = String(decoding: bytes, as: UTF8.self)
    if clipped { output += "\n[Mosaic: output truncated]" }
    return .init(exitCode: interruption == nil ? exitCode : nil, output: output,
      interruption: interruption, truncated: clipped)
  }
}
