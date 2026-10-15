/* Design-only, offline Markdown preview. No agent commands or application state. */
(() => {
  'use strict';
  const data = window.loopDesign;
  const escape = text => text.replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const renderer = new marked.Renderer();
  renderer.html = token => escape(token.text);
  renderer.image = token => `<span>[图片：${escape(token.text || '未载入')}]</span>`;
  renderer.link = function(token) {
    const label = this.parser.parseInline(token.tokens);
    const href = token.href.trim();
    if (/^(?:https?:\/\/|#|\.\.\/)/i.test(href)) return `<a href="${escape(href)}" target="_blank" rel="noopener noreferrer">${label}</a>`;
    return label;
  };
  document.querySelector('#markdown').innerHTML = marked.parse(data.markdown, {renderer, gfm:true});
  document.querySelectorAll('#markdown pre').forEach(pre => {
    const block = document.createElement('div'); block.className = 'code-block';
    const header = document.createElement('div'); header.className = 'code-heading';
    const code = pre.querySelector('code');
    const language = document.createElement('span');
    language.textContent = code.className.replace('language-', '') || 'text';
    const copy = document.createElement('button'); copy.textContent = '复制';
    copy.onclick = async () => {
      try { await navigator.clipboard.writeText(code.textContent); copy.textContent = '已复制'; }
      catch { copy.textContent = '请选择代码复制'; }
    };
    header.append(language, copy); pre.replaceWith(block); block.append(header, pre);
  });
  document.querySelectorAll('#markdown table').forEach(table => {
    const wrapper = document.createElement('div'); wrapper.className = 'table-scroll';
    wrapper.tabIndex = 0; wrapper.setAttribute('aria-label', '可横向滚动的表格');
    table.replaceWith(wrapper); wrapper.appendChild(table);
  });
  document.querySelector('#source').textContent = data.markdown;
  document.querySelector('#count').textContent = data.captures.length;
  document.querySelector('#appearance').onclick = () => {
    const next = document.documentElement.dataset.appearance === 'dark' ? 'light' : 'dark';
    document.documentElement.dataset.appearance = next;
    document.querySelector('#appearance').textContent = next === 'dark' ? '切换浅色' : '切换深色';
    const path = `Snapshots/doc-markdown-${next}.png`;
    document.querySelector('#baseline-image').src = path;
    document.querySelector('#baseline-link').href = path;
  };
  const selectButton = (attribute, callback) => document.querySelectorAll(`[${attribute}]`).forEach(button => {
    button.onclick = () => {
      document.querySelectorAll(`[${attribute}]`).forEach(item => item.setAttribute('aria-pressed', String(item === button)));
      callback(button.getAttribute(attribute));
    };
  });
  selectButton('data-density', density => {
    document.querySelector('#proposed-tile').className = `proposed-tile ${density}`;
    document.querySelector('#metrics').textContent = density === 'reading' ? '13 pt / 22 pt 行距 / 阅读' : '13 pt / 20 pt 行距 / 紧凑';
  });
  selectButton('data-width', width => document.querySelector('#comparison').classList.toggle('wide', width === '920'));
  document.querySelector('#source-mode').onchange = event => {
    document.querySelector('#source').hidden = !event.target.checked;
    document.querySelector('#markdown').hidden = event.target.checked;
  };
  document.querySelector('#preview-state').onchange = event => {
    const state = event.target.value;
    const copy = {
      ready:['计划就绪 · 等待你开始','本轮只实施第 1 步，完成后停下。','未开始实施 · 这是设计预览','开始第 1 步'],
      paused:['Loop 已关闭 · 正在停止','不再派发新动作；等待当前回合的停止回执。','停止尚未确认 · 已有改动保留','等待停止'],
      history:['正在查看 v1 · 当前采用 v2','这份内容可供阅读和引用，不能用于批准当前实施。','历史版本 · 这是设计预览','返回当前版本']
    }[state];
    ['state-title','state-detail','action-reason','primary-action'].forEach((id,i) => document.getElementById(id).textContent = copy[i]);
    document.querySelector('#state-banner').classList.toggle('warning', state !== 'ready');
  };
  function gallery() {
    const role = document.querySelector('#role-filter').value;
    const appearance = document.querySelector('#appearance-filter').value;
    const captures = data.captures.filter(c => (role === 'all' || c.file.startsWith(role+'-')) && (appearance === 'all' || c.appearance === appearance));
    document.querySelector('#filtered-count').textContent = `${captures.length} / ${data.captures.length} 张`;
    document.querySelector('#gallery').replaceChildren(...captures.map(c => {
      const figure = document.createElement('figure'); figure.className = 'capture';
      const a = document.createElement('a'); a.href = 'Snapshots/'+c.file; a.target = '_blank'; a.rel = 'noopener';
      const img = document.createElement('img'); img.src = a.href; img.alt = c.title; img.loading = 'lazy';
      a.appendChild(img); figure.appendChild(a);
      const caption = document.createElement('figcaption');
      const h3 = document.createElement('h3'); h3.textContent = c.title;
      const dimensions = document.createElement('div'); dimensions.className = 'dimensions';
      dimensions.textContent = `${c.appearance} · ${c.width} × ${c.height} pt · ${c.pixelWidth} × ${c.pixelHeight} px`;
      const note = document.createElement('p'); note.textContent = c.note;
      caption.append(h3, dimensions, note); figure.appendChild(caption); return figure;
    }));
  }
  document.querySelector('#role-filter').onchange = gallery;
  document.querySelector('#appearance-filter').onchange = gallery;
  gallery();
  window.designReady = true;
})();
