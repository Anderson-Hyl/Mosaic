/* Local design data only. No fetch, agent calls, repository writes, or execution. */
(() => {
  'use strict';
  const $ = id => document.getElementById(id);
  const esc = value => String(value).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const scenes = [
    ['canvas','画布','画布只帮助定位任务与下一次决定。步骤行承载稳定端口；完整内容和输入框留在工作面。'],
    ['goal','目标','目标拥有自己的持续会话。演示一轮 24 → 12 小时的变更：目标发布新版，后续产物保留并标记需要刷新。'],
    ['step','步骤','本步范围是主角，产出与验证是相邻入口。切到步骤 2，可检查阅读位置与执行位置的区别。'],
    ['diff','改动','代码占据主工作面，保留缩进、增删标记和旧新行号。选取代码后点击“讨论选区”，不会自动改写。'],
    ['verification','验证','先说明结论适用哪个版本，再核对证据。可切换失败、未运行或代码已变化的样本。'],
    ['conversation','会话窗口','独立窗口围绕一个模块持续工作。关闭再打开仍是同一线程；产物与会话可以并排阅读，不把输入框塞进内容底部。'],
    ['permission','权限','较早时间点：首次运行测试前。只呈现本次动作、用途、范围和允许 / 拒绝。'],
    ['history','历史','历史身份始终可见，正文保持正常对比；旧尝试的验证不能批准当前尝试。']
  ];
  const original = '这个小仓库有一个重试窗口的边界 bug：应允许 0 ≤ hours < 24，负数和达到 24 小时都应拒绝。另外新增 retry_message(hours)，允许时返回 “Retry available”，拒绝时返回 “Retry unavailable”，并补充 unittest。保持简单，不加依赖，只操作这个临时仓库。请先发布完整计划，拆成两步：第一步修复边界及测试，第二步新增文案函数及测试；等待我明确开始。';
  const instructions = [
    '修复边界及测试：将 retry.py 中 can_retry(hours) 的上界比较从 <= 24 改为 < 24，保留 0 的包含关系；在 test_retry.py 中保留现有 23、24、25、-1 用例，补充 0、-0.001 和 23.999，明确验证 0 ≤ hours < 24。审查本步 diff，并运行 python3 -m unittest -v 验证。',
    '新增文案函数及测试：在 retry.py 中新增 retry_message(hours)，复用 can_retry(hours) 返回 "Retry available" 或 "Retry unavailable"；在 test_retry.py 中导入新函数，使用 unittest 覆盖允许与拒绝两类及同样的边界输入，断言文案完全一致。审查最终 diff，确认只修改约定的两个文件且未引入依赖，并运行 python3 -m unittest -v 验证全部测试。'
  ];
  const stepNames = ['修复重试边界','新增重试提示文案'];
  const patches = {
    'retry.py': [
      ['hunk','','','@@ -1,2 +1,2 @@'],
      ['context','1','1','def can_retry(hours):'],
      ['del','2','','    return 0 <= hours <= 24'],
      ['add','','2','    return 0 <= hours < 24']
    ],
    'test_retry.py': [
      ['hunk','','','@@ -1,12 +1,21 @@'],
      ['context','1','1','import unittest'],
      ['context','2','2','from retry import can_retry'],
      ['context','3','3',''],
      ['context','4','4','class RetryTests(unittest.TestCase):'],
      ['context','5','5','    def test_23(self):'],
      ['context','6','6','        self.assertTrue(can_retry(23))'],
      ['context','7','7','    def test_24(self):'],
      ['context','8','8','        self.assertFalse(can_retry(24))'],
      ['context','9','9','    def test_25(self):'],
      ['context','10','10','        self.assertFalse(can_retry(25))'],
      ['context','11','11','    def test_negative(self):'],
      ['context','12','12','        self.assertFalse(can_retry(-1))'],
      ['add','','13',''],
      ['add','','14','    def test_zero(self):'],
      ['add','','15','        self.assertTrue(can_retry(0))'],
      ['add','','16','    def test_negative_fraction(self):'],
      ['add','','17','        self.assertFalse(can_retry(-0.001))'],
      ['add','','18','    def test_below_upper_bound(self):'],
      ['add','','19','        self.assertTrue(can_retry(23.999))'],
      ['add','','20',''],
      ['add','','21','']
    ]
  };
  const state = {scene:'goal',step:1,file:'retry.py',verification:'passed',permission:'pending',discussion:null,long:false};
  const model = () => globalThis.LoopDesignModel.snapshot();
  const verificationMode = () => {
    const s=model().step1;
    return s.stale||s.codeStale?'stale':s.checks==='passed'?state.verification:'unrun';
  };
  const drafts = new Map(), readingMemory = new Map(), quotes = new Map(), threadMemory = new Map();
  let toastTimer, returnFocus = null;
  const workspace = $('workspace');
  const currentObject = () => state.scene === 'goal'
    ? {key:'goal',title:'目标的会话',identity:`目标 v${model().goal.version}`,placeholder:'讨论这份目标，或提出需要调整的条件…',kind:'goal'}
    : state.scene === 'history'
      ? {key:'step1',title:'步骤 1 的会话',identity:'正在引用历史尝试 1 · 已取消',placeholder:'询问这次历史尝试的依据…',kind:'history'}
      : {key:`step${state.step}`,title:`步骤 ${state.step} 的会话`,identity:state.step===1?`计划 v${model().step1.version} · 实现 v${model().step1.codeVersion}`:`计划 v${model().step2.version} · 尚未实施`,placeholder:'围绕这一步提问、微调或要求重写…',kind:state.step===1?'step':'plan'};
  const readingKey = () => {
    const s=model();
    if(state.scene==='goal') return `goal-v${s.goal.version}`;
    if(state.scene==='step') return `step${state.step}-plan${s['step'+state.step].version}`;
    if(['diff','conversation'].includes(state.scene)) return `step1-code${s.step1.codeVersion}-${state.file}`;
    if(state.scene==='verification') return `step1-code${s.step1.codeVersion}-checks-${verificationMode()}`;
    return state.scene;
  };
  function toast(message) {
    clearTimeout(toastTimer); $('toast').textContent = message; $('toast').hidden = false;
    toastTimer = setTimeout(() => $('toast').hidden = true, 6000);
  }
  function saveReading() {
    const scroll = $('content-scroll');
    if (scroll && !(state.discussion && workspace.dataset.width==='narrow')) readingMemory.set(readingKey(), {y:scroll.scrollTop,x:scroll.scrollLeft,open:[...scroll.querySelectorAll('details[open][id]')].map(el=>el.id)});
    saveDraft();
  }
  function restoreReading() {
    const scroll = $('content-scroll'), memory = readingMemory.get(readingKey());
    if (scroll && memory) { memory.open.forEach(id => {const el=$(id); if(el) el.open=true;}); scroll.scrollTop=memory.y; scroll.scrollLeft=memory.x; }
  }
  function saveDraft() {
    const input=$('message'), intent=$('intent');
    if (input && intent) {
      drafts.set(input.dataset.key,{text:input.value,intent:intent.value,binding:input.dataset.binding});
      const thread=$('discussion-thread'); if(thread) threadMemory.set(input.dataset.key,thread.scrollTop);
    }
  }
  function navigate(scene, step) {
    saveReading(); state.discussion=null;
    if (step) state.step=Number(step);
    else if (['diff','verification','conversation','history','permission'].includes(scene)) state.step=1;
    if(scene==='permission') state.permission='pending';
    state.scene=scene;
    if(scene==='conversation') state.discussion=currentObject();
    render();
    const landing=$('content-scroll') || $('discussion-thread') || workspace.querySelector('button');
    if(landing) landing.focus({preventScroll:true});
  }
  function toolbar(meta, discuss=true) {
    const history=state.step===1&&['step','diff','verification'].includes(state.scene);
    return `<div class="content-toolbar"><span class="object-meta">${meta}</span>${discuss?'<button class="secondary-button" data-action="discuss">打开会话 ↗</button>':''}${history?'<button class="text-button" data-scene="history" aria-label="查看步骤 1 的尝试历史">历史</button>':''}</div>`;
  }
  function decision() {
    const m=model(), step=m['step'+state.step];
    if (state.scene==='goal') return `<footer class="decision-bar"><span class="decision-context">${m.step1.stale?'后续产物保留，等待刷新':'下一次决定在步骤 1'}</span><button class="primary" data-scene="step" data-step="1">${m.step1.stale?'查看需刷新步骤':'审阅步骤 1'}</button></footer>`;
    if (state.scene==='history' || state.scene==='conversation') return '';
    if (state.scene==='permission') return state.permission==='pending'?'<footer class="decision-bar"><button class="text-button" data-action="deny">拒绝</button><button class="primary" data-action="allow">仅允许本次运行</button></footer>':'<footer class="decision-bar"><button class="primary" data-scene="step" data-step="1">返回步骤 1</button></footer>';
    if (step.stale) return `<footer class="decision-bar"><span class="decision-context">仅更新本步计划<br>不会执行代码</span><button class="primary" data-action="refresh-plan">刷新本步计划 ↻</button></footer>`;
    if (state.step===2) return '<footer class="decision-bar"><span class="decision-context">步骤 2 计划已是最新<br>尚未开始实施</span><button class="secondary-button" data-scene="step" data-step="1">返回步骤 1</button></footer>';
    if (step.codeStale) return state.scene==='diff'?'<footer class="decision-bar"><span class="decision-context">仅重做步骤 1 · 两个约定文件<br>保留旧尝试；不执行步骤 2</span><button class="primary" data-action="refresh-code">重新生成本步实现 ↻</button></footer>':'<footer class="decision-bar"><span class="decision-context">本步计划已更新<br>代码与检查仍是旧版</span><button class="primary" data-scene="diff">查看需刷新的改动</button></footer>';
    const mode=verificationMode();
    if(mode==='failed') return '<footer class="decision-bar"><span class="decision-context">上界测试失败，当前结果不能接受</span><button class="primary" data-action="request-fix">要求修正</button></footer>';
    if(mode!=='passed') return `<footer class="decision-bar"><span class="decision-context">实现 v${step.codeVersion} 尚未验证</span>${state.scene==='verification'?'<button class="primary" data-action="run-checks">运行本步验证</button>':'<button class="primary" data-scene="verification">补充验证</button>'}</footer>`;
    return `<footer class="decision-bar"><span class="decision-context"><strong>步骤 1 · 实现 v${step.codeVersion}</strong><br>接受后等待下一次决定</span>${['diff','conversation'].includes(state.scene)?'<button class="text-button" data-scene="verification">核对验证</button>':''}<button class="primary" data-action="accept">接受此版本</button></footer>`;
  }
  function refreshBoundary(kind) {
    const m=model(), s=m['step'+state.step];
    if (s.stale) return `<div class="context-boundary exception refresh-boundary"><span><strong>↻ 需要刷新</strong> · 仍基于目标 v${s.basedGoal}<br>最新目标为 v${m.goal.version}；下方保留原版内容。</span></div>`;
    if(state.step===1 && m.step1.codeStale && kind!=='plan') return `<div class="context-boundary exception refresh-boundary"><span><strong>↻ 需要刷新</strong> · 实现 v${s.codeVersion} 仍基于计划 v${s.codeBasedPlan}<br>当前计划为 v${s.version}；旧代码与检查保留供回看。</span></div>`;
    return '';
  }
  function sidebar() {
    const isStep=['step','diff','verification','conversation','history','permission'].includes(state.scene);
    return `<nav class="context-rail" aria-label="任务内容"><p class="rail-label">RETRY 窗口</p><button data-scene="goal" ${state.scene==='goal'?'class="active" aria-current="page"':''}>目标与计划</button><hr class="rail-divider"><button class="rail-step ${isStep&&state.step===1?'active':''}" data-scene="step" data-step="1"><span class="ordinal">01</span><span>修复重试边界${model().step1.stale?' · ↻':''}</span></button><button class="rail-step ${isStep&&state.step===2?'active':''}" data-scene="step" data-step="2"><span class="ordinal">02</span><span>新增提示文案${model().step2.stale?' · ↻':''}</span></button>${isStep&&state.step===1?`<hr class="rail-divider"><button data-scene="diff" ${state.scene==='diff'?'class="active" aria-current="page"':''}>改动</button><button data-scene="verification" ${state.scene==='verification'?'class="active" aria-current="page"':''}>验证</button>`:''}<p class="rail-foot">${state.scene==='permission'?'正在等待本次授权':'执行停在步骤 1'}<br>浏览不推进步骤</p></nav>`;
  }
  function workspaceHeader() {
    const canvas=state.scene==='canvas';
    const object = state.scene==='goal'?'目标':state.scene==='history'?'历史尝试':`步骤 ${state.step}`;
    const status=state.scene==='permission'?{pending:'等待授权',denied:'本次请求已拒绝',allowed:'等待测试结果'}[state.permission]:state.scene==='history'?'历史记录':model().step1.stale?'后续产物需要刷新':verificationMode()==='failed'?'步骤 1 测试失败':verificationMode()==='passed'?'步骤 1 待审阅':model().step1.codeStale?'实现需要刷新':'步骤 1 待验证';
    return `<header class="workspace-bar">${canvas?'<span class="meta">Mosaic</span>':'<button class="icon-button" data-scene="canvas" aria-label="返回画布" title="返回画布">←</button>'}<div class="crumb">${canvas?'<span class="object">Retry 窗口</span>':`<button class="text-button" data-scene="goal">Retry 窗口</button><span>/</span><button class="text-button object" data-scene="${state.scene==='goal'?'goal':'step'}" data-step="${state.step}">${object}</button>`}</div><span class="spacer"></span><span class="run-status">${esc(status)}</span></header>`;
  }

  function goalBody() {
    const m=model(), changed=m.goal.version>1;
    const extra=state.long?Array.from({length:18},(_,i)=>`<button class="plan-row" data-action="sample"><span class="step-number">${i+3}</span><span class="step-summary">长计划布局样本 ${i+3}<small>仅验证换行与长列表，不属于实际计划。</small></span><span class="step-state">示意</span></button>`).join(''):'';
    return `${toolbar(`目标 v${m.goal.version}`)}<div class="content-scroll" id="content-scroll" tabindex="0" aria-label="目标正文"><article class="reading-column"><h1>让重试边界与提示保持一致</h1><p class="lead">修复时间窗口，再补上与判断一致的提示文案。</p><p class="rule-emphasis">0 ≤ hours &lt; ${m.goal.upper}</p>${changed?'<p class="update-caption">由目标会话更新 · 上限 24 → 12 小时</p>':''}<ol class="requirements"><li><span class="req-no">01</span><div>窗口内允许重试，窗口外拒绝。<p>包含 0；不包含上限。边界附近的小数也要覆盖。</p></div></li><li><span class="req-no">02</span><div>提示文案复用同一个判断。<p>精确返回 “Retry available” 或 “Retry unavailable”。</p></div></li></ol><p class="scope-note">只修改 retry.py 与 test_retry.py，不增加依赖。每步完成后停下，等你核对。</p><section><h2>${state.long?'计划 · 长列表样本':'分两步完成'}</h2><div class="plan-rows">${[1,2].map(n=>`<button class="plan-row" data-scene="step" data-step="${n}"><span class="step-number">0${n}</span><span class="step-summary">${stepNames[n-1]}<small>${n===1?'实现、边界测试与检查记录':'复用判断，验证两类返回文案'}</small></span><span class="step-state ${m['step'+n].stale?'needs-refresh':''}">${m['step'+n].stale?'↻ 需要刷新':n===1?'待审阅 →':'未开始 →'}</span></button>`).join('')}${extra}</div></section><section><details class="source-details" id="goal-source"><summary>原始请求 · 目标 v1 的来源</summary><p class="source-copy">${esc(original)}</p>${state.long?`<p class="source-copy">长段落布局样本：${esc(original)}</p>`:''}</details></section></article></div>${decision()}`;
  }

  function stepBody() {
    const m=model(), first=state.step===1, s=m['step'+state.step], u=s.upper;
    const old=s.stale;
    const boundary=first?'':`<div class="context-boundary"><span>正在阅读<strong>步骤 2</strong>；执行仍停在步骤 1。</span><button class="text-button" data-scene="step" data-step="1">查看产出 →</button></div>`;
    const allowed=u===24?'0、23、23.999':'0、11、11.999';
    const rejected=u===24?'-1、-0.001、24、25':'-1、-0.001、12、23、24、25';
    const full=first?`修复 can_retry 的边界为 0 ≤ hours < ${u}，保留已有测试，覆盖零点、负数、上限与边界两侧的小数。只修改 retry.py 和 test_retry.py。审查实际 diff，并运行 python3 -m unittest -v；记录检查所对应的代码版本。`:`新增 retry_message(hours)，复用 can_retry 的 0 ≤ hours < ${u} 判断；允许时精确返回 Retry available，拒绝时返回 Retry unavailable。保留原测试，并用同样边界输入验证文案。只修改约定的两个文件，不增加依赖。`;
    return `${boundary}${refreshBoundary('plan')}${toolbar(`计划 v${s.version} · 基于目标 v${s.basedGoal}`)}<div class="content-scroll" id="content-scroll" tabindex="0" aria-label="步骤正文"><article class="reading-column"><p class="section-label">步骤 ${state.step} / 2${old?' · 保留原版':''}</p><h1>${stepNames[state.step-1]}</h1><p class="lead">${first?`将上界设为不包含 ${u}，让测试覆盖边界两侧。`:'让提示文案复用 can_retry，避免出现两套边界判断。'}</p><section><h2>本步要核对</h2><ul class="step-facts">${first?`<li><code>${allowed}</code> 返回 True。</li><li><code>${rejected}</code> 返回 False。</li><li>保留原测试，补齐零点与小数边界。</li>`:'<li>新增 retry_message(hours)，复用现有判断。</li><li>允许时返回 “Retry available”；拒绝时返回 “Retry unavailable”。</li><li>以相同边界输入验证文案完全一致。</li>'}</ul></section>${first?`<section><h2>本步产物</h2><div class="related-links"><button class="related-link" data-scene="diff"><span>2 个文件的改动</span><small class="${s.codeStale?'needs-refresh':''}">${s.codeStale?'↻ 需要刷新':`实现 v${s.codeVersion}`}</small><b>查看 →</b></button><button class="related-link" data-scene="verification"><span>${verificationMode()==='passed'?`${s.codeUpper===12?10:7} 项测试通过`:verificationMode()==='stale'?'旧检查已不适用':verificationMode()==='failed'?'上界测试失败':'当前实现尚未验证'}</span><small>${verificationMode()==='stale'?'↻ 需要刷新':'检查记录'}</small><b>核对 →</b></button></div></section>`:'<section><h2>开始条件</h2><p>计划可以单独刷新。实施仍需先核对步骤 1，并明确开始本步；刷新计划不会开始执行。</p></section>'}<section><details class="source-details" id="step-instructions"><summary>完整步骤指令 · 计划 v${s.version}</summary><p class="source-copy">${esc(full)}</p></details></section></article></div>${decision()}`;
  }

  function currentPatch() {
    const s=model().step1;
    if(s.codeUpper===24) return patches[state.file];
    if(state.file==='retry.py') return [['hunk','','','@@ -1,2 +1,2 @@'],['context','1','1','def can_retry(hours):'],['del','2','','    return 0 <= hours < 24'],['add','','2','    return 0 <= hours < 12']];
    const result=[['hunk','','','@@ -4,18 +4,24 @@']];
    const old=patches['test_retry.py'].filter(row=>row[0]!=='hunk'&&row[0]!=='del').map(row=>row[3]);
    let oldNo=4,newNo=4;
    for(const line of old.slice(3)) {
      const replacement=line==='        self.assertTrue(can_retry(23))'?'        self.assertFalse(can_retry(23))':line==='    def test_below_upper_bound(self):'?'    def test_below_old_upper_bound(self):':line==='        self.assertTrue(can_retry(23.999))'?'        self.assertFalse(can_retry(23.999))':null;
      if(replacement!==null) {result.push(['del',String(oldNo++),'',line],['add','',String(newNo++),replacement]);}
      else result.push(['context',String(oldNo++),String(newNo++),line]);
      if(line==='        self.assertTrue(can_retry(23.999))') {
        for(const added of ['    def test_11(self):','        self.assertTrue(can_retry(11))','    def test_below_new_upper_bound(self):','        self.assertTrue(can_retry(11.999))','    def test_new_upper_bound(self):','        self.assertFalse(can_retry(12))']) result.push(['add','',String(newNo++),added]);
      }
    }
    return result;
  }
  function diffBody() {
    const s=model().step1;
    const rows=currentPatch().map(([type,a,b,code])=>`<div class="code-row ${type}"><span class="ln" aria-hidden="true">${a}</span><span class="ln" aria-hidden="true">${b}</span><span class="sign" aria-hidden="true">${type==='add'?'+':type==='del'?'−':''}</span><code class="code">${esc(code)}</code></div>`).join('');
    const extra=state.long?`<div class="code-row context"><span class="ln"></span><span class="ln"></span><span class="sign"></span><code class="code">${esc('# 长行布局样本：'+'boundary_value_with_full_context_'.repeat(7))}</code></div>`:'';
    return `${refreshBoundary('code')}${toolbar(`实现 v${s.codeVersion} · 基于本步计划 v${s.codeBasedPlan}`)}<div class="change-layout"><nav class="file-list" aria-label="改动文件"><p class="section-label">2 个文件</p>${Object.keys(patches).map(file=>`<button data-file="${file}" class="${file===state.file?'active':''}" ${file===state.file?'aria-current="page"':''}>${file}</button>`).join('')}</nav><section class="code-workspace" aria-label="${state.file} 的改动"><header class="code-header"><div class="file-heading"><h1>${state.file}</h1><select class="file-mobile" id="mobile-file" aria-label="改动文件">${Object.keys(patches).map(file=>`<option ${file===state.file?'selected':''}>${file}</option>`).join('')}</select><p class="stats">旧行 / 新行 · ${s.codeStale?'保留的旧版':'当前版本'}</p></div><details class="code-actions"><summary>引用或复制</summary><div><button data-action="quote">引用选区</button><button data-action="quote-hunk">引用当前 hunk</button><button data-action="copy">复制 patch</button></div></details></header><div class="code-scroll" id="content-scroll" tabindex="0" aria-label="可横向和纵向滚动的代码"><div class="code-table" id="diff-code">${rows}${extra}</div></div><p class="code-note">保留缩进与空白。引用绑定步骤 1 · 实现 v${s.codeVersion}。</p></section></div>${decision()}`;
  }

  function verificationBody() {
    const m=model(), mode=verificationMode(), code=m.step1.codeVersion, upper=m.step1.codeUpper;
    const cases=upper===24?[[0,'零点'],[23,'窗口内整数'],[23.999,'上界附近'],[-1,'负数'],[-0.001,'负小数'],[24,'上界'],[25,'超过上界']]:[[0,'零点'],[11,'窗口内整数'],[11.999,'上界附近'],[-1,'负数'],[-0.001,'负小数'],[12,'新上界'],[23,'原窗口内整数'],[23.999,'原上界附近'],[24,'原上界'],[25,'超过原上界']];
    const config={passed:['✓','good',`${cases.length} 项测试通过`,`仅适用于步骤 1 · 实现 v${code}，仍需核对代码。`],failed:['!','bad','上界测试失败',`can_retry(${upper}) 返回 True，预期为 False。`],unrun:['—','warning','当前实现尚未验证',`实现 v${code} 缺少本版检查记录。`],stale:['↻','warning','旧检查已不适用',`上游内容已变化。保留实现 v${code} 的旧记录，但不作为当前通过证据。`]}[mode];
    const evidence=mode==='passed'||mode==='failed'?`<section><h2>边界覆盖</h2><div class="evidence-list">${cases.map(([value,label])=>`<div class="evidence-row"><span class="label">${label} · <code>${value}</code><small>预期 ${value>=0&&value<upper?'True':'False'}</small></span><span class="outcome ${mode==='failed'&&value===upper?'bad':'good'}">${mode==='failed'&&value===upper?'失败':'通过'}</span></div>`).join('')}</div></section><section><details class="source-details" id="test-log" ${mode==='failed'?'open':''}><summary>检查命令与输出 · 设计样本</summary><pre class="log">$ python3 -m unittest -v\nRan ${cases.length} tests\n${mode==='failed'?'FAILED (failures=1)':'OK'}\n\nScope: step 1 / code v${code}</pre></details></section>`:`<div class="evidence-unknown"><h2>${mode==='stale'?'需要从最新输入重新生成':'需要补充本版证据'}</h2><p>${mode==='stale'?'先刷新计划与实现，再运行检查。旧版记录仍可从历史查看。':'检查完成前，不能继承上一次的通过与接受状态。'}</p></div>`;
    return `${refreshBoundary('checks')}${toolbar(`检查归属：步骤 1 · 实现 v${code}`)}<div class="content-scroll" id="content-scroll" tabindex="0" aria-label="验证结论与证据"><article class="reading-column"><div class="result-header"><span class="result-symbol ${config[1]}" aria-hidden="true">${config[0]}</span><div><h1>${config[2]}</h1><p>${config[3]}</p></div></div>${evidence}<section><h2>本记录的边界</h2><p class="secondary">只验证步骤 1 的边界判断。步骤 2 的文案尚未实施，不在本次范围内。</p><button class="link-button" data-scene="diff">核对实现 →</button></section>${m.goal.version===1?`<div class="sample-tools"><span class="sample-label">设计板状态样本</span>${[['passed','通过'],['failed','失败'],['unrun','未运行'],['stale','代码已变化']].map(([value,label])=>`<button data-verification="${value}" aria-pressed="${mode===value}">${label}</button>`).join('')}</div>`:''}</article></div>${decision()}`;
  }
  function thread(context) {
    const historical=context.kind==='history';
    const goal=context.kind==='goal';
    const planned=context.kind==='plan';
    const messages=goal?[
      ['user','你','文案函数也应该复用同一个判断，避免两处逻辑不一致。'],
      ['agent','Agent','这已成为共同完成条件。步骤 1 修复判断，步骤 2 复用 can_retry 并验证返回文案。']
    ]:historical?[
      ['user','你','这次修复为什么被取消？'],
      ['agent','Agent','这次尝试在停止后保留了改动和检查记录。它的通过记录只属于当时的代码，当前尝试需要自己的验证。']
    ]:planned?[
      ['agent','Agent','步骤 2 尚未开始。可以先讨论范围或调整计划；开始实施需要独立、明确的动作。']
    ]:[
      ['user','你','边界附近的小数也需要覆盖，尤其是负小数。'],
      ['agent','Agent','本次新增了 -0.001 与 23.999 两个边界用例。你可以引用具体代码继续讨论，或提出微调要求。']
    ];
    const entries=model().events.filter(event=>event.module===context.key);
    return `${context.quote?`<div class="object-quote"><span>${esc(context.quote.label)}</span><button class="text-button quote-remove" data-action="remove-quote">移除引用</button><pre>${esc(context.quote.text)}</pre></div>`:''}${messages.map(([role,author,text])=>`<article class="thread-message ${role}"><p class="author">${author} · 离线示例</p><p>${esc(text)}</p></article>`).join('')}${entries.map(event=>`<article class="thread-message ${event.role==='user'?'user':'agent'}"><p class="author">${event.role==='user'?'你':'Agent'} · ${esc(event.context?.binding||('版本 '+event.version))} · 设计示例</p>${event.context?.quote?`<div class="object-quote"><span>${esc(event.context.quote.label)}</span><pre>${esc(event.context.quote.text)}</pre></div>`:''}<p>${esc(event.text)}</p></article>`).join('')}${context.kind==='goal'&&model().goal.version===1?'<div class="conversation-example"><p class="meta">离线交互示例：修改一个明确的条件</p><button class="secondary-button" data-action="demo-goal-update">演示一轮更新：24 → 12 小时</button></div>':''}`;
  }
  function composer(context) {
    const saved=drafts.get(context.key)||{text:'',intent:'ask'};
    const options=context.kind==='history'?[['ask','讨论']]:[['ask','讨论'],['refine','请求微调'],['rewrite','请求重写']];
    const valid=options.some(([value])=>value===saved.intent)?saved.intent:'ask';
    return `<form class="message-form" id="message-form"><label for="message">${saved.text&&saved.binding?`草稿引用：${esc(saved.binding)}`:'给原 Agent 的消息'}</label><textarea id="message" data-key="${esc(context.key)}" data-binding="${esc(saved.binding||context.identity)}" placeholder="${esc(context.placeholder)}">${esc(saved.text)}</textarea><div class="compose-tools"><select id="intent" aria-label="消息作用">${options.map(([value,label])=>`<option value="${value}" ${valid===value?'selected':''}>${label}</option>`).join('')}</select><button class="primary" type="submit">发送</button></div><p class="intent-explanation" id="intent-explanation">${intentText(valid)}</p></form>`;
  }
  function intentText(intent) {
    return {ask:'只讨论所示对象，不修改代码。',refine:'请求 Agent 调整所示范围；不接受当前结果。',rewrite:'请求 Agent 重写所指内容；不接受当前结果。'}[intent];
  }
  function discussionPanel(context,full=false) {
    context={...context,quote:context.quote||quotes.get(context.key)};
    return `<aside class="conversation-window" aria-label="${esc(context.title)} · 独立窗口"><header class="conversation-titlebar"><span>${esc(context.title)}</span><button class="icon-button" data-action="close-discussion" aria-label="关闭会话窗口，保留线程与草稿">×</button></header><div class="discussion-header"><div class="discussion-identity"><h2>围绕这份内容继续</h2><p class="meta">${esc(context.identity)} · 原 Agent</p></div></div><div class="discussion-thread" id="discussion-thread" tabindex="0" aria-label="模块会话记录">${thread(context)}</div>${composer(context)}</aside>`;
  }
  function permissionBody() {
    if(state.permission!=='pending') return `<div class="content-scroll" id="content-scroll" tabindex="0" aria-label="本次权限请求的结果"><article class="reading-column"><p class="section-label">设计状态示例 · 步骤 1 · 尝试 2</p><h1>${state.permission==='denied'?'本次测试请求已拒绝':'本次测试已获准运行'}</h1><p class="lead">${state.permission==='denied'?'检查未运行。Agent 需要处理拒绝结果，或提出新的明确请求。':'授权仅限刚才的命令。等待结果后再审阅，不代表测试已经通过。'}</p><pre class="permission-command">python3 -m unittest -v</pre><p class="scope-note">这份离线设计没有执行命令或修改真实权限。返回步骤时，仍显示当前代码缺少测试结果。</p></article></div>${decision()}`;
    return `${toolbar('步骤 1 · 尝试 2 · 测试请求',false)}<div class="content-scroll" id="content-scroll" tabindex="0" aria-label="本次授权的操作与范围"><article class="reading-column"><p class="section-label">AGENT 等待你的决定</p><h1>运行这一步的边界测试</h1><p class="lead">确认刚修改的重试判断能通过约定的检查。</p><pre class="permission-command">python3 -m unittest -v</pre><dl class="permission-facts"><div><dt>作用目录</dt><dd class="mono">/private/tmp/mosaic-loop-human/retry-sample</dd></div><div><dt>本次授权范围</dt><dd>运行这条测试命令。执行 Python 测试代码；不授予后续命令或下一步骤权限。</dd></div><div><dt>完成后</dt><dd>回到步骤 1 的产出，等待你审阅。</dd></div></dl><section><details class="source-details" id="permission-details"><summary>查看请求来源</summary><p class="meta">原 Agent · 步骤 1 · 尝试 2<br>请求类型：运行命令。路径为离线设计样本。</p></details></section></article></div>${decision()}`;
  }
  function historyBody() {
    return `<div class="context-boundary history"><span><strong>历史 · 尝试 1 · 已取消</strong><br>不是当前待审阅的尝试。</span><button class="text-button" data-scene="step" data-step="1">回到当前 →</button></div>${toolbar('计划 v1 · 历史尝试 1')}<div class="content-scroll" id="content-scroll" tabindex="0" aria-label="历史尝试正文"><article class="reading-column"><p class="section-label">步骤 1</p><h1>修复重试边界</h1><p class="lead">这次修复已停止。保留它的内容与检查，是为了回看当时发生了什么。</p><div class="history-comparison"><p><span class="version">正在查看</span>尝试 1 · 已取消 · a81d2f0</p><p><span class="version">当前版本</span>实现 v${model().step1.codeVersion} · ${verificationMode()==='passed'?'待审阅':'待更新或验证'}</p></div><section><h2>当时的产出</h2><p>修改了上界判断，并增加边界测试。停止时已有一份测试通过记录。</p><p class="scope-note">旧记录适用于 a81d2f0。它不会被用来接受当前代码。</p></section><section><details class="source-details" id="history-log"><summary>查看当时的检查记录</summary><pre class="log">$ python3 -m unittest -v\nRan 7 tests in 0.001s\nOK\n\nEvidence scope: attempt 1 / a81d2f0\nRepair status: cancelled</pre></details></section><section><button class="link-button" data-scene="step" data-step="1">返回当前尝试，继续审阅 →</button></section></article></div>`;
  }

  function canvasBody() {
    const m=model(), s=m.step1;
    return `<div class="canvas-content"><article class="canvas-tile"><header class="tile-chrome">Retry 窗口<span class="tile-kind">目标 v${m.goal.version}</span></header><div class="tile-summary"><span class="tile-state">${s.stale?'目标已更新 · 后续需要刷新':'步骤 1 待审阅'}</span><h1>让重试边界<br>与提示保持一致</h1><p>允许 0 ≤ hours &lt; ${m.goal.upper}；只修改两个 Python 文件，不增加依赖。</p></div><div class="canvas-steps">${[1,2].map(n=>`<div class="canvas-step" data-step-id="retry-${n===1?'boundary':'message'}"><span class="ordinal">0${n}</span><button class="step-name" data-scene="step" data-step="${n}">${stepNames[n-1]}</button><span class="step-mark">${m['step'+n].stale?'↻ 需要刷新':n===1?'待审阅':'未开始'}</span>${n===1?'<span class="canvas-port" aria-label="步骤 1 的稳定产出端口"></span>':''}</div>`).join('')}</div><footer class="tile-footer"><span class="meta">完整目标与模块会话</span><button class="secondary-button" data-scene="goal">打开目标</button></footer></article><article class="canvas-tile output-preview"><header class="tile-chrome">步骤 1<span class="tile-kind">实现 v${s.codeVersion}</span></header><div class="tile-summary"><span class="tile-state">${s.codeStale?'↻ 上游已变化 · 保留旧版':verificationMode()==='passed'?'检查通过 · 等待审阅':'本版尚未验证'}</span><h1>上界为不包含 ${s.codeUpper}</h1><p>${s.codeStale?'这份实现还没有采用最新要求。':'覆盖零点与边界两侧的小数。'}</p><div class="preview-change"><span><b>2</b> 个改动文件</span><span>${s.codeStale?'旧检查不适用':`${s.codeUpper===12?10:7} 项检查`}</span></div></div><footer class="tile-footer"><span class="meta">${s.codeStale?'原文保留，显式刷新':'接受后仍会停下'}</span><button class="primary" data-scene="${s.stale?'step':'diff'}" data-step="1">${s.codeStale?'处理刷新':'审阅改动'}</button></footer></article></div><p class="canvas-note">端口依附稳定步骤行。更新不会自动重写后续内容，也不会推进执行。</p>`;
  }
  function render() {
    const oldActive=document.activeElement;
    workspace.classList.toggle('discussing',Boolean(state.discussion));
    $('scene-picker').innerHTML=scenes.map(([id,label])=>`<button data-scene="${id}" ${state.scene===id?'aria-current="page"':''}>${label}</button>`).join('');
    $('scene-description').textContent=scenes.find(([id])=>id===state.scene)[2];
    if (state.long) $('scene-description').textContent+=' 长内容仅为布局样本，不会扩展实际任务。';
    let content='';
    if (state.scene==='canvas') content=canvasBody();
    else {
      const body={goal:goalBody,step:stepBody,diff:diffBody,verification:verificationBody,permission:permissionBody,history:historyBody,conversation:diffBody}[state.scene]();
      content=`<div class="focus-layout">${sidebar()}<div class="content-area">${body}</div></div>`;
    }
    if(state.discussion) state.discussion={...currentObject(),quote:state.discussion.quote};
    workspace.innerHTML=`<div class="artifact-window">${workspaceHeader()}${content}</div>${state.discussion?discussionPanel(state.discussion):''}`;
    restoreReading();
    bindLocal();
    updateWindowFocus();
    const input=$('message');
    if(input && $('discussion-thread')) $('discussion-thread').scrollTop=threadMemory.get(input.dataset.key)||0;
    if (oldActive && oldActive.id==='message' && $('message')) $('message').focus({preventScroll:true});
  }
  function openDiscussion(quote) {
    saveReading(); returnFocus=document.activeElement;
    const context=currentObject();
    if (quote) quotes.set(context.key,quote);
    context.quote=quotes.get(context.key);
    state.discussion=context; render(); $('message').focus({preventScroll:true});
  }
  function updateWindowFocus() {
    const artifact=workspace.querySelector('.artifact-window');
    const hidden=Boolean(state.discussion && workspace.dataset.width==='narrow');
    artifact.inert=hidden;
    if(hidden) artifact.setAttribute('aria-hidden','true'); else artifact.removeAttribute('aria-hidden');
  }
  function closeDiscussion() {
    saveDraft(); state.discussion=null; render();
    const action=returnFocus && returnFocus.dataset.action;
    const button=action ? workspace.querySelector(`[data-action="${action}"]`) : workspace.querySelector('[data-action="discuss"]');
    if (button) button.focus({preventScroll:true});
  }
  function quoteSelection() {
    const selection=window.getSelection(), diff=$('diff-code');
    if (!selection || selection.isCollapsed || !diff || !diff.contains(selection.anchorNode) || !diff.contains(selection.focusNode)) {toast('先选取代码，或从“引用或复制”选择“引用当前 hunk”；后者可仅用键盘完成。');return;}
    const quote={label:`${state.file} · 选区 · 实现 v${model().step1.codeVersion}`,text:selection.toString()};
    openDiscussion(quote);
  }
  async function copyPatch() {
    const patch=`--- a/${state.file}\n+++ b/${state.file}\n`+currentPatch().map(([type,,,code])=>(type==='add'?'+':type==='del'?'-':type==='context'?' ':'')+code).join('\n')+'\n';
    try {await navigator.clipboard.writeText(patch);toast('已复制离线样本 patch，保留原始空白。');}
    catch {toast('此浏览器未开放剪贴板。可以直接选取代码；没有向外发送任何内容。');}
  }
  function bindLocal() {
    const mobile=$('mobile-file');
    if (mobile) mobile.addEventListener('change',event=>{saveReading();state.file=event.target.value;render();});
    const form=$('message-form');
    if (form) {
      $('message').addEventListener('input',saveDraft);
      $('intent').addEventListener('change',()=>{saveDraft();$('intent-explanation').textContent=intentText($('intent').value);});
      form.addEventListener('submit',event=>{
        event.preventDefault();const input=$('message');
        if(!input.value.trim()){toast('先写下你的问题或要求。');return;}
        const result=globalThis.LoopDesignModel.recordMessage(input.dataset.key,input.value,{binding:input.dataset.binding,quote:quotes.get(input.dataset.key)||null,intent:$('intent').value});
        if(!result.ok){toast(result.reason);return;}
        drafts.delete(input.dataset.key);quotes.delete(input.dataset.key);if(state.discussion)state.discussion.quote=null;input.value='';render();
        $('discussion-thread').scrollTop=$('discussion-thread').scrollHeight;
        $('message').focus({preventScroll:true});toast('消息已加入离线示例线程，未发给真实 Agent。目标自动更新由上方预设示例演示。');
      });
      $('message').addEventListener('keydown',event=>{if((event.metaKey||event.ctrlKey)&&event.key==='Enter'){event.preventDefault();form.requestSubmit();}});
    }
  }
  document.addEventListener('click',event=>{
    const button=event.target.closest('button'); if(!button) return;
    if (button.dataset.scene) {navigate(button.dataset.scene,button.dataset.step);return;}
    if (button.dataset.file) {saveReading();state.file=button.dataset.file;render();return;}
    if (button.dataset.verification) {saveReading();state.verification=button.dataset.verification;render();return;}
    const action=button.dataset.action;
    if (action==='discuss') openDiscussion();
    if (action==='close-discussion') closeDiscussion();
    if (action==='quote') quoteSelection();
    if (action==='quote-hunk') openDiscussion({label:`${state.file} · 当前 hunk · 实现 v${model().step1.codeVersion}`,text:currentPatch().map(([type,,,code])=>(type==='add'?'+':type==='del'?'-':' ')+code).join('\n')});
    if (action==='copy') copyPatch();
    if(action==='remove-quote'){saveDraft();quotes.delete(currentObject().key);if(state.discussion)state.discussion.quote=null;render();$('message').focus({preventScroll:true});}
    if (action==='accept') toast(`离线设计：只接受步骤 1 的实现 v${model().step1.codeVersion}；不会开始步骤 2。本页未执行真实决定。`);
    if (action==='demo-goal-update'||action==='refresh-plan'||action==='refresh-code'||action==='run-checks') {
      saveReading();
      const api=globalThis.LoopDesignModel;
      const result=action==='demo-goal-update'?api.updateGoal():action==='refresh-plan'?api.refreshPlan(state.step):action==='refresh-code'?api.refreshCode():api.runChecks();
      if(!result.ok){toast(result.reason);return;}
      if(action==='run-checks') state.verification='passed';
      render();
      if(action==='demo-goal-update') { $('discussion-thread').scrollTop=$('discussion-thread').scrollHeight; $('message').focus({preventScroll:true}); }
      else {const landing=$('content-scroll');if(landing) landing.focus({preventScroll:true});}
      toast(action==='demo-goal-update'?'离线示例：目标 v2 已发布。后续步骤保留旧版并标记刷新。':action==='refresh-plan'?'离线示例：仅本步计划已刷新，代码未执行。':action==='refresh-code'?'离线示例：本步实现已更新，旧验证不继承。':'离线示例：本版验证通过；尚未接受，也未开始下一步。');
    }
    if(action==='request-fix') {
      const c=currentObject();drafts.set(c.key,{text:`请修正上界判断：can_retry(${model().step1.codeUpper}) 应返回 False，并重新运行本步测试。`,intent:'refine',binding:c.identity});
      openDiscussion({label:`实现 v${model().step1.codeVersion} · 上界测试失败`,text:'上界仍被允许；需要修正实现后重新验证。'});
    }
    if (action==='allow'||action==='deny') {saveReading();state.permission=action==='allow'?'allowed':'denied';state.verification='unrun';render();$('content-scroll').focus({preventScroll:true});}
    if (action==='sample') toast('这是一条长列表布局占位，不是可执行步骤。');
  });
  document.addEventListener('keydown',event=>{if(event.key==='Escape'&&state.discussion){event.preventDefault();closeDiscussion();}});
  $('viewport').addEventListener('change',event=>{
    saveDraft();workspace.dataset.width=event.target.value;
    updateWindowFocus();
    $('dimensions').textContent=event.target.value==='wide'?'1160 × 780 逻辑尺寸':'560 × 640 逻辑尺寸';
  });
  $('theme').addEventListener('change',event=>document.documentElement.dataset.theme=event.target.value);
  $('density').addEventListener('change',event=>{saveReading();state.long=event.target.value==='long';render();});
  render();
})();
