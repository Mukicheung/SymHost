'use strict';

const { execFileSync } = require('child_process');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const os = require('os');

const OUT_FILE = process.env.AGY_COOKIES_FILE
  ? path.resolve(__dirname, process.env.AGY_COOKIES_FILE)
  : path.join(__dirname, 'browser-cookies.json');

function syncChromeCookies() {
  if (process.platform !== 'darwin') {
    throw new Error('当前脚本依赖 macOS Keychain (security)，仅支持在 macOS 上运行');
  }

  const safePass = execFileSync(
    'security',
    ['find-generic-password', '-w', '-s', 'Chrome Safe Storage', '-a', 'Chrome'],
    { timeout: 8000 }
  ).toString().trim();

  const key = crypto.pbkdf2Sync(safePass, 'saltysalt', 1003, 16, 'sha1');
  const iv = Buffer.alloc(16, 0x20);

  const srcDb = path.join(os.homedir(), 'Library/Application Support/Google/Chrome/Default/Cookies');
  const tmpDb = path.join(os.tmpdir(), `agy_chrome_cookies_${process.pid}.db`);
  fs.copyFileSync(srcDb, tmpDb);

  let pyOut;
  try {
    pyOut = execFileSync('python3', [
      '-c',
      [
        'import sqlite3, json, base64, sys',
        'conn = sqlite3.connect(sys.argv[1])',
        "ver = int(conn.execute(\"SELECT value FROM meta WHERE key='version'\").fetchone()[0])",
        "rows = conn.execute(\"SELECT host_key, name, path, is_secure, is_httponly, expires_utc, value, encrypted_value FROM cookies WHERE host_key IN ('.google.com', 'antigravity.google.com', '.antigravity.google.com', 'google.com')\").fetchall()",
        'out = {"version": ver, "rows": []}',
        'for r in rows:',
        '    out["rows"].append({"host": r[0], "name": r[1], "path": r[2], "secure": bool(r[3]), "httpOnly": bool(r[4]), "value": r[6], "enc": base64.b64encode(r[7]).decode() if r[7] else ""})',
        'print(json.dumps(out))'
      ].join('\n'),
      tmpDb
    ]).toString();
  } finally {
    try { fs.unlinkSync(tmpDb); } catch (_) {}
  }

  const parsed = JSON.parse(pyOut);
  const cookies = {};

  for (const r of parsed.rows) {
    let val = r.value || '';
    if (!val && r.enc) {
      const buf = Buffer.from(r.enc, 'base64');
      if (buf.subarray(0, 3).toString('utf8') === 'v10') {
        try {
          const decipher = crypto.createDecipheriv('aes-128-cbc', key, iv);
          let dec = Buffer.concat([decipher.update(buf.subarray(3)), decipher.final()]);
          if (parsed.version >= 24 && dec.length >= 32) {
            const hostHash = crypto.createHash('sha256').update(r.host).digest();
            if (dec.subarray(0, 32).equals(hostHash)) {
              dec = dec.subarray(32);
            }
          }
          val = dec.toString('utf8');
        } catch (_) {}
      }
    }
    if (val) {
      if (!cookies[r.name] || r.host.includes('antigravity')) {
        cookies[r.name] = { name: r.name, value: val, host: r.host, path: r.path };
      }
    }
  }

  const payload = { updatedAt: new Date().toISOString(), dbVersion: parsed.version, cookies };
  fs.writeFileSync(OUT_FILE, JSON.stringify(payload, null, 2) + '\n', { mode: 0o600 });
  return payload;
}

if (require.main === module) {
  const res = syncChromeCookies();
  const names = Object.keys(res.cookies);
  console.log('已同步浏览器会话条目数:', names.length, '数据库版本:', res.dbVersion);
}

module.exports = { syncChromeCookies, OUT_FILE };
