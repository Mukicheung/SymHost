#!/usr/bin/env node
/**
 * Antigravity Web (agy-web) — 零依赖跨平台安装与运维总控 (ops.mjs)
 * 原生支持：macOS (launchd)、Linux / WSL2 (systemd)、Windows PC (Startup + 后台守护)
 * 安全特性：纯 Node 解析/写入 .env（彻底杜绝空格、$、& 注入与崩溃）+ XML/引号严格转义 + 随机强口令
 */
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import net from 'node:net';
import http from 'node:http';
import crypto from 'node:crypto';
import readline from 'node:readline';
import { execFileSync, spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const APP_DIR = path.dirname(fileURLToPath(import.meta.url));
const ENV_EXAMPLE = path.join(APP_DIR, '.env.example');
const ENV_FILE = path.join(APP_DIR, '.env');
const AUTH_STATE_FILE = path.join(APP_DIR, 'auth-state.json');
const GEN_DIR = path.join(APP_DIR, 'generated-services');
const PLATFORM = process.platform; // 'darwin' | 'linux' | 'win32'
const HOME = os.homedir();
const LOG_DIR = PLATFORM === 'darwin'
  ? path.join(HOME, 'Library', 'Logs', 'agy-web')
  : path.join(APP_DIR, 'logs');
const PID_FILE = path.join(LOG_DIR, 'agy-web.pid');
const VALID_THEMES = ['default-light', 'obsidian-dark', 'warm-studio'];

fs.mkdirSync(LOG_DIR, { recursive: true });

function xmlEscape(str) {
  return String(str)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;');
}

function systemdQuote(str) {
  return '"' + String(str).replace(/\\/g, '\\\\').replace(/"/g, '\\"') + '"';
}

function formatEnvValue(val) {
  const s = String(val ?? '');
  if (s === '') return '';
  if (/[\s#$&'"\\`!()|;<>?]/.test(s)) {
    return '"' + s.replace(/\\/g, '\\\\').replace(/"/g, '\\"').replace(/\n/g, '\\n') + '"';
  }
  return s;
}

function parseEnvFile(fp) {
  const out = {};
  if (!fs.existsSync(fp)) return out;
  for (const raw of fs.readFileSync(fp, 'utf8').split(/\r?\n/)) {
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
    out[k] = v;
  }
  return out;
}

function writeEnvUpdates(fp, updates) {
  const baseText = fs.existsSync(fp)
    ? fs.readFileSync(fp, 'utf8')
    : (fs.existsSync(ENV_EXAMPLE) ? fs.readFileSync(ENV_EXAMPLE, 'utf8') : '');
  const seen = new Set();
  const lines = baseText.split(/\r?\n/).map((line) => {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith('#')) return line;
    const eq = line.indexOf('=');
    if (eq <= 0) return line;
    const k = line.slice(0, eq).trim();
    if (Object.prototype.hasOwnProperty.call(updates, k)) {
      seen.add(k);
      return `${k}=${formatEnvValue(updates[k])}`;
    }
    return line;
  });
  for (const [k, v] of Object.entries(updates)) {
    if (!seen.has(k)) {
      lines.push(`${k}=${formatEnvValue(v)}`);
    }
  }
  fs.writeFileSync(fp, lines.join('\n').replace(/\n+$/, '\n'), { mode: 0o600 });
}

function generateStrongPassword() {
  return crypto.randomBytes(12).toString('base64url');
}

function probeTcp(host, port, timeoutMs = 400) {
  return new Promise((resolve) => {
    const s = net.connect({ host, port: Number(port) });
    let done = false;
    const finish = (ok) => {
      if (done) return;
      done = true;
      s.destroy();
      resolve(ok);
    };
    s.setTimeout(timeoutMs);
    s.on('connect', () => finish(true));
    s.on('timeout', () => finish(false));
    s.on('error', () => finish(false));
  });
}

function httpGetStatus(urlStr, timeoutMs = 3000) {
  return new Promise((resolve) => {
    const req = http.get(urlStr, { timeout: timeoutMs }, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => {
        const body = Buffer.concat(chunks).toString('utf8');
        let json = null;
        try { json = JSON.parse(body); } catch (_) {}
        resolve({ ok: true, code: res.statusCode || 0, body, json, headers: res.headers });
      });
    });
    req.on('timeout', () => { req.destroy(); resolve({ ok: false, code: 0, body: '', json: null, headers: {} }); });
    req.on('error', () => resolve({ ok: false, code: 0, body: '', json: null, headers: {} }));
  });
}

function askLine(rl, promptText) {
  return new Promise((resolve) => rl.question(promptText, (ans) => resolve(ans.trim())));
}

function getCandidateDaemonDirs(envCfg) {
  const dirs = [];
  const add = (p) => { if (p && !dirs.includes(p)) dirs.push(p); };
  if (envCfg.AGY_DAEMON_DIR) add(envCfg.AGY_DAEMON_DIR);
  add(path.join(HOME, '.gemini', 'antigravity', 'daemon'));
  if (process.env.USERPROFILE) add(path.join(process.env.USERPROFILE, '.gemini', 'antigravity', 'daemon'));
  if (PLATFORM === 'linux' && fs.existsSync('/mnt/c/Users')) {
    const skip = new Set(['Public', 'Default', 'Default User', 'All Users']);
    try {
      for (const u of fs.readdirSync('/mnt/c/Users')) {
        if (!skip.has(u)) {
          const d = path.join('/mnt/c/Users', u, '.gemini', 'antigravity', 'daemon');
          if (fs.existsSync(d)) add(d);
        }
      }
    } catch (_) {}
  }
  return dirs;
}

async function detectDesktopHubStatus(envCfg) {
  let hubCount = 0;
  for (const dir of getCandidateDaemonDirs(envCfg)) {
    if (!fs.existsSync(dir)) continue;
    let files = [];
    try { files = fs.readdirSync(dir).filter((n) => /^hub_.*\.json$/i.test(n)); } catch (_) { continue; }
    for (const n of files) {
      hubCount++;
      try {
        const h = JSON.parse(fs.readFileSync(path.join(dir, n), 'utf8'));
        if (h && h.httpPort && (await probeTcp('127.0.0.1', Number(h.httpPort), 300))) {
          return { online: true, hubCount, detail: `PID ${h.pid || '-'} / 端口 ${h.httpPort} (${n})` };
        }
      } catch (_) {}
    }
  }
  return { online: false, hubCount, detail: '' };
}

function checkMacTccWarning() {
  if (PLATFORM !== 'darwin') return;
  const norm = APP_DIR.replace(/\\/g, '/');
  const tccDirs = ['Downloads', 'Desktop', 'Documents'].map((d) => path.join(HOME, d));
  const hitTcc = tccDirs.some((d) => norm === d || norm.startsWith(d + '/'));
  const hitVolumes = norm.startsWith('/Volumes/');
  if (hitTcc || hitVolumes) {
    console.log('[提示] 检测到当前目录位于 macOS 受保护目录或外置卷 (' + APP_DIR + ')。');
    console.log('       若 LaunchAgent 后台自启受 macOS TCC 权限拦截，建议将目录迁移至 ~/srv/agy-web 后重新运行 ./setup.sh。');
  }
}

function generateServiceTemplates(cfg) {
  fs.mkdirSync(GEN_DIR, { recursive: true });
  const nodeBin = process.execPath;
  const nodeDir = path.dirname(nodeBin);
  const serverJs = path.join(APP_DIR, 'server.js');
  const port = String(cfg.PORT || '8889');
  const theme = VALID_THEMES.includes(cfg.AGY_THEME) ? cfg.AGY_THEME : 'default-light';
  const proxy = String(cfg.PROXY_SERVER || '');

  if (PLATFORM === 'darwin') {
    const plistPath = path.join(GEN_DIR, 'io.opensource.agy-web.plist');
    const pathEnv = `${nodeDir}:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin`;
    const plistXml = [
      '<?xml version="1.0" encoding="UTF-8"?>',
      '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">',
      '<plist version="1.0">',
      '<dict>',
      '  <key>Label</key><string>io.opensource.agy-web</string>',
      '  <key>ProgramArguments</key>',
      '  <array>',
      `    <string>${xmlEscape(nodeBin)}</string>`,
      `    <string>${xmlEscape(serverJs)}</string>`,
      '  </array>',
      `  <key>WorkingDirectory</key><string>${xmlEscape(APP_DIR)}</string>`,
      '  <key>EnvironmentVariables</key>',
      '  <dict>',
      `    <key>HOME</key><string>${xmlEscape(HOME)}</string>`,
      `    <key>PATH</key><string>${xmlEscape(pathEnv)}</string>`,
      `    <key>PORT</key><string>${xmlEscape(port)}</string>`,
      `    <key>AGY_THEME</key><string>${xmlEscape(theme)}</string>`,
      `    <key>PROXY_SERVER</key><string>${xmlEscape(proxy)}</string>`,
      '  </dict>',
      '  <key>RunAtLoad</key><true/>',
      '  <key>KeepAlive</key><true/>',
      '  <key>ThrottleInterval</key><integer>5</integer>',
      `  <key>StandardOutPath</key><string>${xmlEscape(path.join(LOG_DIR, 'agy-web.log'))}</string>`,
      `  <key>StandardErrorPath</key><string>${xmlEscape(path.join(LOG_DIR, 'agy-web.err.log'))}</string>`,
      '</dict>',
      '</plist>',
      ''
    ].join('\n');
    fs.writeFileSync(plistPath, plistXml, 'utf8');
    return plistPath;
  }

  if (PLATFORM === 'win32') {
    const cmdPath = path.join(GEN_DIR, 'run-agy-web.cmd');
    const vbsPath = path.join(GEN_DIR, 'agy-web-startup.vbs');
    const logOut = path.join(LOG_DIR, 'agy-web.log');
    const logErr = path.join(LOG_DIR, 'agy-web.err.log');
    fs.writeFileSync(cmdPath, [
      '@echo off',
      `cd /d "${APP_DIR}"`,
      `"${nodeBin}" "${serverJs}" >> "${logOut}" 2>> "${logErr}"`,
      ''
    ].join('\r\n'), 'utf8');
    const escapedCmd = cmdPath.replace(/"/g, '""');
    fs.writeFileSync(vbsPath, [
      'Set WshShell = CreateObject("WScript.Shell")',
      `WshShell.Run """${escapedCmd}""", 0, False`,
      ''
    ].join('\r\n'), 'utf8');
    return vbsPath;
  }

  const unitPath = path.join(GEN_DIR, 'agy-web.service');
  const unitText = [
    '[Unit]',
    'Description=Antigravity Web 3-Column Gateway (agy-web)',
    'After=network-online.target',
    'Wants=network-online.target',
    '',
    '[Service]',
    'Type=simple',
    `WorkingDirectory=${systemdQuote(APP_DIR)}`,
    `EnvironmentFile=-${systemdQuote(ENV_FILE)}`,
    `ExecStart=${systemdQuote(nodeBin)} ${systemdQuote(serverJs)}`,
    'Restart=always',
    'RestartSec=5',
    '',
    '[Install]',
    'WantedBy=default.target',
    ''
  ].join('\n');
  fs.writeFileSync(unitPath, unitText, 'utf8');
  return unitPath;
}

async function doSetup(args) {
  const explicitNonInteractive = args.includes('--non-interactive');
  console.log('==========================================================');
  console.log('  Antigravity Web (agy-web) · 零依赖一键配置向导');
  console.log(`  运行环境: ${PLATFORM} (${os.arch()}) | Node ${process.version}`);
  console.log(`  工作目录: ${APP_DIR}`);
  console.log('==========================================================');

  checkMacTccWarning();

  const existingEnv = parseEnvFile(ENV_FILE);
  const hubInfo = await detectDesktopHubStatus(existingEnv);
  if (hubInfo.online) {
    console.log(`[检查] 检测到本机 Antigravity 桌面端在线: ${hubInfo.detail}`);
  } else {
    console.log('[提示] 当前暂未检测到运行中的 Antigravity 桌面端（启动网关后将展示三栏待机引导页，桌面端一打开自动接管）。');
  }

  let autoProxy = '';
  for (const p of [7897, 7890, 10808, 10809]) {
    if (await probeTcp('127.0.0.1', p, 150)) {
      autoProxy = `http://127.0.0.1:${p}`;
      break;
    }
  }

  const generatedPw = generateStrongPassword();
  let port = existingEnv.PORT || '8889';
  let pass = existingEnv.AGY_PASSWORD || '';
  let theme = VALID_THEMES.includes(existingEnv.AGY_THEME) ? existingEnv.AGY_THEME : 'default-light';
  let proxy = existingEnv.PROXY_SERVER !== undefined ? existingEnv.PROXY_SERVER : autoProxy;
  let hostLabel = existingEnv.AGY_HOST_LABEL || os.hostname();
  let newlyGeneratedPw = false;

  if (!fs.existsSync(ENV_FILE) || !pass) {
    if (!explicitNonInteractive) {
      let inPort = '';
      let inPass = '';
      let inTheme = '';
      let inProxy = '';
      let inLabel = '';

      if (process.stdin.isTTY) {
        const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
        try {
          console.log('\n── 交互式配置（直接回车采用括号内默认值）──');
          inPort = await askLine(rl, `1) 服务监听端口 [${port}]: `);
          inPass = await askLine(rl, `2) 外网登录强口令 [回车自动生成 ${generatedPw}]: `);
          inTheme = await askLine(rl, `3) 默认主题 (default-light / obsidian-dark / warm-studio) [${theme}]: `);
          const proxyHint = proxy || '留空自动探测/断路器直连';
          inProxy = await askLine(rl, `4) 本机 HTTP 代理地址 [${proxyHint}]: `);
          inLabel = await askLine(rl, `5) 页面显示机器名称 [${hostLabel}]: `);
        } finally {
          rl.close();
        }
      } else {
        // 兼容管道喂参（printf 'port\npw\ntheme\nproxy\nlabel\n' | ./setup.sh）与 </dev/null 空输入
        let piped = '';
        try { piped = fs.readFileSync(0, 'utf8'); } catch (_) {}
        if (piped.length > 0) {
          const lines = piped.split(/\r?\n/);
          inPort = (lines[0] || '').trim();
          inPass = (lines[1] || '').trim();
          inTheme = (lines[2] || '').trim();
          inProxy = (lines[3] || '').trim();
          inLabel = (lines[4] || '').trim();
        }
      }

      if (inPort && /^\d+$/.test(inPort)) port = inPort;
      if (inPass) {
        pass = inPass;
      } else if (!pass) {
        pass = generatedPw;
        newlyGeneratedPw = true;
      }
      if (VALID_THEMES.includes(inTheme)) theme = inTheme;
      if (inProxy) proxy = inProxy;
      if (inLabel) hostLabel = inLabel;
    } else if (!pass) {
      pass = generatedPw;
      newlyGeneratedPw = true;
    }

    writeEnvUpdates(ENV_FILE, {
      PORT: port,
      AGY_PASSWORD: pass,
      AGY_THEME: theme,
      PROXY_SERVER: proxy,
      AGY_HOST_LABEL: hostLabel
    });
    console.log(`[配置] 已安全写入环境文件: ${ENV_FILE}`);
  } else {
    console.log(`[配置] 保留现有环境文件: ${ENV_FILE}`);
  }

  let finalPwToDisplay = newlyGeneratedPw ? pass : '';
  if (!fs.existsSync(AUTH_STATE_FILE)) {
    const authPw = pass || generateStrongPassword();
    if (!finalPwToDisplay) finalPwToDisplay = authPw;
    const authData = {
      password: authPw,
      secret: crypto.randomBytes(32).toString('hex'),
      createdAt: new Date().toISOString()
    };
    fs.writeFileSync(AUTH_STATE_FILE, JSON.stringify(authData, null, 2) + '\n', { mode: 0o600 });
    console.log('[安全] 已生成本机独立会话签名密钥 auth-state.json');
  }

  const finalCfg = parseEnvFile(ENV_FILE);
  const svcFile = generateServiceTemplates(finalCfg);
  console.log(`[服务] 已生成本机自启服务配置: ${svcFile}`);
  console.log('[依赖] 100% 零第三方 npm 依赖，无需执行 npm install！');

  if (finalPwToDisplay) {
    console.log('\n==========================================================');
    console.log('  请妥善保存自动生成的外网访问强口令：');
    console.log(`  外网登录口令:  ${finalPwToDisplay}`);
    console.log('  (局域网直连免密；外网经隧道/反代访问时凭此口令登录)');
    console.log('==========================================================');
  }

  const cmdPrefix = PLATFORM === 'win32' ? '.\\ops.ps1' : './ops.sh';
  console.log('\n安装配置完成！后续管理命令：');
  console.log(`  ${cmdPrefix} start            # 注册自启并后台启动服务`);
  console.log(`  ${cmdPrefix} health           # 全链路连通性与主题体检`);
  console.log(`  ${cmdPrefix} theme            # 查看或切换三套默认主题`);
  console.log(`  ${cmdPrefix} reset-password   # 重置外网访问强口令`);
}

async function waitForPortReady(port, maxWaitMs = 5000) {
  const deadline = Date.now() + maxWaitMs;
  while (Date.now() < deadline) {
    const res = await httpGetStatus(`http://127.0.0.1:${port}/health`, 800);
    if (res.ok && res.code === 200) return res;
    await new Promise((r) => setTimeout(r, 250));
  }
  return { ok: false, code: 0 };
}

async function doStart() {
  const cfg = parseEnvFile(ENV_FILE);
  const port = Number(cfg.PORT || 8889);
  const theme = VALID_THEMES.includes(cfg.AGY_THEME) ? cfg.AGY_THEME : 'default-light';
  checkMacTccWarning();
  const svcSrc = generateServiceTemplates(cfg);

  if (PLATFORM === 'darwin') {
    const laDir = path.join(HOME, 'Library', 'LaunchAgents');
    const dst = path.join(laDir, 'io.opensource.agy-web.plist');
    fs.mkdirSync(laDir, { recursive: true });
    fs.copyFileSync(svcSrc, dst);
    const uid = typeof process.getuid === 'function' ? process.getuid() : 501;
    try { execFileSync('launchctl', ['bootout', `gui/${uid}/io.opensource.agy-web`], { stdio: 'ignore' }); } catch (_) {}
    execFileSync('launchctl', ['bootstrap', `gui/${uid}`, dst], { stdio: 'inherit' });
  } else if (PLATFORM === 'win32') {
    await doStop(true);
    const startupDir = path.join(process.env.APPDATA || path.join(HOME, 'AppData', 'Roaming'), 'Microsoft', 'Windows', 'Start Menu', 'Programs', 'Startup');
    if (fs.existsSync(startupDir)) {
      try { fs.copyFileSync(svcSrc, path.join(startupDir, 'agy-web-startup.vbs')); } catch (_) {}
    }
    const outFd = fs.openSync(path.join(LOG_DIR, 'agy-web.log'), 'a');
    const errFd = fs.openSync(path.join(LOG_DIR, 'agy-web.err.log'), 'a');
    const child = spawn(process.execPath, [path.join(APP_DIR, 'server.js')], {
      cwd: APP_DIR,
      detached: true,
      windowsHide: true,
      stdio: ['ignore', outFd, errFd]
    });
    fs.writeFileSync(PID_FILE, String(child.pid), 'utf8');
    child.unref();
  } else {
    const userUnitDir = path.join(HOME, '.config', 'systemd', 'user');
    fs.mkdirSync(userUnitDir, { recursive: true });
    fs.copyFileSync(svcSrc, path.join(userUnitDir, 'agy-web.service'));
    execFileSync('systemctl', ['--user', 'daemon-reload'], { stdio: 'inherit' });
    execFileSync('systemctl', ['--user', 'enable', '--now', 'agy-web.service'], { stdio: 'inherit' });
  }

  const probe = await waitForPortReady(port, 5000);
  if (probe.ok && probe.code === 200) {
    console.log(`[已启动] agy-web 监听就绪: http://127.0.0.1:${port} (默认主题: ${theme})`);
  } else {
    console.error(`[告警] 服务已提交启动，但 5 秒内未探测到 127.0.0.1:${port} 响应，请执行 logs 查看原因。`);
    checkMacTccWarning();
    process.exitCode = 1;
  }
}

async function doStop(silent = false) {
  if (PLATFORM === 'darwin') {
    const uid = typeof process.getuid === 'function' ? process.getuid() : 501;
    try { execFileSync('launchctl', ['bootout', `gui/${uid}/io.opensource.agy-web`], { stdio: 'ignore' }); } catch (_) {}
    if (!silent) console.log('[已停止] io.opensource.agy-web');
  } else if (PLATFORM === 'win32') {
    if (fs.existsSync(PID_FILE)) {
      const pid = Number(fs.readFileSync(PID_FILE, 'utf8').trim());
      if (pid > 0) {
        try { process.kill(pid); } catch (_) {}
      }
      try { fs.unlinkSync(PID_FILE); } catch (_) {}
    }
    const startupVbs = path.join(process.env.APPDATA || '', 'Microsoft', 'Windows', 'Start Menu', 'Programs', 'Startup', 'agy-web-startup.vbs');
    if (fs.existsSync(startupVbs)) {
      try { fs.unlinkSync(startupVbs); } catch (_) {}
    }
    if (!silent) console.log('[已停止] Windows 后台网关进程');
  } else {
    try { execFileSync('systemctl', ['--user', 'stop', 'agy-web.service'], { stdio: 'ignore' }); } catch (_) {}
    if (!silent) console.log('[已停止] agy-web.service');
  }
}

async function doStatus() {
  const cfg = parseEnvFile(ENV_FILE);
  const port = Number(cfg.PORT || 8889);
  const theme = VALID_THEMES.includes(cfg.AGY_THEME) ? cfg.AGY_THEME : 'default-light';

  console.log('================ agy-web 实时状态 ================');
  const health = await httpGetStatus(`http://127.0.0.1:${port}/health`, 2500);
  if (health.ok && health.code === 200) {
    console.log(`[正常] 远程网页网关: http://127.0.0.1:${port} (HTTP 200 · 默认主题: ${theme})`);
  } else {
    const label = health.code > 0 ? `HTTP ${health.code}` : '未监听';
    console.log(`[停止] 远程网页网关 (127.0.0.1:${port} ${label})`);
  }

  const hub = await detectDesktopHubStatus(cfg);
  if (hub.online) {
    console.log(`[正常] 本机 Antigravity 桌面端在线: ${hub.detail}`);
  } else {
    console.log(`[待机] 本机 Antigravity 桌面端未运行（找到 ${hub.hubCount} 个历史守护文件，访问网页将显示三栏待机引导页）`);
  }

  const px = (cfg.PROXY_SERVER || '').trim();
  if (!px || /^auto$/i.test(px)) {
    console.log('[自动] 静态字体策略: 自动探测本地代理 + 10 分钟超时断路器秒退本地字体');
  } else if (/^(direct|none|off|false|0)$/i.test(px)) {
    console.log('[直连] 静态字体策略: 海外直连 + 10 分钟超时断路器保护');
  } else {
    try {
      const u = new URL(px);
      const reachable = await probeTcp(u.hostname, Number(u.port || 80), 500);
      if (reachable) {
        console.log(`[正常] HTTP 代理可达: ${px}`);
      } else {
        console.log(`[断路器] HTTP 代理未监听 (${px})，超时后自动熔断回退至本地思源黑体栈`);
      }
    } catch (_) {
      console.log(`[提示] PROXY_SERVER 格式无效 (${px})，将按无代理断路器模式运行`);
    }
  }
  console.log('==================================================');
}

async function doHealth() {
  const cfg = parseEnvFile(ENV_FILE);
  const port = Number(cfg.PORT || 8889);
  await doStatus();
  console.log('\n── 核心端点与 PWA 连通性探测 ──');
  for (const ep of ['/', '/?demo=1', '/__agy_theme.css', '/manifest.webmanifest', '/sw.js']) {
    const r = await httpGetStatus(`http://127.0.0.1:${port}${ep}`, 3500);
    const desc = r.ok ? `HTTP ${r.code}` : '未连接';
    const mode = r.headers && r.headers['x-agy-mode'] ? ` (mode: ${r.headers['x-agy-mode']})` : '';
    console.log(`[探测] GET http://127.0.0.1:${port}${ep} -> ${desc}${mode}`);
  }
}

function doTheme(next) {
  const cfg = parseEnvFile(ENV_FILE);
  const cur = VALID_THEMES.includes(cfg.AGY_THEME) ? cfg.AGY_THEME : 'default-light';
  if (!next) {
    console.log(`当前默认主题: ${cur}`);
    console.log('可选主题预设:');
    console.log('  - default-light   原装极简浅色（默认）');
    console.log('  - obsidian-dark   曜石深色算力版');
    console.log('  - warm-studio     暖砂创作者版');
    console.log('切换命令: ./ops.sh theme <预设名>（浏览器也可随时用 ?theme=预设名、主题胶囊或 Alt+Shift+T 即时切换）');
    return;
  }
  if (!VALID_THEMES.includes(next)) {
    console.error(`[错误] 不支持的主题名: ${next}（可选: ${VALID_THEMES.join(' | ')}）`);
    process.exit(1);
  }
  writeEnvUpdates(ENV_FILE, { AGY_THEME: next });
  generateServiceTemplates(parseEnvFile(ENV_FILE));
  console.log(`[完成] 默认主题已更新为: AGY_THEME=${next}`);
  console.log('如需对运行中后台服务立即生效，请执行 restart。');
}

async function doResetPassword(argPw) {
  let newPw = (argPw || '').trim();
  if (!newPw && process.stdin.isTTY) {
    const generated = generateStrongPassword();
    const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
    try {
      const input = await askLine(rl, `请输入新的外网登录口令 [直接回车自动生成 ${generated}]: `);
      newPw = input || generated;
    } finally {
      rl.close();
    }
  } else if (!newPw) {
    newPw = generateStrongPassword();
  }

  const data = {
    password: newPw,
    secret: crypto.randomBytes(32).toString('hex'),
    updatedAt: new Date().toISOString()
  };
  fs.writeFileSync(AUTH_STATE_FILE, JSON.stringify(data, null, 2) + '\n', { mode: 0o600 });
  if (fs.existsSync(ENV_FILE)) {
    writeEnvUpdates(ENV_FILE, { AGY_PASSWORD: newPw });
  }
  console.log('==========================================================');
  console.log(`  [完成] 外网登录强口令已更新: ${newPw}`);
  console.log('  旧会话密钥已轮换作废。若后台服务运行中，请执行 restart 使其生效。');
  console.log('==========================================================');
}

function doLogs() {
  for (const [label, fn] of [['stdout', 'agy-web.log'], ['stderr', 'agy-web.err.log']]) {
    console.log(`--- ${label} ---`);
    const fp = path.join(LOG_DIR, fn);
    if (!fs.existsSync(fp)) {
      console.log('(无)');
      continue;
    }
    const lines = fs.readFileSync(fp, 'utf8').split(/\r?\n/);
    console.log(lines.slice(-30).join('\n'));
  }
}

function printUsage() {
  console.log(`用法: node ops.mjs <命令>  (或 macOS/Linux: ./ops.sh <命令> | Windows: .\\ops.ps1 <命令>)

核心命令:
  setup [--non-interactive]   交互式或自动生成强口令 .env 与系统自启服务配置
  start                       注册开机自启、启动 agy-web 并执行端口真探活
  stop                        停止后台服务
  restart                     平滑重启后台服务
  status                      查看服务端口、主题预设与本机 Antigravity 桌面端连接状态
  health                      完整健康体检（含待机预览页、主题与 PWA 端点探测）
  theme [预设名]              查看或切换默认主题 (default-light | obsidian-dark | warm-studio)
  logs                        查看最近运行与错误日志
  reset-password [新口令]     重置外网登录口令（留空自动生成随机强口令并轮换签名密钥）
  sync-cookies                (仅 macOS 可选) 同步本机 Chrome 会话 Cookie
  guide                       阅读《MAINTENANCE.md》维护与外网接入指南`);
}

const [cmd = 'help', ...rest] = process.argv.slice(2);

switch (cmd) {
  case 'setup':
    await doSetup(rest);
    break;
  case 'start':
    await doStart();
    break;
  case 'stop':
    await doStop(false);
    break;
  case 'restart':
    await doStop(true);
    await new Promise((r) => setTimeout(r, 800));
    await doStart();
    break;
  case 'status':
    await doStatus();
    break;
  case 'health':
    await doHealth();
    break;
  case 'theme':
    doTheme(rest[0] || '');
    break;
  case 'logs':
    doLogs();
    break;
  case 'reset-password':
    await doResetPassword(rest[0] || '');
    break;
  case 'sync-cookies':
    if (PLATFORM !== 'darwin') {
      console.error('[提示] sync-cookies.js 仅支持 macOS Chrome 钥匙串');
      process.exit(1);
    }
    execFileSync(process.execPath, [path.join(APP_DIR, 'sync-cookies.js')], { stdio: 'inherit' });
    break;
  case 'guide':
    console.log(fs.readFileSync(path.join(APP_DIR, 'MAINTENANCE.md'), 'utf8'));
    break;
  default:
    printUsage();
    break;
}
