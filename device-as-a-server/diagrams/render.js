const { chromium } = require('playwright'); const fs = require('fs'); const path = require('path');
(async () => {
  const b = await chromium.launch(); const files = fs.readdirSync('.').filter(f => f.endsWith('.mmd')).sort(); let bad = 0;
  await Promise.all(files.map(async f => {
    const p = await b.newPage({ viewport: { width: 760, height: 900 } });
    await p.setContent('<body style="margin:12px;background:#fff"><div id="o" style="width:700px"></div></body>');
    await p.addScriptTag({ path: path.resolve('node_modules/mermaid/dist/mermaid.min.js') });
    const r = await p.evaluate(async src => { try { mermaid.initialize({ startOnLoad: false, theme: 'neutral', securityLevel: 'strict' }); await mermaid.parse(src); const { svg } = await mermaid.render('g', src); document.getElementById('o').innerHTML = svg; return 'ok'; } catch (e) { return 'ERR ' + e.message; } }, fs.readFileSync(f, 'utf8'));
    if (r !== 'ok') bad++; console.log(f, r); await p.locator('#o').screenshot({ path: f.replace('.mmd', '.png') });
  })); await b.close(); process.exit(bad ? 1 : 0);
})();
