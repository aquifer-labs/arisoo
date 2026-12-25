---
name: arisoo
description: Query and inspect an RBAC-scoped Arisoo DuckLake/DuckDB data lakehouse over MCP. Use when asked to discover tables, run bounded SQL queries, check data freshness, trace lineage, or inspect runs.
---

# Arisoo Lakehouse MCP

Arisoo serves a unified MCP interface governed by declarative `[mcp.profiles.<name>]` RBAC profiles in `arisoo.toml`.

## Core Workflow

1. **Discover first**: Call `arisoo_catalog` (optionally with `schema`, `table`, or `search`) before writing SQL. Forbidden schemas and tables are filtered out automatically.
2. **Query safely**: Call `arisoo_query` with bounded read-only SQL (`max_rows <= 500`, `timeout_sec <= 60`). Prefer `tsv` or `compact_json` output formats.
3. **Check freshness & lineage**: Use `arisoo_freshness` (`only_stale: true` for alerts) and `arisoo_lineage` (`direction: "both" | "upstream" | "downstream"`).
4. **Scoped authoring** (only when profile `mode` is `readwrite`, `author`, or `admin`): Use `arisoo_execute_write` with a concise `reason` and prefer `dry_run: true` first.

## Launch Profiles

Configure harnesses using the CLI installer:

```bash
arisoo plugin install --harness <agy|claude|codex|pi|openbot|all> --profile <name> --config /path/to/arisoo.toml
arisoo plugin status
```

All tool calls enforce profile permissions fail-closed in both `tools/list` and `tools/call`. Credentials resolve Keychain-first with environment fallback for isolated Unix users.
