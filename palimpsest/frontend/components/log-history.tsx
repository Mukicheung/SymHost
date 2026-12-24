"use client";

import type { ReactNode } from "react";
import { useEffect, useState } from "react";
import { apiFetch } from "../lib/api";
import type { LogHistoryItem, LogHistoryResponse } from "../lib/types";

const localTimeZoneName = (() => {
  try {
    return Intl.DateTimeFormat().resolvedOptions().timeZone || "本地时区";
  } catch {
    return "本地时区";
  }
})();

const timestamp = (value: string) => new Intl.DateTimeFormat(undefined, {
  dateStyle: "short", timeStyle: "medium", hour12: false
}).format(new Date(value));

const statusLabel = (item: LogHistoryItem) => {
  if (item.is_current) return "当前有效";
  if (item.status === "source_invalidated") return "来源失效";
  if (item.status === "semantics_superseded") return "语义更新";
  return "历史版本 · 非当前";
};

const explanation = (item: LogHistoryItem) => {
  if (item.is_current) return "这是当天当前有效的确定性日志；仍应以原始出处核对事实。";
  if (item.status === "source_invalidated") return "来源归属已修正，这份日志含已失效的来源判断，仅保留原文供追溯，不作为当前事实。";
  if (item.status === "semantics_superseded") return "举例、转述或否定语境等状态判断已按保守规则更新。这是修复前原文，不作为当前事实；工具正文也不证明执行成功。";
  return "这份日志已不是当前版本，仅供查阅当时记录，不代表当前判断。";
};

export function LogHistory({ day, renderBody }: { day: string; renderBody: (body: string) => ReactNode }) {
  const [open, setOpen] = useState(false);
  const [attempt, setAttempt] = useState(0);
  const [items, setItems] = useState<LogHistoryItem[]>([]);
  const [selectedId, setSelectedId] = useState<number | null>(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");
  const [body, setBody] = useState<{ id: number; text: string } | null>(null);
  const [bodyError, setBodyError] = useState("");
  const [bodyAttempt, setBodyAttempt] = useState(0);

  useEffect(() => {
    if (!open) return;
    const controller = new AbortController();
    setLoading(true);
    setError("");
    setSelectedId(null);
    apiFetch<LogHistoryResponse>(`/api/log-history/${day}?include_body=false`, { signal: controller.signal })
      .then(data => {
        if (controller.signal.aborted) return;
        setItems([...data.items].sort((left, right) => Number(right.is_current) - Number(left.is_current) || right.id - left.id));
      })
      .catch(() => { if (!controller.signal.aborted) setError("历史日志读取失败，请重试。不会生成或修改任何内容。"); })
      .finally(() => { if (!controller.signal.aborted) setLoading(false); });
    return () => controller.abort();
  }, [day, open, attempt]);

  useEffect(() => {
    if (!open || selectedId === null) return;
    const controller = new AbortController();
    setBody(null);
    setBodyError("");
    apiFetch<{ id: number; body_markdown: string }>(`/api/log-history/${day}/${selectedId}`, { signal: controller.signal })
      .then(data => { if (!controller.signal.aborted) setBody({ id: data.id, text: data.body_markdown }); })
      .catch(() => { if (!controller.signal.aborted) setBodyError("原文读取失败，可重新读取；历史版本未改变。"); });
    return () => controller.abort();
  }, [day, open, selectedId, bodyAttempt]);

  const selected = items.find(item => item.id === selectedId);
  const relatedButton = (identifier: unknown, label: string) => typeof identifier === "number" && items.some(item => item.id === identifier)
    ? <button type="button" onClick={() => setSelectedId(identifier)}>{label} #{identifier}</button> : null;

  return <section className="log-history">
    <button type="button" className="log-history-toggle" aria-expanded={open} aria-controls="day-log-history" onClick={() => setOpen(value => !value)}>历史日志 · 只读追溯</button>
    {open && <div id="day-log-history" role="region" aria-label="当天历史日志" aria-busy={loading}>
      <p className="muted">{day} · 按系统本地时区（{localTimeZoneName}）显示。查阅不会生成日志、切换日记或触发采集。</p>
      {loading ? <p role="status">正在读取历史日志…</p> : error ? <><p role="alert">{error}</p><button type="button" onClick={() => setAttempt(value => value + 1)}>重试读取</button></> : items.length === 0 ? <p>这一天没有历史日志。</p> : <>
        <ul className="log-history-list" aria-label="日志版本列表">{items.map(item => <li key={item.id}>
          <button type="button" aria-pressed={selectedId === item.id} onClick={() => setSelectedId(item.id)}>
            <span>{statusLabel(item)} · #{item.id}</span>
            <time dateTime={item.created_at}>{timestamp(item.created_at)}</time>
          </button>
        </li>)}</ul>
        {selected && <div className="log-history-detail">
          <div className="log-history-notice" aria-label="历史日志版本说明"><strong>{statusLabel(selected)} · #{selected.id}</strong><p>{explanation(selected)}</p></div>
          {relatedButton(selected.parent_draft_id, "查看修复前日志")}
          {selected.repairs.map(repair => <div className="log-history-repair" key={repair.id}>
            <strong>修复记录 #{repair.id}</strong> · <time dateTime={repair.created_at}>{timestamp(repair.created_at)}</time>
            <p>规则：{repair.rule_version}</p>
            <details><summary>原始修复说明</summary><p>{repair.reason}</p></details>
            {relatedButton(repair.after.replacement_draft_id, "查看替代日志")}
          </div>)}
          <div className="log-history-body" aria-label="历史日志正文">{bodyError ? <><p role="alert">{bodyError}</p><button type="button" onClick={() => setBodyAttempt(value => value + 1)}>重试读取原文</button></> : body?.id === selected.id ? renderBody(body.text) : <p role="status">正在读取原文…</p>}</div>
        </div>}
        {!selected && <p className="muted">选择一份日志查看原文与修复记录。</p>}
      </>}
    </div>}
  </section>;
}
