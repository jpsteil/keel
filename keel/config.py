"""Settings, from .env in the project folder or the environment."""
import os
import re
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


@dataclass(frozen=True)
class Config:
    user: str
    password: str = field(repr=False)
    host: str
    db_port: int
    cert: Path
    library: str
    port: int


def load(env_file: Path = ROOT / ".env") -> Config:
    values = {}
    if env_file.is_file():
        for line in env_file.read_text().splitlines():
            name, equals, value = line.partition("=")
            if equals and not name.lstrip().startswith("#"):
                values[name.strip()] = value.strip()
    values.update({k: v for k, v in os.environ.items() if k.startswith("KEEL_")})

    missing = [n for n in ("KEEL_USER", "KEEL_PASSWORD") if not values.get(n)]
    if missing:
        raise SystemExit(f"Fill in {' and '.join(missing)} in {env_file} first. "
                         "Copy .env.example if there is no .env yet.")
    library = values.get("KEEL_LIBRARY", "KEEL").upper()
    if not re.fullmatch(r"[A-Z$#@][A-Z0-9$#@_]{0,9}", library):
        raise SystemExit("KEEL_LIBRARY isn't a library name.")
    return Config(
        user=values["KEEL_USER"], password=values["KEEL_PASSWORD"],
        host=values.get("KEEL_HOST", "pub400.com"),
        db_port=int(values.get("KEEL_DB_PORT", "8076")),
        cert=ROOT / values.get("KEEL_CERT", "certs/pub400.pem"),
        library=library, port=int(values.get("KEEL_PORT", "8410")))
