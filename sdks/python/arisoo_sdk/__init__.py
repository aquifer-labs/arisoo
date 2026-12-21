"""Standard-library helpers for the Arisoo worker protocol."""

import json
import os

__all__ = ["get_context", "get_secret", "emit_result"]


def get_context():
    """Return the Arisoo job context as a dictionary."""
    context = json.loads(os.environ["ARISOO_CONTEXT_JSON"])
    if not isinstance(context, dict):
        raise ValueError("Arisoo context must be a JSON object")
    return context


def get_secret(name):
    """Return a secret injected under the given environment variable, or None."""
    return os.environ.get(name)


def emit_result(ok, *, summary=None, rows_processed=None, error_detail=None):
    """Write the final structured result line to stdout."""
    result = {"ok": bool(ok)}
    if summary is not None:
        result["summary"] = summary
    if rows_processed is not None:
        result["rowsProcessed"] = rows_processed
    if error_detail is not None:
        result["errorDetail"] = error_detail
    print(json.dumps(result, ensure_ascii=False, allow_nan=False), flush=True)
