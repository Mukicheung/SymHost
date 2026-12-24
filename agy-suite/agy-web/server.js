#!/usr/bin/env node
'use strict';

if (process.argv.includes('--help') || process.argv.includes('-h')) {
  console.log('Usage: agy-web [--port <PORT>] [--theme default-light|obsidian-dark|warm-studio]');
  console.log('Environment: PORT=8889 AGY_THEME=default-light AGY_PASSWORD=<secret>');
  process.exit(0);
}
if (process.argv.includes('--version') || process.argv.includes('-v')) {
  try {
    console.log(require('./package.json').version);
  } catch (_) {
    console.log('1.1.0');
  }
  process.exit(0);
}
(() => {
  const pIdx = process.argv.indexOf('--port');
  if (pIdx !== -1 && process.argv[pIdx + 1]) process.env.PORT = process.argv[pIdx + 1];
  const tIdx = process.argv.indexOf('--theme');
  if (tIdx !== -1 && process.argv[tIdx + 1]) process.env.AGY_THEME = process.argv[tIdx + 1];
})();

// 零依赖安全解析同目录 .env（兼容空格、$、&、引号与转义字符）
function parseDotEnvContent(text) {
  const result = {};
  for (const raw of String(text || '').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const eq = line.indexOf('=');
    if (eq <= 0) continue;
    const k = line.slice(0, eq).trim();
    if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(k)) continue;
    let v = line.slice(eq + 1).trim();
    if ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'"))) {
      const q = v[0];
      v = v.slice(1, -1);
      if (q === '"') {
        v = v.replace(/\\n/g, '\n').replace(/\\"/g, '"').replace(/\\\\/g, '\\');
      }
    } else {
      const hashIdx = v.indexOf(' #');
      if (hashIdx !== -1) v = v.slice(0, hashIdx).trim();
    }
    result[k] = v;
  }
  return result;
}

(() => {
  const _fs = require('fs');
  const _path = require('path');
  const _envFile = _path.join(__dirname, '.env');
  try {
    if (_fs.existsSync(_envFile)) {
      const parsed = parseDotEnvContent(_fs.readFileSync(_envFile, 'utf8'));
      for (const [k, v] of Object.entries(parsed)) {
        if (!(k in process.env)) process.env[k] = v;
      }
    }
  } catch (_) {}
})();

const http = require('http');
const https = require('https');
const tls = require('tls');
const net = require('net');
const fs = require('fs');
const path = require('path');
const os = require('os');
const crypto = require('crypto');
const zlib = require('zlib');

const PORT = Number(process.env.PORT || 8889);
const HOST = process.env.HOST || '0.0.0.0';
const RAW_PROXY = (process.env.PROXY_SERVER || '').trim();
const PROXY_DISABLED = /^(direct|none|off|false|0)$/i.test(RAW_PROXY);
const EXPLICIT_PROXY_URL = (() => {
  if (!RAW_PROXY || PROXY_DISABLED || /^auto$/i.test(RAW_PROXY)) return null;
  try { return new URL(RAW_PROXY); } catch (_) { return null; }
})();

const VALID_THEMES = ['default-light', 'obsidian-dark', 'warm-studio'];
const DEFAULT_THEME = VALID_THEMES.includes((process.env.AGY_THEME || '').trim())
  ? process.env.AGY_THEME.trim()
  : 'default-light';
const HOST_LABEL = (process.env.AGY_HOST_LABEL || '').trim() || os.hostname();

const HOME = os.homedir();
const BASE_DIR = __dirname;
const PUBLIC_DIR = path.join(BASE_DIR, 'public');
const THEMES_DIR = path.join(PUBLIC_DIR, 'themes');
const AUTH_FILE = process.env.AGY_AUTH_FILE
  ? path.resolve(BASE_DIR, process.env.AGY_AUTH_FILE)
  : path.join(BASE_DIR, 'auth-state.json');

const SESSION_COOKIE = 'agy_auth';
const SESSION_TTL_MS = 90 * 24 * 60 * 60 * 1000;

const keepAliveAgent = new http.Agent({ keepAlive: true, maxSockets: 128 });

function readJsonSafe(fp, fallback = null) {
  try { return JSON.parse(fs.readFileSync(fp, 'utf8')); } catch (_) { return fallback; }
}

function normalizeTheme(candidate) {
  const t = String(candidate || '').trim();
  return VALID_THEMES.includes(t) ? t : DEFAULT_THEME;
}

let generatedPasswordOnBoot = '';
const AUTH = (() => {
  const raw = readJsonSafe(AUTH_FILE, null);
  if (raw && typeof raw.password === 'string' && raw.password.length > 0 && raw.secret) {
    return raw;
  }
  const secret = crypto.randomBytes(32).toString('hex');
  const envPw = (process.env.AGY_PASSWORD || '').trim();
  const password = envPw || crypto.randomBytes(12).toString('base64url');
  if (!envPw) generatedPasswordOnBoot = password;
  const init = { password, secret, createdAt: new Date().toISOString() };
  try { fs.writeFileSync(AUTH_FILE, JSON.stringify(init, null, 2) + '\n', { mode: 0o600 }); } catch (_) {}
  return init;
})();

function safeEqualStr(a, b) {
  const ba = Buffer.from(String(a), 'utf8');
  const bb = Buffer.from(String(b), 'utf8');
  if (ba.length !== bb.length) return false;
  return crypto.timingSafeEqual(ba, bb);
}

function checkPassword(pw) {
  if (typeof pw !== 'string' || !pw || pw.length > 200) return false;
  return safeEqualStr(pw, AUTH.password);
}

function signSession(exp) {
  const payload = String(exp);
  const sig = crypto.createHmac('sha256', AUTH.secret).update(payload).digest('hex');
  return `${payload}.${sig}`;
}

function verifySession(token) {
  if (!token || typeof token !== 'string') return false;
  const parts = token.split('.');
  if (parts.length !== 2) return false;
  const [payload, sig] = parts;
  const exp = Number(payload);
  if (!Number.isFinite(exp) || Date.now() > exp) return false;
  const expected = crypto.createHmac('sha256', AUTH.secret).update(payload).digest('hex');
  return safeEqualStr(sig, expected);
}

function parseCookies(cookieHeader) {
  const out = {};
  if (!cookieHeader) return out;
  for (const part of cookieHeader.split(';')) {
    const idx = part.indexOf('=');
    if (idx === -1) continue;
    try { out[part.slice(0, idx).trim()] = decodeURIComponent(part.slice(idx + 1).trim()); } catch (_) {}
  }
  return out;
}

function isDirectLanRequest(req) {
  if (req.headers['cf-connecting-ip'] || req.headers['cf-ray'] || req.headers['x-forwarded-for'] || req.headers['x-forwarded-host']) {
    return false;
  }
  const ip = String(req.socket.remoteAddress || '').replace(/^::ffff:/, '');
  return (
    ip === '127.0.0.1' ||
    ip === '::1' ||
    ip.startsWith('192.168.') ||
    ip.startsWith('10.') ||
    /^172\.(1[6-9]|2\d|3[0-1])\./.test(ip)
  );
}

function isAuthed(req) {
  if (isDirectLanRequest(req)) return true;
  const cookies = parseCookies(req.headers.cookie);
  return verifySession(cookies[SESSION_COOKIE]) || verifySession(cookies['agy_session']);
}

function isWanAuthedSession(req) {
  if (isDirectLanRequest(req)) return false;
  const cookies = parseCookies(req.headers.cookie);
  return verifySession(cookies[SESSION_COOKIE]) || verifySession(cookies['agy_session']);
}

function getClientIp(req) {
  const fwd = req.headers['cf-connecting-ip'] || req.headers['x-forwarded-for'];
  if (fwd) return String(fwd).split(',')[0].trim();
  return String(req.socket.remoteAddress || 'unknown').replace(/^::ffff:/, '');
}

const loginAttempts = new Map();
function checkRateLimit(ip) {
  const now = Date.now();
  const rec = loginAttempts.get(ip);
  if (!rec) return { ok: true };
  if (rec.blockedUntil && now < rec.blockedUntil) {
    return { ok: false, retryAfter: Math.ceil((rec.blockedUntil - now) / 1000) };
  }
  if (now - rec.firstAt > 10 * 60 * 1000) {
    loginAttempts.delete(ip);
    return { ok: true };
  }
  return { ok: true };
}
function recordLoginFailure(ip) {
  const now = Date.now();
  const rec = loginAttempts.get(ip) || { count: 0, firstAt: now, blockedUntil: 0 };
  if (now - rec.firstAt > 10 * 60 * 1000) { rec.count = 0; rec.firstAt = now; }
  rec.count += 1;
  if (rec.count >= 12) rec.blockedUntil = now + 5 * 60 * 1000;
  loginAttempts.set(ip, rec);
}

function readSmallBody(req, maxBytes = 65536) {
  return new Promise((resolve, reject) => {
    let total = 0;
    const chunks = [];
    req.on('data', (c) => {
      total += c.length;
      if (total > maxBytes) {
        req.destroy();
        reject(new Error('Body too large'));
        return;
      }
      chunks.push(c);
    });
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

function readStream(stream) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    stream.on('data', (c) => chunks.push(c));
    stream.on('end', () => resolve(Buffer.concat(chunks)));
    stream.on('error', reject);
  });
}

function probeTcpPort(host, port, timeoutMs = 280) {
  return new Promise((resolve) => {
    const sock = net.connect({ host, port: Number(port) });
    let done = false;
    const finish = (ok) => {
      if (done) return;
      done = true;
      sock.destroy();
      resolve(ok);
    };
    sock.setTimeout(timeoutMs);
    sock.on('connect', () => finish(true));
    sock.on('timeout', () => finish(false));
    sock.on('error', () => finish(false));
  });
}

// ---------- Cross-Platform Antigravity Desktop Discovery (macOS / Linux / Windows / WSL2) ----------
function getWslHostGatewayIp() {
  if (process.platform !== 'linux') return null;
  try {
    const resolv = fs.readFileSync('/etc/resolv.conf', 'utf8');
    const m = /^nameserver\s+([0-9.]+)/m.exec(resolv);
    if (m && m[1] && !m[1].startsWith('127.')) return m[1];
  } catch (_) {}
  return null;
}

function collectCandidateDaemonDirs() {
  const dirs = [];
  const add = (p, isWslMount = false) => {
    if (!p) return;
    const resolved = path.resolve(p);
    if (!dirs.some((d) => d.dir === resolved)) {
      dirs.push({ dir: resolved, isWslMount });
    }
  };

  if (process.env.AGY_DAEMON_DIR) {
    add(process.env.AGY_DAEMON_DIR, process.env.AGY_DAEMON_DIR.startsWith('/mnt/'));
  }
  add(path.join(HOME, '.gemini', 'antigravity', 'daemon'), false);
  if (process.env.USERPROFILE) {
    add(path.join(process.env.USERPROFILE, '.gemini', 'antigravity', 'daemon'), false);
  }
  if (process.platform === 'linux') {
    try {
      const winUsersRoot = '/mnt/c/Users';
      if (fs.existsSync(winUsersRoot)) {
        const skip = new Set(['Public', 'Default', 'Default User', 'All Users']);
        for (const entry of fs.readdirSync(winUsersRoot)) {
          if (skip.has(entry)) continue;
          const candidate = path.join(winUsersRoot, entry, '.gemini', 'antigravity', 'daemon');
          if (fs.existsSync(candidate)) add(candidate, true);
        }
      }
    } catch (_) {}
  }
  return dirs;
}

let cachedHub = { t: 0, val: null };
let cachedUiSession = { pid: 0, port: 0, token: '', mintedAt: 0 };

function invalidateHubCache() {
  cachedHub = { t: 0, val: null };
  cachedUiSession = { pid: 0, port: 0, token: '', mintedAt: 0 };
}

async function findDesktopHub(forceRefresh = false) {
  if (!forceRefresh && cachedHub.val && Date.now() - cachedHub.t < 2500) {
    return cachedHub.val;
  }

  const items = [];
  for (const { dir, isWslMount } of collectCandidateDaemonDirs()) {
    let names = [];
    try { names = fs.readdirSync(dir).filter((n) => /^hub_.*\.json$/i.test(n)); } catch (_) { continue; }
    for (const n of names) {
      const fp = path.join(dir, n);
      try { items.push({ fp, mtime: fs.statSync(fp).mtimeMs, isWslMount }); } catch (_) {}
    }
  }

  items.sort((a, b) => b.mtime - a.mtime);
  const wslHostIp = items.some((i) => i.isWslMount) ? getWslHostGatewayIp() : null;

  for (const it of items) {
    const h = readJsonSafe(it.fp, null);
    if (!h || !h.httpPort || !h.csrfToken) continue;
    const port = Number(h.httpPort);
    const pid = Number(h.pid || 0);
    if (!Number.isFinite(port) || port <= 0) continue;

    // 当 process.kill(pid, 0) 抛 ESRCH（如 WSL2 跨内核 Windows PID）或 Windows 下，
    // 统一以 300ms 本地 TCP 端口存活探测作为在线判据（本机回环关闭端口 <0.3ms 即返回 RST）
    const candidateHosts = ['127.0.0.1'];
    if (it.isWslMount && wslHostIp) candidateHosts.push(wslHostIp);

    for (const host of candidateHosts) {
      if (await probeTcpPort(host, port, 300)) {
        const val = {
          pid: pid || port,
          host,
          httpPort: port,
          csrfToken: String(h.csrfToken)
        };
        cachedHub = { t: Date.now(), val };
        return val;
      }
    }
  }

  cachedHub = { t: Date.now(), val: null };
  return null;
}

function lsPostJson(hub, reqPath, bodyObj, extraHeaders = {}) {
  return new Promise((resolve) => {
    const payload = Buffer.from(JSON.stringify(bodyObj), 'utf8');
    const r = http.request({
      host: hub.host || '127.0.0.1',
      port: hub.httpPort,
      method: 'POST',
      path: reqPath,
      agent: keepAliveAgent,
      timeout: 3500,
      headers: {
        'Content-Type': 'application/json',
        'Content-Length': String(payload.length),
        ...extraHeaders
      }
    }, (up) => {
      const chunks = [];
      up.on('data', (c) => chunks.push(c));
      up.on('end', () => {
        try {
          resolve({ status: up.statusCode, data: JSON.parse(Buffer.concat(chunks).toString('utf8')) });
        } catch (_) {
          resolve({ status: up.statusCode, data: null });
        }
      });
    });
    r.on('timeout', () => r.destroy(new Error('timeout')));
    r.on('error', () => resolve({ status: 502, data: null }));
    r.end(payload);
  });
}

async function getOrMintUiSessionToken(hub, forceMint = false) {
  if (
    !forceMint &&
    cachedUiSession.pid === hub.pid &&
    cachedUiSession.port === hub.httpPort &&
    cachedUiSession.token &&
    Date.now() - cachedUiSession.mintedAt < 8 * 60 * 1000
  ) {
    return cachedUiSession.token;
  }
  const host = hub.host || '127.0.0.1';
  const mintRes = await lsPostJson(hub, '/auth/mint', {}, { 'x-codeium-csrf-token': hub.csrfToken });
  const bt = mintRes.data && mintRes.data.bootstrapToken;
  if (!bt) return hub.csrfToken;
  const exRes = await lsPostJson(hub, '/auth', { bootstrapToken: bt }, { 'Origin': `http://${host}:${hub.httpPort}` });
  const st = exRes.data && exRes.data.sessionToken;
  if (st) {
    cachedUiSession = { pid: hub.pid, port: hub.httpPort, token: st, mintedAt: Date.now() };
    return st;
  }
  return hub.csrfToken;
}

function rewriteExternalGoogleUrls(text) {
  return text
    .replace(/https:\/\/fonts\.googleapis\.com/g, '/__gf')
    .replace(/https:\/\/fonts\.gstatic\.com/g, '/__gfs')
    .replace(/https:\/\/www\.gstatic\.com/g, '/__gs')
    .replace(/https:\/\/ssl\.gstatic\.com/g, '/__gss');
}

// Polyfill crypto.randomUUID & navigator.clipboard for plain HTTP LAN origins
const LAN_POLYFILL_SCRIPT = `<script>(function(){try{if(typeof crypto!=="undefined"&&!crypto.randomUUID){crypto.randomUUID=function(){var b=new Uint8Array(16);crypto.getRandomValues(b);b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;var h=Array.from(b,function(x){return x.toString(16).padStart(2,"0");}).join("");return h.slice(0,8)+"-"+h.slice(8,12)+"-"+h.slice(12,16)+"-"+h.slice(16,20)+"-"+h.slice(20);};}if(typeof navigator!=="undefined"&&!navigator.clipboard){navigator.clipboard={writeText:function(t){return new Promise(function(res){var a=document.createElement("textarea");a.value=t;a.style.position="fixed";a.style.opacity="0";document.body.appendChild(a);a.select();try{document.execCommand("copy");}catch(_){}document.body.removeChild(a);res();});}};}}catch(_){}})();</script>`;

// 客户端桌面重启自动换牌守护：当检测到桌面端重启换了新端口/PID，自动更新会话令牌并平滑重连
function buildHubReconnectScript(hub) {
  return `<script>(function(){var curPort=${Number(hub.httpPort)};var offlineSeen=false;function syncHub(){if(document.hidden)return;fetch("/api/__agy_session",{cache:"no-store"}).then(function(r){return r.ok?r.json():null;}).then(function(d){if(!d||!d.ok)return;if(!d.desktopOnline){offlineSeen=true;return;}if(d.csrfToken){try{localStorage.setItem("agy_session_csrf_token",d.csrfToken);if(window.__APP_CONFIG__)window.__APP_CONFIG__.csrfToken=d.csrfToken;}catch(_){}}if((d.port&&d.port!==curPort)||offlineSeen){curPort=d.port||curPort;offlineSeen=false;location.reload();}}).catch(function(){});}setInterval(syncHub,5000);window.addEventListener("focus",syncHub);window.addEventListener("online",syncHub);})();</script>`;
}

function transformEntryHtml(html, sessionToken, hub, reqUrlObj) {
  let ver = '2.36.0';
  const verMatch = /"appVersion":"([^"]+)"/.exec(html);
  if (verMatch && verMatch[1]) ver = verMatch[1];

  const activeTheme = normalizeTheme(reqUrlObj && reqUrlObj.searchParams ? reqUrlObj.searchParams.get('theme') : '');

  let out = rewriteExternalGoogleUrls(html);

  out = out.replace(
    /<meta name="viewport"[^>]*>/i,
    LAN_POLYFILL_SCRIPT
    + '<meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover, interactive-widget=resizes-content" />'
    + '<meta name="apple-mobile-web-app-capable" content="yes" />'
    + '<meta name="mobile-web-app-capable" content="yes" />'
    + '<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent" />'
    + '<meta name="apple-mobile-web-app-title" content="Antigravity" />'
    + '<link rel="manifest" href="/manifest.webmanifest" />'
    + '<link rel="icon" href="/icon.svg" type="image/svg+xml" />'
    + '<link rel="apple-touch-icon" href="/icon-192.png" />'
  );

  const htmlClassPatch = activeTheme === 'obsidian-dark'
    ? `<html lang="zh-CN" data-agy-preset="${activeTheme}" class="dark"`
    : `<html lang="zh-CN" data-agy-preset="${activeTheme}"`;
  out = out.replace(/<html\s+lang="[^"]*"/i, htmlClassPatch);
  out = out.replace(/"csrfToken":"[^"]*"/, `"csrfToken":${JSON.stringify(sessionToken)}`);

  const bootSync = `<link rel="stylesheet" href="/__agy_mobile.css?v=10" />`
    + `<link id="agy-theme-css" rel="stylesheet" href="/themes/${activeTheme}.css?v=10" />`
    + `<script>try{if(window.__APP_CONFIG__&&window.__APP_CONFIG__.csrfToken){localStorage.setItem("agy_session_csrf_token",window.__APP_CONFIG__.csrfToken);}}catch(_){}</script>`
    + buildHubReconnectScript(hub);
  out = out.replace('</head>', bootSync + '</head>');
  out = out.replace(
    '</body>',
    '<script defer src="/__agy_theme.js?v=10"></script><script defer src="/__agy_zh.js?v=10"></script><script defer src="/__agy_mobile.js?v=10"></script></body>'
  );

  out = out
    .replace('href="/jetbox.css"', `href="/__static/${ver}/jetbox.css"`)
    .replace('href="/compiled_tailwind.css"', `href="/__static/${ver}/compiled_tailwind.css"`)
    .replace('src="/prism_bundle.js"', `src="/__static/${ver}/prism_bundle.js"`)
    .replace('src="/main.js"', `src="/__static/${ver}/main.js"`);

  return out;
}

// ---------- Dynamic Pure-Node PNG Icon Generator (Zero Binary Blobs in Repo) ----------
const pngIconCache = new Map();
const CRC_TABLE = (() => {
  const t = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
    t[n] = c >>> 0;
  }
  return t;
})();

function crc32(buf) {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) c = CRC_TABLE[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}

function makePngChunk(type, data) {
  const typeBuf = Buffer.from(type, 'ascii');
  const lenBuf = Buffer.allocUnsafe(4);
  lenBuf.writeUInt32BE(data.length, 0);
  const crcBuf = Buffer.allocUnsafe(4);
  crcBuf.writeUInt32BE(crc32(Buffer.concat([typeBuf, data])), 0);
  return Buffer.concat([lenBuf, typeBuf, data, crcBuf]);
}

function getOrGeneratePwaPng(size) {
  if (pngIconCache.has(size)) return pngIconCache.get(size);
  const rowBytes = size * 4 + 1;
  const raw = Buffer.alloc(rowBytes * size);
  const rad = size * 0.225;

  function insideRoundedRect(x, y) {
    const dx = Math.max(rad - x, 0, x - (size - 1 - rad));
    const dy = Math.max(rad - y, 0, y - (size - 1 - rad));
    return dx * dx + dy * dy <= rad * rad;
  }

  function insideLetterA(nx, ny) {
    // 归一化坐标 [0,1] 绘制干净利落的几何字母 A
    if (ny < 0.22 || ny > 0.76) return false;
    const t = (ny - 0.22) / 0.54; // 0 (top) -> 1 (bottom)
    const halfOuter = 0.055 + t * 0.21;
    const dist = Math.abs(nx - 0.5);
    if (dist > halfOuter) return false;
    const halfInner = Math.max(0, (t - 0.24) * 0.19);
    const inCrossbar = ny >= 0.55 && ny <= 0.63 && dist <= halfOuter;
    if (inCrossbar) return true;
    return dist >= halfInner;
  }

  for (let y = 0; y < size; y++) {
    const rowOff = y * rowBytes;
    raw[rowOff] = 0; // filter type 0
    const ny = (y + 0.5) / size;
    for (let x = 0; x < size; x++) {
      const px = rowOff + 1 + x * 4;
      if (!insideRoundedRect(x, y)) {
        raw[px] = 0; raw[px + 1] = 0; raw[px + 2] = 0; raw[px + 3] = 0;
        continue;
      }
      const nx = (x + 0.5) / size;
      if (insideLetterA(nx, ny)) {
        raw[px] = 255; raw[px + 1] = 255; raw[px + 2] = 255; raw[px + 3] = 255;
      } else {
        const g = (nx * 0.45 + ny * 0.55);
        raw[px] = Math.round(10 * (1 - g));
        raw[px + 1] = Math.round(132 - 42 * g);
        raw[px + 2] = Math.round(255 - 70 * g);
        raw[px + 3] = 255;
      }
    }
  }

  const ihdr = Buffer.allocUnsafe(13);
  ihdr.writeUInt32BE(size, 0);
  ihdr.writeUInt32BE(size, 4);
  ihdr[8] = 8; ihdr[9] = 6; ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0;

  const png = Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    makePngChunk('IHDR', ihdr),
    makePngChunk('IDAT', zlib.deflateSync(raw, { level: 6 })),
    makePngChunk('IEND', Buffer.alloc(0))
  ]);
  pngIconCache.set(size, png);
  return png;
}

// ---------- In-Memory Static Asset Cache ----------
const localStaticCache = new Map();
async function serveCachedStaticFromLs(req, res, hub, realFile) {
  const key = `${hub.httpPort}|${realFile}`;
  let entry = localStaticCache.get(key);
  if (!entry) {
    entry = await new Promise((resolve) => {
      http.get({
        host: hub.host || '127.0.0.1',
        port: hub.httpPort,
        path: realFile,
        headers: { 'Accept-Encoding': 'gzip' },
        agent: keepAliveAgent
      }, async (upRes) => {
        if (upRes.statusCode !== 200) {
          upRes.resume();
          return resolve(null);
        }
        const ct = String(upRes.headers['content-type'] || 'application/octet-stream');
        const enc = String(upRes.headers['content-encoding'] || '').toLowerCase();
        const stream = enc === 'gzip' ? upRes.pipe(zlib.createGunzip()) : upRes;
        const rawBuf = await readStream(stream);
        let finalBuf = rawBuf;
        if (ct.includes('javascript') || ct.includes('text/css')) {
          finalBuf = Buffer.from(rewriteExternalGoogleUrls(rawBuf.toString('utf8')), 'utf8');
        }
        const gzBuf = zlib.gzipSync(finalBuf, { level: 6 });
        resolve({ ct, raw: finalBuf, gz: gzBuf });
      }).on('error', () => resolve(null));
    });
    if (entry && localStaticCache.size < 32) {
      localStaticCache.set(key, entry);
    }
  }
  if (!entry) {
    return proxyToLanguageServer(req, res, hub, realFile, null);
  }
  const wantsGzip = /\bgzip\b/.test(String(req.headers['accept-encoding'] || ''));
  const body = wantsGzip ? entry.gz : entry.raw;
  const headers = {
    'Content-Type': entry.ct,
    'Cache-Control': 'public, max-age=31536000, immutable',
    'Vary': 'Accept-Encoding',
    'Content-Length': String(body.length)
  };
  if (wantsGzip) headers['Content-Encoding'] = 'gzip';
  res.writeHead(200, headers);
  res.end(req.method === 'HEAD' ? undefined : body);
}

// ---------- Google Fonts & Static Assets Proxy + 10-Minute Circuit Breaker ----------
const extAssetCache = new Map();
const CIRCUIT_BREAKER_TTL_MS = 10 * 60 * 1000;
let googleCircuitOpenUntil = 0;
let autoProxyCache = { t: 0, url: null };
const DEFAULT_FETCH_UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';

async function resolveActiveProxyUrl() {
  if (PROXY_DISABLED) return null;
  if (EXPLICIT_PROXY_URL) return EXPLICIT_PROXY_URL;
  if (Date.now() - autoProxyCache.t < 60000) return autoProxyCache.url;
  for (const p of [7897, 7890, 10808, 10809]) {
    if (await probeTcpPort('127.0.0.1', p, 100)) {
      const u = new URL(`http://127.0.0.1:${p}`);
      autoProxyCache = { t: Date.now(), url: u };
      return u;
    }
  }
  autoProxyCache = { t: Date.now(), url: null };
  return null;
}

function fetchDirectHttps(targetHost, targetPath, ua, accept = '*/*', timeoutMs = 2200) {
  return new Promise((resolve, reject) => {
    const gReq = https.request({
      host: targetHost,
      port: 443,
      path: targetPath,
      method: 'GET',
      timeout: timeoutMs,
      headers: {
        'Host': targetHost,
        'User-Agent': ua || DEFAULT_FETCH_UA,
        'Accept': accept
      }
    }, (up) => {
      const chunks = [];
      up.on('data', (c) => chunks.push(c));
      up.on('end', () => resolve({
        status: up.statusCode || 502,
        ct: up.headers['content-type'] || 'application/octet-stream',
        body: Buffer.concat(chunks)
      }));
      up.on('error', reject);
    });
    gReq.on('timeout', () => gReq.destroy(new Error('direct timeout')));
    gReq.on('error', reject);
    gReq.end();
  });
}

async function fetchGoogleAsset(targetHost, targetPath, ua, accept = '*/*') {
  const proxyUrl = await resolveActiveProxyUrl();
  if (!proxyUrl) {
    return fetchDirectHttps(targetHost, targetPath, ua, accept, 2200);
  }
  return new Promise((resolve, reject) => {
    const cReq = http.request({
      host: proxyUrl.hostname,
      port: Number(proxyUrl.port || 7897),
      method: 'CONNECT',
      path: `${targetHost}:443`,
      timeout: 2200
    });
    cReq.on('connect', (res, sock) => {
      if (res.statusCode !== 200) {
        sock.destroy();
        return reject(new Error(`CONNECT ${res.statusCode}`));
      }
      const tlsSock = tls.connect({ socket: sock, servername: targetHost, ALPNProtocols: ['http/1.1'] }, () => {
        const gReq = https.request({
          host: targetHost,
          path: targetPath,
          method: 'GET',
          timeout: 3000,
          headers: {
            'Host': targetHost,
            'User-Agent': ua || DEFAULT_FETCH_UA,
            'Accept': accept
          },
          createConnection: () => tlsSock
        }, (up) => {
          const chunks = [];
          up.on('data', (c) => chunks.push(c));
          up.on('end', () => resolve({
            status: up.statusCode || 502,
            ct: up.headers['content-type'] || 'application/octet-stream',
            body: Buffer.concat(chunks)
          }));
          up.on('error', reject);
        });
        gReq.on('timeout', () => gReq.destroy(new Error('tls timeout')));
        gReq.on('error', reject);
        gReq.end();
      });
      tlsSock.on('error', reject);
    });
    cReq.on('timeout', () => cReq.destroy(new Error('proxy timeout')));
    cReq.on('error', reject);
    cReq.end();
  });
}

function sendInstantFontFallback(req, res, rewriteCss) {
  if (rewriteCss) {
    const emptyCss = Buffer.from('/* offline-local-font-stack */\n', 'utf8');
    res.writeHead(200, {
      'Content-Type': 'text/css; charset=utf-8',
      'Cache-Control': 'public, max-age=600',
      'X-Agy-Font-Fallback': 'circuit-breaker',
      'Content-Length': String(emptyCss.length)
    });
    return res.end(req.method === 'HEAD' ? undefined : emptyCss);
  }
  res.writeHead(204, { 'X-Agy-Font-Fallback': 'circuit-breaker' });
  return res.end();
}

async function handleGoogleAssetProxy(req, res, prefix, targetHost, rewriteCss = false) {
  const subPath = req.url.slice(prefix.length) || '/';
  const ua = String(req.headers['user-agent'] || '');
  const cacheKey = `${targetHost}|${rewriteCss ? (/Chrome|CriOS|Safari|Firefox|Edg/i.test(ua) ? 'w2' : 'raw') : 'bin'}|${subPath}`;
  if (extAssetCache.has(cacheKey)) {
    const hit = extAssetCache.get(cacheKey);
    res.writeHead(200, {
      'Content-Type': hit.ct,
      'Cache-Control': 'public, max-age=86400',
      'Access-Control-Allow-Origin': '*',
      'Content-Length': String(hit.body.length)
    });
    return res.end(req.method === 'HEAD' ? undefined : hit.body);
  }

  // 10 分钟断路器负缓存命中：<1ms 立即返回空 CSS 让浏览器秒退回本地思源黑体/系统字体栈
  if (Date.now() < googleCircuitOpenUntil) {
    return sendInstantFontFallback(req, res, rewriteCss);
  }

  try {
    const r = await fetchGoogleAsset(targetHost, subPath, ua, rewriteCss ? 'text/css,*/*;q=0.1' : '*/*');
    if (r.status === 200) {
      googleCircuitOpenUntil = 0;
      const body = rewriteCss ? Buffer.from(rewriteExternalGoogleUrls(r.body.toString('utf8')), 'utf8') : r.body;
      if (extAssetCache.size < 300) extAssetCache.set(cacheKey, { ct: r.ct, body });
      res.writeHead(200, {
        'Content-Type': r.ct,
        'Cache-Control': 'public, max-age=86400',
        'Access-Control-Allow-Origin': '*',
        'Content-Length': String(body.length)
      });
      return res.end(req.method === 'HEAD' ? undefined : body);
    }
    return sendInstantFontFallback(req, res, rewriteCss);
  } catch (_) {
    googleCircuitOpenUntil = Date.now() + CIRCUIT_BREAKER_TTL_MS;
    return sendInstantFontFallback(req, res, rewriteCss);
  }
}

// ---------- Standby & 3-Column Theme Preview Page ----------
function wantsHtmlStandby(req, pathname) {
  if (req.method !== 'GET' && req.method !== 'HEAD') return false;
  if (pathname === '/' || pathname.startsWith('/c/')) return true;
  const accept = String(req.headers.accept || '');
  return accept.includes('text/html');
}

function serveStandbyPage(req, res, urlObj, mode = 'standby') {
  const activeTheme = normalizeTheme(urlObj.searchParams.get('theme'));
  const htmlRaw = fs.readFileSync(path.join(PUBLIC_DIR, 'standby.html'), 'utf8')
    .replace('href="/__agy_theme.css"', `href="/themes/${activeTheme}.css"`)
    .replace('<html lang="zh-CN">', activeTheme === 'obsidian-dark'
      ? `<html lang="zh-CN" data-agy-preset="${activeTheme}" class="dark">`
      : `<html lang="zh-CN" data-agy-preset="${activeTheme}">`);
  const buf = Buffer.from(htmlRaw, 'utf8');
  res.writeHead(200, {
    'Content-Type': 'text/html; charset=utf-8',
    'Cache-Control': 'no-store',
    'X-Agy-Mode': mode,
    'X-Agy-Theme': activeTheme,
    'Content-Length': String(buf.length)
  });
  return res.end(req.method === 'HEAD' ? undefined : buf);
}

// ---------- Proxy Request to Local Antigravity Language Server ----------
async function proxyToLanguageServer(req, res, hub, overridePath = null, reqUrlObj = null, retried = false) {
  const targetPath = overridePath || req.url;
  const hubHost = hub.host || '127.0.0.1';
  const loopOrigin = `http://${hubHost}:${hub.httpPort}`;

  const headers = {};
  for (const [k, v] of Object.entries(req.headers)) {
    const lk = k.toLowerCase();
    if ([
      'host', 'origin', 'referer', 'connection', 'keep-alive', 'proxy-connection',
      'transfer-encoding', 'cf-connecting-ip', 'cf-ipcountry', 'cf-ray', 'cf-visitor',
      'cf-warp-tag-id', 'cdn-loop', 'x-forwarded-for', 'x-forwarded-proto', 'x-forwarded-host'
    ].includes(lk)) continue;
    headers[k] = v;
  }

  headers['Host'] = `${hubHost}:${hub.httpPort}`;
  headers['Origin'] = loopOrigin;
  headers['Referer'] = `${loopOrigin}/`;

  const mayTransform = req.method === 'GET' && (!targetPath.includes('.') || targetPath.endsWith('.html'));
  if (mayTransform) {
    headers['Accept-Encoding'] = 'gzip';
  }

  if (req.method === 'POST' && targetPath !== '/auth') {
    const st = await getOrMintUiSessionToken(hub);
    if (!headers['x-codeium-csrf-token'] && !headers['x-antigravity-csrf-token']) {
      headers['x-codeium-csrf-token'] = st;
      headers['x-antigravity-csrf-token'] = st;
    }
  }

  const upReq = http.request({
    host: hubHost,
    port: hub.httpPort,
    method: req.method,
    path: targetPath,
    headers,
    agent: keepAliveAgent
  }, async (upRes) => {
    try {
      // 桌面端刚重启换了 CSRF 令牌导致旧页面 POST 401/403 时，自动刷新令牌
      if ((upRes.statusCode === 401 || upRes.statusCode === 403) && !retried) {
        invalidateHubCache();
      }

      const ct = String(upRes.headers['content-type'] || '').toLowerCase();
      const enc = String(upRes.headers['content-encoding'] || '').toLowerCase();

      const outHeaders = {};
      for (const [k, v] of Object.entries(upRes.headers)) {
        const lk = k.toLowerCase();
        if ([
          'content-security-policy',
          'content-security-policy-report-only',
          'x-frame-options',
          'cross-origin-opener-policy',
          'cross-origin-resource-policy',
          'transfer-encoding',
          'connection',
          'keep-alive'
        ].includes(lk)) continue;
        outHeaders[k] = v;
      }

      if (req.method === 'GET' && upRes.statusCode === 200 && ct.includes('text/html')) {
        const stream = enc === 'gzip' ? upRes.pipe(zlib.createGunzip()) : upRes;
        const rawText = (await readStream(stream)).toString('utf8');
        let finalText = rawText;
        if (rawText.includes('__APP_CONFIG__')) {
          const sessionToken = await getOrMintUiSessionToken(hub);
          finalText = transformEntryHtml(rawText, sessionToken, hub, reqUrlObj);
          outHeaders['cache-control'] = 'no-store';
        }
        let outBuf = Buffer.from(finalText, 'utf8');
        delete outHeaders['content-encoding'];
        if (/\bgzip\b/.test(String(req.headers['accept-encoding'] || '')) && outBuf.length > 1024) {
          outBuf = zlib.gzipSync(outBuf, { level: 6 });
          outHeaders['content-encoding'] = 'gzip';
        }
        outHeaders['content-length'] = String(outBuf.length);
        res.writeHead(200, outHeaders);
        return res.end(outBuf);
      }

      if (ct.includes('event-stream') || ct.includes('connect+json') || ct.includes('grpc')) {
        outHeaders['x-accel-buffering'] = 'no';
        outHeaders['cache-control'] = 'no-store, no-transform';
      }
      res.writeHead(upRes.statusCode || 200, outHeaders);
      upRes.pipe(res);
    } catch (_) {
      if (!res.headersSent) res.writeHead(502, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Upstream response error');
    }
  });

  upReq.on('error', async (err) => {
    invalidateHubCache();
    if (!retried && (req.method === 'GET' || req.method === 'HEAD') && !res.headersSent) {
      const freshHub = await findDesktopHub(true);
      if (freshHub && (freshHub.httpPort !== hub.httpPort || freshHub.host !== hub.host)) {
        return proxyToLanguageServer(req, res, freshHub, overridePath, reqUrlObj, true);
      }
      if (!freshHub && reqUrlObj && wantsHtmlStandby(req, reqUrlObj.pathname)) {
        return serveStandbyPage(req, res, reqUrlObj, 'standby');
      }
    }
    if (!res.headersSent) res.writeHead(502, { 'Content-Type': 'application/json; charset=utf-8' });
    res.end(JSON.stringify({ ok: false, error: `Antigravity 连接中断: ${err.message}` }));
  });

  req.pipe(upReq);
}

function serveLocalFile(req, res, filePath, contentType, cacheControl = 'public, max-age=300', extraHeaders = {}) {
  if (!fs.existsSync(filePath)) {
    res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
    return res.end('Not Found');
  }
  const buf = fs.readFileSync(filePath);
  res.writeHead(200, {
    'Content-Type': contentType,
    'Cache-Control': cacheControl,
    'Content-Length': String(buf.length),
    ...extraHeaders
  });
  return res.end(req.method === 'HEAD' ? undefined : buf);
}

// ---------- HTTP Server ----------
const server = http.createServer(async (req, res) => {
  const urlObj = new URL(req.url, 'http://localhost');
  const pathname = urlObj.pathname;

  try {
    if (pathname === '/health' || pathname === '/healthz') {
      const hub = await findDesktopHub();
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
      return res.end(JSON.stringify({
        ok: true,
        mode: 'official-antigravity-lan+wan',
        theme: DEFAULT_THEME,
        availableThemes: VALID_THEMES,
        hostLabel: HOST_LABEL,
        desktopOnline: Boolean(hub),
        port: hub ? hub.httpPort : null,
        fontCircuitOpen: Date.now() < googleCircuitOpenUntil
      }));
    }

    // PWA 标准清单、Service Worker 与多尺寸图标（放行公开访问确保 iOS / Android 添加主屏幕零阻碍）
    if (pathname === '/manifest.webmanifest' && (req.method === 'GET' || req.method === 'HEAD')) {
      return serveLocalFile(
        req,
        res,
        path.join(PUBLIC_DIR, 'manifest.webmanifest'),
        'application/manifest+json; charset=utf-8',
        'public, max-age=3600'
      );
    }
    if (pathname === '/sw.js' && (req.method === 'GET' || req.method === 'HEAD')) {
      return serveLocalFile(
        req,
        res,
        path.join(PUBLIC_DIR, 'sw.js'),
        'application/javascript; charset=utf-8',
        'no-cache',
        { 'Service-Worker-Allowed': '/' }
      );
    }
    if ((pathname === '/icon.svg' || pathname === '/favicon.svg') && (req.method === 'GET' || req.method === 'HEAD')) {
      return serveLocalFile(req, res, path.join(PUBLIC_DIR, 'icon.svg'), 'image/svg+xml', 'public, max-age=86400');
    }
    if ((pathname === '/icon-192.png' || pathname === '/apple-touch-icon.png' || pathname === '/favicon.ico') && (req.method === 'GET' || req.method === 'HEAD')) {
      const png = getOrGeneratePwaPng(192);
      res.writeHead(200, { 'Content-Type': 'image/png', 'Cache-Control': 'public, max-age=86400', 'Content-Length': String(png.length) });
      return res.end(req.method === 'HEAD' ? undefined : png);
    }
    if (pathname === '/icon-512.png' && (req.method === 'GET' || req.method === 'HEAD')) {
      const png = getOrGeneratePwaPng(512);
      res.writeHead(200, { 'Content-Type': 'image/png', 'Cache-Control': 'public, max-age=86400', 'Content-Length': String(png.length) });
      return res.end(req.method === 'HEAD' ? undefined : png);
    }

    if (pathname === '/api/__agy_theme' && req.method === 'GET') {
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
      return res.end(JSON.stringify({
        ok: true,
        defaultTheme: DEFAULT_THEME,
        availableThemes: VALID_THEMES
      }));
    }

    // 主题样式与切换控制器（按请求动态注入默认主题与外网登录态标识）
    if (pathname === '/__agy_theme.css' && (req.method === 'GET' || req.method === 'HEAD')) {
      const activeTheme = normalizeTheme(urlObj.searchParams.get('theme'));
      const fp = path.join(THEMES_DIR, `${activeTheme}.css`);
      return serveLocalFile(req, res, fp, 'text/css; charset=utf-8', 'no-cache', { 'X-Agy-Theme': activeTheme });
    }

    if ((pathname === '/__agy_theme.js' || pathname === '/themes/theme-loader.js') && (req.method === 'GET' || req.method === 'HEAD')) {
      const loaderRaw = fs.readFileSync(path.join(THEMES_DIR, 'theme-loader.js'), 'utf8');
      const wanAuthed = isWanAuthedSession(req);
      const prefix = `window.__AGY_DEFAULT_THEME__=${JSON.stringify(DEFAULT_THEME)};window.__AGY_WAN_AUTHED__=${JSON.stringify(wanAuthed)};\n`;
      const buf = Buffer.from(prefix + loaderRaw, 'utf8');
      res.writeHead(200, {
        'Content-Type': 'application/javascript; charset=utf-8',
        'Cache-Control': 'no-store',
        'Content-Length': String(buf.length)
      });
      return res.end(req.method === 'HEAD' ? undefined : buf);
    }

    if (pathname.startsWith('/themes/') && pathname.endsWith('.css') && (req.method === 'GET' || req.method === 'HEAD')) {
      const name = path.basename(pathname, '.css');
      if (!VALID_THEMES.includes(name)) {
        res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
        return res.end('Theme Not Found');
      }
      return serveLocalFile(
        req,
        res,
        path.join(THEMES_DIR, `${name}.css`),
        'text/css; charset=utf-8',
        'public, max-age=300',
        { 'X-Agy-Theme': name }
      );
    }

    if (pathname === '/__agy_login' && (req.method === 'GET' || req.method === 'HEAD')) {
      if (isAuthed(req)) {
        res.writeHead(302, { Location: '/', 'Cache-Control': 'no-store' });
        return res.end();
      }
      const activeTheme = normalizeTheme(urlObj.searchParams.get('theme'));
      const htmlRaw = fs.readFileSync(path.join(PUBLIC_DIR, 'login.html'), 'utf8')
        .replace('href="/__agy_theme.css"', `href="/themes/${activeTheme}.css"`)
        .replace('<html lang="zh-CN">', activeTheme === 'obsidian-dark'
          ? `<html lang="zh-CN" data-agy-preset="${activeTheme}" class="dark">`
          : `<html lang="zh-CN" data-agy-preset="${activeTheme}">`);
      const buf = Buffer.from(htmlRaw, 'utf8');
      res.writeHead(200, {
        'Content-Type': 'text/html; charset=utf-8',
        'Cache-Control': 'no-store',
        'X-Agy-Theme': activeTheme,
        'Content-Length': String(buf.length)
      });
      return res.end(req.method === 'HEAD' ? undefined : buf);
    }

    if ((pathname === '/api/__agy_login' || pathname === '/api/login') && req.method === 'POST') {
      const ip = getClientIp(req);
      const lim = checkRateLimit(ip);
      if (!lim.ok) {
        res.writeHead(429, { 'Content-Type': 'application/json; charset=utf-8' });
        return res.end(JSON.stringify({ ok: false, error: `尝试次数过多，请 ${lim.retryAfter} 秒后再试` }));
      }
      let body = {};
      try { body = JSON.parse((await readSmallBody(req)).toString('utf8')); } catch (_) {}
      if (!checkPassword(body.password || '')) {
        recordLoginFailure(ip);
        res.writeHead(401, { 'Content-Type': 'application/json; charset=utf-8' });
        return res.end(JSON.stringify({ ok: false, error: '访问口令不正确' }));
      }
      loginAttempts.delete(ip);
      const exp = Date.now() + SESSION_TTL_MS;
      const token = signSession(exp);
      const isHttps = req.headers['x-forwarded-proto'] === 'https' || /https/.test(String(req.headers['cf-visitor'] || ''));
      const cookieFlags = [
        `${SESSION_COOKIE}=${encodeURIComponent(token)}`,
        'Path=/',
        'HttpOnly',
        'SameSite=Lax',
        `Max-Age=${Math.floor(SESSION_TTL_MS / 1000)}`
      ];
      if (isHttps) cookieFlags.push('Secure');
      res.writeHead(200, {
        'Content-Type': 'application/json; charset=utf-8',
        'Set-Cookie': cookieFlags.join('; ')
      });
      return res.end(JSON.stringify({ ok: true, redirect: '/' }));
    }

    if (pathname === '/api/__agy_logout' && req.method === 'POST') {
      res.writeHead(200, {
        'Content-Type': 'application/json; charset=utf-8',
        'Set-Cookie': `${SESSION_COOKIE}=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0`
      });
      return res.end(JSON.stringify({ ok: true }));
    }

    // Google Fonts & Icons proxy with 10-minute circuit breaker
    if (pathname.startsWith('/__gf/')) return handleGoogleAssetProxy(req, res, '/__gf', 'fonts.googleapis.com', true);
    if (pathname.startsWith('/__gfs/')) return handleGoogleAssetProxy(req, res, '/__gfs', 'fonts.gstatic.com', false);
    if (pathname.startsWith('/__gs/')) return handleGoogleAssetProxy(req, res, '/__gs', 'www.gstatic.com', false);
    if (pathname.startsWith('/__gss/')) return handleGoogleAssetProxy(req, res, '/__gss', 'ssl.gstatic.com', false);

    if (pathname === '/__agy_zh.js' && (req.method === 'GET' || req.method === 'HEAD')) {
      if (!localStaticCache.has('__zh_js')) {
        const raw = fs.readFileSync(path.join(PUBLIC_DIR, 'zh-cn.js'));
        localStaticCache.set('__zh_js', { raw, gz: zlib.gzipSync(raw, { level: 6 }) });
      }
      const hit = localStaticCache.get('__zh_js');
      const wantsGz = /\bgzip\b/.test(String(req.headers['accept-encoding'] || ''));
      const buf = wantsGz ? hit.gz : hit.raw;
      const hdrs = {
        'Content-Type': 'application/javascript; charset=utf-8',
        'Cache-Control': 'public, max-age=3600',
        'Vary': 'Accept-Encoding',
        'Content-Length': String(buf.length)
      };
      if (wantsGz) hdrs['Content-Encoding'] = 'gzip';
      res.writeHead(200, hdrs);
      return res.end(req.method === 'HEAD' ? undefined : buf);
    }
    if (pathname === '/__agy_mobile.css' && (req.method === 'GET' || req.method === 'HEAD')) {
      return serveLocalFile(req, res, path.join(PUBLIC_DIR, 'mobile-adapt.css'), 'text/css; charset=utf-8', 'public, max-age=300');
    }
    if (pathname === '/__agy_mobile.js' && (req.method === 'GET' || req.method === 'HEAD')) {
      return serveLocalFile(req, res, path.join(PUBLIC_DIR, 'mobile-adapt.js'), 'application/javascript; charset=utf-8', 'public, max-age=300');
    }

    if (!isAuthed(req)) {
      const q = urlObj.search || '';
      res.writeHead(302, { Location: '/__agy_login' + q, 'Cache-Control': 'no-store' });
      return res.end();
    }

    if (pathname === '/api/__agy_session' && req.method === 'GET') {
      const hub = await findDesktopHub();
      if (!hub) {
        res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
        return res.end(JSON.stringify({ ok: true, desktopOnline: false }));
      }
      const csrfToken = await getOrMintUiSessionToken(hub);
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
      return res.end(JSON.stringify({
        ok: true,
        desktopOnline: true,
        pid: hub.pid,
        port: hub.httpPort,
        csrfToken
      }));
    }

    if (pathname === '/login' || pathname.startsWith('/u/') || pathname.startsWith('/r/')) {
      const pParam = urlObj.searchParams.get('p');
      let dest = '/';
      if (pParam) dest = pParam.startsWith('/') ? pParam : ('/' + pParam);
      res.writeHead(302, { Location: dest, 'Cache-Control': 'no-store' });
      return res.end();
    }

    // ?demo=1 强制打开三栏主题演示与待机预览页
    if (urlObj.searchParams.get('demo') === '1' && wantsHtmlStandby(req, pathname)) {
      return serveStandbyPage(req, res, urlObj, 'demo');
    }

    const hub = await findDesktopHub();
    if (!hub) {
      if (wantsHtmlStandby(req, pathname)) {
        return serveStandbyPage(req, res, urlObj, 'standby');
      }
      res.writeHead(503, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
      return res.end(JSON.stringify({
        ok: false,
        desktopOnline: false,
        error: '正在等待本机 Google Antigravity 桌面客户端启动'
      }));
    }

    if (pathname.startsWith('/__static/') && (req.method === 'GET' || req.method === 'HEAD')) {
      const parts = pathname.split('/');
      const realFile = '/' + parts.slice(3).join('/');
      return serveCachedStaticFromLs(req, res, hub, realFile);
    }

    return proxyToLanguageServer(req, res, hub, null, urlObj, false);
  } catch (_) {
    if (!res.headersSent) res.writeHead(500, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Internal gateway error');
  }
});

// WebSocket Upgrade 代理（桌面端重启换端口后自动刷新最新 hub 无缝重连）
function forwardUpgradeToHub(req, clientSocket, head, hub, allowRetry) {
  const hubHost = hub.host || '127.0.0.1';
  let connected = false;
  const upSocket = net.connect(hub.httpPort, hubHost, () => {
    connected = true;
    const lines = [`${req.method} ${req.url} HTTP/1.1`];
    for (const [k, v] of Object.entries(req.headers)) {
      const lk = k.toLowerCase();
      if (['host', 'origin'].includes(lk)) continue;
      lines.push(`${k}: ${v}`);
    }
    lines.push(`Host: ${hubHost}:${hub.httpPort}`);
    lines.push(`Origin: http://${hubHost}:${hub.httpPort}`);
    lines.push('', '');
    upSocket.write(lines.join('\r\n'));
    if (head && head.length) upSocket.write(head);
    upSocket.pipe(clientSocket);
    clientSocket.pipe(upSocket);
  });

  upSocket.on('error', async () => {
    invalidateHubCache();
    if (!connected && allowRetry && !clientSocket.destroyed) {
      const freshHub = await findDesktopHub(true);
      if (freshHub && (freshHub.httpPort !== hub.httpPort || freshHub.host !== hub.host)) {
        return forwardUpgradeToHub(req, clientSocket, head, freshHub, false);
      }
    }
    clientSocket.destroy();
  });

  clientSocket.on('error', () => upSocket.destroy());
}

server.on('upgrade', async (req, clientSocket, head) => {
  if (!isAuthed(req)) {
    clientSocket.write('HTTP/1.1 401 Unauthorized\r\n\r\n');
    clientSocket.destroy();
    return;
  }
  const hub = await findDesktopHub();
  if (!hub) {
    clientSocket.write('HTTP/1.1 503 Service Unavailable\r\n\r\n');
    clientSocket.destroy();
    return;
  }
  forwardUpgradeToHub(req, clientSocket, head, hub, true);
});

server.requestTimeout = 0;
server.keepAliveTimeout = 65000;
server.listen(PORT, HOST, () => {
  console.log(`[agy-web] 零依赖三栏网页网关已启动: http://${HOST}:${PORT} (默认主题: ${DEFAULT_THEME})`);
  if (generatedPasswordOnBoot) {
    console.log('==========================================================');
    console.log(`  [安全] 首次运行已自动生成高强度随机外网登录口令: ${generatedPasswordOnBoot}`);
    console.log('  可随时通过 ./ops.sh reset-password 或 node ops.mjs reset-password 修改');
    console.log('==========================================================');
  }
});
