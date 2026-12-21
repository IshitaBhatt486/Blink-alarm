// Generates the bundled sounds, so the app ships no third-party audio. Run: node tool/make_sounds.js
const fs = require('fs'), path = require('path');
const RATE = 22050, out = path.join(__dirname, '..', 'assets', 'sounds');

function render(name, seconds, notes) {
  const n = Math.round(seconds * RATE), mix = new Float64Array(n);
  for (const { at, freq, len, gain = 1, partials = [[1, 1]], glide = 1, attack = 0.008 } of notes) {
    const phase = partials.map(() => 0);
    for (let i = 0; i < len * RATE; i++) {
      const p = Math.round(at * RATE) + i; if (p >= n) break;
      const t = i / RATE, f = freq * Math.pow(glide, t / len);
      const env = Math.min(1, t / attack) * Math.exp(-5 * t / len) * Math.min(1, (len - t) / 0.01);
      partials.forEach(([m, a], k) => { phase[k] += 2 * Math.PI * f * m / RATE; mix[p] += Math.sin(phase[k]) * a * gain * env; });
    }
  }
  const peak = mix.reduce((a, v) => Math.max(a, Math.abs(v)), 0), b = Buffer.alloc(44 + n * 2);
  b.write('RIFF', 0); b.writeUInt32LE(36 + n * 2, 4); b.write('WAVEfmt ', 8); b.writeUInt32LE(16, 16); b.writeUInt16LE(1, 20);
  b.writeUInt16LE(1, 22); b.writeUInt32LE(RATE, 24); b.writeUInt32LE(RATE * 2, 28); b.writeUInt16LE(2, 32); b.writeUInt16LE(16, 34);
  b.write('data', 36); b.writeUInt32LE(n * 2, 40);
  mix.forEach((v, i) => b.writeInt16LE(Math.round(v / peak * 29000), 44 + i * 2));
  fs.writeFileSync(path.join(out, name + '.wav'), b);
}
const bell = [[1, 1], [2.76, 0.35], [5.4, 0.12]], wood = [[1, 1], [4, 0.25]], soft = [[1, 1], [2, 0.2]];
const seq = (step, freqs, o) => freqs.flatMap((f, i) => f ? [{ at: i * step, freq: f, ...o }] : []);

// Nudges: short and played once.
render('drop', 0.5, [{ at: 0, freq: 520, len: 0.35, glide: 1.9 }]);
render('chime', 1.6, seq(0.16, [784, 1175], { len: 1.4, partials: bell }));
render('bubble', 0.6, [{ at: 0, freq: 380, len: 0.18, glide: 1.7 }, { at: 0.17, freq: 520, len: 0.25, glide: 1.7 }]);
render('hum', 1.4, [{ at: 0, freq: 294, len: 1.4, partials: soft, attack: 0.3 }, { at: 0, freq: 440, len: 1.4, gain: 0.6, partials: soft, attack: 0.4 }]);
// Alarms: looped until answered.
render('sunrise', 4, seq(0.25, [392, 494, 587, 784, 587, 784, 988, 0, 440, 523, 659, 880, 659, 880, 1047, 0], { len: 0.9, partials: soft }));
render('marimba', 2.4, seq(0.15, [523, 0, 659, 784, 0, 659, 880, 0, 784, 0, 659, 523, 0, 659, 0, 0], { len: 0.45, partials: wood }));
render('bells', 3.2, seq(0.4, [880, 1109, 1319, 1109, 988, 1319, 1480, 0], { len: 1.4, partials: bell }));
render('pulse', 1.6, seq(0.13, [988, 988, 988, 988, 0, 0, 0, 1319, 1319, 1319, 1319, 0], { len: 0.12, partials: [[1, 1], [3, 0.3]] }));
