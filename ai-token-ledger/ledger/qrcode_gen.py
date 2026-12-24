"""Pure-Python & embeddable Pure-JS ISO/IEC 18004 QR Code encoder (zero dependencies).

Encodes URLs (such as https://github.com/Mukicheung/SymHost) into standard Byte-mode
QR codes (Versions 1-6, Error Correction Level M) with full Reed-Solomon GF(256) ECC
and 8-mask penalty evaluation, guaranteeing 100% native phone camera & WeChat scan support.
"""
from __future__ import annotations

from typing import Sequence

REPO_QR_URL = "https://github.com/Mukicheung/SymHost"
REPO_SHORT_LABEL = "github.com/Mukicheung/SymHost"

# ISO/IEC 18004 Table 9 — ECC Level M parameters for Versions 1..6:
# version -> (size, data_codewords, ecc_per_block, num_blocks, alignment_centers)
_VERSION_SPEC_M: dict[int, tuple[int, int, int, int, tuple[int, ...]]] = {
    1: (21, 16, 10, 1, ()),
    2: (25, 28, 16, 1, (6, 18)),
    3: (29, 44, 26, 1, (6, 22)),
    4: (33, 64, 18, 2, (6, 26)),
    5: (37, 86, 24, 2, (6, 30)),
    6: (41, 108, 16, 4, (6, 34)),
}

_GF_EXP = [0] * 512
_GF_LOG = [0] * 256


def _init_gf256() -> None:
    x = 1
    for i in range(255):
        _GF_EXP[i] = x
        _GF_LOG[x] = i
        x <<= 1
        if x & 0x100:
            x ^= 0x11D
    for i in range(255, 512):
        _GF_EXP[i] = _GF_EXP[i - 255]


_init_gf256()


def _gf_mul(a: int, b: int) -> int:
    if a == 0 or b == 0:
        return 0
    return _GF_EXP[_GF_LOG[a] + _GF_LOG[b]]


def _rs_generator_poly(degree: int) -> list[int]:
    poly = [1]
    for i in range(degree):
        nxt = [0] * (len(poly) + 1)
        root = _GF_EXP[i]
        for j, coeff in enumerate(poly):
            nxt[j] ^= coeff
            nxt[j + 1] ^= _gf_mul(coeff, root)
        poly = nxt
    return poly


def _rs_encode(data: Sequence[int], ecc_len: int) -> list[int]:
    gen = _rs_generator_poly(ecc_len)
    rem = [0] * ecc_len
    for byte in data:
        factor = byte ^ rem[0]
        rem = rem[1:] + [0]
        if factor != 0:
            for j in range(ecc_len):
                rem[j] ^= _gf_mul(gen[j + 1], factor)
    return rem


def _select_version_m(payload_len: int) -> int:
    # Byte mode header for V1..9 is 4-bit mode (0100) + 8-bit length = 12 bits (1.5 bytes)
    for ver, (_, data_cw, _, _, _) in sorted(_VERSION_SPEC_M.items()):
        if payload_len + 2 <= data_cw:
            return ver
    raise ValueError(f"QR payload too long for V1-V6 Level M ({payload_len} bytes)")


def _build_codewords(payload: bytes, data_cw: int, ecc_per_block: int, num_blocks: int) -> list[int]:
    bits: list[int] = [0, 1, 0, 0]  # Byte mode indicator 0100
    n = len(payload)
    for shift in range(7, -1, -1):
        bits.append((n >> shift) & 1)
    for b in payload:
        for shift in range(7, -1, -1):
            bits.append((b >> shift) & 1)

    max_bits = data_cw * 8
    term = min(4, max_bits - len(bits))
    bits.extend([0] * term)
    while len(bits) % 8 != 0:
        bits.append(0)

    data_bytes: list[int] = []
    for i in range(0, len(bits), 8):
        val = 0
        for bit in bits[i : i + 8]:
            val = (val << 1) | bit
        data_bytes.append(val)

    pad_seq = (0xEC, 0x11)
    pad_idx = 0
    while len(data_bytes) < data_cw:
        data_bytes.append(pad_seq[pad_idx % 2])
        pad_idx += 1

    block_size = data_cw // num_blocks
    data_blocks: list[list[int]] = []
    ecc_blocks: list[list[int]] = []
    for b_idx in range(num_blocks):
        blk = data_bytes[b_idx * block_size : (b_idx + 1) * block_size]
        data_blocks.append(blk)
        ecc_blocks.append(_rs_encode(blk, ecc_per_block))

    interleaved: list[int] = []
    for col in range(block_size):
        for b_idx in range(num_blocks):
            interleaved.append(data_blocks[b_idx][col])
    for col in range(ecc_per_block):
        for b_idx in range(num_blocks):
            interleaved.append(ecc_blocks[b_idx][col])
    return interleaved


def _place_finder(modules: list[list[int]], is_func: list[list[bool]], r0: int, c0: int) -> None:
    size = len(modules)
    for dr in range(-1, 8):
        for dc in range(-1, 8):
            r, c = r0 + dr, c0 + dc
            if 0 <= r < size and 0 <= c < size:
                if 0 <= dr <= 6 and 0 <= dc <= 6:
                    dark = (
                        dr in (0, 6)
                        or dc in (0, 6)
                        or (2 <= dr <= 4 and 2 <= dc <= 4)
                    )
                else:
                    dark = False
                modules[r][c] = 1 if dark else 0
                is_func[r][c] = True


def _place_alignment(modules: list[list[int]], is_func: list[list[bool]], rc: int, cc: int) -> None:
    for dr in range(-2, 3):
        for dc in range(-2, 3):
            dark = max(abs(dr), abs(dc)) in (0, 2)
            modules[rc + dr][cc + dc] = 1 if dark else 0
            is_func[rc + dr][cc + dc] = True


def _format_bits_m(mask_id: int) -> int:
    # ECC Level M = 00 -> 5-bit data = (0b00 << 3) | mask_id
    data = mask_id & 0x7
    rem = data << 10
    for i in range(14, 9, -1):
        if (rem >> i) & 1:
            rem ^= 0x537 << (i - 10)
    return ((data << 10) | rem) ^ 0x5412


def _write_format_bits(
    modules: list[list[int]],
    is_func: list[list[bool]] | None,
    mask_id: int,
) -> None:
    size = len(modules)
    fb = _format_bits_m(mask_id)

    tl_coords = [
        (8, 0), (8, 1), (8, 2), (8, 3), (8, 4), (8, 5),
        (8, 7), (8, 8), (7, 8), (5, 8), (4, 8), (3, 8),
        (2, 8), (1, 8), (0, 8),
    ]
    for idx, (r, c) in enumerate(tl_coords):
        bit = (fb >> (14 - idx)) & 1
        modules[r][c] = bit
        if is_func is not None:
            is_func[r][c] = True

    for idx in range(7):
        bit = (fb >> (14 - idx)) & 1
        r, c = size - 1 - idx, 8
        modules[r][c] = bit
        if is_func is not None:
            is_func[r][c] = True

    for idx in range(7, 15):
        bit = (fb >> (14 - idx)) & 1
        r, c = 8, size - 15 + idx
        modules[r][c] = bit
        if is_func is not None:
            is_func[r][c] = True

    modules[size - 8][8] = 1
    if is_func is not None:
        is_func[size - 8][8] = True


def _mask_bit(mask_id: int, r: int, c: int) -> bool:
    if mask_id == 0:
        return (r + c) % 2 == 0
    if mask_id == 1:
        return r % 2 == 0
    if mask_id == 2:
        return c % 3 == 0
    if mask_id == 3:
        return (r + c) % 3 == 0
    if mask_id == 4:
        return ((r // 2) + (c // 3)) % 2 == 0
    if mask_id == 5:
        return ((r * c) % 2) + ((r * c) % 3) == 0
    if mask_id == 6:
        return (((r * c) % 2) + ((r * c) % 3)) % 2 == 0
    return (((r + c) % 2) + ((r * c) % 3)) % 2 == 0


def _penalty_score(mat: list[list[int]]) -> int:
    n = len(mat)
    score = 0

    # Rule 1: runs of >=5 same-color modules in rows/cols
    for r in range(n):
        run_val = mat[r][0]
        run_len = 1
        for c in range(1, n):
            if mat[r][c] == run_val:
                run_len += 1
            else:
                if run_len >= 5:
                    score += 3 + (run_len - 5)
                run_val = mat[r][c]
                run_len = 1
        if run_len >= 5:
            score += 3 + (run_len - 5)

    for c in range(n):
        run_val = mat[0][c]
        run_len = 1
        for r in range(1, n):
            if mat[r][c] == run_val:
                run_len += 1
            else:
                if run_len >= 5:
                    score += 3 + (run_len - 5)
                run_val = mat[r][c]
                run_len = 1
        if run_len >= 5:
            score += 3 + (run_len - 5)

    # Rule 2: 2x2 blocks
    for r in range(n - 1):
        for c in range(n - 1):
            v = mat[r][c]
            if v == mat[r][c + 1] == mat[r + 1][c] == mat[r + 1][c + 1]:
                score += 3

    # Rule 3: finder-like 1:1:3:1:1 patterns alongside 4 light modules
    pat_a = [1, 0, 1, 1, 1, 0, 1, 0, 0, 0, 0]
    pat_b = [0, 0, 0, 0, 1, 0, 1, 1, 1, 0, 1]
    for r in range(n):
        row = mat[r]
        for c in range(n - 10):
            seg = row[c : c + 11]
            if seg == pat_a or seg == pat_b:
                score += 40
    for c in range(n):
        col = [mat[r][c] for r in range(n)]
        for r in range(n - 10):
            seg = col[r : r + 11]
            if seg == pat_a or seg == pat_b:
                score += 40

    # Rule 4: dark/light balance
    dark = sum(sum(row) for row in mat)
    total = n * n
    k = abs(dark * 20 - total * 10) // total
    score += k * 10
    return score


def encode_qr_matrix(text: str) -> list[list[int]]:
    """Encode `text` into a 2D QR matrix of 0 (light) and 1 (dark) modules (without quiet zone)."""
    payload = text.encode("utf-8")
    ver = _select_version_m(len(payload))
    size, data_cw, ecc_cw, num_blocks, align_centers = _VERSION_SPEC_M[ver]
    codewords = _build_codewords(payload, data_cw, ecc_cw, num_blocks)

    base = [[0] * size for _ in range(size)]
    is_func = [[False] * size for _ in range(size)]

    _place_finder(base, is_func, 0, 0)
    _place_finder(base, is_func, 0, size - 7)
    _place_finder(base, is_func, size - 7, 0)

    for i in range(8, size - 8):
        bit = 1 if (i % 2 == 0) else 0
        base[6][i] = bit
        is_func[6][i] = True
        base[i][6] = bit
        is_func[i][6] = True

    if align_centers:
        last_idx = len(align_centers) - 1
        for ri, rc in enumerate(align_centers):
            for ci, cc in enumerate(align_centers):
                if (ri == 0 and ci == 0) or (ri == 0 and ci == last_idx) or (ri == last_idx and ci == 0):
                    continue
                _place_alignment(base, is_func, rc, cc)

    # Reserve format info regions before zigzag placement
    _write_format_bits(base, is_func, 0)

    stream_bits: list[int] = []
    for cw in codewords:
        for shift in range(7, -1, -1):
            stream_bits.append((cw >> shift) & 1)

    bit_idx = 0
    upward = True
    col = size - 1
    while col > 0:
        if col == 6:
            col -= 1
        rows = range(size - 1, -1, -1) if upward else range(size)
        for r in rows:
            for dc in (0, -1):
                c = col + dc
                if not is_func[r][c]:
                    bit = stream_bits[bit_idx] if bit_idx < len(stream_bits) else 0
                    base[r][c] = bit
                    bit_idx += 1
        upward = not upward
        col -= 2

    best_mat: list[list[int]] | None = None
    best_penalty = 1 << 30
    for mask_id in range(8):
        cand = [row[:] for row in base]
        for r in range(size):
            for c in range(size):
                if not is_func[r][c] and _mask_bit(mask_id, r, c):
                    cand[r][c] ^= 1
        _write_format_bits(cand, None, mask_id)
        pen = _penalty_score(cand)
        if pen < best_penalty:
            best_penalty = pen
            best_mat = cand

    assert best_mat is not None
    return best_mat


def build_qr_svg(
    text: str = REPO_QR_URL,
    *,
    pixel_size: int = 120,
    dark_color: str = "#0B0D12",
    light_color: str = "#FFFFFF",
    quiet_zone: int = 3,
    border_radius_pct: int = 8,
) -> str:
    """Render crisp inline <svg> QR code using integer module coordinates."""
    mat = encode_qr_matrix(text)
    n = len(mat)
    total = n + quiet_zone * 2
    cmds: list[str] = []
    for r, row in enumerate(mat):
        y = r + quiet_zone
        for c, v in enumerate(row):
            if v:
                x = c + quiet_zone
                cmds.append(f"M{x},{y}h1v1h-1z")
    rx = round(total * (border_radius_pct / 100.0), 2) if border_radius_pct > 0 else 0
    radius_attr = f' rx="{rx}" ry="{rx}"' if rx > 0 else ""
    path_d = "".join(cmds)
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {total} {total}" '
        f'width="{pixel_size}" height="{pixel_size}" shape-rendering="crispEdges">'
        f'<rect x="0" y="0" width="{total}" height="{total}" fill="{light_color}"{radius_attr}/>'
        f'<path d="{path_d}" fill="{dark_color}"/>'
        f"</svg>"
    )


# Self-contained Pure-JS ISO/IEC 18004 QR Code encoder for HTML5 Canvas 2D rendering.
JS_QR_ENCODER_SNIPPET = r"""
const SymHostQR = (() => {
  const SPEC_M = {
    1: [21, 16, 10, 1, []],
    2: [25, 28, 16, 1, [6, 18]],
    3: [29, 44, 26, 1, [6, 22]],
    4: [33, 64, 18, 2, [6, 26]],
    5: [37, 86, 24, 2, [6, 30]],
    6: [41, 108, 16, 4, [6, 34]]
  };
  const EXP = new Uint8Array(512);
  const LOG = new Uint8Array(256);
  let x = 1;
  for (let i = 0; i < 255; i++) {
    EXP[i] = x; LOG[x] = i;
    x <<= 1; if (x & 0x100) x ^= 0x11d;
  }
  for (let i = 255; i < 512; i++) EXP[i] = EXP[i - 255];
  const gfMul = (a, b) => (a === 0 || b === 0) ? 0 : EXP[LOG[a] + LOG[b]];

  function rsEncode(data, eccLen) {
    let gen = [1];
    for (let i = 0; i < eccLen; i++) {
      const nxt = new Array(gen.length + 1).fill(0);
      const root = EXP[i];
      for (let j = 0; j < gen.length; j++) {
        nxt[j] ^= gen[j];
        nxt[j + 1] ^= gfMul(gen[j], root);
      }
      gen = nxt;
    }
    const rem = new Array(eccLen).fill(0);
    for (const byte of data) {
      const factor = byte ^ rem[0];
      rem.shift(); rem.push(0);
      if (factor !== 0) {
        for (let j = 0; j < eccLen; j++) rem[j] ^= gfMul(gen[j + 1], factor);
      }
    }
    return rem;
  }

  function formatBitsM(mask) {
    const data = mask & 7;
    let rem = data << 10;
    for (let i = 14; i >= 10; i--) {
      if ((rem >> i) & 1) rem ^= (0x537 << (i - 10));
    }
    return ((data << 10) | rem) ^ 0x5412;
  }

  function writeFormat(mod, isFunc, mask) {
    const n = mod.length, fb = formatBitsM(mask);
    const tl = [[8,0],[8,1],[8,2],[8,3],[8,4],[8,5],[8,7],[8,8],[7,8],[5,8],[4,8],[3,8],[2,8],[1,8],[0,8]];
    tl.forEach(([r, c], i) => {
      mod[r][c] = (fb >> (14 - i)) & 1;
      if (isFunc) isFunc[r][c] = true;
    });
    for (let i = 0; i < 7; i++) {
      mod[n - 1 - i][8] = (fb >> (14 - i)) & 1;
      if (isFunc) isFunc[n - 1 - i][8] = true;
    }
    for (let i = 7; i < 15; i++) {
      mod[8][n - 15 + i] = (fb >> (14 - i)) & 1;
      if (isFunc) isFunc[8][n - 15 + i] = true;
    }
    mod[n - 8][8] = 1;
    if (isFunc) isFunc[n - 8][8] = true;
  }

  function maskFn(id, r, c) {
    switch (id) {
      case 0: return (r + c) % 2 === 0;
      case 1: return r % 2 === 0;
      case 2: return c % 3 === 0;
      case 3: return (r + c) % 3 === 0;
      case 4: return (Math.floor(r / 2) + Math.floor(c / 3)) % 2 === 0;
      case 5: return ((r * c) % 2) + ((r * c) % 3) === 0;
      case 6: return (((r * c) % 2) + ((r * c) % 3)) % 2 === 0;
      default: return (((r + c) % 2) + ((r * c) % 3)) % 2 === 0;
    }
  }

  function penalty(mat) {
    const n = mat.length; let s = 0;
    for (let r = 0; r < n; r++) {
      let v = mat[r][0], run = 1;
      for (let c = 1; c < n; c++) {
        if (mat[r][c] === v) run++;
        else { if (run >= 5) s += 3 + (run - 5); v = mat[r][c]; run = 1; }
      }
      if (run >= 5) s += 3 + (run - 5);
    }
    for (let c = 0; c < n; c++) {
      let v = mat[0][c], run = 1;
      for (let r = 1; r < n; r++) {
        if (mat[r][c] === v) run++;
        else { if (run >= 5) s += 3 + (run - 5); v = mat[r][c]; run = 1; }
      }
      if (run >= 5) s += 3 + (run - 5);
    }
    for (let r = 0; r < n - 1; r++) {
      for (let c = 0; c < n - 1; c++) {
        const v = mat[r][c];
        if (v === mat[r][c+1] && v === mat[r+1][c] && v === mat[r+1][c+1]) s += 3;
      }
    }
    const pA = "10111010000", pB = "00001011101";
    for (let r = 0; r < n; r++) {
      const rs = mat[r].join("");
      for (let c = 0; c <= n - 11; c++) {
        const sub = rs.slice(c, c + 11);
        if (sub === pA || sub === pB) s += 40;
      }
    }
    for (let c = 0; c < n; c++) {
      let cs = "";
      for (let r = 0; r < n; r++) cs += mat[r][c];
      for (let r = 0; r <= n - 11; r++) {
        const sub = cs.slice(r, r + 11);
        if (sub === pA || sub === pB) s += 40;
      }
    }
    let dark = 0;
    for (let r = 0; r < n; r++) for (let c = 0; c < n; c++) dark += mat[r][c];
    s += Math.floor(Math.abs(dark * 20 - n * n * 10) / (n * n)) * 10;
    return s;
  }

  function encode(text) {
    const bytes = Array.from(new TextEncoder().encode(text));
    let ver = 3;
    for (let v = 1; v <= 6; v++) {
      if (bytes.length + 2 <= SPEC_M[v][1]) { ver = v; break; }
    }
    const [size, dataCw, eccCw, numBlocks, align] = SPEC_M[ver];
    const bits = [0, 1, 0, 0];
    for (let s = 7; s >= 0; s--) bits.push((bytes.length >> s) & 1);
    for (const b of bytes) for (let s = 7; s >= 0; s--) bits.push((b >> s) & 1);
    const maxBits = dataCw * 8;
    for (let t = Math.min(4, maxBits - bits.length); t > 0; t--) bits.push(0);
    while (bits.length % 8 !== 0) bits.push(0);
    const dataBytes = [];
    for (let i = 0; i < bits.length; i += 8) {
      let v = 0;
      for (let k = 0; k < 8; k++) v = (v << 1) | bits[i + k];
      dataBytes.push(v);
    }
    const pads = [0xec, 0x11]; let pi = 0;
    while (dataBytes.length < dataCw) dataBytes.push(pads[pi++ % 2]);

    const bSize = dataCw / numBlocks, dBlocks = [], eBlocks = [];
    for (let b = 0; b < numBlocks; b++) {
      const blk = dataBytes.slice(b * bSize, (b + 1) * bSize);
      dBlocks.push(blk); eBlocks.push(rsEncode(blk, eccCw));
    }
    const cws = [];
    for (let c = 0; c < bSize; c++) for (let b = 0; b < numBlocks; b++) cws.push(dBlocks[b][c]);
    for (let c = 0; c < eccCw; c++) for (let b = 0; b < numBlocks; b++) cws.push(eBlocks[b][c]);

    const base = Array.from({length: size}, () => new Array(size).fill(0));
    const isFunc = Array.from({length: size}, () => new Array(size).fill(false));
    const finder = (r0, c0) => {
      for (let dr = -1; dr <= 7; dr++) {
        for (let dc = -1; dc <= 7; dc++) {
          const r = r0 + dr, c = c0 + dc;
          if (r >= 0 && r < size && c >= 0 && c < size) {
            const dark = (dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6) &&
              (dr === 0 || dr === 6 || dc === 0 || dc === 6 || (dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4));
            base[r][c] = dark ? 1 : 0; isFunc[r][c] = true;
          }
        }
      }
    };
    finder(0, 0); finder(0, size - 7); finder(size - 7, 0);
    for (let i = 8; i < size - 8; i++) {
      const bit = (i % 2 === 0) ? 1 : 0;
      base[6][i] = bit; isFunc[6][i] = true;
      base[i][6] = bit; isFunc[i][6] = true;
    }
    if (align.length) {
      const last = align.length - 1;
      align.forEach((rc, ri) => align.forEach((cc, ci) => {
        if ((ri === 0 && ci === 0) || (ri === 0 && ci === last) || (ri === last && ci === 0)) return;
        for (let dr = -2; dr <= 2; dr++) for (let dc = -2; dc <= 2; dc++) {
          const m = Math.max(Math.abs(dr), Math.abs(dc));
          base[rc + dr][cc + dc] = (m === 0 || m === 2) ? 1 : 0;
          isFunc[rc + dr][cc + dc] = true;
        }
      }));
    }
    writeFormat(base, isFunc, 0);
    const stream = [];
    for (const cw of cws) for (let s = 7; s >= 0; s--) stream.push((cw >> s) & 1);
    let bi = 0, up = true;
    for (let col = size - 1; col > 0; col -= 2) {
      if (col === 6) col--;
      for (let step = 0; step < size; step++) {
        const r = up ? (size - 1 - step) : step;
        for (const dc of [0, -1]) {
          const c = col + dc;
          if (!isFunc[r][c]) base[r][c] = bi < stream.length ? stream[bi++] : 0;
        }
      }
      up = !up;
    }
    let best = null, bestPen = 1e9;
    for (let m = 0; m < 8; m++) {
      const cand = base.map(row => row.slice());
      for (let r = 0; r < size; r++) for (let c = 0; c < size; c++) {
        if (!isFunc[r][c] && maskFn(m, r, c)) cand[r][c] ^= 1;
      }
      writeFormat(cand, null, m);
      const p = penalty(cand);
      if (p < bestPen) { bestPen = p; best = cand; }
    }
    return best;
  }

  function drawOnCanvas(ctx, text, x, y, boxSize, darkColor = "#0B0D12", lightColor = "#FFFFFF", quiet = 3, radius = 8) {
    const mat = encode(text);
    const n = mat.length;
    const total = n + quiet * 2;
    ctx.save();
    if (lightColor) {
      ctx.fillStyle = lightColor;
      ctx.beginPath();
      if (ctx.roundRect && radius > 0) ctx.roundRect(x, y, boxSize, boxSize, radius);
      else ctx.rect(x, y, boxSize, boxSize);
      ctx.fill();
    }
    const cell = boxSize / total;
    ctx.fillStyle = darkColor;
    for (let r = 0; r < n; r++) {
      for (let c = 0; c < n; c++) {
        if (mat[r][c]) {
          const px = x + (c + quiet) * cell;
          const py = y + (r + quiet) * cell;
          ctx.fillRect(px, py, Math.ceil(cell * 1.02), Math.ceil(cell * 1.02));
        }
      }
    }
    ctx.restore();
  }

  return { encode, drawOnCanvas };
})();
"""
