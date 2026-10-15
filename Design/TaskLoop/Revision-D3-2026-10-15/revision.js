/* D3 offline product design. No commands, agent calls or application state changes. */
(()=>{
'use strict';
const E=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const icon={down:'m5 6 3 3 3-3',doc:'M4 2h5l3 3v9H4z M9 2v4h3 M6 9h4 M6 11h4',code:'m5 5-3 3 3 3 m6-6 3 3-3 3 M9 3 7 13',check:'m3 8 3 3 7-7',more:'M3 8h.01 M8 8h.01 M13 8h.01',expand:'M6 2H2v4 M10 2h4v4 M2 10v4h4 M14 10v4h-4',terminal:'m3 4 4 4-4 4 M9 12h4',warning:'m8 2 7 12H1z M8 6v3 M8 11h.01',arrow:'M2 8h12 m-4-4 4 4-4 4',report:'M2 2h12v12H2z M8 2v12 M4 5h2 M10 5h2 M4 8h2 M10 8h2',back:'M14 8H2 m4-4-4 4 4 4'};
const I=n=>`<svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="${icon[n]||icon.doc}"/></svg>`;
const B=(label,id='',variant='',cls='')=>`<button class="btn ${cls}" ${id?`data-go="${id}" data-variant="${E(variant)}"`:'data-toast="这是设计示意，不执行实际操作。"'}>${label}</button>`;
const T=(label,toast,cls='')=>`<button class="btn ${cls}" data-toast="${E(toast)}">${label}</button>`;
const D1=(label,id)=>`<a class="btn text" href="../FullDesign-2026-10-15/index.html#${id}">${label}</a>`;
const note=(h,p)=>`<div class="overview-note"><strong>${h}</strong>${p}</div>`;
const frameTile=(name,kind,r,body,extra='')=>`<article class="tile overview-tile ${extra}" aria-label="${E(name)}" style="left:${r[0]}px;top:${r[1]}px;width:${r[2]}px;height:${r[3]}px"><header class="tile-title">${I(kind==='Agent'?'terminal':kind==='Doc'?'doc':kind==='改动'?'code':'check')}<span>${name}</span><span class="kind">${kind}</span><span class="tile-actions"><button class="glyph" aria-label="更多操作" data-toast="通用 Tile 操作沿用现有设计。">${I('more')}</button></span></header>${body}</article>`;
const app=(body,{blank=false,caption='行端口属于稳定步骤；线只表达归属。'}={})=>`<div class="app-window"><header class="app-titlebar"><span class="traffic"><i></i><i></i><i></i></span><button class="room-pill" data-go="S01">Mosaic ${I('down')}</button><span class="room-path">Developer / Mosaic</span><span class="spacer"></span><span class="window-mode">设计场景</span></header><div class="canvas ${blank?'blank':''}"><svg class="circuit" viewBox="0 0 1320 814" aria-hidden="true"></svg>${body}<span class="canvas-caption">${caption}</span><span class="zoom-pill">100%</span></div></div>`;
const ids={model:'guidance-model',canvas:'canvas-empty-state',observe:'creation-observation',keyboard:'keyboard-layout',final:'final-regression',scope:'scope-boundary'};
const judge={gap:'人工观察未完成',unverified:'当前改动尚未验证',watching:'观察未完成',accepted:'已接受',pinned:'已接受 · 已钉住',recheck:'原记录待核对',regression:'回归待核对',removed:'已接受 · 已移出',history:'历史记录 · 不作为尝试 2 的通过'};
const limitToast='同一决定：带限制接受尝试 1、计划 v1、代码版本 A 的步骤报告。限制：创建后隐藏引导仍待观察。不开始下一步，不另发许可。';
const insertBanner='<strong>计划 v2 已采用 · 保持暂停</strong><br>原步骤未用完的实施许可已撤销。当前步骤仍是「接入画布空态」。新插入的步骤未开始。';
const removeBanner='<strong>计划 v2 已采用 · 保持暂停</strong><br>「检查键盘与布局」已移出当前计划，留在下方历史行。当前步骤仍是「接入画布空态」。移出不恢复实施许可。';
const plan1=[{id:ids.model,n:1,name:'定义空房间引导',state:judge.accepted},{id:ids.canvas,n:2,name:'接入画布空态',state:judge.gap},{id:ids.observe,n:3,name:'核对创建与隐藏',state:'未开始'},{id:ids.keyboard,n:4,name:'检查键盘与布局',state:'未开始'},{id:ids.final,n:5,name:'完成整体回归',state:'未开始'}];
const plan2=[plan1[0],{id:ids.scope,n:2,name:'补充房间恢复边界',state:'未开始',mark:'本版新增'},...plan1.slice(1).map(s=>({...s,n:s.n+1,state:s.id===ids.canvas?judge.recheck:s.state}))];
const planRemoved=[plan1[0],plan1[1],plan1[2],{...plan1[4],n:4}];
let current={id:'S01',variant:'合并产出（推荐）'};
function source(r=[24,246,230,294],paused=false){if(r[3]<240)return frameTile('Grok','Agent',r,`<div class="compact-source-body"><p>当前工作已有记录，等待核对。</p></div><div class="compact-source-mode"><strong>Task Loop</strong><span>· 空房间引导</span></div>`,'source-node');return frameTile('Grok','Agent',r,`<div class="compact-source-body"><div><span class="meta">你</span><p style="margin-top:6px">为空房间增加清楚的开始引导。</p></div><div><span class="meta">Grok</span><p style="margin-top:6px">${paused?'计划已更新，当前保持暂停。':'当前工作已有记录，等待进一步核对。'}</p></div></div><div class="compact-source-mode"><strong>Task Loop</strong><span>· 空房间引导</span>${I('down')}</div>`,'source-node');}
function row(s,{connected=[],active=ids.canvas,pinned=[],removed=[]}={}){const has=connected.includes(s.id);const marks=[];if(s.mark)marks.push(s.mark);if(pinned.includes(s.id))marks.push('已钉住');if(removed.includes(s.id))marks.push('已移出');const label=marks.length?`${s.state} · ${marks.join(' · ')}`:s.state;const num=E(String(s.n));return `<button class="structural-row ${s.id===active?'current':''} ${pinned.includes(s.id)?'pinned':''} ${has?'connected':''}" data-step-id="${s.id}" ${has?`data-reveal-step="${s.id}"`:`data-toast="步骤 ${num}：${E(s.name)}。这里查看计划，不开始实施。"`} aria-label="步骤 ${num} ${E(s.name)}，${E(label)}"><span class="num">${num}</span><span class="row-name">${E(s.name)}</span><span class="row-state">${E(label)}</span>${has?'<span class="port" aria-hidden="true"></span>':''}</button>`;}
function decisionStrip(){return `<div class="decision-strip"><div><strong>带限制接受</strong><span>尝试 1 · 计划 v1 · 代码版本 A</span><p>限制：创建后隐藏引导仍待观察。接受后停在这一步。</p></div>${T('带限制接受',limitToast)}</div>`;}
function goal({r=[316,116,324,552],connected=[ids.canvas],pinned=[],removed=[],version=1,long=false,folded=false,active=ids.canvas,status=`第 2 / 5 步 · ${judge.gap}`,overrides={},history=[],banner='',decision=false,decisionLink=false,plan,planLabel}={}){
 let box=r.slice();
 if(version===2&&r[3]===552){box[1]=88;box[3]=700;}
 const steps=plan||(version===2?plan2:plan1);
 let rows='';
 if(!folded){
  if(long){rows=`<div class="structure-section-label">展开在画布中的步骤</div>${row({...plan1[1],state:judge.accepted},{connected,active,pinned,removed})}<div class="structure-gap">··· 步骤 3–6 已收起 · 记录仍在完整计划中</div>${row({id:ids.final,n:7,name:'完成整体回归',state:judge.regression},{connected,active,pinned,removed})}<div class="structure-gap">··· 其余步骤在完整计划中</div>`;}
  else rows=steps.map(s=>row({...s,state:overrides[s.id]||s.state},{connected,active,pinned,removed})).join('');
  if(history.length)rows+=`<div class="structure-section-label">已移出当前计划</div>${history.map(s=>row(s,{connected,active,pinned,removed})).join('')}`;
 }
 const links=`<div style="margin-top:10px">${B(folded?'展开当前与历史':long?'收起全部产出':'查看完整计划',folded||long?'S05':'',folded?'保留展开步骤':'全部收起','text')}${decisionLink?B('这一步的决定','S07','带限制接受','text'):''}</div>`;
 const body=`${banner?`<div class="plan-change">${banner}</div>`:''}<div class="goal-structure"><h2 class="goal-heading">空房间引导</h2><p class="goal-lead">解释新建房间的空态，并给出开始工作的入口。</p><div class="goal-state"><span class="state-dot accent"></span>${status}</div><div class="structural-steps">${folded?`<div class="structure-section-label">全部产出已收起 · 记录与执行状态保留</div>`:rows}</div><div class="structure-note">${folded?'展开后恢复原位置与阅读版本。':long?'正文与完整计划另行阅读，这些步骤行保持可见。':'未开始步骤没有预建的产出 Tile。'}${links}</div>${decision?decisionStrip():''}</div><footer class="report-footer"><span class="meta">${planLabel||(version===2?'计划 v2 · 原记录来自 v1':'计划 v1')}</span>${D1('阅读目标','F06')}</footer>`;
 return frameTile('目标','Doc',box,body,'goal-node');
}
function info(id,attempt=1){
 if(id===ids.model)return {name:'定义空房间引导',n:1,attempt:1,codeLabel:'代码版本 A',judgment:judge.accepted,intent:'定义普通空房间的显示条件，保留 Lobby 的原有行为。',files:['RoomEmptyGuidance.swift','RoomEmptyGuidanceTests.swift'],adds:42,dels:6,diff:[{t:'add',ln:'12',s:'struct RoomEmptyGuidance: View'},{t:'add',ln:'16',s:'var showsCreate: Bool'}],checks:[{name:'空房间显示引导',detail:'4 / 4'},{name:'Lobby 保持原内容',detail:'已观察'}],explain:'结果已由用户接受。'};
 if(id===ids.keyboard)return {name:'检查键盘与布局',n:4,attempt:1,codeLabel:'代码版本 A',judgment:judge.removed,intent:'核对焦点移动与窗口变窄时，引导不挡住创建入口。',files:['CanvasGuidanceTests.swift'],adds:11,dels:2,diff:[{t:'add',ln:'30',s:'func testFocusReachesCreate()'}],checks:[{name:'键盘焦点到达创建入口',detail:'已观察'}],explain:'这是已移出步骤自己的记录。'};
 if(id===ids.final)return {name:'完成整体回归',n:5,attempt:1,codeLabel:'代码版本 C',judgment:judge.regression,intent:'核对普通空房间、Lobby 与已有内容房间的完整行为。',files:['RoomEmptyGuidanceTests.swift','CanvasGuidanceTests.swift'],adds:28,dels:4,diff:[{t:'add',ln:'70',s:'func testOccupiedRoomStaysQuiet()'}],checks:[{name:'普通空房间仍显示引导',detail:'testOccupiedRoomStaysQuiet'},{name:'已有内容房间不显示引导',detail:'待核对',pending:true}],explain:'回归检查只属于这一步，不复用前面步骤的通过记录。'};
 if(id===ids.observe)return {name:'核对创建与隐藏',n:3,attempt:1,codeLabel:'调查记录',judgment:judge.watching,investigation:true,intent:'实际创建 Note，观察引导是否消失，再核对房间恢复为空时的行为。',files:[],adds:0,dels:0,diff:[],checks:[{name:'创建 Note 后，普通空房间引导消失。',detail:'已观察'},{name:'删除最后一个 Tile 后是否恢复',detail:'仍待观察',pending:true}],explain:'本次调查没有文件改动。只展示已有证据，不留空的改动栏。'};
 if(id===ids.canvas&&attempt===2)return {name:'接入画布空态',n:2,attempt:2,codeLabel:'改动版本 B',judgment:judge.unverified,stale:true,intent:'补上工作区数量为 0 的条件，避免多个工作区时误显示引导。',files:['CanvasWorkspaceViewController.swift'],adds:17,dels:3,diff:[{t:'del',ln:'52',s:'return nodeCount == 0'},{t:'add',ln:'52',s:'return nodeCount == 0'},{t:'add',ln:'53',s:'    && workspaceCount == 0'}],checks:[],prior:'尝试 1 对代码版本 A：空态条件 6 / 6，人工观察未完成。那份记录不作为版本 B 的通过证据。',explain:'尝试 2 的检查还没有结果。'};
 return {name:'接入画布空态',n:2,attempt:1,codeLabel:'代码版本 A',judgment:judge.gap,intent:'将引导接入画布空态刷新，复用已有的创建入口。',files:['CanvasWorkspaceViewController.swift','RoomEmptyGuidance.swift','RoomEmptyGuidanceTests.swift'],adds:86,dels:14,diff:[{t:'del',ln:'48',s:'return isLobby && nodeCount == 0'},{t:'add',ln:'48',s:'return !isLobby'},{t:'add',ln:'49',s:'    && nodeCount == 0'}],checks:[{name:'空态条件测试',detail:'6 / 6'},{name:'创建后隐藏引导',detail:'人工待核对',pending:true}],explain:'自动检查通过；人工观察尚未完成。'};
}
function diffBlock(data,{vertical=false}={}){if(!data.diff.length)return '';if(vertical)return `<details class="disclosure"><summary>展开 diff · ${E(data.files[0]||'记录')}</summary><div class="mono">${data.diff.map(l=>E(l.s)).join('<br>')}</div></details>`;return `<div class="diff-file"><header>${E(data.files[0]||'记录')} <span class="spacer"></span>+${data.adds} −${data.dels}</header><div class="diff-lines">${data.diff.map(l=>`<div class="diff-row ${l.t}"><span class="ln">${l.ln}</span><span class="sign">${l.t==='del'?'−':'+'}</span><span class="code-text">${E(l.s)}</span></div>`).join('')}</div></div><p class="state-explanation">真实 diff 按行为分组；文件与行号保留。示例内容用于设计。</p>`;}
function checkLines(checks){return checks.map(c=>`<div class="evidence-line"><span class="${c.pending?'muted':'good'}">${I(c.pending?'more':'check')}</span><span>${E(c.name)}</span><span class="mono">${E(c.detail)}</span></div>`).join('');}
function changePane(data,{dense=false,read=false,vertical=false}={}){
 const open=data.stale?B('阅读改动','S03','阅读尝试 2','text'):B('阅读改动','S02','只读改动','text');
 const staleNote=data.stale?'<p class="state-explanation">这一区是尝试 2 的改动。验证尚未产生，不显示尝试 1 的通过。</p>':'';
 const added=data.diff.filter(l=>l.t==='add');
 const signature=!read&&data.stale&&added.length?`<div class="diff-row add"><span class="sign">+</span><span class="code-text">${E(added.at(-1).s.trim())}</span></div>`:'';
 return `<section class="report-pane change-pane" aria-label="改动区"><h3>${I('code')} 改动 <span class="pane-count">${data.files.length} 个文件</span></h3>${data.stale?'<div class="pane-version">当前尝试 2 · 改动版本 B</div>':''}<p class="intent-copy">${E(data.intent)}</p>${!dense&&data.files.length?`<div class="report-files">${data.files.map(f=>`<span>${E(f)}</span>`).join('')}</div>`:''}<div class="report-diff-stat"><span class="good">+${data.adds}</span><span class="bad">−${data.dels}</span></div>${staleNote}${signature}${read?diffBlock(data,{vertical}):''}${!read&&!dense?open:''}</section>`;
}
function verifyPane(data,{dense=false,read=false,history=false,old=false}={}){
 if(data.investigation)return `<section class="report-pane verification-pane" aria-label="调查证据区"><h3>${I('check')} 调查证据 <span class="pane-count">${data.checks.length} 条记录</span></h3><p class="intent-copy">${E(data.intent)}</p>${checkLines(data.checks)}<p class="state-explanation">${E(data.explain)}</p>${D1('阅读原始观察','F10')}</section>`;
 if(data.stale)return `<section class="report-pane verification-pane" aria-label="验证区"><h3>${I('check')} 验证 <span class="pane-count">对应当前改动</span></h3><div class="missing-evidence"><strong>版本 B 尚无验证结果</strong>当前尝试 2 的检查还没有结果。</div><p class="state-explanation">${E(data.prior)}</p>${B('查看尝试 1 的完整记录','S03','尝试 1 历史','text')}</section>`;
 const observe=!old&&!history&&data.checks.some(c=>c.pending)?T('记录人工观察','保存这一次观察。不接受步骤报告，也不开始下一步。','text'):'';
 return `<section class="report-pane verification-pane" aria-label="验证区"><h3>${I('check')} 验证 <span class="pane-count">约定内</span></h3>${checkLines(data.checks)}${!dense?`<p class="state-explanation">${E(data.explain)}</p>`:''}${read&&!history?`<details class="check-details"><summary>查看命令与原始输出</summary><pre class="log">${E(data.files.at(-1)||'check')}\n${data.checks.map(c=>`${c.name}: ${c.detail}`).join('\n')}</pre></details>`:''}${observe}</section>`;
}
function report({id=ids.canvas,r=[724,302,572,352],dense=false,read=false,vertical=false,single='',stale=false,old=false,renumber=false,attempt=1,history=false,judgment='',displayNumber,align=false,selected=false,decision=false,banner='',readScope=''}={}){
 const data=info(id,stale?2:attempt),investigation=!!data.investigation,n=displayNumber??(renumber?data.n+1:data.n);
 let shown=history?{...data,stale:false}:data;
 if(old&&shown.checks.some(c=>c.pending))shown={...shown,checks:shown.checks.map(c=>c.pending?{...c,pending:false,detail:'已观察'}:c),explain:'结果已由用户接受。'};
 const judgeText=judgment||shown.judgment,warn=/尚未验证|待核对|不作为/.test(judgeText);
 const indexLabel=typeof n==='number'?String(n).padStart(2,'0'):String(n);
 let cls=`step-report ${dense?'dense':''} ${read?'report-reading':''} ${vertical?'vertical':''} ${single||investigation?'single':''} ${selected?'selected':''}`;
 const title=`<header class="tile-title">${I('report')}<span class="report-index">${E(indexLabel)}</span><span class="report-name">${E(data.name)}</span><span class="tile-actions"><button class="glyph" aria-label="展开步骤阅读" data-go="${readScope==='attempt2'?'S03':'S02'}" data-variant="${readScope==='attempt2'?'阅读尝试 2':''}">${I('expand')}</button><button class="glyph" aria-label="更多步骤操作" data-toast="查看、引用、钉住和收起作用于这一步；不改变执行许可。">${I('more')}</button></span></header>`;
 const context=`<div class="report-context"><button class="version-chip" data-toast="切换尝试时同时切换对应改动与证据，不自动取两边最新记录。">尝试 ${data.attempt} ${I('down')}</button><span>${E(data.codeLabel)}</span><span class="report-state ${warn?'warn':''}">${E(judgeText)}</span></div>`;
 let panes=single==='验证'||investigation?verifyPane(shown,{dense,read,history,old}):single==='改动'?changePane(shown,{dense,read,vertical}):changePane(shown,{dense,read,vertical})+verifyPane(shown,{dense,read,history,old});
 let toolbar='';
 if(read&&readScope==='attempt2')toolbar=`<div class="reading-toolbar"><span>空房间引导 / 步骤 2 · 尝试 2</span><span class="spacer"></span><div class="view-options">${[['总览','新尝试尚未验证'],['改动','阅读尝试 2'],['验证','尝试 2 尚无验证']].map(([name,variant])=>B(name,'S03',variant,`${(single==='改动'&&name==='改动')||(single==='验证'&&name==='验证')?'chosen':''}`)).join('')}</div></div>`;
 else if(read&&readScope==='history')toolbar=`<div class="reading-toolbar"><span>正在查看尝试 1</span><span class="spacer"></span>${B('回到尝试 2','S03','新尝试尚未验证','text')}</div>`;
 else if(read)toolbar=`<div class="reading-toolbar"><span>空房间引导 / 步骤 ${E(String(n))}</span><span class="spacer"></span><div class="view-options">${['总览','改动','验证'].map((name,i)=>B(name,'S02',['左右分栏','只读改动','只读验证'][i],`${(single||'总览')===name?'chosen':''}`)).join('')}</div></div>`;
 const banners=[history?'正在查看尝试 1 · 计划 v1 · 代码版本 A。当前尝试是 2，此页不改变当前版本。':'',renumber?'现在排在第 3 步。记录仍是计划 v1 的第 2 步、尝试 1、代码版本 A。沿用记录只是核对，不恢复写代码的许可。':'',banner].filter(Boolean);
 const bannerHtml=banners.map(t=>`<div class="plan-change">${E(t)}</div>`).join('');
 const foot=stale?'旧验证保留在原尝试':renumber?'原记录：计划 v1 · 步骤 2 · 尝试 1':history?'此页是历史尝试，不接受、不推进':old?'已接受的历史记录':'改动与检查分别记录状态';
 const footer=`<footer class="report-footer"><span class="meta">${foot}</span><span class="footer-actions">${read?B('回到目标','S01','','text'):B('阅读步骤',readScope==='attempt2'?'S03':'S02',readScope==='attempt2'?'阅读尝试 2':'','text')}</span></footer>`;
 return `<article class="tile ${cls}" aria-label="步骤 ${E(String(n))} ${E(data.name)}" data-report-step="${id}" ${align?'data-align-row="true"':''} ${selected?'data-trace="true"':''} style="left:${r[0]}px;top:${r[1]}px;width:${r[2]}px;height:${r[3]}px">${title}${context}${bannerHtml}${toolbar}<div class="report-body">${panes}</div>${decision?decisionStrip():''}${footer}</article>`;
}
function overview(v){
 const pinned=v==='钉住历史',separate=v==='两张产出作对照';
 const lead=separate?note('对照：同一行端口仍分成两张 Tile','这是被比较的布局。推荐稿是一张步骤产出，元信息只出现一次。'):note('一条步骤行，连接一份步骤产出','改动与验证共享阅读上下文，分别保留各自的记录与判断。');
 let body=lead+source()+goal({connected:pinned?[ids.model,ids.canvas]:[ids.canvas],pinned:pinned?[ids.model]:[],decisionLink:true});
 if(pinned)body+=`<div class="candidate-label" style="left:724px;top:76px">步骤 1 · 钉住阅读</div>${report({id:ids.model,r:[724,102,572,244],old:true,dense:true,judgment:judge.pinned})}<div class="candidate-label" style="left:724px;top:400px">步骤 2 · 当前</div>${report({r:[724,426,572,294],dense:true,judgment:judge.gap})}`;
 else if(separate)body+=`<div class="mini-compare-label">对照：同一行端口，仍分为两张 Tile。</div>${frameTile('步骤 2 · 改动','改动',[790,132,506,210],`<div class="tile-scroll"><h3 class="leaf-title">接入画布空态</h3><p class="leaf-copy">将引导接入画布空态刷新，复用已有创建入口。</p><span class="meta">尝试 1 · 代码版本 A · +86 −14</span></div>`,'split-record change-record')}${frameTile('步骤 2 · 验证','验证',[790,430,506,236],`<div class="tile-scroll"><h3 class="leaf-title">${judge.gap}</h3><p class="leaf-copy">空态条件 6 / 6 · 创建后隐藏尚待观察</p><span class="meta">尝试 1 · 代码版本 A</span></div>`,'split-record verification-record')}`;
 else body+=report({align:true,judgment:judge.gap});
 return app(body,{caption:'只有已展开、且有真实记录的步骤出线。未开始步骤不生成空卡片。'});
}
function reading(v){
 const vertical=v==='窄卡上下',single=v==='只读改动'?'改动':v==='只读验证'?'验证':'';
 let body=report({r:vertical?[404,90,512,654]:[36,44,1248,714],read:true,vertical,single,judgment:judge.gap});
 if(vertical)body+=`<div class="detached-note" style="left:38px;top:120px;width:300px"><strong>窄卡改为上下排列</strong>全卡顶部始终显示「${judge.gap}」，不会因为验证区在下方就误认为已经完成。完整 diff 按需展开。<div style="margin-top:12px">${B('切换宽阅读','S02','左右分栏','text')}</div></div>`;
 return app(body,{blank:true,caption:'分栏与上下排列是同一容器的阅读布局；字体保持原阅读尺度。'});
}
function records(v){
 if(v==='阅读尝试 2'||v==='尝试 2 尚无验证'){const focus=v==='阅读尝试 2'?'改动':'验证';return app(report({r:[36,44,1248,714],read:true,single:focus,stale:true,judgment:judge.unverified,readScope:'attempt2'}),{blank:true,caption:'从尝试 2 打开阅读，仍停在尝试 2。验证尚未产生，不显示尝试 1 的通过。'});}
 if(v==='尝试 1 历史')return app(report({r:[36,44,1248,714],read:true,history:true,judgment:judge.history,readScope:'history'}),{blank:true,caption:'查看尝试 1 时标明这是历史。当前尝试仍是 2。'});
 const investigation=v==='只有调查证据',id=investigation?ids.observe:ids.canvas;
 const status=investigation?`第 3 / 5 步 · ${judge.watching}`:`第 2 / 5 步 · ${judge.unverified}`;
 const overrides=investigation?{[ids.canvas]:judge.accepted,[ids.observe]:judge.watching}:{[ids.canvas]:judge.unverified};
 return app(note(investigation?'步骤 2 已接受，当前是步骤 3 的调查':'同一步骤，不代表相同的代码版本',investigation?'步骤 3 已有调查记录。步骤 2 标为已接受。':'新尝试还没有检查结果时，目标与产出卡都写「当前改动尚未验证」。')+source()+goal({connected:[id],active:id,status,overrides})+report({id,r:[724,240,572,420],align:true,stale:!investigation,judgment:investigation?judge.watching:judge.unverified}),{caption:'共享的是步骤上下文；diff、检查、适用版本、接受决定与许可各自保留。'});
}
function replan(v){
 const revised=v==='v2 插入并重排',removed=v==='移出当前计划';
 if(removed)return app(note('移出的步骤留在历史行','当前计划不再给它编号。线从这条历史行出来，不改接到新的第 4 步。')+source([24,246,230,220],true)+goal({r:[300,72,360,720],plan:planRemoved,history:[{id:ids.keyboard,n:'原 4',name:'检查键盘与布局',state:judge.accepted}],removed:[ids.keyboard],connected:[ids.canvas,ids.keyboard],status:`第 2 / 4 步 · ${judge.gap}`,banner:removeBanner,planLabel:'计划 v2'})+report({r:[690,78,590,250],dense:true,judgment:judge.gap})+report({id:ids.keyboard,r:[690,348,590,300],dense:true,judgment:judge.removed,displayNumber:'原 4',banner:'已不在计划 v2。记录保留在原步骤，不借当前第 4 步出线。'}),{caption:'历史行保留原身份。用户摆放的产出不因为移出而被重新编号。'});
 return app(note('重排跟随步骤身份，记录不按编号换绑','从第 2 步变为第 3 步时，线跟随原步骤的新行位置；产出仍保留原记录版本。')+source(undefined,revised)+goal({version:revised?2:1,banner:revised?insertBanner:'',status:revised?`第 3 / 6 步 · ${judge.recheck}`:`第 2 / 5 步 · ${judge.gap}`})+report({r:[724,200,572,revised?460:352],renumber:revised,judgment:revised?judge.recheck:judge.gap}),{caption:'插入不重排用户摆放的产出 Tile。沿用记录只是核对，不恢复写代码的许可。'});
}
function longPlan(v){
 const folded=v==='全部收起';
 let body=note('展开的产出，始终有对应步骤行','长计划或正文滚动时，当前与钉住步骤保留在结构化导航区，完整计划另行阅读。')+source()+goal({long:true,folded,connected:folded?[]:[ids.canvas,ids.final],pinned:[ids.canvas],active:ids.final,status:`第 7 / 12 步 · ${judge.regression}`});
 if(!folded)body+=`<div class="candidate-label" style="left:724px;top:76px">步骤 2 · 已接受 · 已钉住</div>${report({r:[724,102,572,244],dense:true,old:true,judgment:judge.pinned})}<div class="candidate-label" style="left:724px;top:400px">步骤 7 · 当前</div>${report({id:ids.final,r:[724,426,572,294],dense:true,displayNumber:7,judgment:judge.regression})}`;
 return app(body,{caption:'收起步骤支路只隐藏展示；阅读版本、位置与执行状态保留。不会借别的行作出口。'});
}
function freePlacement(){
 return app(note('拖到目标左侧，仍回到同一条步骤行','改变位置不会改变所属步骤。走线绕到标题栏，保留清楚的行端口。')+source([24,542,230,180])+goal({r:[894,116,334,552]})+report({r:[272,110,552,356],selected:true,judgment:judge.gap})+`<div class="detached-note" style="left:340px;top:544px;width:444px"><strong>当前步骤与阅读位置分别记录</strong>这张产出依然属于「接入画布空态」，判断仍是「${judge.gap}」。线不能拖到其他步骤上换绑，也不把邻近位置当作执行顺序。</div>`,{caption:'只移动这一枚 Tile；不自动整理其他产出，也不改变实施许可。'});
}
function decisionScene(v){
 if(v==='阅读页同一入口')return app(report({r:[36,44,1248,714],read:true,decision:true,judgment:judge.gap}),{blank:true,caption:'阅读页露出的带限制接受，与目标上的是同一决定，不另发许可。'});
 return app(note('决定只有一份','目标与步骤产出可以露出同一个入口。接受的是这一次步骤报告，不是单独的改动或单独的检查。')+source()+goal({r:[280,72,390,720],decision:true,status:`第 2 / 5 步 · ${judge.gap}`})+report({r:[700,120,580,520],decision:true,align:true,judgment:judge.gap}),{caption:'人工观察未完成时，带限制接受停在这一步，不把它写成已经通过。'});
}
const frames=[
 {id:'S01',group:'空间结构',title:'步骤行出线 + 组合产出',purpose:'对比单步双卡与组合卡；只展开当前步骤，历史可钉住。',variants:['合并产出（推荐）','钉住历史','两张产出作对照'],render:overview,notes:['推荐稿用行端口和一张步骤产出。对照稿仍是两张 Tile，说明文案只描述那一稿。','钉住写成「已接受 · 已钉住」。展示标记不替换记录状态。','目标写「第 2 / 5 步 · 人工观察未完成」，产出卡使用同一句判断。'],actions:[['钉住历史','保留步骤 1 和当前步骤 2；各自从自己的行尾出线。'],['这一步的决定','打开 S07。决定不放在这张总览的主按钮上。'],['两张产出作对照','保留相同步骤身份，比较卡片数量与重复信息。']]},
 {id:'S02',group:'组合阅读',title:'宽时左右，窄时上下',purpose:'总览只放摘要；完整阅读允许并排、上下或单区聚焦。',variants:['左右分栏','窄卡上下','只读改动','只读验证'],render:reading,notes:['这里阅读的是尝试 1。尝试 2 的阅读留在 S03，避免打开后掉回尝试 1。','总览、改动、验证只是同一张步骤 Tile 的阅读视图，选择不改变结果或执行。','窄卡顶部保持「人工观察未完成」，不因为验证区在下方就显示完成。'],actions:[['总览 / 改动 / 验证','切换阅读焦点；步骤与尝试上下文一致。'],['记录人工观察','保存观察事实。不接受步骤报告，也不开始下一步。']]},
 {id:'S03',group:'组合阅读',title:'合并外壳，保留证据边界',purpose:'当前改动尚无结果，或调查已开始而前一步已经接受。',variants:['新尝试尚未验证','阅读尝试 2','尝试 2 尚无验证','尝试 1 历史','只有调查证据'],render:records,notes:['尝试 2 的改动不与尝试 1 的通过记录拼在一起。目标与产出卡都写「当前改动尚未验证」。','从尝试 2 阅读改动或验证，仍停在尝试 2。查看尝试 1 时标明历史，且不改变当前尝试。','步骤 3 已有调查记录时，步骤 2 标为已接受。调查不制造空的改动栏。'],actions:[['阅读尝试 2','打开这一次的改动或缺失的验证，不跳到尝试 1。'],['补修','原步骤 Tile 内新增尝试，不再生一套卡片。晚到检查归原尝试。']]},
 {id:'S04',group:'稳定关系',title:'计划重排，归属不换绑',purpose:'插入时当前步骤留在原身份；移出的步骤从自己的历史行出线。',variants:['v1 原计划','v2 插入并重排','移出当前计划'],render:replan,notes:['采用 v2 后保持暂停，原步骤未用完的实施许可撤销。当前步骤指针留在「接入画布空态」。','新插入的步骤是「未开始 · 本版新增」，不是新的当前步。沿用记录只是核对，不恢复写代码的许可。','移出当前计划的步骤留在历史行，保留原身份。线从那一行出来，不改接到新编号的另一步。'],actions:[['切换计划示例','插入只移动原步骤的行端口，不把新的第 2 步当成当前步。'],['移出当前计划','历史行保留「检查键盘与布局」。产出不借新的第 4 步出线。']]},
 {id:'S05',group:'稳定关系',title:'长计划与折叠',purpose:'展开或钉住的产出始终有可见步骤导航；全部收起则隐藏支路。',variants:['保留展开步骤','全部收起'],render:longPlan,notes:['钉住的步骤 2 显示「已接受 · 已钉住」。当前步骤 7 显示「回归待核对」，证据用这一步自己的回归检查。','收起的步骤 3–6 只表示展示被收起，记录仍在完整计划中。','用户全部收起后隐藏产出与线；记录、原位置和已打开的独立阅读页仍保留。'],actions:[['收起全部产出','仅改变画布展示，不暂停或继续执行。'],['展开当前与历史','恢复上次阅读版本和位置，不重新生成记录。']]},
 {id:'S06',group:'稳定关系',title:'自由拖动，仍由原步骤出线',purpose:'产出拖到目标左边后，线路绕回它的标题栏。',variants:['左侧摆放'],render:freePlacement,notes:['步骤行尾是明确归属位置，拖动产出不会改变这个身份。','关系线沿空白区域绕行，不穿目标正文；端点仍在产出标题栏。','Workspace 项目成员关系与 Task Loop 步骤归属继续分开，D2 的工作方式与统一接入入口不变。'],actions:[['移动产出','只移动几何，不改步骤、尝试或执行顺序。'],['开始与接受','决定见 S07。组合视图不因为换了位置而另发一份许可。']]},
 {id:'S07',group:'决定',title:'同一份步骤报告',purpose:'开始、接受与继续只有一份决定。带限制接受写明对象和缺口。',variants:['带限制接受','阅读页同一入口'],render:decisionScene,notes:['接受的是尝试 1、计划 v1、代码版本 A 的步骤报告。自动检查已通过，人工观察仍未完成。','带限制接受停在这一步，不开始步骤 3，也不把缺口写成通过。','目标与阅读页上的按钮是同一个入口。记录人工观察仍然不是接受。'],actions:[['带限制接受','写入这一份报告的接受和限制。不授予下一步的实施许可。'],['阅读页同一入口','宽阅读露出同一决定，不生成第二份许可。']]}
];
function rounded(p,r=14){let d=`M${p[0][0]} ${p[0][1]}`;for(let i=1;i<p.length-1;i++){const a=p[i-1],b=p[i],c=p[i+1],l1=Math.hypot(a[0]-b[0],a[1]-b[1]),l2=Math.hypot(c[0]-b[0],c[1]-b[1]);if(!l1||!l2)continue;const t=Math.min(r,l1/2,l2/2),x=[b[0]+(a[0]-b[0])*t/l1,b[1]+(a[1]-b[1])*t/l1],y=[b[0]+(c[0]-b[0])*t/l2,b[1]+(c[1]-b[1])*t/l2];d+=` L${x[0]} ${x[1]} Q${b[0]} ${b[1]} ${y[0]} ${y[1]}`;}return d+` L${p.at(-1)[0]} ${p.at(-1)[1]}`;}
function draw(){
 const canvas=document.querySelector('#stage .canvas');if(!canvas)return;
 const cr=canvas.getBoundingClientRect(),scale=cr.width/1320;
 const box=e=>{const r=e.getBoundingClientRect();return {x:(r.left-cr.left)/scale,y:(r.top-cr.top)/scale,w:r.width/scale,h:r.height/scale};};
 const g=document.querySelector('.goal-node'),s=document.querySelector('.source-node'),paths=[],traces=[],relations=[];
 if(!g){window.anchorReport=[];return;}const gb=box(g);
 if(s){const sb=box(s);paths.push([[sb.x+sb.w,sb.y+20],[gb.x-30,sb.y+20],[gb.x-30,gb.y+20],[gb.x,gb.y+20]]);}
 const add=(el,id,index=0)=>{
  const row=document.querySelector(`.structural-row[data-step-id="${id}"]`);if(!row)return;
  const rb=box(row),origin=[gb.x+gb.w,rb.y+rb.h/2];
  if(el.dataset.alignRow==='true'){const h=box(el).h;el.style.top=`${Math.max(104,Math.min(origin[1]-20,760-h))}px`;}
  const eb=box(el);let dest,path;
  if(eb.x>gb.x){dest=[eb.x,eb.y+20];const k=gb.x+gb.w+34+index*14;path=[origin,[k,origin[1]],[k,dest[1]],dest];}
  else{dest=[eb.x+eb.w,eb.y+20];path=[origin,[gb.x+gb.w+36,origin[1]],[gb.x+gb.w+36,84],[eb.x+eb.w+28,84],[eb.x+eb.w+28,dest[1]],dest];}
  paths.push(path);if(el.dataset.trace==='true')traces.push(path);
  relations.push({stepId:id,displayNumber:row.querySelector('.num').textContent,startY:origin[1],rowCenterY:rb.y+rb.h/2,endY:dest[1],title:el.getAttribute('aria-label')});
 };
 document.querySelectorAll('[data-report-step]').forEach((el,i)=>add(el,el.dataset.reportStep,i));
 document.querySelectorAll('.split-record').forEach((el,i)=>add(el,ids.canvas,i));
 const d=paths.map(p=>rounded(p)).join(' '),t=traces.map(p=>rounded(p)).join(' ');
 canvas.querySelector('.circuit').innerHTML=`<path class="knockout" d="${d}"/><path d="${d}"/>${t?`<path class="trace" d="${t}"/>`:''}`;window.anchorReport=relations;
}
function resize(){if(document.body.classList.contains('book-mode'))return;const v=document.querySelector('#stage-viewport'),scale=Math.min(1,v.clientWidth/1320);document.querySelector('#stage-scale').style.transform=`scale(${scale})`;v.style.height=`${860*scale}px`;draw();}
function show(id,variant='',{book=false}={}){
 const f=frames.find(f=>f.id===id)||frames[0];current={id:f.id,variant:f.variants.includes(variant)?variant:f.variants[0]||''};document.body.classList.toggle('book-mode',book);
 document.querySelector('#frame-title').textContent=f.title;document.querySelector('#frame-eyebrow').textContent=`D3 / ${f.group} / ${f.id}`;document.querySelector('#frame-purpose').textContent=f.purpose;document.querySelector('#page-index').textContent=`${frames.indexOf(f)+1} / ${frames.length}`;
 document.querySelector('#frame-variants').innerHTML=f.variants.map(v=>`<button aria-pressed="${v===current.variant}" data-go="${f.id}" data-variant="${E(v)}">${E(v)}</button>`).join('');
 document.querySelector('#stage').innerHTML=`<div class="book-label"><div class="book-top">Mosaic · Task Loop · D3 局部设计 · ${f.id}</div><h1>${E(f.title)} / ${E(current.variant)}</h1></div>${f.render(current.variant)}<div class="book-note">${E(f.purpose)} · 设计稿，不连接真实 Agent。</div>`;
 document.querySelector('#frame-notes').innerHTML=f.notes.map(n=>`<p class="note-line"><span class="dot"></span><span>${E(n)}</span></p>`).join('');document.querySelector('#frame-actions').innerHTML=f.actions.map(([a,b])=>`<div class="action-map"><span>${E(a)}</span><span>${E(b)}</span></div>`).join('');document.querySelectorAll('.nav-item').forEach(n=>n.classList.toggle('active',n.dataset.go===f.id));
 window.designState={...current};if(!book){history.replaceState(null,'','#'+f.id+(current.variant?'?state='+encodeURIComponent(current.variant):''));resize();}draw();return current;
}
document.querySelector('#frame-nav').innerHTML=[...new Set(frames.map(f=>f.group))].map(g=>`<section class="nav-group"><h2>${g}</h2>${frames.filter(f=>f.group===g).map(f=>`<button class="nav-item" data-go="${f.id}"><span class="frame-number">${f.id}</span><span>${E(f.title)}</span></button>`).join('')}</section>`).join('');
document.querySelector('#coverage-links').innerHTML=`<a class="d2-inline-link" href="../Revision-D2-2026-10-15/index.html#R07">D2 工作方式 ↗</a><a class="d2-inline-link" href="../Revision-D2-2026-10-15/index.html#R08">D2 统一准备 ↗</a><a class="d2-inline-link" href="../FullDesign-2026-10-15/index.html#F12">D1 接受与继续 ↗</a>`;
let timer;document.addEventListener('click',e=>{const go=e.target.closest('[data-go]'),toast=e.target.closest('[data-toast]'),reveal=e.target.closest('[data-reveal-step]');if(reveal){document.querySelectorAll('[data-report-step]').forEach(t=>{const selected=t.dataset.reportStep===reveal.dataset.revealStep;t.classList.toggle('selected',selected);if(selected)t.dataset.trace='true';else delete t.dataset.trace;});draw();}else if(go)show(go.dataset.go,go.dataset.variant||'',{book:document.body.classList.contains('book-mode')});else if(toast){const el=document.querySelector('#toast');el.textContent=toast.dataset.toast;el.hidden=false;clearTimeout(timer);timer=setTimeout(()=>el.hidden=true,3000);}});
function turn(n){const i=frames.findIndex(f=>f.id===current.id);show(frames[(i+n+frames.length)%frames.length].id);}document.querySelector('#prev').onclick=()=>turn(-1);document.querySelector('#next').onclick=()=>turn(1);document.querySelector('#theme-toggle').onclick=()=>{const t=document.documentElement.dataset.theme==='dark'?'light':'dark';document.documentElement.dataset.theme=t;document.querySelector('#theme-toggle').textContent=t==='dark'?'浅色外观':'深色外观';};
window.addEventListener('keydown',e=>{if(e.target.matches('textarea,input,select'))return;if(e.key==='ArrowLeft'){e.preventDefault();turn(-1);}if(e.key==='ArrowRight'){e.preventDefault();turn(1);}});new ResizeObserver(resize).observe(document.querySelector('#stage-viewport'));
window.MosaicDesign={frames:frames.map(({render,...f})=>f),show,capture:(id,v='')=>show(id,v,{book:true}),theme(t){document.documentElement.dataset.theme=t;return true;},state:()=>({...current}),anchors:()=>window.anchorReport||[]};const hash=location.hash.slice(1).split('?state=');show(hash[0]||'S01',decodeURIComponent(hash[1]||''));window.designReady=true;
})();
