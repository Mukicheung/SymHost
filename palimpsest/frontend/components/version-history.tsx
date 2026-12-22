"use client";

import { useState } from "react";
import { apiFetch } from "../lib/api";
import type { Draft } from "../lib/types";

type Version = { id: number; draft_id: number; version: number; body_markdown: string; kind: string; status: string };

export function VersionHistory({ draft, onRestore }: { draft: Draft; onRestore: () => void }) {
  const [versions, setVersions] = useState<Version[]>([]);
  const [selected, setSelected] = useState<Version | null>(null);
  const [error, setError] = useState("");
  return <details className="version-history" onToggle={event => {
    if (event.currentTarget.open) void apiFetch<{ items: Version[] }>(`/api/versions/${draft.day_shanghai}`).then(data => setVersions(data.items)).catch(() => setError("版本历史读取失败。"));
  }}><summary>版本历史 · 原稿始终保留</summary>
    <label>查看历史版本<select aria-label="历史版本" value={selected?.id ?? ""} onChange={event => setSelected(versions.find(item => item.id === Number(event.target.value)) ?? null)}><option value="">选择一份原稿</option>{versions.map(item => <option key={item.id} value={item.id}>稿件 {item.draft_id} · v{item.version} · {item.status}</option>)}</select></label>
    {selected && <><pre>{selected.body_markdown}</pre><button type="button" onClick={async () => {
      try { await apiFetch(`/api/versions/${selected.id}/restore`, { method: "POST", body: JSON.stringify({ expected_draft_id: draft.id, expected_version: draft.version }) }); setSelected(null); onRestore(); }
      catch { setError("当前版本已变化或恢复失败，请刷新后重试。旧稿没有删除。"); }
    }}>恢复为新的选定稿</button></>}{error && <p role="alert">{error}</p>}
  </details>;
}
