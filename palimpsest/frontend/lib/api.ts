import { currentSession } from "./privacy";

export class ApiError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

function extractErrorMessage(raw: string, status: number): string {
  const trimmed = raw.trim();
  if (!trimmed) {
    return `请求失败（HTTP ${status}）`;
  }
  try {
    const parsed = JSON.parse(trimmed) as { detail?: unknown; error?: unknown };
    if (typeof parsed.detail === "string" && parsed.detail.trim()) {
      return parsed.detail.trim();
    }
    if (typeof parsed.error === "string" && parsed.error.trim()) {
      return parsed.error.trim();
    }
  } catch {
    // Plain-text body
  }
  return trimmed;
}

export async function apiFetch<T>(path: string, init?: RequestInit): Promise<T> {
  const identity = currentSession()?.cache_id;
  const response = await fetch(`/api/palimpsest${path}`, {
    ...init,
    headers: {
      "content-type": "application/json",
      ...(init?.headers ?? {})
    },
    cache: "no-store"
  });
  if (!response.ok) {
    if (response.status === 401) window.dispatchEvent(new Event("palimpsest:unauthorized"));
    const raw = await response.text();
    throw new ApiError(response.status, extractErrorMessage(raw, response.status));
  }
  if (identity !== currentSession()?.cache_id) throw new ApiError(401, "会话已切换");
  return (await response.json()) as T;
}
