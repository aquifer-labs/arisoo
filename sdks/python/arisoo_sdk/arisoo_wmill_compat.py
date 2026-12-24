"""Local equivalents of common legacy scheduler Python variable and resource calls."""

import fcntl
import json
import os
from pathlib import Path
import re
import sys
import tempfile

from . import get_context, get_secret

__all__ = ["get_variable", "set_variable", "get_resource"]


def _state_file(kind):
    override = os.environ.get(f"ARISOO_WMILL_{kind.upper()}_FILE")
    if override:
        return Path(override)
    return Path(get_context()["config_dir"]) / ".arisoo" / f"wmill-{kind}.json"


def _read_state(path):
    try:
        with path.open(encoding="utf-8") as source:
            state = json.load(source)
    except FileNotFoundError:
        return {}
    if not isinstance(state, dict):
        raise ValueError("legacy scheduler state must be a JSON object")
    return state


def _injected(path):
    name = re.sub(r"[^A-Z0-9_]", "_", path.upper())
    value = get_secret(path)
    return get_secret(name) if value is None else value


def get_variable(path):
    """Read an injected variable or one saved in the local state file."""
    value = _injected(path)
    if value is not None:
        return value
    return _read_state(_state_file("variables"))[path]


def set_variable(path, value, is_secret=False):
    """Persist a local variable atomically and warn on stderr about local state."""
    if is_secret:
        print("Arisoo: legacy scheduler secret variables must use the secret provider.", file=sys.stderr)
        raise ValueError("Cannot persist a legacy scheduler secret variable in local state")

    target = _state_file("variables")
    target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd = os.open(target.with_name(target.name + ".lock"), os.O_CREAT | os.O_RDWR, 0o600)
    with os.fdopen(fd, "r+") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        state = _read_state(target)
        state[path] = value
        temp_path = None
        try:
            with tempfile.NamedTemporaryFile(
                mode="w", encoding="utf-8", dir=target.parent, delete=False
            ) as output:
                temp_path = Path(output.name)
                json.dump(state, output, ensure_ascii=False, allow_nan=False)
                output.write("\n")
                output.flush()
                os.fsync(output.fileno())
            os.replace(temp_path, target)
        finally:
            if temp_path is not None:
                temp_path.unlink(missing_ok=True)
    print("Arisoo: legacy scheduler variable saved to local state.", file=sys.stderr)


def get_resource(path):
    """Read a JSON resource from the environment or local resources file."""
    value = _injected(path)
    if value is not None:
        return json.loads(value)
    return _read_state(_state_file("resources"))[path]
