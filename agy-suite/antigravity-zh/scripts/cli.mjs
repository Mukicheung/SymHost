#!/usr/bin/env node
const API_PORT = Number(process.env.AGY_ZH_API_PORT || 18923);
const BASE = `http://127.0.0.1:${API_PORT}`;

const cmd = process.argv[2] || "status";

async function call(method, pathname) {
  try {
    const res = await fetch(`${BASE}${pathname}`, { method });
    const data = await res.json();
    console.log(JSON.stringify(data, null, 2));
  } catch (err) {
    console.error(`无法连接本地引擎 (${BASE})，请确认 AntigravityZH 正在运行。`);
    process.exit(1);
  }
}

switch (cmd) {
  case "status":
    await call("GET", "/status");
    break;
  case "toggle":
    await call("POST", "/toggle");
    break;
  case "enable":
  case "zh":
    await call("POST", "/enable");
    break;
  case "disable":
  case "en":
    await call("POST", "/disable");
    break;
  case "reload":
    await call("POST", "/reload");
    break;
  case "takeover":
    await call("POST", "/takeover");
    break;
  case "launch":
    await call("POST", "/launch");
    break;
  case "auto-toggle":
    await call("POST", "/auto-takeover/toggle");
    break;
  default:
    console.log("用法: node scripts/cli.mjs <status|toggle|zh|en|reload|takeover|launch|auto-toggle>");
    process.exit(1);
}
