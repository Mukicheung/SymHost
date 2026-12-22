from __future__ import annotations

import getpass
import json
import os
import shutil
import stat
from dataclasses import dataclass
from pathlib import Path

import paramiko

from palimpsest.ingest.inventory import is_safe_transcript_path


@dataclass(slots=True)
class RemoteHostSpec:
    alias: str
    host: str
    user: str
    port: int = 22
    expected_hostname: str | None = None
    remote_home: str | None = None


def parse_remote_hosts(raw: str | None = None) -> list[RemoteHostSpec]:
    """
    Parse PALIMPSEST_REMOTE_HOSTS.
    Empty by default (remote SSH collection is opt-in).
    Supported formats:
      1. Comma-separated entries: `workstation=alice@workstation.local,laptop=alice@192.0.2.10:2222`
      2. JSON array of objects: `[{"alias":"workstation","host":"workstation.local","user":"alice"}]`
    """
    value = (raw if raw is not None else os.getenv("PALIMPSEST_REMOTE_HOSTS", "")).strip()
    if not value:
        return []
    default_user = os.getenv("USER") or getpass.getuser() or "user"
    if value.startswith("["):
        parsed = json.loads(value)
        specs: list[RemoteHostSpec] = []
        for item in parsed:
            if not isinstance(item, dict) or not item.get("host"):
                continue
            host = str(item["host"]).strip()
            alias = str(item.get("alias") or host.split(".")[0]).strip()
            specs.append(
                RemoteHostSpec(
                    alias=alias,
                    host=host,
                    user=str(item.get("user") or default_user).strip(),
                    port=int(item.get("port") or 22),
                    expected_hostname=item.get("expected_hostname"),
                    remote_home=item.get("remote_home"),
                )
            )
        return specs

    specs = []
    for token in value.split(","):
        token = token.strip()
        if not token:
            continue
        if "=" in token:
            alias, target = token.split("=", 1)
            alias = alias.strip()
        else:
            target = token
            alias = ""
        if "@" in target:
            user, host_port = target.split("@", 1)
        else:
            user, host_port = default_user, target
        if ":" in host_port:
            host, port_str = host_port.rsplit(":", 1)
            port = int(port_str)
        else:
            host, port = host_port, 22
        host = host.strip()
        if not alias:
            alias = host.split(".")[0].replace("-", "_")
        specs.append(
            RemoteHostSpec(
                alias=alias,
                host=host,
                user=user.strip() or default_user,
                port=port,
                expected_hostname=item_expected_hostname(host),
            )
        )
    return specs


def item_expected_hostname(host: str) -> str | None:
    # Only enforce hostname pinning when connecting via mDNS / symbolic hostname, not bare IP
    cleaned = host.strip().removesuffix(".local")
    if cleaned and not all(ch.isdigit() or ch == "." or ch == ":" for ch in cleaned):
        return cleaned
    return None


def canonical_remote_host(value: str, expected_hostname: str = "workstation") -> str:
    actual = value.strip().removesuffix(".local")
    expected = expected_hostname.strip().removesuffix(".local")
    if expected and actual.lower() != expected.lower():
        raise ValueError(f"unexpected remote host identity: {actual!r} != {expected!r}")
    base = expected or actual
    return f"{base}.local"


def connect_remote(spec: RemoteHostSpec) -> paramiko.SSHClient:
    ssh_dir = Path.home() / ".ssh"
    client = paramiko.SSHClient()
    known_hosts = ssh_dir / "known_hosts"
    if known_hosts.exists():
        client.load_host_keys(str(known_hosts))
    else:
        client.load_system_host_keys()
    keys = [
        str(path)
        for path in ssh_dir.glob("id_*")
        if path.is_file() and path.suffix != ".pub"
    ]
    client.connect(
        spec.host,
        port=spec.port,
        username=spec.user,
        key_filename=keys or None,
        timeout=15,
        auth_timeout=15,
        allow_agent=True,
        look_for_keys=bool(keys),
    )
    return client


def _sync_single_file(
    sftp, remote: str, entry, local: Path, totals: dict, *, append_only: bool = True
) -> None:
    totals["files"] += 1
    local.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    if (
        local.exists()
        and local.stat().st_size == entry.st_size
        and int(local.stat().st_mtime) == int(entry.st_mtime)
    ):
        totals["unchanged"] += 1
        return
    temporary = local.with_suffix(local.suffix + ".download")
    start = 0
    with sftp.open(remote, "rb") as source:
        if append_only and local.exists() and entry.st_size > local.stat().st_size:
            amount = min(4096, local.stat().st_size)
            with local.open("rb") as prior:
                unchanged = prior.read(amount) == source.read(amount)
            if unchanged:
                shutil.copyfile(local, temporary)
                start = local.stat().st_size
        source.seek(start)
        with temporary.open("ab" if start else "wb") as target:
            remaining = entry.st_size - start
            while remaining:
                chunk = source.read(min(1024 * 1024, remaining))
                if not chunk:
                    break
                target.write(chunk)
                remaining -= len(chunk)
                totals["downloaded_bytes"] += len(chunk)
            target.flush()
            os.fsync(target.fileno())
    temporary.chmod(0o600)
    os.utime(temporary, (entry.st_mtime, entry.st_mtime))
    os.replace(temporary, local)


def sync_remote_host(spec: RemoteHostSpec, mirror_root: Path) -> dict:
    client = connect_remote(spec)
    try:
        _, out_host, _ = client.exec_command("hostname", timeout=15)
        raw_hostname = out_host.read().decode().strip()
        if spec.expected_hostname:
            host = canonical_remote_host(raw_hostname, spec.expected_hostname)
        else:
            host = f"{raw_hostname.removesuffix('.local')}.local" if raw_hostname else spec.host

        remote_home = spec.remote_home
        if not remote_home:
            _, out_home, _ = client.exec_command("printf %s \"$HOME\"", timeout=15)
            remote_home = out_home.read().decode().strip() or f"/Users/{spec.user}"

        sftp = client.open_sftp()
        totals = {
            "alias": spec.alias,
            "host": host,
            "remote_home": remote_home,
            "files": 0,
            "downloaded_bytes": 0,
            "unchanged": 0,
        }

        # 1. Claude Code & Codex JSONL trees
        for kind, rel_root in [
            ("claude", ".claude/projects"),
            ("codex", ".codex/sessions"),
        ]:
            source_root = f"{remote_home.rstrip('/')}/{rel_root}"
            try:
                sftp.stat(source_root)
            except OSError:
                continue
            pending = [source_root]
            while pending:
                directory = pending.pop()
                for entry in sftp.listdir_attr(directory):
                    remote = directory + "/" + entry.filename
                    if not is_safe_transcript_path(Path(remote)):
                        continue
                    if stat.S_ISDIR(entry.st_mode):
                        pending.append(remote)
                        continue
                    if not stat.S_ISREG(entry.st_mode) or not remote.endswith(".jsonl"):
                        continue
                    local = mirror_root / kind / Path(remote).relative_to(source_root)
                    _sync_single_file(sftp, remote, entry, local, totals, append_only=True)

        # 2. Antigravity brain transcripts
        ag_root = f"{remote_home.rstrip('/')}/.gemini/antigravity/brain"
        try:
            brain_entries = sftp.listdir_attr(ag_root)
        except OSError:
            brain_entries = []
        for entry in brain_entries:
            if not stat.S_ISDIR(entry.st_mode):
                continue
            conv_id = entry.filename
            remote = f"{ag_root}/{conv_id}/.system_generated/logs/transcript.jsonl"
            try:
                t_stat = sftp.stat(remote)
            except OSError:
                continue
            if not stat.S_ISREG(t_stat.st_mode) or t_stat.st_size == 0:
                continue
            local = (
                mirror_root
                / "antigravity"
                / conv_id
                / ".system_generated"
                / "logs"
                / "transcript.jsonl"
            )
            _sync_single_file(sftp, remote, t_stat, local, totals, append_only=True)

        # 3. Optional MetaBot SQLite dbs
        for db_name in (
            "sessions.db",
            "sessions.db-wal",
            "sessions.db-shm",
            "activity.db",
            "activity.db-wal",
            "activity.db-shm",
        ):
            remote_db = f"{remote_home.rstrip('/')}/.metabot/{db_name}"
            try:
                db_stat = sftp.stat(remote_db)
            except OSError:
                continue
            local_db = mirror_root / "metabot_db" / db_name
            _sync_single_file(sftp, remote_db, db_stat, local_db, totals, append_only=False)

        mirror_root.mkdir(parents=True, exist_ok=True, mode=0o700)
        (mirror_root / "identity.json").write_text(json.dumps(totals, indent=2), encoding="utf-8")
        return totals
    finally:
        client.close()


def sync_configured_remotes(remotes_root: Path, raw_config: str | None = None) -> dict:
    specs = parse_remote_hosts(raw_config)
    if not specs:
        return {"enabled": False, "hosts": {}}
    results: dict[str, dict] = {}
    for spec in specs:
        results[spec.alias] = sync_remote_host(spec, remotes_root / spec.alias)
    return {"enabled": True, "hosts": results}
