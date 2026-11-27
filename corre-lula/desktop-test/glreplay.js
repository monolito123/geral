// Reproduz no WebGL (Chromium) as chamadas gravadas pelo GLRec e salva um PNG.
// Uso: node glreplay.js <arquivo.log> <saida.png> [largura altura]
const fs = require('fs');
const { chromium } = require('playwright');
(async () => {
  const [, , file, out, W = '540', H = '1170'] = process.argv;
  const cmds = fs.readFileSync(file, 'utf8').split('\n').filter(Boolean).map(l => JSON.parse(l));
  const b = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
  const p = await b.newPage({ viewport: { width: +W, height: +H } });
  await p.setContent(`<canvas id=c width=${W} height=${H} style="display:block"></canvas>`);
  await p.evaluate(() => {
    const gl = document.getElementById('c').getContext('webgl', { stencil: true, antialias: false, preserveDrawingBuffer: true, alpha: false });
    const R = window.R = { gl, sh: {}, pr: {}, buf: {}, tex: {}, loc: {}, tmp: {}, errors: [], n: 0, draws: 0 };
    const dec = s => Uint8Array.from(atob(s), c => c.charCodeAt(0));
    R.exec = c => {
      const g = gl;
      switch (c[0]) {
        case 'createShader': R.sh[c[2]] = g.createShader(c[1]); break;
        case 'shaderSource': g.shaderSource(R.sh[c[1]], c[2]); break;
        case 'compileShader': g.compileShader(R.sh[c[1]]); if (!g.getShaderParameter(R.sh[c[1]], g.COMPILE_STATUS)) R.errors.push('shader: ' + g.getShaderInfoLog(R.sh[c[1]])); break;
        case 'createProgram': R.pr[c[1]] = g.createProgram(); break;
        case 'attachShader': g.attachShader(R.pr[c[1]], R.sh[c[2]]); break;
        case 'bindAttribLocation': g.bindAttribLocation(R.pr[c[1]], c[2], c[3]); break;
        case 'linkProgram': g.linkProgram(R.pr[c[1]]); if (!g.getProgramParameter(R.pr[c[1]], g.LINK_STATUS)) R.errors.push('link: ' + g.getProgramInfoLog(R.pr[c[1]])); break;
        case 'uniformLocation': R.loc[c[3]] = g.getUniformLocation(R.pr[c[1]], c[2]); if (R.loc[c[3]] === null) R.errors.push('uniform ausente: ' + c[2]); break;
        case 'createBuffer': R.buf[c[1]] = g.createBuffer(); break;
        case 'deleteBuffer': g.deleteBuffer(R.buf[c[1]]); break;
        case 'bindBuffer': g.bindBuffer(c[1], c[2] ? R.buf[c[2]] : null); break;
        case 'bufferData': g.bufferData(c[1], dec(c[2]), c[3]); break;
        case 'depthFunc': g.depthFunc(c[1]); break;
        case 'cullFace': g.cullFace(c[1]); break;
        case 'frontFace': g.frontFace(c[1]); break;
        case 'blendFunc': g.blendFunc(c[1], c[2]); break;
        case 'useProgram': g.useProgram(R.pr[c[1]]); break;
        case 'enableVertexAttribArray': g.enableVertexAttribArray(c[1]); break;
        case 'disableVertexAttribArray': g.disableVertexAttribArray(c[1]); break;
        case 'createTexture': R.tex[c[1]] = g.createTexture(); break;
        case 'bindTexture': g.bindTexture(c[1], R.tex[c[2]]); break;
        case 'pixelStorei': g.pixelStorei(c[1], c[2]); break;
        case 'texImage2D': g.texImage2D(c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8], dec(c[9])); break;
        case 'generateMipmap': g.generateMipmap(c[1]); break;
        case 'texParameteri': g.texParameteri(c[1], c[2], c[3]); break;
        case 'viewport': g.viewport(c[1], c[2], c[3], c[4]); break;
        case 'depthMask': g.depthMask(c[1]); break;
        case 'clearColor': g.clearColor(c[1], c[2], c[3], c[4]); break;
        case 'stencilMask': g.stencilMask(c[1]); break;
        case 'clearStencil': g.clearStencil(c[1]); break;
        case 'clear': g.clear(c[1]); break;
        case 'enable': g.enable(c[1]); break;
        case 'disable': g.disable(c[1]); break;
        case 'uniformMatrix4fv': g.uniformMatrix4fv(R.loc[c[1]], c[2], new Float32Array(c[3])); break;
        case 'uniform1f': g.uniform1f(R.loc[c[1]], c[2]); break;
        case 'uniform2f': g.uniform2f(R.loc[c[1]], c[2], c[3]); break;
        case 'uniform3f': g.uniform3f(R.loc[c[1]], c[2], c[3], c[4]); break;
        case 'uniform4f': g.uniform4f(R.loc[c[1]], c[2], c[3], c[4], c[5]); break;
        case 'uniform1i': g.uniform1i(R.loc[c[1]], c[2]); break;
        case 'vertexAttribPointer': g.vertexAttribPointer(c[1], c[2], c[3], c[4], c[5], c[6]); break;
        case 'clientAttrib': {
          if (!R.tmp[c[1]]) R.tmp[c[1]] = g.createBuffer();
          g.bindBuffer(g.ARRAY_BUFFER, R.tmp[c[1]]);
          g.bufferData(g.ARRAY_BUFFER, dec(c[4]), g.STREAM_DRAW);
          g.vertexAttribPointer(c[1], c[2], g.FLOAT, false, c[3], 0);
          g.bindBuffer(g.ARRAY_BUFFER, null);
          break;
        }
        case 'drawElements': g.drawElements(c[1], c[2], c[3], c[4]); R.draws++; break;
        case 'stencilFunc': g.stencilFunc(c[1], c[2], c[3]); break;
        case 'stencilOp': g.stencilOp(c[1], c[2], c[3]); break;
        case 'activeTexture': g.activeTexture(c[1]); break;
        default: R.errors.push('desconhecido: ' + c[0]);
      }
      const e = g.getError();
      if (e && R.errors.length < 40) R.errors.push('GL erro 0x' + e.toString(16) + ' em #' + R.n + ' ' + c[0]);
      R.n++;
    };
  });
  for (let i = 0; i < cmds.length; i += 400) {
    await p.evaluate(batch => batch.forEach(c => window.R.exec(c)), cmds.slice(i, i + 400));
  }
  const info = await p.evaluate(() => ({ n: R.n, draws: R.draws, errors: R.errors, ctx: R.gl.getContextAttributes().stencil }));
  console.log(JSON.stringify(info, null, 1));
  await p.locator('#c').screenshot({ path: out });
  await b.close();
})();
