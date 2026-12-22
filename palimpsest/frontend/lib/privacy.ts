export const activeSessionKey = "palimpsest:active-session";
export const logoutPendingKey = "palimpsest:logout-pending";
export type LocalSession = { cache_id: string; expires: number };

export function currentSession(): LocalSession | null {
  try {
    const value = JSON.parse(localStorage.getItem(activeSessionKey) ?? "null") as LocalSession | null;
    return !localStorage.getItem(logoutPendingKey) && value && value.expires > Date.now() ? value : null;
  } catch { return null; }
}

export async function clearPrivateData() {
  for (const key of Object.keys(localStorage)) {
    if (key.startsWith("palimpsest:") && key !== logoutPendingKey) localStorage.removeItem(key);
  }
  sessionStorage.clear();
  if ("serviceWorker" in navigator && navigator.serviceWorker.controller) {
    await new Promise<void>((resolve, reject) => {
      const channel = new MessageChannel();
      const timer = setTimeout(() => reject(new Error("离线清理未确认，请重试")), 5000);
      channel.port1.onmessage = () => { clearTimeout(timer); resolve(); };
      navigator.serviceWorker.controller!.postMessage({ type: "CLEAR_ALL" }, [channel.port2]);
    });
  }
  if ("caches" in window) {
    await Promise.all((await caches.keys()).filter(name => name.startsWith("palimpsest-")).map(name => caches.delete(name)));
  }
}
