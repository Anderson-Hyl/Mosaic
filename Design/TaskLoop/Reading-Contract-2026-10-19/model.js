/* Pure offline design state. No agent, repository, command, network or timer. */
(() => {
  'use strict';

  const state = {
    goal: { version: 1, upper: 24 },
    step1: {
      version: 1, basedGoal: 1, upper: 24, stale: false,
      codeVersion: 2, codeUpper: 24, codeBasedPlan: 1, codeStale: false,
      checks: 'passed', accepted: false
    },
    step2: {
      version: 1, basedGoal: 1, basedStep1: 1, basedCode: 2,
      basedChecks: 'passed', upper: 24, stale: false
    },
    events: []
  };

  const ok = () => ({ ok: true });
  const fail = reason => ({ ok: false, reason });
  const event = (module, role, text, version) => {
    state.events.push({ module, role, text, version });
  };
  const plan1Fresh = () => !state.step1.stale
    && state.step1.basedGoal === state.goal.version
    && state.step1.upper === state.goal.upper;
  const codeFresh = () => plan1Fresh() && !state.step1.codeStale
    && state.step1.codeBasedPlan === state.step1.version
    && state.step1.codeUpper === state.step1.upper;

  function snapshot() {
    return JSON.parse(JSON.stringify(state));
  }

  // One explicit design example: 24 → 12. Repeated clicks are idempotent.
  function updateGoal() {
    if (state.goal.upper === 12) return ok();
    state.goal = { version: state.goal.version + 1, upper: 12 };
    state.step1.stale = true;
    state.step1.codeStale = true;
    state.step1.checks = 'stale';
    state.step1.accepted = false;
    state.step2.stale = true;
    event('goal', 'user', '将允许区间改为 0 ≤ hours < 12，其他要求保留。', state.goal.version);
    event('goal', 'assistant', '目标 v2 已更新。步骤 1、步骤 2 仍保留原版产物，等待各自显式刷新。', state.goal.version);
    return ok();
  }

  // Threads are keyed by a stable module string, never by an artifact version.
  // Unknown module keys are valid independent fixture threads, starting at v1.
  function recordMessage(module, text, context) {
    if (typeof module !== 'string' || !module.trim()) return fail('需要稳定的模块标识。');
    if (typeof text !== 'string' || !text.trim()) return fail('请先输入消息。');
    const version = module === 'goal' ? state.goal.version
      : module === 'step1' ? state.step1.version
      : module === 'step2' ? state.step2.version : 1;
    const message = { module, role: 'user', text, currentVersion: version };
    if (context !== undefined) {
      try {
        message.context = JSON.parse(JSON.stringify(context));
      } catch {
        return fail('消息引用需要可保存的离线数据。');
      }
    }
    // currentVersion is send-time state, not a claim about what the person
    // was reading. Their version binding and quote stay intact in context.
    state.events.push(message);
    return ok();
  }

  function refreshPlan(step) {
    if (step !== 1 && step !== 2) return fail('只能刷新步骤 1 或步骤 2。');
    if (step === 2 && !plan1Fresh()) {
      return fail('先刷新步骤 1 的计划，再从最新目标和步骤 1 生成步骤 2。');
    }
    if (step === 1) {
      const plan = state.step1;
      plan.version += 1;
      plan.basedGoal = state.goal.version;
      plan.upper = state.goal.upper;
      plan.stale = false;
      // The old implementation remains intact until refreshCode is explicit.
      plan.codeStale = true;
      plan.checks = 'stale';
      plan.accepted = false;
      state.step2.stale = true;
      event('step1', 'assistant', `计划 v${plan.version} 已依据目标 v${plan.basedGoal} 刷新：上界为 ${plan.upper}。旧代码 v${plan.codeVersion} 保留，尚未重新生成。`, plan.version);
    } else {
      const plan = state.step2;
      plan.version += 1;
      plan.basedGoal = state.goal.version;
      plan.basedStep1 = state.step1.version;
      plan.basedCode = state.step1.codeVersion;
      plan.basedChecks = state.step1.checks;
      plan.upper = state.goal.upper;
      plan.stale = false;
      event('step2', 'assistant', `计划 v${plan.version} 已依据目标 v${plan.basedGoal} 与步骤 1 计划 v${plan.basedStep1} 刷新：文案函数采用上界 ${plan.upper}。`, plan.version);
    }
    return ok();
  }

  function refreshCode() {
    if (!plan1Fresh()) return fail('先刷新步骤 1 的计划；不能基于过期计划生成代码。');
    const step = state.step1;
    step.codeVersion += 1;
    step.codeUpper = step.upper;
    step.codeBasedPlan = step.version;
    step.codeStale = false;
    step.checks = 'unrun';
    step.accepted = false;
    state.step2.stale = true;
    event('step1', 'assistant', `代码 v${step.codeVersion} 已依据计划 v${step.codeBasedPlan} 生成：0 ≤ hours < ${step.codeUpper}。本版尚未验证，旧检查通过不继承。`, step.codeVersion);
    return ok();
  }

  function runChecks() {
    if (!codeFresh()) return fail('当前代码需要刷新；不能用过期代码运行本版检查。');
    state.step1.checks = 'passed';
    state.step2.stale = true;
    event('step1', 'assistant', `离线检查示意：代码 v${state.step1.codeVersion} 的边界用例通过。未接受结果，也未开始下一步。`, state.step1.codeVersion);
    return ok();
  }

  globalThis.LoopDesignModel = Object.freeze({
    snapshot, updateGoal, recordMessage, refreshPlan, refreshCode, runChecks
  });
})();
