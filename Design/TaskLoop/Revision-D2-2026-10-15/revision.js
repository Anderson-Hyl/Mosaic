/* Offline interaction design. No agent connection, command execution or application mutations. */
(()=>{
'use strict';
const E=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const icons={down:'m5 6 3 3 3-3',doc:'M4 2h5l3 3v9H4z M9 2v4h3 M6 9h4 M6 11h4',code:'m5 5-3 3 3 3 m6-6 3 3-3 3 M9 3 7 13',check:'m3 8 3 3 7-7',more:'M3 8h.01 M8 8h.01 M13 8h.01',expand:'M6 2H2v4 M10 2h4v4 M2 10v4h4 M14 10v4h-4',close:'m4 4 8 8 m0-8-8 8',terminal:'m3 4 4 4-4 4 M9 12h4',folder:'M2 4h5l2 2h5v7H2z',arrow:'M2 8h12 m-4-4 4 4-4 4',pause:'M5 3v10 M11 3v10',history:'M3 4a6 6 0 1 1-1 6 M2 2v4h4 M8 4v4l3 2',warning:'m8 2 7 12H1z M8 6v3 M8 11h.01',link:'m6 10 4-4 M6 5 8 3a3 3 0 0 1 4 4l-2 2 M10 11l-2 2a3 3 0 0 1-4-4l2-2',back:'M14 8H2 m4-4-4 4 4 4'};
const I=name=>`<svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="${icons[name]||icons.doc}"/></svg>`;
const B=(label,id='',variant='',cls='')=>`<button class="btn ${cls}" ${id?`data-go="${id}" data-variant="${E(variant)}"`:'data-toast="此处仅演示设计，不执行实际操作。"'}>${label}</button>`;
const L=(label,frame)=>`<a class="btn text" href="../FullDesign-2026-10-15/index.html#${frame}">${label}</a>`;
const footer=(note,actions)=>`<footer class="tile-footer"><span class="footer-note">${note}</span><span class="footer-actions">${actions}</span></footer>`;
const title=(name,kind='',selected=false)=>`<header class="tile-title">${I(kind==='Code'?'code':kind==='Verification'?'check':kind==='Agent'||kind==='Terminal'?'terminal':'doc')}<span>${name}</span><span class="kind">${kind}</span><span class="tile-actions"><button class="glyph" aria-label="展开阅读" data-toast="完整阅读设计沿用 D1；可通过下方阅读入口查看。">${I('expand')}</button><button class="glyph" aria-label="更多操作" data-toast="Tile 通用菜单沿用现有设计；这里不自动关闭来源。">${I('more')}</button></span></header>`;
const tile=(name,kind,rect,body,{cls='',foot='',sub=''}={})=>`<article class="tile ${cls}" aria-label="${name}" style="left:${rect[0]}px;top:${rect[1]}px;width:${rect[2]}px;height:${rect[3]}px">${title(name,kind,cls.includes('selected'))}${sub?`<div class="tile-subtitle">${sub}</div>`:''}${body}${foot}</article>`;
const scroll=(body,cls='')=>`<div class="tile-scroll ${cls}">${body}</div>`;
const note=(head,text)=>`<div class="overview-note"><strong>${head}</strong>${text}</div>`;
const caption=(x,y,text)=>`<div class="step-caption" style="left:${x}px;top:${y}px">${text}</div>`;
function rounded(points,radius=14){
 let d=`M${points[0][0]} ${points[0][1]}`;
 for(let i=1;i<points.length-1;i++){
  const a=points[i-1],b=points[i],c=points[i+1],l1=Math.hypot(a[0]-b[0],a[1]-b[1]),l2=Math.hypot(c[0]-b[0],c[1]-b[1]);
  const r=Math.min(radius,l1/2,l2/2),p=[b[0]+(a[0]-b[0])*r/l1,b[1]+(a[1]-b[1])*r/l1],q=[b[0]+(c[0]-b[0])*r/l2,b[1]+(c[1]-b[1])*r/l2];
  d+=` L${p[0]} ${p[1]} Q${b[0]} ${b[1]} ${q[0]} ${q[1]}`;
 }
 return d+` L${points.at(-1)[0]} ${points.at(-1)[1]}`;
}
function wires(paths,trace=[]){const d=paths.map(p=>rounded(p)).join(' '),t=trace.map(p=>rounded(p)).join(' ');return `<svg class="circuit" viewBox="0 0 1320 814" aria-hidden="true"><path class="knockout" d="${d}"/><path d="${d}"/>${t?`<path class="trace" d="${t}"/>`:''}</svg>`;}
const app=(body,{blank=false,attention='',caption:cap='关系线只表达来源与归属',zoom='100%'}={})=>`<div class="app-window"><header class="app-titlebar"><span class="traffic"><i></i><i></i><i></i></span><button class="room-pill" data-go="R01">Mosaic ${I('down')}</button><span class="room-path">Developer / Mosaic</span><span class="spacer"></span>${attention?`<span class="attention">${attention}</span>`:''}<span class="window-mode">设计场景</span></header><div class="canvas ${blank?'blank':''}">${body}<span class="canvas-caption">${cap}</span><span class="zoom-pill">${zoom}</span></div></div>`;
const request='现在创建一个新的 room 时，画布上内容是完全空白的，此时可以增加一些内容告知用户正在发生什么。';
const steps=['定义空房间引导','接入画布空态','核对创建与隐藏','检查键盘与布局','完成整体回归'];
let selectedAgent='Grok',desiredDraft=false,current={id:'R01',variant:'当前步骤'};
function composer({mode='Task Loop',target='空房间引导',status='',draft='',placeholder='',blocked=false,newGoal=false,menu=false,action='',go='',variant='',hint=''}={}){
 const ordinary=mode==='普通对话',label=ordinary?'普通对话':'Task Loop',targetText=ordinary?'':`<span class="mode-target">· ${E(target||'新目标')}</span>`;
 return `<div class="composer ${blocked?'blocked':''}"><div class="composer-context"><button class="mode-control ${ordinary?'':'active-mode'}" data-go="R07" ${blocked?'disabled':''} data-variant="${ordinary?'方式菜单':newGoal?'Task Loop 菜单':'目标菜单'}" aria-haspopup="menu">${label} ${targetText} ${I('down')}</button>${status?`<span class="mode-status">${E(status)}</span>`:''}</div><textarea aria-label="输入内容" ${blocked?'disabled':''} placeholder="${E(placeholder||(newGoal?'描述想实现的目标…':ordinary?'输入消息…':'补充需求、提问或反馈…'))}">${E(draft)}</textarea><div class="composer-bottom"><span class="composer-hint">${hint||(ordinary?'按 Agent 原有方式处理':newGoal?'先生成计划，确认后才实施':'讨论不会自动批准实施')}</span>${blocked?`<button class="btn" disabled>${action||'等待停止'}</button>`:B(action||(ordinary?'发送':newGoal?'生成计划':'发送'),go||(newGoal?'R07':''),variant||(newGoal?'规划中':''),'primary')}</div></div>`;
}
function message(by,body,{user=false,mode=''}={}){return `<div class="session-message ${user?'user':''}"><div class="message-by">${by}${mode?`<span class="message-mode">${mode}</span>`:''}</div>${body}</div>`;}
function source(rect=[36,238,302,418],{small=true,idle=false,ordinary=false,blocked=false,modeStatus='',banner='',draft='',issue=false}={}){
 const content=idle?`<div class="session-body"><div class="session-message"><div class="message-by">Grok · 会话已连接</div><p>${ordinary?'可以开始对话。':'下一条需求将先形成目标和计划。'}</p><p class="secondary">${ordinary?'工作方式可在输入区选择。':'确认计划后，再逐步实施和核对。'}</p></div></div>`:`<div class="session-body">${message('你',issue?'<p>第 2 步有问题：创建 Note 后，引导没有消失。</p>':'<p>为空房间增加清楚的开始引导。</p>',{user:true,mode:'Task Loop · 空房间引导'})}${message('Grok',issue?'<p>正在停止第 5 步，随后核对这条反馈与当前代码。</p>':'<p>第 2 步已完成，改动与检查已记录。等待你核对结果。</p>')}${small?'':`<button class="readonly-reference" data-go="R01">${I('doc')} 空房间引导<span class="row"><span>第 2 / 5 步 · 等待核对</span><span class="spacer"></span>${I('arrow')}</span></button>`}</div>`;
 return tile('Grok','Agent',rect,`${banner}${content}${composer({mode:ordinary?'普通对话':'Task Loop',target:idle?'新目标':'空房间引导',status:issue?'正在停止':modeStatus,draft,newGoal:idle&&!ordinary,blocked:blocked||issue,action:blocked||issue?'等待停止':'',hint:small?'':undefined})}`,{cls:`${small?'session-small':''} overview-tile`});
}
function goal(rect=[410,130,354,520],{collapsed=false,issue=false,all=false,compact=false,sourceGone=false}={}){
 let list=steps.map((s,i)=>`<button class="step-row ${!issue&&i===1?'current':''} ${issue&&i===1?'problem':''} ${issue&&i===4?'current':''}" data-go="${issue?'R03':'R01'}" data-variant="${issue?'影响范围':i===0?'展开历史':i===1?'当前步骤':i===2?'查看未开始步骤':i===3?'查看步骤4':'查看步骤5'}"><span class="step-index">${!issue&&i===0?'✓':i+1}</span><span>${s}</span><span class="step-meta">${issue?['已接受','有问题','待核对','独立保留','正在停止'][i]:['已接受', '待核对','未开始','未开始','未开始'][i]}</span></button>`).join('');
 let body=`<h2 class="goal-heading">空房间引导</h2><p class="goal-lead">让新建房间解释当前空态，并给出开始工作的入口。</p><div class="goal-state"><span class="state-dot ${sourceGone?'muted':issue?'warn':'accent'}"></span>${sourceGone?'来源已关闭 · 待重新接入核对':issue?'正在停止第 5 步，准备核对问题':'第 2 / 5 步 · 等待核对'}</div>`;
 if(!compact)body+=`<div class="step-list">${list}</div><p class="step-hint">${issue?'步骤 2 的问题可能影响步骤 3、5。':'未开始的步骤保留在计划中。'}</p>`;
 if(sourceGone)body+=`<p class="step-hint">原进度第 2 / 5 步 · 来自已关闭的 Grok 会话</p>`;
 body+=`<div class="goal-tools">${sourceGone?L('阅读历史记录','F16'):B(collapsed?'展开当前步骤':all?'只看当前步骤':'展开历史', 'R01',collapsed?'当前步骤':all?'当前步骤':'展开历史','text')}${!compact?`<span class="meta">${collapsed?'产出已收起':all?'显示 4 张产出':'显示 2 张产出'}</span>`:''}</div>`;
 return tile('目标','Doc',rect,scroll(body),{cls:`overview-tile ${compact?'compact-goal':''}`,foot:footer(sourceGone?'需要重新接入':issue?'后续派发已撤销':'计划 v1',sourceGone?B('重新接入','R11','','primary'):issue?B('查看影响','R03','影响范围'):L('阅读目标','F06'))});
}
function code(rect=[872,130,410,230],{step=2,old=false,short=false,selected=false}={}){
 const body=`<h3 class="leaf-title">${step===1?'定义普通空房间的引导条件':'接入空房间引导'}</h3>${!short?`<p class="leaf-copy">${step===1?'只在普通房间没有 Tile 和 Workspace 时显示。':'将引导接入画布空态刷新，复用现有创建入口。'}</p>`:''}<div class="leaf-summary"><span>${step===1?'2':'3'} 个文件</span><span class="mono">${step===1?'+42 −6':'+86 −14'}</span><span>${old?'已接受记录':'已记录'}</span></div>${!short?`<div class="leaf-links">${L('阅读改动','F08')}${B('引用反馈','R03','','text')}</div>`:''}`;
 return tile('改动','Code',rect,scroll(body),{cls:`overview-tile ${selected?'selected':''} ${short?'summary-leaf':''}`,sub:`步骤 ${step} · 尝试 1${old?' · 历史':''}`});
}
function verification(rect=[872,442,410,246],{step=2,old=false,short=false,issue=false,selected=false}={}){
 const body=`<h3 class="leaf-title">${issue?'第 2 步需要重新核对':old?'约定检查已通过':'自动检查通过，等待人工观察'}</h3>${!short?`<div class="evidence-line"><span class="${issue?'warn':'good'}">${I(issue?'warning':'check')}</span><span>${issue?'历史记录当时通过':'空态条件测试'}</span><span class="mono">${issue?'当前有反馈':'6 / 6'}</span></div><div class="evidence-line"><span class="${old?'good':'muted'}">${I(old?'check':'more')}</span><span>${issue?'创建 Note 后引导未消失':old?'组件快照核对':'创建 Tile 后引导消失'}</span><span class="mono">${old?'已核对':issue?'待调查':'人工待核对'}</span></div><div class="leaf-links">${L('阅读证据','F10')}${B(issue?'查看影响':'记录观察',issue?'R03':'',issue?'影响范围':'','text')}</div>`:`<p class="leaf-copy">约定检查 6 / 6 通过 · ${old?'已接受':'人工观察待完成'}</p>`}`;
 return tile('验证','Verification',rect,scroll(body),{cls:`overview-tile ${selected?'selected':''} ${short?'summary-leaf':''}`,sub:`步骤 ${step} · 尝试 1${old?' · 历史':''}`});
}
function overview(v='当前步骤',routing='bundle'){
 const collapsed=v==='收起产出',pinned=v==='钉住历史',all=v==='展开历史'||pinned,future=['查看未开始步骤','查看步骤4','查看步骤5'].includes(v),futureStep=v==='查看步骤4'?4:v==='查看步骤5'?5:3,focused=v==='聚焦验证';
 let p=[[[338,258],[374,258],[374,150],[410,150]]],trace=[];
 let body=note('从会话引出目标，从目标引出产出','默认展开当前步骤。历史仍在，未开始的步骤不会预先铺成 Tile。');
 body+=source()+goal(undefined,{collapsed,all});
 if(!collapsed){
  if(all){
   const ys=[94,242,438,586];
   p.push(...ys.map(y=>[[764,150],[818,150],[818,y+20],[872,y+20]]));
   body+=caption(872,64,`步骤 1 · 已接受 · ${pinned?'<span class="pin">已钉住阅读</span>':'由你展开'} ${B(pinned?'取消钉住':'钉住阅读','R01',pinned?'展开历史':'钉住历史','text')}`)+code([872,94,410,130],{step:1,old:true,short:true})+verification([872,242,410,140],{step:1,old:true,short:true});
   body+=caption(872,408,'步骤 2 · 当前')+code([872,438,410,130],{short:true})+verification([872,586,410,144],{short:true});
  }else{
   const paths=routing==='direct'?[[[764,146],[836,146],[836,150],[872,150]],[[764,162],[808,162],[808,462],[872,462]]]:[[[764,150],[872,150]],[[764,150],[818,150],[818,462],[872,462]]];
   p.push(...paths);if(focused)trace=[p[0],paths[1]];
   body+=caption(872,100,'步骤 2 · 当前')+code(undefined,{short:routing==='focus'});
   body+=verification(routing==='focus'?[872,442,410,138]:undefined,{short:routing==='focus',selected:focused});
  }
 }
 body=wires(p,trace)+body;
 body+=`<div class="canvas-toolbar">${B(collapsed?'展开当前':'收起产出','R01',collapsed?'当前步骤':'收起产出','quiet')}${B('适合窗口','','','quiet')}</div>`;
 if(future)body+=`<div class="sheet-backdrop"><section class="sheet" aria-label="未开始步骤详情"><header class="sheet-header"><h2>${futureStep===3?'步骤 3 · 核对创建与隐藏':futureStep===4?'步骤 4 · 检查键盘与布局':'步骤 5 · 完成整体回归'}</h2><span class="spacer"></span>${B('返回','R01','','quiet')}</header><div class="sheet-body"><p class="setup-lead">这一页只查看计划。第 2 步仍等待核对。</p><div class="inset-panel"><h3>要证明的行为</h3><p>${futureStep===3?'创建第一枚 Tile 或 Workspace 后，引导隐藏；重新变为空房间时恢复。':futureStep===4?'检查键盘入口、焦点顺序与窄窗口布局，保持原有创建快捷键。':'汇总约定检查，核对普通空房间、Lobby 与已有内容房间的完整行为。'}</p></div><p class="clear-note">此步骤尚未开始，没有预建的 Code 或 Verification。</p></div><footer class="sheet-footer"><span class="meta">查看步骤不授予实施许可。</span>${L('阅读完整计划','F06')}</footer></section></div>`;
 return app(body,{attention:'1 项等待',caption:focused?'选中验证时，只提亮 Doc 到这份产出的来源路径':'Code 与 Verification 都属于 Doc；共享线段没有额外节点'});
}
function problem(v){
 const impact=v==='影响范围';
 let p=[[[338,258],[374,258],[374,150],[410,150]],[[764,150],[816,150],[816,174],[872,174]],[[764,150],[816,150],[816,476],[872,476]]];
 let content=note('旧步骤出问题，当前工作先停止','画布揭示报告问题的步骤与在途工作，其余影响集中在目标中。')+source(undefined,{issue:true})+goal(undefined,{issue:true});
 content+=caption(872,124,'步骤 2 · 问题记录')+verification([872,154,410,232],{issue:true});
 content+=caption(872,426,'步骤 5 · 当前 · 最近一次已记录的改动')+tile('改动','Code',[872,456,410,220],`<div class="issue-strip"><strong>正在停止第 5 步</strong>后续派发已撤销，等待当前回合停止回执。</div>${scroll('<p class="leaf-copy">本次回归中的部分改动已记录。停止事实确认后，核对当前代码与受影响步骤。</p>')}`,{cls:'overview-tile',sub:'步骤 5 · 尝试 1 · 部分记录'});
 if(impact)content+=`<div class="sheet-backdrop"><section class="sheet wide" aria-label="问题影响范围"><header class="sheet-header"><h2>核对步骤 2 的反馈</h2><span class="spacer"></span>${B('返回','R03','','quiet')}</header><div class="sheet-body"><p class="setup-lead">创建 Note 后，引导仍留在画布中央。先确认事实与依赖，再决定补修。</p><div class="impact-list"><div><span>步骤 2</span><span>原记录当时通过；当前行为收到问题反馈。</span></div><div><span>步骤 3</span><span>依赖引导隐藏行为，待重新核对。</span></div><div><span>步骤 4</span><span>独立的键盘检查可保留，暂不展开。</span></div><div><span>步骤 5</span><span>正在停止，之后核对当前代码。</span></div></div><p class="clear-note">不回退到历史代码，也不让每份旧证据同时失效。</p></div><footer class="sheet-footer"><span class="meta">后续补修、接受与恢复沿用 D1。</span>${L('查看补修流程','F24')}</footer></section></div>`;
 return app(wires(p)+content,{caption:'问题提示留在节点与目标摘要；整条关系线不变为警告色'});
}
function multi(v){
 const gone=v==='来源已关闭';
 let paths=gone?[[[666,164],[728,164],[728,202],[796,202]],[[666,164],[728,164],[728,470],[796,470]]]:[[[332,268],[372,268],[372,134],[418,134]],[[332,268],[372,268],[372,592],[418,592]],[[752,134],[808,134],[808,168],[866,168]],[[752,134],[808,134],[808,460],[866,460]]];
 let content=note(gone?'关闭来源后，目标仍可阅读':'一个会话可以保留多个目标','选择另一张目标只改变阅读对象，不会新增一份并行实施许可。');
 if(gone){
  content+=goal([294,144,372,450],{sourceGone:true,compact:true});
  content+=code([796,182,450,212])+verification([796,450,450,220]);
  content+=`<div class="quiet-card" style="left:38px;top:180px;width:210px"><h2>来源已关闭</h2><p>保留目标及产出。移除空悬的来源线。</p><p class="note">恢复需要重新接入并核对当前目录和代码。</p></div>`;
 }else{
  content+=source([30,248,302,420]);
  content+=goal([418,114,334,368],{compact:true});
  content+=tile('目标','Doc',[418,572,334,150],scroll('<h3 class="goal-heading">清理临时快照</h3><div class="goal-state"><span class="state-dot"></span>已暂停 · 1 / 3 步</div><p class="step-hint">产出已收起 · 会话当前被上方目标占用</p>'),{cls:'overview-tile compact-goal'});
  content+=caption(866,118,'空房间引导 · 步骤 2')+code([866,148,416,218])+verification([866,440,416,238]);
 }
 return app(wires(paths)+content,{caption:gone?'Doc 成为根，来源信息保留在详情；重新绑定不恢复旧许可':'各目标有自己的分支；不同目标不共用产出细干'});
}
function free(v){
 const workspace=v==='与 Workspace 同屏';
 let p=workspace?[[[120,542],[14,542],[14,198],[30,198]],[[332,198],[374,198],[374,152],[418,152]],[[752,152],[790,152],[790,212],[866,212]],[[752,152],[816,152],[816,482],[866,482]]]:[[[330,646],[378,646],[378,372],[418,372]],[[752,372],[794,372],[794,116],[866,116]],[[752,372],[782,372],[782,188],[362,188],[362,90],[310,90]]];
 let trace=workspace?[p[1],p[3]]:[p[0],p[2]];
 let content=note(workspace?'同一画布，两种已有关系':'拖开以后，父子关系仍然不变',workspace?'Workspace 连接项目成员；任务线从来源接入目标，再接入产出。':'整齐摆放时可共用外侧线段；交错或反向摆放时，退为各自独立的正交路径。');
 if(workspace){
  content+=tile('Grok','Agent',[30,178,302,248],scroll('<div class="goal-state"><span class="state-dot accent"></span>Task Loop · 空房间引导</div><p class="leaf-copy">第 2 步已完成，等待核对。</p><p class="step-hint">项目目录：Mosaic</p>'),{cls:'overview-tile'});
  content+=goal([418,132,334,470]);
  content+=code([866,192,416,208])+verification([866,462,416,222],{selected:true});
  content+=`<div style="position:absolute;left:120px;top:486px;width:112px;height:112px;border:1px solid var(--line);border-radius:50%;background:var(--tile);display:flex;align-items:center;justify-content:center;flex-direction:column;gap:8px">${I('folder')}<span style="font-size:12px">Mosaic</span><span class="meta">Workspace</span></div>`;
 }else{
  content+=tile('Grok','Agent',[28,626,302,124],scroll('<p class="leaf-copy">Task Loop · 空房间引导</p><span class="meta">第 2 步 · 等待核对</span>'),{cls:'overview-tile'});
  content+=goal([418,352,334,378],{compact:true});
  content+=code([866,96,416,230]);
  content+=verification([28,70,282,230],{short:true,selected:true});
  content+=`<div class="canvas-callout" style="left:866px;top:440px;width:360px;max-width:360px"><strong>布局操作不改变执行状态</strong>普通拖动只移动这一枚 Tile。明确“移动分支”才带上隐藏与可见产出；展开恢复上次位置。</div>`;
 }
 return app(wires(p,trace)+content,{caption:workspace?'选中产出，追溯经过 Doc 的任务来源；Workspace 成员关系仍保留':'线不接受拖拽、换接或点选；几何分叉不是 Step 实体'});
}
function entryOptions(){
 const card=(x,num,title,desc,sample,conclusion,recommended=false)=>`<section class="quiet-card ${recommended?'recommended':''}" style="left:${x}px;top:182px;width:390px;height:418px"><div class="number">${num}</div><h2>${title}</h2><p>${desc}</p>${sample}<p class="note">${conclusion}</p></section>`;
 let body=`<div class="design-plate-title"><h2>把“开没开”改成“这次怎样工作”</h2><p>接入准备、输入方式、当前目标和执行许可是不同的事实。入口要让它们串起来，同时让用户知道下一条消息会怎样处理。</p></div>`;
 body+=card(40,'A','保留永久开关','延续原型，入口占用空间最少。',`<div class="mini-mode"><div class="row"><span>Task Loop</span><span class="spacer"></span><span style="display:inline-block;width:28px;height:16px;border-radius:10px;background:var(--accent500)"><span style="display:block;margin:2px 0 0 14px;width:12px;height:12px;border-radius:50%;background:var(--slate50)"></span></span></div><div class="input-sample">输入需求…</div></div>`,'无法从二态理解：尚未准备、等待首条目标、暂停、正在停止。');
 body+=card(466,'B · 推荐','输入区的工作方式','选好一次，随后自然表达需求；统一准备由同一入口承接。',`<div class="mini-mode"><button class="mode-control active-mode" data-go="R07">Task Loop <span class="mode-target">· 新目标</span>${I('down')}</button><div class="input-sample">描述想实现的目标…</div><div class="row">${B('生成计划','R07','规划中','primary')}</div></div>`,'已有目标时显示目标名称。选择方式不等于批准实施。',true);
 body+=card(892,'C','只保留“新建目标”','每个目标有清楚的对象入口。',`<div class="mini-mode">${B('新建目标…','R07','Task Loop 待命')}<div class="input-sample">普通对话输入…</div></div>`,'适合作为补充操作；若作为唯一入口，每个任务都要再启动一次流程。');
 body+=`<div class="plate-conclusion"><strong>推荐 B：</strong>新目标的主动作是“生成计划”；目标内的主动作是“发送”。开始步骤、恢复实施仍在 Doc 中明确决定。</div>`;
 return app(body,{blank:true,caption:'产品设计候选比较 · 推荐项尚待定稿'});
}
function menu(rect=[120,300],{active='普通对话',hasGoal=false}={}){return `<div class="mode-menu" role="menu" aria-label="工作方式" style="left:${rect[0]}px;top:${rect[1]}px"><div class="menu-label">工作方式</div><button class="menu-option ${active==='普通对话'?'active':''}" role="menuitem" data-go="R07" data-variant="普通对话"><span class="check-space">${active==='普通对话'?'✓':''}</span><span><strong>普通对话</strong><p>按 Agent 原有方式处理，可能直接修改代码。</p></span></button><button class="menu-option ${active==='Task Loop'?'active':''}" role="menuitem" data-go="R07" data-variant="${hasGoal?'目标内讨论':'Task Loop 待命'}"><span class="check-space">${active==='Task Loop'?'✓':''}</span><span><strong>Task Loop</strong><p>先形成计划，确认后按步骤实施与核对。</p></span></button>${hasGoal?`<div class="menu-separator"></div><div class="menu-label">当前目标 · 空房间引导</div><button class="menu-compact" data-go="R01"><span>查看目标</span><span class="meta">第 2 步 · 待核对</span></button><button class="menu-compact" data-go="R07" data-variant="Task Loop 待命"><span>新目标…</span>${I('doc')}</button><button class="menu-compact" data-go="R04"><span>查看其他目标…</span>${I('arrow')}</button>`:''}<div class="menu-separator"></div><button class="menu-compact" data-go="R08"><span>接入与诊断…</span>${I('arrow')}</button><div class="menu-foot">当前会话支持 Task Loop · 在此会话中记住方式</div></div>`;}
function modeFrame(v){
 const ordinary=v==='普通对话'||v==='方式菜单',idle=v==='Task Loop 待命'||v==='Task Loop 菜单',planning=v==='规划中',target=v==='目标内讨论'||v==='目标菜单',menuOpen=['方式菜单','Task Loop 菜单','目标菜单'].includes(v);
 let content=note('输入前看得见，发送后留得下','工作方式跟随会话；每条消息保留发送时的目标归属。');
 if(planning){
  content+=tile('Grok','Agent',[64,130,522,614],`<div class="session-body">${message('你',`<p>${request}</p>`,{user:true,mode:'Task Loop · 新目标'})}${message('Grok','<p>正在查看空房间的创建与画布空态行为，整理目标与步骤。</p><p class="secondary">当前阶段只读调查。</p>')}<button class="readonly-reference" data-go="R01">${I('doc')} 空房间引导<span class="row"><span>正在形成计划</span><span class="spacer"></span>${I('arrow')}</span></button></div>${composer({status:'规划中',target:'空房间引导'})}`,{cls:'overview-tile'});
  content+=tile('目标','Doc',[710,166,530,484],`<div class="state-band neutral"><span class="state-symbol">${I('doc')}</span><div><strong>正在形成计划</strong><p>完整章节逐段补充，未完成内容标记为草稿。</p></div></div>${scroll('<h2 class="goal-heading">空房间引导</h2><p class="goal-lead">说明房间已经创建，并给出开始工作的入口。</p><h3 class="section-label">正在调查</h3><p class="body-copy">普通房间的空态条件、Lobby 引导与现有创建入口。</p><p class="clear-note">计划完成后在这里核对范围、验收与步骤。</p>')}`,{cls:'overview-tile',foot:footer('计划尚未完成','<button class="btn" disabled>开始第 1 步</button>')});
  content=wires([[[586,150],[650,150],[650,186],[710,186]]])+content;
 }else{
  let body=`<div class="session-body">${target?message('你','<p>这里为什么选择复用已有创建入口？</p>',{user:true,mode:'Task Loop · 空房间引导'}):''}${message('Grok',target?'<p>可以保持创建行为一致，只增加空房间的说明层。这个讨论不会开始下一步或改写已采用的计划。</p>':ordinary?'<p>可以开始对话。选择 Task Loop 后，新的需求会先形成计划。</p>':'<p>可以描述想完成的事情。我会先整理目标和步骤，等你确认后再实施。</p>')}${target?'<p class="meta">目标仍停在第 2 步 · 等待核对</p>':'<div class="spacer"></div>'}</div>`;
  content+=tile('Grok','Agent',[104,132,640,608],body+composer({mode:ordinary?'普通对话':'Task Loop',target:target?'空房间引导':'新目标',status:target?'等待核对':idle?'尚无目标':'',newGoal:!ordinary&&!target,draft:idle?'为空房间增加清楚的开始引导。':''}),{cls:'overview-tile'});
  if(menuOpen)content+=menu([120,target?158:300],{active:ordinary?'普通对话':'Task Loop',hasGoal:target});
  else content+=`<section class="quiet-card" style="left:830px;top:216px;width:376px"><h2>${target?'讨论与推进分开':ordinary?'普通对话':'Task Loop · 新目标'}</h2><p>${target?'提问、补充和引用反馈都可以继续。实施与恢复仍在目标 Doc 中做决定。':ordinary?'按 Agent 自己的工作方式处理。准备接入不自动改变当前方式。':'只选择方式时，画布不出现占位 Doc。首次发送才创建目标并开始规划。'}</p><div class="row">${B(target?'查看目标':ordinary?'查看方式菜单':'生成计划',target?'R01':'R07',ordinary?'方式菜单':idle?'规划中':'','text')}</div></section>`;
 }
 return app(content,{caption:planning?'只有 Doc；规划阶段不产生 Code / Verification，不允许实施':'原型中的发送与模式切换只改变示例画面，不发送真实消息'});
}
function setup(v){
 const draft=v==='带草稿准备',preparing=v==='准备中',auth=v==='需要登录',ready=v==='能力确认完成';
 if(ready)return modeFrame(desiredDraft?'规划中':'Task Loop 待命');
 let content=source([40,180,424,530],{idle:true,ordinary:true,draft:draft?'为空房间增加清楚的开始引导。':''});
 let inner='',buttons='',heading='在这个会话中使用 Task Loop';
 if(preparing){heading='正在准备接入';inner=`<div class="setup-progress"><div class="progress-row"><span class="good">✓</span><div><strong>发现运行环境</strong><p>${E(selectedAgent)} · 项目目录 Mosaic</p></div></div><div class="progress-row"><span class="accent">◌</span><div><strong>准备会话适配</strong><p>在 Mosaic 管理的位置安装或复用所需组件。</p></div></div><div class="progress-row"><span class="muted">○</span><div><strong>登录与控制能力确认</strong><p>尚未确认；现在不会显示为可用。</p></div></div></div>`;buttons=B('取消','R07','普通对话','quiet')+B('演示：需要登录','R08','需要登录');}
 else if(auth){heading='完成 Agent 登录';inner=`<p class="setup-lead">使用 ${E(selectedAgent)} 的登录流程。已有有效登录时跳过这一步。</p><div class="inset-panel"><h3>等待登录返回</h3><p>完成登录后，继续检查目标绑定、只读规划、实施边界与停止回执。</p></div><p class="clear-note">登录成功本身还不能证明 Task Loop 已可用。</p>`;buttons=B('取消','R07','普通对话','quiet')+B('演示：登录后检查通过','R08','能力确认完成','primary');}

 else{
  desiredDraft=draft;
  inner=`<p class="setup-lead">Mosaic 会完成必要接入，再让新的需求先形成计划。</p><dl class="info-pairs"><dt>Agent</dt><dd>${E(selectedAgent)} · 当前会话</dd><dt>项目目录</dt><dd class="mono">~/Developer/Mosaic</dd></dl><p class="clear-note">自动发现环境、准备适配、复用或完成登录，并实际确认控制能力。需要处理的事项才会显示给你。</p>${draft?`<div class="setup-request">为空房间增加清楚的开始引导。</div>`:''}<div class="setup-summary">${I('link')}<div><strong>每种 Agent，共用同一准备入口</strong><p>Claude、Codex 或其他 Agent 使用相同准备步骤，具体所需事项由当前适配决定。</p></div></div><p class="meta" style="margin-top:16px">支持程度以当前会话的实际检查为准，Agent 名称不代表已可用。</p>`;
  buttons=B('取消','R07','普通对话','quiet')+B(draft?'准备并生成计划':'准备并进入 Task Loop','R08','准备中','primary');
 }
 content+=`<div class="sheet-backdrop"><section class="sheet" aria-label="统一准备"><header class="sheet-header"><h2>${heading}</h2></header><div class="sheet-body">${inner}</div><footer class="sheet-footer"><span class="meta">${ready?'接入已确认 · 演示状态':preparing?'尚未启用，不发送草稿':'准备流程不自动实施代码'}</span>${buttons}</footer></section></div>`;
 return app(content,{caption:'流程示意；各 Agent 复用同一准备契约，不代表本机适配能力现状'});
}
function terminal(v){
 const ready=v==='已绑定的原生终端',gap=v==='能力不足';
 let content=note('统一入口，按当前会话的真实能力接入','原生终端保留它的输入方式；会话状态行说明下一条输入的处理方式。');
 content+=tile('Grok · Terminal','Terminal',[60,148,650,568],`<div class="native-modebar"><button class="mode-control ${ready?'active-mode':''}" data-go="R09" data-variant="${ready?'现有会话需要准备':'已绑定的原生终端'}">${ready?'Task Loop · 新目标':'普通对话'} ${I('down')}</button><span class="meta">${ready?'会话已绑定':'尚未确认受控接入'}</span></div><div class="native-terminal"><div class="brand">Grok</div><p class="muted">~/Developer/Mosaic</p><p style="margin-top:22px">${ready?'输入需求后先进行只读规划。':'当前会话仍按原有方式运行。'}</p><p class="muted">${ready?'实施要在目标 Doc 中开始。':'准备接入不会接管或重建此终端。'}</p><div class="prompt">❯ <span class="cursor"></span></div></div><div class="native-status">${ready?'真实输入边界已验证 · 在终端原输入区提交需求':'输入归属与停止能力尚待检查'}</div>`,{cls:'overview-tile'});
 if(ready){content+=`<section class="quiet-card" style="left:802px;top:230px;width:420px"><h2>同一个工作方式</h2><p>Task Loop 在会话状态行显示。用户仍在原生终端输入，Mosaic 通过已验证的接入边界进入规划。</p><p class="note">不能控制输入和停止的终端，不显示为已进入 Task Loop。普通 shell 不拥有 Agent 工作方式。</p><div class="row">${B('查看能力不足','R09','能力不足','text')}</div></section>`;}
 else content+=`<section class="quiet-card" style="left:788px;top:180px;width:454px"><h2>${gap?'这个会话暂不能使用 Task Loop':'为现有会话准备 Task Loop'}</h2><p>${gap?'会话已经连通，但尚不能确认只读阶段与停止回执。目标输入不会改为普通方式发送。':'先检查当前会话能否建立可靠的输入与停止边界。若需要新的受控会话，会明确告诉你。'}</p><dl class="info-pairs"><dt>当前终端</dt><dd>继续保留原会话，不自动重启。</dd><dt>可选入口</dt><dd>在 Mosaic 中新建受控会话，绑定相同目录。</dd></dl><div class="row">${B(gap?'重新检查':'检查当前会话','R09',gap?'现有会话需要准备':'能力不足')}${B('新建受控会话','R08','','primary')}</div><p class="note" style="margin-top:16px">${gap?'诊断说明缺少的能力；安装了适配组件不等于功能就绪。':'已有可验证接入时可直接切换，不重复安装。'}</p></section>`;
 return app(content,{caption:'终端使用原输入区，不在原生 TUI 上加一个假“生成计划”按钮'});
}
function switchMode(v){
 const unknown=v==='停止未知',done=v==='已切换普通',pause=v==='仅暂停目标';
 let body=note(pause?'暂停目标，保留 Task Loop 方式':'切换方式是一项真实的停止请求',pause?'暂停后仍可讨论这个目标；恢复实施需要在 Doc 中明确开始。':'先撤销后续派发，再等待当前受控回合停止。草稿保持未发送。');
 let banner=done?`<div class="mode-switch-banner"><strong>已切换到普通对话</strong>第 2 步已停止。目标和部分改动已保留。</div>`:pause?`<div class="mode-switch-banner"><strong>目标已暂停</strong>Task Loop 方式保留，可以继续讨论。</div>`:unknown?`<div class="mode-switch-banner warning"><strong>停止尚未确认</strong>连接已中断，当前回合是否结束仍未知。</div>`:`<div class="mode-switch-banner"><strong>正在切换到普通对话</strong>第 2 步正在停止 · 后续步骤不会派发。</div>`;
 body+=tile('Grok','Agent',[80,156,622,578],`${banner}<div class="session-body">${message('你','<p>按刚确认的范围实施第 2 步。</p>',{user:true,mode:'Task Loop · 空房间引导'})}${message('Mosaic',unknown?'<p>保留原执行身份。恢复连接后先核对停止状态，连接恢复不会重新发送请求。</p>':done?'<p>可以用普通方式继续对话。暂停目标仍留在画布上。</p>':pause?'<p>已有改动保留，尚未完成的检查仍待核对。</p>':'<p>停止请求已经送达。等待可靠回执后才改变实际输入方式。</p>')}</div>${composer({mode:done?'普通对话':'Task Loop',target:'空房间引导',status:done?'':pause?'已暂停':unknown?'停止未知':'正在切换',draft:'这里还需要考虑房间恢复为空的情况。',blocked:!done&&!pause,action:unknown?'等待核对':!done&&!pause?'等待停止':''})}`,{cls:'overview-tile'});
 body+=`<section class="quiet-card" style="left:794px;top:210px;width:440px"><h2>${pause?'三个动作各有对象':'停止事实决定发送边界'}</h2><p>${pause?'“暂停目标”暂停执行，“切换普通对话”改变后续输入方式，“结束目标”收束这项目标。':'输入区保留原归属与正在切换的提示。不能把已选普通方式当成已经完成停止。'}</p><div class="stack">${unknown?B('重新接入并核对','R11','','primary'):done?B('重新选择 Task Loop','R07','目标内讨论'):pause?B('查看目标，核对后恢复','R01'):B('演示：收到停止回执','R10','已切换普通','primary')}${!unknown&&!done&&!pause?B('演示：连接丢失','R10','停止未知','quiet'):''}</div><p class="note" style="margin-top:20px">重新选择 Task Loop 不恢复旧许可，也不会自动续跑。</p></section>`;
 return app(body,{caption:'当前草稿不会在切换完成时自动发出；由用户在清楚的方式下发送'});
}
function recovery(v){
 const ready=v==='重新接入完成';
 let content=source([40,164,460,550],{blocked:!ready,modeStatus:ready?'已暂停':'待重新接入'});
 let inner=ready?`<p class="setup-lead">当前会话与目录已重新绑定。第 2 步保留暂停状态。</p><div class="setup-progress"><div class="progress-row"><span class="good">✓</span><div><strong>原回合已经停止</strong><p>晚到结果只归入原步骤记录。</p></div></div><div class="progress-row"><span class="good">✓</span><div><strong>目录与当前代码已核对</strong><p>保留已发生的修改，不恢复旧的实施许可。</p></div></div></div><p class="clear-note">可以继续讨论。恢复实施需回到目标核对下一步。</p>`:`<p class="setup-lead">保留目标、历史记录和草稿。当前执行状态未知，不重新派发。</p><dl class="info-pairs"><dt>原目标</dt><dd>空房间引导 · 第 2 步</dd><dt>原目录</dt><dd class="mono">~/Developer/Mosaic</dd><dt>需要核对</dt><dd>原回合是否停止、当前代码是否改变，以及新会话的控制能力。</dd></dl><div class="inset-panel"><h3>接入成功 ≠ 恢复实施</h3><p>连接恢复后仍逐项核对，不能因为曾经选择过 Task Loop 就自动继续。</p></div>`;
 content+=`<section class="quiet-card" style="left:624px;top:154px;width:596px"><h2>${ready?'已重新接入，目标保持暂停':'Task Loop · 待重新接入'}</h2>${inner}<div class="row">${B(ready?'回到目标':'演示：完成接入与核对',ready?'R01':'R11',ready?'':'重新接入完成','primary')}</div></section>`;
 return app(content,{caption:'会话方式可记忆；执行许可、能力确认和在途状态需要重新核对'});
}
const frames=[
 {id:'R01',group:'空间结构',title:'推荐总览 · 当前步骤优先',purpose:'圆角正交线沿用 Workspace 的视觉语言；通过默认展开量减少画布噪声。',variants:['当前步骤','聚焦验证','展开历史','钉住历史','收起产出','查看未开始步骤','查看步骤4','查看步骤5'],render:v=>overview(v),notes:['Source → Doc → 产出仍是单父树。Code 与 Verification 处在相同深度；Doc 外侧的共享线段只是绘制几何。','Doc 使用紧凑目标摘要与计划列表，完整 Markdown 阅读沿用 D1。没有预建的未来产出或教学占位。','历史可展开、可钉住。跟随当前步骤不会关掉用户钉住的阅读页；显式收起后也不持续强行展开。'],actions:[['展开历史','只增加阅读中的已有产出；不改当前执行步骤。'],['收起产出','隐藏 Tile 与关系线；执行状态和记录不改变。'],['阅读目标','进入 D1 同一 Doc 的完整阅读设计。']]},
 {id:'R02',group:'空间结构',title:'走线对比 · 用同一组内容判断',purpose:'比较关系可追溯性与画布墨水量。差别是布局表达，不是数据结构或执行顺序。',variants:['外侧细干（推荐）','独立直连','单叶聚焦'],render:v=>overview('当前步骤',v==='独立直连'?'direct':v==='单叶聚焦'?'focus':'bundle'),notes:['推荐外侧细干，两个产出各有标题栏入口；公共段在 Tile 外部留白中。','若实测仍读成 Code → Verification，采用独立路径；不添加箭头或更多状态去补救几何歧义。','单叶聚焦适合临时阅读，不作为默认总览；验证与改动应能同时核对。'],actions:[['切换候选','位置、内容与步骤完全相同，便于比较。'],['线形','中性、1.5pt、14pt圆角、约16pt直颈；4pt底描边隔开网格。']]},
 {id:'R03',group:'空间结构',title:'问题与在途工作 · 不展开整棵树',purpose:'步骤 2 出问题时，已经进行到步骤 5；揭示关键两处，其余影响聚合。',variants:['关键节点','影响范围'],render:problem,notes:['问题首先撤销后续派发并停止在途步骤，随后核对依赖与当前代码。','步骤 5 的 Code 是真实记录过的部分改动；若尚无记录，状态只留在来源与 Doc，不创建占位产出。','问题色留在节点。旧记录保留当时事实，当前适用性另作核对。'],actions:[['查看影响','展示步骤 2、3、5 的核对范围与独立保留的步骤 4。'],['补修流程','沿用 D1：在当前代码补修，明确接受后决定是否恢复。']]},
 {id:'R04',group:'空间结构',title:'多个目标与来源生命周期',purpose:'同一来源可保存多个目标；收起与关闭展示不改变授权事实。',variants:['同一来源两个目标','来源已关闭'],render:multi,notes:['不同目标的产出不共享一条主干；当前占用明确显示在目标上下文中。','Source 关闭后 Doc 成为根，来源信息保留在详情，空悬连线移除。','仅关闭展示、暂停执行、结束目标和删除记录是不同动作；延用 D1 的各自入口。'],actions:[['选择另一个目标','只改变阅读对象，不授予并行执行许可。'],['重新接入','重新绑定会话与目录，核对后仍保持暂停。']]},
 {id:'R05',group:'空间结构',title:'自由摆放仍成立，不靠理想队形',purpose:'关系线由真实父子关系绘制。拖动、交错、反向摆放都不改所属目标。',variants:['交错与反向摆放','与 Workspace 同屏'],render:free,notes:['线沿 Tile 标题栏接入；交错布局时退为各自独立路径，不强行维持共享细干。','Workspace 连项目成员，任务线连来源与目标；复用线的语言，不复制圆形 Hub、接线端口或拖线换接。','普通拖动移动一张 Tile；明确“移动分支”才带上隐藏产出。展开恢复已有位置，不自动整理用户布局。'],actions:[['选中验证','只提亮到该产出的任务来源路径。'],['自由几何','选择、适合窗口、展开与执行控制分别处理。']]},
 {id:'R06',group:'工作方式',title:'入口候选 · 从开关到工作方式',purpose:'保留无需反复提示 Agent 流程的原意，同时表达准备与控制边界。',variants:[],render:entryOptions,notes:['开关适合二态偏好，不能独自承担准备、待命、执行、停止与未知。','推荐会话级工作方式选择，贴近输入区。已有目标时同时显示目标上下文；功能本身仍叫 Task Loop。','“新目标…”保留为目标操作，不作为每次使用 Task Loop 的唯一入口。'],actions:[['选择 Task Loop','已确认能力时直接切换，否则同一入口进入准备。'],['生成计划','首次请求明确进入规划；没有实施许可。']]},
 {id:'R07',group:'工作方式',title:'选择一次方式，随后自然输入',purpose:'普通对话、Task Loop 待命、首次规划与目标内讨论都有明确的输入归属。',variants:['方式菜单','普通对话','Task Loop 待命','Task Loop 菜单','规划中','目标内讨论','目标菜单'],render:modeFrame,notes:['选择 Task Loop 不创建 Doc；首条请求才产生目标并开始只读规划。','主动作由“发送”变为“生成计划”，用行为说明功能。计划完成后，开始步骤仍在 Doc。','Task Loop 内提问不隐含改计划、接受结果或开始实施。发送后的消息保留原归属，之后切方式不改过去。'],actions:[['菜单','比较两种方式的处理含义，并能进入接入诊断。'],['生成计划','出现一张规划中的 Doc；没有 Code / Verification。'],['新目标/其他目标','在目标上下文菜单操作；有在途回合时先完成停止边界。']]},
 {id:'R08',group:'工作方式',title:'统一准备入口 · 从选择到真实就绪',purpose:'不同 Agent 共享准备流程与能力契约；用户只处理当前需要的事项。',variants:['待准备','带草稿准备','准备中','需要登录','能力确认完成'],render:setup,notes:['统一入口包含运行环境、适配、登录、能力检查和会话绑定。安装与登录成功都不等于 Task Loop 可用。','纯准备不发送内容；明确点击“准备并生成计划”才在能力确认后继续那条草稿请求。','失败或能力不足保留草稿，不会偷偷按普通对话发送；Agent 名称仅作流程示例，不代表这些适配均已实现。'],actions:[['准备并进入 Task Loop','准备完成后待命，无占位 Doc。'],['准备并生成计划','准备通过后继续这条明确请求；取消或失败不发送。'],['登录','仅需要时出现；正常路径不逐项要求确认。']]},
 {id:'R09',group:'工作方式',title:'现有终端 · 同一含义，不伪造控制',purpose:'原生 TUI、受控对话、普通 shell 与能力不足不能使用同一份“就绪”外观。',variants:['现有会话需要准备','已绑定的原生终端','能力不足'],render:terminal,notes:['受控对话使用输入区选择；已绑定原生终端使用会话状态行，仍在原输入区提交。','只有真实输入与停止边界验证后才显示 Task Loop 已进入。普通 shell 或不可接管 TUI 不能靠状态文案假装接入。','需要新受控会话时明确提出，旧终端保留。重启或重新绑定不能偷偷替代当前会话。'],actions:[['检查当前会话','能原地接入则复用；不能时说明能力缺口。'],['新建受控会话','复用统一准备入口、同一目录；明确创建新会话。']]},
 {id:'R10',group:'工作方式',title:'暂停目标与切换普通对话',purpose:'切换方式直接发起停止，不增加确认框；收到可靠回执后才开放普通发送。',variants:['正在切换','停止未知','已切换普通','仅暂停目标'],render:switchMode,notes:['切换意图立即撤销后续派发；实际方式在可靠停止回执后完成切换。','停止未知继续保留未确认状态与执行身份；不能当作已暂停，更不能静默发送为普通对话。','暂停目标保留 Task Loop，可以讨论；切换普通改变输入方式；结束目标沿用 D1 收束操作。'],actions:[['切换期间','保留未发草稿，阻塞容易落错回合的新输入。'],['重新选择 Task Loop','恢复讨论上下文，不自动恢复实施。']]},
 {id:'R11',group:'工作方式',title:'重连 · 保留上下文，重新核对许可',purpose:'选择过 Task Loop 可以记住；执行许可与能力事实不能随记忆恢复。',variants:['待重新接入','重新接入完成'],render:recovery,notes:['断线时保留来源节点和未知提示；来源关闭才移除源节点连线。两者不相同。','重连先核对原回合、目录与代码，再绑定能力。晚到结果归原记录，不推动当前阶段。','恢复到暂停状态，之后在 Doc 明确决定是否恢复实施。'],actions:[['重新接入','不重发消息，不自动续跑，不恢复旧许可。'],['回到目标','继续阅读与讨论；核对下一步再开始。']]}
];
function show(id,variant='',{book=false}={}){
 const f=frames.find(f=>f.id===id)||frames[0];current={id:f.id,variant:f.variants.includes(variant)?variant:f.variants[0]||''};
 document.body.classList.toggle('book-mode',book);document.querySelector('#frame-title').textContent=f.title;document.querySelector('#frame-eyebrow').textContent=`D2 / ${f.group} / ${f.id}`;document.querySelector('#frame-purpose').textContent=f.purpose;
 document.querySelector('#page-index').textContent=`${frames.indexOf(f)+1} / ${frames.length}`;
 document.querySelector('#frame-variants').innerHTML=f.variants.map(v=>`<button aria-pressed="${v===current.variant}" data-go="${f.id}" data-variant="${E(v)}">${E(v)}</button>`).join('');
 document.querySelector('#stage').innerHTML=`<div class="book-label"><div class="book-top">Mosaic · Task Loop · D2 设计修订 · ${f.id}</div><h1>${E(f.title)}${current.variant?' / '+E(current.variant):''}</h1></div>${f.render(current.variant)}<div class="book-note">${E(f.purpose)} · 设计稿，不连接真实 Agent。</div>`;
 document.querySelector('#frame-notes').innerHTML=f.notes.map(n=>`<p class="note-line"><span class="dot"></span><span>${E(n)}</span></p>`).join('');
 document.querySelector('#frame-actions').innerHTML=f.actions.map(([a,b])=>`<div class="action-map"><span>${E(a)}</span><span>${E(b)}</span></div>`).join('');
 document.querySelectorAll('.nav-item').forEach(n=>n.classList.toggle('active',n.dataset.go===f.id));
 window.designState={...current};if(!book){history.replaceState(null,'','#'+f.id+(current.variant?'?state='+encodeURIComponent(current.variant):''));resize();}return current;
}
function resize(){if(document.body.classList.contains('book-mode'))return;const viewport=document.querySelector('#stage-viewport'),scale=Math.min(1,viewport.clientWidth/1320);document.querySelector('#stage-scale').style.transform=`scale(${scale})`;viewport.style.height=`${860*scale}px`;}
const groups=[...new Set(frames.map(f=>f.group))];document.querySelector('#frame-nav').innerHTML=groups.map(g=>`<section class="nav-group"><h2>${g}</h2>${frames.filter(f=>f.group===g).map(f=>`<button class="nav-item" data-go="${f.id}"><span class="frame-number">${f.id}</span><span>${E(f.title.split(' · ')[0])}</span></button>`).join('')}</section>`).join('');
document.querySelector('#coverage-links').innerHTML=[['计划与 Markdown','F06'],['代码阅读','F08'],['证据与核对','F10'],['接受与继续','F12'],['补修与恢复','F24'],['结束目标','F26']].map(([label,id])=>`<a class="d2-inline-link" href="../FullDesign-2026-10-15/index.html#${id}">${label} ↗</a>`).join('');
let toastTimer;
document.addEventListener('click',e=>{const go=e.target.closest('[data-go]'),agent=e.target.closest('[data-agent]'),toast=e.target.closest('[data-toast]');if(go){show(go.dataset.go,go.dataset.variant||'',{book:document.body.classList.contains('book-mode')});}else if(agent){selectedAgent=agent.dataset.agent;show(current.id,current.variant,{book:document.body.classList.contains('book-mode')});}else if(toast){const el=document.querySelector('#toast');el.textContent=toast.dataset.toast;el.hidden=false;clearTimeout(toastTimer);toastTimer=setTimeout(()=>el.hidden=true,3000);}});
function turn(delta){const i=frames.findIndex(f=>f.id===current.id);show(frames[(i+delta+frames.length)%frames.length].id);}
document.querySelector('#prev').onclick=()=>turn(-1);document.querySelector('#next').onclick=()=>turn(1);
document.querySelector('#theme-toggle').onclick=()=>{const t=document.documentElement.dataset.theme==='dark'?'light':'dark';document.documentElement.dataset.theme=t;document.querySelector('#theme-toggle').textContent=t==='dark'?'浅色外观':'深色外观';};
window.addEventListener('keydown',e=>{if(e.target.matches('textarea,input,select'))return;if(e.key==='ArrowLeft'){e.preventDefault();turn(-1);}if(e.key==='ArrowRight'){e.preventDefault();turn(1);}});new ResizeObserver(resize).observe(document.querySelector('#stage-viewport'));
window.MosaicDesign={frames:frames.map(({render,...f})=>f),show,capture(id,v=''){selectedAgent='Grok';desiredDraft=false;return show(id,v,{book:true});},theme(t){document.documentElement.dataset.theme=t;return true;},state(){return {...current,selectedAgent,desiredDraft};}};
const hash=location.hash.slice(1).split('?state=');show(hash[0]||'R01',decodeURIComponent(hash[1]||''));window.designReady=true;
})();
