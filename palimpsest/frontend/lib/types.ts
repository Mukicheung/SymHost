export type AuthorshipKind =
  | "primary_user"
  | "muki"
  | "assistant"
  | "tool"
  | "system"
  | "context_restore"
  | "instruction_echo"
  | "agent_task_brief"
  | "hook_constraint"
  | "uncertain"
  | "unknown";

export type Message = {
  id: number;
  day_shanghai: string | null;
  timestamp_utc: string | null;
  speaker_type: "human" | "assistant" | "system" | "tool" | "unknown";
  actor_role: string;
  authorship_kind: AuthorshipKind;
  content_text: string;
  source_path: string;
  source_host: string;
  channel_id: string | null;
  sender_id: string | null;
  session_id: string | null;
  provenance_kind: string;
  excluded_from_diary: boolean;
};

export type Draft = {
  id: number;
  day_shanghai: string;
  kind: string;
  status: string;
  body_markdown: string;
  evidence_ids: number[];
  version: number;
};

export type ArtifactResponse = {
  day: string;
  diary: Draft | null;
  log: Draft;
};

export type LogHistoryItem = Omit<Draft, "body_markdown" | "evidence_ids"> & {
  created_at: string;
  updated_at: string;
  parent_draft_id: number | null;
  is_current: boolean;
  repairs: {
    id: number;
    created_at: string;
    rule_version: string;
    reason: string;
    before: Record<string, unknown>;
    after: Record<string, unknown>;
  }[];
};

export type LogHistoryResponse = { items: LogHistoryItem[]; current_draft_id: number | null };

export type DayItem = {
  day: string;
  count: number;
};

export type CoverageSource = {
  source_name: string;
  file_count: number;
  bytes_total: number;
  last_seen_at: string | null;
};

export type Coverage = {
  sources: CoverageSource[];
  message_count: number;
  evidence_count: number;
  author_display_name?: string;
  gaps: string[];
};

export type Health = {
  ok: boolean;
  db: boolean;
  pgvector_available: boolean;
  pgvector_installed: boolean;
  semantic_backend: string;
  model_provider_enabled: boolean;
  author_display_name?: string;
  time_utc: string;
};

export type BootstrapResponse = {
  ok: boolean;
  files_scanned: number;
  messages_inserted: number;
  total_messages: number;
  generated_days: string[];
  latest_day: string | null;
  message: string;
};

export type SourceDetails = {
  message: Message;
  raw_event: {
    id: number | null;
    source_path: string | null;
    source_name: string | null;
    source_event_id: string | null;
    source_offset: number | null;
    source_line: number | null;
    raw_sha256: string | null;
    raw_redacted: boolean;
  };
};
