import pytest

from palimpsest.ingest.remote import canonical_remote_host, parse_remote_hosts


def test_remote_hosts_are_disabled_by_default(monkeypatch):
    monkeypatch.delenv("PALIMPSEST_REMOTE_HOSTS", raising=False)
    assert parse_remote_hosts() == []


def test_dns_suffix_change_does_not_break_verified_remote_identity():
    assert canonical_remote_host("workstation\n", "workstation") == "workstation.local"
    assert canonical_remote_host("workstation.local\n", "workstation") == "workstation.local"
    with pytest.raises(ValueError, match="identity"):
        canonical_remote_host("another-machine.local", "workstation")


def test_parse_remote_hosts_supports_csv_and_json():
    specs = parse_remote_hosts("workstation=alice@workstation.local,devbox=bob@198.51.100.12:2222")
    assert len(specs) == 2
    assert specs[0].alias == "workstation"
    assert specs[0].user == "alice"
    assert specs[0].expected_hostname == "workstation"
    assert specs[1].alias == "devbox"
    assert specs[1].port == 2222
    assert specs[1].expected_hostname is None
