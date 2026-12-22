// Draws the woydo app icon (1024x1024, opaque RGB PNG) with per-pixel math.
// No dependencies: PNG chunks, CRC32 and zlib (Bun.deflateSync) are done here.
// Run: bun scripts/make-icon.ts

import { mkdirSync } from "node:fs";
import { dirname } from "node:path";

const W = 1024;
const H = 1024;
const OUT = `${import.meta.dir}/../Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`;

type RGB = [number, number, number];

const GRAD_TOP: RGB = [12, 38, 104]; // deep blue
const GRAD_BOTTOM: RGB = [14, 150, 150]; // teal
const WHITE: RGB = [255, 255, 255];
const LED: RGB = [72, 232, 150]; // status green

// Router body: rounded rectangle, lower middle.
const BODY = { cx: 512, cy: 666, hx: 230, hy: 80, r: 40 };
const LEDS = [
  { x: 610, y: 666, r: 16 },
  { x: 660, y: 666, r: 16 },
  { x: 710, y: 666, r: 16 },
];

// Wi-Fi waves: concentric arcs centred just above the body, opening upward.
const ARC = { ox: 512, oy: 586, thick: 40, half: 0.87 /* ~50 degrees */ };
const ARC_RADII = [120, 200, 280];

const clamp01 = (v: number) => (v < 0 ? 0 : v > 1 ? 1 : v);
const mix = (a: number, b: number, t: number) => a + (b - a) * t;
// Coverage for a signed distance d (negative inside): 1 px anti-aliased ramp.
const cover = (d: number) => clamp01(0.5 - d);

function roundRectSdf(px: number, py: number): number {
  const qx = Math.abs(px - BODY.cx) - (BODY.hx - BODY.r);
  const qy = Math.abs(py - BODY.cy) - (BODY.hy - BODY.r);
  const ox = Math.max(qx, 0);
  const oy = Math.max(qy, 0);
  return Math.hypot(ox, oy) + Math.min(Math.max(qx, qy), 0) - BODY.r;
}

function arcSdf(px: number, py: number, r: number): number {
  const dx = px - ARC.ox;
  const dy = py - ARC.oy;
  const dist = Math.hypot(dx, dy);
  // Angle from straight up, positive to the right.
  const theta = Math.atan2(dx, -dy);
  if (Math.abs(theta) <= ARC.half) {
    return Math.abs(dist - r) - ARC.thick / 2;
  }
  // Outside the opening: round caps at both ends.
  const aL = -ARC.half;
  const aR = ARC.half;
  const lx = ARC.ox + r * Math.sin(aL);
  const ly = ARC.oy - r * Math.cos(aL);
  const rx = ARC.ox + r * Math.sin(aR);
  const ry = ARC.oy - r * Math.cos(aR);
  const dl = Math.hypot(px - lx, py - ly);
  const dr = Math.hypot(px - rx, py - ry);
  return Math.min(dl, dr) - ARC.thick / 2;
}

function circleSdf(px: number, py: number, cx: number, cy: number, r: number): number {
  return Math.hypot(px - cx, py - cy) - r;
}

function layer(c: RGB, a: number, col: RGB): RGB {
  return [mix(c[0], col[0], a), mix(c[1], col[1], a), mix(c[2], col[2], a)];
}

// Raw image: each row is a filter byte (0 = None) followed by RGB triples.
const rowLen = 1 + W * 3;
const raw = new Uint8Array(H * rowLen);

for (let y = 0; y < H; y++) {
  const t = y / (H - 1);
  const bgTop = [
    mix(GRAD_TOP[0], GRAD_BOTTOM[0], t),
    mix(GRAD_TOP[1], GRAD_BOTTOM[1], t),
    mix(GRAD_TOP[2], GRAD_BOTTOM[2], t),
  ] as RGB;
  const rowOff = y * rowLen;
  raw[rowOff] = 0;
  for (let x = 0; x < W; x++) {
    const px = x + 0.5;
    const py = y + 0.5;
    let c: RGB = bgTop;

    for (const r of ARC_RADII) {
      c = layer(c, cover(arcSdf(px, py, r)), WHITE);
    }
    c = layer(c, cover(roundRectSdf(px, py)), WHITE);
    for (const led of LEDS) {
      c = layer(c, cover(circleSdf(px, py, led.x, led.y, led.r)), LED);
    }

    const o = rowOff + 1 + x * 3;
    raw[o] = Math.round(clamp01(c[0] / 255) * 255);
    raw[o + 1] = Math.round(clamp01(c[1] / 255) * 255);
    raw[o + 2] = Math.round(clamp01(c[2] / 255) * 255);
  }
}

// CRC32 (PNG polynomial 0xEDB88320).
const CRC_TABLE = (() => {
  const table = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) {
      c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    }
    table[n] = c >>> 0;
  }
  return table;
})();

function crc32(bytes: Uint8Array): number {
  let c = 0xffffffff;
  for (let i = 0; i < bytes.length; i++) {
    c = CRC_TABLE[(c ^ bytes[i]) & 0xff] ^ (c >>> 8);
  }
  return (c ^ 0xffffffff) >>> 0;
}

function chunk(type: string, data: Uint8Array): Uint8Array {
  const out = new Uint8Array(12 + data.length);
  const dv = new DataView(out.buffer);
  dv.setUint32(0, data.length);
  for (let i = 0; i < 4; i++) out[4 + i] = type.charCodeAt(i);
  out.set(data, 8);
  dv.setUint32(8 + data.length, crc32(out.subarray(4, 8 + data.length)));
  return out;
}

const ihdr = new Uint8Array(13);
const ihdrView = new DataView(ihdr.buffer);
ihdrView.setUint32(0, W);
ihdrView.setUint32(4, H);
ihdr[8] = 8; // bit depth
ihdr[9] = 2; // colour type: RGB, no alpha
ihdr[10] = 0; // compression
ihdr[11] = 0; // filter method
ihdr[12] = 0; // interlace

// Bun.deflateSync yields raw deflate; PNG IDAT needs the zlib wrapper:
// 2-byte header, deflate stream, big-endian Adler-32 of the uncompressed data.
const rawDeflate = Bun.deflateSync(raw, { level: 9 });
function adler32(bytes: Uint8Array): number {
  let a = 1;
  let b = 0;
  const MOD = 65521;
  for (let i = 0; i < bytes.length; i++) {
    a = (a + bytes[i]) % MOD;
    b = (b + a) % MOD;
  }
  return ((b << 16) | a) >>> 0;
}
const idatData = new Uint8Array(2 + rawDeflate.length + 4);
idatData[0] = 0x78;
idatData[1] = 0xda; // header for level 9 (FLEVEL 3), FCHECK valid
idatData.set(rawDeflate, 2);
new DataView(idatData.buffer).setUint32(2 + rawDeflate.length, adler32(raw));

const signature = new Uint8Array([137, 80, 78, 71, 13, 10, 26, 10]);
const parts = [
  signature,
  chunk("IHDR", ihdr),
  chunk("IDAT", idatData),
  chunk("IEND", new Uint8Array(0)),
];
const total = parts.reduce((n, p) => n + p.length, 0);
const png = new Uint8Array(total);
let pos = 0;
for (const p of parts) {
  png.set(p, pos);
  pos += p.length;
}

mkdirSync(dirname(OUT), { recursive: true });
await Bun.write(OUT, png);
console.log(`wrote ${OUT} (${png.length} bytes)`);
