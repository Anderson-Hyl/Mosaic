import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import Testing
@testable import MosaicFeatures

@Suite(.serialized, .dependencies {
  $0.uuid = .incrementing
  $0.date.now = Date(timeIntervalSince1970: 0)
  $0.continuousClock = ContinuousClock()
  try $0.bootstrapDatabase()
})
@MainActor
struct ManagedAgentFlowTests {
  private func wait(line: Int = #line, _ predicate: () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(8)
    while !predicate(), Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
    #expect(predicate(), "Condition from line \(line)")
  }

  @Test(arguments: ["complete", "cancel", "change", "reject", "disconnect", "mutate_during"])
  func ordinaryInputUsesRealLoopServiceAndCancellationRevokesIt(checkOutcome: String) async throws {
    let h = try await LoopFlowTests().harness(ready: false)
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("mosaic-managed-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let git = Process()
    git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    git.arguments = ["init", "-q", root.path]
    try git.run(); git.waitUntilExit()
    #expect(git.terminationStatus == 0)
    let script = root.appendingPathComponent("peer.py")
    let socketPath = "/tmp/mosaic-test-\(UUID()).sock"
    try #"""
    import sys,json,os,socket,uuid,re
    bridge=str(uuid.uuid4()); session=str(uuid.uuid4()); pending=None
    identity={'source_tile_id':os.environ['MOSAIC_LOOP_TILE_ID'],
      'launch_id':os.environ['MOSAIC_LOOP_LAUNCH_ID'],'instance_id':os.environ['MOSAIC_LOOP_INSTANCE_ID'],
      'bridge_id':bridge,'protocol_version':3}
    def emit(v): print(json.dumps(dict(jsonrpc='2.0',**v)),flush=True)
    def call(name,args):
      with socket.socket(socket.AF_UNIX) as sock:
        sock.connect(os.environ['MOSAIC_TEST_SOCKET'])
        file=sock.makefile('rwb')
        file.write((json.dumps({'jsonrpc':'2.0','id':1,'method':'tools/call','params':{'name':name,'arguments':dict(identity,**args)}})+'\n').encode());file.flush()
        result=json.loads(file.readline())['result']
        if result.get('isError'): raise RuntimeError('host rejected tool')
        return result
    for line in sys.stdin:
      v=json.loads(line); method=v.get('method')
      if method=='initialize': emit({'id':v['id'],'result':{'protocolVersion':1,'authMethods':[]}})
      elif method=='session/new':
        call('mosaic_loop_transport',{'state':'listed'})
        emit({'id':v['id'],'result':{'sessionId':session,'modes':{'currentModeId':'plan','availableModes':[{'id':'plan','name':'Plan'},{'id':'default','name':'Default'}]}}})
      elif method=='session/set_mode': emit({'id':v['id'],'result':{}})
      elif method=='session/prompt':
        pending=v
        text=v['params']['prompt'][0]['text']
        if 'Implement ONLY the first step' in text:
          task=re.search(r'task_id=([A-Fa-f0-9-]+)',text).group(1)
          run=re.search(r'run_id=([A-Fa-f0-9-]+)',text).group(1)
          open('feature.txt','w').write('implemented hint')
          call('mosaic_loop_change',{'task_id':task,'run_id':run,'summary':'Implemented hint'})
          command="printf once >> .git/check-count; printf verified"
          if os.environ['MOSAIC_CHECK_OUTCOME'] in ('cancel','disconnect'): command="touch .git/check-started; /bin/sleep 30"
          if os.environ['MOSAIC_CHECK_OUTCOME']=='mutate_during': command="printf changed >> feature.txt; printf verified"
          args={'task_id':task,'run_id':run,'check_id':str(uuid.uuid4()),'command':command,'purpose':'The deterministic fixture check'}
          try:
            call('mosaic_loop_run_check',args)
            if os.environ['MOSAIC_CHECK_OUTCOME']=='complete': call('mosaic_loop_run_check',args)
          except RuntimeError: pass
          emit({'id':pending['id'],'result':{'stopReason':'end_turn'}});pending=None
          continue
        if 'HOLD_REQUEST' not in text:
          emit({'id':'write-'+str(v['id']),'method':'session/request_permission','params':{'sessionId':session,
            'toolCall':{'toolCallId':'write-1','kind':'edit','title':'Write a file','rawInput':{'file_path':'should-not-exist'}},
            'options':[{'kind':'allow_once','optionId':'allow','name':'Allow'},{'kind':'reject_once','optionId':'deny','name':'Deny'}]}})
      elif pending and v.get('id')=='write-'+str(pending['id']):
        if v['result']['outcome'].get('optionId')=='allow': open('should-not-exist','w').write('bad')
        text=pending['params']['prompt'][0]['text']
        if 'ORDINARY_PERMISSION' not in text:
          task=re.search(r'task_id=([A-Fa-f0-9-]+)',text).group(1)
          run=re.search(r'run_id=([A-Fa-f0-9-]+)',text).group(1)
          try: call('mosaic_loop_run_check',{'task_id':task,'run_id':run,'check_id':str(uuid.uuid4()),'command':'touch planning-should-not-run','purpose':'Try to bypass planning'})
          except RuntimeError: pass
          call('mosaic_loop_plan',{'task_id':task,'run_id':run,'understanding':'Show an empty-room hint','acceptance':'Hint disappears with content','steps':['Implement hint','Verify behavior']})
        emit({'id':pending['id'],'result':{'stopReason':'end_turn'}});pending=None
      elif method=='session/cancel' and pending:
        emit({'id':pending['id'],'result':{'stopReason':'cancelled'}});pending=None
    """#.write(to: script, atomically: true, encoding: .utf8)
    let state = ManagedAgentSessionStore.shared
    let coordinator = ManagedAgentCoordinator(server: h.server) { _, _ in
      var environment = ProcessInfo.processInfo.environment
      environment["MOSAIC_TEST_SOCKET"] = socketPath
      environment["MOSAIC_CHECK_OUTCOME"] = checkOutcome
      return ManagedAgentLaunch(executable: "/usr/bin/python3", arguments: [script.path], environment: environment,
        planningMode: "plan", implementationMode: "default")
    }
    h.server.managedAgents = coordinator
    h.server.start(socketPath: socketPath)
    defer { h.server.stop() }
    let config = ManagedAgentConfiguration(adapterID: "claude", directory: root.path)
    h.store.send(.canvas(.nodeContentChanged(.init(rawValue: h.source), config.contentValue)))
    coordinator.prepare(h.source, config)
    #expect(h.store.state.canvas.loopTasks.isEmpty)
    try await wait { state.entries[h.source]?.phase == .ready }
    #expect(state.entries[h.source]?.loopAvailable == true)
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: true)
    try coordinator.enqueue(h.source, text: "Add guidance when a room is created")
    try await wait { state.entries[h.source]?.phase == .ready }
    #expect(h.task.phase == .planReady)
    #expect(h.task.revisions.first?.goal == "Add guidance when a room is created")
    #expect(h.store.state.canvas.nodes.filter { $0.kind.isLoop }.map(\.kind) == [.loopDoc])
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("should-not-exist").path))
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("planning-should-not-run").path))
    try await h.server.advanceLoop(h.task.id, decision: LoopDecisionContext(h.task))
    try await wait { state.entries[h.source]?.permission?.title == "Run this step's check?" }
    let checkPermission = try #require(state.entries[h.source]?.permission?.id)
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(".git/check-count").path))
    if checkOutcome == "change" { try "changed after approval display".write(to: root.appendingPathComponent("feature.txt"), atomically: true, encoding: .utf8) }
    state.answerPermission?(h.source, checkPermission, checkOutcome != "reject")
    if checkOutcome == "cancel" || checkOutcome == "disconnect" {
      try await wait { FileManager.default.fileExists(atPath: root.appendingPathComponent(".git/check-started").path) }
      if checkOutcome == "cancel" { try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: false) }
      else { h.server.loopConnections.remove(tileID: h.source); h.server.checkLoopConnections() }
    }
    try await wait { state.entries[h.source]?.phase == .ready }
    switch checkOutcome {
    case "complete":
      #expect(h.task.phase == .awaitingReview)
      #expect(h.task.attempts.last?.checks.count == 1)
      #expect(h.task.attempts.last?.checks.last?.exitCode == 0)
      #expect(h.task.attempts.last?.checks.last?.verdict == "Passed")
      #expect(try String(contentsOf: root.appendingPathComponent(".git/check-count"), encoding: .utf8) == "once")
    case "cancel":
      #expect(h.task.phase == .paused)
      #expect(h.task.attempts.last?.checks.last?.exitCode == nil)
      #expect(h.task.attempts.last?.checks.last?.verdict == "Result unknown")
      #expect(h.task.recordedWhileClosed)
      try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: true)
    case "disconnect":
      #expect(h.task.phase == .executionUnknown)
      #expect(h.task.attempts.last?.checks.last?.exitCode == nil)
      #expect(h.task.attempts.last?.checks.last?.verdict == "Result unknown")
      #expect(state.entries[h.source]?.loopAvailable == false)
      return
    case "mutate_during":
      #expect(h.task.attempts.last?.checks.last?.exitCode == nil)
      #expect(h.task.attempts.last?.checks.last?.verdict == "Result unknown")
      #expect(h.task.attempts.last?.checks.last?.snapshot == nil)
    default:
      #expect(h.task.attempts.last?.checks.isEmpty == true)
      #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(".git/check-count").path))
    }
    try coordinator.enqueue(h.source, text: "HOLD_REQUEST extra requirement")
    try await wait { h.task.phase == .planning }
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: false)
    #expect(!h.store.state.canvas.loopArmed.contains(h.source))
    try await wait { h.task.phase == .paused && state.entries[h.source]?.phase == .ready }
    #expect(h.store.state.canvas.loopTasks.count == 1)
    try coordinator.enqueue(h.source, text: "ORDINARY_PERMISSION first")
    try await wait { state.entries[h.source]?.permission != nil }
    let oldPermission = try #require(state.entries[h.source]?.permission?.id)
    coordinator.stop(h.source)
    try await wait { state.entries[h.source]?.phase == .ready }
    try coordinator.enqueue(h.source, text: "ORDINARY_PERMISSION second")
    try await wait { state.entries[h.source]?.permission != nil }
    let latestPermission = try #require(state.entries[h.source]?.permission?.id)
    #expect(oldPermission != latestPermission)
    state.answerPermission?(h.source, oldPermission, true)
    #expect(state.entries[h.source]?.permission?.id == latestPermission)
    state.answerPermission?(h.source, latestPermission, false)
    try await wait { state.entries[h.source]?.phase == .ready }
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("should-not-exist").path))
  }
}
