"use client";

import { useEffect, useState } from "react";
import { apiFetch } from "../lib/api";

type Node = { id: number; name: string };
type Claim = { id: number; day: string; statement: string; state: string; evidence_ids: number[]; message_id: number; project: string };
type Graph = { projects: Node[]; topics: Node[]; claim_count: number; vectors: number; grouping_note: string };
type Review = { claims: Claim[]; coverage_note?: string; windows?: number };
type Answer = { answer: string; citations: { evidence_id: number; message_id: number; day: string; text: string }[]; answer_kind: string };

const states: Record<string, string> = { discussed: "讨论", requested: "想做", decided: "决定", reported_completed: "本人说已完成", reported_failure: "失败记录" };

export function KnowledgePanel({ day, onSource }: { day: string; onSource: (id: number) => void }) {
  const [graph, setGraph] = useState<Graph | null>(null);
  const [review, setReview] = useState<Review | null>(null);
  const [visibleClaims, setVisibleClaims] = useState(50);
  const [title, setTitle] = useState("跨窗口的线索");
  const [period, setPeriod] = useState(day.slice(0, 7));
  const [question, setQuestion] = useState("");
  const [answer, setAnswer] = useState<Answer | null>(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  useEffect(() => { setPeriod(current => current || day.slice(0, 7)); }, [day]);
  useEffect(() => { void apiFetch<Graph>("/api/knowledge").then(setGraph).catch(() => setError("知识索引暂时不可用。")); }, []);
  const load = async (path: string, label: string) => {
    setBusy(true); setError("");
    try { setReview(await apiFetch<Review>(path)); setVisibleClaims(50); setTitle(label); }
    catch { setError("读取失败；请检查连接后重试。"); }
    finally { setBusy(false); }
  };
  return <section className="knowledge-panel" aria-label="知识与回顾">
    <span className="eyebrow">CONNECTIONS</span><h2>念头如何走到今天</h2>
    <p className="muted">{graph ? `${graph.claim_count} 条原话 · ${graph.vectors} 条本地语义索引` : "正在读取索引…"}</p>
    <div className="knowledge-columns">
      <section><h3>项目</h3><div className="entity-list">{graph?.projects.map(node => <button key={node.id} type="button" onClick={() => void load(`/api/knowledge/project/${node.id}`, node.name)}>{node.name}</button>)}</div></section>
      <section><h3>话题</h3><div className="entity-list">{graph?.topics.map(node => <button key={node.id} type="button" onClick={() => void load(`/api/knowledge/topic/${node.id}`, node.name)}>{node.name}</button>)}</div></section>
    </div>
    <div className="review-controls"><label htmlFor="review-period">回顾月份</label><input id="review-period" type="month" value={period} onChange={event => setPeriod(event.target.value)} />
      <button type="button" disabled={!period || busy} onClick={() => void load(`/api/review/${period}`, `${period} · 月度回顾`)}>月度回顾</button>
      <button type="button" disabled={!period || busy} onClick={() => void load(`/api/review/${period.slice(0, 4)}`, `${period.slice(0, 4)} · 年度回顾`)}>年度回顾</button>
    </div>
    <form className="question-form" onSubmit={async event => {
      event.preventDefault(); setBusy(true); setError("");
      try { setAnswer(await apiFetch<Answer>("/api/ask", { method: "POST", body: JSON.stringify({ question }) })); }
      catch { setError("问答暂时不可用；未返回无出处的回答。"); }
      finally { setBusy(false); }
    }}><label htmlFor="archive-question">问一问自己的档案</label><input id="archive-question" value={question} onChange={event => setQuestion(event.target.value)} placeholder="留白这个项目，我先后做过哪些决定？" required maxLength={2000} /><button disabled={busy} type="submit">从原话中寻找答案</button></form>
    {busy && <p role="status">正在整理出处…</p>}{error && <p role="alert">{error}</p>}
    {answer && <section aria-label="引用问答"><h3>档案里的回答</h3><p className="muted">{answer.answer_kind}</p>{answer.citations.length ? answer.citations.map(item => <blockquote key={item.evidence_id}><p>{item.text}</p><button type="button" className="citation" onClick={() => onSource(item.message_id)}>{item.day} · 查看原话</button></blockquote>) : <p>{answer.answer}</p>}</section>}
    {review && <section aria-label="演变与回顾"><h3>{title}</h3><p className="muted">{review.coverage_note ?? `${review.windows ?? 0} 个来源窗口，按时间串起原话。`}</p><p className="muted">已展开 {Math.min(visibleClaims, review.claims.length)} / {review.claims.length} 条原话</p>{review.claims.length ? review.claims.slice(0, visibleClaims).map(claim => <article className="claim-entry" key={claim.id}><span className="eyebrow">{claim.day} · {states[claim.state] ?? claim.state} · {claim.project}</span><p>{claim.statement}</p><button className="citation" type="button" onClick={() => onSource(claim.message_id)}>查看原始出处</button></article>) : <p>这个时间范围还没有可核对的原话。</p>}{visibleClaims < review.claims.length && <button className="quiet-button" type="button" onClick={() => setVisibleClaims(current => current + 50)}>继续阅读后50条原话</button>}</section>}
    <p className="muted">{graph?.grouping_note}</p>
  </section>;
}
