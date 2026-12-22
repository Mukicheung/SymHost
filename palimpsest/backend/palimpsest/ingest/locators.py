from hashlib import sha256
from pathlib import Path

from sqlalchemy import select

from palimpsest.db.models import RawEvent, SourceFile


def verify_raw_locators(session, archive, *, repair=False):
    verified = 0
    repairs = []
    handle = None
    current_path = None
    query = select(RawEvent, SourceFile.normalized_path).join(
        SourceFile, SourceFile.id == RawEvent.source_file_id
    ).order_by(RawEvent.raw_archive_path, RawEvent.archive_offset)
    try:
        for raw, source_path in session.execute(query).yield_per(1000):
            if current_path != raw.raw_archive_path:
                if handle:
                    handle.close()
                current_path = raw.raw_archive_path
                handle = Path(current_path).open("rb")
            handle.seek(raw.archive_offset)
            if sha256(handle.readline()).hexdigest() != raw.raw_sha256:
                if not repair:
                    raise ValueError(f"raw locator integrity failure: id={raw.id}")
                source = Path(source_path)
                with source.open("rb") as original:
                    original.seek(raw.source_offset)
                    line = original.readline()
                if sha256(line).hexdigest() != raw.raw_sha256:
                    raise ValueError(f"original bytes no longer match: id={raw.id}")
                snapshot = archive.snapshot_range(
                    source, source_name=raw.source_name, offset=raw.source_offset,
                    end=raw.source_offset + len(line),
                )
                if snapshot.sha256 != raw.raw_sha256:
                    raise ValueError(f"original changed during verified repair: id={raw.id}")
                repairs.append({"id": raw.id, "prior_path": raw.raw_archive_path,
                                "prior_offset": raw.archive_offset, "source_path": source_path,
                                "source_offset": raw.source_offset, "sha256": raw.raw_sha256,
                                "replacement_path": str(snapshot.path), "replacement_offset": 0})
                raw.raw_archive_path = str(snapshot.path)
                raw.archive_offset = 0
            verified += 1
    finally:
        if handle:
            handle.close()
    session.flush()
    return {"verified": verified, "repairs": repairs, "original_source_modified": False}
