"""Official API pricing table loader, fuzzy model matcher, and USD/CNY calculator."""
from __future__ import annotations

import json
import os
import re
from dataclasses import dataclass
from decimal import Decimal
from pathlib import Path
from typing import Any

DEFAULT_PRICING_PATH = Path(__file__).resolve().parent.parent / "config" / "pricing.json"
MILLION = Decimal("1000000")

_STRIP_PATTERNS = [
    re.compile(r"\[.*?\]$"),
    re.compile(r"@.*$"),
    re.compile(r"-v\d+:\d+$", re.IGNORECASE),
    re.compile(r"-\d{8}$"),
    re.compile(r"-\d{4}-\d{2}-\d{2}$"),
    re.compile(r"-cyber-permissive$", re.IGNORECASE),
    re.compile(r"-thinking$", re.IGNORECASE),
    re.compile(r"-tiered-(?:xhigh|high|medium|low)$", re.IGNORECASE),
    re.compile(r"-(?:xhigh|high|medium|low)$", re.IGNORECASE),
    re.compile(r"-(?:preview|latest|exp)(?:-\d{2}-\d{4}|-\d{4})?$", re.IGNORECASE),
]


@dataclass(frozen=True)
class ModelRate:
    """Per-1M-token USD pricing and metadata for a resolved model."""

    matched_key: str
    vendor: str
    family: str
    input_per_1m: Decimal
    output_per_1m: Decimal
    cache_write_per_1m: Decimal
    cache_write_1h_per_1m: Decimal
    cache_read_per_1m: Decimal
    priced: bool = True


def infer_vendor(model: str, deployment: str = "cloud") -> str:
    low = (model or "").strip().lower()
    if low.startswith("claude"):
        return "Anthropic"
    if low.startswith(("gemini", "model_placeholder_", "gemma")):
        return "Google"
    if low.startswith(("gpt", "o1", "o3", "o4", "codex", "chatgpt")):
        return "OpenAI"
    if deployment == "local_oss" or low.startswith(
        ("qwen", "llama", "deepseek", "glm", "mistral", "phi", "yi-", "codestral")
    ):
        return "Open-Source"
    return "Other"


def _dec(val: Any, default: str = "0") -> Decimal:
    if val is None:
        return Decimal(default)
    if isinstance(val, Decimal):
        return val
    return Decimal(str(val))


def _normalize_entry(key: str, raw: dict[str, Any]) -> ModelRate:
    """Support both native per-1M schema and LiteLLM per-token schema."""
    if "input" in raw or "output" in raw:
        inp = _dec(raw.get("input", 0))
        out = _dec(raw.get("output", 0))
        cw = _dec(raw.get("cache_write", inp))
        cw1h = _dec(raw.get("cache_write_1h", cw))
        cr = _dec(raw.get("cache_read", Decimal("0")))
        vendor = str(raw.get("vendor") or infer_vendor(key))
        family = str(raw.get("family") or key)
        return ModelRate(
            matched_key=key,
            vendor=vendor,
            family=family,
            input_per_1m=inp,
            output_per_1m=out,
            cache_write_per_1m=cw,
            cache_write_1h_per_1m=cw1h,
            cache_read_per_1m=cr,
            priced=True,
        )

    inp = _dec(raw.get("input_cost_per_token", 0)) * MILLION
    out = _dec(raw.get("output_cost_per_token", 0)) * MILLION
    cw_raw = raw.get("cache_creation_input_token_cost")
    cw = (_dec(cw_raw) * MILLION) if cw_raw is not None else (inp * Decimal("1.25"))
    cw1h_raw = raw.get("cache_creation_input_token_cost_above_1hr")
    cw1h = (_dec(cw1h_raw) * MILLION) if cw1h_raw is not None else cw
    cr_raw = raw.get("cache_read_input_token_cost")
    cr = (_dec(cr_raw) * MILLION) if cr_raw is not None else (inp * Decimal("0.1"))
    vendor = infer_vendor(key)
    return ModelRate(
        matched_key=key,
        vendor=vendor,
        family=key,
        input_per_1m=inp,
        output_per_1m=out,
        cache_write_per_1m=cw,
        cache_write_1h_per_1m=cw1h,
        cache_read_per_1m=cr,
        priced=bool(inp > 0 or out > 0),
    )


class PricingEngine:
    """Resolves official API token prices with exact, normalized, and fuzzy prefix matching."""

    def __init__(
        self,
        pricing_path: Path | str | None = None,
        override_path: Path | str | None = None,
        usd_to_cny: Decimal | float | str | None = None,
    ) -> None:
        base_path = Path(pricing_path) if pricing_path else DEFAULT_PRICING_PATH
        raw_doc = json.loads(base_path.read_text(encoding="utf-8"))

        if "models" in raw_doc and isinstance(raw_doc["models"], dict):
            raw_models = dict(raw_doc["models"])
            raw_prefixes = list(raw_doc.get("prefix_fallbacks") or [])
            doc_rate = raw_doc.get("usd_to_cny", 7.25)
        else:
            raw_models = {k: v for k, v in raw_doc.items() if isinstance(v, dict)}
            raw_prefixes = []
            doc_rate = 7.25

        if override_path:
            ov_doc = json.loads(Path(override_path).expanduser().read_text(encoding="utf-8"))
            if "models" in ov_doc and isinstance(ov_doc["models"], dict):
                raw_models.update(ov_doc["models"])
                if ov_doc.get("prefix_fallbacks"):
                    raw_prefixes = list(ov_doc["prefix_fallbacks"]) + raw_prefixes
                if "usd_to_cny" in ov_doc:
                    doc_rate = ov_doc["usd_to_cny"]
            else:
                for k, v in ov_doc.items():
                    if isinstance(v, dict):
                        raw_models[k] = v

        env_rate = os.environ.get("LEDGER_USD_TO_CNY")
        effective_rate = usd_to_cny if usd_to_cny is not None else (env_rate if env_rate else doc_rate)
        self.usd_to_cny: Decimal = _dec(effective_rate, "7.25")

        self.rates: dict[str, ModelRate] = {}
        for k, v in raw_models.items():
            if isinstance(v, dict):
                self.rates[k.lower()] = _normalize_entry(k, v)

        self.prefix_rules: list[tuple[str, str]] = sorted(
            [
                (str(item["prefix"]).lower(), str(item["target"]).lower())
                for item in raw_prefixes
                if isinstance(item, dict) and item.get("prefix") and item.get("target")
            ],
            key=lambda pair: len(pair[0]),
            reverse=True,
        )

    def resolve(self, model: str, deployment: str = "cloud") -> ModelRate:
        raw = (model or "").strip()
        low = raw.lower()
        if low in self.rates:
            return self.rates[low]

        candidates: list[str] = []
        cur = low
        for _ in range(3):
            changed = False
            for pat in _STRIP_PATTERNS:
                nxt = pat.sub("", cur)
                if nxt != cur and nxt:
                    candidates.append(nxt)
                    cur = nxt
                    changed = True
            if not changed:
                break

        for cand in candidates:
            if cand in self.rates:
                return self.rates[cand]

        for prefix, target in self.prefix_rules:
            if low.startswith(prefix) and target in self.rates:
                return self.rates[target]

        best_key = ""
        for k in self.rates:
            if low.startswith(k + "-") and len(k) > len(best_key):
                best_key = k
        if best_key:
            return self.rates[best_key]

        return ModelRate(
            matched_key="(unpriced)",
            vendor=infer_vendor(raw, deployment),
            family=raw or "(unknown)",
            input_per_1m=Decimal("0"),
            output_per_1m=Decimal("0"),
            cache_write_per_1m=Decimal("0"),
            cache_write_1h_per_1m=Decimal("0"),
            cache_read_per_1m=Decimal("0"),
            priced=False,
        )

    def price_tokens(
        self,
        model: str,
        *,
        input_tokens: int = 0,
        output_tokens: int = 0,
        cache_write_5m_tokens: int = 0,
        cache_write_1h_tokens: int = 0,
        cache_read_tokens: int = 0,
        deployment: str = "cloud",
    ) -> tuple[ModelRate, dict[str, Decimal]]:
        """Return (ModelRate, bucket_costs_usd) with exact Decimal precision."""
        rate = self.resolve(model, deployment=deployment)
        c_in = (Decimal(input_tokens) * rate.input_per_1m) / MILLION
        c_out = (Decimal(output_tokens) * rate.output_per_1m) / MILLION
        c_cw5 = (Decimal(cache_write_5m_tokens) * rate.cache_write_per_1m) / MILLION
        c_cw1 = (Decimal(cache_write_1h_tokens) * rate.cache_write_1h_per_1m) / MILLION
        c_cr = (Decimal(cache_read_tokens) * rate.cache_read_per_1m) / MILLION
        c_cw = c_cw5 + c_cw1
        c_tot = c_in + c_out + c_cw + c_cr
        return rate, {
            "input": c_in,
            "output": c_out,
            "cache_write": c_cw,
            "cache_read": c_cr,
            "total": c_tot,
        }
