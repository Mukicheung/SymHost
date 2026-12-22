import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { execFile, spawn } from "node:child_process";
import { promisify } from "node:util";
import { getCdpVersion } from "./cdp.mjs";

const execFileAsync = promisify(execFile);

/**
 * 动态定位 macOS 上的 Antigravity.app（兼容 /Applications、~/Applications、环境变量与 Spotlight mdfind）
 */
export async function resolveAntigravityAppPath() {
  const candidates = [
    process.env.AGY_APP_PATH,
    "/Applications/Antigravity.app",
    path.join(os.homedir(), "Applications", "Antigravity.app"),
  ].filter(Boolean);

  for (const p of candidates) {
    if (fs.existsSync(path.join(p, "Contents", "MacOS", "Antigravity"))) {
      return p;
    }
  }

  try {
    const { stdout } = await execFileAsync("mdfind", [
      "kMDItemFSName == 'Antigravity.app'",
    ], { timeout: 2500 });
    for (const line of stdout.split("\n")) {
      const p = line.trim();
      if (p && fs.existsSync(path.join(p, "Contents", "MacOS", "Antigravity"))) {
        return p;
      }
    }
  } catch {}

  return "/Applications/Antigravity.app";
}

let takeoverInProgress = false;

/**
 * 获取当前运行的 Antigravity 主进程信息（PID、运行时长秒数、可执行路径、命令行参数）
 */
export async function getAntigravityProcessInfo() {
  try {
    const appPath = await resolveAntigravityAppPath();
    const expectedBin = path.join(appPath, "Contents", "MacOS", "Antigravity");
    const { stdout } = await execFileAsync("ps", ["-axo", "pid=,etime=,command="]);
    const lines = stdout.split("\n");
    for (const raw of lines) {
      const line = raw.trim();
      if (!line) continue;
      const m = line.match(/^(\d+)\s+([0-9:-]+)\s+(.+)$/);
      if (!m) continue;
      const [, pidStr, etimeStr, cmd] = m;
      const isMainBin =
        cmd.startsWith(expectedBin) ||
        /\/Antigravity\.app\/Contents\/MacOS\/Antigravity(\s|$)/.test(cmd);
      if (
        isMainBin &&
        !cmd.includes("--type=") &&
        !cmd.includes("Helper")
      ) {
        return {
          running: true,
          pid: Number(pidStr),
          appPath,
          uptimeSeconds: parseEtime(etimeStr),
          command: cmd,
          hasDebugPort: cmd.includes("--remote-debugging-port="),
        };
      }
    }
    return { running: false, pid: null, appPath, uptimeSeconds: 0, command: "", hasDebugPort: false };
  } catch {
    return { running: false, pid: null, appPath: "/Applications/Antigravity.app", uptimeSeconds: 0, command: "", hasDebugPort: false };
  }
}

/**
 * 解析 ps etime 格式: [[dd-]hh:]mm:ss -> 秒数
 */
export function parseEtime(etime) {
  let days = 0;
  let rest = etime.trim();
  if (rest.includes("-")) {
    const [d, r] = rest.split("-");
    days = Number(d) || 0;
    rest = r;
  }
  const parts = rest.split(":").map((n) => Number(n) || 0);
  let hours = 0, mins = 0, secs = 0;
  if (parts.length === 3) {
    [hours, mins, secs] = parts;
  } else if (parts.length === 2) {
    [mins, secs] = parts;
  } else if (parts.length === 1) {
    [secs] = parts;
  }
  return days * 86400 + hours * 3600 + mins * 60 + secs;
}

/**
 * 请求 Antigravity 优雅退出（优先使用原生 NSRunningApplication.terminate / AppleEvents，避免无提示强杀）
 */
async function requestGracefulQuit(appPath) {
  // 方式 1：通过 JXA / ObjC 调用 NSRunningApplication.terminate()（无需额外 Automation 弹窗，走标准 Cocoa 优雅退出）
  try {
    await execFileAsync("osascript", [
      "-l",
      "JavaScript",
      "-e",
      `ObjC.import('AppKit');
       const apps = $.NSWorkspace.sharedWorkspace.runningApplications;
       for (let i = 0; i < apps.count; i++) {
         const a = apps.objectAtIndex(i);
         const u = a.bundleURL ? ObjC.unwrap(a.bundleURL.path) : '';
         const n = a.localizedName ? ObjC.unwrap(a.localizedName) : '';
         if (u === ${JSON.stringify(appPath)} || n === 'Antigravity') {
           a.terminate;
         }
       }`,
    ], { timeout: 3000 });
    return;
  } catch {}

  // 方式 2：AppleEvents 标准 quit
  try {
    await execFileAsync("osascript", ["-e", `tell application ${JSON.stringify(appPath)} to quit`], { timeout: 3000 });
  } catch {}
}

/**
 * 优雅退出 Antigravity，等待主进程完全退出并释放 SingletonLock 后，再以带 CDP 调试端口的方式单实例拉起
 */
export async function restartWithDebugPort(port = 19222, { force = false } = {}) {
  if (takeoverInProgress) {
    return { skipped: true, reason: "正在重启接管中" };
  }
  takeoverInProgress = true;
  try {
    const info = await getAntigravityProcessInfo();
    const appPath = info.appPath || (await resolveAntigravityAppPath());

    if (info.running) {
      await requestGracefulQuit(appPath);

      // 等待最多 12 秒让客户端完成优雅保存与退出
      for (let i = 0; i < 48; i++) {
        await sleep(250);
        const check = await getAntigravityProcessInfo();
        if (!check.running) break;
      }

      const stillRunning = await getAntigravityProcessInfo();
      if (stillRunning.running) {
        if (!force) {
          return {
            launched: false,
            cdpReady: false,
            busyOrCancelled: true,
            port,
            reason: "客户端未完成退出（可能存在未保存确认弹窗），已保留当前会话不执行强制终止",
          };
        }
        try { process.kill(stillRunning.pid, "SIGTERM"); } catch {}
        for (let i = 0; i < 16; i++) {
          await sleep(250);
          const check = await getAntigravityProcessInfo();
          if (!check.running) break;
        }
      }
      await sleep(400);
    }

    await launchWithDebugPort(port, appPath);

    // 等待 CDP 端口就绪（最多 8 秒）
    for (let i = 0; i < 32; i++) {
      await sleep(250);
      const ver = await getCdpVersion(port);
      if (ver) {
        return { launched: true, cdpReady: true, port, browser: ver.Browser || "" };
      }
    }
    return { launched: true, cdpReady: false, port };
  } finally {
    takeoverInProgress = false;
  }
}

/**
 * 以带 CDP 调试端口的方式启动 Antigravity
 */
export async function launchWithDebugPort(port = 19222, explicitAppPath = null) {
  const appPath = explicitAppPath || (await resolveAntigravityAppPath());
  const child = spawn(
    "open",
    [
      "-a",
      appPath,
      "--args",
      `--remote-debugging-port=${port}`,
      `--remote-allow-origins=*`,
    ],
    {
      detached: true,
      stdio: "ignore",
    }
  );
  child.unref();
  return { launched: true, port, appPath };
}

function sleep(ms) {
  return new Promise((r) => setTimeout(r, ms));
}
