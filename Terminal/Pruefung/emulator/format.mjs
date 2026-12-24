/** Ein Fall: {cols, rows, scrollback, conpty, steps}. Schritt: Buffer (Ausgabe, genau ein Stück), [c, r] (Größe) oder null (Bild festhalten). */
export function pack(f) {
  const parts = [], head = Buffer.alloc(12);
  head.writeUInt16LE(f.cols, 0); head.writeUInt16LE(f.rows, 2); head.writeUInt32LE(f.scrollback, 4); head.writeUInt8(f.conpty ? 1 : 0, 8); head.writeUInt8(0, 9); head.writeUInt16LE(0, 10);
  for (const s of f.steps) {
    const h = Buffer.alloc(5);
    if (s === null) { h[0] = 2; parts.push(h); }
    else if (Array.isArray(s)) { h[0] = 1; h.writeUInt16LE(s[0], 1); h.writeUInt16LE(s[1], 3); parts.push(h); }
    else { h[0] = 0; h.writeUInt32LE(s.length, 1); parts.push(h, s); }
  }
  const body = Buffer.concat([head, ...parts]), len = Buffer.alloc(4);
  len.writeUInt32LE(body.length, 0);
  return Buffer.concat([len, body]);
}
export function unpack(b) {
  let i = 12; const f = { cols: b.readUInt16LE(0), rows: b.readUInt16LE(2), scrollback: b.readUInt32LE(4), conpty: b[8] === 1, steps: [] };
  while (i < b.length) { const k = b[i]; if (k === 2) f.steps.push(null); else if (k === 1) f.steps.push([b.readUInt16LE(i + 1), b.readUInt16LE(i + 3)]); else { const n = b.readUInt32LE(i + 1); f.steps.push(b.subarray(i + 5, i + 5 + n)); i += n; } i += 5; }
  return f;
}
