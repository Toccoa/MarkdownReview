// mermaid.min.js is the unmodified browser build of mermaid 11.16.1 (MIT, see LICENSE).
window.renderDiagrams = async function (prepareImage) {
  const blocks = Array.from(document.querySelectorAll('pre[data-mermaid]'));
  const dark = matchMedia('(prefers-color-scheme: dark)');
  let generation = 0;

  async function draw() {
    const current = ++generation;
    const night = dark.matches;
    const paper = night ? '#23262e' : '#f9faff';
    const ink = night ? '#ecf0fa' : '#203453';
    const accent = night ? '#90b0e8' : '#5075ad';
    const api = window.mermaid;
    if (api) api.initialize({
      startOnLoad: false, securityLevel: 'strict', suppressErrorRendering: true,
      theme: 'base', htmlLabels: false,
      fontFamily: 'PingFang SC, Helvetica Neue, sans-serif',
      themeVariables: {
        darkMode: night, background: paper, primaryColor: night ? '#2e4160' : '#e8f0ff',
        primaryTextColor: ink, primaryBorderColor: accent, lineColor: accent,
        edgeLabelBackground: paper, textColor: ink, fontSize: '16px'
      },
      flowchart: { htmlLabels: false, padding: 12, wrappingWidth: 270, nodeSpacing: 30, rankSpacing: 40 }
    });

    for (const [i, block] of blocks.entries()) {
      if (current !== generation) return;
      const scratch = document.createElement('div');
      scratch.style.cssText = 'position:fixed;left:0;top:0;width:1200px;visibility:hidden;pointer-events:none;line-height:normal;overflow-wrap:normal';
      document.body.append(scratch);
      try {
        if (!api) throw new Error('本地 Mermaid 组件未加载');
        const { svg } = await api.render('moyeDiagram' + current + '_' + i, block.textContent, scratch);
        // Decode as a passive image, without inserting SVG markup or callbacks in the document.
        const xml = new DOMParser().parseFromString(svg, 'image/svg+xml');
        const root = xml.documentElement;
        if (root.localName !== 'svg') throw new Error('无法读取 SVG');
        const box = root.viewBox.baseVal;
        if (box.width > 0 && box.height > 0) {
          root.setAttribute('width', Math.ceil(box.width));
          root.setAttribute('height', Math.ceil(box.height));
          root.style.removeProperty('max-width');
        }
        root.style.backgroundColor = paper;
        const image = new Image();
        image.className = 'markdown-image mermaid-diagram';
        image.alt = root.querySelector('title')?.textContent || 'Mermaid 图表 ' + (i + 1);
        image.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(new XMLSerializer().serializeToString(root));
        await image.decode();
        if (current !== generation) return;
        const previous = block.previousElementSibling;
        if (previous?.matches('.flow-reader')) {
          // A theme change should not reset a selected route.
          previous.replaceDiagram(image);
        } else {
          let view = image;
          try {
            view = await window.flowReader(api, block.textContent, image);
          } catch {
            // The original diagram remains usable even if a graph cannot be walked.
          }
          if (current !== generation) return;
          if (previous?.matches('.mermaid-diagram,.diagram-error')) previous.remove();
          block.before(view);
        }
        block.hidden = true;
        prepareImage(image);
      } catch (error) {
        if (current !== generation) return;
        const previous = block.previousElementSibling;
        if (previous?.matches('.mermaid-diagram,.diagram-error,.flow-reader')) previous.remove();
        const note = document.createElement('div');
        note.className = 'diagram-error image-error';
        note.textContent = 'Mermaid 图表未能渲染 · ' + String(error.message || error).split('\n')[0].slice(0, 140);
        block.before(note);
        block.hidden = false;
      } finally {
        scratch.remove();
      }
    }
  }
  dark.addEventListener('change', draw);
  await draw();
};
