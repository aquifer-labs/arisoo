"""Compatibility import for legacy scheduler jobs running under Arisoo."""

from arisoo_sdk.arisoo_wmill_compat import get_resource, get_variable, set_variable

__all__ = ["get_variable", "set_variable", "get_resource"]
