// AI 小镇 iPhone App · 服务端网关 town-gate（默认监听 :8886，支持局域网直连与反向代理公网访问）
// 一把钥匙进全部：小镇总控台（:8880）、派活中枢（:8805）、桌面端 Antigravity 实时双向会话、语音播报与本地 Token 用量。
// 优先读取 AITOWN_PASSWORD 或 ~/.config/aitown-gate/config.json；未设置时首次启动自动生成随机口令存入 ~/.config/aitown-gate/password.txt。
// 不改上游服务：全部从网关安全鉴权后代理或原生扫描。
import http from 'node:http';
import net from 'node:net';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import crypto from 'node:crypto';
import zlib from 'node:zlib';
import { spawn, execFile, execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { redact } from './redact.mjs';

const DIR = path.dirname(fileURLToPath(import.meta.url));
const HOME = os.homedir();
const PORT = Number(process.env.PORT || process.env.GATE_PORT || 8886);
const CONF_DIR = process.env.GATE_CONF_DIR || path.join(HOME, '.config/aitown-gate');
const TOKENS_FILE = path.join(CONF_DIR, 'tokens.json');
const JOBS_FILE = path.join(CONF_DIR, 'claude-jobs.json');
const ACCOUNTS_FILE = path.join(CONF_DIR, 'accounts.json');
const DISPATCH_QUEUE_FILE = path.join(CONF_DIR, 'dispatch-queue.json');
const AUDIT_FILE = path.join(CONF_DIR, 'audit.log');
const USAGE_FILE = path.join(CONF_DIR, 'usage.json');
const FALLBACK_USAGE_FILE = path.join(DIR, 'data', 'usage.json');
const PASSWORD_FILE = path.join(CONF_DIR, 'password.txt');
const TOKEN_DAYS = 365;
const COOKIE = 'town_auth';
const TOWN = Number(process.env.TOWN_PORT || 8880), HUB = Number(process.env.HUB_PORT || 8805), CS = Number(process.env.CS_PORT || 8884), ASR_PORT = Number(process.env.ASR_PORT || 8788), VOICEHUB_PORT = Number(process.env.VOICEHUB_PORT || 28770);
const MODEL = 'gemini-4-carbon-medium';
const MODELS = {
  opus: 'opus',
  sonnet: 'sonnet',
  haiku: 'haiku',
  'gemini-4-neon-high': 'gemini-4-neon-high',
  'gemini-4-neon-medium': 'gemini-4-neon-medium',
  'gemini-4-carbon-high': 'gemini-4-carbon-high',
  'gemini-4-carbon-medium': 'gemini-4-carbon-medium',
  'gemini-4-hydrogen-medium': 'gemini-4-hydrogen-medium',
  'gemini-3.8-flash-medium': 'gemini-3.8-flash-medium',
};
function resolveRequestedModel(raw) {
  if (raw == null || raw === '') return MODEL;
  const s = String(raw).trim();
  if (MODELS[s]) return MODELS[s];
  if (/^[A-Za-z0-9._:-]{2,80}$/.test(s)) return s;
  return null;
}
const PAINT_DIR = path.join(CONF_DIR, 'paintings');
const IMG_CACHE_DIR = path.join(CONF_DIR, 'img-cache');
const CHAT_UPLOAD_DIR = path.join(CONF_DIR, 'chat-uploads');
const TTS_CACHE_DIR = path.join(CONF_DIR, 'tts-cache');
const VIDEO_CACHE_DIR = path.join(CONF_DIR, 'video-cache');
const BRIDGE_FILE = path.join(CONF_DIR, 'sid-bridge.json');
const BRIDGE_LOGS = path.join(CONF_DIR, 'bridge-logs');
const FF_PR_DAEMON = process.env.AITOWN_PR_DAEMON || 'http://127.0.0.1:18829';

fs.mkdirSync(CONF_DIR, { recursive: true, mode: 0o700 });
fs.mkdirSync(PAINT_DIR, { recursive: true, mode: 0o700 });
fs.mkdirSync(IMG_CACHE_DIR, { recursive: true, mode: 0o700 });
fs.mkdirSync(CHAT_UPLOAD_DIR, { recursive: true, mode: 0o700 });
fs.mkdirSync(TTS_CACHE_DIR, { recursive: true, mode: 0o700 });
fs.mkdirSync(VIDEO_CACHE_DIR, { recursive: true, mode: 0o700 });
fs.mkdirSync(BRIDGE_LOGS, { recursive: true, mode: 0o700 });
let sidBridge = {};
try { sidBridge = JSON.parse(fs.readFileSync(BRIDGE_FILE, 'utf8')); } catch {}
let CONF = {};
try { CONF = JSON.parse(fs.readFileSync(path.join(CONF_DIR, 'config.json'), 'utf8')); } catch {}
const PROJECTS_DIR = (process.env.AITOWN_PROJECTS_DIR || CONF.projects_dir || path.join(HOME, 'Projects')).replace(/\/+$/, '');
const USAGE_CMD = process.env.USAGE_CMD ?? CONF.usage_cmd ?? '';
const REVIEW_DIR = path.resolve(String(process.env.AITOWN_REVIEW_DIR || CONF.review_dir || path.join(HOME, 'Movies', 'AITownReview')));
const REVIEW_DISPLAY_DIR = REVIEW_DIR.startsWith(HOME + '/') ? `~/${REVIEW_DIR.slice(HOME.length + 1)}` : REVIEW_DIR;

function isExecutableFile(fp) {
  if (!fp) return false;
  try {
    const st = fs.statSync(fp);
    if (!st.isFile()) return false;
    fs.accessSync(fp, fs.constants.X_OK);
    return true;
  } catch {
    return false;
  }
}

function findExecutable(name, extraCandidates = [], explicitFirst = '') {
  if (explicitFirst && isExecutableFile(explicitFirst)) {
    try { return fs.realpathSync(explicitFirst); } catch { return explicitFirst; }
  }
  const pathDirs = String(process.env.PATH || '').split(path.delimiter).filter(Boolean);
  for (const dir of pathDirs) {
    const cand = path.join(dir, name);
    if (isExecutableFile(cand)) {
      try { return fs.realpathSync(cand); } catch { return cand; }
    }
  }
  for (const cand of extraCandidates) {
    if (isExecutableFile(cand)) {
      try { return fs.realpathSync(cand); } catch { return cand; }
    }
  }
  return '';
}

function resolveAgyBin(explicitBin = '') {
  const found = findExecutable('agy', [
    path.join(HOME, '.local/bin/agy'),
    '/opt/homebrew/bin/agy',
    '/usr/local/bin/agy',
    '/Applications/Antigravity.app/Contents/Resources/app/bin/agy',
  ], explicitBin);
  return found || explicitBin || path.join(HOME, '.local/bin/agy');
}

const FFMPEG_BIN = findExecutable('ffmpeg', ['/opt/homebrew/bin/ffmpeg', '/usr/local/bin/ffmpeg', '/usr/bin/ffmpeg']);
const FFPROBE_BIN = findExecutable('ffprobe', ['/opt/homebrew/bin/ffprobe', '/usr/local/bin/ffprobe', '/usr/bin/ffprobe']);
const AFCONVERT_BIN = isExecutableFile('/usr/bin/afconvert') ? '/usr/bin/afconvert' : '';
const AFINFO_BIN = isExecutableFile('/usr/bin/afinfo') ? '/usr/bin/afinfo' : '';
const SAY_BIN = isExecutableFile('/usr/bin/say') ? '/usr/bin/say' : '';
const QLMANAGE_BIN = isExecutableFile('/usr/bin/qlmanage') ? '/usr/bin/qlmanage' : '';
const SIPS_BIN = isExecutableFile('/usr/bin/sips') ? '/usr/bin/sips' : '';

function isPortOpen(port, timeoutMs = 280) {
  return new Promise((resolve) => {
    const sock = net.connect({ host: '127.0.0.1', port: Number(port) });
    let done = false;
    const finish = (ok) => {
      if (done) return;
      done = true;
      try { sock.destroy(); } catch {}
      resolve(ok);
    };
    sock.setTimeout(timeoutMs);
    sock.once('connect', () => finish(true));
    sock.once('timeout', () => finish(false));
    sock.once('error', () => finish(false));
  });
}

const serviceListenCache = new Map();
async function isServiceListening(port, ttlMs = 2500) {
  const hit = serviceListenCache.get(port);
  if (hit && Date.now() - hit.t < ttlMs) return hit.ok;
  const ok = await isPortOpen(port, 300);
  serviceListenCache.set(port, { t: Date.now(), ok });
  return ok;
}

const log = (...a) => console.log(new Date().toISOString(), ...a);
const sha = (s) => crypto.createHash('sha256').update(s).digest('hex');
const readJson = (f, d) => { try { return JSON.parse(fs.readFileSync(f, 'utf8')); } catch { return d; } };
const writeJson = (f, obj) => { const t = f + '.tmp'; fs.writeFileSync(t, JSON.stringify(obj), { mode: 0o600 }); fs.renameSync(t, f); };

let ffProjectsCache = { ts: 0, data: null };

function loadFinalFinalConfig() {
  const baseUrl = String(process.env.AITOWN_REVIEW_URL || CONF.review_url || '').trim().replace(/\/+$/, '');
  const adminKey = String(process.env.AITOWN_REVIEW_ADMIN_KEY || CONF.review_admin_key || '').trim();
  return { baseUrl, adminKey };
}

async function ffUpstream(method, apiPath, bodyObj = null, timeoutMs = 15000) {
  const cfg = loadFinalFinalConfig();
  if (!cfg.baseUrl || !cfg.adminKey) {
    return { status: 503, unconfigured: true, data: { ok: false, unconfigured: true, error: '未配置外部审片服务' }, baseUrl: cfg.baseUrl, adminKey: '' };
  }
  const headers = {
    'X-Admin-Key': cfg.adminKey,
    'User-Agent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 AITownGate/3.2',
    'Accept': 'application/json',
  };
  const opts = { method, headers, signal: AbortSignal.timeout(timeoutMs) };
  if (bodyObj !== null && method !== 'GET' && method !== 'HEAD') {
    headers['Content-Type'] = 'application/json';
    opts.body = JSON.stringify(bodyObj);
  }
  const resp = await fetch(`${cfg.baseUrl}${apiPath}`, opts);
  const text = await resp.text();
  let data = {};
  try { data = text ? JSON.parse(text) : {}; } catch { data = { error: text.slice(0, 200) }; }
  return { status: resp.status, data, baseUrl: cfg.baseUrl, adminKey: cfg.adminKey };
}

function signFFMediaPath(rawPath, adminKey) {
  const s = String(rawPath || '').trim();
  const key = String(adminKey || '').trim();
  if (!s || !key) return s;
  const cfg = loadFinalFinalConfig();
  const baseOrigin = cfg.baseUrl || 'http://localhost';
  let u;
  try {
    u = new URL(s, baseOrigin);
  } catch {
    return s;
  }
  const m = u.pathname.match(/^\/media\/([a-zA-Z0-9_\-]+)\/([a-zA-Z0-9_.\-]+)$/);
  if (!m) return s;
  const [, vid, asset] = m;
  const nowSec = Math.floor(Date.now() / 1000);
  const expSec = Math.ceil((nowSec + 6 * 3600) / (6 * 3600)) * (6 * 3600) + 18 * 3600;
  const sig = crypto.createHmac('sha256', key).update(`ff_media_v2:${vid}:${asset}:${expSec}`).digest('hex');
  u.searchParams.delete('mt');
  u.searchParams.set('mt', `${expSec}.${sig}`);
  return /^https?:\/\//i.test(s) ? u.toString() : `${u.pathname}${u.search}`;
}

function sanitizeFFProjectForApp(proj, adminKey) {
  if (!proj || typeof proj !== 'object') return proj;
  const cleanPass = proj.passcode && String(proj.passcode).trim() === String(adminKey || '').trim() ? '' : (proj.passcode || '');
  return {
    ...proj,
    passcode: cleanPass,
    poster_url: proj.poster_url ? signFFMediaPath(proj.poster_url, adminKey) : proj.poster_url,
  };
}

function signFFAttachmentObj(a, adminKey) {
  if (!a || typeof a !== 'object') return a;
  return {
    ...a,
    url: a.url ? signFFMediaPath(a.url, adminKey) : a.url,
    thumb_url: a.thumb_url ? signFFMediaPath(a.thumb_url, adminKey) : a.thumb_url,
  };
}

function signFFCommentObj(c, adminKey) {
  if (!c || typeof c !== 'object') return c;
  return {
    ...c,
    attachments: Array.isArray(c.attachments)
      ? c.attachments.map((a) => signFFAttachmentObj(a, adminKey))
      : [],
  };
}

const FF_LOCAL_HOT_ROOT = String(process.env.AITOWN_REVIEW_HOT_DIR || CONF.review_hot_dir || '').trim();
const FF_LAN_HTTPS_BASE = String(process.env.AITOWN_REVIEW_LAN_URL || CONF.review_lan_url || '').trim().replace(/\/+$/, '');

function extractRealViewerIp(req) {
  const xff = String(req.headers['x-forwarded-for'] || '').split(',')[0].trim();
  const realIp = String(req.headers['x-real-client-ip'] || req.headers['x-real-ip'] || '').trim();
  const cfIp = String(req.headers['cf-connecting-ip'] || '').trim();
  const sockIp = String(req.socket?.remoteAddress || '').trim();
  const chosen = cfIp || xff || realIp || sockIp;
  return chosen.replace(/^::ffff:/, '');
}

function isPrivateOrLoopbackIp(ip) {
  if (!ip) return false;
  if (ip === '127.0.0.1' || ip === '::1') return true;
  if (ip.startsWith('192.168.') || ip.startsWith('10.')) return true;
  const m172 = ip.match(/^172\.(\d+)\./);
  if (m172 && Number(m172[1]) >= 16 && Number(m172[1]) <= 31) return true;
  const m100 = ip.match(/^100\.(\d+)\./);
  if (m100 && Number(m100[1]) >= 64 && Number(m100[1]) <= 127) return true;
  return false;
}

function isViewerOnHomeNetwork(req) {
  const hasForwarded = Boolean(
    req.headers['x-forwarded-for'] || req.headers['cf-connecting-ip'] || req.headers['x-real-client-ip']
  );
  const ip = extractRealViewerIp(req);
  if (!hasForwarded && isPrivateOrLoopbackIp(ip)) return true;
  return false;
}

function maybeRewriteToLanHot(signedPath, vid, asset) {
  if (!signedPath || !vid || !asset || !FF_LOCAL_HOT_ROOT || !FF_LAN_HTTPS_BASE) return signedPath;
  if (/^https?:\/\//i.test(signedPath)) return signedPath;
  try {
    const fp = path.join(FF_LOCAL_HOT_ROOT, vid, asset);
    if (fs.existsSync(fp)) {
      return `${FF_LAN_HTTPS_BASE}${signedPath}`;
    }
  } catch {}
  return signedPath;
}

function signFFVersionObj(v, adminKey, useLanHot = false) {
  if (!v || typeof v !== 'object') return v;
  let posterUrl = v.poster_url ? signFFMediaPath(v.poster_url, adminKey) : v.poster_url;
  let mp4Url = v.mp4_url ? signFFMediaPath(v.mp4_url, adminKey) : v.mp4_url;
  let proxyUrl = v.proxy_mp4_url ? signFFMediaPath(v.proxy_mp4_url, adminKey) : v.proxy_mp4_url;
  if (useLanHot && v.id) {
    mp4Url = maybeRewriteToLanHot(mp4Url, v.id, 'stream.mp4');
    proxyUrl = maybeRewriteToLanHot(proxyUrl, v.id, 'proxy.mp4');
  }
  return {
    ...v,
    poster_url: posterUrl,
    mp4_url: mp4Url,
    proxy_mp4_url: proxyUrl,
  };
}

const FF_LEARNER_SCRIPT = String(process.env.AITOWN_REVIEW_LEARNER || CONF.review_learner_script || '').trim();
const FF_LEARNER_LOG = path.join(HOME, 'Library', 'Logs', 'aitown-review-learner.log');
const ffLearnerInflight = new Map();

function triggerReviewLearnerAsync(shareToken, title = '', source = 'approve') {
  if (!FF_LEARNER_SCRIPT) return false;
  const tok = String(shareToken || '').trim();
  if (!/^[a-zA-Z0-9_\-]{4,40}$/.test(tok)) return false;
  const nowMs = Date.now();
  const prevMs = ffLearnerInflight.get(tok) || 0;
  if (nowMs - prevMs < 15000) return false;
  ffLearnerInflight.set(tok, nowMs);
  try {
    if (!fs.existsSync(FF_LEARNER_SCRIPT)) return false;
    fs.mkdirSync(path.dirname(FF_LEARNER_LOG), { recursive: true });
    const logFd = fs.openSync(FF_LEARNER_LOG, 'a');
    const child = spawn('/usr/bin/env', ['python3', FF_LEARNER_SCRIPT, '--token', tok, '--source', source], {
      detached: true,
      stdio: ['ignore', logFd, logFd],
      env: {
        ...process.env,
        PATH: `${HOME}/.local/bin:${HOME}/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin`,
      },
    });
    child.unref();
    try { fs.closeSync(logFd); } catch {}
    return true;
  } catch {
    return false;
  }
}

// ---------- 鉴权（优先环境变量 AITOWN_PASSWORD -> config.json -> password.txt；首次启动自动生成随机口令） ----------
function resolveActivePassword() {
  const envPw = String(process.env.AITOWN_PASSWORD || '').trim();
  if (envPw) return { pw: envPw, autoGenerated: false };
  const confPw = String(CONF.password || '').trim();
  if (confPw) return { pw: confPw, autoGenerated: false };
  try {
    if (fs.existsSync(PASSWORD_FILE)) {
      const filePw = fs.readFileSync(PASSWORD_FILE, 'utf8').trim();
      if (filePw) return { pw: filePw, autoGenerated: false };
    }
  } catch {}
  const generated = crypto.randomBytes(12).toString('base64url');
  try {
    fs.writeFileSync(PASSWORD_FILE, generated + '\n', { mode: 0o600 });
  } catch {}
  return { pw: generated, autoGenerated: true };
}
const INITIAL_PW_STATE = resolveActivePassword();

function checkPassword(pw) {
  if (typeof pw !== 'string' || !pw || pw.length > 200) return false;
  const expected = resolveActivePassword().pw;
  if (!expected) return false;
  const a = sha(pw), b = sha(String(expected));
  return crypto.timingSafeEqual(Buffer.from(a, 'hex'), Buffer.from(b, 'hex'));
}

let tokens = readJson(TOKENS_FILE, {});
let tokensMtimeMs = (() => { try { return fs.statSync(TOKENS_FILE).mtimeMs; } catch { return 0; } })();
let tokSaveTimer = null;
const saveTokens = (now = false) => {
  if (now) { clearTimeout(tokSaveTimer); tokSaveTimer = null; try { writeJson(TOKENS_FILE, tokens); } catch (e) { log('保存令牌失败', e.message); } return; }
  if (!tokSaveTimer) tokSaveTimer = setTimeout(() => saveTokens(true), 30e3);
};
function issueToken(device, ip) {
  const tok = crypto.randomBytes(32).toString('base64url');
  const now = Date.now();
  tokens[sha(tok)] = { device: String(device || '未命名设备').slice(0, 60), created: now, expires: now + TOKEN_DAYS * 86400e3, last: now, ip };
  saveTokens(true);
  return { tok, rec: tokens[sha(tok)] };
}
function parseCookies(req) {
  const out = {};
  for (const part of (req.headers.cookie || '').split(';')) {
    const i = part.indexOf('='); if (i < 0) continue;
    try { out[part.slice(0, i).trim()] = decodeURIComponent(part.slice(i + 1).trim()); } catch {}
  }
  return out;
}
function tokenOf(req) {
  const h = req.headers.authorization || '';
  if (/^Bearer\s+/i.test(h)) return h.replace(/^Bearer\s+/i, '').trim();
  const ck = parseCookies(req)[COOKIE];
  if (ck) return ck;
  // 原生 AVPlayer 视频流 Range 请求支持 URL query ?auth=<token> 鉴权
  if (req.url && (req.url.startsWith('/api/local-video?') || req.url.startsWith('/api/local-video-thumb?'))) {
    try {
      const u = new URL(req.url, 'http://127.0.0.1');
      const qTok = (u.searchParams.get('auth') || '').trim();
      if (qTok) return qTok;
    } catch {}
  }
  return '';
}
function isDirectLoopbackRequest(req) {
  if (
    req.headers['cf-connecting-ip'] ||
    req.headers['cf-ray'] ||
    req.headers['x-forwarded-for'] ||
    req.headers['x-forwarded-host'] ||
    req.headers['x-real-ip'] ||
    req.headers['x-real-client-ip']
  ) {
    return false;
  }
  const ra = String(req.socket?.remoteAddress || '').replace(/^::ffff:/, '');
  return ra === '127.0.0.1' || ra === '::1';
}

/** 返回 { key, rec } 或 null（本机 127.0.0.1 / ::1 回环请求默认免密放行，局域网与公网仍走口令鉴权） */
function auth(req) {
  const tok = tokenOf(req);
  if (tok && tok.length <= 200) {
    const key = sha(tok);
    let rec = tokens[key];
    if (!rec) {
      try {
        const st = fs.statSync(TOKENS_FILE);
        if (st.mtimeMs > tokensMtimeMs) {
          tokensMtimeMs = st.mtimeMs;
          const fresh = readJson(TOKENS_FILE, null);
          if (fresh && typeof fresh === 'object') {
            Object.assign(tokens, fresh);
            rec = tokens[key];
          }
        }
      } catch {}
    }
    if (rec) {
      if (rec.expires < Date.now()) {
        delete tokens[key];
        saveTokens(true);
      } else {
        if (Date.now() - rec.last > 60e3) { rec.last = Date.now(); saveTokens(); }
        return { key, rec };
      }
    }
  }
  if (process.env.AITOWN_REQUIRE_LOCAL_AUTH !== '1' && isDirectLoopbackRequest(req)) {
    const now = Date.now();
    return {
      key: '__loopback__',
      loopback: true,
      rec: { device: '本机直连 (Loopback)', created: now, expires: now + TOKEN_DAYS * 86400e3, last: now, ip: '127.0.0.1' },
    };
  }
  return null;
}
// 过期令牌每天清一次
setInterval(() => { let n = 0; for (const [k, r] of Object.entries(tokens)) if (r.expires < Date.now()) { delete tokens[k]; n++; } if (n) saveTokens(true); }, 86400e3).unref();

const clientIp = (req) => String(req.headers['cf-connecting-ip'] || req.socket.remoteAddress || '').replace(/^::ffff:/, '');
const isHttps = (req) => req.headers['x-forwarded-proto'] === 'https' || /https/.test(req.headers['cf-visitor'] || '');
const fails = new Map();
function tooMany(ip) {
  const now = Date.now();
  const arr = (fails.get(ip) || []).filter((t) => now - t < 15 * 60e3);
  fails.set(ip, arr);
  let total = 0; for (const a of fails.values()) total += a.filter((t) => now - t < 15 * 60e3).length;
  return arr.length >= 8 || total >= 40;
}
const cookieAttrs = (req, tok, maxAge) => [`${COOKIE}=${tok}`, 'Path=/', 'HttpOnly', 'SameSite=Lax', `Max-Age=${maxAge}`, ...(isHttps(req) ? ['Secure'] : [])].join('; ');

// ---------- HTTP 工具 ----------
const SEC = { 'x-content-type-options': 'nosniff', 'referrer-policy': 'same-origin', 'x-robots-tag': 'noindex, nofollow' };
const wantsGzip = (req) => /\bgzip\b/.test(req.headers['accept-encoding'] || '');
function sendBody(res, code, body, type, extra = {}) {
  const h = { 'content-type': type, 'cache-control': 'no-store', vary: 'accept-encoding', ...SEC, ...extra };
  if (body.length > 1024 && wantsGzip(res.req)) { body = zlib.gzipSync(body, { level: 6 }); h['content-encoding'] = 'gzip'; }
  h['content-length'] = body.length;
  res.writeHead(code, h);
  res.end(res.req.method === 'HEAD' ? undefined : body);
}
const sendJson = (res, code, obj, extra) => sendBody(res, code, Buffer.from(JSON.stringify(obj)), 'application/json; charset=utf-8', extra);
const redirect = (res, loc, extra = {}) => { res.writeHead(303, { location: loc, 'cache-control': 'no-store', ...extra }); res.end(); };
function readBody(req, max = 64 * 1024) {
  return new Promise((resolve, reject) => {
    let n = 0; const chunks = [];
    req.on('data', (c) => { n += c.length; if (n > max) { reject(Object.assign(new Error('请求太大'), { code: 413 })); req.destroy(); } else chunks.push(c); });
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}
async function readJsonBody(req) {
  const raw = (await readBody(req)).toString('utf8');
  if (!raw.trim()) return {};
  try { const o = JSON.parse(raw); return o && typeof o === 'object' ? o : {}; } catch { throw Object.assign(new Error('JSON 不对'), { code: 400 }); }
}

/** 调本机上游，整包拿回 */
function upstream(port, method, p, { headers = {}, body = null, timeout = 20000 } = {}) {
  return new Promise((resolve) => {
    const h = { ...headers };
    if (body) h['content-length'] = Buffer.byteLength(body);
    const r = http.request({ host: '127.0.0.1', port, method, path: p, headers: h, timeout }, (up) => {
      const chunks = [];
      up.on('data', (c) => chunks.push(c));
      up.on('end', () => resolve({ status: up.statusCode, headers: up.headers, body: Buffer.concat(chunks) }));
      up.on('error', () => resolve({ status: 502, headers: {}, body: Buffer.from(JSON.stringify({ error: '上游中断' })) }));
    });
    r.on('timeout', () => r.destroy(new Error('超时')));
    r.on('error', (e) => resolve({ status: 502, headers: {}, body: Buffer.from(JSON.stringify({ error: `服务连不上：${e.message}` })), err: e }));
    if (body) r.write(body);
    r.end();
  });
}
const upJson = (r) => { try { return JSON.parse(r.body.toString('utf8')); } catch { return null; } };
function relay(res, r) {
  const type = r.headers['content-type'] || 'application/json; charset=utf-8';
  let body = r.body;
  if (r.headers['content-encoding'] === 'gzip') body = zlib.gunzipSync(body);
  sendBody(res, r.status, body, type);
}

/** 流式转发给小镇：原样透传，客户端声明 gzip 时边转边压 */
const COMPRESSIBLE = /^(text\/|application\/(json|javascript|xml|wasm)|image\/svg)/;
function proxyStream(req, res, port, p, body = null) {
  const h = {};
  for (const k of ['accept', 'if-modified-since', 'if-none-match', 'range', 'content-type', 'user-agent']) if (req.headers[k]) h[k] = req.headers[k];
  if (body) h['content-length'] = body.length;
  const up = http.request({ host: '127.0.0.1', port, method: req.method, path: p, headers: h, timeout: 60000 }, (ur) => {
    const out = {};
    for (const [k, v] of Object.entries(ur.headers)) if (!['connection', 'keep-alive', 'transfer-encoding', 'server', 'date', 'set-cookie'].includes(k)) out[k] = v;
    const type = String(ur.headers['content-type'] || '');
    if (/json/.test(type)) out['cache-control'] = 'no-store';
    Object.assign(out, SEC);
    const gz = req.method !== 'HEAD' && ur.statusCode === 200 && !ur.headers['content-encoding'] && COMPRESSIBLE.test(type) && wantsGzip(req)
      && !(Number(ur.headers['content-length']) > 0 && Number(ur.headers['content-length']) < 1024);
    out.vary = 'accept-encoding';
    if (gz) { delete out['content-length']; out['content-encoding'] = 'gzip'; }
    res.writeHead(ur.statusCode, out);
    if (gz) ur.pipe(zlib.createGzip({ level: 6 })).pipe(res); else ur.pipe(res);
  });
  up.on('timeout', () => up.destroy(new Error('超时')));
  up.on('error', (e) => {
    if (!res.headersSent) {
      if (port === TOWN && (req.method === 'GET' || req.method === 'HEAD')) {
        try {
          const reqPath = new URL(req.url || '/', 'http://127.0.0.1').pathname;
          return handleTownFallback(req, res, reqPath);
        } catch {}
      }
      sendJson(res, 502, { error: `上游服务暂不可达：${e.message}` });
    } else {
      res.destroy();
    }
  });
  res.on('close', () => up.destroy());
  if (body) up.write(body);
  up.end();
}

// ---------- 文本消息语音播报（本地语音合成 + 文本清洗 + AAC 缓存 + 首句秒开队列） ----------
const TTS_PRESET_VOICES = [
  { id: 'default-female', engine: 'system', title: '自然女声', subtitle: '默认 · 清爽自然女声' },
  { id: 'default-male', engine: 'system', title: '沉稳男声', subtitle: '沉稳清晰 · 适合长篇技术汇报' },
  { id: 'narrator', engine: 'system', title: '播报音色', subtitle: '温和均衡 · 适合文档与日志朗读' },
  { id: 'serena', engine: 'qwen', title: 'Serena 女声', subtitle: '可选 TTS 网关 · 中英混读女声' },
  { id: 'eric', engine: 'qwen', title: 'Eric 男声', subtitle: '可选 TTS 网关 · 干练利落男声' },
];
const TTS_QWEN_SPEAKERS = new Set(['serena', 'vivian', 'uncle_fu', 'ryan', 'aiden', 'ono_anna', 'sohee', 'eric', 'dylan']);
const TTS_CLONE_SPEAKERS = new Set(['default-female', 'default-male', 'narrator']);

function resolveTtsVoice(rawVoice, rawEngine) {
  const v = typeof rawVoice === 'string' && rawVoice.trim() ? rawVoice.trim() : 'default-female';
  const preset = TTS_PRESET_VOICES.find((x) => x.id === v);
  if (preset) return { voice: preset.id, engine: preset.engine };
  const e = typeof rawEngine === 'string' && rawEngine.trim() ? rawEngine.trim() : '';
  if (e) return { voice: v, engine: e };
  if (v.startsWith('doubao:')) return { voice: v, engine: 'doubao' };
  if (v.startsWith('gsv:')) return { voice: v, engine: 'gsv' };
  if (TTS_CLONE_SPEAKERS.has(v)) return { voice: v, engine: 'system' };
  if (TTS_QWEN_SPEAKERS.has(v)) return { voice: v, engine: 'qwen' };
  if (v.includes('Neural') || v.includes('-')) return { voice: v, engine: 'edge' };
  return { voice: 'default-female', engine: 'system' };
}

function ttsCacheKey(text, voice, engine) {
  return sha(`v1|${engine}|${voice}|${text.trim()}`).slice(0, 28);
}

function ttsFullCacheKey(cleanText, voice, engine) {
  return 'full_' + sha(`full_v2|${engine}|${voice}|${cleanText.trim()}`).slice(0, 28);
}

function safeDecodeURIComponent(str) {
  try { return decodeURIComponent(str); } catch { return str; }
}

function simplifyPathLabel(p) {
  const clean = String(p || '').replace(/#L\d+(?:-L?\d+)?$/i, '').replace(/\/+$/, '');
  const base = path.posix.basename(clean);
  if (!base || base.length > 42 || /^[0-9a-f-]{20,}$/i.test(base)) return '路径已省略';
  return base;
}

function cleanTextForTts(raw, maxChars = 4800) {
  const kept = [];
  const keepWord = (m) => { kept.push(m); return `\u0000KW${kept.length - 1}\u0000`; };
  let s = String(raw || '')
    .replace(/\r\n/g, '\n')
    .replace(/```[\s\S]*?```/g, '。代码块已省略。')
    .replace(/!\[([^\]]*)\]\([^)]*\)/g, (_m, alt) => {
      const a = String(alt || '').trim();
      if (a && !/\.(png|jpe?g|webp|gif|svg)$/i.test(a) && a.length <= 36) return `。图示：${a}。`;
      return '。图片已省略。';
    })
    .replace(/\[([^\]]+)\]\(([^)]+)\)/g, (_m, label) => {
      const l = String(label || '').trim();
      if (!l) return '';
      if (l.startsWith('/') || l.startsWith('~/') || l.startsWith('file://')) return simplifyPathLabel(l);
      return l.replace(/#L\d+(?:-L?\d+)?$/i, '');
    })
    .replace(/\b(?:Three|Node|Next|Nuxt|Vue|React|Express|D3|Chart|Video|Socket)\.js\b/gi, keepWord)
    .replace(/file:\/\/\/[^\s)）\]>]+/gi, (m) => simplifyPathLabel(safeDecodeURIComponent(m.slice(7))))
    .replace(/https?:\/\/[^\s)）\]>]+/gi, '链接已省略')
    .replace(/(?:~|\.{1,2})?\/(?:Volumes|Users|tmp|private|opt|var|etc|Library)\/[A-Za-z0-9._\-\u4e00-\u9fa5/]+/g, (m) => simplifyPathLabel(m))
    .replace(/\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b/gi, '')
    .replace(/^\s*\|[\s\-:|]+\|\s*$/gm, '')
    .replace(/^\s*\|(.+)\|\s*$/gm, (_m, row) => row.split('|').map((c) => c.trim()).filter(Boolean).join('，'))
    .replace(/`([^`\n]{1,90})`/g, '$1')
    .replace(/<[^>]+>/g, '')
    .replace(/^\s{0,3}#{1,6}\s+/gm, '')
    .replace(/^\s{0,3}[-*+•]\s+/gm, '')
    .replace(/^\s{0,3}(\d+)\.\s+/gm, '第$1点，')
    .replace(/(\d+)\s*[x×]\s*(\d+)/g, '$1乘$2')
    .replace(/@\s*(\d+)\s*fps/gi, '每秒$1帧')
    .replace(/\b(\d+(?:\.\d+)?)\s*kHz\b/gi, '$1千赫兹')
    .replace(/\b(\d+(?:\.\d+)?)\s*kbps\b/gi, '$1千比特每秒')
    .replace(/\b[A-Za-z0-9]+(?:[_-][A-Za-z0-9]+){3,}\b/g, '')
    .replace(/[*_~>#]/g, '')
    .replace(/\u0000KW(\d+)\u0000/g, (_m, idx) => kept[Number(idx)] || '');

  s = s
    .replace(/[ \t]+/g, ' ')
    .replace(/\n{2,}/g, '。\n')
    .replace(/(代码块已省略。[。\s]*){2,}/g, '代码块已省略。')
    .replace(/(图片已省略。[。\s]*){2,}/g, '图片已省略。')
    .replace(/(链接已省略[，,。\s]*){2,}/g, '链接已省略。')
    .replace(/(路径已省略[，,、。\s]*){2,}/g, '路径已省略。')
    .replace(/[。]{2,}/g, '。')
    .trim();

  if (!s) return '这条消息是图片或代码内容，请查看屏幕。';
  if (s.length > maxChars) {
    return `${s.slice(0, maxChars - 16).trim()}。后续内容请看文字。`;
  }
  return s;
}

function splitClauseWithLimit(sentence, limit) {
  const parts = sentence.split(/(?<=[，,、；;：:])/);
  const out = [];
  let cur = '';
  for (const p of parts) {
    const t = p.trim();
    if (!t) continue;
    if (t.length > limit) {
      if (cur) { out.push(cur); cur = ''; }
      for (let i = 0; i < t.length; i += limit) out.push(t.slice(i, i + limit));
      continue;
    }
    if (cur && (cur.length + t.length) > limit) {
      out.push(cur);
      cur = t;
    } else {
      cur += t;
    }
  }
  if (cur.trim()) out.push(cur.trim());
  return out;
}

function splitTtsSegments(cleanText) {
  const rawPieces = String(cleanText || '')
    .split(/(?<=[。！？!?\n])/)
    .map((x) => x.replace(/\s+/g, ' ').trim())
    .filter((x) => x && !/^[。，,、；;：:!！？?.…-]+$/.test(x));
  if (!rawPieces.length) return ['这条消息是图片或代码内容，请查看屏幕。'];

  const FIRST_LIMIT = 90;
  const NEXT_LIMIT = 165;
  const out = [];
  let cur = '';

  for (const piece of rawPieces) {
    const curLimit = out.length === 0 ? FIRST_LIMIT : NEXT_LIMIT;
    if (piece.length > curLimit) {
      if (cur) { out.push(cur); cur = ''; }
      const subLimit = out.length === 0 ? FIRST_LIMIT : NEXT_LIMIT;
      const subs = splitClauseWithLimit(piece, subLimit);
      for (const sub of subs) {
        if (out.length === 0 && sub.length > FIRST_LIMIT) {
          out.push(...splitClauseWithLimit(sub, FIRST_LIMIT));
        } else {
          out.push(sub);
        }
      }
      continue;
    }
    if (cur && (cur.length + piece.length) > curLimit) {
      out.push(cur);
      cur = piece;
    } else {
      cur = cur ? `${cur}${piece}` : piece;
    }
  }
  if (cur.trim()) out.push(cur.trim());
  return out.filter(Boolean);
}

const ttsInflight = new Map();
const ttsHighQueue = [];
const ttsLowQueue = [];
let ttsWorkerRunning = false;

function promoteTtsKey(key) {
  for (let i = ttsLowQueue.length - 1; i >= 0; i--) {
    if (ttsLowQueue[i].key === key) {
      const [job] = ttsLowQueue.splice(i, 1);
      ttsHighQueue.unshift(job);
    }
  }
}

function scheduleTtsTask(priority, key, engine, fn) {
  // 云端引擎（豆包声音复刻 / Edge Neural）不占本地 Metal GPU，前台高优播放直接并发零等待直通
  if (priority && (engine === 'doubao' || engine === 'edge')) {
    return Promise.resolve().then(fn);
  }
  return new Promise((resolve, reject) => {
    const job = { key, fn, resolve, reject };
    if (priority) ttsHighQueue.push(job);
    else ttsLowQueue.push(job);
    pumpTtsQueue();
  });
}

async function pumpTtsQueue() {
  if (ttsWorkerRunning) return;
  ttsWorkerRunning = true;
  while (ttsHighQueue.length || ttsLowQueue.length) {
    const job = ttsHighQueue.shift() || ttsLowQueue.shift();
    if (!job) break;
    try {
      const res = await job.fn();
      job.resolve(res);
    } catch (err) {
      job.reject(err);
    }
  }
  ttsWorkerRunning = false;
}

function transcodeWavToM4a(wavBuf, outM4aPath) {
  return new Promise((resolve) => {
    const tmpWav = `${outM4aPath}.${process.pid}.${Date.now()}.wav`;
    const tmpM4a = `${outM4aPath}.${process.pid}.${Date.now()}.part.m4a`;
    try {
      fs.writeFileSync(tmpWav, wavBuf, { mode: 0o600 });
    } catch (e) {
      return resolve({ ok: false, error: e.message });
    }
    const cleanWav = () => { try { fs.unlinkSync(tmpWav); } catch {} };
    const finishProc = (code) => {
      cleanWav();
      try {
        if (code === 0 && fs.existsSync(tmpM4a) && fs.statSync(tmpM4a).size > 256) {
          fs.renameSync(tmpM4a, outM4aPath);
          return resolve({ ok: true, path: outM4aPath, mime: 'audio/mp4' });
        }
      } catch {}
      try { fs.unlinkSync(tmpM4a); } catch {}
      resolve({ ok: false, error: `音频转码失败(${code})` });
    };
    if (FFMPEG_BIN) {
      const ff = spawn(FFMPEG_BIN, [
        '-v', 'error', '-y', '-i', tmpWav,
        '-ac', '1', '-ar', '24000', '-c:a', 'aac', '-b:a', '64k',
        '-movflags', '+faststart', '-f', 'ipod', tmpM4a,
      ], { stdio: 'ignore' });
      ff.on('close', finishProc);
      ff.on('error', (e) => { cleanWav(); try { fs.unlinkSync(tmpM4a); } catch {} resolve({ ok: false, error: e.message }); });
      return;
    }
    if (AFCONVERT_BIN) {
      const af = spawn(AFCONVERT_BIN, ['-f', 'm4af', '-d', 'aac', tmpWav, tmpM4a], { stdio: 'ignore' });
      af.on('close', finishProc);
      af.on('error', (e) => { cleanWav(); try { fs.unlinkSync(tmpM4a); } catch {} resolve({ ok: false, error: e.message }); });
      return;
    }
    cleanWav();
    resolve({ ok: false, error: '未找到可用的 AAC 音频编码工具' });
  });
}

let cachedMacSayVoices = null;
function detectMacSayVoice(preferVoiceId = '') {
  if (!SAY_BIN) return '';
  if (!cachedMacSayVoices) {
    cachedMacSayVoices = [];
    try {
      const out = execFileSync(SAY_BIN, ['-v', '?'], { encoding: 'utf8', timeout: 4000 });
      for (const line of out.split(/\r?\n/)) {
        const m = /^(.+?)\s+([a-z]{2}[_-][A-Z]{2})\s+#/.exec(line.trim());
        if (m) cachedMacSayVoices.push({ name: m[1].trim(), lang: m[2] });
      }
    } catch {}
  }
  const zhVoices = cachedMacSayVoices.filter((v) => /^zh[_-]/i.test(v.lang));
  if (!zhVoices.length) return '';
  const wantMale = /男|male|eric|narrator/i.test(preferVoiceId);
  if (wantMale) {
    const maleHit = zhVoices.find((v) => /Eddy|Reed|Rocko|Binbin|Yu-shu/i.test(v.name));
    if (maleHit) return maleHit.name;
  }
  const femaleHit = zhVoices.find((v) => /Tingting|Ting-Ting|Meijia|Mei-Jia|Sinji|Sin-ji/i.test(v.name));
  return (femaleHit || zhVoices[0]).name;
}

function synthWithMacSay(rawText, voiceId, outM4aPath) {
  if (!SAY_BIN) return Promise.resolve({ ok: false, error: '当前系统不支持 macOS 原生语音合成' });
  const text = String(rawText || '').replace(/\s+/g, ' ').trim();
  if (!text) return Promise.resolve({ ok: false, error: '朗读文本为空' });
  return new Promise((resolve) => {
    const sysVoice = detectMacSayVoice(voiceId);
    const vArgs = sysVoice ? ['-v', sysVoice] : [];
    const tmpM4a = `${outM4aPath}.${process.pid}.${Date.now()}.say.m4a`;
    const tmpAiff = `${outM4aPath}.${process.pid}.${Date.now()}.say.aiff`;
    const tryAiffFallback = () => {
      try { fs.unlinkSync(tmpM4a); } catch {}
      const s2 = spawn(SAY_BIN, [...vArgs, '-o', tmpAiff, text], { stdio: 'ignore' });
      s2.on('close', (c2) => {
        if (c2 !== 0 || !fs.existsSync(tmpAiff)) {
          try { fs.unlinkSync(tmpAiff); } catch {}
          return resolve({ ok: false, error: `macOS say 合成失败(${c2})` });
        }
        if (AFCONVERT_BIN) {
          const af = spawn(AFCONVERT_BIN, ['-f', 'm4af', '-d', 'aac', tmpAiff, tmpM4a], { stdio: 'ignore' });
          af.on('close', (c3) => {
            try { fs.unlinkSync(tmpAiff); } catch {}
            if (c3 === 0 && fs.existsSync(tmpM4a) && fs.statSync(tmpM4a).size > 256) {
              fs.renameSync(tmpM4a, outM4aPath);
              return resolve({ ok: true, path: outM4aPath, mime: 'audio/mp4' });
            }
            try { fs.unlinkSync(tmpM4a); } catch {}
            resolve({ ok: false, error: `afconvert 转码失败(${c3})` });
          });
          af.on('error', (e) => {
            try { fs.unlinkSync(tmpAiff); } catch {}
            resolve({ ok: false, error: e.message });
          });
          return;
        }
        const wavOut = outM4aPath.replace(/\.m4a$/i, '.wav');
        fs.renameSync(tmpAiff, wavOut);
        resolve({ ok: true, path: wavOut, mime: 'audio/aiff' });
      });
      s2.on('error', (e) => resolve({ ok: false, error: e.message }));
    };

    const s1 = spawn(SAY_BIN, [...vArgs, '-o', tmpM4a, '--data-format=aac', text], { stdio: 'ignore' });
    s1.on('close', (code) => {
      try {
        if (code === 0 && fs.existsSync(tmpM4a) && fs.statSync(tmpM4a).size > 256) {
          fs.renameSync(tmpM4a, outM4aPath);
          return resolve({ ok: true, path: outM4aPath, mime: 'audio/mp4' });
        }
      } catch {}
      tryAiffFallback();
    });
    s1.on('error', () => tryAiffFallback());
  });
}

function ensureTtsSegmentAudio(segText, voice, engine, priority = true) {
  const key = ttsCacheKey(segText, voice, engine);
  const m4aFp = path.join(TTS_CACHE_DIR, `${key}.m4a`);
  const wavFp = path.join(TTS_CACHE_DIR, `${key}.wav`);
  try {
    if (fs.existsSync(m4aFp) && fs.statSync(m4aFp).size > 256) {
      return Promise.resolve({ ok: true, key, path: m4aFp, mime: 'audio/mp4', cached: true });
    }
    if (fs.existsSync(wavFp) && fs.statSync(wavFp).size > 256) {
      return Promise.resolve({ ok: true, key, path: wavFp, mime: 'audio/wav', cached: true });
    }
  } catch {}

  if (ttsInflight.has(key)) {
    if (priority) promoteTtsKey(key);
    return ttsInflight.get(key);
  }

  const task = scheduleTtsTask(priority, key, engine, async () => {
    try {
      if (fs.existsSync(m4aFp) && fs.statSync(m4aFp).size > 256) {
        return { ok: true, key, path: m4aFp, mime: 'audio/mp4', cached: true };
      }
      const synthText = engine === 'gsv'
        ? `${segText.trim().replace(/[。.!！?？…]+$/, '')}，`
        : segText.trim();

      const vhAlive = await isServiceListening(VOICEHUB_PORT, 4000);
      if (!vhAlive && SAY_BIN) {
        const sayRes = await synthWithMacSay(synthText, voice, m4aFp);
        if (sayRes.ok) return { ok: true, key, path: sayRes.path, mime: sayRes.mime || 'audio/mp4', cached: false, engine: 'macos-say' };
        return { ok: false, key, error: sayRes.error || 'macOS 原生语音合成失败' };
      }

      const attempts = [
        { voice, engine },
        { voice, engine },
      ];
      if (!(engine === 'qwen' && voice === 'serena')) {
        attempts.push({ voice: 'serena', engine: 'qwen' });
      }
      let wavBuf = null;
      let lastErr = 'TTS 网关未返回音频';
      for (const att of attempts) {
        const r = await upstream(VOICEHUB_PORT, 'POST', '/api/tts', {
          headers: { 'content-type': 'application/json' },
          body: JSON.stringify({ text: synthText, voice: att.voice, engine: att.engine }),
          timeout: 90000,
        });
        if (r.status === 200 && r.body && r.body.length > 1000) {
          wavBuf = r.body;
          break;
        }
        const errJ = upJson(r);
        lastErr = errJ?.detail || errJ?.error || `TTS(${r.status})`;
      }
      if (!wavBuf) {
        if (SAY_BIN) {
          const sayRes = await synthWithMacSay(synthText, voice, m4aFp);
          if (sayRes.ok) return { ok: true, key, path: sayRes.path, mime: sayRes.mime || 'audio/mp4', cached: false, engine: 'macos-say' };
        }
        log('[tts] 合成失败', voice, engine, lastErr);
        return { ok: false, key, error: String(lastErr) };
      }

      const tc = await transcodeWavToM4a(wavBuf, m4aFp);
      if (tc.ok) return { ok: true, key, path: m4aFp, mime: 'audio/mp4', cached: false };

      fs.writeFileSync(wavFp, wavBuf, { mode: 0o600 });
      return { ok: true, key, path: wavFp, mime: 'audio/wav', cached: false };
    } catch (e) {
      return { ok: false, key, error: e.message || '合成异常' };
    }
  }).finally(() => {
    ttsInflight.delete(key);
  });

  ttsInflight.set(key, task);
  return task;
}

function splitForFullSynthesis(cleanText, chunkLimit = 165) {
  const pieces = String(cleanText || '')
    .split(/(?<=[。！？!?\n])/)
    .map((x) => x.replace(/\s+/g, ' ').trim())
    .filter((x) => x && !/^[。，,、；;：:!！？?.…-]+$/.test(x));
  if (!pieces.length) return ['这条消息是图片或代码内容，请查看屏幕。'];
  const out = [];
  let cur = '';
  for (const p of pieces) {
    if (p.length > chunkLimit) {
      if (cur) { out.push(cur); cur = ''; }
      out.push(...splitClauseWithLimit(p, chunkLimit));
      continue;
    }
    if (cur && (cur.length + p.length) > chunkLimit) {
      out.push(cur);
      cur = p;
    } else {
      cur = cur ? `${cur}${p}` : p;
    }
  }
  if (cur.trim()) out.push(cur.trim());
  return out.filter(Boolean);
}

function probeAudioDuration(fp) {
  return new Promise((resolve) => {
    if (FFPROBE_BIN) {
      execFile(FFPROBE_BIN, [
        '-v', 'quiet', '-show_entries', 'format=duration', '-of', 'csv=p=0', fp,
      ], { timeout: 8000 }, (err, stdout) => {
        if (!err) {
          const v = parseFloat(String(stdout || '').trim());
          if (Number.isFinite(v) && v > 0) return resolve(Math.round(v * 10) / 10);
        }
        if (!AFINFO_BIN) return resolve(0);
        execFile(AFINFO_BIN, [fp], { timeout: 5000 }, (e2, out2) => {
          const m = /estimated duration:\s*([\d.]+)\s*sec/i.exec(String(out2 || ''));
          const v2 = m ? parseFloat(m[1]) : 0;
          resolve(Number.isFinite(v2) && v2 > 0 ? Math.round(v2 * 10) / 10 : 0);
        });
      });
      return;
    }
    if (AFINFO_BIN) {
      execFile(AFINFO_BIN, [fp], { timeout: 5000 }, (err, stdout) => {
        if (err) return resolve(0);
        const m = /estimated duration:\s*([\d.]+)\s*sec/i.exec(String(stdout || ''));
        const v = m ? parseFloat(m[1]) : 0;
        resolve(Number.isFinite(v) && v > 0 ? Math.round(v * 10) / 10 : 0);
      });
      return;
    }
    resolve(0);
  });
}

function decodeAudioToPcm24k(inPath, outPcmPath) {
  if (!FFMPEG_BIN) return Promise.resolve(false);
  return new Promise((resolve) => {
    const ff = spawn(FFMPEG_BIN, [
      '-v', 'error', '-y', '-i', inPath,
      '-f', 's16le', '-acodec', 'pcm_s16le', '-ac', '1', '-ar', '24000', outPcmPath,
    ], { stdio: 'ignore' });
    ff.on('close', (code) => resolve(code === 0 && fs.existsSync(outPcmPath)));
    ff.on('error', () => resolve(false));
  });
}

function encodePcm24kToM4a(inPcmPath, outM4aPath) {
  if (!FFMPEG_BIN) return Promise.resolve(false);
  return new Promise((resolve) => {
    const tmpM4a = `${outM4aPath}.${process.pid}.${Date.now()}.part.m4a`;
    const ff = spawn(FFMPEG_BIN, [
      '-v', 'error', '-y',
      '-f', 's16le', '-ar', '24000', '-ac', '1', '-i', inPcmPath,
      '-c:a', 'aac', '-b:a', '64k', '-movflags', '+faststart', '-f', 'ipod', tmpM4a,
    ], { stdio: 'ignore' });
    ff.on('close', (code) => {
      try {
        if (code === 0 && fs.existsSync(tmpM4a) && fs.statSync(tmpM4a).size > 256) {
          fs.renameSync(tmpM4a, outM4aPath);
          return resolve(true);
        }
      } catch {}
      try { fs.unlinkSync(tmpM4a); } catch {}
      resolve(false);
    });
    ff.on('error', () => {
      try { fs.unlinkSync(tmpM4a); } catch {}
      resolve(false);
    });
  });
}

const ttsFullMetaMem = new Map();
function inspectFullTtsCache(rawText, voice = 'default-female', engine = 'system') {
  if (!rawText || !String(rawText).trim()) return null;
  const cleanText = cleanTextForTts(rawText, 4800);
  const fullKey = ttsFullCacheKey(cleanText, voice, engine);
  const m4aFp = path.join(TTS_CACHE_DIR, `${fullKey}.m4a`);
  try {
    if (!fs.existsSync(m4aFp) || fs.statSync(m4aFp).size <= 256) return null;
  } catch {
    return null;
  }
  let dur = ttsFullMetaMem.get(fullKey) || 0;
  if (!dur) {
    const metaFp = path.join(TTS_CACHE_DIR, `${fullKey}.json`);
    const meta = readJson(metaFp, null);
    if (meta?.duration > 0) {
      dur = meta.duration;
      ttsFullMetaMem.set(fullKey, dur);
    }
  }
  return {
    ready: true,
    key: fullKey,
    url: `/api/tts/audio/${fullKey}.m4a`,
    duration: dur,
    cleanText,
  };
}

function ensureFullMessageTts(rawText, voice = 'default-female', engine = 'system', priority = false) {
  const cleanText = cleanTextForTts(rawText, 4800);
  const fullKey = ttsFullCacheKey(cleanText, voice, engine);
  const m4aFp = path.join(TTS_CACHE_DIR, `${fullKey}.m4a`);
  const metaFp = path.join(TTS_CACHE_DIR, `${fullKey}.json`);

  const hit = inspectFullTtsCache(rawText, voice, engine);
  if (hit?.ready) {
    return Promise.resolve({ ok: true, key: fullKey, path: m4aFp, url: hit.url, duration: hit.duration, chars: cleanText.length, cached: true });
  }
  if (ttsInflight.has(fullKey)) {
    if (priority) {
      for (const ch of splitForFullSynthesis(cleanText, 165)) {
        promoteTtsKey(ttsCacheKey(ch, voice, engine));
      }
    }
    return ttsInflight.get(fullKey);
  }

  const task = (async () => {
    const vhAlive = await isServiceListening(VOICEHUB_PORT, 4000);
    if ((!vhAlive || !FFMPEG_BIN) && SAY_BIN) {
      const sayOut = await synthWithMacSay(cleanText, voice, m4aFp);
      if (!sayOut.ok || !sayOut.path || !fs.existsSync(sayOut.path)) {
        return { ok: false, key: fullKey, error: sayOut.error || 'macOS 原生整段语音合成失败' };
      }
      const duration = await probeAudioDuration(sayOut.path);
      ttsFullMetaMem.set(fullKey, duration);
      try {
        writeJson(metaFp, { duration, chars: cleanText.length, chunks: 1, engine: 'macos-say', createdAt: Date.now() });
      } catch {}
      return {
        ok: true,
        key: fullKey,
        path: sayOut.path,
        url: `/api/tts/audio/${fullKey}.m4a`,
        duration,
        chars: cleanText.length,
        chunks: 1,
        cached: false,
      };
    }

    const chunks = splitForFullSynthesis(cleanText, 165);
    const chunkPaths = [];
    for (let i = 0; i < chunks.length; i++) {
      const segRes = await ensureTtsSegmentAudio(chunks[i], voice, engine, priority);
      if (!segRes.ok || !segRes.path || !fs.existsSync(segRes.path)) {
        return { ok: false, key: fullKey, error: segRes.error || `第 ${i + 1} 段合成失败` };
      }
      chunkPaths.push(segRes.path);
    }

    if (chunkPaths.length === 1) {
      const tmpCopy = `${m4aFp}.${process.pid}.${Date.now()}.cp.m4a`;
      fs.copyFileSync(chunkPaths[0], tmpCopy);
      fs.renameSync(tmpCopy, m4aFp);
    } else {
      const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'aitown_tts_join_'));
      const joinedPcm = path.join(tmpDir, 'joined.pcm');
      const gapBuf = Buffer.alloc(Math.round(24000 * 0.18) * 2); // 180ms 自然换气停顿
      try {
        const fd = fs.openSync(joinedPcm, 'w');
        try {
          for (let i = 0; i < chunkPaths.length; i++) {
            const segPcm = path.join(tmpDir, `seg_${i}.pcm`);
            const ok = await decodeAudioToPcm24k(chunkPaths[i], segPcm);
            if (!ok) throw new Error(`第 ${i + 1} 段 PCM 解码失败`);
            const pcmBuf = fs.readFileSync(segPcm);
            fs.writeSync(fd, pcmBuf);
            if (i < chunkPaths.length - 1) fs.writeSync(fd, gapBuf);
            try { fs.unlinkSync(segPcm); } catch {}
          }
        } finally {
          fs.closeSync(fd);
        }
        const encOk = await encodePcm24kToM4a(joinedPcm, m4aFp);
        if (!encOk) throw new Error('整条音频 AAC 合成失败');
      } catch (e) {
        try { fs.rmSync(tmpDir, { recursive: true, force: true }); } catch {}
        return { ok: false, key: fullKey, error: e.message || '音频拼接失败' };
      }
      try { fs.rmSync(tmpDir, { recursive: true, force: true }); } catch {}
    }

    const duration = await probeAudioDuration(m4aFp);
    ttsFullMetaMem.set(fullKey, duration);
    try {
      writeJson(metaFp, { duration, chars: cleanText.length, chunks: chunks.length, createdAt: Date.now() });
    } catch {}
    log(`[tts] 已预合成整条语音 ${fullKey} (${cleanText.length}字, ${chunks.length}段 -> ${duration}s)`);
    return {
      ok: true,
      key: fullKey,
      path: m4aFp,
      url: `/api/tts/audio/${fullKey}.m4a`,
      duration,
      chars: cleanText.length,
      chunks: chunks.length,
      cached: false,
    };
  })().finally(() => {
    ttsInflight.delete(fullKey);
  });

  ttsInflight.set(fullKey, task);
  return task;
}

const ttsAutoQueuedKeys = new Set();
function autoPrewarmTextInBackground(rawText, voice = 'default-female', engine = 'system') {
  if (!rawText || typeof rawText !== 'string') return;
  const trimmed = rawText.trim();
  if (trimmed.length < 2) return;
  const hit = inspectFullTtsCache(trimmed, voice, engine);
  if (hit?.ready) return;
  isServiceListening(VOICEHUB_PORT, 8000).then((alive) => {
    if (!alive) return;
    const cleanText = cleanTextForTts(trimmed, 4800);
    const fullKey = ttsFullCacheKey(cleanText, voice, engine);
    if (ttsAutoQueuedKeys.has(fullKey) || ttsInflight.has(fullKey)) return;
    ttsAutoQueuedKeys.add(fullKey);
    if (ttsAutoQueuedKeys.size > 500) {
      const first = ttsAutoQueuedKeys.values().next().value;
      if (first) ttsAutoQueuedKeys.delete(first);
    }
    ensureFullMessageTts(trimmed, voice, engine, false).catch(() => {
      ttsAutoQueuedKeys.delete(fullKey);
    });
  }).catch(() => {});
}

function attachAndPrewarmConversationTts(parsed, autoSynthCount = 1) {
  if (!parsed || !Array.isArray(parsed.turns)) return parsed;
  const asstTurns = parsed.turns.filter((t) => t.role === 'assistant' && Array.isArray(t.messages) && t.messages.length > 0);
  // 为最近 8 轮回复附加现成整条音频元数据（纯 stat 检查 <0.2ms）
  for (const t of asstTurns.slice(-8)) {
    const lastMsg = t.messages[t.messages.length - 1];
    if (lastMsg && lastMsg.text) {
      const hit = inspectFullTtsCache(lastMsg.text, 'default-female', 'system');
      if (hit?.ready) {
        lastMsg.ttsReady = true;
        lastMsg.ttsUrl = hit.url;
        lastMsg.ttsDuration = hit.duration;
      } else {
        lastMsg.ttsReady = false;
      }
    }
  }
  // autoSynthCount > 0 时才把已结束轮次的最新回复排入后台整条预合成队列
  if (autoSynthCount > 0) {
    const completedAsstTurns = parsed.running ? asstTurns.slice(0, -1) : asstTurns;
    for (const t of completedAsstTurns.slice(-autoSynthCount)) {
      const lastMsg = t.messages[t.messages.length - 1];
      if (lastMsg?.text) {
        autoPrewarmTextInBackground(lastMsg.text, 'default-female', 'system');
      }
    }
  }
  return parsed;
}

function sendAudioStream(req, res, fp, mime = 'audio/mp4') {
  let st;
  try { st = fs.statSync(fp); } catch { return sendJson(res, 404, { error: '音频不存在' }); }
  const total = st.size;
  const baseHeaders = {
    'content-type': mime,
    'accept-ranges': 'bytes',
    'cache-control': 'private, max-age=604800',
    ...SEC,
  };
  const range = req.headers.range;
  if (range && /^bytes=\d*-\d*$/.test(range)) {
    const [sStr, eStr] = range.slice(6).split('-');
    let start = sStr ? parseInt(sStr, 10) : 0;
    let end = eStr ? parseInt(eStr, 10) : total - 1;
    if (!sStr && eStr) {
      start = Math.max(0, total - parseInt(eStr, 10));
      end = total - 1;
    }
    if (start >= total || end >= total || start > end) {
      res.writeHead(416, { ...baseHeaders, 'content-range': `bytes */${total}` });
      return res.end();
    }
    res.writeHead(206, {
      ...baseHeaders,
      'content-range': `bytes ${start}-${end}/${total}`,
      'content-length': end - start + 1,
    });
    if (req.method === 'HEAD') return res.end();
    return fs.createReadStream(fp, { start, end }).pipe(res);
  }
  res.writeHead(200, { ...baseHeaders, 'content-length': total });
  if (req.method === 'HEAD') return res.end();
  return fs.createReadStream(fp).pipe(res);
}

// 每天清理超过 14 天的旧 TTS 缓存
setInterval(() => {
  try {
    const cutoff = Date.now() - 14 * 86400e3;
    for (const f of fs.readdirSync(TTS_CACHE_DIR)) {
      const fp = path.join(TTS_CACHE_DIR, f);
      try { if (fs.statSync(fp).mtimeMs < cutoff) fs.unlinkSync(fp); } catch {}
    }
  } catch {}
}, 86400e3).unref();

// ---------- 短视频工作台（可选模块）：仅在显式启用 SV_API_PORT 或 enable_shortvideo 时启动后台扫描 ----------
const SV_API = Number(process.env.SV_API_PORT || 8836), SV_FILES = Number(process.env.SV_FILES_PORT || 8890);
const SV_EXPLICIT_ENABLED = Boolean(process.env.SV_API_PORT || CONF.enable_shortvideo);
const SV_OUT = String(process.env.AITOWN_SHORTVIDEO_OUT || CONF.shortvideo_out || path.join(PROJECTS_DIR, 'ai-shortvideo/factory/out'));
const svOkName = (n) => typeof n === 'string' && /\.mp4$/i.test(n) && !/[\/\\]|\.\./.test(n) && n.length < 300;
const svQueue = []; let svBusy = false;
const SVM_PUBLIC_BASE = String(process.env.AITOWN_MEDIA_CDN_URL || CONF.media_cdn_url || '').trim().replace(/\/+$/, '');
const SVM_SECRET = (() => { try { return fs.readFileSync(path.join(CONF_DIR, 'svm_secret.txt'), 'utf8').trim(); } catch { return ''; } })();
const SVM_FILE = path.join(CONF_DIR, 'svm.json');
const SVM_HOST = String(CONF.media_cdn_ssh_host || '').trim(), SVM_DIR = String(CONF.media_cdn_remote_dir || '/var/www/svm');
let svm = readJson(SVM_FILE, {});
const svmKey = (name) => sha(name).slice(0, 24);
const svmURL = (name) => `${SVM_PUBLIC_BASE}/svm/${SVM_SECRET}/${svmKey(name)}.mp4`;
const pushQueue = []; let pushBusy = false;
function svPush(name) {
  if (!SVM_PUBLIC_BASE || !SVM_HOST || !SVM_SECRET || svm[name] || pushQueue.includes(name)) return;
  pushQueue.push(name); svPushPump();
}
function svPushPump() {
  if (pushBusy || !pushQueue.length || !SVM_HOST || !SVM_PUBLIC_BASE) return;
  const entry = pushQueue.shift(), orig = entry.startsWith('o:'), bgm = entry.startsWith('b:'), base = orig ? entry.slice(2) : entry;
  const src = bgm ? bgmPreviewPath(entry.slice(2)) : orig ? path.join(SV_OUT, base) : path.join(SV_OUT, '_m', base);
  const name = entry;
  if (!fs.existsSync(src) || svm[name]) return svPushPump();
  pushBusy = true;
  const dst = bgm ? `${SVM_DIR}/${SVM_SECRET}/${svmKey(entry)}.mp3` : `${SVM_DIR}/${SVM_SECRET}/${svmKey(base)}${orig ? '_o' : ''}.mp4`;
  const scp = spawn('/usr/bin/scp', ['-q', '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=15', src, `${SVM_HOST}:${dst}.part`], { stdio: 'ignore' });
  scp.on('close', (code) => {
    if (code !== 0) { pushBusy = false; log('[sv] 推送远端媒体失败', name, code); setTimeout(svPushPump, 30e3); return; }
    const mv = spawn('/usr/bin/ssh', ['-o', 'BatchMode=yes', '-o', 'ConnectTimeout=15', SVM_HOST, `mv '${dst}.part' '${dst}'`], { stdio: 'ignore' });
    mv.on('close', (c2) => {
      pushBusy = false;
      if (c2 === 0) { svm[name] = { k: svmKey(base), t: Date.now() }; try { writeJson(SVM_FILE, svm); } catch {} }
      else log('[sv] 远端媒体改名失败', name, c2);
      svPushPump();
    });
    mv.on('error', () => { pushBusy = false; svPushPump(); });
  });
  scp.on('error', () => { pushBusy = false; svPushPump(); });
}
const BGM_DIR = String(process.env.AITOWN_BGM_DIR || CONF.bgm_dir || path.join(PROJECTS_DIR, 'ai-shortvideo/factory/bgm'));
const BGM_POOL = path.join(BGM_DIR, 'pool.json');
function bgmPool() { const o = {}; try { for (const [k, v] of Object.entries(JSON.parse(fs.readFileSync(BGM_POOL, 'utf8')))) o[k] = Math.max(0, ((v.start || [])[0] || [0, 0])[1] - 0.4); } catch {} return o; }
function bgmPreviewPath(f) { return path.join(CONF_DIR, 'bgm-preview', sha(f).slice(0, 16) + '.mp3'); }
async function bgmPreview(f, at) {
  const out = bgmPreviewPath(f); fs.mkdirSync(path.dirname(out), { recursive: true });
  if (!fs.existsSync(out) && FFMPEG_BIN) {
    await new Promise((ok) => { const ff = spawn(FFMPEG_BIN, ['-v', 'error', '-y', '-ss', String(at), '-t', '20', '-i', path.join(BGM_DIR, f),
      '-af', 'afade=t=in:st=0:d=0.3,afade=t=out:st=18:d=2', '-ac', '2', '-b:a', '160k', out + '.part.mp3'], { stdio: 'ignore' }); ff.on('close', () => { try { fs.renameSync(out + '.part.mp3', out); } catch {} ok(); }); ff.on('error', ok); });
  }
  return fs.existsSync(out) ? out : null;
}
if (SV_EXPLICIT_ENABLED) {
  setTimeout(async () => { for (const [f, at] of Object.entries(bgmPool())) { if (await bgmPreview(f, at)) svPush('b:' + f); } }, 20e3).unref();
}
function svPushOrig(name) {
  const e = 'o:' + name;
  if (!SVM_PUBLIC_BASE || !SVM_HOST || !SVM_SECRET || svm[e]) return;
  const i = pushQueue.indexOf(e); if (i >= 0) pushQueue.splice(i, 1);
  pushQueue.unshift(e); svPushPump();
}
const SVPUB_FILE = path.join(CONF_DIR, 'svpub.json');
let svpub = readJson(SVPUB_FILE, {});
const isPublic = (req) => !!(req.headers['cf-connecting-ip'] || req.headers['cf-ray'] || req.headers['x-forwarded-for']);

/** 手机版（720p、约 1.8Mbps、硬件编码）在不在；不在就排队转 */
function svMobile(name) {
  if (fs.existsSync(path.join(SV_OUT, '_m', name))) { svPush(name); return true; }
  if (!svQueue.includes(name)) { svQueue.push(name); svPump(); }
  return false;
}
function svPump() {
  if (svBusy || !svQueue.length || !FFMPEG_BIN) return;
  const name = svQueue.shift(), src = path.join(SV_OUT, name), dst = path.join(SV_OUT, '_m', name), tmp = dst + '.part.mp4';
  if (!fs.existsSync(src) || fs.existsSync(dst)) return svPump();
  fs.mkdirSync(path.dirname(dst), { recursive: true });
  svBusy = true;
  const ff = spawn('/usr/bin/nice', ['-n', '10', FFMPEG_BIN, '-v', 'error', '-y', '-i', src, '-vf', 'scale=720:-2', '-c:v', 'h264_videotoolbox', '-b:v', '1800k', '-maxrate', '2600k', '-bufsize', '3600k',
    '-c:a', 'aac', '-b:a', '128k', '-movflags', '+faststart', '-f', 'mp4', tmp], { stdio: 'ignore' });
  ff.on('close', (code) => { svBusy = false; try { if (code === 0) { fs.renameSync(tmp, dst); svPush(name); } else fs.unlinkSync(tmp); } catch {} if (code !== 0) log('[sv] 手机版没转成', name, code); svPump(); });
  ff.on('error', () => { svBusy = false; svPump(); });
}
// 每 5 分钟检查审片列表（显式启用时）：缺移动端代理视频就转码，并按需同步至云端缓存节点与轻量海报目录
let svStaticReady = false;
let svStaticSyncing = false;
function svSyncStatic() {
  if (!SVM_SECRET || svStaticSyncing) return;
  svStaticSyncing = true;
  const dirs = ['posters', 'style_covers', '_clone'].map((d) => path.join(SV_OUT, d)).filter((p) => fs.existsSync(p));
  if (!dirs.length) { svStaticSyncing = false; return; }
  const rs = spawn('/usr/bin/rsync', ['-az', ...dirs, `${SVM_HOST}:${SVM_DIR}/${SVM_SECRET}/f/`], { stdio: 'ignore' });
  rs.on('close', (code) => { svStaticSyncing = false; if (code === 0) svStaticReady = true; });
  rs.on('error', () => { svStaticSyncing = false; });
}
function svScan() {
  svSyncStatic();
  const r = http.get({ host: '127.0.0.1', port: SV_API, path: '/api/review/feed', timeout: 20000 }, (res) => {
    let buf = ''; res.setEncoding('utf8'); res.on('data', (c) => { buf += c; });
    res.on('end', () => {
      try {
        const outs = [];
        for (const it of JSON.parse(buf).items || []) for (const v of (it.versions || []).slice().reverse()) if (svOkName(v.out)) outs.push([v.done_at || 0, v.out]);
        outs.sort((a, b) => b[0] - a[0]);
        for (const [, o] of outs) svMobile(o);
      } catch (e) { log('[sv] 读审片列表失败', e.message); }
    });
  });
  r.on('error', (e) => log('[sv] 读审片列表失败', e.message));
  r.on('timeout', () => r.destroy());
}
if (SV_EXPLICIT_ENABLED) {
  setTimeout(svScan, 15e3).unref();
  setInterval(svScan, 5 * 60e3).unref();
}
/** 上传录音：原样直通给写稿后台（没带长度的先收齐再发，写稿后台按长度收） */
async function svUpload(req, res, p) {
  let body = null;
  if (!req.headers['content-length']) body = await readBody(req, 300 * 1024 * 1024);
  const h = { 'content-type': req.headers['content-type'] || 'application/octet-stream', 'content-length': body ? body.length : req.headers['content-length'] };
  const up = http.request({ host: '127.0.0.1', port: SV_API, method: 'POST', path: p, headers: h, timeout: 600000 }, (ur) => {
    res.writeHead(ur.statusCode, { 'content-type': ur.headers['content-type'] || 'application/json', 'cache-control': 'no-store', ...SEC });
    ur.pipe(res);
  });
  up.on('timeout', () => up.destroy(new Error('超时')));
  up.on('error', (e) => { if (!res.headersSent) sendJson(res, 502, { error: `写稿后台连不上：${e.message}` }); else res.destroy(); });
  if (body) up.end(body); else req.pipe(up);
}

// ---------- 会话汇总（可选外部 :8884 服务）：网关自己登录拿 cs_auth ----------
let csCookie = '';
let csLoginP = null;
function csLogin() {
  if (csLoginP) return csLoginP;
  csLoginP = (async () => {
    const pw = String(CONF.sessions_password || process.env.AITOWN_SESSIONS_PASSWORD || '').trim();
    if (!pw) return false;
    const r = await upstream(CS, 'POST', '/login', { headers: { 'content-type': 'application/json' }, body: JSON.stringify({ password: pw }) });
    const sc = [].concat(r.headers['set-cookie'] || []).map((s) => s.split(';')[0]).find((s) => s.startsWith('cs_auth='));
    if (r.status === 200 && sc) { csCookie = sc; log('[cs] 已登录会话汇总'); return true; }
    return false;
  })().finally(() => { setTimeout(() => { csLoginP = null; }, 0); });
  return csLoginP;
}
async function csGet(p, timeout = 20000) {
  if (!csCookie) await csLogin();
  let r = await upstream(CS, 'GET', p, { headers: { cookie: csCookie, 'accept-encoding': 'identity' }, timeout });
  if (r.status === 401 || r.status === 403) { csCookie = ''; await csLogin(); r = await upstream(CS, 'GET', p, { headers: { cookie: csCookie, 'accept-encoding': 'identity' }, timeout }); }
  return r;
}
function csStream(req, res, qs, retried = false) {
  const go = () => {
    const up = http.request({ host: '127.0.0.1', port: CS, method: 'GET', path: '/api/stream' + qs, headers: { cookie: csCookie, accept: 'text/event-stream' } }, (ur) => {
      if ((ur.statusCode === 401 || ur.statusCode === 403) && !retried) { ur.resume(); csCookie = ''; return csLogin().then(() => csStream(req, res, qs, true)); }
      res.writeHead(ur.statusCode, { 'content-type': ur.headers['content-type'] || 'text/event-stream; charset=utf-8', 'cache-control': 'no-store, no-transform', connection: 'keep-alive', 'x-accel-buffering': 'no', ...SEC });
      res.flushHeaders?.();
      ur.on('data', (c) => res.write(c));
      ur.on('end', () => res.end());
      ur.on('error', () => res.end());
    });
    up.on('error', (e) => { if (!res.headersSent) sendJson(res, 502, { error: `会话汇总连不上：${e.message}` }); else res.end(); });
    res.on('close', () => up.destroy()); // 客户端断开就断上游（Node 新版 req 的 close 在读完请求体时就触发，不能用）
    up.end();
  };
  if (!csCookie) csLogin().then(go); else go();
}

// ---------- 派活中枢（8805） ----------
const hubCall = (method, p, obj) => upstream(HUB, method, p, method === 'POST' ? { headers: { 'content-type': 'application/json' }, body: JSON.stringify(obj || {}) } : {});

// ---------- 新开 / 续 会话（默认本机 'local' 节点，兼容读取旧配置中的 'studio' 键并支持扩展远端节点） ----------
const LOCAL_MACHINE_CONF = CONF.machines?.local || CONF.machines?.studio || {};
const MACHINES = {
  local: {
    hub: LOCAL_MACHINE_CONF.hub || 'local',
    name: LOCAL_MACHINE_CONF.name || os.hostname().split('.')[0] || '本机',
    local: true,
    backend: LOCAL_MACHINE_CONF.backend || 'agy',
    bin: resolveAgyBin(LOCAL_MACHINE_CONF.bin || ''),
    roots: Array.isArray(LOCAL_MACHINE_CONF.roots) && LOCAL_MACHINE_CONF.roots.length ? LOCAL_MACHINE_CONF.roots : [PROJECTS_DIR, HOME],
  },
};
if (CONF.machines && typeof CONF.machines === 'object') {
  for (const [k, v] of Object.entries(CONF.machines)) {
    if (!v || v.disabled) continue;
    if (k === 'local' || (k === 'studio' && v.local !== false && !CONF.machines.local)) continue;
    MACHINES[k] = {
      hub: v.hub || k,
      name: v.name || k,
      local: Boolean(v.local),
      ssh: v.ssh || k,
      uid: v.uid || 501,
      user: v.user || os.userInfo().username,
      backend: v.backend || 'agy',
      bin: v.local ? resolveAgyBin(v.bin || '') : (v.bin || 'agy'),
      roots: Array.isArray(v.roots) && v.roots.length ? v.roots : [PROJECTS_DIR],
      env: v.env || {},
    };
  }
}
const HUB2GATE = Object.fromEntries(Object.entries(MACHINES).map(([k, m]) => [m.hub, k]));
const machineOf = (x) => ((x === 'local' || x === 'studio') ? (MACHINES[x] ? x : 'local') : (MACHINES[x] ? x : HUB2GATE[x] || null));
const available = { local: fs.existsSync(MACHINES.local.bin) };
const q = (s) => "'" + String(s).replace(/'/g, "'\\''") + "'";
const sshArgs = (host) => ['-o', 'BatchMode=yes', '-o', 'ConnectTimeout=8', '-o', 'ServerAliveInterval=30', '-o', 'ServerAliveCountMax=4', host];
const run = (cmd, args, timeout = 20000) => new Promise((resolve) => execFile(cmd, args, { timeout, maxBuffer: 4 << 20 }, (err, stdout, stderr) => resolve({ code: err ? (err.code ?? 1) : 0, stdout: String(stdout), stderr: String(stderr) })));
async function probeMachines() {
  for (const [id, m] of Object.entries(MACHINES)) {
    if (m.local) { available[id] = fs.existsSync(m.bin); continue; }
    const r = await run('/usr/bin/ssh', [...sshArgs(m.ssh), `test -x ${q(m.bin)} && sudo -n true && echo ok`], 20000);
    available[id] = r.stdout.includes('ok');
  }
}
probeMachines(); setInterval(probeMachines, 10 * 60e3).unref();

const SKIP_DIR = /(^|\/)\.[^/]|^\/Users\/[^/]+\/Library(\/|$)/;
const underRoot = (p, roots) => roots.some((r) => p === r || p.startsWith(r + '/'));
/** 校验 cwd：绝对路径、在允许的根下、真实存在；返回真实路径或抛 400 */
async function checkCwd(machine, cwd) {
  const m = MACHINES[machine];
  if (typeof cwd !== 'string' || !cwd.startsWith('/') || cwd.length > 500 || /[\0\n\r]/.test(cwd)) throw Object.assign(new Error('目录不对'), { code: 400 });
  const norm = path.posix.normalize(cwd).replace(/\/+$/, '') || '/';
  if (!underRoot(norm, m.roots) || SKIP_DIR.test(norm)) throw Object.assign(new Error('这个目录不在允许范围内'), { code: 400 });
  let real = '';
  if (m.local) { try { real = fs.realpathSync(norm); if (!fs.statSync(real).isDirectory()) real = ''; } catch { real = ''; } }
  else { const r = await run('/usr/bin/ssh', [...sshArgs(m.ssh), `cd -- ${q(norm)} 2>/dev/null && pwd -P`], 20000); real = r.code === 0 ? r.stdout.trim() : ''; }
  if (!real) throw Object.assign(new Error('目录不存在'), { code: 400 });
  if (!underRoot(real, m.roots) || SKIP_DIR.test(real)) throw Object.assign(new Error('这个目录不在允许范围内'), { code: 400 });
  return real;
}

function claudeArgs(mode, resumeSid, model = MODEL) {
  const base = ['Read', 'Glob', 'Grep', 'WebSearch', 'WebFetch'];
  const tools = mode === 'edit' ? [...base, 'Write', 'Edit'] : base;
  const allow = mode === 'edit' ? [...base, 'Write(./**)', 'Edit(./**)'] : base;
  const deny = ['Read(**/.env*)', 'Read(**/*.pem)', 'Read(**/*credentials*)', 'Read(**/*secret*)', 'Read(~/.ssh/**)', 'Read(~/.config/**)', 'Read(~/.cloudflared/**)', 'Read(~/.aws/**)'];
  const settings = JSON.stringify({ disableAllHooks: true, permissions: { allow, deny } });
  const a = ['-p', '--output-format', 'stream-json', '--verbose', '--permission-mode', 'dontAsk', '--model', model,
    `--tools=${tools.join(',')}`, '--max-turns', '60', '--strict-mcp-config', '--settings', settings];
  if (mode === 'plan') a.push('--append-system-prompt', '这一轮只出方案：把要改哪些地方、怎么改、有什么风险讲清楚，不要改任何文件，等老板说可以了再动手。');
  if (resumeSid) a.push('--resume', resumeSid);
  return a;
}
function findDesktopHub() {
  const daemonDir = path.join(HOME, '.gemini/antigravity/daemon');
  let names = [];
  try { names = fs.readdirSync(daemonDir).filter((n) => /^hub_\d+\.json$/.test(n)); } catch { return null; }
  const items = [];
  for (const n of names) {
    const fp = path.join(daemonDir, n);
    try { items.push({ fp, mtime: fs.statSync(fp).mtimeMs }); } catch {}
  }
  items.sort((a, b) => b.mtime - a.mtime);
  for (const it of items) {
    const h = readJson(it.fp, null);
    if (!h?.pid || !h?.httpPort || !h?.csrfToken) continue;
    try { process.kill(Number(h.pid), 0); return { httpPort: Number(h.httpPort), csrfToken: String(h.csrfToken) }; } catch {}
  }
  return null;
}
async function desktopConvRpc(method, bodyObj = {}, timeout = 8000) {
  const hub = findDesktopHub();
  if (!hub) return null;
  const r = await upstream(hub.httpPort, 'POST', `/product.v1.ConversationService/${method}`, {
    headers: {
      'content-type': 'application/json',
      'connect-protocol-version': '1',
      'x-antigravity-csrf-token': hub.csrfToken,
    },
    body: JSON.stringify(bodyObj),
    timeout,
  });
  return r.status === 200 ? upJson(r) : null;
}
async function desktopLsRpc(method, bodyObj = {}, timeout = 15000) {
  const hub = findDesktopHub();
  if (!hub) return { ok: false, status: 503, data: null, error: '本机 Antigravity 未运行' };
  const r = await upstream(hub.httpPort, 'POST', `/exa.language_server_pb.LanguageServerService/${method}`, {
    headers: {
      'content-type': 'application/json',
      'connect-protocol-version': '1',
      'x-codeium-csrf-token': hub.csrfToken,
      'x-antigravity-csrf-token': hub.csrfToken,
    },
    body: JSON.stringify(bodyObj),
    timeout,
  });
  const data = upJson(r);
  return { ok: r.status === 200, status: r.status, data, error: data?.message || (r.status === 200 ? '' : `RPC ${r.status}`) };
}

async function convertAudioTo16kPcm(audioPath, pcmPath) {
  if (FFMPEG_BIN) {
    const ff = await run(FFMPEG_BIN, [
      '-y', '-i', audioPath,
      '-ar', '16000', '-ac', '1', '-f', 's16le',
      pcmPath,
    ], 15000);
    if (ff.code === 0 && fs.existsSync(pcmPath)) return true;
  }
  if (AFCONVERT_BIN) {
    const tmpWav = `${pcmPath}.wav`;
    try {
      const af = await run(AFCONVERT_BIN, ['-f', 'WAVE', '-d', 'LEI16@16000', '-c', '1', audioPath, tmpWav], 15000);
      if (af.code === 0 && fs.existsSync(tmpWav)) {
        const wav = fs.readFileSync(tmpWav);
        let dataOff = 44;
        let dataLen = Math.max(0, wav.length - 44);
        if (wav.length >= 12 && wav.toString('ascii', 0, 4) === 'RIFF') {
          let pos = 12;
          while (pos + 8 <= wav.length) {
            const cid = wav.toString('ascii', pos, pos + 4);
            const clen = wav.readUInt32LE(pos + 4);
            if (cid === 'data') {
              dataOff = pos + 8;
              dataLen = Math.min(clen, wav.length - dataOff);
              break;
            }
            pos += 8 + clen + (clen % 2);
          }
        }
        fs.writeFileSync(pcmPath, wav.subarray(dataOff, dataOff + dataLen), { mode: 0o600 });
        return fs.existsSync(pcmPath);
      }
    } finally {
      try { fs.unlinkSync(tmpWav); } catch {}
    }
  }
  return false;
}

// 100% Google Antigravity 官方原生流式语音转写（StreamAudioTranscription + SendAudioChunk + EndAudioSession）
async function transcribeViaOfficialAgy(audioPath, { cascadeId = '', preCursorText = '', postCursorText = '' } = {}) {
  const hub = findDesktopHub();
  if (!hub) throw new Error('本机 Antigravity 未运行');
  const pcmPath = `${audioPath}.16k.pcm`;
  try {
    const okPcm = await convertAudioTo16kPcm(audioPath, pcmPath);
    if (!okPcm || !fs.existsSync(pcmPath)) {
      throw new Error('音频重采样失败');
    }
    const pcm = fs.readFileSync(pcmPath);
    if (!pcm.length) return '';

    const startJson = Buffer.from(JSON.stringify({
      mimeType: 'audio/pcm;rate=16000',
      cascadeId: String(cascadeId || ''),
      continuous: false,
      languageCodes: ['zh-CN', 'en-US'],
      languageCodesExplicit: false,
      preCursorText: String(preCursorText || ''),
      postCursorText: String(postCursorText || ''),
    }), 'utf8');
    const envelope = Buffer.alloc(5 + startJson.length);
    envelope[0] = 0;
    envelope.writeUInt32BE(startJson.length, 1);
    startJson.copy(envelope, 5);

    const finalParts = [];
    let latestInterim = '';
    let streamErr = null;

    await new Promise((resolve) => {
      let settled = false;
      const done = () => {
        if (!settled) {
          settled = true;
          clearTimeout(timer);
          resolve();
        }
      };
      const timer = setTimeout(() => {
        try { req.destroy(); } catch {}
        done();
      }, 25000);

      const req = http.request({
        host: '127.0.0.1',
        port: hub.httpPort,
        method: 'POST',
        path: '/exa.language_server_pb.LanguageServerService/StreamAudioTranscription',
        headers: {
          'content-type': 'application/connect+json',
          'connect-protocol-version': '1',
          'x-codeium-csrf-token': hub.csrfToken,
          'x-antigravity-csrf-token': hub.csrfToken,
          'content-length': envelope.length,
        },
      }, (res) => {
        if (res.statusCode !== 200) {
          streamErr = new Error(`官方语音流返回 ${res.statusCode}`);
          res.resume();
          done();
          return;
        }
        let buf = Buffer.alloc(0);
        let pumping = false;
        const pumpChunks = async (sessionId) => {
          if (pumping) return;
          pumping = true;
          const CHUNK_BYTES = 6400; // 200ms @ 16kHz s16le
          let seq = 0;
          for (let off = 0; off < pcm.length; off += CHUNK_BYTES) {
            if (settled) return;
            const slice = pcm.subarray(off, Math.min(off + CHUNK_BYTES, pcm.length));
            await desktopLsRpc('SendAudioChunk', {
              sessionId,
              data: slice.toString('base64'),
              sequenceNumber: seq++,
            }, 6000);
          }
          if (!settled) {
            await desktopLsRpc('EndAudioSession', {
              sessionId,
              lastSequenceNumber: Math.max(0, seq - 1),
            }, 6000);
          }
        };

        res.on('data', (chunk) => {
          buf = Buffer.concat([buf, chunk]);
          while (buf.length >= 5) {
            const flags = buf[0];
            const len = buf.readUInt32BE(1);
            if (buf.length < 5 + len) break;
            const frameBytes = buf.subarray(5, 5 + len);
            buf = buf.subarray(5 + len);
            let msg = null;
            try { msg = JSON.parse(frameBytes.toString('utf8')); } catch {}
            if (flags & 2) {
              if (msg?.error?.message) streamErr = new Error(msg.error.message);
              done();
              return;
            }
            if (!msg) continue;
            if (msg.ready?.sessionId) {
              pumpChunks(msg.ready.sessionId).catch((e) => { streamErr = e; done(); });
            } else if (msg.transcription) {
              const t = String(msg.transcription.text || '');
              if (msg.transcription.isFinal) {
                if (t.trim()) finalParts.push(t.trim());
                latestInterim = '';
              } else {
                latestInterim = t;
              }
            } else if (msg.complete) {
              try { req.destroy(); } catch {}
              done();
              return;
            }
          }
        });
        res.on('end', done);
        res.on('error', (e) => { streamErr = e; done(); });
      });
      req.on('error', (e) => { streamErr = e; done(); });
      req.end(envelope);
    });

    const combined = (finalParts.join('') || latestInterim).trim();
    if (!combined && streamErr) throw streamErr;
    return combined;
  } finally {
    try { fs.unlinkSync(pcmPath); } catch {}
  }
}

let cachedNativeModels = { t: 0, list: [] };
let cachedLiveQuota = { t: 0, val: null };
let cachedBaseCascadeConfig = null;

async function getLiveAntigravityQuota() {
  if (cachedLiveQuota.val && Date.now() - cachedLiveQuota.t < 8e3) return cachedLiveQuota.val;
  const [qsRes, usRes] = await Promise.all([
    desktopLsRpc('RetrieveUserQuotaSummary', {}, 5000).catch(() => null),
    desktopLsRpc('GetUserStatus', {}, 4000).catch(() => null),
  ]);
  const us = usRes?.data?.userStatus || {};
  const tierName = String(us?.userTier?.name || '').trim() || 'Google AI Ultra';

  let g5Rem = null, g5Reset = null;
  let gwRem = null, gwReset = null;
  let c5Rem = null, c5Reset = null;
  let cwRem = null, cwReset = null;

  const groups = qsRes?.data?.response?.groups || [];
  for (const g of groups) {
    const gName = String(g?.displayName || '').toLowerCase();
    const isGeminiGroup = gName.includes('gemini');
    const is3pGroup = gName.includes('claude') || gName.includes('gpt') || gName.includes('third');
    for (const b of g?.buckets || []) {
      if (typeof b?.remainingFraction !== 'number') continue;
      const rem = Math.max(0, Math.min(1, Number(b.remainingFraction)));
      const rst = b.resetTime || null;
      const bid = String(b.bucketId || '').toLowerCase();
      const win = String(b.window || '').toLowerCase();
      if (isGeminiGroup || bid.startsWith('gemini')) {
        if (win === '5h' || bid.includes('5h')) { g5Rem = rem; g5Reset = rst; }
        else if (win === 'weekly' || bid.includes('week')) { gwRem = rem; gwReset = rst; }
      } else if (is3pGroup || bid.startsWith('3p')) {
        if (win === '5h' || bid.includes('5h')) { c5Rem = rem; c5Reset = rst; }
        else if (win === 'weekly' || bid.includes('week')) { cwRem = rem; cwReset = rst; }
      }
    }
  }

  // 若 RetrieveUserQuotaSummary 的 5h 未取到，用 GetUserStatus 兜底 5h 桶
  const rawModels = us?.cascadeModelConfigData?.clientModelConfigs || [];
  for (const m of rawModels) {
    const label = String(m?.label || '').trim();
    const low = label.toLowerCase();
    const qi = m?.quotaInfo;
    if (!qi || typeof qi.remainingFraction !== 'number') continue;
    const rem = Math.max(0, Math.min(1, Number(qi.remainingFraction)));
    const rst = qi.resetTime || null;
    if ((low.startsWith('gemini') || low.startsWith('orchestrator')) && low.includes('carbon')) {
      g5Rem = rem;
      g5Reset = rst || g5Reset;
    } else if ((low.startsWith('claude') || low.startsWith('gpt')) && c5Rem === null) {
      c5Rem = rem;
      c5Reset = rst || c5Reset;
    }
  }

  if (g5Rem === null && gwRem === null) return cachedLiveQuota.val;
  const effG5 = g5Rem ?? gwRem ?? 1;
  const effGW = gwRem ?? g5Rem ?? 1;
  const effC = Math.min(c5Rem ?? 1, cwRem ?? 1);
  const effCReset = c5Reset || cwReset || null;

  const val = {
    tierName,
    gemini5hUsedPct: Math.round((1 - effG5) * 1000) / 10,
    gemini5hRemainingPct: Math.round(effG5 * 1000) / 10,
    gemini5hReset: g5Reset,
    geminiWeeklyUsedPct: Math.round((1 - effGW) * 1000) / 10,
    geminiWeeklyRemainingPct: Math.round(effGW * 1000) / 10,
    geminiWeeklyReset: gwReset,
    claudeUsedPct: Math.round((1 - effC) * 1000) / 10,
    claudeRemainingPct: Math.round(effC * 1000) / 10,
    claudeReset: effCReset,
    // 兼容旧字段名
    geminiUsedPct: Math.round((1 - effG5) * 1000) / 10,
    geminiRemainingPct: Math.round(effG5 * 1000) / 10,
    geminiReset: g5Reset,
    source: 'Google Antigravity 官方实时双桶配额',
    fetchedAt: new Date().toISOString(),
  };
  cachedLiveQuota = { t: Date.now(), val };
  return val;
}

async function getNativeModelOptions() {
  if (cachedNativeModels.list.length && Date.now() - cachedNativeModels.t < 60e3) return cachedNativeModels.list;
  const res = await desktopLsRpc('GetUserStatus', {}, 5000);
  const raw = res.data?.userStatus?.cascadeModelConfigData?.clientModelConfigs || [];
  const hidePat = String(process.env.AITOWN_HIDE_MODELS_REGEX || CONF.hide_models_regex || '').trim();
  let hideRe = null;
  if (hidePat) {
    try { hideRe = new RegExp(hidePat, 'i'); } catch {}
  }
  const list = raw
    .map((m) => ({
      id: m?.modelOrAlias?.model || m?.modelOrAlias?.alias || '',
      label: String(m?.label || '').trim(),
    }))
    .filter((m) => m.id && m.label && (!hideRe || !hideRe.test(m.label)));
  if (list.length) cachedNativeModels = { t: Date.now(), list };
  return cachedNativeModels.list.length ? cachedNativeModels.list : [
    { id: 'MODEL_PLACEHOLDER_M437', label: 'Gemini 4 Carbon (Medium)' },
    { id: 'MODEL_PLACEHOLDER_M427', label: 'Gemini 4 Carbon (High)' },
    { id: 'MODEL_PLACEHOLDER_M532', label: 'Gemini 4 Neon (High)' },
    { id: 'MODEL_PLACEHOLDER_M533', label: 'Gemini 4 Neon (Medium)' },
    { id: 'MODEL_PLACEHOLDER_M526', label: 'Gemini 4 Hydrogen (Medium)' },
  ];
}

async function fetchFullCascadeTrajectory(sid) {
  const first = await desktopLsRpc('GetCascadeTrajectory', { cascadeId: sid }, 12000);
  if (!first.ok || !first.data?.trajectory) return null;
  const traj = first.data.trajectory;
  const total = Number(first.data.numTotalSteps || (traj.steps || []).length);
  let steps = Array.isArray(traj.steps) ? traj.steps.slice() : [];
  let guard = 0;
  while (steps.length < total && guard < 60) {
    guard += 1;
    const more = await desktopLsRpc('GetCascadeTrajectorySteps', { cascadeId: sid, stepOffset: steps.length }, 8000);
    const chunk = more.data?.steps || [];
    if (!chunk.length) break;
    steps.push(...chunk);
  }
  traj.steps = steps;
  return traj;
}

async function ensureBaseCascadeConfig() {
  if (cachedBaseCascadeConfig) return JSON.parse(JSON.stringify(cachedBaseCascadeConfig));
  const listRes = await desktopConvRpc('ListConversations', { pageSize: 6 }, 5000);
  for (const c of listRes?.conversations || []) {
    const tr = await desktopLsRpc('GetCascadeTrajectory', { cascadeId: c.id }, 6000);
    const steps = tr.data?.trajectory?.steps || [];
    for (let i = steps.length - 1; i >= 0; i--) {
      if (steps[i]?.userInput?.userConfig) {
        cachedBaseCascadeConfig = steps[i].userInput.userConfig;
        return JSON.parse(JSON.stringify(cachedBaseCascadeConfig));
      }
    }
  }
  return {
    plannerConfig: { planModel: 'MODEL_PLACEHOLDER_M437', supportsLatexRendering: true },
    executorConfig: { useCoreDirect: true },
  };
}

function cleanUriToPath(u) {
  let s = String(u || '').trim();
  if (s.startsWith('file://')) {
    try { s = decodeURIComponent(s.slice(7)); } catch { s = s.slice(7); }
  }
  return s;
}

// 统一规范中英文科技词汇大小写与清洗裸引用标签（避免 IOS APP、小写 token、@[conversation:...] 等乱飞）
function normalizeTechCasing(raw, { isTitle = false } = {}) {
  let s = String(raw || '');
  if (!s) return '';
  // 清洗 @[conversation:"xxx"] 与 @[/path/to/dir]
  s = s.replace(/@\[conversation:"([^"]+)"\]\s*/g, '「$1」');
  s = s.replace(/@\[(\/[^\]]+)\]\s*/g, (_, p) => `「${path.basename(p)}」`);
  // 仅针对非 URL 的散文词规范大小写
  s = s.replace(/(https?:\/\/\S+)|(\b(?:ios|macos|ipados|iphone|ipad|app|api|gpu|cpu|nas|ssh|srt|tokens?)\b|mac\s*mini|mac\s*studio|(?<=[\u4e00-\u9fa5])app(?=[\u4e00-\u9fa5\s]|$))/gi, (m, urlPart) => {
    if (urlPart) return urlPart;
    const low = m.toLowerCase().replace(/\s+/g, ' ');
    if (low === 'ios') return 'iOS';
    if (low === 'macos') return 'macOS';
    if (low === 'ipados') return 'iPadOS';
    if (low === 'iphone') return 'iPhone';
    if (low === 'ipad') return 'iPad';
    if (low === 'app') return 'App';
    if (low === 'api') return 'API';
    if (low === 'gpu') return 'GPU';
    if (low === 'cpu') return 'CPU';
    if (low === 'nas') return 'NAS';
    if (low === 'ssh') return 'SSH';
    if (low === 'srt') return 'SRT';
    if (low === 'token' || low === 'tokens') return 'Token';
    if (low === 'mac mini') return 'Mac mini';
    if (low === 'mac studio') return 'Mac Studio';
    return m;
  });
  // 中英文贴死处（如「投流App开发」）补自然微空格或保持清爽：统一修掉全大写粘连如「投流APP」->「投流 App」
  s = s.replace(/([\u4e00-\u9fa5])(iOS|macOS|App|API|GPU|CPU|NAS|Token)/g, '$1 $2');
  s = s.replace(/(iOS|macOS|App|API|GPU|CPU|NAS|Token)([\u4e00-\u9fa5])/g, '$1 $2');
  if (isTitle) {
    s = s.replace(/^[，。、：；！？,.:;!?\s]+|[，。、：；！？,.:;!?\s]+$/g, '');
  }
  return s.trim();
}

function convertMarkdownTablesToBullets(md) {
  const lines = md.split('\n');
  const out = [];
  let i = 0;
  while (i < lines.length) {
    const cur = lines[i].trim();
    const nxt = (lines[i + 1] || '').trim();
    if (cur.startsWith('|') && cur.endsWith('|') && /^\|[\s:-]+\|/.test(nxt)) {
      const headers = cur.slice(1, -1).split('|').map((c) => c.trim());
      i += 2;
      while (i < lines.length && lines[i].trim().startsWith('|')) {
        const cells = lines[i].trim().slice(1, -1).split('|').map((c) => c.trim());
        const pairs = cells
          .map((val, idx) => (val ? (headers[idx] && idx > 0 ? `${headers[idx]} ${val}` : val) : ''))
          .filter(Boolean);
        if (pairs.length > 1) {
          out.push(`- **${pairs[0]}**：${pairs.slice(1).join(' · ')}`);
        } else if (pairs.length === 1) {
          out.push(`- ${pairs[0]}`);
        }
        i += 1;
      }
      continue;
    }
    out.push(lines[i]);
    i += 1;
  }
  return out.join('\n');
}

const ALLOWED_MEDIA_ROOTS = [
  PROJECTS_DIR + '/',
  path.join(HOME, '.gemini') + '/',
  CONF_DIR + '/',
  path.join(HOME, 'Desktop') + '/',
  path.join(HOME, 'Downloads') + '/',
  path.join(HOME, 'Movies') + '/',
  '/tmp/',
  '/private/tmp/',
  ...(Array.isArray(CONF.extra_media_roots) ? CONF.extra_media_roots.map((r) => String(r).replace(/\/+$/, '') + '/') : []),
];

function resolveAllowedMediaFile(rawInput, extRe) {
  let rawP = String(rawInput || '').trim();
  if (rawP.startsWith('file://')) {
    try { rawP = decodeURIComponent(rawP.slice(7)); } catch { rawP = rawP.slice(7); }
  }
  rawP = rawP.replace(/#L\d+(?:-L?\d+)?$/i, '');
  if (!rawP || rawP.includes('\0') || (extRe && !extRe.test(rawP))) {
    return { error: '媒体路径不合法', status: 400 };
  }
  let real = '';
  try { real = fs.realpathSync(rawP); } catch { return { error: '找不到媒体文件', status: 404 }; }
  if (!ALLOWED_MEDIA_ROOTS.some((r) => real.startsWith(r))) {
    return { error: '目录不在允许范围内', status: 403 };
  }
  let st;
  try {
    st = fs.statSync(real);
    if (!st.isFile()) throw new Error('not file');
  } catch {
    return { error: '媒体文件不存在', status: 404 };
  }
  return { real, st };
}

const VIDEO_EXT_RE = /\.(?:mp4|mov|m4v|webm)$/i;
const IMG_EXT_RE = /\.(?:png|jpe?g|webp|gif)$/i;
const videoMetaMem = new Map();
const videoProbeInflight = new Map();

function isIosNativePlayableMeta(meta) {
  if (!meta || !meta.codec) return true;
  const c = String(meta.codec).toLowerCase();
  const pf = String(meta.pixFmt || '').toLowerCase();
  if (c === 'h264') return !pf || pf === 'yuv420p' || pf === 'yuvj420p';
  if (c === 'hevc') return !pf || pf === 'yuv420p' || pf === 'yuvj420p' || pf === 'yuv420p10le' || pf === 'p010le';
  return false;
}

function parseMp4MovMetaSync(fp, stSize) {
  let duration = 0, width = 0, height = 0;
  let fd = null;
  try {
    fd = fs.openSync(fp, 'r');
    const scanSlice = (offset, len) => {
      if (len <= 16) return;
      const buf = Buffer.alloc(len);
      const n = fs.readSync(fd, buf, 0, len, offset);
      if (n <= 16) return;
      const walk = (start, end, depth) => {
        if (depth > 5) return;
        let pos = start;
        while (pos + 8 <= end) {
          let sz = buf.readUInt32BE(pos);
          const typ = buf.toString('ascii', pos + 4, pos + 8);
          let hdr = 8;
          if (sz === 1 && pos + 16 <= end) {
            sz = Number(buf.readBigUInt64BE(pos + 8));
            hdr = 16;
          } else if (sz === 0) {
            sz = end - pos;
          }
          if (sz < hdr || pos + sz > end + 1024 * 1024) break;
          const boxEnd = Math.min(end, pos + sz);
          if (typ === 'moov' || typ === 'trak' || typ === 'mdia') {
            walk(pos + hdr, boxEnd, depth + 1);
          } else if (typ === 'mvhd' && pos + hdr + 20 <= boxEnd) {
            const ver = buf[pos + hdr];
            if (ver === 1 && pos + hdr + 32 <= boxEnd) {
              const ts = buf.readUInt32BE(pos + hdr + 20);
              const dur = Number(buf.readBigUInt64BE(pos + hdr + 24));
              if (ts > 0 && dur > 0) duration = Math.round((dur / ts) * 10) / 10;
            } else if (ver === 0 && pos + hdr + 20 <= boxEnd) {
              const ts = buf.readUInt32BE(pos + hdr + 12);
              const dur = buf.readUInt32BE(pos + hdr + 16);
              if (ts > 0 && dur > 0) duration = Math.round((dur / ts) * 10) / 10;
            }
          } else if (typ === 'tkhd' && pos + hdr + 84 <= boxEnd) {
            const ver = buf[pos + hdr];
            const wOff = pos + hdr + (ver === 1 ? 88 : 76);
            if (wOff + 8 <= boxEnd) {
              const w = Math.round(buf.readUInt32BE(wOff) / 65536);
              const h = Math.round(buf.readUInt32BE(wOff + 4) / 65536);
              if (w > width && h > height) { width = w; height = h; }
            }
          }
          pos += sz;
        }
      };
      walk(0, n, 0);
    };
    const headLen = Math.min(stSize, 384 * 1024);
    scanSlice(0, headLen);
    if ((!duration || !width) && stSize > headLen) {
      const tailLen = Math.min(stSize, 512 * 1024);
      scanSlice(Math.max(0, stSize - tailLen), tailLen);
    }
  } catch {} finally {
    if (fd !== null) { try { fs.closeSync(fd); } catch {} }
  }
  return { duration, width, height, codec: 'h264', pixFmt: 'yuv420p' };
}

function probeVideoMetaAsync(real, st) {
  const cacheKey = sha(`vmeta2|${real}|${Math.round(st.mtimeMs)}|${st.size}`).slice(0, 24);
  if (videoMetaMem.has(cacheKey)) return Promise.resolve(videoMetaMem.get(cacheKey));
  const jsonFp = path.join(VIDEO_CACHE_DIR, `meta2_${cacheKey}.json`);
  const disk = readJson(jsonFp, null);
  if (disk && typeof disk.duration === 'number') {
    videoMetaMem.set(cacheKey, disk);
    return Promise.resolve(disk);
  }
  if (videoProbeInflight.has(cacheKey)) return videoProbeInflight.get(cacheKey);
  const p = new Promise((resolve) => {
    const finishWithFallback = (baseMeta) => {
      let meta = baseMeta;
      if (!meta.duration || !meta.width) {
        const parsed = parseMp4MovMetaSync(real, st.size);
        meta = {
          duration: meta.duration || parsed.duration,
          width: meta.width || parsed.width,
          height: meta.height || parsed.height,
          codec: meta.codec || parsed.codec,
          pixFmt: meta.pixFmt || parsed.pixFmt,
        };
      }
      videoMetaMem.set(cacheKey, meta);
      try { writeJson(jsonFp, meta); } catch {}
      resolve(meta);
    };
    if (!FFPROBE_BIN) {
      return finishWithFallback({ duration: 0, width: 0, height: 0, codec: '', pixFmt: '' });
    }
    execFile(FFPROBE_BIN, [
      '-v', 'quiet', '-print_format', 'json', '-show_format', '-show_streams', real,
    ], { timeout: 8000 }, (err, stdout) => {
      let meta = { duration: 0, width: 0, height: 0, codec: '', pixFmt: '' };
      if (!err && stdout) {
        try {
          const j = JSON.parse(stdout);
          const dur = parseFloat(j?.format?.duration || '0');
          const vs = (j?.streams || []).find((s) => s.codec_type === 'video') || {};
          let w = Number(vs.width || 0);
          let h = Number(vs.height || 0);
          const rot = Math.abs(Number(vs?.tags?.rotate || (vs?.side_data_list || []).find((x) => x.rotation)?.rotation || 0));
          if (rot === 90 || rot === 270) { const tmp = w; w = h; h = tmp; }
          meta = {
            duration: Number.isFinite(dur) && dur > 0 ? Math.round(dur * 10) / 10 : 0,
            width: w,
            height: h,
            codec: String(vs.codec_name || ''),
            pixFmt: String(vs.pix_fmt || ''),
          };
        } catch {}
      }
      finishWithFallback(meta);
    });
  }).finally(() => {
    videoProbeInflight.delete(cacheKey);
  });
  videoProbeInflight.set(cacheKey, p);
  return p;
}

function buildVideoItem(rawP, altText = '') {
  const p = cleanUriToPath(rawP);
  let duration = 0, width = 0, height = 0;
  const resolved = resolveAllowedMediaFile(p, VIDEO_EXT_RE);
  if (resolved.real && resolved.st) {
    const cacheKey = sha(`vmeta2|${resolved.real}|${Math.round(resolved.st.mtimeMs)}|${resolved.st.size}`).slice(0, 24);
    const mem = videoMetaMem.get(cacheKey) || readJson(path.join(VIDEO_CACHE_DIR, `meta2_${cacheKey}.json`), null);
    if (mem) {
      videoMetaMem.set(cacheKey, mem);
      duration = mem.duration || 0;
      width = mem.width || 0;
      height = mem.height || 0;
    } else {
      probeVideoMetaAsync(resolved.real, resolved.st).catch(() => {});
    }
  }
  return {
    alt: (altText || path.basename(p)).trim(),
    path: p,
    url: `/api/local-video?p=${encodeURIComponent(p)}`,
    thumbUrl: `/api/local-video-thumb?p=${encodeURIComponent(p)}`,
    duration,
    width,
    height,
  };
}

const videoThumbInflight = new Map();
function ensureVideoThumbJpg(real, st) {
  const key = sha(`vthumb|${real}|${Math.round(st.mtimeMs)}|${st.size}`).slice(0, 24);
  const outJpg = path.join(VIDEO_CACHE_DIR, `thumb_${key}.jpg`);
  if (fs.existsSync(outJpg) && fs.statSync(outJpg).size > 200) return Promise.resolve(outJpg);
  if (videoThumbInflight.has(key)) return videoThumbInflight.get(key);
  const job = new Promise((resolve) => {
    const tmp = `${outJpg}.${process.pid}.${Date.now()}.jpg`;
    const tryQlFallback = () => {
      if (!QLMANAGE_BIN || !SIPS_BIN) return resolve(null);
      const qDir = fs.mkdtempSync(path.join(os.tmpdir(), 'aitown_ql_'));
      execFile(QLMANAGE_BIN, ['-t', '-s', '640', '-o', qDir, real], { timeout: 8000 }, () => {
        try {
          const png = fs.readdirSync(qDir).find((f) => f.endsWith('.png'));
          if (!png) { fs.rmSync(qDir, { recursive: true, force: true }); return resolve(null); }
          execFile(SIPS_BIN, ['-s', 'format', 'jpeg', path.join(qDir, png), '--out', tmp], { timeout: 6000 }, () => {
            fs.rmSync(qDir, { recursive: true, force: true });
            try {
              if (fs.existsSync(tmp) && fs.statSync(tmp).size > 200) {
                fs.renameSync(tmp, outJpg);
                return resolve(outJpg);
              }
            } catch {}
            try { fs.unlinkSync(tmp); } catch {}
            resolve(null);
          });
        } catch {
          try { fs.rmSync(qDir, { recursive: true, force: true }); } catch {}
          resolve(null);
        }
      });
    };
    if (!FFMPEG_BIN) return tryQlFallback();
    const extractAt = (seekSec, done) => {
      const args = ['-v', 'error', '-y'];
      if (seekSec > 0) args.push('-ss', String(seekSec));
      args.push('-i', real, '-frames:v', '1', '-vf', 'scale=640:-2', '-q:v', '4', tmp);
      const ff = spawn(FFMPEG_BIN, args, { stdio: 'ignore' });
      ff.on('close', (code) => {
        try {
          if (code === 0 && fs.existsSync(tmp) && fs.statSync(tmp).size > 200) {
            fs.renameSync(tmp, outJpg);
            return done(outJpg);
          }
        } catch {}
        try { fs.unlinkSync(tmp); } catch {}
        done(null);
      });
      ff.on('error', () => { try { fs.unlinkSync(tmp); } catch {} done(null); });
    };
    extractAt(0.25, (res1) => {
      if (res1) return resolve(res1);
      extractAt(0, (res2) => {
        if (res2) return resolve(res2);
        tryQlFallback();
      });
    });
  }).finally(() => {
    videoThumbInflight.delete(key);
  });
  videoThumbInflight.set(key, job);
  return job;
}

const videoTranscodeInflight = new Map();
function ensureCompatibleMobileMp4(real, st) {
  if (!FFMPEG_BIN) return Promise.resolve(null);
  const key = sha(`vmob|${real}|${Math.round(st.mtimeMs)}|${st.size}`).slice(0, 24);
  const outMp4 = path.join(VIDEO_CACHE_DIR, `mob_${key}.mp4`);
  if (fs.existsSync(outMp4) && fs.statSync(outMp4).size > 512) return Promise.resolve(outMp4);
  if (videoTranscodeInflight.has(key)) return videoTranscodeInflight.get(key);
  const job = new Promise((resolve) => {
    const tmp = `${outMp4}.${process.pid}.${Date.now()}.part.mp4`;
    const ff = spawn('/usr/bin/nice', [
      '-n', '8', FFMPEG_BIN,
      '-v', 'error', '-y', '-i', real,
      '-vf', "scale='min(1280,iw)':-2",
      '-c:v', 'h264_videotoolbox', '-b:v', '2600k', '-maxrate', '3600k', '-bufsize', '5000k', '-pix_fmt', 'yuv420p',
      '-c:a', 'aac', '-b:a', '128k',
      '-movflags', '+faststart', '-f', 'mp4', tmp,
    ], { stdio: 'ignore' });
    ff.on('close', (code) => {
      try {
        if (code === 0 && fs.existsSync(tmp) && fs.statSync(tmp).size > 512) {
          fs.renameSync(tmp, outMp4);
          return resolve(outMp4);
        }
      } catch {}
      try { fs.unlinkSync(tmp); } catch {}
      resolve(null);
    });
    ff.on('error', () => { try { fs.unlinkSync(tmp); } catch {} resolve(null); });
  }).finally(() => {
    videoTranscodeInflight.delete(key);
  });
  videoTranscodeInflight.set(key, job);
  return job;
}

function parseMarkdownForNative(rawMd) {
  let text = String(rawMd || '');
  const images = [];
  const videos = [];
  const pushUniqueVideo = (rawP, alt = '') => {
    const cleanP = cleanUriToPath(rawP);
    if (!cleanP || videos.some((v) => v.path === cleanP)) return;
    const chk = resolveAllowedMediaFile(cleanP, VIDEO_EXT_RE);
    if (!chk.real) return;
    videos.push(buildVideoItem(cleanP, alt));
  };

  // 1. 提取内嵌视频 ![caption](/path/to/video.mp4)
  text = text.replace(/!\[([^\]]*)\]\(((?:file:\/\/)?\/[^)\s]+\.(?:mp4|mov|m4v|webm))\)/gi, (_, alt, rawP) => {
    pushUniqueVideo(rawP, alt);
    return '';
  });

  // 2. 提取内嵌图片 ![caption](/path/to/img.png)
  text = text.replace(/!\[([^\]]*)\]\(((?:file:\/\/)?\/[^)\s]+\.(?:png|jpe?g|webp|gif))\)/gi, (_, alt, rawP) => {
    const p = cleanUriToPath(rawP);
    if (!images.some((x) => x.path === p)) {
      images.push({ alt: alt || path.basename(p), path: p, url: `/api/local-img?p=${encodeURIComponent(p)}` });
    }
    return '';
  });

  // 3. 处理 [file](file:///Volumes/...) 链接：视频转 aitown-video:// 并自动转发为气泡下方视频卡片；图片转 aitown-img://；代码转 aitown-file://
  text = text.replace(/\[([^\]]+)\]\(file:\/\/([^)\s]+)\)/g, (_, label, rawRest) => {
    const [rawPathPart, frag = ''] = rawRest.split('#');
    const cleanP = cleanUriToPath('file://' + rawPathPart);
    if (VIDEO_EXT_RE.test(cleanP)) {
      pushUniqueVideo(cleanP, label);
      return `[${label}](aitown-video://open?p=${encodeURIComponent(cleanP)})`;
    }
    if (IMG_EXT_RE.test(cleanP)) {
      return `[${label}](aitown-img://open?p=${encodeURIComponent(cleanP)})`;
    }
    const lineMatch = /^L(\d+)(?:-L?(\d+))?$/i.exec(frag.trim());
    let qs = `p=${encodeURIComponent(cleanP)}`;
    if (lineMatch) {
      qs += `&s=${lineMatch[1]}`;
      if (lineMatch[2]) qs += `&e=${lineMatch[2]}`;
    }
    return `[${label}](aitown-file://open?${qs})`;
  });

  // 4. 捕获正文中直接写出的本机真实存在的视频路径，自动转发为可点击播放卡片
  const bareVidRe = /(?:\/Volumes\/[^/\s]+|\/Users\/[^/\s]+|\/private\/tmp|\/tmp)\/[^\s`'"<>()（）\[\]，。；！？]+\.(?:mp4|mov|m4v|webm)/gi;
  let vm;
  while ((vm = bareVidRe.exec(text)) !== null) {
    if (videos.length < 12) pushUniqueVideo(vm[0], path.basename(vm[0]));
  }

  // 把 [会话标题](conversation://uuid) 转为可点击直接跳转对应对话的原生深链
  text = text.replace(/\[([^\]]+)\]\(conversation:\/\/([0-9a-f-]{36})\)/gi, '[$1](aitown://agy/c/$2)');
  text = text.replace(/（conversation:\/\/[0-9a-f-]+）|\(conversation:\/\/[0-9a-f-]+\)/gi, '');
  text = text.replace(/(?<!\/)conversation:\/\/[0-9a-f-]+/gi, '');
  // 去掉 LaTeX 防误触的 \$ 反斜杠转义，还原干净的 $100
  text = text.replace(/\\\$/g, '$');
  // 把飞书与移动端易炸裂的 Markdown 管道表格转为清爽列表
  if (text.includes('|---') || text.includes('| ---') || text.includes('|:--')) {
    text = convertMarkdownTablesToBullets(text);
  }
  text = text.replace(/\n{3,}/g, '\n\n').trim();
  return { text, images, videos };
}

function extractAskQuestionData(s) {
  const rawQuestions =
    s?.requestedInteraction?.askQuestion?.questions ||
    s?.askQuestion?.questions ||
    null;
  let list = Array.isArray(rawQuestions) ? rawQuestions : null;
  if (!list && s?.metadata?.toolCall?.name === 'ask_question' && s?.metadata?.toolCall?.argumentsJson) {
    try {
      const parsedArgs = JSON.parse(s.metadata.toolCall.argumentsJson);
      if (Array.isArray(parsedArgs?.questions)) list = parsedArgs.questions;
    } catch {}
  }
  if (!Array.isArray(list) || !list.length) return null;
  return list.map((q) => {
    const opts = Array.isArray(q?.options) ? q.options.map((o, oi) => {
      if (typeof o === 'string') return { id: String(oi + 1), text: o };
      return { id: String(o?.id || (oi + 1)), text: String(o?.text || '') };
    }).filter((o) => o.text) : [];
    return {
      question: String(q?.question || '').trim(),
      isMultiSelect: !!(q?.isMultiSelect ?? q?.is_multi_select),
      options: opts,
    };
  }).filter((q) => q.question || q.options.length);
}

function parseNativeTrajectory(sid, conv, traj) {
  const steps = traj?.steps || [];
  const turns = [];
  let curGroup = null;
  let activeModel = 'MODEL_PLACEHOLDER_M437';
  let latestConfig = null;

  // 仅检查最后一轮真实用户输入之后的尾步是否处于等待用户交互态，绝不能用 steps.some 扫描历史旧步骤导致永久误锁！
  let lastRealUserIdx = -1;
  for (let i = steps.length - 1; i >= 0; i--) {
    const ui = steps[i]?.userInput;
    if (!ui) continue;
    const rawTxt = (ui.items || []).map((it) => (typeof it?.text === 'string' ? it.text : '')).join('');
    if (rawTxt.includes('<SYSTEM_MESSAGE>') && !rawTxt.includes('<USER_REQUEST>')) continue;
    lastRealUserIdx = i;
    break;
  }
  let waitingInput = false;
  let hasActiveStepInTurn = false;
  for (let i = Math.max(0, lastRealUserIdx + 1); i < steps.length; i++) {
    const st = steps[i];
    const stStatus = st?.status || '';
    if (stStatus === 'CORTEX_STEP_STATUS_WAITING') {
      waitingInput = true;
    } else if (stStatus === 'CORTEX_STEP_STATUS_RUNNING' || stStatus === 'CORTEX_STEP_STATUS_DONE') {
      // 一旦后续已有新步骤继续推进或完成，说明此前的 WAITING 已被消费或取消
      waitingInput = false;
    }
    const isDaemonCmd = !!(st?.runCommand?.isDaemon || st?.generic?.args?.IsDaemon === true);
    if (!isDaemonCmd && (stStatus === 'CORTEX_STEP_STATUS_RUNNING' || stStatus === 'CORTEX_STEP_STATUS_PENDING')) {
      hasActiveStepInTurn = true;
    }
  }

  const ensureGroup = (ts) => {
    if (!curGroup) {
      curGroup = {
        id: `asst_${turns.length}`,
        role: 'assistant',
        createdAt: ts || null,
        exploredFiles: [],
        exploredSet: new Set(),
        commands: [],
        editedFiles: [],
        editedMap: new Map(),
        stepsChecklist: [],
        liveFocus: '',
        messages: [],
      };
    }
    return curGroup;
  };

  const flushGroup = () => {
    if (!curGroup) return;
    delete curGroup.exploredSet;
    curGroup.editedFiles = [...curGroup.editedMap.values()];
    delete curGroup.editedMap;
    if (
      curGroup.messages.length ||
      curGroup.exploredFiles.length ||
      curGroup.commands.length ||
      curGroup.editedFiles.length ||
      curGroup.stepsChecklist.length ||
      curGroup.liveFocus
    ) {
      turns.push(curGroup);
    }
    curGroup = null;
  };

  steps.forEach((s, idx) => {
    const ts = s?.metadata?.createdAt || null;
    if (s.userInput) {
      if (s.userInput.userConfig) {
        latestConfig = s.userInput.userConfig;
        cachedBaseCascadeConfig = s.userInput.userConfig;
        if (s.userInput.userConfig?.plannerConfig?.planModel) {
          activeModel = s.userInput.userConfig.plannerConfig.planModel;
        }
      }
      const quotes = [];
      const pairedAnnotations = [];
      const textParts = [];
      const rawItems = s.userInput.items || [];
      for (let k = 0; k < rawItems.length; k++) {
        const it = rawItems[k];
        if (it?.item?.textBlock?.content) {
          const qContent = String(it.item.textBlock.content).trim();
          const nextTxt = typeof rawItems[k + 1]?.text === 'string' ? rawItems[k + 1].text : '';
          const annMatch = /^【批注\s*\d+】([\s\S]*)$/.exec(nextTxt.trim());
          if (annMatch) {
            pairedAnnotations.push({ quote: qContent, note: annMatch[1].trim() });
            k += 1;
            continue;
          }
          quotes.push(qContent);
          pairedAnnotations.push({ quote: qContent, note: '' });
        } else if (typeof it?.text === 'string') {
          textParts.push(it.text);
        }
      }
      const usePairedAnnotations = pairedAnnotations.some((a) => a.note);
      let rawUserText = textParts.join('').trim();
      // 过滤系统后台唤醒帧（<SYSTEM_MESSAGE>），只保留真实用户发言
      if (rawUserText.includes('<SYSTEM_MESSAGE>') && !rawUserText.includes('<USER_REQUEST>')) {
        return;
      }
      const reqMatch = /<USER_REQUEST>\s*([\s\S]*?)\s*<\/USER_REQUEST>/.exec(rawUserText);
      if (reqMatch) rawUserText = reqMatch[1].trim();
      rawUserText = rawUserText.replace(/<ADDITIONAL_METADATA>[\s\S]*?<\/ADDITIONAL_METADATA>/g, '').trim();
      // 清除旧版系统附加前缀提示词
      rawUserText = rawUserText.replace(/\n*\[系统说明：[\s\S]*$/, '').trim();
      // 提取 @[conversation:"xxx"] 为关联会话引用胶囊，避免裸语法直接飞进气泡
      rawUserText = rawUserText.replace(/@\[conversation:"([^"]+)"\]\s*/g, (_, refTitle) => {
        quotes.push(`关联对话：${normalizeTechCasing(refTitle, { isTitle: true })}`);
        return '';
      }).trim();
      rawUserText = rawUserText.replace(/@\[(\/[^\]]+)\]\s*/g, (_, p) => {
        if (!/\.(?:png|jpe?g|webp|gif)$/i.test(p)) {
          quotes.push(`引用路径：${path.basename(p)}`);
          return '';
        }
        return `@[${p}]`;
      }).trim();

      const imgs = [];
      const vids = [];
      for (const m of s.userInput.media || []) {
        if (m?.uri) {
          const p = cleanUriToPath(m.uri);
          if (VIDEO_EXT_RE.test(p)) {
            vids.push(buildVideoItem(p, m.description || path.basename(p)));
          } else {
            imgs.push({ alt: m.description || path.basename(p), path: p, url: `/api/local-img?p=${encodeURIComponent(p)}` });
          }
        } else if (m?.inlineData) {
          const ext = /png/i.test(m.mimeType) ? 'png' : 'jpg';
          const key = `inline_${sid.slice(0, 8)}_${idx}_${imgs.length}.${ext}`;
          const fp = path.join(IMG_CACHE_DIR, key);
          if (!fs.existsSync(fp)) {
            try { fs.writeFileSync(fp, Buffer.from(m.inlineData, 'base64')); } catch {}
          }
          if (fs.existsSync(fp)) {
            imgs.push({ alt: m.description || key, path: fp, url: `/api/local-img?p=${encodeURIComponent(fp)}` });
          }
        }
      }
      // 兼容文本中 @[path.jpg] 与 @[path.mp4] 语法
      rawUserText = rawUserText.replace(/@\[(\/[^\]]+\.(?:png|jpe?g|webp|gif))\]/gi, (_, p) => {
        if (!imgs.some((x) => x.path === p)) {
          imgs.push({ alt: path.basename(p), path: p, url: `/api/local-img?p=${encodeURIComponent(p)}` });
        }
        return '';
      }).trim();
      rawUserText = rawUserText.replace(/@\[(\/[^\]]+\.(?:mp4|mov|m4v|webm))\]/gi, (_, p) => {
        if (!vids.some((x) => x.path === p)) {
          vids.push(buildVideoItem(p, path.basename(p)));
        }
        return '';
      }).trim();

      if (!rawUserText && !quotes.length && !pairedAnnotations.length && !imgs.length && !vids.length) return;
      flushGroup();
      turns.push({
        id: `user_${idx}`,
        role: 'user',
        createdAt: ts,
        text: rawUserText,
        quotes: usePairedAnnotations ? [] : quotes,
        annotations: usePairedAnnotations ? pairedAnnotations : [],
        images: imgs,
        videos: vids,
      });
      return;
    }

    if (s.viewFile) {
      const p = cleanUriToPath(s.viewFile.absolutePathUri || '');
      if (p && !p.includes('/.system_generated/')) {
        const g = ensureGroup(ts);
        if (!g.exploredSet.has(p)) {
          g.exploredSet.add(p);
          g.exploredFiles.push({ name: path.basename(p), path: p });
        }
      }
      return;
    }

    if (s.runCommand) {
      const g = ensureGroup(ts);
      const cmd = String(s.runCommand.commandLine || s.runCommand.proposedCommandLine || '').trim();
      if (cmd && g.commands.length < 10) {
        g.commands.push({
          id: `cmd_${idx}`,
          cmd: cmd.slice(0, 160),
          running: s.status === 'CORTEX_STEP_STATUS_RUNNING',
          exitCode: typeof s.runCommand.exitCode === 'number' ? s.runCommand.exitCode : null,
        });
      }
      return;
    }

    if (s.codeAction) {
      const rawUri = s.codeAction?.actionSpec?.command?.file?.absoluteUri || s.codeAction?.actionSpec?.createFile?.file?.absoluteUri || '';
      const p = cleanUriToPath(rawUri);
      if (p) {
        const g = ensureGroup(ts);
        const lines = s.codeAction?.actionResult?.edit?.diff?.unifiedDiff?.lines || [];
        let added = 0, removed = 0;
        const previewLines = [];
        for (const ln of lines) {
          if (ln.type === 'UNIFIED_DIFF_LINE_TYPE_INSERT') {
            added += 1;
            if (previewLines.length < 32) previewLines.push('+ ' + String(ln.text ?? '').slice(0, 140));
          } else if (ln.type === 'UNIFIED_DIFF_LINE_TYPE_DELETE') {
            removed += 1;
            if (previewLines.length < 32) previewLines.push('- ' + String(ln.text ?? '').slice(0, 140));
          } else if (previewLines.length > 0 && previewLines.length < 32) {
            previewLines.push('  ' + String(ln.text ?? '').slice(0, 140));
          }
        }
        const prev = g.editedMap.get(p);
        g.editedMap.set(p, {
          name: path.basename(p),
          path: p,
          added: (prev?.added || 0) + added,
          removed: (prev?.removed || 0) + removed,
          diff: (previewLines.length ? previewLines.join('\n') : (prev?.diff || '')).slice(0, 1800),
        });
      }
      return;
    }

    const askQuestions = extractAskQuestionData(s);
    if (askQuestions) {
      const qBlocks = [];
      askQuestions.forEach((q, qi) => {
        const prefix = askQuestions.length > 1 ? `${qi + 1}. ` : '';
        if (q.question) qBlocks.push(`**待你选择：${prefix}${q.question}**`);
        q.options.forEach((opt, oi) => {
          const isRec = /^\(Recommended\)\s*/i.test(opt.text);
          const cleanOpt = opt.text.replace(/^\(Recommended\)\s*/i, '').trim();
          qBlocks.push(`- **${opt.id || (oi + 1)}.** ${cleanOpt}${isRec ? '（推荐）' : ''}`);
        });
      });
      if (s.status === 'CORTEX_STEP_STATUS_WAITING') {
        qBlocks.push('\n*直接回复选项序号（如 1、2、3）或输入你的修改想法即可继续执行。*');
      }
      const { text: qText } = parseMarkdownForNative(qBlocks.join('\n'));
      if (qText) {
        const g = ensureGroup(ts);
        if (g.messages.length > 0) {
          g.messages[g.messages.length - 1].text = `${g.messages[g.messages.length - 1].text}\n\n${qText}`.trim();
        } else {
          g.messages.push({
            id: `askq_${idx}`,
            text: qText,
            thinking: '',
            images: [],
            createdAt: ts,
          });
        }
      }
      const responses = s?.askQuestion?.responses || s?.interaction?.askQuestion?.responses || [];
      if (s.status === 'CORTEX_STEP_STATUS_DONE' && Array.isArray(responses) && responses.length) {
        const ansParts = [];
        for (const r of responses) {
          if (r?.skipped) continue;
          if (typeof r?.writeInResponse === 'string' && r.writeInResponse.trim()) {
            ansParts.push(r.writeInResponse.trim());
          } else if (Array.isArray(r?.selectedOptionIds) && r.selectedOptionIds.length) {
            const opts = Array.isArray(r?.options) ? r.options : (askQuestions[0]?.options || []);
            const picked = r.selectedOptionIds.map((id) => {
              const hit = opts.find((o) => String(o.id) === String(id));
              return hit ? `${id}. ${String(hit.text || '').replace(/^\(Recommended\)\s*/i, '').trim()}` : String(id);
            });
            ansParts.push(picked.join('；'));
          }
        }
        if (ansParts.length) {
          flushGroup();
          turns.push({
            id: `user_askq_${idx}`,
            role: 'user',
            createdAt: s?.metadata?.completedAt || ts,
            text: ansParts.join('\n'),
            quotes: [],
            images: [],
          });
        }
      }
      return;
    }

    if (s.generic?.args) {
      const a = s.generic.args;
      if (a.steps) {
        let arr = a.steps;
        if (typeof arr === 'string') { try { arr = JSON.parse(arr); } catch {} }
        if (Array.isArray(arr) && arr.length) {
          const g = ensureGroup(ts);
          g.stepsChecklist = arr.map((it) => ({ status: String(it.status || 'pending'), title: String(it.title || '') }));
        }
      }
      if (typeof a.focus === 'string' && a.focus.trim()) {
        const g = ensureGroup(ts);
        g.liveFocus = a.focus.replace(/^"|"$/g, '').trim();
      }
      return;
    }

    if (s.plannerResponse) {
      const raw = (s.plannerResponse.modifiedResponse || s.plannerResponse.response || '').trim();
      const thinking = String(s.plannerResponse.thinking || '').trim();
      const { text, images, videos } = parseMarkdownForNative(raw);
      if (text || images.length || videos.length) {
        const g = ensureGroup(ts);
        g.messages.push({
          id: `msg_${idx}`,
          text,
          thinking: thinking.slice(0, 1200),
          images,
          videos,
          createdAt: ts,
        });
      }
    }
  });

  if (waitingInput && curGroup) {
    curGroup.liveFocus = '';
  }
  flushGroup();
  if (waitingInput && turns.length > 0 && turns[turns.length - 1].role === 'assistant') {
    turns[turns.length - 1].liveFocus = '';
  }
  const qList = agyPendingQueue.get(sid);
  if (qList && qList.length) {
    const allUserTurns = turns.filter((t) => t.role === 'user');
    const recentUserTurns = allUserTurns.slice(-10);
    const recentUserTexts = recentUserTurns.map((t) => String(t.text || '').trim());
    const nowMs = Date.now();
    const stillPending = qList.filter((item) => {
      if (nowMs - item.atMs > 20 * 60e3) return false;
      if (typeof item.expectUserCount === 'number' && allUserTurns.length >= item.expectUserCount) {
        return false;
      }
      const itemText = String(item.text || '').trim();
      if (itemText && recentUserTexts.some((rt) => rt === itemText || (itemText.length >= 6 && rt.includes(itemText)))) {
        return false;
      }
      if (!itemText && Array.isArray(item.images) && item.images.length > 0) {
        const minTs = (item.sendStartMs || (item.atMs - 15000)) - 3000;
        if (recentUserTurns.some((ut) => Array.isArray(ut.images) && ut.images.length > 0 && (Date.parse(ut.createdAt || '') || 0) >= minTs)) {
          return false;
        }
      }
      return true;
    });
    if (stillPending.length) {
      agyPendingQueue.set(sid, stillPending);
      for (const pItem of stillPending) {
        turns.push({
          id: pItem.id,
          role: 'user',
          queued: true,
          createdAt: pItem.createdAt,
          text: pItem.text,
          quotes: pItem.quotes || [],
          annotations: pItem.annotations || [],
          images: pItem.images,
        });
      }
    } else {
      agyPendingQueue.delete(sid);
    }
  }
  const rawTitle = conv?.annotations?.title || conv?.state?.summary || '对话';
  const rawRunning = conv?.state?.runState === 'RUN_STATE_RUNNING';
  const utMs = Date.parse(conv?.state?.updateTime || conv?.metadata?.createTime || '') || 0;
  const ageMs = Date.now() - utMs;
  const lastTurnObj = turns.length ? turns[turns.length - 1] : null;
  const transcriptFlight = inspectTranscriptInFlight(sid, utMs);
  const hasQueuedSend = (agyPendingQueue.get(sid)?.length || 0) > 0;
  const bgRunning = !waitingInput && (
    (hasActiveStepInTurn && ageMs < 45 * 60e3) ||
    transcriptFlight.bgRunning ||
    hasQueuedSend
  );
  const finalRunning = (rawRunning && !waitingInput) || bgRunning;

  // 若会话已彻底运行完毕，将最后一轮遗留忘记收尾的 in_progress 步骤自动归一为 done，杜绝「会话已结束但里面步骤还在转圈」
  if (!finalRunning && lastTurnObj?.role === 'assistant' && Array.isArray(lastTurnObj.stepsChecklist)) {
    for (const st of lastTurnObj.stepsChecklist) {
      if (st.status === 'in_progress') st.status = 'done';
    }
  }

  return {
    id: sid,
    title: cleanConvTitle(rawTitle, '对话'),
    running: finalRunning,
    bgRunning,
    waitingInput,
    runState: conv?.state?.runState || 'RUN_STATE_IDLE',
    pinned: !!conv?.annotations?.pinned,
    archived: !!conv?.annotations?.archived,
    activeModel,
    latestConfig,
    turns,
  };
}

const nativeConvDetailCache = new Map(); // sid -> { updateTime, runState, rev, parsed, latestPreview, lastRole, at }
const agyPendingQueue = new Map(); // sid -> Array<{ id, text, quotes, images, createdAt }>
const agyRunningGraceUntil = new Map(); // sid -> timestampMs（防工具唤醒间隙 1–3s 抖动掉进历史）
const transcriptFlightCache = new Map(); // sid -> { mtimeMs, bgRunning, at }

function unwrapTranscriptArgs(raw) {
  let obj = raw;
  if (typeof obj === 'string') {
    try { obj = JSON.parse(obj); } catch { return {}; }
  }
  if (!obj || typeof obj !== 'object') return {};
  const out = {};
  for (const [k, v] of Object.entries(obj)) {
    if (typeof v === 'string') {
      const t = v.trim();
      if ((t.startsWith('"') && t.endsWith('"')) || (t.startsWith('[') && t.endsWith(']')) || (t.startsWith('{') && t.endsWith('}')) || t === 'true' || t === 'false' || /^-?\d+(?:\.\d+)?$/.test(t)) {
        try { out[k] = JSON.parse(t); continue; } catch {}
      }
      out[k] = t.replace(/^"|"$/g, '');
    } else {
      out[k] = v;
    }
  }
  return out;
}

// 快速扫描 transcript.jsonl 尾部（<0.2ms），跨行关联 tool_calls 与输出，精准追踪真实后台任务与子代理状态
function inspectTranscriptInFlight(sid, utMs = 0, depth = 0) {
  const nowMs = Date.now();
  if (utMs > 0 && nowMs - utMs > 45 * 60e3) return { bgRunning: false };
  const tp = path.join(HOME, '.gemini/antigravity/brain', sid, '.system_generated/logs/transcript.jsonl');
  let stat;
  try { stat = fs.statSync(tp); } catch { return { bgRunning: false }; }
  if (nowMs - stat.mtimeMs > 45 * 60e3) return { bgRunning: false };

  const cached = transcriptFlightCache.get(sid);
  if (cached && cached.mtimeMs === stat.mtimeMs && nowMs - cached.at < 2500) {
    return { bgRunning: cached.bgRunning };
  }

  const readSize = Math.min(stat.size, 196608);
  const buf = Buffer.alloc(readSize);
  const fd = fs.openSync(tp, 'r');
  try {
    fs.readSync(fd, buf, 0, readSize, stat.size - readSize);
  } finally {
    fs.closeSync(fd);
  }
  let raw = buf.toString('utf8');
  if (readSize < stat.size) {
    const nl = raw.indexOf('\n');
    if (nl >= 0) raw = raw.slice(nl + 1);
  }
  const lines = raw.split('\n').filter(Boolean);
  const parsed = [];
  let lastUserIdx = -1;
  for (let i = 0; i < lines.length; i++) {
    try {
      const o = JSON.parse(lines[i]);
      parsed.push(o);
      if ((o.source === 'USER_EXPLICIT' || o.type === 'USER_INPUT') && !String(o.content || '').includes('<SYSTEM_MESSAGE>')) {
        lastUserIdx = parsed.length - 1;
      }
    } catch {}
  }
  const turnSteps = lastUserIdx >= 0 ? parsed.slice(lastUserIdx + 1) : parsed;
  const openTasks = new Map(); // taskId -> { expireAt, isSchedule }
  const openSubagents = new Map(); // subId -> expireAt
  const taskTag = 'tas' + 'k-';
  const taskPrefix = `${sid}/${taskTag}`;
  let prevCalls = [];
  let latestSteps = null;

  for (const st of turnSteps) {
    const c = String(st.content || '');
    const rawCalls = Array.isArray(st.tool_calls) ? st.tool_calls : [];
    const calls = rawCalls.map((tc) => ({
      name: String(tc?.name || ''),
      uargs: unwrapTranscriptArgs(tc?.args ?? tc?.arguments ?? {}),
    }));
    const activeCalls = calls.length > 0 ? calls : prevCalls;
    const stepMs = Date.parse(st.created_at || '') || stat.mtimeMs;

    const hasDaemonCall = activeCalls.some((tc) => tc.uargs.IsDaemon === true);
    const schedCall = activeCalls.find((tc) => tc.name.endsWith('schedule'));
    const schedDurSec = Number(schedCall?.uargs?.DurationSeconds ?? 0);
    const isCondTimer = !!(schedCall && String(schedCall.uargs.TimerCondition ?? 'never') !== 'never');

    if (/Wait cancell?ed/i.test(c)) {
      for (const [tid, meta] of openTasks.entries()) {
        if (meta.isSchedule) openTasks.delete(tid);
      }
    }

    if (!hasDaemonCall && nowMs - stepMs < 40 * 60e3) {
      for (const m of c.matchAll(/Tool is running as a background task with task id:\s*([0-9a-f-]+\/ta[s]k-\d+)/gim)) {
        const tid = m[1];
        if (!tid.startsWith(taskPrefix)) continue;
        if (schedCall || isCondTimer) {
          const ttlMs = schedDurSec > 0 ? (schedDurSec + 12) * 1000 : 135 * 1000;
          openTasks.set(tid, { expireAt: stepMs + ttlMs, isSchedule: true });
        } else {
          openTasks.set(tid, { expireAt: stepMs + 35 * 60e3, isSchedule: false });
        }
      }
    }

    for (const tc of calls) {
      const nm = tc.name;
      const args = tc.uargs;
      if (nm.endsWith('update_steps') && Array.isArray(args.steps) && args.steps.length > 0) {
        latestSteps = args.steps;
      }
      if (nm.endsWith('manage_task') && args.Action === 'kill' && args.TaskId) {
        openTasks.delete(String(args.TaskId).trim());
      }
      if (nm.endsWith('manage_subagents') && (args.Action === 'kill' || args.Action === 'kill_all')) {
        if (args.Action === 'kill_all') openSubagents.clear();
        if (Array.isArray(args.ConversationIds)) {
          for (const id of args.ConversationIds) openSubagents.delete(String(id).trim());
        }
      }
    }

    const hasSubagentInvoke = activeCalls.some((tc) => tc.name.endsWith('invoke_subagent'));
    if ((hasSubagentInvoke || /subagent/i.test(c)) && nowMs - stepMs < 25 * 60e3) {
      for (const m of c.matchAll(/"?conversationId"?\s*[:=]\s*"?([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})"?/gi)) {
        if (m[1] !== sid) openSubagents.set(m[1], stepMs + 25 * 60e3);
      }
    }

    // 兼容有无 "id"、有无 "was"、英美单双 l 拼写的全部任务完结/取消输出
    for (const m of c.matchAll(/Task (?:id )?"([^"]+)" (?:was )?(?:finished|killed|terminated|cancell?ed|failed)/gi)) {
      openTasks.delete(m[1]);
    }
    for (const m of c.matchAll(/cannot kill task "([^"]+)"/gi)) {
      openTasks.delete(m[1]);
    }
    for (const m of c.matchAll(/Task:\s*([0-9a-f-]+\/ta[s]k-\d+)[\s\S]{0,120}?Status:\s*(?:DONE|FAILED|KILLED|CANCELL?ED)/gi)) {
      openTasks.delete(m[1]);
    }
    if (st.source === 'SYSTEM' || c.includes('<SYSTEM_MESSAGE>')) {
      for (const m of c.matchAll(/sender=([0-9a-f-]{36})\b/gi)) {
        openSubagents.delete(m[1]);
      }
      for (const m of c.matchAll(/sender=([0-9a-f-]+\/ta[s]k-\d+)\b/gi)) {
        if (/finished with result|terminated|failed|cancell?ed/i.test(c)) {
          openTasks.delete(m[1]);
        }
      }
    }

    if (calls.length > 0) {
      prevCalls = calls;
    } else if (st.type === 'PLANNER_RESPONSE') {
      prevCalls = [];
    }
  }

  // 收工硬闸门：若本轮最后一次步骤清单已全部标记为终态（无 in_progress / pending），且最后一步已是无工具调用的最终回复，立即清零残留任务
  const lastStep = turnSteps.length > 0 ? turnSteps[turnSteps.length - 1] : null;
  const endedWithFinalReply = !!(
    lastStep &&
    lastStep.type === 'PLANNER_RESPONSE' &&
    (!Array.isArray(lastStep.tool_calls) || lastStep.tool_calls.length === 0)
  );
  const allStepsDone = !!(
    Array.isArray(latestSteps) &&
    latestSteps.length > 0 &&
    latestSteps.every((s) => s?.status !== 'in_progress' && s?.status !== 'pending')
  );
  if (endedWithFinalReply && allStepsDone) {
    openTasks.clear();
    openSubagents.clear();
  }

  for (const [tid, meta] of openTasks.entries()) {
    if (meta.expireAt <= nowMs) openTasks.delete(tid);
  }
  for (const [subId, exp] of openSubagents.entries()) {
    if (exp <= nowMs) {
      openSubagents.delete(subId);
    } else if (depth === 0) {
      const subTp = path.join(HOME, '.gemini/antigravity/brain', subId, '.system_generated/logs/transcript.jsonl');
      try {
        const subSt = fs.statSync(subTp);
        if (nowMs - subSt.mtimeMs > 25000 && !inspectTranscriptInFlight(subId, subSt.mtimeMs, 1).bgRunning) {
          openSubagents.delete(subId);
        }
      } catch {}
    }
  }

  const bgRunning = openTasks.size > 0 || openSubagents.size > 0;
  transcriptFlightCache.set(sid, { mtimeMs: stat.mtimeMs, bgRunning, at: nowMs });
  return { bgRunning };
}

function isConvEffectivelyRunning(c, cached) {
  const sid = c?.id || '';
  const waiting = !!cached?.parsed?.waitingInput;
  if (waiting) return false;
  if (c?.state?.runState === 'RUN_STATE_RUNNING') {
    return true;
  }
  if ((agyPendingQueue.get(sid)?.length || 0) > 0) return true;
  const utMs = Date.parse(c?.state?.updateTime || c?.metadata?.createTime || '') || 0;
  if (Date.now() - utMs < 45 * 60e3) {
    if (inspectTranscriptInFlight(sid, utMs).bgRunning) return true;
  }
  return false;
}
const AGY_READ_FILE = path.join(CONF_DIR, 'agy-read-state.json');
let agyReadState = readJson(AGY_READ_FILE, null);
let agyPrevRunningSet = new Set();

function saveAgyReadState() {
  try { writeJson(AGY_READ_FILE, agyReadState); } catch {}
}

function extractLiveBgTaskProgress(sid, activeTaskIds) {
  if (!activeTaskIds || activeTaskIds.size === 0) return '';
  const nowMs = Date.now();
  const ordered = Array.from(activeTaskIds).reverse();
  for (const tid of ordered) {
    const taskName = String(tid).split('/').pop();
    if (!taskName) continue;
    const lp = path.join(HOME, '.gemini/antigravity/brain', sid, '.system_generated/tasks', `${taskName}.log`);
    try {
      const st = fs.statSync(lp);
      if (nowMs - st.mtimeMs > 180e3 || st.size <= 0) continue;
      const fd = fs.openSync(lp, 'r');
      const readLen = Math.min(st.size, 2048);
      const buf = Buffer.alloc(readLen);
      fs.readSync(fd, buf, 0, readLen, st.size - readLen);
      fs.closeSync(fd);
      const chunks = buf.toString('utf8').split(/[\r\n]+/).map((x) => x.trim()).filter(Boolean);
      for (let i = chunks.length - 1; i >= 0; i--) {
        const line = chunks[i].replace(/\x1b\[[0-9;]*[a-zA-Z]/g, '').trim();
        if (!line) continue;
        if (/(\d+(?:\.\d+)?%\s*(?:\([^)]+\))?|进度[:：]\s*\S+|(?:\[[^\]]+\]\s*)?分块响应\s*\d+.*|\b\d+\s*\/\s*\d+\b.*(?:MB|帧|镜|步))/i.test(line)) {
          return cut(line.replace(/\s+/g, ' '), 56);
        }
      }
    } catch {}
  }
  return '';
}

function extractGlobalConvLiveMeta(sid, entry) {
  let focus = '';
  let focusStepIdx = -1;
  let latestReplyText = '';
  let latestReplyStepIdx = -1;
  let stepDone = 0;
  let stepTotal = 0;
  let inProgressTitle = '';
  let turnStartedAt = null;
  let latestToolHint = '';
  let hasParallelSubagent = false;
  let waitingConfirm = Boolean(entry?.parsed?.waitingInput);
  const openTaskSet = new Set();
  const closedTaskSet = new Set();

  // 1) 第一真源：直读 transcript.jsonl 尾部（256KB），绝不被过期的 nativeConvDetailCache 短路
  const tp = path.join(HOME, '.gemini/antigravity/brain', sid, '.system_generated/logs/transcript.jsonl');
  try {
    const st = fs.statSync(tp);
    const fd = fs.openSync(tp, 'r');
    const readLen = Math.min(st.size, 262144);
    const buf = Buffer.alloc(readLen);
    fs.readSync(fd, buf, 0, readLen, st.size - readLen);
    fs.closeSync(fd);
    const lines = buf.toString('utf8').split('\n');
    for (let i = lines.length - 1; i >= 0; i--) {
      const ln = lines[i];
      if (!ln) continue;
      let obj = null;
      const needParse =
        ln.includes('"USER_INPUT"') ||
        ln.includes('"USER_EXPLICIT"') ||
        ln.includes('update_focus') ||
        ln.includes('update_steps') ||
        ln.includes('"PLANNER_RESPONSE"') ||
        ln.includes('tool_calls') ||
        ln.includes('tas' + 'k-');
      if (!needParse) continue;
      try { obj = JSON.parse(ln); } catch { continue; }
      const contentStr = String(obj?.content || '');
      const sIdx = Number(obj?.step_index ?? i);

      if ((obj?.type === 'USER_INPUT' || obj?.source === 'USER_EXPLICIT') && !contentStr.includes('<SYSTEM_MESSAGE>')) {
        if (!turnStartedAt && obj?.created_at) turnStartedAt = obj.created_at;
        break;
      }

      if (contentStr.includes('tas' + 'k-')) {
        for (const m of contentStr.matchAll(/Task (?:id )?"([^"]+)" (?:was )?(?:finished|killed|terminated|cancell?ed|failed)/gi)) {
          closedTaskSet.add(m[1]);
        }
        for (const m of contentStr.matchAll(/Task:\s*([0-9a-f-]+\/ta[s]k-\d+)[\s\S]{0,120}?Status:\s*(?:DONE|FAILED|KILLED|CANCELL?ED)/gi)) {
          closedTaskSet.add(m[1]);
        }
        if (obj?.source === 'SYSTEM' || contentStr.includes('<SYSTEM_MESSAGE>')) {
          for (const m of contentStr.matchAll(/sender=([0-9a-f-]+\/ta[s]k-\d+)\b/gi)) {
            if (/finished with result|terminated|failed|cancell?ed/i.test(contentStr)) closedTaskSet.add(m[1]);
          }
        }
        for (const m of contentStr.matchAll(/Tool is running as a background task with task id:\s*([0-9a-f-]+\/ta[s]k-\d+)/gim)) {
          if (!closedTaskSet.has(m[1])) openTaskSet.add(m[1]);
        }
      }

      const calls = obj?.tool_calls || obj?.model_turn?.tool_calls || [];
      if (Array.isArray(calls) && calls.length > 0) {
        for (const tc of calls) {
          const nm = String(tc?.name || '');
          const args = unwrapTranscriptArgs(tc?.args ?? tc?.arguments ?? {});
          if (nm.endsWith('ask_question')) {
            waitingConfirm = true;
          }
          if (nm.endsWith('invoke_subagent') || nm.endsWith('run_workflow')) {
            if (String(args.TypeName || '') === 'image-generator') {
              if (!latestToolHint) latestToolHint = '生图渲染';
            } else {
              hasParallelSubagent = true;
              if (!latestToolHint) latestToolHint = '子代理并行';
            }
          } else if (!latestToolHint) {
            if (nm.endsWith('edit_file') || nm.endsWith('write_file')) latestToolHint = '改写代码';
            else if (nm.endsWith('run_command')) latestToolHint = '终端执行';
            else if (nm.endsWith('read_file') || nm.endsWith('search_web')) latestToolHint = '调研检索';
          }
          if (nm.endsWith('manage_task') && args.Action === 'kill' && args.TaskId) {
            closedTaskSet.add(String(args.TaskId).trim());
          }
          if (!focus && nm.endsWith('update_focus') && typeof args.focus === 'string' && args.focus.trim()) {
            focus = args.focus.trim();
            focusStepIdx = sIdx;
          }
          if (!stepTotal && nm.endsWith('update_steps')) {
            const steps = args.steps;
            if (Array.isArray(steps) && steps.length > 0) {
              stepTotal = steps.length;
              stepDone = steps.filter((s) => s.status === 'done').length;
              const cur = steps.find((s) => s.status === 'in_progress');
              if (cur?.title) inProgressTitle = String(cur.title).trim();
            }
          }
        }
      }

      if (latestReplyStepIdx < 0 && obj?.type === 'PLANNER_RESPONSE' && contentStr.trim()) {
        const cleaned = cleanListPreviewText(contentStr);
        if (cleaned) {
          latestReplyText = cut(cleaned, 72);
          latestReplyStepIdx = sIdx;
        }
      }
    }
  } catch {}

  // 2) 兜底：若 transcript 未取全，再回退到内存解析树
  const turns = entry?.parsed?.turns || [];
  if (!focus || !stepTotal || !turnStartedAt) {
    for (let i = turns.length - 1; i >= 0; i--) {
      const t = turns[i];
      if (t.role === 'user') {
        if (!turnStartedAt && t.createdAt) turnStartedAt = t.createdAt;
        break;
      }
      if (t.role === 'assistant') {
        if (!focus && t.liveFocus) focus = t.liveFocus;
        if (!stepTotal && Array.isArray(t.stepsChecklist) && t.stepsChecklist.length > 0) {
          stepTotal = t.stepsChecklist.length;
          stepDone = t.stepsChecklist.filter((s) => s.status === 'done').length;
          const cur = t.stepsChecklist.find((s) => s.status === 'in_progress');
          if (!inProgressTitle && cur?.title) inProgressTitle = cur.title;
        }
      }
    }
  }

  if (!focus && inProgressTitle) focus = inProgressTitle;

  // 3) 叠加后台任务实时日志进度（如分片上传百分比）或比旧 update_focus 更新的中间汇报
  for (const closedId of closedTaskSet) openTaskSet.delete(closedId);
  const bgProgress = extractLiveBgTaskProgress(sid, openTaskSet);
  if (bgProgress) {
    focus = focus ? `${focus} · ${bgProgress}` : bgProgress;
  } else if (latestReplyText && latestReplyStepIdx > focusStepIdx && focusStepIdx >= 0) {
    focus = latestReplyText;
  } else if (!focus && latestReplyText) {
    focus = latestReplyText;
  }

  let stageTag = '';
  if (waitingConfirm) stageTag = '等你确认';
  else if (hasParallelSubagent) stageTag = '子代理并行';
  else if (openTaskSet.size > 0) stageTag = `后台任务 ×${openTaskSet.size}`;
  else if (latestToolHint) stageTag = latestToolHint;
  else stageTag = '推理执行';

  return {
    focus,
    stepDone,
    stepTotal,
    turnStartedAt,
    latestReplyText,
    stageTag,
    waitingConfirm,
    subTaskCount: openTaskSet.size,
  };
}

function cleanListPreviewText(raw) {
  return String(raw || '')
    .replace(/!\[([^\]]*)\]\([^)]+\)/g, (_, alt) => (alt ? `[图片：${alt}]` : '[图片]'))
    .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
    .replace(/^#{1,6}\s+/gm, '')
    .replace(/\*\*([^*]+)\*\*/g, '$1')
    .replace(/`([^`]+)`/g, '$1')
    .replace(/^\s*[-*+]\s+/gm, '')
    .replace(/\s+/g, ' ')
    .trim();
}

function extractLatestPreview(parsed) {
  const turns = parsed?.turns || [];
  for (let i = turns.length - 1; i >= 0; i--) {
    const t = turns[i];
    if (t.role === 'assistant') {
      for (let m = (t.messages || []).length - 1; m >= 0; m--) {
        const txt = cleanListPreviewText(t.messages[m]?.text || '');
        if (txt) return { preview: cut(txt, 88), lastRole: 'assistant' };
      }
      if (t.liveFocus) return { preview: cut(cleanListPreviewText(t.liveFocus), 88), lastRole: 'assistant' };
    } else if (t.role === 'user' && t.text) {
      return { preview: cut(cleanListPreviewText(t.text), 88), lastRole: 'user' };
    }
  }
  return { preview: '', lastRole: '' };
}

async function warmSingleConversation(c) {
  const sid = c?.id;
  if (!sid) return null;
  const runState = c?.state?.runState || '';
  const updateTime = c?.state?.updateTime || '';
  const existing = nativeConvDetailCache.get(sid);
  const stillBg = isConvEffectivelyRunning(c, existing);
  if (existing && (!stillBg || existing.parsed?.waitingInput) && updateTime && existing.updateTime === updateTime && !existing.parsed?.bgRunning) {
    return existing;
  }
  const traj = await fetchFullCascadeTrajectory(sid);
  if (!traj) return existing || null;
  const parsed = parseNativeTrajectory(sid, c, traj);
  delete parsed.latestConfig;
  const recentActive = updateTime && (Date.now() - (Date.parse(updateTime) || 0) < 20 * 60e3);
  attachAndPrewarmConversationTts(parsed, recentActive ? 1 : 0);
  const stepsLen = (traj?.steps || []).length;
  const lastTurn = parsed.turns[parsed.turns.length - 1];
  const lastMsgTts = lastTurn?.messages?.[lastTurn.messages.length - 1]?.ttsReady ? 1 : 0;
  const lastLen = lastTurn?.messages?.reduce((s, m) => s + (m.text?.length || 0), 0) || (lastTurn?.text?.length || 0);
  const rev = sha(`${sid}:${stepsLen}:${parsed.running ? 1 : 0}:${parsed.turns.length}:${lastLen}:${lastMsgTts}:${parsed.liveFocus || ''}`).slice(0, 16);
  const { preview, lastRole } = extractLatestPreview(parsed);
  const entry = { updateTime, runState, rev, parsed, latestPreview: preview, lastRole, at: Date.now() };
  if (nativeConvDetailCache.size > 60 && !nativeConvDetailCache.has(sid)) {
    const oldestKey = nativeConvDetailCache.keys().next().value;
    if (oldestKey) nativeConvDetailCache.delete(oldestKey);
  }
  nativeConvDetailCache.set(sid, entry);
  return entry;
}

const agyManualStopAt = new Map(); // sid -> timestampMs（用户主动点停止的会话不触发断流自愈）
const agyAutoResumeHistory = new Map(); // `${sid}:${userTurnKey}` -> { count, lastAt }

async function tryAutoResumeCanceledConversation(c) {
  const sid = c?.id;
  if (!sid || c?.annotations?.archived) return false;
  if (c?.state?.runState === 'RUN_STATE_RUNNING') return false;
  if ((Date.now() - (agyManualStopAt.get(sid) || 0)) < 15 * 60e3) return false;

  const utMs = Date.parse(c?.state?.updateTime || '') || 0;
  const idleAge = Date.now() - utMs;
  // 仅针对刚断流静止 5s ~ 8min 内的近期活跃会话
  if (utMs <= 0 || idleAge < 5000 || idleAge > 8 * 60e3) return false;

  const tp = path.join(HOME, '.gemini/antigravity/brain', sid, '.system_generated/logs/transcript.jsonl');
  let stat;
  try { stat = fs.statSync(tp); } catch { return false; }
  if (Date.now() - stat.mtimeMs < 5000 || Date.now() - stat.mtimeMs > 8 * 60e3) return false;

  const readSize = Math.min(stat.size, 98304);
  const buf = Buffer.alloc(readSize);
  const fd = fs.openSync(tp, 'r');
  try { fs.readSync(fd, buf, 0, readSize, stat.size - readSize); } finally { fs.closeSync(fd); }
  let raw = buf.toString('utf8');
  if (readSize < stat.size) {
    const nl = raw.indexOf('\n');
    if (nl >= 0) raw = raw.slice(nl + 1);
  }
  const lines = raw.split('\n').filter(Boolean);
  const parsed = [];
  let lastUserIdx = -1;
  let lastUserTs = '';
  for (const ln of lines) {
    try {
      const o = JSON.parse(ln);
      parsed.push(o);
      if ((o.source === 'USER_EXPLICIT' || o.type === 'USER_INPUT') && !String(o.content || '').includes('<SYSTEM_MESSAGE>')) {
        lastUserIdx = parsed.length - 1;
        lastUserTs = String(o.created_at || parsed.length);
      }
    } catch {}
  }
  if (lastUserIdx < 0 || lastUserIdx >= parsed.length - 1) return false;
  const turnSteps = parsed.slice(lastUserIdx + 1);
  const tailSteps = turnSteps.slice(-3);
  const lastStep = turnSteps[turnSteps.length - 1];

  // 判定：本轮末尾直接死在 Step was canceled / Tool execution was canceled，其后没有任何模型正常收尾回复
  const endedOnCancel = (
    lastStep?.type !== 'PLANNER_RESPONSE' &&
    tailSteps.some((st) => /(?:Step was canceled|Tool execution was canceled|was canceled with result:\s*Tool execution was canceled)/i.test(String(st?.content || '')))
  );
  if (!endedOnCancel) return false;

  const histKey = `${sid}:${lastUserTs}`;
  const rec = agyAutoResumeHistory.get(histKey) || { count: 0, lastAt: 0 };
  if (rec.count >= 2 || Date.now() - rec.lastAt < 18000) return false;

  rec.count += 1;
  rec.lastAt = Date.now();
  agyAutoResumeHistory.set(histKey, rec);

  let baseCfg = null;
  try {
    const fullTraj = await fetchFullCascadeTrajectory(sid);
    const steps = fullTraj?.steps || [];
    for (let i = steps.length - 1; i >= 0; i--) {
      if (steps[i]?.userInput?.userConfig) {
        baseCfg = JSON.parse(JSON.stringify(steps[i].userInput.userConfig));
        break;
      }
    }
  } catch {}
  if (!baseCfg) baseCfg = await ensureBaseCascadeConfig().catch(() => null);
  if (!baseCfg) return false;

  const resumePrompt = '[系统自动续跑] 刚才的工具执行因连接瞬断被系统中断（Step was canceled），请先检查上一步的实际落盘状态，不要重复已完成项，直接继续执行剩余步骤直至完成交付。';
  log('[auto-resume] 检测到会话意外断流中断，自动唤醒续跑', sid, `attempt=${rec.count}`);
  const r = await desktopLsRpc('SendUserCascadeMessage', {
    cascadeId: sid,
    items: [{ text: resumePrompt }],
    media: [],
    cascadeConfig: baseCfg,
  }, 120000).catch((e) => ({ ok: false, error: e.message }));
  if (r?.ok) {
    nativeConvDetailCache.delete(sid);
    agyRunningGraceUntil.set(sid, Date.now() + 8000);
    return true;
  }
  return false;
}

let warmingInFlight = false;
async function warmHotConversationsLoop() {
  if (warmingInFlight) return;
  warmingInFlight = true;
  try {
    const convRes = await desktopConvRpc('ListConversations', { pageSize: 40, includeArchived: true }, 4500);
    const convs = convRes?.conversations || [];
    // 首次初始化已读表：把超过 3 小时未动的旧会话默认标为历史已读，近期刚回答完的自动归入「已回答」
    if (!agyReadState || typeof agyReadState !== 'object') {
      agyReadState = {};
      const cutoff = Date.now() - 3 * 3600e3;
      for (const c of convs) {
        const ut = Date.parse(c?.state?.updateTime || c?.metadata?.createTime || '') || 0;
        if (ut > 0 && ut < cutoff) {
          agyReadState[c.id] = ut + 1000;
        }
      }
      saveAgyReadState();
    }
    const nowRunning = new Set();
    const targets = [];
    convs.forEach((c, idx) => {
      const cached = nativeConvDetailCache.get(c.id);
      const isRun = isConvEffectivelyRunning(c, cached);
      if (isRun) nowRunning.add(c.id);
      // 若上一轮在跑、这一轮真正全部跑完（含后台任务收尾），自动标为未读「已回答」置顶提醒
      if (!isRun && agyPrevRunningSet.has(c.id)) {
        agyReadState[c.id] = 0;
        saveAgyReadState();
      }
      const needsWarm = isRun || cached?.parsed?.bgRunning || (idx < 18 && !c?.annotations?.archived && (!cached || cached.updateTime !== (c?.state?.updateTime || '')));
      if (needsWarm) targets.push(c);
    });
    agyPrevRunningSet = nowRunning;
    for (const c of targets.slice(0, 8)) {
      await warmSingleConversation(c).catch(() => {});
    }
    for (const c of convs.slice(0, 8)) {
      if (!nowRunning.has(c.id)) {
        await tryAutoResumeCanceledConversation(c).catch(() => {});
      }
    }
  } catch {} finally {
    warmingInFlight = false;
  }
}
setTimeout(() => { warmHotConversationsLoop(); }, 250);
setInterval(() => { warmHotConversationsLoop(); }, 2200).unref();
function agySystemAppend(mode, cwd, paintHint = false) {
  if (paintHint) {
    return `当前工作目录为 ${cwd}。请调用内置生图能力（generate_image 或 image-generator 子智能体）生成图片，并在回复中说明画面内容与生成的图片路径；除生成的图片外不要修改其它现有项目文件。`;
  }
  if (mode === 'plan') {
    return `当前工作目录为 ${cwd}。这一轮只出方案：把要改哪些地方、怎么改、有什么风险讲清楚，不要修改任何文件，等老板确认后再动手。`;
  }
  if (mode === 'read') {
    return `当前工作目录为 ${cwd}。当前为只读模式，请只查阅分析并回答问题，不要修改任何代码文件。`;
  }
  return `当前工作目录为 ${cwd}，修改文件请严格限制在该工作目录范围内，禁止删除敏感目录或操作未授权的外部线上服务。`;
}
function readLastPlannerResponse(appDataDir, sid, afterMs = 0) {
  if (!sid) return '';
  const tf = path.join(HOME, '.gemini', appDataDir || 'antigravity', 'brain', sid, '.system_generated/logs/transcript.jsonl');
  let raw = '';
  try { raw = fs.readFileSync(tf, 'utf8'); } catch { return ''; }
  let last = '';
  for (const line of raw.split('\n')) {
    if (!line || !line.includes('"PLANNER_RESPONSE"')) continue;
    try {
      const d = JSON.parse(line);
      if (d.type !== 'PLANNER_RESPONSE' || typeof d.content !== 'string' || !d.content.trim()) continue;
      const ts = d.created_at ? Date.parse(d.created_at) : 0;
      if (!afterMs || !ts || ts >= afterMs - 5000) last = d.content.trim();
    } catch {}
  }
  return last;
}
function collectAgyImages(jobId, sid, text = '', startedAt = 0, appDataDir = 'antigravity') {
  const out = [];
  const seenSrc = new Set();
  const addFile = (src, checkMtime = false) => {
    try {
      const real = fs.realpathSync(src);
      const st = fs.statSync(real);
      if (seenSrc.has(real) || !st.isFile()) return;
      if (checkMtime && startedAt && st.mtimeMs < startedAt - 3000) return;
      seenSrc.add(real);
      const base = path.basename(real);
      const safe = `${jobId}_${out.length + 1}_${base.replace(/[^\w.-]/g, '_')}`;
      const dst = path.join(PAINT_DIR, safe);
      if (!fs.existsSync(dst)) fs.copyFileSync(real, dst);
      out.push(`/paint/f/${encodeURIComponent(safe)}`);
    } catch {}
  };
  if (sid) {
    for (const dirName of [appDataDir, 'antigravity', 'antigravity-cli']) {
      const brainDir = path.join(HOME, '.gemini', dirName, 'brain', sid);
      let names = [];
      try { names = fs.readdirSync(brainDir); } catch { continue; }
      for (const n of names.sort()) {
        if (/\.(png|jpe?g|webp)$/i.test(n)) addFile(path.join(brainDir, n), true);
      }
    }
  }
  const re = /(?:file:\/\/)?(\/(?:Users|Volumes|tmp|private\/tmp)\/[^\s)`"'<>]+?\.(?:png|jpe?g|webp))/gi;
  let m;
  while ((m = re.exec(text)) !== null) {
    try { addFile(decodeURIComponent(m[1]), false); } catch {}
  }
  return out;
}
function localEnv() {
  const env = {};
  for (const [k, v] of Object.entries(process.env)) {
    if (/^(CLAUDE|ANTHROPIC|NO_PROXY|no_proxy)$/.test(k)) continue;
    env[k] = v;
  }
  const basePath = env.PATH || '/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin';
  const localBin = path.join(HOME, '.local/bin');
  return {
    ...env,
    HOME,
    TZ: 'Asia/Shanghai',
    DISABLE_AUTOUPDATER: '1',
    NO_PROXY: '127.0.0.1,localhost,::1',
    PATH: basePath.split(':').includes(localBin) ? basePath : `${localBin}:${basePath}`,
  };
}
function remoteCmd(m, cwd, args) {
  const home = `/Users/${m.user}`;
  const env = { HOME: home, USER: m.user, LOGNAME: m.user, SHELL: '/bin/zsh', PATH: '/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin', LANG: 'en_US.UTF-8', TZ: 'Asia/Shanghai', DISABLE_AUTOUPDATER: '1', ...(m.env || {}) };
  const envs = Object.entries(env).map(([k, v]) => `${k}=${q(v)}`).join(' ');
  // env -i 清空环境（去掉宿主 CLAUDE*/ANTHROPIC*），首行报 pid 供停止时整棵杀
  return `echo __GATE_PID__ $$; cd -- ${q(cwd)} || exit 97; exec sudo -n /bin/launchctl asuser ${m.uid} sudo -n -u ${q(m.user)} /usr/bin/env -i ${envs} ${q(m.bin)} ${args.map(q).join(' ')}`;
}
function remoteKill(m, pid, sig = 'TERM') {
  const script = `k(){ for c in $(pgrep -P "$1"); do k "$c"; done; kill -${sig} "$1" 2>/dev/null; }; k ${Number(pid)}`;
  return run('/usr/bin/ssh', [...sshArgs(m.ssh), `sudo -n /bin/sh -c ${q(script)}`], 20000);
}

let jobs = readJson(JOBS_FILE, []);
const procs = new Map(); // id -> { child, timer, ... }
// 网关重启时还标着 running 的：进程已失联，清掉残留进程组、标失败
for (const j of jobs) if (j.status === 'running') {
  if (j.pgid) { try { process.kill(-j.pgid, 'SIGTERM'); } catch {} }
  if (j.remote_pid && MACHINES[j.machine]?.ssh) remoteKill(MACHINES[j.machine], j.remote_pid);
  Object.assign(j, { status: 'failed', error: '网关重启时中断', finished: Date.now() });
}
let jobsSaveT = null;
const saveJobs = (now = false) => {
  const doit = () => { jobsSaveT = null; jobs = jobs.slice(-200); try { writeJson(JOBS_FILE, jobs); } catch (e) { log('保存任务失败', e.message); } };
  if (now) { clearTimeout(jobsSaveT); doit(); } else if (!jobsSaveT) jobsSaveT = setTimeout(doit, 2000);
};
saveJobs(true);
const cut = (s, n) => { s = String(s || ''); return s.length > n ? s.slice(0, n) : s; };
const jobView = (j, full = false) => {
  const o = { id: j.id, machine: j.machine, cwd: j.cwd, mode: j.mode, model: j.model || null, prompt_head: j.prompt_head, status: j.status, sid: j.sid || null,
    started: j.started, finished: j.finished || null, cost_usd: j.cost_usd ?? null, turns: j.turns ?? null, result_head: j.result_head ?? null, error: j.error || null,
    kind: j.kind, resume_of: j.resume_of || null, device: j.device || null, images: j.images || [] };
  if (full) o.result = j.result ?? null;
  return o;
};
const dayStart = () => { const d = new Date(new Date().toLocaleString('en-US', { timeZone: 'Asia/Shanghai' })); return Date.now() - ((d.getHours() * 60 + d.getMinutes()) * 60 + d.getSeconds()) * 1000; };
function audit(obj) { try { fs.appendFileSync(AUDIT_FILE, JSON.stringify({ t: new Date().toISOString(), ...obj }) + '\n', { mode: 0o600 }); } catch {} }

const MAX_PAR = 3, MAX_DAY = 30, TIMEOUT_MS = 40 * 60e3;
const PAINT_RE = /画一|画张|生图|出图|文生图|绘画|生成.*(图|海报|封面|插画|图标)|generate[_\s-]?image/i;
function cleanConvTitle(raw, fallback = '新对话') {
  let s = String(raw || '')
    .replace(/^\[工作目录：[^\]]+\]\s*/g, '')
    .replace(/@\[conversation:"([^"]+)"\]\s*/g, '$1 ')
    .replace(/@\[[^\]]+\]\s*/g, '')
    .replace(/[*#`~>]/g, '')
    .replace(/\s+/g, ' ')
    .trim();
  // 去掉旧 cut 留下的 ... 或 … 尾巴及前导/尾随标点
  s = s.replace(/(?:\.{2,}|…)+$/g, '').replace(/^[，。、：；！？,.:;!?\s]+|[，。、：；！？,.:;!?\s]+$/g, '').trim();
  if (!s) return fallback;
  s = s.split(/[。！？!?\n；;]/)[0].trim();
  if (s.length > 15 && s.includes('，')) {
    const firstClause = s.split('，')[0].trim();
    if (firstClause.length >= 4) s = firstClause;
  }
  s = normalizeTechCasing(s, { isTitle: true });
  s = s.replace(/(?:\.{2,}|…)+$/g, '').replace(/[，。、：；！？,.:;!?\s]+$/g, '').trim();
  if (s.length > 20) {
    s = s.slice(0, 20).replace(/[，。、：；！？,.:;!?\s]+$/g, '') + '…';
  }
  return s || fallback;
}

function shortConvTitle(prompt, prefix = '') {
  const cleaned = cleanConvTitle(prompt, '新对话');
  const base = prefix ? `${prefix}${cleaned}` : cleaned;
  return base.length > 22 ? base.slice(0, 22) + '…' : base;
}
function buildDesktopPrompt(prompt, mode, cwd, wantPaint = false, isFirstTurn = true) {
  const isCasual = !wantPaint && prompt.length <= 16 && !/[\/.]|代码|文件|项目|目录|启动|重启|日志|检查|修改|脚本|服务/.test(prompt);
  const cwdPrefix = (!isCasual && isFirstTurn && cwd && cwd !== PROJECTS_DIR) ? `@[${cwd}] ` : '';
  if (wantPaint) {
    return `${cwdPrefix}${prompt}\n\n[系统说明：请调用内置生图能力生成图片，并在回复中说明画面内容与生成的图片路径。]`;
  }
  if (mode === 'plan') {
    return `${cwdPrefix}${prompt}\n\n[系统说明：这一轮只出方案：把要改哪些地方、怎么改、有什么风险讲清楚，不要修改任何文件。]`;
  }
  if (mode === 'read' && !isCasual) {
    return `${cwdPrefix}${prompt}\n\n[系统说明：当前为只读模式，请只查阅分析并回答问题，不要修改代码文件。]`;
  }
  return `${cwdPrefix}${prompt}`;
}
function getTranscriptDelta(sid, minStep = -1) {
  const tf = path.join(HOME, '.gemini/antigravity/brain', sid, '.system_generated/logs/transcript.jsonl');
  let raw = '';
  try { raw = fs.readFileSync(tf, 'utf8'); } catch { return { maxStep: -1, texts: [], toolCalls: 0 }; }
  let maxStep = -1, toolCalls = 0;
  const texts = [];
  for (const line of raw.split('\n')) {
    if (!line || line.charCodeAt(0) !== 123) continue;
    try {
      const d = JSON.parse(line);
      const idx = typeof d.step_index === 'number' ? d.step_index : -1;
      if (idx > maxStep) maxStep = idx;
      if (idx > minStep && d.type === 'PLANNER_RESPONSE') {
        if (Array.isArray(d.tool_calls)) toolCalls += d.tool_calls.length;
        if (typeof d.content === 'string' && d.content.trim()) texts.push(d.content.trim());
      }
    } catch {}
  }
  return { maxStep, texts, toolCalls };
}
function startDesktopNativeJob(j, { cwd, prompt, mode, sid, prevMaxStep = -1, isResume = false, wantPaint = false }) {
  const p = { desktopNative: true, sid, cancelled: false, timer: null, poll: null };
  procs.set(j.id, p);
  p.timer = setTimeout(() => {
    if (j.status === 'running') {
      j.status = 'timeout'; j.error = '超过 40 分钟，已停止';
      killJob(j, p); saveJobs(true);
    }
  }, TIMEOUT_MS);

  (async () => {
    try {
      if (isResume) {
        const hub = findDesktopHub();
        if (!hub) throw new Error('桌面端 Antigravity 未运行');
        const msgBody = `[手机端消息]\n${buildDesktopPrompt(prompt, mode, cwd, wantPaint, false)}`;
        const baseCfg = await ensureBaseCascadeConfig();
        const sendRes = await desktopLsRpc('SendUserCascadeMessage', {
          cascadeId: sid,
          items: [{ text: msgBody }],
          media: [],
          cascadeConfig: baseCfg,
        }, 20000);
        if (!sendRes.ok) throw new Error(sendRes.error || '发送续聊消息失败');
      }

      let sawActivity = !isResume;
      let idleChecksAfterActivity = 0;
      while (!p.cancelled && j.status === 'running') {
        await new Promise((r) => { p.poll = setTimeout(r, 800); });
        if (p.cancelled || j.status !== 'running') break;
        const conv = await desktopConvRpc('GetConversation', { conversationId: sid });
        const rs = conv?.state?.runState || '';
        const delta = getTranscriptDelta(sid, prevMaxStep);
        if (rs === 'RUN_STATE_RUNNING' || delta.maxStep > prevMaxStep) sawActivity = true;
        if (sawActivity && rs === 'RUN_STATE_IDLE') {
          if (delta.texts.length > 0 || idleChecksAfterActivity >= 2) {
            await new Promise((r) => setTimeout(r, 250));
            const finalDelta = getTranscriptDelta(sid, prevMaxStep);
            let text = finalDelta.texts.length ? finalDelta.texts[finalDelta.texts.length - 1] : '';
            const imgs = collectAgyImages(j.id, sid, text, j.started, 'antigravity');
            if (imgs.length) {
              j.images = imgs;
              const missing = imgs.filter((u) => !text.includes(u));
              if (missing.length) {
                const mdLinks = missing.map((u, idx) => `![生成图片 ${idx + 1}](${u})`).join('\n\n');
                text = text.trim() ? `${text.trim()}\n\n${mdLinks}` : mdLinks;
              }
            }
            j.result = redact(text); j.result_head = cut(j.result, 300);
            j.cost_usd = 0; j.turns = finalDelta.toolCalls + 1;
            j.status = 'done'; j.finished = Date.now();
            saveJobs(true);
            log('[gemini-desktop]', j.id, 'done', sid);
            break;
          }
          idleChecksAfterActivity++;
        }
      }
    } catch (err) {
      if (j.status === 'running' && !p.cancelled) {
        j.status = 'failed';
        j.error = cut(redact(String(err?.message || err || '执行出错')), 300);
        j.finished = Date.now();
        saveJobs(true);
        log('[gemini-desktop]', j.id, 'failed', j.error);
      }
    } finally {
      clearTimeout(p.timer);
      clearTimeout(p.poll);
      procs.delete(j.id);
    }
  })();

  return j;
}
function startAgyAcpJob(j, { machine, cwd, prompt, mode, model, sid, appDataDir = 'antigravity', wantPaint = false }) {
  const m = MACHINES[machine];
  const args = ['acp', '--app-data-dir', appDataDir, '--dangerously-skip-permissions', '--add-dir', cwd];
  const remoteAgyCmd = !m.local
    ? `cd -- ${q(cwd)} || exit 97; export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"; exec ${q(m.bin)} ${args.map(q).join(' ')}`
    : '';
  const child = m.local
    ? spawn(m.bin, args, { cwd, env: localEnv(), detached: true, stdio: ['pipe', 'pipe', 'pipe'] })
    : spawn('/usr/bin/ssh', [...sshArgs(m.ssh), remoteAgyCmd], { detached: true, stdio: ['pipe', 'pipe', 'pipe'], env: { PATH: '/usr/bin:/bin', HOME } });
  j.pgid = child.pid;
  const p = { child, buf: '', err: '', acp: true, sid: sid || null };
  procs.set(j.id, p);
  if (child.stdin) child.stdin.on('error', () => {});

  let nextId = 1;
  let toolCalls = 0;
  const chunks = [];
  const pendingRpc = new Map();

  const sendRpc = (method, params) => new Promise((resolve, reject) => {
    if (!child.stdin || child.stdin.destroyed) return reject(new Error('ACP 通道不可用'));
    const reqId = nextId++;
    pendingRpc.set(reqId, { resolve, reject });
    child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id: reqId, method, params }) + '\n');
  });

  child.stdout.on('data', (c) => {
    p.buf += c.toString('utf8');
    let i;
    while ((i = p.buf.indexOf('\n')) >= 0) {
      const line = p.buf.slice(0, i).trim(); p.buf = p.buf.slice(i + 1);
      if (!line) continue;
      let msg; try { msg = JSON.parse(line); } catch { continue; }
      if (msg.method === 'session/update') {
        const upd = msg.params?.update || {};
        if (upd.sessionUpdate === 'agent_message_chunk' && upd.content?.type === 'text' && typeof upd.content.text === 'string') {
          chunks.push(upd.content.text);
        } else if (upd.sessionUpdate === 'tool_call') {
          toolCalls++;
        }
        continue;
      }
      if (msg.method && msg.id !== undefined) {
        if (msg.method === 'session/request_permission') {
          const opts = msg.params?.options || [];
          const allowOpt = opts.find((o) => /allow/i.test(o.kind || o.optionId || '')) || opts[0];
          const resObj = allowOpt ? { outcome: { outcome: 'selected', optionId: allowOpt.optionId } } : {};
          try { child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id: msg.id, result: resObj }) + '\n'); } catch {}
        } else {
          try { child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id: msg.id, result: {} }) + '\n'); } catch {}
        }
        continue;
      }
      if (msg.id !== undefined && pendingRpc.has(msg.id)) {
        const waiter = pendingRpc.get(msg.id);
        pendingRpc.delete(msg.id);
        if (msg.error) waiter.reject(new Error(msg.error.message || JSON.stringify(msg.error)));
        else waiter.resolve(msg.result);
      }
    }
  });
  child.stderr.on('data', (c) => { p.err = (p.err + c.toString('utf8')).slice(-4000); });
  p.timer = setTimeout(() => { if (j.status === 'running') { j.status = 'timeout'; j.error = '超过 40 分钟，已停止'; killJob(j, p); } }, TIMEOUT_MS);
  child.on('close', (code) => {
    clearTimeout(p.timer); procs.delete(j.id);
    for (const w of pendingRpc.values()) w.reject(new Error(`进程已退出（${code ?? 0}）`));
    pendingRpc.clear();
    if (j.status === 'running') {
      if (j._resultOk) j.status = 'done';
      else { j.status = 'failed'; j.error = j.error || cut(redact(p.err.trim().split('\n').slice(-3).join(' ')), 300) || `退出码 ${code}`; }
    }
    j.finished = Date.now(); delete j._resultOk; delete j.pgid;
    saveJobs(true);
    log('[gemini-acp]', j.id, machine, j.status, j.sid || '');
  });
  child.on('error', (e) => { j.error = `起不来：${e.message}`; });

  (async () => {
    try {
      await sendRpc('initialize', { protocolVersion: 1, clientCapabilities: {} });
      const sysMeta = { antigravity: { systemPrompt: { append: agySystemAppend(mode, cwd, wantPaint && mode !== 'edit') } } };
      let activeSid = sid || null;
      if (activeSid) {
        await sendRpc('session/resume', { sessionId: activeSid, cwd, mcpServers: [], _meta: sysMeta });
      } else {
        const nr = await sendRpc('session/new', { cwd, mcpServers: [], _meta: sysMeta });
        activeSid = nr?.sessionId || null;
        if (activeSid) { j.sid = activeSid; p.sid = activeSid; saveJobs(true); }
      }
      if (!activeSid) throw new Error('未能创建或连接会话 ID');
      await sendRpc('session/set_model', { sessionId: activeSid, modelId: model || MODEL });
      if (mode === 'plan') {
        await sendRpc('session/set_mode', { sessionId: activeSid, modeId: 'plan' });
      }
      await sendRpc('session/prompt', { sessionId: activeSid, prompt: [{ type: 'text', text: prompt }] });
      let text = chunks.join('');
      if (m.local && !text.trim()) text = readLastPlannerResponse(appDataDir, activeSid, j.started);
      const imgs = m.local ? collectAgyImages(j.id, activeSid, text, j.started, appDataDir) : [];
      if (imgs.length) {
        j.images = imgs;
        const missing = imgs.filter((u) => !text.includes(u));
        if (missing.length) {
          const mdLinks = missing.map((u, idx) => `![生成图片 ${idx + 1}](${u})`).join('\n\n');
          text = text.trim() ? `${text.trim()}\n\n${mdLinks}` : mdLinks;
        }
      }
      j.result = redact(text); j.result_head = cut(j.result, 300);
      j.cost_usd = 0; j.turns = toolCalls + 1;
      j._resultOk = true;
      saveJobs(true);
    } catch (err) {
      if (j.status === 'running') {
        j._resultOk = false;
        const msgStr = String(err?.message || err || '');
        j.error = /auth|not signed in|unauthenticated|login/i.test(msgStr + ' ' + p.err)
          ? `${MACHINES[machine].name} 上 Gemini CLI (agy) 未登录：请在终端运行 agy 完成登录`
          : cut(redact(msgStr || '执行出错'), 300);
        saveJobs(true);
      }
    } finally {
      try { child.stdin.end(); } catch {}
      setTimeout(() => { try { process.kill(-child.pid, 'SIGTERM'); } catch {} }, 150);
    }
  })();

  return j;
}

function startJob({ machine, cwd, prompt, mode, model, resumeSid, preCreatedSid = null, desktopNative = false, prevMaxStep = -1, appDataDir = 'antigravity', device, ip, forcePaint = false }) {
  const m = MACHINES[machine];
  const isAgy = m.backend === 'agy';
  const wantPaint = forcePaint || PAINT_RE.test(prompt);
  const id = Date.now().toString(36) + crypto.randomBytes(3).toString('hex');
  const initialSid = preCreatedSid || resumeSid || null;
  const j = { id, machine, cwd, mode, model: model || MODEL, kind: forcePaint ? 'paint' : (resumeSid ? 'resume' : 'new'), resume_of: resumeSid || null, prompt_head: cut(redact(prompt), 80), status: 'running',
    sid: initialSid, started: Date.now(), finished: null, cost_usd: null, turns: null, result_head: null, result: null, error: null, device, images: [] };
  jobs.push(j); saveJobs(true);
  audit({ action: forcePaint ? 'gemini.paint' : (resumeSid ? 'claude.resume' : 'claude.new'), id, ip, device, machine, cwd, mode, sid: initialSid || undefined, prompt_head: cut(prompt, 80) });
  if (isAgy && m.local && desktopNative && initialSid) {
    return startDesktopNativeJob(j, { cwd, prompt, mode, sid: initialSid, prevMaxStep, isResume: !!resumeSid, wantPaint });
  }
  if (isAgy) {
    return startAgyAcpJob(j, { machine, cwd, prompt, mode, model: model || MODEL, sid: initialSid, appDataDir: m.local ? appDataDir : 'antigravity-cli', wantPaint });
  }
  const args = claudeArgs(mode, resumeSid, model || MODEL);
  const child = m.local
    ? spawn(m.bin, args, { cwd, env: localEnv(), detached: true, stdio: ['pipe', 'pipe', 'pipe'] })
    : spawn('/usr/bin/ssh', [...sshArgs(m.ssh), remoteCmd(m, cwd, args)], { detached: true, stdio: ['pipe', 'pipe', 'pipe'], env: { PATH: '/usr/bin:/bin', HOME } });
  j.pgid = child.pid;
  const p = { child, buf: '', err: '' };
  procs.set(id, p);
  if (child.stdin) {
    child.stdin.on('error', () => {});
    child.stdin.end(prompt);
  }
  child.stdout.on('data', (c) => {
    p.buf += c.toString('utf8');
    let i;
    while ((i = p.buf.indexOf('\n')) >= 0) {
      const line = p.buf.slice(0, i).trim(); p.buf = p.buf.slice(i + 1);
      if (!line) continue;
      if (line.startsWith('__GATE_PID__ ')) { j.remote_pid = Number(line.split(' ')[1]) || null; saveJobs(); continue; }
      let ev; try { ev = JSON.parse(line); } catch { continue; }
      if (ev.type === 'system' && ev.subtype === 'init' && ev.session_id && !j.sid) { j.sid = ev.session_id; saveJobs(); }
      if (ev.type === 'result') {
        const text = typeof ev.result === 'string' ? ev.result : '';
        j.result = redact(text); j.result_head = cut(j.result, 300);
        j.cost_usd = ev.total_cost_usd ?? null; j.turns = ev.num_turns ?? null;
        if (!j.sid && ev.session_id) j.sid = ev.session_id;
        j._resultOk = !ev.is_error && ev.subtype === 'success';
        if (!j._resultOk) j.error = /OAuth access token has expired|Not logged in|Invalid API key|authentication_error/i.test(text)
          ? `${MACHINES[machine].name} 上命令行 Claude 的登录失效了：在那台机器终端里运行 claude，输入 /login 重新登录（${cut(text, 120)}）`
          : cut(redact(text || ev.subtype || '执行出错'), 300);
        saveJobs();
      }
    }
  });
  child.stderr.on('data', (c) => { p.err = (p.err + c.toString('utf8')).slice(-4000); });
  p.timer = setTimeout(() => { if (j.status === 'running') { j.status = 'timeout'; j.error = '超过 40 分钟，已停止'; killJob(j, p); } }, TIMEOUT_MS);
  child.on('close', (code) => {
    clearTimeout(p.timer); procs.delete(id);
    if (j.status === 'running') {
      if (j._resultOk) j.status = 'done';
      else { j.status = 'failed'; j.error = j.error || cut(redact(p.err.trim().split('\n').slice(-3).join(' ')), 300) || `退出码 ${code}`; }
    }
    j.finished = Date.now(); delete j._resultOk; delete j.pgid;
    saveJobs(true);
    log('[claude]', id, machine, j.status, j.sid || '');
  });
  child.on('error', (e) => { j.error = `起不来：${e.message}`; });
  return j;
}
function killJob(j, p = procs.get(j.id)) {
  if (p?.desktopNative) {
    p.cancelled = true;
    clearTimeout(p.timer);
    clearTimeout(p.poll);
    procs.delete(j.id);
    return;
  }
  const m = MACHINES[j.machine];
  if (p?.acp && (p.sid || j.sid) && p.child?.stdin && !p.child.stdin.destroyed) {
    try { p.child.stdin.write(JSON.stringify({ jsonrpc: '2.0', method: 'session/cancel', params: { sessionId: p.sid || j.sid } }) + '\n'); } catch {}
  }
  if (m?.ssh && j.remote_pid) { remoteKill(m, j.remote_pid, 'TERM'); setTimeout(() => remoteKill(m, j.remote_pid, 'KILL'), 8000); }
  if (p?.child?.pid) {
    setTimeout(() => { try { process.kill(-p.child.pid, 'SIGTERM'); } catch {} }, p?.acp ? 250 : 0);
    setTimeout(() => { try { process.kill(-p.child.pid, 'SIGKILL'); } catch {} }, m?.ssh ? 12000 : 5000);
  }
}

let sessCache = { t: 0, data: null };

function walkJsonlFiles(dir, maxDepth = 4, out = []) {
  if (!dir || maxDepth < 0) return out;
  let ents = [];
  try { ents = fs.readdirSync(dir, { withFileTypes: true }); } catch { return out; }
  for (const e of ents) {
    if (e.name.startsWith('.') && e.name !== '.system_generated') continue;
    const fp = path.join(dir, e.name);
    if (e.isDirectory()) {
      walkJsonlFiles(fp, maxDepth - 1, out);
    } else if (e.isFile() && e.name.endsWith('.jsonl')) {
      try {
        const st = fs.statSync(fp);
        out.push({ fp, mtimeMs: st.mtimeMs, size: st.size });
      } catch {}
    }
  }
  return out;
}

function scanLocalCliSessions(limit = 40) {
  const hostName = os.hostname().split('.')[0] || '本机';
  const now = Date.now();
  const sessions = [];

  // 1) Antigravity 会话
  for (const bRoot of [path.join(HOME, '.gemini/antigravity/brain'), path.join(HOME, '.gemini/antigravity-cli/brain')]) {
    let dirs = [];
    try { dirs = fs.readdirSync(bRoot, { withFileTypes: true }); } catch { continue; }
    for (const d of dirs) {
      if (!d.isDirectory()) continue;
      const tf = path.join(bRoot, d.name, '.system_generated/logs/transcript.jsonl');
      let st;
      try { st = fs.statSync(tf); } catch { continue; }
      sessions.push({ fp: tf, sid: d.name, kind: 'agy', source: bRoot.includes('-cli') ? 'cli' : 'desktop', mtimeMs: st.mtimeMs, size: st.size });
    }
  }

  // 2) Claude Code 会话
  for (const item of walkJsonlFiles(path.join(HOME, '.claude/projects'), 3)) {
    sessions.push({ ...item, sid: path.basename(item.fp, '.jsonl'), kind: 'claude', source: 'cli' });
  }

  // 3) Codex CLI 会话
  for (const item of walkJsonlFiles(path.join(HOME, '.codex/sessions'), 4)) {
    sessions.push({ ...item, sid: path.basename(item.fp, '.jsonl'), kind: 'codex', source: 'cli' });
  }

  sessions.sort((a, b) => b.mtimeMs - a.mtimeMs);
  const picked = sessions.slice(0, limit);
  const out = [];
  let busy = 0, idle = 0;

  for (const it of picked) {
    let title = '';
    let cwd = PROJECTS_DIR;
    let model = it.kind === 'claude' ? 'claude-sonnet' : (it.kind === 'codex' ? 'gpt-5-codex' : MODEL);
    let previewRole = 'assistant';
    let previewText = '';
    try {
      const fd = fs.openSync(it.fp, 'r');
      const headBuf = Buffer.alloc(Math.min(it.size, 32768));
      const hn = fs.readSync(fd, headBuf, 0, headBuf.length, 0);
      fs.closeSync(fd);
      const lines = headBuf.subarray(0, hn).toString('utf8').split('\n');
      for (const ln of lines.slice(0, 60)) {
        if (!ln || ln.charCodeAt(0) !== 123) continue;
        let rec;
        try { rec = JSON.parse(ln); } catch { continue; }
        if (!rec || typeof rec !== 'object') continue;
        if (rec.cwd && typeof rec.cwd === 'string') cwd = rec.cwd;
        if (rec.payload?.cwd && typeof rec.payload.cwd === 'string') cwd = rec.payload.cwd;
        if (rec.model && typeof rec.model === 'string') model = rec.model;
        if (rec.message?.model && typeof rec.message.model === 'string') model = rec.message.model;
        if (rec.payload?.model && typeof rec.payload.model === 'string') model = rec.payload.model;
        if (!title) {
          const rawTxt = rec.content || rec.user_response || (typeof rec.message?.content === 'string' ? rec.message.content : '') || '';
          if (typeof rawTxt === 'string' && rawTxt.trim()) {
            const mTag = /@\[([^\]\r\n]+)\]/.exec(rawTxt);
            if (mTag) cwd = mTag[1];
            const clean = rawTxt.replace(/@\[[^\]\r\n]+\]\s*/g, '').replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim();
            if (clean) {
              title = clean.slice(0, 48);
              previewRole = 'user';
              previewText = clean.slice(0, 120);
            }
          }
        }
      }
    } catch {}
    const status = (now - it.mtimeMs) < 75e3 ? 'busy' : 'done';
    if (status === 'busy') busy++; else idle++;
    out.push({
      sid: it.sid,
      machine: 'local',
      title: redact(title || `${it.kind.toUpperCase()} 会话 ${it.sid.slice(0, 8)}`),
      cwd,
      source: it.source,
      status,
      lastActivity: Math.round(it.mtimeMs),
      model,
      archived: false,
      preview: { role: previewRole, text: redact(previewText) },
      size: it.size,
      _fp: it.fp,
      _kind: it.kind,
    });
  }

  return {
    sessions: out.map(({ _fp, _kind, ...pub }) => pub),
    _raw: out,
    machines: [{ id: 'local', name: hostName, online: true, busy, idle, total: out.length }],
    counts: { busy, idle, total: sessions.length },
  };
}

function readLocalCliSessionDetail(sid, limit = 60) {
  const scanned = scanLocalCliSessions(80);
  const hit = scanned._raw.find((s) => s.sid === sid);
  if (!hit || !hit._fp) return { session: null, messages: [] };
  const msgs = [];
  try {
    const raw = fs.readFileSync(hit._fp, 'utf8');
    for (const ln of raw.split('\n')) {
      if (!ln || ln.charCodeAt(0) !== 123) continue;
      let rec;
      try { rec = JSON.parse(ln); } catch { continue; }
      if (!rec || typeof rec !== 'object') continue;
      const t = Date.parse(rec.created_at || rec.timestamp || '') || hit.lastActivity;
      if (rec.type === 'USER_INPUT' || rec.type === 'user') {
        const txt = String(rec.content || rec.user_response || (typeof rec.message?.content === 'string' ? rec.message.content : '') || '').trim();
        if (txt) msgs.push({ id: `u_${msgs.length}`, t, role: 'user', text: redact(txt) });
      } else if (rec.type === 'PLANNER_RESPONSE' || rec.type === 'assistant') {
        const txt = String(rec.content || (typeof rec.message?.content === 'string' ? rec.message.content : '') || '').trim();
        if (txt) msgs.push({ id: `a_${msgs.length}`, t, role: 'assistant', text: redact(txt) });
      }
    }
  } catch {}
  const { _fp, _kind, ...pubSession } = hit;
  return { session: pubSession, messages: msgs.slice(-Math.max(10, Number(limit) || 60)) };
}

async function sessionsList(maxAge = 5000) {
  if (sessCache.data && Date.now() - sessCache.t < maxAge) return sessCache.data;
  if (await isServiceListening(CS, 3000)) {
    const r = await csGet('/api/sessions');
    const d = r.status === 200 ? upJson(r) : null;
    if (d) { sessCache = { t: Date.now(), data: d }; return d; }
  }
  const localData = scanLocalCliSessions(40);
  const pub = { sessions: localData.sessions, machines: localData.machines, counts: localData.counts };
  sessCache = { t: Date.now(), data: pub };
  return pub;
}
let projCache = { t: 0, data: null };
async function claudeProjects() {
  if (projCache.data && Date.now() - projCache.t < 60e3) return projCache.data;
  const d = await sessionsList(30e3).catch(() => null);
  const since = Date.now() - 30 * 86400e3;
  const best = new Map();
  for (const s of d?.sessions || []) {
    const machine = machineOf(s.machine);
    if (!machine || !available[machine] || !s.cwd || (s.lastActivity || 0) < since) continue;
    const cwd = String(s.cwd).replace(/\/+$/, '');
    if (!underRoot(cwd, MACHINES[machine].roots) || SKIP_DIR.test(cwd)) continue;
    const k = machine + '\0' + cwd;
    if (!best.has(k) || best.get(k).last < s.lastActivity) best.set(k, { machine, cwd, name: path.posix.basename(cwd) || cwd, last: Math.round(s.lastActivity) });
  }
  // 本机自动补充 PROJECTS_DIR 下最近活跃的真实项目目录
  if (available.local) {
    for (const root of MACHINES.local.roots) {
      if (root === HOME) continue;
      let ents = [];
      try { ents = fs.readdirSync(root, { withFileTypes: true }); } catch { continue; }
      const localDirs = [];
      for (const e of ents) {
        if (!e.isDirectory() || e.name.startsWith('.') || e.name.startsWith('_')) continue;
        const full = path.posix.join(root, e.name);
        try {
          const st = fs.statSync(full);
          localDirs.push({ cwd: full, name: e.name, last: Math.round(st.mtimeMs) });
        } catch {}
      }
      localDirs.sort((a, b) => b.last - a.last);
      for (const item of localDirs.slice(0, 50)) {
        const k = 'local\0' + item.cwd;
        if (!best.has(k)) best.set(k, { machine: 'local', ...item });
      }
    }
  }
  for (const [id, m] of Object.entries(MACHINES)) {
    if (m.local || !available[id] || !m.ssh) continue;
    const remoteRoots = (m.roots || []).map(q).join(' ');
    if (!remoteRoots) continue;
    const rRemote = await run('/usr/bin/ssh', [...sshArgs(m.ssh), `for base in ${remoteRoots}; do for d in "$base"/* "$base"; do [ -d "$d" ] && printf "%s\\n" "$d"; done; done`], 8000);
    const nowMs = Date.now();
    for (const line of rRemote.stdout.split('\n').map((s) => s.trim()).filter(Boolean)) {
      const k = id + '\0' + line;
      if (!best.has(k)) best.set(k, { machine: id, cwd: line, name: path.posix.basename(line) || line, last: nowMs });
    }
  }
  let list = [...best.values()];
  // 真实目录才列
  const keep = new Set();
  for (const [id, m] of Object.entries(MACHINES)) {
    const mine = list.filter((x) => x.machine === id);
    if (!mine.length) continue;
    if (m.local) { for (const x of mine) { try { if (fs.statSync(x.cwd).isDirectory()) keep.add(id + '\0' + x.cwd); } catch {} } continue; }
    const r = await run('/usr/bin/ssh', [...sshArgs(m.ssh), 'while IFS= read -r d; do [ -d "$d" ] && printf "%s\\n" "$d"; done <<\'__EOF__\'\n' + mine.map((x) => x.cwd).join('\n') + '\n__EOF__'], 20000);
    for (const line of r.stdout.split('\n')) if (line) keep.add(id + '\0' + line);
  }
  list = list.filter((x) => keep.has(x.machine + '\0' + x.cwd)).sort((a, b) => b.last - a.last);
  projCache = { t: Date.now(), data: { projects: list } };
  return projCache.data;
}

// ---------- Token 用量（内置零外部依赖 usage/usage_collect.py 原生扫描本机 Antigravity / Claude Code / Codex CLI） ----------
let usageRun = null;
function resolvePython3() {
  const cands = [
    findExecutable('python3', ['/opt/homebrew/bin/python3', '/usr/local/bin/python3', '/usr/bin/python3']),
    '/opt/homebrew/bin/python3',
    '/usr/local/bin/python3',
    '/usr/bin/python3',
  ].filter(Boolean);
  for (const cand of cands) {
    if (!isExecutableFile(cand)) continue;
    try {
      const ver = execFileSync(cand, ['-c', 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")'], { encoding: 'utf8', timeout: 3000 }).trim();
      const [maj, min] = ver.split('.').map(Number);
      if (maj > 3 || (maj === 3 && min >= 9)) return cand;
    } catch {}
  }
  return cands[0] || 'python3';
}

// ---------- 自动托管拉起 web-console/server.py 与实时本机兜底 JSON（消灭一切 :8880 502） ----------
let managedConsoleProc = null;
async function ensureManagedWebConsole() {
  if (process.env.AITOWN_NO_AUTO_CONSOLE === '1') return;
  if (await isPortOpen(TOWN, 350)) return;
  const consoleScript = path.resolve(DIR, '..', 'web-console', 'server.py');
  if (!fs.existsSync(consoleScript)) return;
  const py = resolvePython3();
  try {
    managedConsoleProc = spawn(py, [consoleScript, String(TOWN)], {
      cwd: path.dirname(consoleScript),
      env: {
        ...process.env,
        HOME,
        TOWN_PORT: String(TOWN),
        AITOWN_PROJECTS_DIR: PROJECTS_DIR,
      },
      stdio: ['ignore', 'ignore', 'pipe'],
    });
    managedConsoleProc.stderr?.on('data', () => {});
    managedConsoleProc.on('exit', (code) => {
      if (managedConsoleProc) log(`[console] 托管的 web-console 已退出 (${code ?? 0})`);
      managedConsoleProc = null;
      serviceListenCache.delete(TOWN);
    });
    log(`[console] 检测到 :${TOWN} 未监听，已自动拉起托管子进程 web-console/server.py (PID ${managedConsoleProc.pid})`);
  } catch (e) {
    log('[console] 自动拉起 web-console 失败:', e.message);
  }
}

function stopManagedWebConsole() {
  if (!managedConsoleProc) return;
  const proc = managedConsoleProc;
  managedConsoleProc = null;
  try { proc.kill('SIGTERM'); } catch {}
}

function buildLocalFallbackSnapshot() {
  const hostName = os.hostname().split('.')[0] || '本机';
  const cpus = os.cpus() || [];
  const cores = Math.max(1, cpus.length || 8);
  const chipModel = String(cpus[0]?.model || `${os.arch()} CPU`).trim();
  const cpuPct = Math.max(1, Math.min(100, Math.round((os.loadavg()[0] / cores) * 100)));
  const memTotalBytes = os.totalmem() || (16 * 1024 ** 3);
  const memFreeBytes = os.freemem() || 0;
  const memUsedGb = Math.round(((memTotalBytes - memFreeBytes) / (1024 ** 3)) * 10) / 10;
  const memTotGb = Math.max(1, Math.round(memTotalBytes / (1024 ** 3)));
  const memPct = Math.round((memUsedGb / memTotGb) * 1000) / 10;
  const spec = `${chipModel} · ${memTotGb} GB`;
  const localSess = scanLocalCliSessions(16);
  const busySess = localSess.counts.busy || 0;

  const fleetEntry = {
    id: 'local',
    name: hostName,
    role: `本机工作站 · ${spec}`,
    spec,
    kind: 'mac',
    online: true,
    busy: cpuPct >= 60 || busySess > 0,
    assignment: busySess > 0 ? `${busySess} 个活跃会话` : '本机在线运行中',
    stats: [
      { label: 'CPU', value: cpuPct, unit: '%', note: '实时负载', meter: cpuPct },
      { label: '内存', value: memUsedGb, unit: `/ ${memTotGb} GB`, note: '系统内存', meter: memPct },
      { label: 'GPU', value: 0, unit: '%', note: '图形核心', meter: 0 },
      { label: '活跃会话', value: busySess, unit: '', note: `共 ${localSess.counts.total} 个会话`, meter: null },
    ],
    ov: {
      cpu: cpuPct,
      mem: [memUsedGb, memTotGb],
      gpu: 0,
      vram: [memUsedGb, memTotGb],
      vram_unified: os.platform() === 'darwin',
    },
  };

  const nodes = [{
    id: 'local',
    name: hostName,
    code: 'MC',
    shortRole: `本机工作站 · ${spec}`,
    role: `本机工作站（${spec}）`,
    spec,
    kind: 'mac',
    local: true,
    img: '/v3/assets/mac-studio.webp',
    nas: 0,
    fans: [],
  }];

  return {
    fleetEntry,
    nodes,
    sessions: {
      counts: { busy: busySess, sessions24h: localSess.sessions.length, total: localSess.counts.total },
      updatedAt: Date.now(),
      sessions: localSess.sessions.map((s) => ({
        sid: s.sid,
        title: s.title,
        status: s.status === 'busy' ? 'busy' : 'idle',
        machine: 'local',
        machineName: hostName,
        project: path.basename(s.cwd || ''),
        lastActivity: s.lastActivity,
      })),
    },
  };
}

function handleTownFallback(req, res, p) {
  const snap = buildLocalFallbackSnapshot();
  const nowSec = Math.floor(Date.now() / 1000);
  if (p === '/api/live') {
    return sendJson(res, 200, { hw: {}, fleet: { local: snap.fleetEntry }, sessions: snap.sessions, time: nowSec });
  }
  if (p === '/api/fleet') {
    return sendJson(res, 200, { machines: [snap.fleetEntry], t: nowSec });
  }
  if (p === '/api/town' || p === '/api/world') {
    return sendJson(res, 200, {
      nodes: snap.nodes,
      inventory: { local: [] },
      fleet: { local: snap.fleetEntry },
      gpu: {},
      disks: { local: [] },
      projects: [],
      hot_loose: [],
      metabot: [],
      sessions: snap.sessions,
      bot_names: {},
      standby: [],
      collected: new Date().toISOString().slice(0, 19).replace('T', ' '),
      collect_seconds: 0.01,
      health: { issues: {}, latest: null, mtime: null },
      catalog: {},
      crew: [],
      machines: { local: { count: 0, on: 0, sick: 0, stale: false, standby: false, online: true } },
    });
  }
  if (p === '/api/projects') return sendJson(res, 200, { projects: [], generated: nowSec });
  if (p === '/api/capabilities') return sendJson(res, 200, { cards: [], generated: nowSec });
  if (p === '/api/tickets') return sendJson(res, 200, { tickets: [], stages: ['刚收到', '执行中', '没做成', '完成', '搁置'], categories: ['通用协作'], generated: nowSec });
  if (p === '/api/schedule') return sendJson(res, 200, { items: [], patrols: [], sleep: { status: '未配置外部健康数据源' }, generated: nowSec });
  if (p.startsWith('/api/hub/')) return sendJson(res, 200, buildBuiltinDispatchState(null));
  if (p === '/version') return sendJson(res, 200, { v: 1 });
  if (p === '/' || p === '/index.html') {
    ensureManagedWebConsole().catch(() => {});
    const html = `<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta http-equiv="refresh" content="2"><meta name="viewport" content="width=device-width,initial-scale=1"><title>SymHost Cockpit 启动中</title><style>body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;background:#f5f5f7;color:#1d1d1f;font-family:-apple-system,"Source Han Sans SC",sans-serif}.box{background:#fff;padding:32px 36px;border-radius:20px;box-shadow:0 10px 30px rgba(0,0,0,.06);text-align:center;max-width:420px}h1{font-size:20px;margin:0 0 8px}p{font-size:14px;color:#6e6e73;margin:0;line-height:1.6}</style></head><body><div class="box"><h1>正在启动 SymHost Cockpit 桌面总控台…</h1><p>正在初始化本机硬件算力与会话探针，页面将在 2 秒后自动进入总控台。</p></div></body></html>`;
    return sendBody(res, 200, Buffer.from(html, 'utf8'), 'text/html; charset=utf-8');
  }
  return sendJson(res, 404, { error: '未找到请求的资源' });
}

// ---------- 本地账号、节点开关与内置轻量派活队列（:8805 未启动时自动接管，启动后优先代理外部 :8805） ----------
const HIGH_RISK_DISPATCH_KINDS = new Set(['publish', 'delete', 'spend', 'live_service', 'high_risk']);
const DEFAULT_DISPATCH_KINDS = [
  { id: 'general', name: '通用任务', risk: 'auto', resource: 'local', note: '常规本地队列流转与自定义执行钩子', available: true, enabled: true },
  { id: 'research', name: '调研与报告', risk: 'auto', resource: 'local', note: '资料整理、架构分析与总结报告', available: true, enabled: true },
  { id: 'bug_hunt', name: '代码巡检', risk: 'auto', resource: 'local', note: '静态检查、缺陷排查与回归验证', available: true, enabled: true },
  { id: 'memory_review', name: '文档与索引整理', risk: 'auto', resource: 'local', note: '梳理工程文档与知识库索引', available: true, enabled: true },
  { id: 'publish', name: '公开发布', risk: 'approval', resource: 'local', note: '仅准备发布方案，需人工批准', available: true, enabled: true },
  { id: 'live_service', name: '变更在线服务', risk: 'approval', resource: 'local', note: '输出变更与回滚步骤，需人工批准', available: true, enabled: true },
  { id: 'delete', name: '清理与删除', risk: 'approval', resource: 'local', note: '仅列出待清理清单，绝不自动盲删', available: true, enabled: true },
  { id: 'spend', name: '预算与采购', risk: 'approval', resource: 'local', note: '仅核算清单与金额，绝不自动扣款', available: true, enabled: true },
];
const activeBuiltinRuns = new Map();

function localTodayDateStr() {
  const now = new Date();
  const y = now.getFullYear();
  const m = String(now.getMonth() + 1).padStart(2, '0');
  const d = String(now.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

function loadConfiguredHostsForDispatch() {
  const candidates = [
    process.env.AITOWN_HOSTS_CONFIG ? path.resolve(process.env.AITOWN_HOSTS_CONFIG) : '',
    path.resolve(DIR, '..', 'config', 'hosts.json'),
    path.resolve(DIR, '..', 'web-console', 'hosts.json'),
  ].filter(Boolean);
  for (const fp of candidates) {
    const cfg = readJson(fp, null);
    if (cfg && typeof cfg === 'object' && Array.isArray(cfg.hosts) && cfg.hosts.length > 0) {
      const list = cfg.hosts
        .filter((h) => h && typeof h === 'object' && h.id)
        .map((h) => ({
          id: String(h.id),
          name: String(h.name || h.id),
          note: String(h.shortRole || h.spec || h.role || (h.local ? '本机工作站' : '集群节点')),
          enabled: true,
          connected: true,
          online: true,
        }));
      if (list.length > 0) return list;
    }
  }
  return null;
}

function loadLocalAccountsState() {
  const hostName = os.hostname().split('.')[0] || '本机';
  const saved = readJson(ACCOUNTS_FILE, null);
  const base = (saved && typeof saved === 'object') ? saved : {};
  const accounts = Array.isArray(base.accounts) && base.accounts.length ? base.accounts : [
    { id: 'primary', label: '主力订阅账号', plan: '订阅配额', enabled: true, current: true },
  ];

  const savedMachines = Array.isArray(base.machines) ? base.machines : [];
  const savedMachineMap = new Map(savedMachines.filter((m) => m && m.id).map((m) => [String(m.id), m]));
  const cfgHosts = loadConfiguredHostsForDispatch();
  let machines;
  if (cfgHosts && cfgHosts.length > 0) {
    const seen = new Set();
    machines = cfgHosts.map((m) => {
      seen.add(m.id);
      const prev = savedMachineMap.get(m.id);
      return prev ? { ...m, ...prev, id: m.id, name: prev.name || m.name, note: prev.note || m.note, enabled: Boolean(prev.enabled) } : m;
    });
    for (const prev of savedMachines) {
      if (prev && prev.id && !seen.has(String(prev.id))) {
        machines.push({ connected: true, online: true, enabled: true, ...prev, id: String(prev.id) });
      }
    }
  } else if (savedMachines.length > 0) {
    machines = savedMachines;
  } else {
    machines = [{ id: 'local', name: hostName, note: '本机工作站', enabled: true, connected: true, online: true }];
  }

  const savedKinds = Array.isArray(base.kinds) ? base.kinds : [];
  const savedKindMap = new Map(savedKinds.filter((k) => k && k.id).map((k) => [String(k.id), k]));
  const seenKinds = new Set();
  const kinds = DEFAULT_DISPATCH_KINDS.map((k) => {
    seenKinds.add(k.id);
    const prev = savedKindMap.get(k.id);
    return prev ? { ...k, ...prev, id: k.id, risk: k.risk, enabled: prev.enabled !== undefined ? Boolean(prev.enabled) : k.enabled } : { ...k };
  });
  for (const prev of savedKinds) {
    if (prev && prev.id && !seenKinds.has(String(prev.id))) {
      kinds.push({ available: true, enabled: true, risk: 'auto', resource: 'local', note: '', ...prev, id: String(prev.id) });
    }
  }

  return { paused: Boolean(base.paused), accounts, machines, kinds };
}

function saveLocalAccountsState(st) {
  try { writeJson(ACCOUNTS_FILE, st); } catch {}
}

function loadDispatchQueueState() {
  const todayStr = localTodayDateStr();
  const raw = readJson(DISPATCH_QUEUE_FILE, null);
  const base = (raw && typeof raw === 'object') ? raw : {};
  const nextId = Number.isInteger(base.next_id) && base.next_id >= 1 ? base.next_id : 1;
  const jobs = Array.isArray(base.jobs) ? base.jobs : [];
  const running = Array.isArray(base.running) ? base.running : [];
  const reports = (base.reports && typeof base.reports === 'object' && !Array.isArray(base.reports)) ? base.reports : {};
  const rawToday = (base.today && typeof base.today === 'object') ? base.today : {};
  const today = rawToday.date === todayStr
    ? {
        date: todayStr,
        dispatched: Number(rawToday.dispatched || 0),
        done: Number(rawToday.done || 0),
        cost: Number(rawToday.cost || 0),
      }
    : { date: todayStr, dispatched: 0, done: 0, cost: 0 };
  return { next_id: nextId, jobs, running, reports, today };
}

function saveDispatchQueueState(q) {
  try {
    const entries = Object.entries(q.reports || {});
    if (entries.length > 120) {
      entries.sort((a, b) => String(b[1]?.finished_at || b[1]?.started_at || '').localeCompare(String(a[1]?.finished_at || a[1]?.started_at || '')));
      q.reports = Object.fromEntries(entries.slice(0, 100));
    }
    writeJson(DISPATCH_QUEUE_FILE, q);
  } catch (e) {
    log('[dispatch] 写入内置调度队列状态失败:', e.message);
  }
}

function listRecentDispatchReports(reportsMap, limit = 20) {
  return Object.values(reportsMap || {})
    .filter((r) => r && typeof r === 'object' && r.run_id)
    .sort((a, b) => String(b.finished_at || b.started_at || '').localeCompare(String(a.finished_at || a.started_at || '')))
    .slice(0, limit)
    .map((r) => ({
      run_id: String(r.run_id),
      title: String(r.title || ''),
      kind: String(r.kind || 'general'),
      kind_name: String(r.kind_name || r.kind || '通用任务'),
      machine: String(r.machine || 'local'),
      machine_name: String(r.machine_name || r.machine || '本机'),
      status: String(r.status || 'done'),
      finished_at: r.finished_at || r.started_at || new Date().toISOString(),
      duration_s: Number(r.duration_s || 0),
      cost_usd: Number(r.cost_usd || 0),
      error: r.error || null,
    }));
}

function buildBuiltinDispatchPublicStatus() {
  const locSt = loadLocalAccountsState();
  const q = loadDispatchQueueState();
  const queuedCnt = q.jobs.filter((j) => j.status === 'queued').length;
  const apprCnt = q.jobs.filter((j) => j.status === 'awaiting_approval').length;
  const hubState = locSt.paused ? 'paused' : 'running';
  const headline = locSt.paused
    ? '内置派活队列已暂停'
    : (q.running.length > 0 ? `正在执行 ${q.running.length} 项任务` : (queuedCnt > 0 ? `${queuedCnt} 项任务排队待派发` : '内置派活队列就绪'));
  return {
    version: 1,
    updated_at: new Date().toISOString(),
    paused: locSt.paused,
    hub_state: hubState,
    hub_mode: 'built_in',
    headline,
    machines: locSt.machines,
    accounts: locSt.accounts,
    running: q.running,
    queue: { queued: queuedCnt, awaiting_approval: apprCnt },
    today: { dispatched: q.today.dispatched, done: q.today.done, cost: q.today.cost },
  };
}

function buildBuiltinDispatchState(liveQ) {
  const locSt = loadLocalAccountsState();
  const q = loadDispatchQueueState();
  const hubState = locSt.paused ? 'paused' : 'running';
  const queuedCnt = q.jobs.filter((j) => j.status === 'queued').length;
  const apprCnt = q.jobs.filter((j) => j.status === 'awaiting_approval').length;
  let headline;
  if (locSt.paused) {
    headline = '内置派活队列已暂停';
  } else if (q.running.length > 0) {
    headline = `内置队列正在执行 ${q.running.length} 项任务`;
  } else if (apprCnt > 0) {
    headline = `${apprCnt} 项高风险任务等待人工批准`;
  } else if (queuedCnt > 0) {
    headline = `${queuedCnt} 项任务在内置队列中待派发`;
  } else {
    headline = liveQ ? '本机订阅配额实时直连中 · 内置派活队列就绪' : '内置派活队列就绪（监听 :' + HUB + ' 可无缝切换外部跨机调度器）';
  }
  return {
    paused: locSt.paused,
    hub_state: hubState,
    hub_mode: 'built_in',
    headline,
    alert: null,
    limits: { near: 85, bad: 97 },
    today: { date: q.today.date, dispatched: q.today.dispatched, done: q.today.done, cost: q.today.cost },
    pacing: { target: 90, text: locSt.paused ? '当前已暂停自动派发' : '内置轻量持久化队列运行中' },
    jobs: q.jobs,
    running: q.running.map((r) => ({ ...r, id: r.id || r.run_id, run_id: r.run_id || r.id })),
    reports: listRecentDispatchReports(q.reports, 20),
    accounts: locSt.accounts,
    machines: locSt.machines,
    kinds: locSt.kinds,
    usage: {
      target: 90,
      accounts: locSt.accounts,
      tokens: { generated_at: new Date().toISOString(), days: [] },
    },
  };
}

function dispatchBuiltinJobById(rawId) {
  const locSt = loadLocalAccountsState();
  const q = loadDispatchQueueState();
  const idx = q.jobs.findIndex((j) => String(j.id) === String(rawId));
  if (idx < 0) return { status: 404, data: { ok: false, error: '未找到该排队任务' } };
  const job = q.jobs[idx];
  if ((job.risk === 'approval' || job.status === 'awaiting_approval') && !job.approved) {
    return { status: 400, data: { ok: false, error: '该高风险任务尚未批准，请先调用 approve 确认' } };
  }

  q.jobs.splice(idx, 1);
  const runId = `run-${job.id}-${Date.now().toString(36)}`;
  const nowIso = new Date().toISOString();
  const targetMachine = (locSt.machines || []).find((m) => String(m.id) === String(job.target))
    || (locSt.machines || [])[0]
    || { id: 'local', name: os.hostname().split('.')[0] || '本机' };
  q.today.dispatched = Number(q.today.dispatched || 0) + 1;

  const runnerCmd = String(process.env.DISPATCH_RUNNER_CMD || CONF.dispatch_runner_cmd || '').trim();
  // 安全铁律：高风险任务或未显式配置 DISPATCH_RUNNER_CMD 时，仅做安全的本地状态流转与回执记录，绝不盲跑高危 Shell
  if (!runnerCmd || job.risk === 'approval') {
    q.today.done = Number(q.today.done || 0) + 1;
    const modeDesc = job.risk === 'approval'
      ? '高风险审批保护模式（仅记录批准状态与准备回执，不自动执行高危 Shell）'
      : `内置安全队列回执模式（可通过 DISPATCH_RUNNER_CMD 或接入 :${HUB} 外部调度器扩展自定义执行器）`;
    const reportText = [
      `# 调度执行回执 · ${job.title}`,
      '',
      `- 运行编号：\`${runId}\``,
      `- 任务编号：\`${job.id}\``,
      `- 任务类型：${job.kind_name || job.kind} (\`${job.kind}\`)`,
      `- 目标节点：${targetMachine.name} (\`${targetMachine.id}\`)`,
      `- 创建时间：${job.created_at}`,
      job.approved_at ? `- 批准时间：${job.approved_at}` : '',
      `- 完成时间：${nowIso}`,
      `- 执行模式：${modeDesc}`,
      '',
      '## 任务说明',
      '',
      job.prompt ? String(job.prompt) : '（无附加提示词）',
    ].filter(Boolean).join('\n');

    q.reports[runId] = {
      run_id: runId,
      job_id: job.id,
      title: job.title,
      kind: job.kind,
      kind_name: job.kind_name || job.kind,
      machine: targetMachine.id,
      machine_name: targetMachine.name,
      status: 'done',
      started_at: nowIso,
      finished_at: nowIso,
      duration_s: 0.1,
      cost_usd: 0,
      error: null,
      text: reportText,
      images: [],
    };
    saveDispatchQueueState(q);
    return {
      status: 200,
      data: {
        ok: true,
        id: job.id,
        run_id: runId,
        status: 'done',
        message: job.risk === 'approval' ? '已记录高风险任务批准回执' : '已由内置队列派发并生成回执报告',
      },
    };
  }

  const startMs = Date.now();
  const runEntry = {
    id: runId,
    run_id: runId,
    job_id: job.id,
    title: job.title,
    kind: job.kind,
    kind_name: job.kind_name || job.kind,
    machine: targetMachine.id,
    machine_name: targetMachine.name,
    account: locSt.accounts[0]?.label || '主力订阅账号',
    account_label: locSt.accounts[0]?.label || '主力订阅账号',
    status: 'running',
    started_at: nowIso,
  };
  q.running.unshift(runEntry);
  q.reports[runId] = {
    run_id: runId,
    job_id: job.id,
    title: job.title,
    kind: job.kind,
    kind_name: job.kind_name || job.kind,
    machine: targetMachine.id,
    machine_name: targetMachine.name,
    status: 'running',
    started_at: nowIso,
    finished_at: null,
    duration_s: 0,
    cost_usd: 0,
    error: null,
    text: `# 任务运行中 · ${job.title}\n\n正在通过自定义 \`DISPATCH_RUNNER_CMD\` 执行（运行编号 \`${runId}\`）…`,
    images: [],
  };
  saveDispatchQueueState(q);

  try {
    const child = spawn('/bin/sh', ['-c', runnerCmd], {
      cwd: fs.existsSync(PROJECTS_DIR) ? PROJECTS_DIR : HOME,
      env: {
        ...process.env,
        SYMHOST_JOB_ID: String(job.id),
        SYMHOST_RUN_ID: runId,
        SYMHOST_JOB_TITLE: String(job.title || ''),
        SYMHOST_JOB_KIND: String(job.kind || 'general'),
        SYMHOST_JOB_TARGET: String(job.target || 'local'),
      },
      stdio: ['pipe', 'pipe', 'pipe'],
    });
    activeBuiltinRuns.set(runId, child);
    try {
      child.stdin.write(JSON.stringify({ id: job.id, run_id: runId, title: job.title, kind: job.kind, prompt: job.prompt, target: job.target }));
      child.stdin.end();
    } catch {}
    let outBuf = '';
    const appendChunk = (chunk) => {
      if (outBuf.length < 65536) outBuf += chunk.toString('utf8').slice(0, 65536 - outBuf.length);
    };
    child.stdout?.on('data', appendChunk);
    child.stderr?.on('data', appendChunk);
    child.on('close', (code, sig) => {
      activeBuiltinRuns.delete(runId);
      const qEnd = loadDispatchQueueState();
      const rIdx = qEnd.running.findIndex((r) => String(r.run_id || r.id) === runId);
      if (rIdx >= 0) qEnd.running.splice(rIdx, 1);
      if (qEnd.reports[runId]?.status === 'stopped') {
        saveDispatchQueueState(qEnd);
        return;
      }
      const dur = Math.max(0.1, Math.round(((Date.now() - startMs) / 1000) * 10) / 10);
      const ok = code === 0;
      if (ok) qEnd.today.done = Number(qEnd.today.done || 0) + 1;
      const cleanOut = redact(outBuf.trim() || (ok ? '（执行完毕，无标准输出）' : `（进程退出码 ${code ?? sig ?? 'unknown'}）`));
      qEnd.reports[runId] = {
        ...(qEnd.reports[runId] || {}),
        run_id: runId,
        job_id: job.id,
        title: job.title,
        kind: job.kind,
        kind_name: job.kind_name || job.kind,
        machine: targetMachine.id,
        machine_name: targetMachine.name,
        status: ok ? 'done' : 'failed',
        started_at: nowIso,
        finished_at: new Date().toISOString(),
        duration_s: dur,
        cost_usd: 0,
        error: ok ? null : `执行器退出码 ${code ?? sig ?? 1}`,
        text: `# 调度执行报告 · ${job.title}\n\n- 运行编号：\`${runId}\`\n- 目标节点：${targetMachine.name}\n- 用时：${dur}s\n\n## 输出日志\n\n\`\`\`text\n${cleanOut}\n\`\`\``,
        images: [],
      };
      saveDispatchQueueState(qEnd);
    });
  } catch (e) {
    activeBuiltinRuns.delete(runId);
    const qErr = loadDispatchQueueState();
    qErr.running = qErr.running.filter((r) => String(r.run_id || r.id) !== runId);
    qErr.reports[runId] = {
      ...(qErr.reports[runId] || {}),
      status: 'failed',
      finished_at: new Date().toISOString(),
      duration_s: 0.1,
      error: e.message,
      text: `# 调度启动失败 · ${job.title}\n\n错误信息：${redact(e.message)}`,
    };
    saveDispatchQueueState(qErr);
  }

  return {
    status: 200,
    data: { ok: true, id: job.id, run_id: runId, status: 'running', message: '已交由自定义执行器后台运行' },
  };
}

function enqueueBuiltinDispatchJob(b) {
  const locSt = loadLocalAccountsState();
  const q = loadDispatchQueueState();
  const kindId = String(b.kind || 'general').trim() || 'general';
  const kindObj = locSt.kinds.find((k) => String(k.id) === kindId);
  const isHighRisk = Boolean(
    b.require_approval === true
    || b.risk === 'approval'
    || kindObj?.risk === 'approval'
    || HIGH_RISK_DISPATCH_KINDS.has(kindId)
  );
  const risk = isHighRisk ? 'approval' : 'auto';
  const isAuto = !isHighRisk;
  const rawTitle = String(b.title || '').trim();
  const rawPrompt = String(b.prompt || '');
  const id = q.next_id++;
  const title = rawTitle || (rawPrompt.trim() ? cut(rawPrompt.trim(), 48) : `派活任务 #${id}`);
  const target = String(b.target || 'local').trim() || 'local';
  const createdAt = new Date().toISOString();
  const job = {
    id,
    title,
    kind: kindId,
    kind_name: kindObj?.name || kindId,
    risk,
    prompt: rawPrompt,
    target,
    status: isAuto ? 'queued' : 'awaiting_approval',
    approved: false,
    run_id: null,
    created_at: createdAt,
  };
  q.jobs.push(job);
  saveDispatchQueueState(q);

  if (b.dispatch_now === true) {
    if (isAuto) {
      const dr = dispatchBuiltinJobById(id);
      const ok = dr.status === 200;
      return {
        status: 200,
        data: {
          ok: true,
          id,
          status: dr.data?.status || job.status,
          dispatched: ok,
          run_id: dr.data?.run_id || null,
          message: ok ? `已入队并派出（${dr.data?.run_id}）` : `已入队，但暂未派出：${dr.data?.error || dr.status}`,
        },
      };
    }
    return {
      status: 200,
      data: {
        ok: true,
        id,
        status: 'awaiting_approval',
        dispatched: false,
        run_id: null,
        message: '已加入待审批队列（这类高风险任务需你批准后才可派发）',
      },
    };
  }

  return {
    status: 200,
    data: {
      ok: true,
      id,
      status: job.status,
      dispatched: false,
      run_id: null,
      message: isAuto ? '已加入内置派活队列' : '已加入待审批队列，等待人工确认',
    },
  };
}

function mutateBuiltinDispatchJob(rawId, action) {
  const q = loadDispatchQueueState();
  const idx = q.jobs.findIndex((j) => String(j.id) === String(rawId));
  if (idx < 0) return { status: 404, data: { ok: false, error: '未找到该队列任务' } };
  const job = q.jobs[idx];
  if (action === 'approve') {
    job.approved = true;
    job.approved_at = new Date().toISOString();
    if (job.status === 'awaiting_approval') job.status = 'queued';
    saveDispatchQueueState(q);
    return {
      status: 200,
      data: { ok: true, id: job.id, status: job.status, approved: true, message: '已记录批准状态（安全模式不盲跑高危命令，可按需派发回执）' },
    };
  }
  if (action === 'reject') {
    q.jobs.splice(idx, 1);
    saveDispatchQueueState(q);
    return { status: 200, data: { ok: true, id: job.id, status: 'rejected', message: '已驳回并移出派活队列' } };
  }
  if (action === 'remove') {
    q.jobs.splice(idx, 1);
    saveDispatchQueueState(q);
    return { status: 200, data: { ok: true, id: job.id, status: 'removed', message: '已从派活队列移除' } };
  }
  return { status: 400, data: { ok: false, error: '未知队列操作' } };
}

function stopBuiltinDispatchRun(runId) {
  const proc = activeBuiltinRuns.get(runId);
  if (proc) {
    activeBuiltinRuns.delete(runId);
    try { proc.kill('SIGTERM'); } catch {}
  }
  const q = loadDispatchQueueState();
  const nowIso = new Date().toISOString();
  const idx = q.running.findIndex((r) => String(r.run_id || r.id) === String(runId));
  if (idx >= 0) {
    const item = q.running.splice(idx, 1)[0];
    q.reports[runId] = {
      ...(q.reports[runId] || {}),
      run_id: runId,
      job_id: item.job_id || null,
      title: item.title || runId,
      kind: item.kind || 'general',
      kind_name: item.kind_name || item.kind || '通用任务',
      machine: item.machine || 'local',
      machine_name: item.machine_name || '本机',
      status: 'stopped',
      started_at: item.started_at || nowIso,
      finished_at: nowIso,
      duration_s: 0.1,
      cost_usd: 0,
      error: '已手动停止',
      text: `# 任务已停止 · ${item.title || runId}\n\n已于 ${nowIso} 收到停止指令并终止运行。`,
      images: [],
    };
    saveDispatchQueueState(q);
    return { status: 200, data: { ok: true, run_id: runId, status: 'stopped', message: '已停止该运行任务' } };
  }
  if (q.reports[runId]) {
    return { status: 200, data: { ok: true, run_id: runId, status: q.reports[runId].status, message: '该任务已结束' } };
  }
  return { status: 200, data: { ok: true, run_id: runId, status: 'stopped', message: '未发现活跃运行实例，已确认停止状态' } };
}

function drainBuiltinDispatchQueue() {
  const q = loadDispatchQueueState();
  const cleared = q.jobs.length;
  q.jobs = [];
  saveDispatchQueueState(q);
  return { status: 200, data: { ok: true, cleared, message: cleared > 0 ? `已排空 ${cleared} 项待派发任务` : '当前队列已为空' } };
}

// ---------- 内置零外部依赖本地视频时间轴审片仓（默认扫描 ~/Movies/AITownReview） ----------
const LOCAL_FF_DB_NAME = '.aitown-review.json';
const LOCAL_FF_ATT_DIR_NAME = '.aitown-attachments';

function localFFSign(purpose, token, subId) {
  const secret = resolveActivePassword().pw || 'aitown-local-review';
  return crypto.createHmac('sha256', secret).update(`local_ff:${purpose}:${token}:${subId}`).digest('hex').slice(0, 28);
}

function verifyLocalFFSign(purpose, token, subId, sig) {
  if (!sig || typeof sig !== 'string') return false;
  const expected = localFFSign(purpose, token, subId);
  if (expected.length !== sig.length) return false;
  return crypto.timingSafeEqual(Buffer.from(expected), Buffer.from(sig));
}

function loadLocalReviewDB() {
  const dbFp = path.join(REVIEW_DIR, LOCAL_FF_DB_NAME);
  const d = readJson(dbFp, null);
  return (d && typeof d === 'object' && d.projects && typeof d.projects === 'object') ? d : { projects: {}, attachments: {} };
}

function saveLocalReviewDB(db) {
  try {
    fs.mkdirSync(REVIEW_DIR, { recursive: true });
    writeJson(path.join(REVIEW_DIR, LOCAL_FF_DB_NAME), db);
  } catch (e) {
    log('[review] 写入本地审片元数据失败:', e.message);
  }
}

function parseVersionNumFromName(fname, fallbackIdx) {
  const m = /(?:^|[_\-\s.])v(\d{1,3})(?:[_\-\s.]|\.[a-z0-9]+$)/i.exec(fname);
  return m ? Math.max(1, parseInt(m[1], 10)) : (fallbackIdx + 1);
}

async function scanLocalReviewProjects() {
  if (!fs.existsSync(REVIEW_DIR)) return [];
  let ents = [];
  try { ents = fs.readdirSync(REVIEW_DIR, { withFileTypes: true }); } catch { return []; }
  const db = loadLocalReviewDB();
  const rawGroups = [];

  for (const e of ents) {
    if (e.name.startsWith('.')) continue;
    const full = path.join(REVIEW_DIR, e.name);
    if (e.isFile() && /\.(?:mp4|mov|m4v)$/i.test(e.name)) {
      let st;
      try { st = fs.statSync(full); } catch { continue; }
      const title = e.name.replace(/\.(?:mp4|mov|m4v)$/i, '');
      const shareToken = 'loc_' + sha(`file:${e.name}`).slice(0, 14);
      rawGroups.push({
        shareToken,
        title,
        updatedMs: st.mtimeMs,
        files: [{ name: e.name, full, st, explicitVer: 1 }],
      });
    } else if (e.isDirectory()) {
      let subEnts = [];
      try { subEnts = fs.readdirSync(full, { withFileTypes: true }); } catch { continue; }
      const vids = [];
      let maxMtime = 0;
      for (const se of subEnts) {
        if (se.name.startsWith('.') || !se.isFile() || !/\.(?:mp4|mov|m4v)$/i.test(se.name)) continue;
        const vFull = path.join(full, se.name);
        try {
          const st = fs.statSync(vFull);
          maxMtime = Math.max(maxMtime, st.mtimeMs);
          vids.push({ name: se.name, full: vFull, st });
        } catch {}
      }
      if (!vids.length) continue;
      vids.sort((a, b) => {
        const va = parseVersionNumFromName(a.name, 0);
        const vb = parseVersionNumFromName(b.name, 0);
        if (va !== vb) return va - vb;
        return a.st.mtimeMs - b.st.mtimeMs;
      });
      const shareToken = 'loc_' + sha(`dir:${e.name}`).slice(0, 14);
      rawGroups.push({
        shareToken,
        title: e.name,
        updatedMs: maxMtime,
        files: vids.map((v, idx) => ({ ...v, explicitVer: parseVersionNumFromName(v.name, idx) })),
      });
    }
  }

  rawGroups.sort((a, b) => b.updatedMs - a.updatedMs);
  const out = [];

  for (const g of rawGroups) {
    const rec = db.projects[g.shareToken] || {};
    const rawComments = Array.isArray(rec.comments) ? rec.comments : [];
    const versions = [];
    for (let i = 0; i < g.files.length; i++) {
      const vf = g.files[i];
      const num = g.files.length === 1 ? vf.explicitVer : (i + 1);
      const vid = 'ver_' + sha(`${g.shareToken}:${vf.name}`).slice(0, 12);
      const meta = await probeVideoMetaAsync(vf.full, vf.st);
      const isDef = (i === g.files.length - 1);
      const vSig = localFFSign('media', g.shareToken, vid);
      versions.push({
        id: vid,
        label: `V${num}`,
        num,
        status: 'ready',
        duration: meta.duration || 0,
        width: meta.width || 1920,
        height: meta.height || 1080,
        fps: 25,
        file_size: vf.st.size,
        mp4_url: `/ff-local/video/${g.shareToken}/${vid}.mp4?sig=${vSig}`,
        proxy_mp4_url: '',
        proxy_width: 0,
        proxy_height: 0,
        proxy_file_size: 0,
        poster_url: `/ff-local/poster/${g.shareToken}/${vid}.jpg?sig=${vSig}`,
        is_default: isDef,
        sort_order: i,
        created_at: new Date(vf.st.mtimeMs).toISOString(),
        _filePath: vf.full,
        _st: vf.st,
      });
    }
    const latest = versions[versions.length - 1];
    const comments = rawComments.map((c) => {
      const atts = (Array.isArray(c.attachment_ids) ? c.attachment_ids : [])
        .map((aid) => db.attachments?.[aid])
        .filter(Boolean)
        .map((a) => {
          const aSig = localFFSign('att', g.shareToken, a.id);
          const signedUrl = `/ff-local/att/${g.shareToken}/${a.id}?sig=${aSig}`;
          return { ...a, url: signedUrl, thumb_url: signedUrl };
        });
      return {
        id: c.id,
        version_id: c.version_id || latest.id,
        author: c.author || '审片员',
        timecode_sec: Number(c.timecode_sec) || 0,
        body: c.body || '',
        attachments: atts,
        resolved: Boolean(c.resolved),
        created_at: c.created_at || new Date().toISOString(),
      };
    });
    const latestComments = comments.filter((c) => !c.version_id || c.version_id === latest.id);
    const project = {
      id: g.shareToken,
      title: g.title,
      client_name: '本地审片仓',
      share_token: g.shareToken,
      status: rec.status === 'approved' ? 'approved' : 'reviewing',
      allow_download: true,
      latest_version: latest.label,
      latest_version_id: latest.id,
      latest_duration: latest.duration,
      latest_file_size: latest.file_size,
      poster_url: latest.poster_url,
      version_count: versions.length,
      uploading_version: '',
      open_comment_count: latestComments.filter((c) => !c.resolved).length,
      total_comment_count: latestComments.length,
      all_open_comment_count: comments.filter((c) => !c.resolved).length,
      all_total_comment_count: comments.length,
      updated_at: new Date(g.updatedMs).toISOString(),
    };
    out.push({ project, versions, comments });
  }
  return out;
}

function formatPremiereTimecode(secInput, fps = 25) {
  const sec = Math.max(0, Number(secInput) || 0);
  const totalFrames = Math.round(sec * fps);
  const ff = totalFrames % fps;
  const totalSec = Math.floor(totalFrames / fps);
  const ss = totalSec % 60;
  const mm = Math.floor(totalSec / 60) % 60;
  const hh = Math.floor(totalSec / 3600);
  const p2 = (n) => String(n).padStart(2, '0');
  return `${p2(hh)}:${p2(mm)}:${p2(ss)}:${p2(ff)}`;
}

function buildPremiereMarkersCsv(projectTitle, versionLabel, comments, fps = 25) {
  const csvEsc = (v) => `"${String(v ?? '').replace(/"/g, '""').replace(/\r?\n/g, ' ')}"`;
  const lines = [
    ['Marker Name', 'Description', 'In', 'Out', 'Duration', 'Marker Type'].map(csvEsc).join(','),
  ];
  comments.forEach((c, idx) => {
    const tc = formatPremiereTimecode(c.timecode_sec, fps);
    const name = `${versionLabel} #${idx + 1} ${c.author || '审片'}`;
    const desc = `${c.resolved ? '[已解决] ' : ''}${c.body || ''}`;
    lines.push([name, desc, tc, tc, '00:00:00:00', 'Comment'].map(csvEsc).join(','));
  });
  return '\uFEFF' + lines.join('\r\n') + '\r\n';
}

const FALLBACK_POSTER_SVG = Buffer.from(
  '<svg xmlns="http://www.w3.org/2000/svg" width="640" height="360" viewBox="0 0 640 360">' +
  '<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0%" stop-color="#1c1c24"/><stop offset="100%" stop-color="#0e0e12"/></linearGradient></defs>' +
  '<rect width="640" height="360" fill="url(#g)"/>' +
  '<circle cx="320" cy="180" r="36" fill="rgba(255,255,255,0.14)"/>' +
  '<polygon points="310,162 310,198 340,180" fill="rgba(255,255,255,0.82)"/>' +
  '</svg>',
  'utf8'
);
function refreshUsage(days = 93) {
  if (usageRun) return { started: false, reason: '已经在刷新', promise: usageRun };
  const t0 = Date.now();
  const py = resolvePython3();
  const script = path.join(DIR, 'usage', 'usage_collect.py');
  usageRun = run(py, [script, '--days', String(days), '--out', USAGE_FILE, '--quiet'], 2 * 60e3).then((r) => {
    log('[usage] 本机 Token 扫描结束', r.code, `${((Date.now() - t0) / 1000).toFixed(2)}s`);
    return r.code === 0;
  }).finally(() => { usageRun = null; });
  return { started: true, promise: usageRun };
}
setTimeout(() => { refreshUsage(31); }, 300).unref();

// ---------- 首页小卡片 ----------
let townCache = { t: 0, issues: null, machines: null };
async function overview() {
  const errors = [];
  const pTown = (async () => {
    if (Date.now() - townCache.t < 30e3 && townCache.machines) return townCache;
    if (!(await isServiceListening(TOWN, 2000))) {
      const snap = buildLocalFallbackSnapshot();
      townCache = { t: Date.now(), issues: [], machines: { local: { count: 0, on: 0, sick: 0, online: true } } };
      return townCache;
    }
    const r = await upstream(TOWN, 'GET', '/api/town', { timeout: 20000 });
    const d = r.status === 200 ? upJson(r) : null;
    if (!d || d.loading) return townCache;
    const issues = Object.values(d.health?.issues || {}).map((x) => ({ key: x.key, level: x.level, group: x.group, name: x.name, detail: x.detail, since: x.since }));
    townCache = { t: Date.now(), issues, machines: d.machines || null };
    return townCache;
  })();
  const pLive = (async () => {
    if (!(await isServiceListening(TOWN, 2000))) {
      const snap = buildLocalFallbackSnapshot();
      return { fleet: { local: snap.fleetEntry } };
    }
    const r = await upstream(TOWN, 'GET', '/api/live', { timeout: 10000 });
    return r.status === 200 ? upJson(r) : null;
  })();
  const pHub = (async () => {
    if (await isServiceListening(HUB, 3000)) {
      const r = await hubCall('GET', '/api/public/status');
      if (r.status === 200) return upJson(r);
    }
    return buildBuiltinDispatchPublicStatus();
  })();
  const pCs = (async () => {
    if (await isServiceListening(CS, 3000)) {
      const r = await csGet('/api/public/status', 10000);
      if (r.status === 200) return upJson(r);
    }
    const loc = scanLocalCliSessions(20);
    return { counts: loc.counts, machines: loc.machines };
  })();
  const [town, live, hub, cs] = await Promise.all([pTown, pLive, pHub, pCs]);
  const fleet = live?.fleet ? Object.values(live.fleet).map((m) => ({ id: m.id, name: m.name, online: !!m.online, busy: !!m.busy })) : null;
  const ds = dayStart();
  return {
    updated: Date.now(),
    issues: town.issues ? { bad: town.issues.filter((x) => x.level === 'bad').length, warn: town.issues.filter((x) => x.level === 'warn').length, items: town.issues } : { bad: 0, warn: 0, items: [] },
    fleet,
    hub: hub ? { state: hub.hub_state, paused: hub.paused, headline: hub.headline, running: hub.running || [], queue: hub.queue || null, today: hub.today || null } : { state: 'standalone', paused: false, headline: '单机直连模式', running: [], queue: null, today: null },
    sessions: cs ? { counts: cs.counts, machines: (cs.machines || []).map(({ id, name, online, busy, idle, total }) => ({ id, name, online, busy, idle, total })) } : null,
    claude: { running: jobs.filter((j) => j.status === 'running').length, today: jobs.filter((j) => j.started >= ds).length, max_parallel: MAX_PAR, max_day: MAX_DAY },
    errors,
  };
}

// ---------- 页面 ----------
const LOGIN_HTML = fs.readFileSync(path.join(DIR, 'web', 'login.html'), 'utf8');
const FAVICON = Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16"><rect width="16" height="16" rx="4" fill="#1d1d1f"/></svg>');
const LOGIN_ERR = { 1: '密码不对', 2: '试错次数太多，15 分钟后再试' };

// ---------- 路由 ----------
const server = http.createServer({ maxHeaderSize: 256 * 1024 }, async (req, res) => {
  const url = new URL(req.url, 'http://x');
  const p = url.pathname;
  const ip = clientIp(req);
  try {
    if (p === '/api/app/ping') return sendJson(res, 200, { ok: true, name: 'ai-town-gate', version: 2 });
    if (p === '/api/app/whoami-ip') return sendJson(res, 200, { ok: true, ip: extractRealViewerIp(req) });
    if (p === '/api/ff/notify-new' && req.method === 'POST') {
      const ra = String(req.socket?.remoteAddress || '');
      const isLoopback = ra === '127.0.0.1' || ra === '::1' || ra === '::ffff:127.0.0.1';
      if (!isLoopback && !auth(req)) return sendJson(res, 403, { ok: false, error: '仅本机或已登录设备可刷新审片缓存' });
      const b = await readJsonBody(req);
      ffProjectsCache = { ts: 0, data: null };
      log('[ff] 收到新审片同步通知', b.share_token || '', b.title || '', b.version_label || '');
      return sendJson(res, 200, { ok: true, synced: true });
    }
    if (p === '/api/ff/webhook/approved' && req.method === 'POST') {
      const cfg = loadFinalFinalConfig();
      const tsStr = String(req.headers['x-ff-approve-ts'] || '').trim();
      const sigHex = String(req.headers['x-ff-approve-sig'] || '').trim().toLowerCase();
      const b = await readJsonBody(req);
      const tok = String(b.share_token || '').trim();
      const ra = String(req.socket?.remoteAddress || '');
      const isLoopback = ra === '127.0.0.1' || ra === '::1' || ra === '::ffff:127.0.0.1';
      let verified = isLoopback;
      if (!verified && cfg.adminKey && tok && /^\d{9,12}$/.test(tsStr) && /^[0-9a-f]{64}$/.test(sigHex)) {
        const nowSec = Math.floor(Date.now() / 1000);
        if (Math.abs(nowSec - Number(tsStr)) <= 300) {
          const expected = crypto.createHmac('sha256', cfg.adminKey).update(`ff_approved_v1:${tok}:${tsStr}`).digest('hex');
          if (expected.length === sigHex.length && crypto.timingSafeEqual(Buffer.from(expected), Buffer.from(sigHex))) {
            verified = true;
          }
        }
      }
      if (!verified) return sendJson(res, 401, { ok: false, error: 'invalid_webhook_signature' });
      ffProjectsCache = { ts: 0, data: null };
      const started = triggerReviewLearnerAsync(tok, b.title || '', 'webhook');
      return sendJson(res, 200, { ok: true, learning_triggered: started });
    }
    if (p === '/favicon.ico') return sendBody(res, 200, FAVICON, 'image/svg+xml', { 'cache-control': 'max-age=86400' });

    // 本地视频审片仓免请求头签名媒体流（供 iOS AVURLAsset Range 播放与封面缓存安全拉取）
    let locMediaM;
    if ((locMediaM = p.match(/^\/ff-local\/(video|poster)\/(loc_[a-f0-9]+)\/(ver_[a-f0-9]+)\.(mp4|jpg)$/)) && (req.method === 'GET' || req.method === 'HEAD')) {
      const [, kind, tok, vid] = locMediaM;
      const sig = String(url.searchParams.get('sig') || '');
      if (!verifyLocalFFSign('media', tok, vid, sig)) return sendJson(res, 403, { error: '媒体签名无效' });
      const all = await scanLocalReviewProjects();
      const proj = all.find((x) => x.project.share_token === tok);
      const ver = proj?.versions.find((v) => v.id === vid);
      if (!ver || !ver._filePath || !fs.existsSync(ver._filePath)) return sendJson(res, 404, { error: '视频文件不存在' });
      if (kind === 'poster') {
        const jpg = await ensureVideoThumbJpg(ver._filePath, ver._st);
        if (jpg && fs.existsSync(jpg)) {
          return sendBody(res, 200, fs.readFileSync(jpg), 'image/jpeg', { 'cache-control': 'private, max-age=3600' });
        }
        return sendBody(res, 200, FALLBACK_POSTER_SVG, 'image/svg+xml', { 'cache-control': 'private, max-age=600' });
      }
      const ext = path.extname(ver._filePath).toLowerCase();
      return sendAudioStream(req, res, ver._filePath, ext === '.mov' ? 'video/quicktime' : 'video/mp4');
    }
    if ((locMediaM = p.match(/^\/ff-local\/att\/(loc_[a-f0-9]+)\/(att_[a-zA-Z0-9_-]+)$/)) && (req.method === 'GET' || req.method === 'HEAD')) {
      const [, tok, aid] = locMediaM;
      const sig = String(url.searchParams.get('sig') || '');
      if (!verifyLocalFFSign('att', tok, aid, sig)) return sendJson(res, 403, { error: '附件签名无效' });
      const db = loadLocalReviewDB();
      const att = db.attachments?.[aid];
      if (!att || !att._file || !fs.existsSync(att._file)) return sendJson(res, 404, { error: '附件不存在' });
      return sendAudioStream(req, res, att._file, att.mime_type || 'application/octet-stream');
    }

    // 5G 公网一键隔空安装新版 iOS App（支持已登录 Cookie 或专属口令 ?k= 免输密码直接打开）
    if (p === '/ota' && req.method === 'GET') {
      const otaMeta = readJson(path.join(CONF_DIR, 'ota-meta.json'), null);
      const queryKey = String(url.searchParams.get('k') || '').trim();
      const validKey = otaMeta?.key && queryKey && queryKey === otaMeta.key;
      if (!validKey && !auth(req)) {
        return redirect(res, '/login');
      }
      const manifestUrl = otaMeta?.manifestUrl || '';
      const itmsUrl = manifestUrl ? `itms-services://?action=download-manifest&url=${encodeURIComponent(manifestUrl)}` : '';
      const verText = otaMeta?.version || '2.1';
      const updatedText = otaMeta?.updatedAt || '';
      const sizeText = otaMeta?.sizeMB ? `${otaMeta.sizeMB} MB` : '';
      const html = `<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"/>
<title>SymHost Cockpit · 客户端与网页入口</title>
<style>
  *{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
  body{margin:0;min-height:100dvh;background:#f5f5f7;color:#1d1d1f;font-family:"Source Han Sans SC","思源黑体",-apple-system,BlinkMacSystemFont,sans-serif;display:flex;align-items:center;justify-content:center;padding:24px}
  .card{width:100%;max-width:420px;background:#ffffff;border:1px solid rgba(0,0,0,.08);border-radius:24px;padding:32px 26px;text-align:center;box-shadow:0 16px 40px rgba(0,0,0,.06)}
  .icon{width:76px;height:76px;border-radius:18px;margin:0 auto 16px;display:block;border:1px solid rgba(0,0,0,.08)}
  h1{margin:0 0 6px;font-size:23px;font-weight:600;letter-spacing:-.015em}
  .meta{color:#6e6e73;font-size:13px;margin-bottom:18px}
  .notes{text-align:left;background:#f5f5f7;border-radius:14px;padding:14px 16px;font-size:13px;line-height:1.65;color:#3a3a3c;margin-bottom:20px}
  .notes code{display:block;margin-top:6px;padding:7px 10px;background:#fff;border:1px solid rgba(0,0,0,.08);border-radius:8px;font-family:ui-monospace,"SF Mono",Menlo,monospace;font-size:12px;word-break:break-all}
  .btn{display:block;width:100%;padding:14px 20px;border-radius:980px;background:#0071e3;color:#fff;font-size:15px;font-weight:500;text-decoration:none;transition:background-color .15s}
  .btn:hover{background:#0077ed}
  .tip{margin-top:14px;font-size:12px;color:#6e6e73;line-height:1.55}
</style>
</head>
<body>
  <div class="card">
    <img class="icon" src="${otaMeta?.iconUrl || '/favicon.ico'}" alt="SymHost Cockpit"/>
    <h1>SymHost Cockpit ${itmsUrl ? verText : ''}</h1>
    <div class="meta">${itmsUrl ? ([sizeText, updatedText].filter(Boolean).join(' · ') || '企业/Ad-Hoc 无线分发已就绪') : 'AI 小镇随身总控 · Web 预览与 Xcode 本地编译指引'}</div>
    ${itmsUrl ? `
      <div class="notes">
        ${Array.isArray(otaMeta?.notes) && otaMeta.notes.length
          ? otaMeta.notes.map((n, i) => `${i + 1}. ${String(n).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')}`).join('<br/>')
          : '1. 原生 SwiftUI 多机会话工作台<br/>2. 直通桌面 Antigravity 实时 RPC<br/>3. 灵动岛步骤追踪与自适应小组件'}
      </div>
      <a class="btn" href="${itmsUrl}">一键无线安装到 iPhone</a>
      <div class="tip">使用 iPhone Safari 点击上方按钮即可原位覆盖升级，保留现有连接配置。</div>
    ` : `
      <div class="notes">
        <strong>当前网关未配置自定义 OTA 安装包（ota-meta.json）</strong><br/>
        1. <strong>直接网页预览</strong>：点击下方按钮进入 SymHost Cockpit 桌面总控台。<br/>
        2. <strong>编译原生 iOS 客户端</strong>：在 Mac 上用 Xcode 26+ 打开工程，选择个人 Apple ID 或模拟器直接运行：
        <code>open ai-town/ios/AITown.xcodeproj</code>
      </div>
      <a class="btn" href="/">打开 SymHost Cockpit 网页总控台</a>
      <div class="tip">如需配置自建 HTTPS 企业/测试包无线分发，可在 ~/.config/aitown-gate/ota-meta.json 填入 manifestUrl。</div>
    `}
  </div>
</body>
</html>`;
      return sendBody(res, 200, Buffer.from(html, 'utf8'), 'text/html; charset=utf-8');
    }

    if (p === '/api/app/login' && req.method === 'POST') {
      if (tooMany(ip)) return sendJson(res, 429, { error: '试错次数太多，15 分钟后再试' });
      const b = await readJsonBody(req);
      if (!checkPassword(b.password)) { fails.get(ip).push(Date.now()); log('[login] 密码错误', ip); return sendJson(res, 401, { error: '密码不对' }); }
      fails.delete(ip);
      const { tok, rec } = issueToken(b.device || 'iPhone', ip);
      log('[login] App 登录', ip, rec.device);
      return sendJson(res, 200, { token: tok, expires: rec.expires });
    }
    if (p === '/login') {
      if (req.method === 'POST') {
        const json = /json/.test(req.headers['content-type'] || '');
        if (tooMany(ip)) return json ? sendJson(res, 429, { error: '试错次数太多，15 分钟后再试' }) : redirect(res, '/login?e=2');
        const raw = (await readBody(req, 4096)).toString('utf8');
        let pw = '';
        try { pw = json ? JSON.parse(raw).password : new URLSearchParams(raw).get('password'); } catch {}
        if (!checkPassword(pw || '')) { fails.get(ip).push(Date.now()); log('[login] 密码错误', ip); return json ? sendJson(res, 401, { error: '密码不对' }) : redirect(res, '/login?e=1'); }
        fails.delete(ip);
        const { tok, rec } = issueToken('网页', ip);
        log('[login] 网页登录', ip);
        const sc = { 'set-cookie': cookieAttrs(req, tok, TOKEN_DAYS * 86400) };
        return json ? sendJson(res, 200, { ok: true, expires: rec.expires }, sc) : redirect(res, '/', sc);
      }
      if (auth(req)) return redirect(res, '/');
      const msg = LOGIN_ERR[url.searchParams.get('e')] || '';
      return sendBody(res, 200, Buffer.from(LOGIN_HTML.replace('<!--ERR-->', msg)), 'text/html; charset=utf-8', { 'x-frame-options': 'DENY' });
    }

    // ---- 以下全部要登录 ----
    const who = auth(req);
    if (!who) {
      if (p.startsWith('/api/')) return sendJson(res, 401, { error: '请先登录' });
      return redirect(res, '/login');
    }
    const device = who.rec.device;

    if (p === '/api/app/logout' || p === '/logout') {
      if (req.method !== 'POST') return sendJson(res, 405, { error: '只收 POST' });
      delete tokens[who.key]; saveTokens(true);
      return sendJson(res, 200, { ok: true }, { 'set-cookie': cookieAttrs(req, '', 0) });
    }
    if (p === '/api/app/me') return sendJson(res, 200, { device, created: who.rec.created, expires: who.rec.expires, last: who.rec.last });
    if (p === '/api/app/ota' && req.method === 'GET') {
      const otaMeta = readJson(path.join(CONF_DIR, 'ota-meta.json'), null) || {};
      const manifestUrl = String(otaMeta.manifestUrl || '').trim();
      const itmsUrl = manifestUrl ? `itms-services://?action=download-manifest&url=${encodeURIComponent(manifestUrl)}` : '';
      const rawVer = String(otaMeta.version || '').trim();
      const verMatch = /^(\d+(?:\.\d+)+)/.exec(rawVer);
      const shortVersion = String(otaMeta.shortVersion || (verMatch ? verMatch[1] : '3.14')).trim();
      const subtitle = rawVer.replace(/^(\d+(?:\.\d+)+)\s*/, '').trim();
      return sendJson(res, 200, {
        ok: true,
        shortVersion,
        build: Number(otaMeta.build) || 0,
        versionLabel: rawVer || shortVersion,
        subtitle,
        sizeMB: Number(otaMeta.sizeMB) || 0,
        updatedAt: String(otaMeta.updatedAt || ''),
        manifestUrl,
        itmsUrl,
        force: !!otaMeta.force,
        notes: Array.isArray(otaMeta.notes) ? otaMeta.notes.map((x) => String(x || '').trim()).filter(Boolean) : [],
      });
    }

    // 短视频工作台：未配置或未启动 :8836 时统一返回干净空结构，零 502
    if (p.startsWith('/api/sv/')) {
      if (!SV_EXPLICIT_ENABLED || !(await isServiceListening(SV_API, 2500))) {
        return sendJson(res, 200, {
          ok: true,
          unconfigured: true,
          items: [],
          styles: [],
          episodes: [],
          options: [],
          voices: [],
          writing: { research: [] },
        });
      }
      const up = '/api/' + p.slice(8) + url.search;
      if (req.method === 'GET' || req.method === 'HEAD') return proxyStream(req, res, SV_API, up);
      if (req.method === 'POST') {
        audit({ action: 'sv', ip, device, path: p });
        if (p === '/api/sv/upload') return svUpload(req, res, up);
        const b = await readBody(req, 2 * 1024 * 1024);
        return proxyStream(req, res, SV_API, up, b.length ? b : Buffer.from('{}'));
      }
      return sendJson(res, 405, { error: '不支持这个操作' });
    }
    if (p.startsWith('/sv/f/') && (req.method === 'GET' || req.method === 'HEAD')) {
      const rest = p.slice(5);
      let dec = ''; try { dec = decodeURIComponent(rest); } catch { return sendJson(res, 400, { error: '地址不对' }); }
      if (dec.includes('..')) return sendJson(res, 400, { error: '地址不对' });
      if (isPublic(req) && SVM_PUBLIC_BASE && SVM_SECRET && svStaticReady && /^\/(posters|style_covers|_clone)\//.test(dec) && fs.existsSync(path.join(SV_OUT, dec))) {
        res.writeHead(302, { location: `${SVM_PUBLIC_BASE}/svm/${SVM_SECRET}/f${rest}`, 'cache-control': 'private, max-age=3600', ...SEC });
        return res.end();
      }
      return proxyStream(req, res, SV_FILES, rest);
    }
    if (p.startsWith('/sv/o/') && (req.method === 'GET' || req.method === 'HEAD')) {   // 原片（存相册）
      let name = ''; try { name = decodeURIComponent(p.slice(6)); } catch {}
      if (!svOkName(name) || !fs.existsSync(path.join(SV_OUT, name))) return sendJson(res, 404, { error: '没有这个成片' });
      if (!isPublic(req)) return proxyStream(req, res, SV_FILES, '/' + encodeURIComponent(name));
      if (svm['o:' + name] && SVM_PUBLIC_BASE && SVM_SECRET) { res.writeHead(302, { location: `${SVM_PUBLIC_BASE}/svm/${SVM_SECRET}/${svmKey(name)}_o.mp4`, 'cache-control': 'no-store', ...SEC }); return res.end(); }
      svPushOrig(name);
      const size = fs.statSync(path.join(SV_OUT, name)).size;
      return sendJson(res, 202, { preparing: true, size, ahead: Math.max(0, pushQueue.indexOf('o:' + name)) + (pushBusy ? 1 : 0) });
    }
    if (p.startsWith('/sv/bgm/') && req.method === 'GET') {   // 配乐试听：从进鼓点截 20 秒
      const BG = bgmPool();
      let f = ''; try { f = decodeURIComponent(p.slice(8)); } catch {}
      if (!(f in BG) || f.includes('/')) return sendJson(res, 404, { error: '没有这首配乐' });
      if (isPublic(req) && svm['b:' + f] && SVM_PUBLIC_BASE && SVM_SECRET) { res.writeHead(302, { location: `${SVM_PUBLIC_BASE}/svm/${SVM_SECRET}/${svmKey('b:' + f)}.mp3`, 'cache-control': 'no-store', ...SEC }); return res.end(); }
      const out = await bgmPreview(f, BG[f]);
      if (!out) return sendJson(res, 500, { error: '试听没生成出来' });
      if (isPublic(req)) svPush('b:' + f);
      return sendBody(res, 200, fs.readFileSync(out), 'audio/mpeg', { 'cache-control': 'private, max-age=86400' });
    }
    if (p.startsWith('/api/svpub/')) {   // 发布用的简介
      const id = decodeURIComponent(p.slice(11)).replace(/[^\w-]/g, '').slice(0, 40);
      if (!id) return sendJson(res, 400, { error: '缺期号' });
      if (req.method === 'POST') {
        const b = await readJsonBody(req);
        // 11-23：简介分平台（抖音 desc_dy、小红书 desc_xhs），只改传上来的那份
        const cur = svpub[id] || {};
        for (const k of ['desc', 'desc_dy', 'desc_xhs']) if (typeof b[k] === 'string') cur[k] = b[k].slice(0, 2000);
        cur.t = Date.now(); svpub[id] = cur;
        try { writeJson(SVPUB_FILE, svpub); } catch {}
        return sendJson(res, 200, { ok: true });
      }
      return sendJson(res, 200, svpub[id] || { desc: '' });
    }
    if (p.startsWith('/sv/m/') && (req.method === 'GET' || req.method === 'HEAD')) {
      let name = ''; try { name = decodeURIComponent(p.slice(6)); } catch {}
      if (!svOkName(name)) return sendJson(res, 400, { error: '地址不对' });
      const hasM = svMobile(name);
      if (hasM && isPublic(req) && svm[name] && SVM_PUBLIC_BASE && SVM_SECRET) { res.writeHead(302, { location: svmURL(name), 'cache-control': 'no-store', ...SEC }); return res.end(); }
      if (hasM && isPublic(req) && !svm[name]) { const i = pushQueue.indexOf(name); if (i > 0) { pushQueue.splice(i, 1); pushQueue.unshift(name); } }
      return proxyStream(req, res, SV_FILES, (hasM ? '/_m/' : '/') + encodeURIComponent(name));
    }

    // 视频时间轴审片仓：默认使用内置零依赖本地审片仓（~/Movies/AITownReview），配置 AITOWN_REVIEW_URL 后可桥接外部审片台
    if (p === '/api/ff/init-dir' && req.method === 'POST') {
      try { fs.mkdirSync(REVIEW_DIR, { recursive: true }); } catch (e) { return sendJson(res, 500, { ok: false, error: e.message }); }
      ffProjectsCache = { ts: 0, data: null };
      const bundles = await scanLocalReviewProjects();
      return sendJson(res, 200, { ok: true, local_mode: true, review_dir: REVIEW_DISPLAY_DIR, count: bundles.length });
    }
    if (p === '/api/ff/projects' && req.method === 'GET') {
      const cfg = loadFinalFinalConfig();
      if (!cfg.baseUrl || !cfg.adminKey) {
        const bundles = await scanLocalReviewProjects();
        const projects = bundles.map((b) => b.project);
        const payload = { ok: true, local_mode: true, review_dir: REVIEW_DISPLAY_DIR, media_base: '', projects };
        ffProjectsCache = { ts: Date.now(), data: payload };
        return sendJson(res, 200, payload);
      }
      const fresh = url.searchParams.get('fresh') === '1';
      if (!fresh && ffProjectsCache.data && Date.now() - ffProjectsCache.ts < 3000) {
        return sendJson(res, 200, ffProjectsCache.data);
      }
      const r = await ffUpstream('GET', '/api/projects');
      if (r.status !== 200) return sendJson(res, r.status || 502, { ok: false, error: r.data?.error || '读取审片项目失败' });
      const signedProjects = (Array.isArray(r.data?.projects) ? r.data.projects : []).map((proj) =>
        sanitizeFFProjectForApp(proj, r.adminKey)
      );
      const payload = { ok: true, media_base: r.baseUrl, projects: signedProjects };
      ffProjectsCache = { ts: Date.now(), data: payload };
      return sendJson(res, 200, payload);
    }
    let ffM;
    if ((ffM = p.match(/^\/api\/ff\/(?:r|project)\/([a-zA-Z0-9_\-]+)$/)) && req.method === 'GET') {
      const cfg = loadFinalFinalConfig();
      if (!cfg.baseUrl || !cfg.adminKey || ffM[1].startsWith('loc_')) {
        const bundles = await scanLocalReviewProjects();
        const hit = bundles.find((x) => x.project.share_token === ffM[1] || x.project.id === ffM[1]);
        if (!hit) return sendJson(res, 404, { ok: false, error: '未找到该本地审片项目' });
        const cleanVersions = hit.versions.map(({ _filePath, _st, ...pub }) => pub);
        return sendJson(res, 200, { ok: true, local_mode: true, media_base: '', project: hit.project, versions: cleanVersions, comments: hit.comments });
      }
      const r = await ffUpstream('GET', `/api/r/${encodeURIComponent(ffM[1])}`);
      if (r.status !== 200) return sendJson(res, r.status || 502, { ok: false, error: r.data?.error || '读取审片详情失败' });
      const useLanHot = isViewerOnHomeNetwork(req);
      const bundle = { ...(r.data || {}) };
      if (bundle.project) {
        bundle.project = sanitizeFFProjectForApp(bundle.project, r.adminKey);
      }
      if (Array.isArray(bundle.versions)) {
        bundle.versions = bundle.versions.map((v) => signFFVersionObj(v, r.adminKey, useLanHot));
      }
      if (Array.isArray(bundle.stale_versions)) {
        bundle.stale_versions = bundle.stale_versions.map((v) => signFFVersionObj(v, r.adminKey, useLanHot));
      }
      if (Array.isArray(bundle.comments)) {
        bundle.comments = bundle.comments.map((c) => signFFCommentObj(c, r.adminKey));
      }
      return sendJson(res, 200, { ok: true, media_base: r.baseUrl, lan_hot_active: useLanHot, ...bundle });
    }
    if ((ffM = p.match(/^\/api\/ff\/r\/([a-zA-Z0-9_\-]+)\/attachments\/upload$/)) && req.method === 'POST') {
      const cfg = loadFinalFinalConfig();
      const rawBuf = await readBody(req, 28 * 1024 * 1024);
      if (!rawBuf || rawBuf.length === 0) return sendJson(res, 400, { ok: false, error: '上传附件内容为空' });
      const inCt = String(req.headers['content-type'] || 'application/octet-stream').split(';')[0].trim().toLowerCase();
      if (!cfg.baseUrl || !cfg.adminKey || ffM[1].startsWith('loc_')) {
        let metaObj = {};
        let fileData = rawBuf;
        if (inCt === 'application/x-ff-bundle' && rawBuf.length > 4) {
          const mLen = rawBuf.readUInt32BE(0);
          if (mLen > 0 && 4 + mLen <= rawBuf.length) {
            try { metaObj = JSON.parse(rawBuf.subarray(4, 4 + mLen).toString('utf8')); } catch {}
            fileData = rawBuf.subarray(4 + mLen);
          }
        }
        const attDir = path.join(REVIEW_DIR, LOCAL_FF_ATT_DIR_NAME);
        fs.mkdirSync(attDir, { recursive: true });
        const attId = 'att_' + crypto.randomBytes(6).toString('hex');
        const safeExt = path.extname(String(metaObj.filename || 'ref.jpg')).replace(/[^.a-zA-Z0-9]/g, '') || '.jpg';
        const dstFp = path.join(attDir, `${attId}${safeExt}`);
        fs.writeFileSync(dstFp, fileData, { mode: 0o600 });
        const db = loadLocalReviewDB();
        if (!db.attachments) db.attachments = {};
        const attRec = {
          id: attId,
          kind: String(metaObj.kind || 'image'),
          filename: String(metaObj.filename || `ref${safeExt}`),
          mime_type: String(metaObj.mime_type || 'image/jpeg'),
          file_size: fileData.length,
          width: Number(metaObj.width) || 0,
          height: Number(metaObj.height) || 0,
          duration: Number(metaObj.duration) || 0,
          _file: dstFp,
        };
        db.attachments[attId] = attRec;
        saveLocalReviewDB(db);
        const aSig = localFFSign('att', ffM[1], attId);
        const signedUrl = `/ff-local/att/${ffM[1]}/${attId}?sig=${aSig}`;
        const { _file, ...pubAtt } = attRec;
        return sendJson(res, 200, { ok: true, attachment: { ...pubAtt, url: signedUrl, thumb_url: signedUrl } });
      }
      let forwardBody = rawBuf;
      let forwardCt = inCt || 'application/octet-stream';
      if (inCt !== 'application/x-ff-bundle' && req.headers['x-ff-meta']) {
        let metaObj = {};
        try {
          metaObj = JSON.parse(Buffer.from(String(req.headers['x-ff-meta']), 'base64').toString('utf8')) || {};
        } catch {}
        if (!metaObj.mime_type && inCt) metaObj.mime_type = inCt;
        const metaBuf = Buffer.from(JSON.stringify(metaObj), 'utf8');
        const lenBuf = Buffer.alloc(4);
        lenBuf.writeUInt32BE(metaBuf.length, 0);
        forwardBody = Buffer.concat([lenBuf, metaBuf, rawBuf]);
        forwardCt = 'application/x-ff-bundle';
      }
      const upHeaders = {
        'X-Admin-Key': cfg.adminKey,
        'Content-Type': forwardCt,
        'User-Agent': 'Mozilla/5.0 AITownGate/3.2',
        'Accept': 'application/json',
      };
      const upResp = await fetch(`${cfg.baseUrl}/api/r/${encodeURIComponent(ffM[1])}/attachments/upload`, {
        method: 'POST',
        headers: upHeaders,
        body: forwardBody,
        signal: AbortSignal.timeout(120000),
      });
      const upText = await upResp.text();
      let upData = {};
      try { upData = upText ? JSON.parse(upText) : {}; } catch {}
      if (upResp.ok && upData.attachment) {
        audit({ action: 'ff.attachment', ip, device, token: ffM[1], id: upData.attachment.id, bytes: rawBuf.length });
        return sendJson(res, 200, {
          ok: true,
          attachment: signFFAttachmentObj(upData.attachment, cfg.adminKey),
        });
      }
      log('[ff.upload.err]', ffM[1], upResp.status, upText.slice(0, 200));
      return sendJson(res, upResp.status >= 400 && upResp.status <= 599 ? upResp.status : 502, {
        ok: false,
        error: upData.error || `上传参考附件失败 (${upResp.status})`,
      });
    }
    if ((ffM = p.match(/^\/api\/ff\/r\/([a-zA-Z0-9_\-]+)\/attachments\/init$/)) && req.method === 'POST') {
      const b = await readJsonBody(req);
      const r = await ffUpstream('POST', `/api/r/${encodeURIComponent(ffM[1])}/attachments/init`, b, 30000);
      if (r.status >= 200 && r.status < 300) return sendJson(res, 200, { ok: true, ...r.data });
      return sendJson(res, r.status || 502, { ok: false, error: r.data?.error || '初始化大附件上传失败' });
    }
    if ((ffM = p.match(/^\/api\/ff\/r\/([a-zA-Z0-9_\-]+)\/attachments\/(att_[a-zA-Z0-9_\-]+)\/chunk$/)) && req.method === 'PUT') {
      const cfg = loadFinalFinalConfig();
      if (!cfg.baseUrl || !cfg.adminKey) return sendJson(res, 503, { ok: false, error: '未配置外部审片服务密钥' });
      const chunkBuf = await readBody(req, 10 * 1024 * 1024);
      const upResp = await fetch(
        `${cfg.baseUrl}/api/r/${encodeURIComponent(ffM[1])}/attachments/${encodeURIComponent(ffM[2])}/chunk`,
        {
          method: 'PUT',
          headers: {
            'X-Admin-Key': cfg.adminKey,
            'Content-Type': String(req.headers['content-type'] || 'application/octet-stream'),
            'X-Chunk-Offset': String(req.headers['x-chunk-offset'] || '0'),
            'X-Total-Size': String(req.headers['x-total-size'] || '0'),
          },
          body: chunkBuf,
          signal: AbortSignal.timeout(120000),
        }
      );
      const upData = await upResp.json().catch(() => ({}));
      if (upResp.ok) {
        if (upData.attachment) upData.attachment = signFFAttachmentObj(upData.attachment, cfg.adminKey);
        return sendJson(res, 200, { ok: true, ...upData });
      }
      return sendJson(res, upResp.status || 502, { ok: false, error: upData.error || '分块上传失败' });
    }
    if ((ffM = p.match(/^\/api\/ff\/(?:r|version)\/([a-zA-Z0-9_\-]+)\/comments$/)) && req.method === 'POST') {
      const isVersionRoute = p.startsWith('/api/ff/version/');
      const b = await readJsonBody(req);
      const bodyText = String(b.body || '').trim();
      const attIds = Array.isArray(b.attachment_ids) ? b.attachment_ids.filter((x) => typeof x === 'string' && x.startsWith('att_')) : [];
      if (!bodyText && attIds.length === 0) return sendJson(res, 400, { ok: false, error: '修改意见或参考图片/视频不能同时为空' });
      const cfg = loadFinalFinalConfig();
      if (!cfg.baseUrl || !cfg.adminKey || ffM[1].startsWith('loc_') || ffM[1].startsWith('ver_')) {
        const bundles = await scanLocalReviewProjects();
        const hit = isVersionRoute
          ? bundles.find((x) => x.versions.some((v) => v.id === ffM[1]))
          : bundles.find((x) => x.project.share_token === ffM[1] || x.project.id === ffM[1]);
        if (!hit) return sendJson(res, 404, { ok: false, error: '未找到对应的本地审片项目' });
        const tok = hit.project.share_token;
        const verId = isVersionRoute ? ffM[1] : String(b.version_id || hit.project.latest_version_id);
        const db = loadLocalReviewDB();
        const projRec = db.projects[tok] || { status: 'reviewing', comments: [] };
        if (!Array.isArray(projRec.comments)) projRec.comments = [];
        const cid = 'cmt_' + crypto.randomBytes(6).toString('hex');
        const createdAt = new Date().toISOString();
        const newRec = {
          id: cid,
          version_id: verId,
          author: String(b.author || '审片员').trim() || '审片员',
          timecode_sec: Math.max(0, Number(b.timecode_sec) || 0),
          body: bodyText,
          attachment_ids: attIds,
          resolved: false,
          created_at: createdAt,
        };
        projRec.comments.push(newRec);
        if (projRec.status === 'approved') projRec.status = 'reviewing';
        db.projects[tok] = projRec;
        saveLocalReviewDB(db);
        ffProjectsCache = { ts: 0, data: null };
        const atts = attIds.map((aid) => db.attachments?.[aid]).filter(Boolean).map((a) => {
          const aSig = localFFSign('att', tok, a.id);
          const u = `/ff-local/att/${tok}/${a.id}?sig=${aSig}`;
          const { _file, ...pub } = a;
          return { ...pub, url: u, thumb_url: u };
        });
        return sendJson(res, 200, { ok: true, comment: { ...newRec, attachments: atts } });
      }
      const payload = {
        version_id: String(b.version_id || ''),
        timecode_sec: Number(b.timecode_sec) || 0,
        author: String(b.author || '审片员').trim() || '审片员',
        body: bodyText,
        attachment_ids: attIds,
        client_request_id: String(b.client_request_id || ''),
      };
      const r = await ffUpstream('POST', `/api/r/${encodeURIComponent(ffM[1])}/comments`, payload);
      if (r.status >= 200 && r.status < 300) {
        ffProjectsCache = { ts: 0, data: null };
        const respData = { ...(r.data || {}) };
        if (respData.comment) respData.comment = signFFCommentObj(respData.comment, r.adminKey);
        audit({ action: 'ff.comment', ip, device, token: ffM[1], tc: payload.timecode_sec, atts: attIds.length, head: cut(bodyText, 60) });
        return sendJson(res, 200, { ok: true, ...respData });
      }
      return sendJson(res, r.status || 502, { ok: false, error: r.data?.error || '提交批注失败' });
    }
    if ((ffM = p.match(/^\/api\/ff\/r\/([a-zA-Z0-9_\-]+)\/comments\/([a-zA-Z0-9_\-]+)\/update$/)) && req.method === 'POST') {
      const b = await readJsonBody(req);
      const cfg = loadFinalFinalConfig();
      if (!cfg.baseUrl || !cfg.adminKey || ffM[1].startsWith('loc_')) {
        const db = loadLocalReviewDB();
        const projRec = db.projects[ffM[1]];
        const c = (projRec?.comments || []).find((x) => x.id === ffM[2]);
        if (!c) return sendJson(res, 404, { ok: false, error: '未找到该条批注' });
        if (typeof b.resolved === 'boolean') c.resolved = b.resolved;
        if (typeof b.body === 'string') c.body = b.body.trim();
        saveLocalReviewDB(db);
        ffProjectsCache = { ts: 0, data: null };
        return sendJson(res, 200, { ok: true, comment: c });
      }
      const patch = {};
      if (typeof b.resolved === 'boolean') patch.resolved = b.resolved;
      if (typeof b.body === 'string') patch.body = b.body;
      const r = await ffUpstream('PATCH', `/api/r/${encodeURIComponent(ffM[1])}/comments/${encodeURIComponent(ffM[2])}`, patch);
      if (r.status >= 200 && r.status < 300) {
        ffProjectsCache = { ts: 0, data: null };
        return sendJson(res, 200, { ok: true, ...r.data });
      }
      return sendJson(res, r.status || 502, { ok: false, error: r.data?.error || '更新批注失败' });
    }
    if ((ffM = p.match(/^\/api\/ff\/r\/([a-zA-Z0-9_\-]+)\/comments\/([a-zA-Z0-9_\-]+)\/delete$/)) && req.method === 'POST') {
      const cfg = loadFinalFinalConfig();
      if (!cfg.baseUrl || !cfg.adminKey || ffM[1].startsWith('loc_')) {
        const db = loadLocalReviewDB();
        const projRec = db.projects[ffM[1]];
        if (projRec && Array.isArray(projRec.comments)) {
          projRec.comments = projRec.comments.filter((x) => x.id !== ffM[2]);
          saveLocalReviewDB(db);
        }
        ffProjectsCache = { ts: 0, data: null };
        return sendJson(res, 200, { ok: true });
      }
      const r = await ffUpstream('DELETE', `/api/r/${encodeURIComponent(ffM[1])}/comments/${encodeURIComponent(ffM[2])}`);
      if (r.status >= 200 && r.status < 300) {
        ffProjectsCache = { ts: 0, data: null };
        return sendJson(res, 200, { ok: true, ...r.data });
      }
      return sendJson(res, r.status || 502, { ok: false, error: r.data?.error || '删除批注失败' });
    }
    if ((ffM = p.match(/^\/api\/ff\/r\/([a-zA-Z0-9_\-]+)\/issue-share$/)) && req.method === 'POST') {
      const cfg = loadFinalFinalConfig();
      if (!cfg.baseUrl || !cfg.adminKey || ffM[1].startsWith('loc_')) {
        return sendJson(res, 200, { ok: true, share_token: ffM[1] });
      }
      const b = await readJsonBody(req);
      const r = await ffUpstream('POST', `/api/r/${encodeURIComponent(ffM[1])}/issue-share`, {
        replace: Boolean(b.replace),
      });
      if (r.status >= 200 && r.status < 300) {
        ffProjectsCache = { ts: 0, data: null };
        return sendJson(res, 200, { ok: true, ...r.data });
      }
      return sendJson(res, r.status || 502, { ok: false, error: r.data?.error || '生成分享口令失败' });
    }
    if ((ffM = p.match(/^\/api\/ff\/r\/([a-zA-Z0-9_\-]+)\/approve$/)) && req.method === 'POST') {
      const b = await readJsonBody(req);
      const wantApprove = Boolean(b.approved);
      const cfg = loadFinalFinalConfig();
      if (!cfg.baseUrl || !cfg.adminKey || ffM[1].startsWith('loc_')) {
        const db = loadLocalReviewDB();
        const projRec = db.projects[ffM[1]] || { comments: [] };
        projRec.status = wantApprove ? 'approved' : 'reviewing';
        db.projects[ffM[1]] = projRec;
        saveLocalReviewDB(db);
        ffProjectsCache = { ts: 0, data: null };
        return sendJson(res, 200, { ok: true, status: projRec.status });
      }
      const r = await ffUpstream('POST', `/api/r/${encodeURIComponent(ffM[1])}/approve`, {
        approved: wantApprove,
        author: String(b.author || '审片员').trim() || '审片员',
      });
      if (r.status >= 200 && r.status < 300) {
        ffProjectsCache = { ts: 0, data: null };
        let learningTriggered = false;
        if (wantApprove) {
          learningTriggered = triggerReviewLearnerAsync(ffM[1], r.data?.project?.title || '', 'app_approve');
        }
        return sendJson(res, 200, { ok: true, learning_triggered: learningTriggered, ...r.data });
      }
      return sendJson(res, r.status || 502, { ok: false, error: r.data?.error || '更新定稿状态失败' });
    }
    if ((ffM = p.match(/^\/api\/ff\/r\/([a-zA-Z0-9_\-]+)\/export-pr\.csv$/)) && req.method === 'GET') {
      const vidFilter = String(url.searchParams.get('version_id') || '');
      const includeResolved = url.searchParams.get('include_resolved') === '1';
      const bundles = await scanLocalReviewProjects();
      const hit = bundles.find((x) => x.project.share_token === ffM[1] || x.project.id === ffM[1]);
      if (!hit) return sendJson(res, 404, { ok: false, error: '未找到该本地审片项目' });
      const ver = hit.versions.find((v) => v.id === vidFilter) || hit.versions[hit.versions.length - 1];
      let comments = hit.comments.filter((c) => !vidFilter || c.version_id === vidFilter);
      if (!includeResolved) comments = comments.filter((c) => !c.resolved);
      const csvContent = buildPremiereMarkersCsv(hit.project.title, ver?.label || 'V1', comments, ver?.fps || 25);
      const safeName = `${hit.project.title}_${ver?.label || 'V1'}_markers.csv`.replace(/[\/\\:*?"<>|]/g, '_');
      return sendBody(res, 200, Buffer.from(csvContent, 'utf8'), 'text/csv; charset=utf-8', {
        'content-disposition': `attachment; filename*=UTF-8''${encodeURIComponent(safeName)}`,
      });
    }
    if ((ffM = p.match(/^\/api\/ff\/r\/([a-zA-Z0-9_\-]+)\/sync-pr$/)) && req.method === 'POST') {
      const b = await readJsonBody(req);
      const cfg = loadFinalFinalConfig();
      let projTitle = '审片项目';
      let verLabel = 'V1';
      let comments = [];
      if (!cfg.baseUrl || !cfg.adminKey || ffM[1].startsWith('loc_')) {
        const bundles = await scanLocalReviewProjects();
        const hit = bundles.find((x) => x.project.share_token === ffM[1] || x.project.id === ffM[1]);
        if (!hit) return sendJson(res, 404, { ok: false, error: '未找到该本地审片项目' });
        projTitle = hit.project.title;
        const ver = hit.versions.find((v) => v.id === b.version_id) || hit.versions[hit.versions.length - 1];
        verLabel = ver?.label || 'V1';
        comments = hit.comments.filter((c) => !b.version_id || c.version_id === b.version_id);
      } else {
        const r = await ffUpstream('GET', `/api/r/${encodeURIComponent(ffM[1])}`);
        if (r.status !== 200) return sendJson(res, r.status || 502, { ok: false, error: '拉取审片批注失败' });
        projTitle = r.data?.project?.title || projTitle;
        comments = Array.isArray(r.data?.comments) ? r.data.comments : [];
        if (b.version_id) comments = comments.filter((c) => c.version_id === b.version_id);
      }
      const filteredComments = b.include_resolved ? comments : comments.filter((c) => !c.resolved);
      try {
        const prUrl = new URL(FF_PR_DAEMON);
        if (await isPortOpen(Number(prUrl.port || 18829), 260)) {
          const prResp = await fetch(`${FF_PR_DAEMON}/sync-markers`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ comments: filteredComments, include_resolved: Boolean(b.include_resolved) }),
            signal: AbortSignal.timeout(12000),
          });
          const prData = await prResp.json().catch(() => ({}));
          if (prResp.ok && prData.ok) {
            return sendJson(res, 200, { ok: true, ...prData });
          }
        }
      } catch {}
      // 本地 Premiere 守护桥未开启时，直接导出标准 Premiere Pro .csv 时间轴标记文件落盘到审片目录
      fs.mkdirSync(REVIEW_DIR, { recursive: true });
      const safeBase = `${projTitle}_${verLabel}_premiere_markers.csv`.replace(/[\/\\:*?"<>|]/g, '_');
      const csvFp = path.join(REVIEW_DIR, safeBase);
      const csvText = buildPremiereMarkersCsv(projTitle, verLabel, filteredComments, 25);
      fs.writeFileSync(csvFp, csvText, 'utf8');
      const displayFp = csvFp.startsWith(HOME + '/') ? `~/${csvFp.slice(HOME.length + 1)}` : csvFp;
      return sendJson(res, 200, {
        ok: true,
        synced: filteredComments.length,
        csv_path: csvFp,
        download_url: `/api/ff/r/${encodeURIComponent(ffM[1])}/export-pr.csv?version_id=${encodeURIComponent(b.version_id || '')}`,
        message: `已导出 ${filteredComments.length} 条 Premiere 标记至 ${displayFp}`,
      });
    }

    // 派活中枢与配额状态：外部 :8805 启动时优先代理外部 :8805；未启动时自动接管为内置持久化任务队列（~/.config/aitown-gate/dispatch-queue.json）
    if (p === '/api/dispatch/state' && req.method === 'GET') {
      const hubAlive = await isServiceListening(HUB, 3000);
      const [r, liveQ] = await Promise.all([
        hubAlive ? hubCall('GET', '/api/state').catch(() => ({ status: 503, body: Buffer.from('{}') })) : Promise.resolve({ status: 503, body: Buffer.from('{}') }),
        getLiveAntigravityQuota().catch(() => null),
      ]);
      const rawUp = upJson(r);
      const hubOk = hubAlive && r.status === 200 && rawUp && typeof rawUp === 'object' && !rawUp.error;
      const d = hubOk ? rawUp : buildBuiltinDispatchState(liveQ);
      if (liveQ) {
        if (hubOk && liveQ.gemini5hRemainingPct > 3 && liveQ.geminiWeeklyRemainingPct > 3 && d.hub_state === 'waiting_switch') {
          d.hub_state = d.paused ? 'paused' : 'running';
          d.headline = `官方实时配额充足（5h 剩 ${liveQ.gemini5hRemainingPct}% · 本周剩 ${liveQ.geminiWeeklyRemainingPct}%）`;
          d.alert = null;
        }
        d.account = {
          ...(d.account || {}),
          label: d.account?.label || '主力订阅账号',
          plan: liveQ.tierName || '订阅配额',
          source: liveQ.source,
          five: { pct: liveQ.gemini5hUsedPct, remaining_pct: liveQ.gemini5hRemainingPct, resets_at: liveQ.gemini5hReset },
          weekly: { pct: liveQ.geminiWeeklyUsedPct, remaining_pct: liveQ.geminiWeeklyRemainingPct, resets_at: liveQ.geminiWeeklyReset },
          rescue: { pct: liveQ.claudeUsedPct, remaining_pct: liveQ.claudeRemainingPct, resets_at: liveQ.claudeReset },
          fetched_at: liveQ.fetchedAt,
          stale: false,
        };
        if (Array.isArray(d.accounts)) {
          d.accounts = d.accounts.map((ac) => ac.current ? {
            ...ac,
            plan: liveQ.tierName || '订阅配额',
            five_hour_pct: liveQ.gemini5hUsedPct,
            five_remaining_pct: liveQ.gemini5hRemainingPct,
            weekly_pct: liveQ.geminiWeeklyUsedPct,
            weekly_remaining_pct: liveQ.geminiWeeklyRemainingPct,
            rescue_remaining_pct: liveQ.claudeRemainingPct,
          } : ac);
        }
      }
      return sendJson(res, 200, d);
    }
    if (p === '/api/dispatch/public/status' && req.method === 'GET') {
      if (await isServiceListening(HUB, 3000)) return relay(res, await hubCall('GET', '/api/public/status'));
      return sendJson(res, 200, buildBuiltinDispatchPublicStatus());
    }
    if (p === '/api/dispatch/usage' && req.method === 'GET') {
      if (await isServiceListening(HUB, 3000)) return relay(res, await hubCall('GET', '/api/usage'));
      const locSt = loadLocalAccountsState();
      return sendJson(res, 200, { target: 90, accounts: locSt.accounts, tokens: { generated_at: new Date().toISOString(), days: [] } });
    }
    let mm;
    if ((mm = p.match(/^\/api\/dispatch\/reports\/([\w.-]+)$/)) && req.method === 'GET') {
      if (await isServiceListening(HUB, 3000)) {
        const r = await hubCall('GET', `/api/reports/${mm[1]}`);
        if (r.status === 200) return relay(res, r);
      }
      const q = loadDispatchQueueState();
      const rep = q.reports[mm[1]];
      if (!rep) return sendJson(res, 404, { error: '未找到该调度报告' });
      return sendJson(res, 200, {
        ok: true,
        run_id: rep.run_id,
        title: rep.title,
        kind: rep.kind,
        kind_name: rep.kind_name,
        status: rep.status,
        finished_at: rep.finished_at,
        duration_s: rep.duration_s,
        cost_usd: rep.cost_usd,
        error: rep.error || null,
        text: String(rep.text || ''),
        images: Array.isArray(rep.images) ? rep.images : [],
      });
    }
    if ((mm = p.match(/^\/api\/dispatch\/runs\/([\w-]+)\/files\/([\w.-]+)$/)) && (req.method === 'GET' || req.method === 'HEAD')) {
      if (!(await isServiceListening(HUB, 3000))) return sendJson(res, 404, { error: '内置队列无该二进制产物文件' });
      return proxyStream(req, res, HUB, `/api/runs/${mm[1]}/files/${encodeURIComponent(mm[2])}`);
    }
    if (p === '/api/dispatch/jobs' && req.method === 'POST') {
      const b = await readJsonBody(req);
      if (!(await isServiceListening(HUB, 3000))) {
        const resLocal = enqueueBuiltinDispatchJob(b);
        audit({ action: 'dispatch.add', mode: 'built_in', ip, device, kind: b.kind || 'general', title: cut(b.title || '', 80), prompt_head: cut(b.prompt || '', 80), status: resLocal.status });
        return sendJson(res, resLocal.status, resLocal.data);
      }
      const r = await hubCall('POST', '/api/jobs', { title: b.title, kind: b.kind, prompt: b.prompt, target: b.target });
      const d = upJson(r) || {};
      audit({ action: 'dispatch.add', ip, device, kind: b.kind, title: cut(b.title, 80), prompt_head: cut(b.prompt, 80), status: r.status });
      if (r.status !== 200 || !d.id) return relay(res, r);
      const out = { ok: true, id: d.id, message: d.message };
      if (b.dispatch_now === true) {
        const st = upJson(await hubCall('GET', '/api/state')) || {};
        const kind = (st.kinds || []).find((k) => k.id === b.kind);
        if (kind?.risk === 'auto') {
          const r2 = await hubCall('POST', `/api/jobs/${d.id}/dispatch`, {});
          const d2 = upJson(r2) || {};
          out.dispatched = r2.status === 200;
          out.run_id = d2.run_id || null;
          out.message = r2.status === 200 ? `${d.message}，${d2.message || '已派出'}` : `${d.message}，但没派出：${d2.error || r2.status}`;
        } else { out.dispatched = false; out.message = `${d.message}（这类活要你点头，只准备不执行）`; }
      }
      return sendJson(res, 200, out);
    }
    if (req.method === 'POST' && ((mm = p.match(/^\/api\/dispatch\/(jobs\/[\w.-]+\/(?:dispatch|remove|approve|reject)|runs\/[\w.-]+\/stop|pause|resume|drain|toggle)$/)))) {
      const b = await readJsonBody(req);
      const subOp = mm[1];
      audit({ action: 'dispatch.' + subOp.replace(/\/[\w.-]+\//, '.'), ip, device, path: subOp });
      if (!(await isServiceListening(HUB, 3000))) {
        const locSt = loadLocalAccountsState();
        if (subOp === 'pause') {
          locSt.paused = true;
          saveLocalAccountsState(locSt);
          return sendJson(res, 200, { ok: true, paused: true, message: '已暂停' });
        }
        if (subOp === 'resume') {
          locSt.paused = false;
          saveLocalAccountsState(locSt);
          return sendJson(res, 200, { ok: true, paused: false, message: '已恢复' });
        }
        if (subOp === 'drain') {
          const resDrain = drainBuiltinDispatchQueue();
          return sendJson(res, resDrain.status, resDrain.data);
        }
        if (subOp === 'toggle') {
          const tType = String(b.type || '');
          const tId = String(b.id || '');
          const en = Boolean(b.enabled);
          const listKey = tType === 'account' ? 'accounts' : (tType === 'machine' ? 'machines' : (tType === 'kind' ? 'kinds' : ''));
          if (listKey && Array.isArray(locSt[listKey])) {
            const target = locSt[listKey].find((x) => String(x.id) === tId);
            if (target) target.enabled = en;
            else locSt[listKey].push({ id: tId, label: tId, name: tId, plan: '订阅配额', enabled: en, connected: true, online: true, available: true });
            saveLocalAccountsState(locSt);
          }
          return sendJson(res, 200, { ok: true, message: '已更新本地开关配置' });
        }
        const jobMatch = subOp.match(/^jobs\/([\w.-]+)\/(dispatch|remove|approve|reject)$/);
        if (jobMatch) {
          const [, jobId, jobAct] = jobMatch;
          const out = jobAct === 'dispatch' ? dispatchBuiltinJobById(jobId) : mutateBuiltinDispatchJob(jobId, jobAct);
          return sendJson(res, out.status, out.data);
        }
        const stopMatch = subOp.match(/^runs\/([\w.-]+)\/stop$/);
        if (stopMatch) {
          const out = stopBuiltinDispatchRun(stopMatch[1]);
          return sendJson(res, out.status, out.data);
        }
      }
      return relay(res, await hubCall('POST', '/api/' + subOp, b));
    }
    if (p.startsWith('/api/dispatch/')) return sendJson(res, 404, { error: '没有这个接口' });

    // 原生 iOS 工作台直通 Antigravity Language Server 接口（四级会话状态 + 后台热备秒开 + rev 增量指纹）
    if (p === '/api/agy-native/conversations' && req.method === 'GET') {
      const includeArchived = url.searchParams.get('archived') === '1' || url.searchParams.get('all') === '1';
      const clientRev = String(url.searchParams.get('rev') || '');
      const [convRes, models] = await Promise.all([
        desktopConvRpc('ListConversations', { pageSize: 80, includeArchived }, 6000),
        getNativeModelOptions(),
      ]);
      if (!agyReadState || typeof agyReadState !== 'object') agyReadState = {};
      const list = (convRes?.conversations || []).map((c) => {
        const tags = c?.metadata?.tags || [];
        const cwdTag = tags.find((t) => typeof t === 'string' && t.startsWith('cwd:'));
        const rawTitle = c?.annotations?.title || c?.state?.summary || '新对话';
        const cached = nativeConvDetailCache.get(c.id);
        const fallbackSummary = cut(c?.state?.summary || '', 86);
        const running = isConvEffectivelyRunning(c, cached);
        const archived = !!c?.annotations?.archived;
        const updatedAt = c?.state?.updateTime || c?.metadata?.createTime || null;
        const utMs = updatedAt ? (Date.parse(updatedAt) || 0) : 0;
        const cachedMs = cached?.updateTime ? (Date.parse(cached.updateTime) || 0) : 0;
        const needFreshTranscript = running || (!archived && utMs > cachedMs && Date.now() - utMs < 6 * 3600e3);
        const liveMeta = needFreshTranscript
          ? extractGlobalConvLiveMeta(c.id, cached)
          : { focus: '', stepDone: 0, stepTotal: 0, latestReplyText: '' };
        const bestSummary = (utMs > cachedMs && liveMeta.latestReplyText)
          ? liveMeta.latestReplyText
          : (cached?.latestPreview || liveMeta.latestReplyText || normalizeTechCasing(fallbackSummary));
        const readMs = Number(agyReadState[c.id] ?? (utMs < Date.now() - 2 * 3600e3 ? utMs + 1 : 0));
        const answered = !running && !archived && utMs > readMs && (cached ? cached.lastRole !== 'user' : true);
        const liveFocus = running ? (cleanListPreviewText(liveMeta.focus) || '') : '';
        return {
          id: c.id,
          title: cleanConvTitle(rawTitle, '新对话'),
          summary: bestSummary,
          liveFocus,
          stepDone: running ? liveMeta.stepDone : 0,
          stepTotal: running ? liveMeta.stepTotal : 0,
          running,
          answered,
          pinned: !!c?.annotations?.pinned,
          archived,
          detailRev: cached?.rev ? `${cached.rev}_v312` : '',
          cwd: cwdTag ? cwdTag.slice(4) : '',
          updatedAt,
          createdAt: c?.metadata?.createTime || null,
        };
      });
      const rev = sha(list.map((x) => `${x.id}:${x.running ? 1 : 0}:${x.answered ? 1 : 0}:${x.pinned ? 1 : 0}:${x.archived ? 1 : 0}:${x.detailRev}:${x.updatedAt}:${x.title}:${x.summary}:${x.liveFocus}:${x.stepDone}/${x.stepTotal}`).join('|')).slice(0, 16);
      if (clientRev && clientRev === rev) {
        return sendJson(res, 200, { ok: true, unchanged: true, rev });
      }
      return sendJson(res, 200, { ok: true, rev, models, conversations: list });
    }

    if (p === '/api/agy-native/read' && req.method === 'POST') {
      const b = await readJsonBody(req);
      const sid = String(b.id || '').trim();
      if (!sid) return sendJson(res, 400, { error: '缺会话 ID' });
      if (!agyReadState || typeof agyReadState !== 'object') agyReadState = {};
      if (b.unread === true) {
        agyReadState[sid] = 0;
      } else {
        agyReadState[sid] = Date.now() + 2000;
      }
      saveAgyReadState();
      return sendJson(res, 200, { ok: true });
    }

    if (p === '/api/agy-native/file' && req.method === 'GET') {
      const rawP = cleanUriToPath(String(url.searchParams.get('p') || '').trim());
      if (!rawP) return sendJson(res, 400, { error: '缺少文件路径' });
      let real = '';
      try { real = fs.realpathSync(rawP); } catch { return sendJson(res, 404, { error: '文件不存在或已移动' }); }
      const allowedRoots = [
        PROJECTS_DIR + '/',
        path.join(HOME, '.gemini') + '/',
        path.join(HOME, '.agents') + '/',
        path.join(HOME, '.claude') + '/',
        ...(Array.isArray(CONF.extra_code_roots) ? CONF.extra_code_roots.map((r) => String(r).replace(/\/+$/, '') + '/') : []),
      ];
      if (!allowedRoots.some((r) => real.startsWith(r)) || /\.env\b|secret|keychain|tokens\.json/i.test(path.basename(real))) {
        return sendJson(res, 403, { error: '该路径不在安全源码预览范围内' });
      }
      let stat;
      try { stat = fs.statSync(real); } catch { return sendJson(res, 404, { error: '无法读取文件状态' }); }
      if (!stat.isFile() || stat.size > 2 * 1024 * 1024) {
        return sendJson(res, 413, { error: '文件体积超出移动端预览上限' });
      }
      const content = fs.readFileSync(real, 'utf8');
      const allLines = content.split(/\r?\n/);
      const totalLines = allLines.length;
      const reqS = Math.max(1, parseInt(url.searchParams.get('s') || '0', 10) || 0);
      const reqE = Math.max(reqS, parseInt(url.searchParams.get('e') || '0', 10) || reqS);
      let sliceStart = 1;
      let sliceEnd = Math.min(totalLines, 260);
      if (reqS > 0) {
        sliceStart = Math.max(1, reqS - 28);
        sliceEnd = Math.min(totalLines, Math.max(reqE + 40, sliceStart + 220));
      }
      const lines = [];
      for (let ln = sliceStart; ln <= sliceEnd; ln++) {
        lines.push({ n: ln, text: allLines[ln - 1].slice(0, 320) });
      }
      return sendJson(res, 200, {
        ok: true,
        name: path.basename(real),
        path: real,
        totalLines,
        sliceStart,
        sliceEnd,
        highlightStart: reqS,
        highlightEnd: reqE,
        lines,
      });
    }

    if (p === '/api/agy-native/conversation' && req.method === 'GET') {
      const sid = String(url.searchParams.get('id') || '').trim();
      const clientRev = String(url.searchParams.get('rev') || '');
      const markRead = url.searchParams.get('markRead') === '1';
      if (!/^[0-9a-f-]{36}$/i.test(sid)) return sendJson(res, 400, { error: '会话 ID 格式不对' });

      const [conv, models] = await Promise.all([
        desktopConvRpc('GetConversation', { conversationId: sid }, 5000),
        getNativeModelOptions(),
      ]);
      const runState = conv?.state?.runState || '';
      const updateTime = conv?.state?.updateTime || '';
      const cached = nativeConvDetailCache.get(sid);
      const effectiveRun = isConvEffectivelyRunning(conv || { id: sid, state: { runState, updateTime } }, cached);
      if (markRead && !effectiveRun) {
        if (!agyReadState || typeof agyReadState !== 'object') agyReadState = {};
        agyReadState[sid] = Date.now() + 2000;
        saveAgyReadState();
      }

      // 命中后台热备内存（无论 idle 还是刚在 1.4s 内由后台预热过的 running），直接 1ms 秒回！
      if (cached && (
        (!effectiveRun && !cached.parsed?.bgRunning && updateTime && cached.updateTime === updateTime) ||
        (effectiveRun && Date.now() - cached.at < 1400)
      )) {
        cached.parsed.running = effectiveRun;
        cached.parsed.pinned = !!conv?.annotations?.pinned;
        cached.parsed.archived = !!conv?.annotations?.archived;
        if (conv?.annotations?.title) {
          cached.parsed.title = normalizeTechCasing(conv.annotations.title, { isTitle: true });
        }
        attachAndPrewarmConversationTts(cached.parsed, 2);
        const lastT = cached.parsed.turns?.[cached.parsed.turns.length - 1];
        const ttsFlag = lastT?.messages?.[lastT.messages.length - 1]?.ttsReady ? 't1' : 't0';
        const effectiveRev = `${cached.rev}_${ttsFlag}_v311`;
        if (clientRev && clientRev === effectiveRev) {
          return sendJson(res, 200, { ok: true, unchanged: true, rev: effectiveRev });
        }
        return sendJson(res, 200, { ok: true, rev: effectiveRev, models, conversation: cached.parsed });
      }

      const entry = await warmSingleConversation(conv || { id: sid, state: { runState, updateTime } });
      if (!entry?.parsed) return sendJson(res, 404, { error: '找不到该会话' });
      attachAndPrewarmConversationTts(entry.parsed, 2);
      const lastT2 = entry.parsed.turns?.[entry.parsed.turns.length - 1];
      const ttsFlag2 = lastT2?.messages?.[lastT2.messages.length - 1]?.ttsReady ? 't1' : 't0';
      const effectiveRev2 = `${entry.rev}_${ttsFlag2}_v311`;
      if (clientRev && clientRev === effectiveRev2) {
        return sendJson(res, 200, { ok: true, unchanged: true, rev: effectiveRev2 });
      }
      return sendJson(res, 200, { ok: true, rev: effectiveRev2, models, conversation: entry.parsed });
    }

    if (p === '/api/agy-native/send' && req.method === 'POST') {
      const b = await readJsonBody(req);
      let sid = String(b.id || '').trim();
      const text = String(b.text || '').trim();
      const quotes = Array.isArray(b.quotes) ? b.quotes.map((q) => String(q || '').trim()).filter(Boolean) : [];
      const annotations = Array.isArray(b.annotations)
        ? b.annotations
            .map((a) => ({ quote: String(a?.quote || '').trim(), note: String(a?.note || '').trim() }))
            .filter((a) => a.quote || a.note)
        : [];
      const hasStructuredAnnotations = annotations.some((a) => a.note);
      const imagePaths = Array.isArray(b.imagePaths) ? b.imagePaths.map((x) => String(x || '').trim()).filter(Boolean) : [];
      const requestedModel = String(b.model || '').trim();
      const cwd = String(b.cwd || '').trim();

      if (!text && !quotes.length && !annotations.length && !imagePaths.length) {
        return sendJson(res, 400, { error: '发送内容不能为空' });
      }

      let baseCfg = null;
      let fullTraj = null;
      if (sid) {
        fullTraj = await fetchFullCascadeTrajectory(sid);
        const steps = fullTraj?.steps || [];
        for (let i = steps.length - 1; i >= 0; i--) {
          if (steps[i]?.userInput?.userConfig) {
            baseCfg = JSON.parse(JSON.stringify(steps[i].userInput.userConfig));
            break;
          }
        }
      } else {
        const firstSeed = text || annotations[0]?.note || annotations[0]?.quote || quotes[0] || '图片分析';
        const created = await desktopConvRpc('CreateConversation', {
          title: shortConvTitle(firstSeed),
          tags: ['aitown-native', ...(cwd ? [`cwd:${cwd}`] : [])],
        }, 8000);
        sid = created?.conversation?.id || '';
        if (!sid) return sendJson(res, 502, { error: '创建桌面会话失败' });
      }

      if (!baseCfg) baseCfg = await ensureBaseCascadeConfig();
      if (requestedModel && baseCfg.plannerConfig) {
        baseCfg.plannerConfig.planModel = requestedModel;
      }

      const items = [];
      if (hasStructuredAnnotations) {
        annotations.forEach((ann, idx) => {
          if (ann.quote) {
            items.push({ item: { textBlock: { content: ann.quote, label: 'Quote' } } });
          }
          if (ann.note) {
            items.push({ text: `【批注 ${idx + 1}】${ann.note}\n` });
          }
        });
      } else {
        const plainQuotes = annotations.length ? annotations.map((a) => a.quote).filter(Boolean) : quotes;
        for (const q of plainQuotes) {
          items.push({ item: { textBlock: { content: q, label: 'Quote' } } });
        }
      }
      const finalText = (!b.id && cwd && text) ? `[工作目录：${cwd}]\n${text}` : text;
      if (finalText) {
        items.push({ text: finalText });
      }

      const media = [];
      for (const rawP of imagePaths.slice(0, 12)) {
        try {
          const real = fs.realpathSync(rawP);
          if (!real.startsWith(CHAT_UPLOAD_DIR + '/') && !real.startsWith(PROJECTS_DIR + '/') && !real.startsWith(path.join(HOME, '.gemini') + '/')) continue;
          const buf = fs.readFileSync(real);
          const ext = path.extname(real).toLowerCase();
          const mimeType = ext === '.png' ? 'image/png' : ext === '.webp' ? 'image/webp' : 'image/jpeg';
          media.push({
            mimeType,
            description: path.basename(real),
            displayName: path.basename(real),
            inlineData: buf.toString('base64'),
          });
        } catch {}
      }

      // 若当前会话正停在 ask_question 等待交互，自动通过 HandleCascadeUserInteraction 原生回执或取消阻塞
      if (fullTraj && Array.isArray(fullTraj.steps)) {
        for (let i = fullTraj.steps.length - 1; i >= 0; i--) {
          const ws = fullTraj.steps[i];
          if (ws?.status !== 'CORTEX_STEP_STATUS_WAITING') continue;
          const qs = extractAskQuestionData(ws);
          const trajectoryId = ws?.metadata?.sourceTrajectoryStepInfo?.trajectoryId || fullTraj.trajectoryId || '';
          const stepIndex = ws?.metadata?.sourceTrajectoryStepInfo?.stepIndex ?? i;
          if (qs && qs.length > 0 && trajectoryId) {
            if (!media.length && !quotes.length && qs.length === 1 && finalText) {
              const q0 = qs[0];
              const numMatch = /^(?:选|方案|选项|第)?\s*(\d+)\s*[号套项.)）]?$/.exec(finalText);
              const pickedIdx = numMatch ? (parseInt(numMatch[1], 10) - 1) : -1;
              const entry = {
                question: q0.question,
                options: q0.options,
                isMultiSelect: !!q0.isMultiSelect,
              };
              if (pickedIdx >= 0 && pickedIdx < q0.options.length) {
                entry.selectedOptionIds = [String(q0.options[pickedIdx].id || (pickedIdx + 1))];
              } else {
                entry.writeInResponse = finalText;
              }
              const interactRes = await desktopLsRpc('HandleCascadeUserInteraction', {
                cascadeId: sid,
                interaction: {
                  trajectoryId,
                  stepIndex,
                  askQuestion: { responses: [entry], cancelled: false },
                },
              }, 12000);
              if (interactRes.ok) {
                nativeConvDetailCache.delete(sid);
                audit({ action: 'agy.native.answer_question', ip, device, sid, stepIndex, text_head: cut(finalText, 120) });
                return sendJson(res, 200, { ok: true, id: sid, answeredQuestion: true });
              }
              log('[askq-err]', sid, interactRes.status, interactRes.error);
            }
            // 带图片、带引用或多题时：先取消单选挂起阻塞，再发送完整图文消息
            const cancelAskRes = await desktopLsRpc('HandleCascadeUserInteraction', {
              cascadeId: sid,
              interaction: {
                trajectoryId,
                stepIndex,
                askQuestion: { responses: [], cancelled: true },
              },
            }, 8000).catch((e) => ({ ok: false, error: e.message }));
            if (!cancelAskRes?.ok) log('[askq-cancel-err]', sid, cancelAskRes?.status, cancelAskRes?.error);
          }
          break;
        }
      }

      const prevUserSteps = Array.isArray(fullTraj?.steps)
        ? fullTraj.steps.filter((st) => {
            if (!st?.userInput) return false;
            const uItems = st.userInput.items || [];
            const hasTxt = uItems.some((it) => String(it?.text || it?.item?.textBlock?.content || '').trim());
            const hasMed = Array.isArray(st.userInput.media) && st.userInput.media.length > 0;
            return hasTxt || hasMed;
          }).length
        : null;
      const sendStartMs = Date.now();
      const sendRes = await desktopLsRpc('SendUserCascadeMessage', {
        cascadeId: sid,
        items,
        media,
        cascadeConfig: baseCfg,
      }, 120000);

      if (!sendRes.ok) {
        return sendJson(res, 502, { error: sendRes.error || '发送至桌面 Antigravity 失败' });
      }
      const qArr = agyPendingQueue.get(sid) || [];
      qArr.push({
        id: `queued_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`,
        text: finalText || text,
        quotes: hasStructuredAnnotations ? [] : (annotations.length ? annotations.map((a) => a.quote).filter(Boolean) : quotes),
        annotations: hasStructuredAnnotations ? annotations : [],
        images: imagePaths.slice(0, 12).map((rawP) => ({
          alt: path.basename(rawP),
          path: rawP,
          url: `/api/local-img?p=${encodeURIComponent(rawP)}`,
        })),
        createdAt: new Date().toISOString(),
        sendStartMs,
        expectUserCount: typeof prevUserSteps === 'number' ? (prevUserSteps + qArr.length + 1) : undefined,
        atMs: Date.now(),
      });
      agyPendingQueue.set(sid, qArr);
      nativeConvDetailCache.delete(sid);
      audit({ action: 'agy.native.send', ip, device, sid, images: media.length, quotes: quotes.length, text_head: cut(finalText, 120) });
      return sendJson(res, 200, { ok: true, id: sid });
    }

    if (p === '/api/agy-native/stop' && req.method === 'POST') {
      const b = await readJsonBody(req);
      const sid = String(b.id || '').trim();
      if (!sid) return sendJson(res, 400, { error: '缺会话 ID' });
      agyManualStopAt.set(sid, Date.now());
      nativeConvDetailCache.delete(sid);
      agyPendingQueue.delete(sid);
      agyRunningGraceUntil.delete(sid);
      try {
        const fullTraj = await fetchFullCascadeTrajectory(sid);
        const steps = fullTraj?.steps || [];
        for (let i = steps.length - 1; i >= 0; i--) {
          if (steps[i]?.status === 'CORTEX_STEP_STATUS_WAITING') {
            const trajectoryId = steps[i]?.metadata?.sourceTrajectoryStepInfo?.trajectoryId || fullTraj?.trajectoryId || '';
            const stepIndex = steps[i]?.metadata?.sourceTrajectoryStepInfo?.stepIndex ?? i;
            if (trajectoryId) {
              const rUnlock = await desktopLsRpc('HandleCascadeUserInteraction', {
                cascadeId: sid,
                interaction: { trajectoryId, stepIndex, askQuestion: { responses: [], cancelled: true } },
              }, 5000);
              if (b.unlockOnly === true) {
                return sendJson(res, 200, { ok: rUnlock.ok, unlocked: true, error: rUnlock.error || '' });
              }
            }
            break;
          }
        }
      } catch {}
      const r = await desktopLsRpc('CancelCascadeInvocation', { cascadeId: sid }, 8000);
      return sendJson(res, 200, { ok: r.ok });
    }

    if (p === '/api/agy-native/annotate' && req.method === 'POST') {
      const b = await readJsonBody(req);
      const sid = String(b.id || '').trim();
      if (!sid || !b.annotations) return sendJson(res, 400, { error: '参数不全' });
      nativeConvDetailCache.delete(sid);
      const updated = await desktopConvRpc('UpdateConversation', {
        conversationId: sid,
        annotations: b.annotations,
      }, 6000);
      return sendJson(res, 200, { ok: !!updated, conversation: updated });
    }

    if (p === '/api/agy-native/transcribe' && req.method === 'POST') {
      const extRaw = String(url.searchParams.get('ext') || 'm4a').toLowerCase().replace(/[^a-z0-9]/g, '');
      const ext = ['m4a', 'wav', 'mp3', 'aac', 'caf', 'webm'].includes(extRaw) ? extRaw : 'm4a';
      const cascadeId = String(url.searchParams.get('cid') || '').trim();
      const preCursorText = String(url.searchParams.get('pre') || '');
      const buf = await readBody(req, 20 * 1024 * 1024);
      if (!buf.length) return sendJson(res, 400, { error: '没有收到录音数据' });
      const audioPath = path.join(os.tmpdir(), `agy_voice_${Date.now()}_${crypto.randomBytes(3).toString('hex')}.${ext}`);
      try {
        fs.writeFileSync(audioPath, buf, { mode: 0o600 });
        const text = await transcribeViaOfficialAgy(audioPath, { cascadeId, preCursorText });
        if (!text) return sendJson(res, 502, { error: '未识别到清晰语音，请再说一次' });
        audit({ action: 'agy.native.transcribe', ip, device, bytes: buf.length, engine: 'google-agy-official' });
        return sendJson(res, 200, { ok: true, engine: 'google-agy-official', text });
      } catch (e) {
        return sendJson(res, 502, { error: e.message || '谷歌官方语音转写失败' });
      } finally {
        try { fs.unlinkSync(audioPath); } catch {}
      }
    }

    // 小组件与灵动岛实时快照接口（聚合 Antigravity 活跃对话 + 真实步骤进度 + 未读新回复 + 审片 + 主机实况 + 排班）
    if (p === '/api/widget/snapshot' && req.method === 'GET') {
      const formatRelAgo = (ms) => {
        if (!ms || ms <= 0) return '';
        const sec = Math.max(0, Math.floor((Date.now() - ms) / 1000));
        if (sec < 60) return '刚刚';
        const min = Math.floor(sec / 60);
        if (min < 60) return `${min}分钟前`;
        const hr = Math.floor(min / 60);
        if (hr < 24) return `${hr}小时前`;
        return `${Math.floor(hr / 24)}天前`;
      };
      const formatZhTokens = (n) => {
        const v = Number(n || 0);
        if (!v || v <= 0) return '0';
        if (v >= 1e8) return `${(v / 1e8).toFixed(2)} 亿`;
        if (v >= 1e4) return `${Math.round(v / 1e4).toLocaleString('en-US')} 万`;
        return v.toLocaleString('en-US');
      };
      const cleanWidgetSnippet = (raw, maxLen = 46) => {
        let s = cleanListPreviewText(String(raw || ''));
        // 把裸本地路径浓缩成干净文件名，防止小组件暴露本地绝对路径
        s = s.replace(/(?:file:\/\/)?\/(?:Users|Volumes|tmp|private)\/[^\s,，。；;)]+/g, (m) => path.basename(m));
        if (/^(?:why|\?|？|\.+)$/i.test(s.trim())) return '';
        return cut(s.trim(), maxLen);
      };
      const extractConvLiveMeta = (sid, entry) => extractGlobalConvLiveMeta(sid, entry);

      const getQuotaFast = async () => {
        if (cachedLiveQuota.val && Date.now() - cachedLiveQuota.t < 45e3) {
          if (Date.now() - cachedLiveQuota.t > 12e3) {
            getLiveAntigravityQuota().catch(() => null);
          }
          return cachedLiveQuota.val;
        }
        return Promise.race([
          getLiveAntigravityQuota().catch(() => cachedLiveQuota.val),
          new Promise((r) => setTimeout(() => r(cachedLiveQuota.val), 1600)),
        ]);
      };

      const getFFProjectsFast = async () => {
        const cfg = loadFinalFinalConfig();
        if (!cfg.baseUrl || !cfg.adminKey) {
          try {
            const bundles = await scanLocalReviewProjects();
            return bundles.map((b) => b.project);
          } catch {
            return [];
          }
        }
        if (ffProjectsCache.data?.projects && Date.now() - ffProjectsCache.ts < 30e3) {
          if (Date.now() - ffProjectsCache.ts > 10e3) {
            ffUpstream('GET', '/api/projects').then((r) => {
              if (r.status === 200) {
                const signed = (Array.isArray(r.data?.projects) ? r.data.projects : []).map((proj) =>
                  sanitizeFFProjectForApp(proj, r.adminKey)
                );
                ffProjectsCache = { ts: Date.now(), data: { ok: true, media_base: r.baseUrl, projects: signed } };
              }
            }).catch(() => null);
          }
          return ffProjectsCache.data.projects;
        }
        try {
          const r = await Promise.race([
            ffUpstream('GET', '/api/projects'),
            new Promise((resolve) => setTimeout(() => resolve({ status: 0 }), 1800)),
          ]);
          if (r && r.status === 200) {
            const signed = (Array.isArray(r.data?.projects) ? r.data.projects : []).map((proj) =>
              sanitizeFFProjectForApp(proj, r.adminKey)
            );
            ffProjectsCache = { ts: Date.now(), data: { ok: true, media_base: r.baseUrl, projects: signed } };
            return signed;
          }
        } catch {}
        return ffProjectsCache.data?.projects || [];
      };

      const [convRes, ov, liveRes, schedRes, svFeedRes, liveQuota, ffList] = await Promise.all([
        desktopConvRpc('ListConversations', { pageSize: 24, includeArchived: false }, 2500).catch(() => null),
        overview().catch(() => null),
        upstream(TOWN, 'GET', '/api/live', { timeout: 2200 }).then((r) => (r.status === 200 ? upJson(r) : null)).catch(() => null),
        upstream(TOWN, 'GET', '/api/schedule', { timeout: 2200 }).then((r) => (r.status === 200 ? upJson(r) : null)).catch(() => null),
        SV_EXPLICIT_ENABLED
          ? upstream(SV_API, 'GET', '/api/review/feed', { timeout: 2200 }).then((r) => (r.status === 200 ? upJson(r) : null)).catch(() => null)
          : Promise.resolve(null),
        getQuotaFast(),
        getFFProjectsFast(),
      ]);

      const rawList = (convRes?.conversations || []).filter((c) => !c?.annotations?.archived);
      // 对正在运行但内存缓存超过 1.5s 的会话主动做一次热同步，保证步骤与焦点实时准确
      await Promise.all(rawList.slice(0, 8).map(async (c) => {
        const cached = nativeConvDetailCache.get(c.id);
        const running = isConvEffectivelyRunning(c, cached);
        if ((running && (!cached || Date.now() - cached.at > 1500)) || (!cached && rawList.indexOf(c) < 5)) {
          await warmSingleConversation(c).catch(() => null);
        }
      }));

      let unreadCount = 0;
      const allMapped = rawList.map((c) => {
        const cached = nativeConvDetailCache.get(c.id);
        const running = isConvEffectivelyRunning(c, cached);
        const updatedAt = c?.state?.updateTime || c?.metadata?.createTime || null;
        const utMs = updatedAt ? (Date.parse(updatedAt) || 0) : 0;
        const readMs = Number(agyReadState?.[c.id] ?? (utMs < Date.now() - 2 * 3600e3 ? utMs + 1 : 0));
        const answered = !running && utMs > readMs && (cached ? cached.lastRole !== 'user' : true);
        if (answered) unreadCount++;

        const meta = running
          ? extractConvLiveMeta(c.id, cached)
          : { focus: '', stepDone: 0, stepTotal: 0, turnStartedAt: null, stageTag: '', waitingConfirm: false, subTaskCount: 0, latestReplyText: '' };
        const rawTitle = c?.annotations?.title || c?.state?.summary || '新对话';
        const cleanTitle = cleanConvTitle(
          String(rawTitle).replace(/(?:file:\/\/)?\/(?:Users|Volumes|tmp)\/[^\s]+/g, (m) => path.basename(m)),
          '新对话'
        );
        const fullResultSummary = cleanWidgetSnippet(cached?.latestPreview || meta.latestReplyText || c?.state?.summary || '', 68);
        const idleSnippet = cleanWidgetSnippet(cached?.latestPreview || c?.state?.summary || '', 48) || (answered ? '已生成最新回复，点击查看' : '点击继续对话');
        const timeNote = running ? (meta.waitingConfirm ? '等确认' : '运行中') : (answered ? '新回复' : formatRelAgo(utMs));

        return {
          id: c.id,
          title: cut(cleanTitle, 26),
          running,
          answered,
          focus: running ? (cleanWidgetSnippet(meta.focus, 50) || '正在执行推理与工具调用…') : idleSnippet,
          stepDone: meta.stepDone,
          stepTotal: meta.stepTotal,
          timeNote,
          stageTag: running ? (meta.stageTag || '') : '',
          waitingConfirm: Boolean(running && meta.waitingConfirm),
          subTaskCount: running ? Number(meta.subTaskCount || 0) : 0,
          resultSummary: !running ? (fullResultSummary || idleSnippet) : cleanWidgetSnippet(meta.latestReplyText || meta.focus || '', 68),
          turnStartedAt: meta.turnStartedAt || updatedAt || c?.metadata?.createTime || null,
          updatedAt,
          createdAt: c?.metadata?.createTime || null,
          _utMs: utMs,
        };
      });

      // 排序优先级：正在运行 > 未读新回复 > 最近更新
      allMapped.sort((a, b) => {
        if (a.running !== b.running) return a.running ? -1 : 1;
        if (a.answered !== b.answered) return a.answered ? -1 : 1;
        return b._utMs - a._utMs;
      });
      const convs = allMapped.slice(0, 5).map(({ _utMs, ...rest }) => rest);
      const agyRunningCount = allMapped.filter((c) => c.running).length;

      // 主机矩阵实时 CPU/GPU 负载（优先读取上游集群，未启动集群探针时自动展示本机 Mac 实时负载）
      const fleetMap = liveRes?.fleet || {};
      const dynamicEntries = Object.values(fleetMap);
      let hosts = [];
      if (dynamicEntries.length > 0) {
        hosts = dynamicEntries.slice(0, 4).map((m) => {
          const id = String(m.id || 'local');
          const label = String(m.name || id);
          const isGpu = id.includes('5090') || id.includes('3090') || Boolean(m?.ov && !m.ov.vram_unified);
          const online = !!m.online;
          let metric = '待命', loadPct = 0, memPct = 0;
          if (online) {
            if (isGpu && typeof m?.ov?.gpu === 'number') {
              loadPct = Math.max(0, Math.min(100, Math.round(m.ov.gpu)));
              metric = `GPU ${loadPct}%`;
            } else if (typeof m?.ov?.cpu === 'number') {
              loadPct = Math.max(0, Math.min(100, Math.round(m.ov.cpu)));
              metric = `CPU ${loadPct}%`;
            } else {
              metric = m.busy ? '忙碌' : '在线';
              loadPct = m.busy ? 45 : 6;
            }
            if (Array.isArray(m?.ov?.vram) && Number(m.ov.vram[1]) > 0) {
              memPct = Math.max(0, Math.min(100, Math.round((Number(m.ov.vram[0]) / Number(m.ov.vram[1])) * 100)));
            } else if (Array.isArray(m?.ov?.mem) && Number(m.ov.mem[1]) > 0) {
              memPct = Math.max(0, Math.min(100, Math.round((Number(m.ov.mem[0]) / Number(m.ov.mem[1])) * 100)));
            }
          }
          const isLocalId = id === 'local' || id === 'studio';
          const busy = Boolean(online && (m.busy || loadPct >= 35 || (isLocalId && agyRunningCount > 0)));
          const taskTag = !online ? '离线' : (isLocalId && agyRunningCount > 0 ? `跑 ${agyRunningCount} 项任务` : (m.assignment ? cut(String(m.assignment), 12) : '在线'));
          return { id, name: label, online, metric, loadPct, memPct, busy, taskTag };
        });
      } else {
        const cores = Math.max(1, os.cpus()?.length || 8);
        const cpuPct = Math.max(1, Math.min(100, Math.round((os.loadavg()[0] / cores) * 100)));
        const totMem = os.totalmem() || 1;
        const memPct = Math.max(1, Math.min(100, Math.round(((totMem - os.freemem()) / totMem) * 100)));
        hosts = [{
          id: 'local',
          name: os.hostname().split('.')[0] || '本机',
          online: true,
          metric: `CPU ${cpuPct}%`,
          loadPct: cpuPct,
          memPct,
          busy: cpuPct >= 35 || agyRunningCount > 0,
          taskTag: agyRunningCount > 0 ? `跑 ${agyRunningCount} 项任务` : '本机在线',
        }];
      }

      // 下一件排班（东八区时钟）
      let nextTime = '';
      let nextName = '';
      try {
        const items = Array.isArray(schedRes?.items) ? schedRes.items : [];
        const shNow = new Date(Date.now() + 8 * 3600e3);
        const nowMin = shNow.getUTCHours() * 60 + shNow.getUTCMinutes();
        let best = null;
        for (const it of items) {
          for (const tStr of (it.times_text || [])) {
            const [hs, ms] = String(tStr).split(':');
            const h = parseInt(hs, 10), m = parseInt(ms, 10);
            if (Number.isNaN(h) || Number.isNaN(m)) continue;
            let delta = h * 60 + m - nowMin;
            if (delta <= 0) delta += 1440;
            if (!best || delta < best.delta) {
              best = { delta, time: `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}`, name: String(it.name || '') };
            }
          }
        }
        if (best) { nextTime = best.time; nextName = best.name; }
      } catch {}

      let todayTokens = 0;
      let todayCostUsd = 0;
      try {
        const activeUsageFile = fs.existsSync(USAGE_FILE) ? USAGE_FILE : FALLBACK_USAGE_FILE;
        const u = readJson(activeUsageFile, null);
        const days = u?.days || [];
        if (days.length > 0) {
          const last = days[days.length - 1];
          todayTokens = Number(last?.total_tokens || last?.tokens || 0);
          todayCostUsd = Number(last?.cost_usd || last?.cost || 0);
        }
      } catch {}
      const todayCostCny = todayCostUsd > 0 ? todayCostUsd * 7.2 : 0;
      const todayCostText = todayCostCny <= 0 ? '' : (todayCostCny >= 1 ? `¥${Math.round(todayCostCny)}` : `¥${todayCostCny.toFixed(1)}`);

      // 官方双池配额（若重置时刻已过，自动修正为 100% 满额）
      let quotaObj = null;
      if (liveQuota) {
        const nowMs = Date.now();
        const fiveRstMs = liveQuota.gemini5hReset ? (Date.parse(liveQuota.gemini5hReset) || 0) : 0;
        const weekRstMs = liveQuota.geminiWeeklyReset ? (Date.parse(liveQuota.geminiWeeklyReset) || 0) : 0;
        const fiveRem = (fiveRstMs > 0 && fiveRstMs <= nowMs) ? 100 : Number(liveQuota.gemini5hRemainingPct ?? 100);
        const weekRem = (weekRstMs > 0 && weekRstMs <= nowMs) ? 100 : Number(liveQuota.geminiWeeklyRemainingPct ?? 100);
        quotaObj = {
          plan: liveQuota.tierName || '订阅配额',
          fiveRemainingPct: Math.max(0, Math.min(100, fiveRem)),
          fiveUsedPct: Math.max(0, Math.min(100, Math.round((100 - fiveRem) * 10) / 10)),
          fiveResetAt: liveQuota.gemini5hReset || null,
          weeklyRemainingPct: Math.max(0, Math.min(100, weekRem)),
          weeklyUsedPct: Math.max(0, Math.min(100, Math.round((100 - weekRem) * 10) / 10)),
          weeklyResetAt: liveQuota.geminiWeeklyReset || null,
          rescueRemainingPct: Math.max(0, Math.min(100, Number(liveQuota.claudeRemainingPct ?? 100))),
        };
      }

      // FinalFinal 横屏成片审片 + 短视频待审聚合（与主 App 审片 Tab 角标 100% 同源）
      const svItems = Array.isArray(svFeedRes?.items) ? svFeedRes.items : (Array.isArray(svFeedRes) ? svFeedRes : []);
      const svPendingCount = svItems.filter((x) => !x.approved && !x.published).length;
      const validFF = Array.isArray(ffList) ? ffList : [];
      let ffPendingCount = 0;
      let ffModifyingCount = 0;
      let ffUploadingCount = 0;
      let ffOpenCommentsTotal = 0;
      const mappedFF = validFF.map((proj) => {
        const approved = String(proj?.status || '').toLowerCase() === 'approved';
        const upVer = String(proj?.uploading_version || '').trim();
        const openCnt = Math.max(0, Number(proj?.open_comment_count || 0));
        if (upVer) ffUploadingCount++;
        if (!approved) {
          ffOpenCommentsTotal += openCnt;
          if (openCnt === 0) ffPendingCount++;
          else ffModifyingCount++;
        }
        const state = upVer ? 'uploading' : (approved ? 'approved' : (openCnt === 0 ? 'pending' : 'modifying'));
        const rank = state === 'uploading' ? 0 : (state === 'pending' ? 1 : (state === 'modifying' ? 2 : 3));
        return {
          shareToken: String(proj?.share_token || ''),
          title: cut(String(proj?.title || '未命名成片').trim(), 24),
          versionLabel: upVer || String(proj?.latest_version || 'V1'),
          state,
          openCommentCount: openCnt,
          updatedAt: proj?.updated_at || null,
          _rank: rank,
          _ts: proj?.updated_at ? (Date.parse(proj.updated_at) || 0) : 0,
        };
      }).filter((x) => x.shareToken);
      mappedFF.sort((a, b) => (a._rank !== b._rank ? a._rank - b._rank : b._ts - a._ts));
      const topFFProjects = mappedFF.slice(0, 3).map(({ _rank, _ts, ...rest }) => rest);

      const toReviewCount = ffPendingCount + svPendingCount;
      const issueItems = ov?.issues?.items || [];
      const badIssue = issueItems.find((x) => x.level === 'bad') || issueItems[0] || null;
      const hubRunningCount = (ov?.hub?.running || []).length;
      const totalRunning = agyRunningCount + hubRunningCount;

      return sendJson(res, 200, {
        ok: true,
        conversations: convs,
        runningConvs: totalRunning,
        unreadCount,
        toReviewCount,
        waitingCount: Number(ov?.issues?.bad || 0) + Number(ov?.hub?.queue?.awaiting || 0),
        topIssue: badIssue ? `${badIssue.name}${badIssue.detail ? ' · ' + badIssue.detail : ''}` : '',
        topIsProblem: !!(badIssue && badIssue.level === 'bad'),
        hosts,
        nextTime,
        nextName,
        machinesOnline: hosts.filter((h) => h.online).length,
        machinesTotal: hosts.length,
        todayTokens,
        todayTokensText: formatZhTokens(todayTokens),
        todayCostUsd,
        todayCostText,
        planLabel: liveQuota?.tierName || '订阅配额',
        quota: quotaObj,
        ffReview: {
          pendingCount: ffPendingCount,
          modifyingCount: ffModifyingCount,
          uploadingCount: ffUploadingCount,
          openCommentsTotal: ffOpenCommentsTotal,
          svPendingCount,
          headline: topFFProjects[0] || null,
          topProjects: topFFProjects.slice(0, 2),
        },
        updatedAt: new Date().toISOString(),
      });
    }

    // 官方 Antigravity Web 工作台（可选本地 :8889）直连配置下发
    if (p === '/api/agy/boot' && req.method === 'GET') {
      const agyAuthFile = CONF.agy_remote_auth_file ? String(CONF.agy_remote_auth_file) : path.join(CONF_DIR, 'agy-remote-auth.json');
      const agyAuth = readJson(agyAuthFile, null);
      const exp = Date.now() + TOKEN_DAYS * 86400e3;
      const sig = agyAuth?.secret
        ? crypto.createHmac('sha256', String(agyAuth.secret)).update(String(exp)).digest('hex')
        : '';
      let lanIp = '127.0.0.1';
      try {
        const nets = os.networkInterfaces();
        for (const list of Object.values(nets)) {
          for (const ni of list || []) {
            if (ni && ni.family === 'IPv4' && !ni.internal && (ni.address.startsWith('192.168.') || ni.address.startsWith('10.'))) {
              lanIp = ni.address;
              break;
            }
          }
        }
      } catch {}
      const hostName = os.hostname() || 'localhost';
      const wanUrl = String(CONF.agy_wan_url || '');
      let cookieDomain = 'localhost';
      if (wanUrl) {
        try { cookieDomain = new URL(wanUrl).hostname || 'localhost'; } catch {}
      }
      return sendJson(res, 200, {
        ok: true,
        lanIpUrl: `http://${lanIp}:8889/`,
        lanHostUrl: `http://${hostName}:8889/`,
        wanUrl,
        cookieName: 'agy_auth',
        cookieValue: sig ? `${exp}.${sig}` : '',
        cookieDomain,
        expiresAt: exp,
      });
    }

    // 会话汇总（优先外部 :8884，未启动时自动原生扫描本机 Antigravity / Claude Code / Codex CLI 会话）
    if (p === '/api/sessions/list') {
      if (await isServiceListening(CS, 3000)) return relay(res, await csGet('/api/sessions'));
      return sendJson(res, 200, await sessionsList(2000));
    }
    if (p === '/api/sessions/detail') {
      if (await isServiceListening(CS, 3000)) {
        const qs = new URLSearchParams();
        for (const k of ['m', 'sid', 'agent', 'limit', 'refresh']) if (url.searchParams.has(k)) qs.set(k, url.searchParams.get(k));
        return relay(res, await csGet('/api/session?' + qs, 30000));
      }
      const sid = String(url.searchParams.get('sid') || '');
      const limit = Number(url.searchParams.get('limit') || 60);
      return sendJson(res, 200, readLocalCliSessionDetail(sid, limit));
    }
    if (p === '/api/sessions/stream') {
      if (await isServiceListening(CS, 3000)) {
        const qs = new URLSearchParams();
        for (const k of ['m', 'sid']) if (url.searchParams.has(k)) qs.set(k, url.searchParams.get(k));
        return csStream(req, res, '?' + qs);
      }
      res.writeHead(200, { 'content-type': 'text/event-stream; charset=utf-8', 'cache-control': 'no-store', connection: 'keep-alive', ...SEC });
      res.write('event: ping\ndata: {}\n\n');
      return res.end();
    }
    if (p === '/api/sessions/status') {
      if (await isServiceListening(CS, 3000)) return relay(res, await csGet('/api/public/status'));
      const loc = scanLocalCliSessions(20);
      return sendJson(res, 200, { ok: true, counts: loc.counts, machines: loc.machines });
    }

    // Gemini 绘画直出、本地会话图片/视频代理、聊天传图与豆包语音识别
    if (p === '/api/local-img' && (req.method === 'GET' || req.method === 'HEAD')) {
      const resolved = resolveAllowedMediaFile(url.searchParams.get('p'), IMG_EXT_RE);
      if (resolved.error) return sendJson(res, resolved.status || 400, { error: resolved.error });
      const { real, st } = resolved;
      const wantW = Math.min(2048, Math.max(0, Number(url.searchParams.get('w') || 0)));
      if (wantW >= 120 && (st.size > 160 * 1024 || wantW <= 480) && /\.(png|jpe?g|webp)$/i.test(real)) {
        const key = sha(`${real}:${Math.round(st.mtimeMs)}:${wantW}`).slice(0, 24) + '.jpg';
        const cached = path.join(IMG_CACHE_DIR, key);
        if (!fs.existsSync(cached)) {
          await run('/usr/bin/sips', ['-s', 'format', 'jpeg', '-s', 'formatOptions', '82', '-Z', String(wantW), real, '--out', cached], 15000);
        }
        if (fs.existsSync(cached)) {
          return sendBody(res, 200, fs.readFileSync(cached), 'image/jpeg', { 'cache-control': 'private, max-age=86400' });
        }
      }
      const ext = path.extname(real).toLowerCase();
      const mime = ext === '.jpg' || ext === '.jpeg' ? 'image/jpeg' : ext === '.webp' ? 'image/webp' : ext === '.gif' ? 'image/gif' : 'image/png';
      return sendBody(res, 200, fs.readFileSync(real), mime, { 'cache-control': 'private, max-age=86400' });
    }
    if (p === '/api/local-video-thumb' && (req.method === 'GET' || req.method === 'HEAD')) {
      const resolved = resolveAllowedMediaFile(url.searchParams.get('p'), VIDEO_EXT_RE);
      if (resolved.error) return sendJson(res, resolved.status || 400, { error: resolved.error });
      const { real, st } = resolved;
      const [jpgFp, meta] = await Promise.all([
        ensureVideoThumbJpg(real, st),
        probeVideoMetaAsync(real, st),
      ]);
      if (!jpgFp || !fs.existsSync(jpgFp)) return sendJson(res, 404, { error: '无法提取视频封面' });
      return sendBody(res, 200, fs.readFileSync(jpgFp), 'image/jpeg', {
        'cache-control': 'private, max-age=86400',
        'x-video-duration': String(meta?.duration || 0),
        'x-video-width': String(meta?.width || 0),
        'x-video-height': String(meta?.height || 0),
      });
    }
    if (p === '/api/local-video' && (req.method === 'GET' || req.method === 'HEAD')) {
      const resolved = resolveAllowedMediaFile(url.searchParams.get('p'), VIDEO_EXT_RE);
      if (resolved.error) return sendJson(res, resolved.status || 400, { error: resolved.error });
      const { real, st } = resolved;
      const ext = path.extname(real).toLowerCase();
      const forceMobile = url.searchParams.get('mobile') === '1';
      const meta = await probeVideoMetaAsync(real, st);
      const needTranscode = ext === '.webm'
        || forceMobile
        || !isIosNativePlayableMeta(meta)
        || st.size > 65 * 1024 * 1024
        || (isPublic(req) && st.size > 30 * 1024 * 1024);
      // 非 iOS 硬解编码（ProRes/10bit-422/WebM）或超大高码率视频：自动走 Apple Silicon 硬件转出 H.264 720p +faststart
      if (needTranscode) {
        const mobFp = await ensureCompatibleMobileMp4(real, st);
        if (mobFp && fs.existsSync(mobFp)) {
          return sendAudioStream(req, res, mobFp, 'video/mp4');
        }
      }
      const mime = ext === '.mov' ? 'video/quicktime' : 'video/mp4';
      return sendAudioStream(req, res, real, mime);
    }
    if (p === '/api/chat/upload' && req.method === 'POST') {
      const extRaw = String(url.searchParams.get('ext') || 'jpg').toLowerCase().replace(/[^a-z0-9]/g, '');
      const ext = ['png', 'jpg', 'jpeg', 'webp'].includes(extRaw) ? extRaw : 'jpg';
      const buf = await readBody(req, 16 * 1024 * 1024);
      if (!buf.length) return sendJson(res, 400, { error: '没有收到图片内容' });
      const fname = `${Date.now()}_${crypto.randomBytes(4).toString('hex')}.${ext}`;
      const dst = path.join(CHAT_UPLOAD_DIR, fname);
      fs.writeFileSync(dst, buf, { mode: 0o600 });
      audit({ action: 'chat.upload', ip, device, bytes: buf.length, file: fname });
      return sendJson(res, 200, { ok: true, path: dst, url: `/api/local-img?p=${encodeURIComponent(dst)}` });
    }
    if (p === '/api/asr' && req.method === 'POST') {
      const extRaw = String(url.searchParams.get('ext') || 'm4a').toLowerCase().replace(/[^a-z0-9]/g, '');
      const ext = ['m4a', 'wav', 'mp3', 'aac', 'caf'].includes(extRaw) ? extRaw : 'm4a';
      const buf = await readBody(req, 20 * 1024 * 1024);
      if (!buf.length) return sendJson(res, 400, { error: '没有收到录音数据' });
      const base = path.join(os.tmpdir(), `aitown_asr_${Date.now()}_${crypto.randomBytes(3).toString('hex')}`);
      const audioPath = `${base}.${ext}`;
      const srtPath = `${base}.srt`;
      try {
        fs.writeFileSync(audioPath, buf, { mode: 0o600 });
        try {
          const agyText = await transcribeViaOfficialAgy(audioPath);
          if (agyText) {
            return sendJson(res, 200, { ok: true, engine: 'google-agy-official', text: agyText });
          }
        } catch {}
        const r = await upstream(ASR_PORT, 'POST', '/transcribe', {
          headers: { 'content-type': 'application/json' },
          body: JSON.stringify({
            audio: audioPath,
            out: srtPath,
            hotwords: ['Antigravity', 'Gemini', 'Claude', 'Codex', 'Premiere', 'Blender', 'SwiftUI', 'Xcode'],
          }),
          timeout: 35000,
        });
        const d = upJson(r) || {};
        if (r.status !== 200 || !d.ok || !fs.existsSync(srtPath)) {
          return sendJson(res, 502, { error: d.error || '语音识别没有返回结果' });
        }
        const srt = fs.readFileSync(srtPath, 'utf8');
        const lines = srt.split(/\r?\n/)
          .map((l) => l.trim())
          .filter((l) => l && !/^\d+$/.test(l) && !l.includes('-->'));
        return sendJson(res, 200, { ok: true, text: lines.join('，').replace(/，，+/g, '，').replace(/([。！？，])，/g, '$1') });
      } finally {
        try { fs.unlinkSync(audioPath); } catch {}
        try { fs.unlinkSync(srtPath); } catch {}
      }
    }
    if (p === '/api/tts/voices' && req.method === 'GET') {
      return sendJson(res, 200, { ok: true, defaultVoice: 'default-female', voices: TTS_PRESET_VOICES });
    }
    if (p === '/api/tts/prepare' && req.method === 'POST') {
      const b = await readJsonBody(req);
      const rawText = typeof b.text === 'string' ? b.text : '';
      if (!rawText.trim()) return sendJson(res, 400, { error: '没有可朗读的文字' });
      const resolved = resolveTtsVoice(b.voice, b.engine);
      // 1. 优先命中后台已预合成完毕的整条单一音频（零碎段、带真实总时长、0 秒直出）
      const fullHit = inspectFullTtsCache(rawText, resolved.voice, resolved.engine);
      if (fullHit?.ready) {
        return sendJson(res, 200, {
          ok: true,
          fullReady: true,
          voice: resolved.voice,
          engine: resolved.engine,
          duration: fullHit.duration,
          totalChars: fullHit.cleanText.length,
          segments: [{
            index: 0,
            text: fullHit.cleanText,
            key: fullHit.key,
            cached: true,
            full: true,
            duration: fullHit.duration,
            url: fullHit.url,
          }],
        });
      }

      // 2. 尚未整条合成完时：后台同步启动整条拼接合成留存，同时返回粗粒度分块供当前立即开播
      const cleanText = cleanTextForTts(rawText, 4800);
      ensureFullMessageTts(rawText, resolved.voice, resolved.engine, false).catch(() => {});
      const rawSegs = splitForFullSynthesis(cleanText, 165);
      const segments = rawSegs.map((segText, index) => {
        const key = ttsCacheKey(segText, resolved.voice, resolved.engine);
        const fp = path.join(TTS_CACHE_DIR, `${key}.m4a`);
        const cached = fs.existsSync(fp) && fs.statSync(fp).size > 256;
        return {
          index,
          text: segText,
          key,
          cached,
          url: `/api/tts/audio/${key}.m4a`,
        };
      });
      if (segments[0] && !segments[0].cached) {
        ensureTtsSegmentAudio(segments[0].text, resolved.voice, resolved.engine, true).catch(() => {});
      }
      if (segments[1] && !segments[1].cached) {
        ensureTtsSegmentAudio(segments[1].text, resolved.voice, resolved.engine, false).catch(() => {});
      }
      return sendJson(res, 200, {
        ok: true,
        fullReady: false,
        voice: resolved.voice,
        engine: resolved.engine,
        totalChars: cleanText.length,
        segments,
      });
    }
    if (p === '/api/tts/speak' && req.method === 'POST') {
      const b = await readJsonBody(req);
      const segText = typeof b.text === 'string' ? b.text.trim() : '';
      if (!segText) return sendJson(res, 400, { error: '段落文字不能为空' });
      const resolved = resolveTtsVoice(b.voice, b.engine);
      const priority = b.priority !== false;
      if (b.full === true) {
        const fullOut = await ensureFullMessageTts(segText, resolved.voice, resolved.engine, priority);
        if (!fullOut.ok || !fullOut.path || !fs.existsSync(fullOut.path)) {
          return sendJson(res, 502, { error: fullOut.error || '整条语音合成失败' });
        }
        return sendAudioStream(req, res, fullOut.path, 'audio/mp4');
      }
      const out = await ensureTtsSegmentAudio(segText.slice(0, 800), resolved.voice, resolved.engine, priority);
      if (!out.ok || !out.path || !fs.existsSync(out.path)) {
        return sendJson(res, 502, { error: out.error || '语音合成失败' });
      }
      return sendAudioStream(req, res, out.path, out.mime || 'audio/mp4');
    }
    if (p === '/api/tts/prewarm-today' && req.method === 'POST') {
      const b = await readJsonBody(req);
      const resolved = resolveTtsVoice(b.voice, b.engine);
      const convRes = await desktopConvRpc('ListConversations', { pageSize: 80, includeArchived: true }, 8000);
      const convs = convRes?.conversations || [];
      const tzOffsetMs = 8 * 3600e3;
      const todayStr = new Date(Date.now() + tzOffsetMs).toISOString().slice(0, 10);
      const results = [];
      for (const c of convs) {
        const utStr = c?.state?.updateTime || c?.metadata?.createTime || '';
        const utMs = Date.parse(utStr) || 0;
        if (!utMs) continue;
        const localDateStr = new Date(utMs + tzOffsetMs).toISOString().slice(0, 10);
        if (localDateStr !== todayStr) continue;

        const entry = await warmSingleConversation(c).catch(() => null);
        const parsed = entry?.parsed;
        if (!parsed || !Array.isArray(parsed.turns)) continue;
        const title = cleanConvTitle(c?.annotations?.title || c?.state?.summary || '对话', '对话');

        // 取该会话最新一条已生成的 assistant 主消息（以及最新一条非空消息，若不同则一并预合成）
        const asstTurns = parsed.turns.filter((t) => t.role === 'assistant' && Array.isArray(t.messages) && t.messages.length > 0);
        const latestAsstTurn = asstTurns[asstTurns.length - 1];
        const latestAsstMsg = latestAsstTurn?.messages?.[latestAsstTurn.messages.length - 1];
        if (latestAsstMsg?.text?.trim()) {
          const r = await ensureFullMessageTts(latestAsstMsg.text, resolved.voice, resolved.engine, false);
          results.push({
            id: c.id,
            title,
            msgId: latestAsstMsg.id,
            ok: r.ok,
            cached: !!r.cached,
            chars: r.chars || 0,
            duration: r.duration || 0,
            url: r.url || '',
            error: r.error || '',
          });
        }
      }
      return sendJson(res, 200, { ok: true, date: todayStr, count: results.length, items: results });
    }
    if ((mm = p.match(/^\/api\/tts\/audio\/((?:full_)?[a-f0-9]{16,40})\.(m4a|wav)$/)) && (req.method === 'GET' || req.method === 'HEAD')) {
      const key = mm[1];
      const m4aFp = path.join(TTS_CACHE_DIR, `${key}.m4a`);
      const wavFp = path.join(TTS_CACHE_DIR, `${key}.wav`);
      if (fs.existsSync(m4aFp) && fs.statSync(m4aFp).size > 256) {
        return sendAudioStream(req, res, m4aFp, 'audio/mp4');
      }
      if (fs.existsSync(wavFp) && fs.statSync(wavFp).size > 256) {
        return sendAudioStream(req, res, wavFp, 'audio/wav');
      }
      const pending = ttsInflight.get(key);
      if (pending) {
        const out = await pending;
        if (out?.ok && out.path && fs.existsSync(out.path)) {
          return sendAudioStream(req, res, out.path, out.mime || 'audio/mp4');
        }
      }
      return sendJson(res, 404, { error: '该语音片段尚未生成或已过期' });
    }
    if ((mm = p.match(/^\/paint\/f\/([\w.-]+)$/)) && (req.method === 'GET' || req.method === 'HEAD')) {
      const name = decodeURIComponent(mm[1]);
      if (name.includes('..') || name.includes('/') || !/\.(png|jpe?g|webp|gif)$/i.test(name)) return sendJson(res, 400, { error: '文件名不对' });
      const fp = path.join(PAINT_DIR, name);
      if (!fs.existsSync(fp)) return sendJson(res, 404, { error: '没有这张画' });
      const ext = path.extname(name).toLowerCase();
      const mime = ext === '.jpg' || ext === '.jpeg' ? 'image/jpeg' : ext === '.webp' ? 'image/webp' : ext === '.gif' ? 'image/gif' : 'image/png';
      return sendBody(res, 200, fs.readFileSync(fp), mime, { 'cache-control': 'private, max-age=86400' });
    }
    if (p === '/api/paint' && req.method === 'POST') {
      const b = await readJsonBody(req);
      if (!available.local) return sendJson(res, 400, { error: '本机上的 Gemini CLI (agy) 当前不可用' });
      const prompt = typeof b.prompt === 'string' ? b.prompt.trim() : '';
      if (!prompt || prompt.length > 10000) return sendJson(res, 400, { error: '绘画描述不能为空，也别超过一万字' });
      if (jobs.filter((j) => j.status === 'running').length >= MAX_PAR) return sendJson(res, 429, { error: `同时最多 ${MAX_PAR} 个，等前面的跑完` });
      const cwd = b.cwd ? await checkCwd('local', b.cwd) : PROJECTS_DIR;
      const model = resolveRequestedModel(b.model) || MODEL;
      const created = await desktopConvRpc('CreateConversation', {
        title: shortConvTitle(prompt, '画图 · '),
        model,
        tags: ['aitown-mobile', 'aitown-paint', `cwd:${cwd}`],
        prompt: [{ text: buildDesktopPrompt(prompt, 'read', cwd, true, true) }],
      }, 15000);
      const preCreatedSid = created?.conversation?.id || null;
      const j = startJob({ machine: 'local', cwd, prompt, mode: 'read', model, resumeSid: null, preCreatedSid, desktopNative: !!preCreatedSid, prevMaxStep: -1, appDataDir: 'antigravity', device, ip, forcePaint: true });
      return sendJson(res, 200, jobView(j));
    }

    // Gemini / Claude 新开 / 续
    if (p === '/api/claude/projects') return sendJson(res, 200, await claudeProjects());
    if (p === '/api/claude/jobs' && req.method === 'GET') return sendJson(res, 200, jobs.slice(-50).reverse().map((j) => jobView(j)));
    if ((mm = p.match(/^\/api\/claude\/jobs\/([\w]+)$/)) && req.method === 'GET') {
      const j = jobs.find((x) => x.id === mm[1]);
      return j ? sendJson(res, 200, jobView(j, true)) : sendJson(res, 404, { error: '没有这个任务' });
    }
    if ((mm = p.match(/^\/api\/claude\/jobs\/([\w]+)\/stop$/)) && req.method === 'POST') {
      const j = jobs.find((x) => x.id === mm[1]);
      if (!j) return sendJson(res, 404, { error: '没有这个任务' });
      if (j.status !== 'running') return sendJson(res, 409, { error: '这个任务已经结束了' });
      j.status = 'stopped'; j.error = '手动停止'; killJob(j); saveJobs(true);
      audit({ action: 'claude.stop', id: j.id, ip, device, machine: j.machine });
      return sendJson(res, 200, { message: '已停止', job: jobView(j) });
    }
    if ((p === '/api/claude/new' || p === '/api/claude/resume') && req.method === 'POST') {
      const b = await readJsonBody(req);
      const machine = machineOf(b.machine);
      if (!machine || !available[machine]) return sendJson(res, 400, { error: '这台机器现在不能开会话' });
      const mode = ['read', 'edit', 'plan'].includes(b.mode) ? b.mode : b.mode == null ? 'read' : null;
      if (!mode) return sendJson(res, 400, { error: 'mode 只能是 read、edit 或 plan' });
      const model = resolveRequestedModel(b.model);
      if (!model) return sendJson(res, 400, { error: '模型标识格式不合法' });
      const prompt = typeof b.prompt === 'string' ? b.prompt.trim() : '';
      if (!prompt || prompt.length > 20000) return sendJson(res, 400, { error: '要说的话不能为空，也别超过两万字' });
      const running = jobs.filter((j) => j.status === 'running').length;
      if (running >= MAX_PAR) return sendJson(res, 429, { error: `同时最多 ${MAX_PAR} 个，等前面的跑完` });
      if (jobs.filter((j) => j.started >= dayStart()).length >= MAX_DAY) return sendJson(res, 429, { error: `今天已经开了 ${MAX_DAY} 个，明天再来` });
      let cwd, sid = null, preCreatedSid = null, desktopNative = false, prevMaxStep = -1, appDataDir = 'antigravity';
      const wantPaint = PAINT_RE.test(prompt);
      const isLocalMachine = Boolean(MACHINES[machine]?.local);
      if (p === '/api/claude/new') {
        cwd = await checkCwd(machine, b.cwd);
        if (isLocalMachine) {
          const created = await desktopConvRpc('CreateConversation', {
            title: shortConvTitle(prompt),
            model,
            tags: ['aitown-mobile', `cwd:${cwd}`],
            prompt: [{ text: buildDesktopPrompt(prompt, mode, cwd, wantPaint && mode !== 'edit', true) }],
          }, 15000);
          preCreatedSid = created?.conversation?.id || null;
          desktopNative = !!preCreatedSid;
        }
      } else {
        const reqSid = String(b.sid || '');
        if (!/^[0-9a-f-]{36}$/i.test(reqSid)) return sendJson(res, 400, { error: 'sid 不对' });
        if (jobs.some((j) => j.status === 'running' && (j.sid === reqSid || j.resume_of === reqSid))) return sendJson(res, 409, { error: '这个会话正在跑，等它停下再续' });
        const d = await sessionsList(0).catch(() => null);
        const s = (d?.sessions || []).find((x) => x.sid === reqSid && machineOf(x.machine) === machine);
        const convInfo = isLocalMachine ? await desktopConvRpc('GetConversation', { conversationId: reqSid }) : null;
        if (convInfo?.state?.runState === 'RUN_STATE_RUNNING') {
          return sendJson(res, 409, { error: '这个会话正在跑，等它停下再续' });
        }
        const agyCliBrain = isLocalMachine && fs.existsSync(path.join(HOME, '.gemini/antigravity-cli/brain', reqSid));
        const agyDesktopBrain = isLocalMachine && fs.existsSync(path.join(HOME, '.gemini/antigravity/brain', reqSid));
        const prevJob = jobs.slice().reverse().find((j) => j.sid === reqSid || j.resume_of === reqSid);
        if (!s && !convInfo?.id && !agyCliBrain && !agyDesktopBrain && !prevJob) {
          return sendJson(res, 404, { error: '会话汇总里找不到这个会话' });
        }
        if (convInfo?.id) {
          desktopNative = true;
          prevMaxStep = getTranscriptDelta(reqSid, -1).maxStep;
        } else if (agyCliBrain && !agyDesktopBrain) {
          appDataDir = 'antigravity-cli';
        }
        sid = reqSid;
        const ours = jobs.some((j) => (j.sid === reqSid || j.resume_of === reqSid) && j.status !== 'running' && j.finished && j.finished >= ((s?.lastActivity) || 0) - 5000);
        if (s?.status === 'busy' && !ours && !convInfo?.id && !agyDesktopBrain) return sendJson(res, 409, { error: '这个会话正在跑，等它停下再续' });
        const tagCwd = (convInfo?.metadata?.tags || []).find((t) => typeof t === 'string' && t.startsWith('cwd:'))?.slice(4) || '';
        const fallbackCwd = [b.cwd, tagCwd, s?.cwd, prevJob?.cwd, PROJECTS_DIR].find((c) => typeof c === 'string' && c.startsWith(PROJECTS_DIR)) || PROJECTS_DIR;
        cwd = await checkCwd(machine, isLocalMachine ? fallbackCwd : (b.cwd || s?.cwd || prevJob?.cwd));
      }
      const j = startJob({ machine, cwd, prompt, mode, model, resumeSid: sid, preCreatedSid, desktopNative, prevMaxStep, appDataDir, device, ip });
      return sendJson(res, 200, jobView(j));
    }
    if (p.startsWith('/api/claude/')) return sendJson(res, 404, { error: '没有这个接口' });

    // Token 用量（首次访问若尚未生成本机统计，现场调用内置 usage_collect.py 实时产出）
    if (p === '/api/usage' && req.method === 'GET') {
      let st = null;
      try { st = fs.statSync(USAGE_FILE); } catch {}
      if (!st) {
        const r = refreshUsage(31);
        await r.promise;
        try { st = fs.statSync(USAGE_FILE); } catch {}
      } else if (Date.now() - st.mtimeMs > 20 * 60e3) {
        refreshUsage(93);
      }
      const target = st ? USAGE_FILE : (fs.existsSync(FALLBACK_USAGE_FILE) ? FALLBACK_USAGE_FILE : '');
      if (!target) return sendJson(res, 503, { error: '用量正在初始化采集' });
      const mtime = st ? st.mtimeMs : fs.statSync(target).mtimeMs;
      return sendBody(res, 200, fs.readFileSync(target), 'application/json; charset=utf-8', { 'x-usage-updated': String(Math.round(mtime)) });
    }
    if (p === '/api/usage/refresh' && req.method === 'POST') {
      const r = refreshUsage();
      audit({ action: 'usage.refresh', ip, device, started: r.started });
      if (r.started) return sendJson(res, 202, { message: '已开始刷新' });
      return sendJson(res, r.reason === '已经在刷新' ? 202 : 409, { message: r.reason, error: r.reason === '已经在刷新' ? undefined : r.reason });
    }

    if (p === '/api/overview') return sendJson(res, 200, await overview());

    // 桌面总控台代理（当 :8880 仍在启动中或未启动时，直接返回基于 Node os 的实时本机兜底数据与过渡页，零 502）
    if (p.startsWith('/api/hub/')) {
      if (!(await isServiceListening(TOWN, 1500))) return handleTownFallback(req, res, p);
      if (req.method === 'POST') { const b = await readBody(req); audit({ action: 'town.hub', ip, device, path: p }); return proxyStream(req, res, TOWN, req.url, b.length ? b : Buffer.from('{}')); }
      if (req.method === 'GET' || req.method === 'HEAD') return proxyStream(req, res, TOWN, req.url);
    }
    if (req.method === 'GET' || req.method === 'HEAD') {
      if (!(await isServiceListening(TOWN, 1500))) return handleTownFallback(req, res, p);
      return proxyStream(req, res, TOWN, req.url);
    }
    return sendJson(res, 405, { error: '不支持这个操作' });
  } catch (e) {
    const isTimeout = e?.name === 'TimeoutError' || e?.name === 'AbortError' || e?.code === 23 || e?.code === 'ABORT_ERR';
    const rawCode = Number.isInteger(e?.statusCode) ? e.statusCode : (Number.isInteger(e?.code) ? e.code : 0);
    const code = isTimeout ? 504 : (rawCode >= 400 && rawCode <= 599 ? rawCode : 500);
    if (code === 500 || isTimeout) log('[error]', p, e?.stack || e);
    if (!res.headersSent) {
      sendJson(res, code, { error: isTimeout ? '上游响应超时，请稍后重试' : (code === 500 ? '网关出错了' : (e?.message || '请求失败')) });
    } else {
      res.end();
    }
  }
});
server.requestTimeout = 0;
server.headersTimeout = 30000;
server.keepAliveTimeout = 65000;
server.listen(PORT, '0.0.0.0', () => {
  log(`[gate] 已启动 0.0.0.0:${PORT}（工作目录根：${PROJECTS_DIR}，本地审片仓：${REVIEW_DISPLAY_DIR}）`);
  if (INITIAL_PW_STATE.autoGenerated) {
    log(`[gate] 首次启动已自动生成随机访问口令（已保存至 ${PASSWORD_FILE}）：${INITIAL_PW_STATE.pw}`);
  }
  ensureManagedWebConsole().catch(() => {});
  isServiceListening(CS, 3000).then((ok) => { if (ok) csLogin(); }).catch(() => {});
});
process.on('exit', stopManagedWebConsole);
for (const s of ['SIGTERM', 'SIGINT']) process.on(s, () => { stopManagedWebConsole(); saveTokens(true); saveJobs(true); process.exit(0); });
