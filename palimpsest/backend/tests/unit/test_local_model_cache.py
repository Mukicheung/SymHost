import sys
from types import SimpleNamespace

from palimpsest.adapters.authorship import OWNER_AUTHORSHIP_KINDS, is_owner_authorship
from palimpsest.services import knowledge


def test_complete_local_weights_do_not_request_hub_metadata(tmp_path, monkeypatch):
    snapshot = tmp_path / ".cache/huggingface/models--intfloat--multilingual-e5-small/snapshots"
    snapshot = snapshot / knowledge.MODEL_REVISION
    snapshot.mkdir(parents=True)
    (snapshot / "model.safetensors").write_bytes(b"fixture-weights")
    calls = []

    def model(*args, **kwargs):
        calls.append(kwargs)
        return object()

    monkeypatch.setattr(knowledge, "PROJECT_ROOT", tmp_path)
    monkeypatch.setitem(sys.modules, "torch", SimpleNamespace(set_num_threads=lambda count: None))
    monkeypatch.setitem(
        sys.modules, "sentence_transformers", SimpleNamespace(SentenceTransformer=model)
    )
    knowledge.LocalEncoder()
    assert calls[0]["local_files_only"] is True


def test_global_huggingface_hub_cache_is_also_detected(tmp_path, monkeypatch):
    fake_home = tmp_path / "user_home"
    hub_snap = (
        fake_home
        / ".cache/huggingface/hub/models--intfloat--multilingual-e5-small/snapshots"
        / knowledge.MODEL_REVISION
    )
    hub_snap.mkdir(parents=True)
    (hub_snap / "model.safetensors").write_bytes(b"global-weights")

    monkeypatch.setattr(knowledge, "PROJECT_ROOT", tmp_path / "empty_project")
    monkeypatch.setenv("HOME", str(fake_home))
    monkeypatch.delenv("HF_HOME", raising=False)
    cache_dir, has_local = knowledge._resolve_model_cache()
    assert has_local is True
    assert cache_dir == fake_home / ".cache/huggingface/hub"


def test_owner_authorship_backward_compatibility():
    assert "primary_user" in OWNER_AUTHORSHIP_KINDS
    assert is_owner_authorship("primary_user") is True
    assert is_owner_authorship("assistant") is False
    assert is_owner_authorship("agent_task_brief") is False
    assert is_owner_authorship(None) is False
