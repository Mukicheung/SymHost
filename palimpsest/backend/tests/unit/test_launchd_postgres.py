import plistlib
from pathlib import Path


def test_postgres_launchd_has_explicit_valid_locale():
    root = Path(__file__).resolve().parents[3]
    configuration = plistlib.loads(
        (root / "ops/launchd/io.palimpsest.postgres.plist").read_bytes()
    )
    assert configuration.get("EnvironmentVariables", {}).get("LC_ALL") == "C"
