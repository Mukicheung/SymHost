"use client";

import { useEffect, useState } from "react";
import { activeSessionKey, clearPrivateData, currentSession, logoutPendingKey } from "../lib/privacy";
import { PalimpsestClient } from "./palimpsest-client";

async function explainLoginFailure(response: Response): Promise<string> {
  let detail = "";
  try {
    const parsed = (await response.json()) as { detail?: string; error?: string };
    detail = (parsed.detail || parsed.error || "").trim();
  } catch {
    // Fall back to status classification
  }
  if (response.status === 401) {
    return "访问口令不正确，请核对项目目录 data/secrets/session_token 中的口令。";
  }
  if (response.status === 403) {
    return (
      detail ||
      "请求来源（Origin）被拒绝，请确认访问地址与 .env 中 PALIMPSEST_ALLOWED_ORIGINS / 前端端口一致。"
    );
  }
  if (response.status === 429) {
    return "尝试过于频繁，请稍后再试。";
  }
  if (response.status === 502 || response.status === 503 || response.status === 504) {
    return detail || "无法连接本地后端服务，请先运行 ./scripts/start_backend.sh 并确认后端端口配置一致。";
  }
  return detail || `登录失败（HTTP ${response.status}），请检查后端服务状态。`;
}

export function SessionGate() {
  const [session, setSession] = useState<string | null>(null);
  const [checking, setChecking] = useState(true);
  const [token, setToken] = useState("");
  const [error, setError] = useState("");

  const rememberSession = (data: { cache_id: string; expires_at: string }) => {
    const expires = Date.parse(data.expires_at);
    if (!Number.isFinite(expires) || expires <= Date.now()) throw new Error("会话已过期，请重新登录。");
    localStorage.setItem(activeSessionKey, JSON.stringify({ cache_id: data.cache_id, expires }));
    setSession(data.cache_id);
  };

  useEffect(() => {
    const invalidate = () => {
      setSession(null);
      void clearPrivateData().catch(() => setError("离线清理未确认，请关闭其他留白页面后重试。"));
    };
    const storageChanged = (event: StorageEvent) => {
      if (event.key === activeSessionKey || event.key === logoutPendingKey) setSession(null);
    };
    const revokePending = async () => {
      if (!localStorage.getItem(logoutPendingKey)) return;
      const response = await fetch("/api/palimpsest/auth/logout", { method: "POST" });
      if (!response.ok) throw new Error("退出未获服务端确认，请联网重试。");
      await clearPrivateData();
      localStorage.removeItem(logoutPendingKey);
    };
    const reconnected = () => {
      void revokePending().catch(() => setError("本机记录已清除；服务端退出待联网确认。"));
    };
    window.addEventListener("palimpsest:unauthorized", invalidate);
    window.addEventListener("storage", storageChanged);
    window.addEventListener("online", reconnected);
    void (async () => {
      try {
        if (localStorage.getItem(logoutPendingKey)) {
          await revokePending();
          return;
        }
        const response = await fetch("/api/palimpsest/auth/session", { cache: "no-store" });
        if (!response.ok) {
          if (response.status >= 502 && response.status <= 504) {
            setError(await explainLoginFailure(response));
          }
          await clearPrivateData();
          return;
        }
        const data = await response.json();
        if (currentSession()?.cache_id !== data.cache_id) await clearPrivateData();
        rememberSession(data);
      } catch (caught) {
        const saved = currentSession();
        if (
          caught instanceof TypeError &&
          saved &&
          localStorage.getItem("palimpsest:offline-opt-in") === "true"
        ) {
          setSession(saved.cache_id);
        } else {
          setError("无法连接本地服务；请确认前后端已启动。");
        }
      } finally {
        setChecking(false);
      }
    })();
    return () => {
      window.removeEventListener("palimpsest:unauthorized", invalidate);
      window.removeEventListener("storage", storageChanged);
      window.removeEventListener("online", reconnected);
    };
  }, []);

  const logout = async () => {
    setSession(null);
    setChecking(true);
    localStorage.setItem(logoutPendingKey, "true");
    try {
      await clearPrivateData();
      const response = await fetch("/api/palimpsest/auth/logout", { method: "POST" });
      if (!response.ok) throw new Error("退出未获服务端确认，请联网重试");
      await clearPrivateData();
      localStorage.removeItem(logoutPendingKey);
    } catch (caught) {
      await clearPrivateData();
      setError(
        caught instanceof TypeError
          ? "本机记录已清除；服务端退出待联网确认。"
          : caught instanceof Error
            ? caught.message
            : "退出失败"
      );
    } finally {
      setChecking(false);
    }
  };

  if (session) return <PalimpsestClient key={session} onLogout={logout} />;
  return (
    <main className="login-page">
      <form
        className="login-card"
        onSubmit={async (event) => {
          event.preventDefault();
          setChecking(true);
          setError("");
          try {
            await clearPrivateData();
            const response = await fetch("/api/palimpsest/auth/login", {
              method: "POST",
              headers: { "content-type": "application/json" },
              body: JSON.stringify({ token })
            });
            setToken("");
            if (!response.ok) {
              throw new Error(await explainLoginFailure(response));
            }
            const data = await response.json();
            localStorage.removeItem(logoutPendingKey);
            rememberSession(data);
          } catch (caught) {
            setError(caught instanceof Error ? caught.message : "登录失败");
          } finally {
            setChecking(false);
          }
        }}
      >
        <span className="eyebrow">PALIMPSEST · PRIVATE</span>
        <h1>留白</h1>
        <p>那些说过的话，留给以后的自己。</p>
        <label htmlFor="access-token">访问口令</label>
        <input
          id="access-token"
          type="password"
          autoComplete="current-password"
          value={token}
          onChange={(event) => setToken(event.target.value)}
          required
        />
        <span className="token-hint">
          首次启动自动生成的访问口令位于项目目录 <code>data/secrets/session_token</code>
        </span>
        <button type="submit" disabled={checking}>
          {checking ? "正在验证…" : "翻开留白"}
        </button>
        {error && <p role="alert">{error}</p>}
      </form>
    </main>
  );
}
