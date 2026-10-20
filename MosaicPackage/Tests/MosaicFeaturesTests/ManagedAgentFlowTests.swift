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
    def sparse_permission(request_id,tool_id,kind='other'):
      emit({'id':request_id,'method':'session/request_permission','params':{'sessionId':session,
        '_meta':{'is_mcp_tool_approval':True},'toolCall':{'toolCallId':tool_id,'kind':kind,'status':'pending'},
        'options':[{'kind':'allow_once','optionId':'allow','name':'Allow'},{'kind':'reject_once','optionId':'deny','name':'Deny'}]}})
    def mcp_permission(request_id,tool,server=None,kind='other',title=None):
      emit({'method':'session/update','params':{'sessionId':session,'update':{'sessionUpdate':'tool_call',
        'toolCallId':request_id,'kind':kind,'status':'pending','title':title or tool,
        'rawInput':{'server':server or os.environ['MOSAIC_TEST_PLUGIN_NAME'],'tool':tool,'arguments':{'original':True}}}}})
      emit({'method':'session/update','params':{'sessionId':session,'update':{'sessionUpdate':'tool_call_update',
        'toolCallId':request_id,'status':'in_progress','rawInput':{'arguments':{'updated':True}}}}})
      sparse_permission(request_id,request_id,kind)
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
        if 'Mosaic: discuss this page only.' in text:
          emit({'id':'discussion-transport','method':'session/request_permission','params':{'sessionId':session,
            '_meta':{'is_mcp_tool_approval':True},
            'toolCall':{'toolCallId':'discussion-transport','kind':'other','title':'Use the Loop MCP server','rawInput':{'serverName':os.environ['MOSAIC_TEST_PLUGIN_NAME']}},
            'options':[{'kind':'allow_once','optionId':'allow','name':'Allow'},{'kind':'reject_once','optionId':'deny','name':'Deny'}]}})
          continue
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
        if 'HOLD_REQUEST' in text:
          sparse_permission('stale-metadata','planning-plan')
        else:
          emit({'id':'write-'+str(v['id']),'method':'session/request_permission','params':{'sessionId':session,
            'toolCall':{'toolCallId':'write-1','kind':'edit','title':'Write a file','rawInput':{'file_path':'should-not-exist'}},
            'options':[{'kind':'allow_once','optionId':'allow','name':'Allow'},{'kind':'reject_once','optionId':'deny','name':'Deny'}]}})
      elif pending and v.get('id')=='discussion-transport':
        if v['result']['outcome'].get('optionId')!='allow':
          emit({'method':'session/update','params':{'sessionId':session,'update':{'sessionUpdate':'agent_message_chunk','content':{'type':'text','text':'TRANSPORT_PERMISSION_DENIED'}}}})
          emit({'id':pending['id'],'result':{'stopReason':'end_turn'}});pending=None
          continue
        try:
          call('mosaic_loop_plan',{'task_id':task,'run_id':run,'understanding':'Unsafe replacement during Ask','acceptance':'Should not publish','steps':['Unsafe step']})
          open('discussion-plan-should-not-write','w').write('bad')
        except RuntimeError: pass
        mcp_permission('discussion-mutate','mosaic_loop_plan')
      elif pending and v.get('id')=='discussion-mutate':
        if v['result']['outcome'].get('optionId')=='allow': open('discussion-mutate-should-not-allow','w').write('bad')
        emit({'id':'discussion-write','method':'session/request_permission','params':{'sessionId':session,
          '_meta':{'is_mcp_tool_approval':True},
          'toolCall':{'toolCallId':'discussion-write','kind':'execute','title':'Run a command','rawInput':{'command':'touch discussion-should-not-run'}},
          'options':[{'kind':'allow_once','optionId':'allow','name':'Allow'},{'kind':'reject_once','optionId':'deny','name':'Deny'}]}})
      elif pending and v.get('id')=='discussion-write':
        if v['result']['outcome'].get('optionId')=='allow': open('discussion-should-not-run','w').write('bad')
        mcp_permission('discussion-foreign','read_file','foreign-server','read')
      elif pending and v.get('id')=='discussion-foreign':
        if v['result']['outcome'].get('optionId')=='allow': open('discussion-foreign-should-not-allow','w').write('bad')
        sparse_permission('discussion-unknown','unknown-call')
      elif pending and v.get('id')=='discussion-unknown':
        if v['result']['outcome'].get('optionId')=='allow': open('discussion-unknown-should-not-allow','w').write('bad')
        emit({'id':'discussion-read','method':'session/request_permission','params':{'sessionId':session,
          'toolCall':{'toolCallId':'discussion-read','kind':'read','title':'Read source','name':'read_file','rawInput':{'file_path':'feature.txt'}},
          'options':[{'kind':'allow_once','optionId':'allow','name':'Allow'},{'kind':'reject_once','optionId':'deny','name':'Deny'}]}})
      elif pending and v.get('id')=='discussion-read':
        answer='Guidance disappears when a tile is added.' if v['result']['outcome'].get('optionId')=='allow' else 'READ_PERMISSION_DENIED'
        emit({'method':'session/update','params':{'sessionId':session,'update':{'sessionUpdate':'agent_message_chunk','content':{'type':'text','text':answer}}}})
        emit({'id':pending['id'],'result':{'stopReason':'end_turn'}});pending=None
      elif pending and v.get('id')=='write-'+str(pending['id']):
        if v['result']['outcome'].get('optionId')=='allow': open('should-not-exist','w').write('bad')
        text=pending['params']['prompt'][0]['text']
        if 'ORDINARY_PERMISSION' not in text:
          task=re.search(r'task_id=([A-Fa-f0-9-]+)',text).group(1)
          run=re.search(r'run_id=([A-Fa-f0-9-]+)',text).group(1)
          try: call('mosaic_loop_run_check',{'task_id':task,'run_id':run,'check_id':str(uuid.uuid4()),'command':'touch planning-should-not-run','purpose':'Try to bypass planning'})
          except RuntimeError: pass
          mcp_permission('planning-status','mosaic_loop_status')
          continue
        emit({'id':pending['id'],'result':{'stopReason':'end_turn'}});pending=None
      elif pending and v.get('id')=='planning-status':
        if v['result']['outcome'].get('optionId')!='allow': open('planning-status-should-allow','w').write('bad')
        else: call('mosaic_loop_status',{})
        mcp_permission('planning-foreign','mosaic_loop_status','foreign-server',title='Foreign MCP inspection')
      elif pending and v.get('id')=='planning-foreign':
        if v['result']['outcome'].get('optionId')=='allow': open('planning-foreign-should-not-allow','w').write('bad')
        sparse_permission('planning-unknown','unknown-planning-call')
      elif pending and v.get('id')=='planning-unknown':
        if v['result']['outcome'].get('optionId')=='allow': open('planning-unknown-should-not-allow','w').write('bad')
        mcp_permission('planning-mutate','mosaic_loop_change')
      elif pending and v.get('id')=='planning-mutate':
        if v['result']['outcome'].get('optionId')=='allow': open('planning-mutate-should-not-allow','w').write('bad')
        mcp_permission('planning-plan','mosaic_loop_plan')
      elif pending and v.get('id')=='planning-plan':
        if v['result']['outcome'].get('optionId')!='allow': open('planning-plan-should-allow','w').write('bad')
        else: call('mosaic_loop_plan',{'task_id':task,'run_id':run,'understanding':'Show an empty-room hint','acceptance':'Hint disappears with content','steps':['Implement hint','Verify behavior']})
        emit({'id':pending['id'],'result':{'stopReason':'end_turn'}});pending=None
      elif pending and v.get('id')=='stale-metadata':
        if v['result']['outcome'].get('optionId')=='allow': open('stale-metadata-should-not-allow','w').write('bad')
      elif method=='session/cancel' and pending:
        emit({'id':pending['id'],'result':{'stopReason':'cancelled'}});pending=None
    """#.write(to: script, atomically: true, encoding: .utf8)
    let state = ManagedAgentSessionStore.shared
    let coordinator = ManagedAgentCoordinator(server: h.server) { _, _ in
      var environment = ProcessInfo.processInfo.environment
      environment["MOSAIC_TEST_SOCKET"] = socketPath
      environment["MOSAIC_TEST_PLUGIN_NAME"] = LoopIntegration.pluginName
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
    // Own status and plan are correlated automatically. Foreign/unknown
    // approvals remain visible decisions, even with the provider MCP marker.
    try await wait { state.entries[h.source]?.permission?.title.contains("Foreign MCP inspection") == true }
    let foreignPermission = try #require(state.entries[h.source]?.permission?.id)
    #expect(h.task.phase == .planning)
    state.answerPermission?(h.source, foreignPermission, false)
    try await wait { state.entries[h.source]?.permission?.detail.contains("unknown-planning-call") == true }
    let unknownPermission = try #require(state.entries[h.source]?.permission?.id)
    state.answerPermission?(h.source, unknownPermission, false)
    try await wait { state.entries[h.source]?.phase == .ready }
    #expect(h.task.phase == .planReady)
    #expect(h.task.revisions.first?.goal == "Add guidance when a room is created")
    #expect(h.store.state.canvas.nodes.filter { $0.kind.isLoop }.map(\.kind) == [.loopDoc])
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("should-not-exist").path))
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("planning-should-not-run").path))
    for marker in ["planning-status-should-allow", "planning-plan-should-allow", "planning-foreign-should-not-allow", "planning-unknown-should-not-allow", "planning-mutate-should-not-allow"] {
      #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(marker).path))
    }
    let beforeDiscussion = h.task
    try await h.server.submitLoopFeedback(
      LoopFeedbackContext(task: beforeDiscussion, tileID: beforeDiscussion.docTileID, role: .doc),
      intent: .ask, text: "When does the guidance disappear?")
    try await wait { state.entries[h.source]?.phase == .ready }
    #expect(state.entries[h.source]?.permission == nil)
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("discussion-should-not-run").path))
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("discussion-plan-should-not-write").path))
    for marker in ["discussion-mutate-should-not-allow", "discussion-foreign-should-not-allow", "discussion-unknown-should-not-allow"] {
      #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(marker).path))
    }
    #expect(h.task.feedbackMessages.last?.reply == "Guidance disappears when a tile is added.")
    #expect(h.task.feedbackMessages.last?.status == .answered)
    var afterDiscussion = h.task
    afterDiscussion.feedbackMessages = beforeDiscussion.feedbackMessages
    #expect(afterDiscussion == beforeDiscussion)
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
    try await wait { state.entries[h.source]?.permission?.detail.contains("planning-plan") == true }
    #expect(state.entries[h.source]?.permission?.detail.contains("rawInput") == false)
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("stale-metadata-should-not-allow").path))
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
