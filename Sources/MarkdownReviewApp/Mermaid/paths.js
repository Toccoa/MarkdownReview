// An optional reading aid for directed Mermaid flowcharts. Render the original
// for unsupported graphs and keep it accessible for parallel routes and cycles.
window.flowReader = async function (api, source, image) {
  if (!/^[ \t]*(?:flowchart|graph)\s/m.test(source)) return image;
  const { db, type } = await api.mermaidAPI.getDiagramFromText(source);
  if (!type.startsWith('flowchart') || db.getSubGraphs().length) return image;
  const vertices = db.getVertices();
  const edges = db.getEdges();
  if (vertices.size < 4 || vertices.size > 150 || edges.some(e => e.type !== 'arrow_point')) return image;
  const nodes = new Map();
  const roots = new Set(vertices.keys());
  for (const [id,v] of vertices) {
    nodes.set(id, { title: v.text || id, domId: v.domId, out: [] });
  }
  for (const e of edges) {
    nodes.get(e.start).out.push({ to: e.end, label: e.text || '', id: e.id });
    roots.delete(e.end);
  }
  if (roots.size !== 1 || !Array.from(nodes.values()).some(n => n.out.length > 1)) return image;
  const [start] = roots;
  const reachable = new Set([start]);
  for (const id of reachable) for (const e of nodes.get(id).out) reachable.add(e.to);
  if (reachable.size !== nodes.size) return image;
  return makeFlowReader(nodes, start, edges.length, image);
};

function makeFlowReader(nodes, start, edgeCount, image) {
  function element(tag, cls, text) {
    const el = document.createElement(tag);
    el.className = cls;
    if (text) el.textContent = text;
    return el;
  }
  function button(label, action) {
    const b = element('button', '', label);
    b.type = 'button';
    b.onclick = action;
    return b;
  }
  const reader = element('section', 'flow-reader');
  const bar = element('div', 'flow-bar');
  const summary = element('span', 'flow-summary');
  const tabs = element('div', 'flow-tabs');
  let preference, wide = false, mode;
  const options = [['steps','分步看'], ['compare','对照'], ['map','原图']];
  for (const [key,label] of options) {
    const tab = button(label, () => { preference = key; updateMode(); });
    tab.dataset.view = key;
    tabs.append(tab);
  }
  bar.append(summary, tabs);
  const steps = element('div', 'flow-steps');
  const map = element('div', 'flow-map');
  map.append(image);
  const content = element('div', 'flow-content');
  content.append(steps, map);
  reader.append(bar, content);
  const choices = new Map();
  let selectedNodes, selectedEdges;
  let original = image.src;

  // Always start from the pristine, passive SVG. Never attach diagram markup to the page.
  function highlight() {
    if (mode !== 'compare') {
      if (image.src !== original) image.src = original;
      return;
    }
    const source = decodeURIComponent(original.slice(original.indexOf(',') + 1));
    const svg = new DOMParser().parseFromString(source, 'image/svg+xml').documentElement;
    const vertices = [...svg.querySelectorAll('g.node')];
    const links = [...svg.querySelectorAll('path.flowchart-link')];
    const index = new Map([...nodes].map(([id,n]) => [svg.id + '-' + n.domId, id]));
    if (!vertices.length || vertices.some(v => !index.has(v.id)) || links.some(l => !l.dataset.id)) return;
    for (const vertex of vertices) {
      if (!selectedNodes.has(index.get(vertex.id))) vertex.style.opacity = '.36';
      else {
        const shape = vertex.querySelector('.label-container');
        if (shape) shape.style.strokeWidth = '2px';
      }
    }
    for (const link of links) {
      if (selectedEdges.has(link.dataset.id)) link.style.strokeWidth = '2.5px';
      else link.style.opacity = '.25';
    }
    for (const label of svg.querySelectorAll('.edgeLabel [data-id]')) {
      if (!selectedEdges.has(label.dataset.id)) label.style.opacity = '.36';
    }
    image.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(new XMLSerializer().serializeToString(svg));
  }
  reader.replaceDiagram = replacement => {
    image.replaceWith(replacement);
    image = replacement;
    original = image.src;
    highlight();
  };
  function updateMode() {
    const initial = nodes.size < 8 ? 'map' : wide ? 'compare' : 'steps';
    mode = !wide && preference === 'compare' ? 'steps' : preference || initial;
    reader.dataset.mode = mode;
    steps.hidden = mode === 'map';
    map.hidden = mode === 'steps';
    for (const tab of tabs.children) {
      tab.hidden = tab.dataset.view === 'compare' && !wide;
      tab.setAttribute('aria-pressed', tab.dataset.view === mode);
    }
    summary.textContent = mode === 'compare' ? '点选分支，在右侧查看对应路径' :
      mode === 'steps' ? '路径示例 · 点选分支切换' : nodes.size + ' 个节点 · ' + edgeCount + ' 条连线';
    highlight();
  }
  function drawPath(focusID) {
    const seen = new Map();
    selectedEdges = new Set();
    const rows = document.createDocumentFragment();
    let id = start, focus;
    while (true) {
      const node = nodes.get(id);
      const branch = node.out.length > 1;
      const row = element('div', 'flow-step');
      rows.append(row);
      if (seen.has(id)) {
        const target = seen.get(id);
        const back = button('↩  返回第 ' + target.index + ' 步 · ' + node.title, () => {
          target.row.scrollIntoView({block:'nearest'});
          const control = target.row.querySelector('[aria-pressed=true]') || target.row.querySelector('.flow-title');
          control.focus({preventScroll:true});
        });
        row.classList.add('flow-loop');
        row.append(back);
        break;
      }
      seen.set(id, {row, index: seen.size + 1});
      const number = element('span', 'flow-number', String(seen.size).padStart(2,'0'));
      const title = element('div', 'flow-title', node.title);
      title.tabIndex = -1;
      row.append(number, title);
      if (!node.out.length) break;
      const next = choices.get(id) || node.out.find(e => !seen.has(e.to)) || node.out[0];
      selectedEdges.add(next.id);
      if (branch) {
        row.classList.add('flow-branch');
        const actions = element('div','flow-choices');
        actions.setAttribute('role', 'group');
        actions.setAttribute('aria-label', node.title);
        const branchID = id;
        for (const edge of node.out) {
          const target = nodes.get(edge.to).title;
          const label = edge.label || target;
          const b = button(label, () => {
            choices.set(branchID,edge);
            drawPath(branchID);
          });
          b.title = target;
          b.setAttribute('aria-pressed', edge === next);
          if (edge === next && focusID === id) focus = b;
          actions.append(b);
        }
        row.append(actions);
      } else if (next.label) {
        row.append(element('div','flow-condition',next.label));
      }
      id = next.to;
    }
    steps.replaceChildren(rows);
    selectedNodes = new Set(seen.keys());
    if (mode === 'compare') highlight();
    focus?.focus({preventScroll:true});
  }
  drawPath();
  updateMode();
  new ResizeObserver(([entry]) => {
    const fits = entry.contentRect.width >= 1000;
    if (wide !== fits) { wide = fits; updateMode(); }
  }).observe(reader);
  return reader;
}
