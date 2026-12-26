// Builds docs/demo.svg, the README animation. Run: node tool/make_demo.js
const fs = require('fs'), path = require('path');
const root = path.join(__dirname, '..');
const font = fs.readFileSync(path.join(root, 'assets/fonts/Figtree.ttf')).toString('base64');
const LOOP = 12; // seconds
const C = { bg: '#14151F', ink: '#F3F2FA', muted: '#A5A6BD', amber: '#F5B34C', dusk: '#ABADFF', line: '#34364B' };

let css = '';
/** Animates [selector] through [seconds, declarations] stops over the loop. */
function track(sel, stops, ease = 'cubic-bezier(.3,.7,.2,1)') {
  const name = 'k' + sel.replace(/\W/g, '');
  css += `@keyframes ${name}{${stops.map(([t, d]) => `${+(t / LOOP * 100).toFixed(2)}%{${d}}`).join('')}}\n`;
  css += `${sel}{animation:${name} ${LOOP}s ${ease} infinite;animation-delay:var(--t,0s)}\n`;
}
/** Fades in with a small rise, holds, then fades out. */
const show = (sel, ...spans) => track(sel, [[0, 'opacity:0;transform:translateY(10px)'],
  ...spans.flatMap(([a, b]) => [[a, 'opacity:0;transform:translateY(10px)'], [a + 0.35, 'opacity:1;transform:none'],
    [b, 'opacity:1;transform:none'], [b + 0.25, 'opacity:0;transform:translateY(-6px)']]), [LOOP, 'opacity:0;transform:translateY(10px)']]);

const lid = (y) => `transform:translateY(${y}px)`;
track('.lid', [[0, lid(36)], [1.3, lid(36)], [1.6, lid(0)], [2.6, lid(0)], [2.7, lid(84)], [2.8, lid(0)], [4.6, lid(0)], [4.7, lid(84)],
  [4.8, lid(0)], [6.6, lid(0)], [7.5, lid(30)], [7.8, lid(22)], [8.5, lid(84)], [11.5, lid(84)], [11.9, lid(36)], [12, lid(36)]]);
track('.shut', [[0, 'opacity:0'], [8.4, 'opacity:0'], [8.6, 'opacity:1'], [11.4, 'opacity:1'], [11.6, 'opacity:0'], [12, 'opacity:0']]);
track('.ripple', [[0, 'opacity:0;transform:scale(.6)'], [1.2, 'opacity:0;transform:scale(.6)'], [1.35, 'opacity:.7;transform:scale(.8)'],
  [2.4, 'opacity:0;transform:scale(1.7)'], [12, 'opacity:0;transform:scale(1.7)']]);
show('.time', [0, 1.2]);
show('.ask', [1.5, 3.7], [6, 8.3]);
show('.btn', [1.7, 3.7], [6.1, 8.3]);
track('.press', [[0, 'transform:none'], [3.1, 'transform:none'], [3.25, 'transform:scale(.93)'], [3.45, 'transform:none'], [12, 'transform:none']]);
track('.touch', [[0, 'opacity:0;transform:scale(.4)'], [3.05, 'opacity:0;transform:scale(.4)'], [3.25, 'opacity:.35;transform:scale(1)'],
  [3.6, 'opacity:0;transform:scale(1.5)'], [12, 'opacity:0;transform:scale(1.5)']]);
track('.bar', [[0, 'transform:scaleX(1)'], [1.7, 'transform:scaleX(1)'], [3.2, 'transform:scaleX(.72)'], [3.7, 'transform:scaleX(.72)'],
  [4.2, 'transform:scaleX(1)'], [6.2, 'transform:scaleX(1)'], [8.2, 'transform:scaleX(0)'], [8.9, 'transform:scaleX(0)'], [9, 'transform:scaleX(1)'], [12, 'transform:scaleX(1)']], 'linear');
show('.up', [3.95, 5.75]);
show('.out', [8.6, 11.3]);

const eye = (x) => `<circle cx="${x}" cy="128" r="40" fill="${C.ink}"/><circle cx="${x}" cy="134" r="17" fill="${C.bg}"/>`;
const arc = (x) => `<path d="M${x - 32} 124q32 34 64 0" fill="none" stroke="${C.ink}" stroke-width="9" stroke-linecap="round"/>`;
const result = (cls, color, title, alarm) => `<g class="${cls}"><text y="238" class="big">${title}</text>
<rect x="290" y="270" width="220" height="56" rx="16" fill="${color}" fill-opacity=".16"/><text y="306" class="mid" fill="${color}">Alarm at ${alarm}</text></g>`;

const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 800 400" role="img" aria-labelledby="t d">
<title id="t">Blink in twelve seconds</title>
<desc id="d">At 11 PM a quiet nudge asks "Still awake?". Tapping "I'm awake" sets an alarm for 9:00. Not replying sets one for 6:30.</desc>
<style>
@font-face{font-family:Figtree;src:url(data:font/ttf;base64,${font});font-weight:300 900}
text{font-family:Figtree,system-ui,sans-serif;text-anchor:middle;transform:translateX(400px)}
.big{font-size:42px;font-weight:600;letter-spacing:-1px;fill:${C.ink}}.mid{font-size:21px;font-weight:600}
g,rect,circle{transform-box:fill-box;transform-origin:center}.bar{transform-origin:left}
${css}
@media (prefers-reduced-motion:reduce){*{animation:none!important}.time,.up,.out,.shut,.ripple,.touch{opacity:0}}
</style>
<clipPath id="c"><rect x="300" y="86" width="200" height="84"/></clipPath>
<rect width="800" height="400" rx="28" fill="${C.bg}"/>
<circle class="ripple" cx="400" cy="128" r="92" fill="none" stroke="${C.amber}" stroke-width="3" opacity="0"/>
${eye(352)}${eye(448)}
<g clip-path="url(#c)"><rect class="lid" x="300" y="2" width="200" height="84" fill="${C.bg}"/></g>
<g class="shut" opacity="0">${arc(352)}${arc(448)}</g>
<g class="time" opacity="0"><text y="238" class="big">11:00 PM</text></g>
<g class="ask"><text y="238" class="big">Still awake?</text></g>
<g class="btn"><g class="press"><rect x="300" y="270" width="200" height="56" rx="16" fill="${C.ink}"/><text y="305" class="mid" fill="${C.bg}">I'm awake</text></g>
<circle class="touch" cx="400" cy="298" r="30" fill="${C.amber}" opacity="0"/>
<rect x="300" y="346" width="200" height="5" rx="2.5" fill="${C.line}"/><rect class="bar" x="300" y="346" width="200" height="5" rx="2.5" fill="${C.muted}"/></g>
${result('up', C.amber, "You're up. Sleep in", '9:00')}
${result('out', C.dusk, 'Out cold. Up early', '6:30')}
</svg>
`;
fs.writeFileSync(path.join(root, 'docs/demo.svg'), svg);
