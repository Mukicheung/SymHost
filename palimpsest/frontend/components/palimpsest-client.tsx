"use client";

import {
  Archive,
  BookOpen,
  Database,
  Download,
  FileText,
  Loader2,
  RefreshCw,
  Save,
  Search,
  ShieldCheck,
  Sparkles,
  Wifi,
  WifiOff,
  X
} from "lucide-react";
import type { ReactNode } from "react";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";

import { apiFetch } from "../lib/api";
import { clearPrivateData, currentSession } from "../lib/privacy";
import { KnowledgePanel } from "./knowledge-panel";
import { VersionHistory } from "./version-history";
import { LogHistory } from "./log-history";
import type {
  ArtifactResponse,
  AuthorshipKind,
  BootstrapResponse,
  Coverage,
  DayItem,
  Draft,
  Health,
  Message,
  SourceDetails
} from "../lib/types";

type TimelineResponse = { items: Message[]; next_cursor: number | null };
type DaysResponse = { items: DayItem[]; next_cursor: string | null };
type SearchResponse = { items: Message[]; next_cursor: number | null };

type ViewMode = "diary" | "log";
type MotionMode = "full" | "light" | "off";

const isOwnerAuthorship = (kind: AuthorshipKind) =>
  kind === "primary_user" || kind === "muki";

const buildAuthorshipLabel = (ownerName: string): Record<AuthorshipKind, string> => ({
  primary_user: ownerName,
  muki: ownerName,
  assistant: "助手",
  tool: "工具",
  system: "系统",
  context_restore: "续写上下文",
  instruction_echo: "指令回显",
  agent_task_brief: "任务书",
  hook_constraint: "钩子约束",
  uncertain: "不确定",
  unknown: "未知"
});

const readableTime = (value: string | null) => {
  if (!value) {
    return "时间未知";
  }
  return new Intl.DateTimeFormat("zh-CN", {
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
    timeZone: "Asia/Shanghai"
  }).format(new Date(value));
};

const shortPath = (value: string | null) => {
  if (!value) {
    return "未记录路径";
  }
  const parts = value.split("/");
  return parts.slice(-3).join("/");
};

const formatBytes = (value: number) => {
  if (value > 1024 * 1024 * 1024) {
    return `${(value / 1024 / 1024 / 1024).toFixed(1)} GiB`;
  }
  if (value > 1024 * 1024) {
    return `${(value / 1024 / 1024).toFixed(1)} MiB`;
  }
  return `${Math.round(value / 1024)} KiB`;
};

const compactExcerpt = (value: string, limit = 54) => {
  const cleaned = value.replace(/\s+/g, " ").trim();
  if (cleaned.length <= limit) {
    return cleaned;
  }
  return `${cleaned.slice(0, limit).trim()}...`;
};

const dayCacheKey = (day: string) => `palimpsest:day:${day}`;
const shellCacheKey = "palimpsest:shell";
const offlineOptInKey = "palimpsest:offline-opt-in";
const viewModeKey = "palimpsest:view-mode";
const motionModeKey = "palimpsest:motion-mode";

const safeLocalGet = <T,>(key: string): T | null => {
  if (typeof window === "undefined") {
    return null;
  }
  try {
    const namespace = currentSession()?.cache_id;
    if (!namespace || localStorage.getItem(offlineOptInKey) !== "true") return null;
    const value = window.localStorage.getItem(`${key}:${namespace}`);
    return value ? (JSON.parse(value) as T) : null;
  } catch {
    return null;
  }
};

const safeLocalSet = (key: string, value: unknown) => {
  try {
    const namespace = currentSession()?.cache_id;
    if (!namespace || localStorage.getItem(offlineOptInKey) !== "true") return;
    window.localStorage.setItem(`${key}:${namespace}`, JSON.stringify(value));
  } catch {
    // Local-first cache is best effort; the app remains usable without it.
  }
};

function CitationText({ text, onCitation }: { text: string; onCitation: (id: number, kind: "evidence" | "message") => void }) {
  const canonical = text.replace(/\[\d+\](?=(?:\[\d+\])*\[\^\d+\])/g, "");
  return <>{canonical.split(/(\[\^\d+\]|\[msg:\d+\])/).map((part, index) => {
    const match = part.match(/^\[(\^|msg:)(\d+)\]$/);
    return match ? <button className="citation" aria-label={`查看出处 ${match[2]}`} key={index} type="button" onClick={() => onCitation(Number(match[2]), match[1] === "^" ? "evidence" : "message")}>〔{match[2]}〕</button> : part;
  })}</>;
}

function DiaryMarkdown({ text, onCitation }: { text: string; onCitation: (id: number, kind: "evidence" | "message") => void }) {
  const nodes: ReactNode[] = [];
  let paragraph: string[] = [];
  let list: string[] = [];

  const flushParagraph = () => {
    if (!paragraph.length) {
      return;
    }
    nodes.push(<p key={`p-${nodes.length}`}><CitationText text={paragraph.join(" ")} onCitation={onCitation} /></p>);
    paragraph = [];
  };

  const flushList = () => {
    if (!list.length) {
      return;
    }
    nodes.push(
      <ol key={`ol-${nodes.length}`}>
        {list.map((item, index) => (
          <li key={`${index}-${item}`}><CitationText text={item} onCitation={onCitation} /></li>
        ))}
      </ol>
    );
    list = [];
  };

  for (const rawLine of text.split("\n")) {
    const line = rawLine.trim();
    if (!line) {
      flushParagraph();
      flushList();
      continue;
    }
    if (/^\[\^\d+\]:/.test(line)) {
      continue;
    }
    if (line.startsWith("# ")) {
      flushParagraph();
      flushList();
      nodes.push(<h3 key={`h-${nodes.length}`}>{line.replace(/^#\s+/, "")}</h3>);
      continue;
    }
    if (line.startsWith("## ")) {
      flushParagraph();
      flushList();
      nodes.push(<h4 key={`h-${nodes.length}`}>{line.replace(/^##\s+/, "")}</h4>);
      continue;
    }
    if (line.startsWith("> ")) {
      flushParagraph();
      flushList();
      nodes.push(<blockquote key={`q-${nodes.length}`}>{line.replace(/^>\s+/, "")}</blockquote>);
      continue;
    }
    const numbered = line.match(/^\d+\.\s+(.*)$/);
    if (numbered) {
      flushParagraph();
      list.push(numbered[1]);
      continue;
    }
    paragraph.push(line);
  }
  flushParagraph();
  flushList();

  return <div className="diary-prose">{nodes}</div>;
}

function LogText({ text, onCitation }: { text: string; onCitation: (id: number, kind: "evidence" | "message") => void }) {
  return <div className="log-text"><CitationText text={text} onCitation={onCitation} /></div>;
}

export function PalimpsestClient({ onLogout }: { onLogout: () => Promise<void> }) {
  const [health, setHealth] = useState<Health | null>(null);
  const [coverage, setCoverage] = useState<Coverage | null>(null);
  const [days, setDays] = useState<DayItem[]>([]);
  const [selectedDay, setSelectedDay] = useState<string>("");
  const [timeline, setTimeline] = useState<Message[]>([]);
  const [timelineCursor, setTimelineCursor] = useState<number | null>(null);
  const [query, setQuery] = useState("");
  const [searchResults, setSearchResults] = useState<Message[]>([]);
  const [searchCursor, setSearchCursor] = useState<number | null>(null);
  const [draft, setDraft] = useState<Draft | null>(null);
  const [logDraft, setLogDraft] = useState<Draft | null>(null);
  const [draftText, setDraftText] = useState("");
  const [source, setSource] = useState<SourceDetails | null>(null);
  const [sourceDrawerOpen, setSourceDrawerOpen] = useState(false);
  const [exportPreparing, setExportPreparing] = useState(false);
  const [exportStatus, setExportStatus] = useState("");
  const [preparedExport, setPreparedExport] = useState("");
  const selectedSourceRef = useRef<HTMLElement>(null);
  useEffect(() => {
    if (source && sourceDrawerOpen) selectedSourceRef.current?.scrollIntoView({ block: "nearest" });
  }, [source, sourceDrawerOpen]);
  const [viewMode, setViewMode] = useState<ViewMode>(() => safeLocalGet<ViewMode>(viewModeKey) ?? "diary");
  const [motionMode, setMotionMode] = useState<MotionMode>(
    () => safeLocalGet<MotionMode>(motionModeKey) ?? "full"
  );
  const [offlineOptIn, setOfflineOptIn] = useState(false);
  const [offlineSaving, setOfflineSaving] = useState(false);
  const [offlineReady, setOfflineReady] = useState(false);
  const [lastSync, setLastSync] = useState<string | null>(null);
  const [isOffline, setIsOffline] = useState(false);
  const [busy, setBusy] = useState(false);
  const [bootstrapping, setBootstrapping] = useState(false);
  const [bootstrapNotice, setBootstrapNotice] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [knowledgeOpen, setKnowledgeOpen] = useState(false);
  const [exportStart, setExportStart] = useState("");
  const [exportEnd, setExportEnd] = useState("");
  const loadSequence = useRef(0);

  const loadShell = useCallback(async () => {
    setBusy(true);
    setError(null);
    try {
      const [healthData, coverageData, daysData] = await Promise.all([
        apiFetch<Health>("/health"),
        apiFetch<Coverage>("/api/coverage"),
        apiFetch<DaysResponse>("/api/days?limit=45")
      ]);
      setHealth(healthData);
      setCoverage(coverageData);
      setDays(daysData.items);
      setSelectedDay((current) => current || daysData.items[0]?.day || "");
      setIsOffline(false);
      safeLocalSet(shellCacheKey, {
        health: healthData,
        coverage: coverageData,
        days: daysData.items,
        syncedAt: new Date().toISOString()
      });
      setLastSync(new Date().toISOString());
    } catch (caught) {
      if (!(caught instanceof TypeError)) { setError("服务拒绝请求，请重新登录或稍后重试。"); return; }
      const cached = safeLocalGet<{
        health: Health;
        coverage: Coverage;
        days: DayItem[];
        syncedAt: string;
      }>(shellCacheKey);
      if (cached) {
        setIsOffline(true);
        setHealth(cached.health);
        setCoverage(cached.coverage);
        setDays(cached.days);
        setSelectedDay((current) => current || cached.days[0]?.day || "");
        setLastSync(cached.syncedAt);
      } else {
        setError(caught instanceof Error ? caught.message : "无法连接本地服务");
      }
    } finally {
      setBusy(false);
    }
  }, []);

  const loadDay = useCallback(async (day: string) => {
    if (!day) {
      return;
    }
    setBusy(true);
    const sequence = ++loadSequence.current;
    setDraft(null); setLogDraft(null); setDraftText(""); setTimeline([]); setSource(null);
      setError(null);
    try {
      const diaryData = await apiFetch<{ draft: Draft | null }>(`/api/diary/${encodeURIComponent(day)}`);
      if (sequence !== loadSequence.current) return;
      setDraft(diaryData.draft);
      setDraftText(diaryData.draft?.body_markdown ?? "");
      const [timelineData, logData] = await Promise.all([
        apiFetch<TimelineResponse>(`/api/timeline?day=${encodeURIComponent(day)}&limit=160`),
        apiFetch<{ draft: Draft | null }>(`/api/log/${encodeURIComponent(day)}`)
      ]);
      const artifactData = { day, diary: diaryData.draft, log: logData.draft };
      if (sequence !== loadSequence.current) return;
      setTimeline(timelineData.items);
      setTimelineCursor(timelineData.next_cursor);
      setDraft(artifactData.diary);
      setLogDraft(artifactData.log);
      setDraftText(artifactData.diary?.body_markdown ?? "");
      setIsOffline(false);
      const syncedAt = new Date().toISOString();
      setLastSync(syncedAt);
      if (offlineOptIn) {
        safeLocalSet(dayCacheKey(day), { artifact: artifactData, syncedAt });
      }
    } catch (caught) {
      if (sequence !== loadSequence.current) return;
      if (!(caught instanceof TypeError)) { setError("服务拒绝请求，请重新登录或稍后重试。"); return; }
      const cached = safeLocalGet<{ artifact: ArtifactResponse; syncedAt: string }>(dayCacheKey(day));
      if (cached) {
        setIsOffline(true);
        setTimeline([]);
        setTimelineCursor(null);
        setDraft(cached.artifact.diary);
        setLogDraft(cached.artifact.log);
        setDraftText(cached.artifact.diary?.body_markdown ?? "");
        setLastSync(cached.syncedAt);
      } else {
        setError(caught instanceof Error ? caught.message : "无法读取当天材料");
      }
    } finally {
      setBusy(false);
    }
  }, [offlineOptIn]);

  useEffect(() => {
    void loadShell();
  }, [loadShell]);

  useEffect(() => {
    void loadDay(selectedDay);
  }, [loadDay, selectedDay]);

  useEffect(() => {
    setOfflineOptIn(window.localStorage.getItem(offlineOptInKey) === "true");
    setIsOffline(!navigator.onLine);
    const updateOnline = () => setIsOffline(!navigator.onLine);
    window.addEventListener("online", updateOnline);
    window.addEventListener("offline", updateOnline);
    if ("serviceWorker" in navigator) {
      navigator.serviceWorker
        .register("/sw.js")
        .then(async () => {
          const registration = await navigator.serviceWorker.ready;
          const urls = performance
            .getEntriesByType("resource")
            .map((entry) => {
              try {
                const url = new URL(entry.name);
                return `${url.pathname}${url.search}`;
              } catch {
                return "";
              }
            })
            .filter((path) => path.startsWith("/_next/static/"));
          registration.active?.postMessage({ type: "CACHE_SHELL_URLS", urls });
          setOfflineReady(true);
        })
        .catch(() => setOfflineReady(false));
    }
    return () => {
      window.removeEventListener("online", updateOnline);
      window.removeEventListener("offline", updateOnline);
    };
  }, []);

  useEffect(() => {
    const prefersReduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const lowPerformance = window.innerWidth < 600 || navigator.hardwareConcurrency <= 4;
    const nextMotion = prefersReduced ? "off" : lowPerformance && motionMode === "full" ? "light" : motionMode;
    document.body.dataset.motion = nextMotion;
    safeLocalSet(motionModeKey, nextMotion);
    if (nextMotion !== motionMode) {
      setMotionMode(nextMotion);
    }
  }, [motionMode]);

  useEffect(() => {
    safeLocalSet(viewModeKey, viewMode);
  }, [viewMode]);

  useEffect(() => {
    const trimmed = query.trim();
    if (!trimmed) {
      setSearchResults([]);
      setSearchCursor(null);
      return;
    }
    const abort = new AbortController();
    const handle = window.setTimeout(() => {
      apiFetch<SearchResponse>(`/api/search?q=${encodeURIComponent(trimmed)}&limit=40`, {
        signal: abort.signal
      })
        .then((data) => {
          setSearchResults(data.items);
          setSearchCursor(data.next_cursor);
        })
        .catch((caught) => {
          if (!abort.signal.aborted) {
            setError(caught instanceof Error ? caught.message : "搜索失败");
          }
        });
    }, 180);
    return () => {
      window.clearTimeout(handle);
      abort.abort();
    };
  }, [query]);

  const authorDisplayName =
    health?.author_display_name || coverage?.author_display_name || "我";
  const authorshipLabel = useMemo(
    () => buildAuthorshipLabel(authorDisplayName),
    [authorDisplayName]
  );
  const sourceMessages = query.trim() ? searchResults : timeline;
  const sourceCursor = query.trim() ? searchCursor : timelineCursor;
  const selectedDayCount = useMemo(
    () => days.find((item) => item.day === selectedDay)?.count ?? 0,
    [days, selectedDay]
  );
  const dayTouches = useMemo(() => {
    const seen = new Set<string>();
    return timeline
      .filter((message) => isOwnerAuthorship(message.authorship_kind) && !message.excluded_from_diary)
      .map((message) => compactExcerpt(message.content_text))
      .filter((item) => {
        if (!item || seen.has(item)) {
          return false;
        }
        seen.add(item);
        return true;
      })
      .slice(0, 5);
  }, [timeline]);

  const openSource = async (messageId: number) => {
    setError(null);
    await openCitation(messageId, "message");
  };

  const openCitation = async (identifier: number, kind: "evidence" | "message") => {
    const path = kind === "evidence" ? `/api/evidence/${identifier}` : `/api/source/${identifier}`;
    try {
      const detail = await apiFetch<SourceDetails>(path);
      safeLocalSet(`palimpsest:source:${path}`, detail);
      safeLocalSet(`palimpsest:source:/api/source/${detail.message.id}`, detail);
      setSource(detail); setSourceDrawerOpen(true);
    } catch (caught) {
      const cached = caught instanceof TypeError ? safeLocalGet<SourceDetails>(`palimpsest:source:${path}`) : null;
      if (cached) { setSource(cached); setSourceDrawerOpen(true); }
      else setError("这个出处暂时无法读取；离线时需要先保存出处。");
    }
  };

  const downloadBundle = async (all = false) => {
    if (!days.length) {
      setError("当前尚无已归档记录，请先点击「一键扫描本机 AI 对话」导入对话后再导出。");
      return;
    }
    setExportPreparing(true); setError(null); setPreparedExport("");
    setExportStatus("正在后台准备完整档案，可继续阅读；完成后自动下载。");
    try {
      const start = exportStart || selectedDay || days[0]?.day || "";
      const end = exportEnd || start;
      type ExportJob = { id: string; state: string; error?: string; download_url?: string; started_at?: string };
      let job = await apiFetch<ExportJob>("/api/exports", { method: "POST", body: JSON.stringify(all ? {} : { start, end }) });
      while (job.state === "queued" || job.state === "running") {
        await new Promise(resolve => setTimeout(resolve, 2000));
        job = await apiFetch<ExportJob>(`/api/exports/${job.id}`);
      }
      if (job.state !== "ready" || !job.download_url) throw new Error(job.error || "导出未完成，请重试。");
      const url = `/api/palimpsest${job.download_url}`;
      setPreparedExport(url);
      setExportStatus(`档案已准备好${job.started_at ? ` · 快照 ${new Date(job.started_at).toLocaleString("zh-CN")}` : ""}`);
      const anchor = document.createElement("a"); anchor.href = url;
      anchor.download = `留白-${all ? "全部档案" : `${start}--${end}`}.zip`; anchor.click();
    } catch (caught) { setError(caught instanceof Error ? caught.message : "导出失败"); }
    finally { setExportPreparing(false); }
  };

  const bootstrapArchive = async () => {
    setBootstrapping(true);
    setError(null);
    setBootstrapNotice(null);
    try {
      const result = await apiFetch<BootstrapResponse>("/api/ingest/bootstrap", {
        method: "POST",
        body: "{}"
      });
      setBootstrapNotice(result.message);
      await loadShell();
      if (result.latest_day) {
        setSelectedDay(result.latest_day);
      }
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : "本机对话扫描失败，请稍后重试。");
    } finally {
      setBootstrapping(false);
    }
  };

  const generateDraft = async () => {
    if (!selectedDay) {
      setError("尚未选择日期，请先扫描本机对话或在左侧选择日期。");
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const nextDraft = await apiFetch<Draft>(
        `/api/diary/${encodeURIComponent(selectedDay)}/generate-extractive`,
        { method: "POST", body: "{}" }
      );
      setDraft(nextDraft);
      setDraftText(nextDraft.body_markdown);
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : "生成失败");
    } finally {
      setBusy(false);
    }
  };

  const notifyServiceWorker = async (message: Record<string, unknown>) => {
    if (!("serviceWorker" in navigator)) {
      return;
    }
    const registration = await navigator.serviceWorker.ready;
    registration.active?.postMessage(message);
  };

  const enableOfflineSave = async () => {
    if (!selectedDay) {
      setError("请先扫描导入本机对话并选择日期后，再开启离线保存。");
      return;
    }
    setOfflineSaving(true);
    setError(null);
    try {
      window.localStorage.setItem(offlineOptInKey, "true");
      setOfflineOptIn(true);
      safeLocalSet(dayCacheKey(selectedDay), {
        artifact: { day: selectedDay, diary: draft, log: logDraft },
        syncedAt: new Date().toISOString()
      });
      await notifyServiceWorker({ type: "SENSITIVE_CACHE_ON" });
      await loadShell();
      if (!safeLocalGet(shellCacheKey) || !safeLocalGet(dayCacheKey(selectedDay))) {
        throw new Error("离线保存未完成，请检查浏览器存储权限后重试。");
      }
      for (const identifier of draft?.evidence_ids ?? []) {
        try {
          const path = `/api/evidence/${identifier}`;
          const detail = await apiFetch<SourceDetails>(path);
          safeLocalSet(`palimpsest:source:${path}`, detail);
          safeLocalSet(`palimpsest:source:/api/source/${detail.message.id}`, detail);
        } catch {
          setError("正文已保存，部分出处暂时未能离线保存。");
        }
      }
    } catch (caught) {
      window.localStorage.removeItem(offlineOptInKey);
      setOfflineOptIn(false);
      setError(caught instanceof Error ? caught.message : "离线保存失败，请重试。");
    } finally {
      setOfflineSaving(false);
    }
  };

  const clearOfflineSave = async () => {
    const session = currentSession();
    await clearPrivateData();
    if (session) localStorage.setItem("palimpsest:active-session", JSON.stringify(session));
    setOfflineOptIn(false);
  };

  const loadMoreSources = async () => {
    if (!sourceCursor) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      if (query.trim()) {
        const data = await apiFetch<SearchResponse>(
          `/api/search?q=${encodeURIComponent(query.trim())}&limit=40&cursor=${sourceCursor}`
        );
        setSearchResults((current) => [...current, ...data.items]);
        setSearchCursor(data.next_cursor);
      } else {
        const data = await apiFetch<TimelineResponse>(
          `/api/timeline?day=${encodeURIComponent(selectedDay)}&limit=40&cursor=${sourceCursor}`
        );
        setTimeline((current) => [...current, ...data.items]);
        setTimelineCursor(data.next_cursor);
      }
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : "读取更多来源失败");
    } finally {
      setBusy(false);
    }
  };

  const saveDraft = async () => {
    if (!draft) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const nextDraft = await apiFetch<Draft>(`/api/diary/${draft.id}/revision`, {
        method: "PUT",
        body: JSON.stringify({
          body_markdown: draftText,
          expected_version: draft.version,
          status: "edited"
        })
      });
      setDraft(nextDraft);
      setDraftText(nextDraft.body_markdown);
      if (offlineOptIn && selectedDay && logDraft) {
        safeLocalSet(dayCacheKey(selectedDay), {
          artifact: { day: selectedDay, diary: nextDraft, log: logDraft },
          syncedAt: new Date().toISOString()
        });
      }
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : "保存失败，可能有版本冲突");
    } finally {
      setBusy(false);
    }
  };

  const diaryBody = draftText.trim() || "今天还没有可用于日记的人工证据。";
  const diaryReadingBody = draftText.trim()
    ? diaryBody.replace(/^#\s+.*(?:\r?\n)+/, "").trim()
    : diaryBody;
  const logBody = logDraft?.body_markdown.trim() || "这一天还没有生成确定性日志。";
  const readerLabel = viewMode === "diary" ? "日记阅读页" : "日志阅读页";

  return (
    <main className="shell">
      <aside className="sidebar" aria-label="日期与覆盖状态">
        <div className="brand">
          <div>
            <span className="eyebrow">PALIMPSEST</span>
            <h1>留白</h1>
          </div>
          <span className={health?.ok ? "status-dot ok" : "status-dot"} aria-label="服务状态" />
        </div>
        <button type="button" className="quiet-button" onClick={() => void onLogout()}>退出并清除本机记录</button>

        <label className="searchbox">
          <Search size={16} aria-hidden />
          <input
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            placeholder="搜索原始记录"
            aria-label="搜索本地证据"
          />
        </label>

        <div className="side-section">
          <div className="section-title">
            <BookOpen size={14} aria-hidden />
            日期
          </div>
          <div className="day-list">
            {days.length ? (
              days.map((item) => (
                <button
                  className={item.day === selectedDay ? "day-row active" : "day-row"}
                  key={item.day}
                  onClick={() => setSelectedDay(item.day)}
                  type="button"
                >
                  <span>{item.day}</span>
                  <span>{item.count}</span>
                </button>
              ))
            ) : (
              <p className="muted">尚无归档日期，可在右侧一键扫描本机对话。</p>
            )}
          </div>
        </div>

        <div className="side-section">
          <div className="section-title">
            <Database size={14} aria-hidden />
            覆盖
          </div>
          {coverage?.sources.map((item) => (
            <div className="coverage-row" key={item.source_name}>
              <span>{item.source_name}</span>
              <span>
                {item.file_count} files · {formatBytes(item.bytes_total)}
              </span>
            </div>
          ))}
        </div>
      </aside>

      <section className="workspace" aria-label="阅读区">
        <header className="toolbar">
          <div>
            <span className="eyebrow">DAY</span>
            <h2>{selectedDay || "未选择日期"}</h2>
            <p>
              {selectedDayCount} 条可用人工证据 ·{" "}
              {draft ? `日记 v${draft.version}` : "暂无日记"} ·{" "}
              {logDraft ? `日志 v${logDraft.version}` : "暂无日志"}
            </p>
          </div>
          <div className="actions">
            <details className="export-controls">
              <summary>导出档案</summary>
              {days.length === 0 ? (
                <p className="muted">当前尚无已归档记录，请先完成首次本机对话扫描后再导出。</p>
              ) : (
                <>
                  <label>
                    开始日期
                    <input
                      aria-label="导出开始日期"
                      type="date"
                      value={exportStart || selectedDay}
                      onChange={(event) => setExportStart(event.target.value)}
                    />
                  </label>
                  <label>
                    结束日期
                    <input
                      aria-label="导出结束日期"
                      type="date"
                      value={exportEnd || exportStart || selectedDay}
                      onChange={(event) => setExportEnd(event.target.value)}
                    />
                  </label>
                </>
              )}
              <button
                type="button"
                disabled={exportPreparing || days.length === 0}
                title={days.length === 0 ? "请先扫描导入对话记录" : "导出所选日期与附件"}
                onClick={() => void downloadBundle()}
              >
                导出所选日期与附件
              </button>
              <button
                type="button"
                disabled={exportPreparing || days.length === 0}
                title={days.length === 0 ? "请先扫描导入对话记录" : "导出全部档案与附件"}
                onClick={() => void downloadBundle(true)}
              >
                导出全部档案与附件
              </button>
              {exportStatus && <p role="status">{exportStatus}</p>}
              {preparedExport && <a href={preparedExport} download>下载已准备的档案</a>}
            </details>
            <button type="button" className="text-button" aria-pressed={knowledgeOpen} onClick={() => setKnowledgeOpen(value => !value)}>{knowledgeOpen ? "回到阅读" : "知识与回顾"}</button>
            {busy ? <Loader2 className="spin" size={18} aria-label="加载中" /> : null}
            <div className="segmented" aria-label="阅读模式">
              <button
                aria-pressed={viewMode === "diary"}
                onClick={() => setViewMode("diary")}
                type="button"
              >
                日记
              </button>
              <button
                aria-pressed={viewMode === "log"}
                onClick={() => setViewMode("log")}
                type="button"
              >
                日志
              </button>
            </div>
            <div className="segmented compact-segmented" aria-label="动效">
              {(["full", "light", "off"] as MotionMode[]).map((item) => (
                <button
                  aria-pressed={motionMode === item}
                  key={item}
                  onClick={() => setMotionMode(item)}
                  type="button"
                >
                  动效 {item === "full" ? "完整" : item === "light" ? "轻" : "关"}
                </button>
              ))}
            </div>
            <button className="icon-button" onClick={loadShell} title="刷新" type="button">
              <RefreshCw size={17} aria-hidden />
            </button>
            {offlineOptIn ? (
              <button
                aria-label="清除离线"
                className="icon-button"
                onClick={clearOfflineSave}
                title="清除离线"
                type="button"
              >
                <WifiOff size={17} aria-hidden />
              </button>
            ) : (
              <button
                aria-label="允许离线保存"
                className="icon-button"
                disabled={!selectedDay || offlineSaving}
                onClick={enableOfflineSave}
                title={!selectedDay ? "请先扫描或选择日期后再开启离线保存" : "允许离线保存"}
                type="button"
              >
                <Download size={17} aria-hidden />
              </button>
            )}
            <button
              className="text-button"
              onClick={() => setSourceDrawerOpen((current) => !current)}
              type="button"
            >
              <Archive size={16} aria-hidden />
              {sourceDrawerOpen ? "收起原始记录" : "查看原始记录"}
            </button>
            <button
              className="text-button"
              disabled={!selectedDay || busy || bootstrapping}
              onClick={generateDraft}
              title={!selectedDay ? "请先扫描或选择日期后再生成摘录" : "生成当日原话摘录"}
              type="button"
            >
              <Sparkles size={16} aria-hidden />
              生成摘录
            </button>
            <button
              className="text-button primary"
              disabled={!draft}
              onClick={saveDraft}
              type="button"
            >
              <Save size={16} aria-hidden />
              保存
            </button>
          </div>
        </header>

        {error ? <div className="error-state">{error}</div> : null}
        {bootstrapNotice ? <div className="notice-state" role="status">{bootstrapNotice}</div> : null}

        <div className="reader-layout">
          <article
            className={viewMode === "log" ? "diary-page log-page" : "diary-page"}
            aria-label={readerLabel}
          >
            {!knowledgeOpen && days.length === 0 && !busy ? (
              <section className="onboarding-card" aria-label="首次使用引导">
                <span className="eyebrow">FIRST RUN · LOCAL ONLY</span>
                <h3>开始你的第一页留白</h3>
                <p>
                  留白会以只读方式扫描本机 Antigravity（<code>~/.gemini/antigravity</code>）、Claude Code（
                  <code>~/.claude/projects</code>）与 Codex（<code>~/.codex/sessions</code>）历史对话，
                  自动剥离工具与系统注入噪音，生成零模型幻觉的确定性日志与带逐段出处的首篇摘录草稿。
                </p>
                <button
                  type="button"
                  className="text-button primary onboarding-button"
                  disabled={bootstrapping}
                  onClick={() => void bootstrapArchive()}
                >
                  {bootstrapping ? (
                    <>
                      <Loader2 className="spin" size={16} aria-hidden />
                      正在扫描本机对话并生成首篇记录…
                    </>
                  ) : (
                    <>
                      <Sparkles size={16} aria-hidden />
                      一键扫描本机 AI 对话并生成首篇记录
                    </>
                  )}
                </button>
                <p className="muted">
                  所有原始快照与索引仅保存在本机 <code>data/</code> 目录，不会上传任何外部服务器。
                </p>
              </section>
            ) : (
              <>
                <header className="diary-title">
                  <span className="eyebrow">{viewMode === "diary" ? "DIARY" : "LOG"}</span>
                  <h3>{selectedDay || "未选择日期"}</h3>
                </header>
                {!knowledgeOpen && viewMode === "log" && selectedDay && (
                  <LogHistory
                    key={selectedDay}
                    day={selectedDay}
                    renderBody={(body) => (
                      <LogText
                        text={body}
                        onCitation={(identifier, kind) => void openCitation(identifier, kind)}
                      />
                    )}
                  />
                )}
                {knowledgeOpen ? (
                  <KnowledgePanel day={selectedDay} onSource={(identifier) => void openSource(identifier)} />
                ) : busy && !(viewMode === "diary" ? draft : logDraft) ? (
                  <p role="status">正在读取当天内容…</p>
                ) : viewMode === "diary" ? (
                  <DiaryMarkdown
                    text={diaryReadingBody}
                    onCitation={(identifier, kind) => void openCitation(identifier, kind)}
                  />
                ) : (
                  <LogText text={logBody} onCitation={(identifier, kind) => void openCitation(identifier, kind)} />
                )}
                {!knowledgeOpen && viewMode === "diary" && draft && (
                  <VersionHistory draft={draft} onRestore={() => void loadDay(selectedDay)} />
                )}
                <section className="day-touches" aria-label="当天触及">
                  <span className="eyebrow">TOUCHED</span>
                  {dayTouches.length ? (
                    <ul>
                      {dayTouches.map((item) => (
                        <li key={item}>{item}</li>
                      ))}
                    </ul>
                  ) : (
                    <p>没有可用人工证据。</p>
                  )}
                </section>
              </>
            )}
          </article>

          <aside className="inspector" aria-label="来源与日记">
            <section className="panel">
              <div className="panel-head">
                <ShieldCheck size={15} aria-hidden />
                来源
              </div>
              {source ? (
                <dl className="source-details">
                  <dt>机器</dt><dd>{source.message.source_host}</dd>
                  <dt>来源</dt><dd>{source.raw_event.source_name}</dd>
                  <dt>事件</dt><dd>{source.raw_event.source_event_id ?? "未记录独立事件 ID"}</dd>
                  {source.message.channel_id && <><dt>会话</dt><dd>{source.message.channel_id}</dd></>}
                  <dt>文件</dt>
                  <dd title={source.raw_event.source_path ?? ""}>{shortPath(source.raw_event.source_path)}</dd>
                  <dt>行号</dt>
                  <dd>{source.raw_event.source_line ?? "未知"}</dd>
                  <dt>偏移</dt>
                  <dd>{source.raw_event.source_offset ?? "未知"}</dd>
                  <dt>哈希</dt>
                  <dd>{source.raw_event.raw_sha256 ?? "未知"}</dd>
                </dl>
              ) : (
                <p className="muted">尚未选择来源。</p>
              )}
            </section>

            <section className="panel diary-panel">
              <div className="panel-head">
                <FileText size={15} aria-hidden />
                编辑
                {draft ? <span>v{draft.version}</span> : null}
              </div>
              <textarea
                value={draftText}
                onChange={(event) => setDraftText(event.target.value)}
                placeholder="生成摘录后在这里编辑。"
                aria-label="日记草稿编辑"
              />
            </section>

            <section className="panel compact">
              <div className="panel-head">状态</div>
              <p>
                语义后端：{health?.semantic_backend ?? "未知"} · 外部模型：
                {health?.model_provider_enabled ? "已启用" : "关闭"}
              </p>
              <p>证据条目：{coverage?.evidence_count ?? 0}</p>
              <p className="offline-line">
                {isOffline ? <WifiOff size={14} aria-hidden /> : <Wifi size={14} aria-hidden />}
                <span>{isOffline ? "离线" : "在线"}</span>
                <span>{offlineSaving ? "正在保存离线内容…" : offlineOptIn ? "离线已保存" : "shell-only"}</span>
              </p>
              <p>同步：{lastSync ? readableTime(lastSync) : "未知"}</p>
              <p>Service Worker：{offlineReady ? "ready" : "pending"}</p>
            </section>
          </aside>
        </div>

        <aside className="source-drawer" aria-label="消息时间线" hidden={!sourceDrawerOpen}>
          <header className="source-drawer-head">
            <div>
              <span className="eyebrow">{query.trim() ? "SEARCH" : "SOURCES"}</span>
              <h3>{query.trim() ? `“${query.trim()}”` : selectedDay || "未选择日期"}</h3>
              <p>{source ? `已定位原始消息 ${source.message.id} · ` : ""}{query.trim() ? `${searchResults.length} 条匹配` : busy && !timeline.length ? "正在读取当天时间线" : `${timeline.length} 条当天记录`}</p>
            </div>
            <button
              className="icon-button"
              onClick={() => setSourceDrawerOpen(false)}
              title="关闭原始记录"
              type="button"
            >
              <X size={17} aria-hidden />
            </button>
          </header>

          <section className="timeline-list">
            {source && <article className="message-card selected-source" aria-label="所选原始出处" ref={selectedSourceRef}>
              <div className="message-meta"><strong>所选出处</strong><span>{readableTime(source.message.timestamp_utc)}</span><span>{authorshipLabel[source.message.authorship_kind]}</span></div>
              <p>{source.message.content_text || "空内容事件"}</p>
              <dl className="source-details">
                <dt>机器</dt><dd>{source.message.source_host}</dd>
                <dt>来源</dt><dd>{source.raw_event.source_name}</dd>
                <dt>文件</dt><dd>{source.raw_event.source_path}</dd>
                <dt>行号 / 偏移</dt><dd>{source.raw_event.source_line} / {source.raw_event.source_offset}</dd>
                <dt>SHA256</dt><dd>{source.raw_event.raw_sha256}</dd>
              </dl>
            </article>}
            {sourceMessages.length ? (
              sourceMessages.map((message) => (
                <article className="message-card" key={message.id}>
                  <div className="message-meta">
                    <span>{readableTime(message.timestamp_utc)}</span>
                    <span>{authorshipLabel[message.authorship_kind]}</span>
                    <button onClick={() => void openSource(message.id)} type="button">
                      来源
                    </button>
                  </div>
                  <p>{message.content_text || "空内容事件"}</p>
                  <span className="source-path">{shortPath(message.source_path)}</span>
                </article>
              ))
            ) : !source ? (
              <div className="empty-state">
                <FileText size={22} aria-hidden />
                <span>{query.trim() ? "没有匹配结果" : "这一天还没有可读消息"}</span>
              </div>
            ) : null}
          </section>

          {sourceCursor ? (
            <button className="load-more" onClick={loadMoreSources} type="button">
              载入更多
            </button>
          ) : null}
        </aside>
      </section>
    </main>
  );
}
