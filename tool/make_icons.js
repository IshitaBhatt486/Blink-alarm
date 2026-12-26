// Draws the eyes icon: docs/icon.png (rounded) and every iOS app icon. Run: node tool/make_icons.js
// The Android icon is a vector: android/app/src/main/res/drawable/ic_launcher_foreground.xml
const fs = require('fs'), path = require('path'), zlib = require('zlib');
const root = path.join(__dirname, '..'), BG = [20, 21, 31], INK = [243, 242, 250], SS = 6;

/** Colour at (x, y) in a 1x1 icon, or null outside the rounded corners. */
function at(x, y, corner) {
  if (corner) {
    const dx = Math.max(corner - x, x - 1 + corner, 0), dy = Math.max(corner - y, y - 1 + corner, 0);
    if (dx * dx + dy * dy > corner * corner) return null;
  }
  for (const cx of [0.295, 0.705]) {
    if (Math.hypot(x - cx, y - 0.528) < 0.08) return BG;
    if (Math.hypot(x - cx, y - 0.5) < 0.185) return INK;
  }
  return BG;
}
function chunk(type, data) {
  const b = Buffer.alloc(data.length + 12);
  b.writeUInt32BE(data.length); b.write(type, 4, 'latin1'); data.copy(b, 8);
  b.writeUInt32BE(zlib.crc32(b.subarray(4, data.length + 8)), data.length + 8);
  return b;
}
function png(size, corner = 0) {
  const ch = corner ? 4 : 3, raw = Buffer.alloc(size * (size * ch + 1)); // iOS icons must have no alpha channel.
  for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) {
    const sum = [0, 0, 0]; let n = 0;
    for (let i = 0; i < SS * SS; i++) {
      const c = at((x + (i % SS + 0.5) / SS) / size, (y + (Math.floor(i / SS) + 0.5) / SS) / size, corner);
      if (c) { n++; c.forEach((v, k) => { sum[k] += v; }); }
    }
    const p = y * (size * ch + 1) + 1 + x * ch;
    for (let k = 0; k < 3; k++) raw[p + k] = n ? Math.round(sum[k] / n) : 0;
    if (corner) raw[p + 3] = Math.round(255 * n / (SS * SS));
  }
  const h = Buffer.alloc(13); h.writeUInt32BE(size, 0); h.writeUInt32BE(size, 4); h[8] = 8; h[9] = corner ? 6 : 2;
  return Buffer.concat([Buffer.from('\x89PNG\r\n\x1a\n', 'latin1'), chunk('IHDR', h), chunk('IDAT', zlib.deflateSync(raw, { level: 9 })), chunk('IEND', Buffer.alloc(0))]);
}
fs.writeFileSync(path.join(root, 'docs/icon.png'), png(256, 0.225));
const set = path.join(root, 'ios/Runner/Assets.xcassets/AppIcon.appiconset');
for (const i of JSON.parse(fs.readFileSync(path.join(set, 'Contents.json'))).images)
  fs.writeFileSync(path.join(set, i.filename), png(Math.round(parseFloat(i.size) * parseFloat(i.scale))));
