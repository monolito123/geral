const { chromium } = require('playwright'); const zlib = require('zlib'); const fs = require('fs');
(async () => {
  const b = await chromium.launch(); const p = await b.newPage(); await p.goto('about:blank');
  const r = await p.evaluate(async () => {
    const mk = async (prefer) => {
      const pc = new RTCPeerConnection({ bundlePolicy: 'max-bundle' });
      const v = pc.addTransceiver('video', { direction: 'sendonly' }); pc.addTransceiver('audio', { direction: 'sendrecv' });
      if (prefer) { const caps = RTCRtpSender.getCapabilities('video').codecs.filter(c => /VP8|VP9|H264|AV1|rtx/i.test(c.mimeType));
        const pick = []; for (const m of ['video/H264', 'video/VP8', 'video/rtx']) { const c = caps.find(x => x.mimeType === m); if (c) pick.push(c); }
        v.setCodecPreferences(pick);
        const ac = RTCRtpSender.getCapabilities('audio').codecs.filter(c => /opus/i.test(c.mimeType)); pc.getTransceivers()[1].setCodecPreferences(ac); }
      pc.createDataChannel('ctl', { negotiated: true, id: 0 }); const o = await pc.createOffer(); pc.close(); return o.sdp; };
    const data = async () => { const pc = new RTCPeerConnection(); pc.createDataChannel('ctl', { negotiated: true, id: 0 }); const o = await pc.createOffer(); pc.close(); return o.sdp; };
    return { full: await mk(false), trimmed: await mk(true), data: await data() };
  });
  for (const k in r) { const z = zlib.deflateRawSync(Buffer.from(r[k]), { level: 9 }); fs.writeFileSync(`sdp_${k}.bin`, z); fs.writeFileSync(`sdp_${k}.txt`, r[k]); console.log(k, 'sdp', r[k].length, 'bytes, deflated', z.length); }
  await b.close();
})();
