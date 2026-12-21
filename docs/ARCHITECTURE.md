# Arisoo Architecture

## Modules

```text
Sources/
  CDuckDB/             System library binding to Homebrew/custom libduckdb.dylib & duckdb.h
  ArisooCore/          Config (TOML), TenantScope, SecretProvider (Keychain/Env/tfvars), domain models, JSONValue
  ArisooEngine/        ~Copyable DuckDB C API RAII wrappers, chunk streaming budgets, warm pool, DuckLake 1.1 & federation, backup verifier
  ArisooSQL/           -- @model/-- @audit parser, SQLMesh importer, DAG lineage, transactional incremental runner, audits, freshness SLAs
  ArisooOrchestrator/  5/6-field cron (IANA TZ), QoS pools, coalesced ticks, flock, pgid SIGTERM->SIGKILL, RAM headroom guard, SQLite ledger
  ArisooPolyglot/      In-process Swift ArisooJob protocol + external Python/Rust/Java worker runner (env-only secrets, NDJSON/Parquet handoff)
  ArisooMCP/           Native Swift stdio & loopback HTTP MCP server, SQL read-only lexer guard, compact TSV/columnar formatter, RO/author gates
  ArisooWeb/           Loopback REST API + embedded zero-build HTML/SVG DAG UI
  arisoo/              Unified CLI entrypoint (init, run, sql, mcp, ui, daemon, backup, maintenance, tenant, doctor, migrate-sqlmesh)
```

## Concurrency & Apple Silicon Design

- **Swift 6.4 strict concurrency:** All mutable runtime state is isolated in actors (`ConnectionPool`, `Scheduler`, `RunLedger`).
- **Zero-copy chunk extraction:** `ArisooEngine` reads `duckdb_data_chunk` vectors directly and terminates chunk fetching immediately upon hitting `maxRows` or `maxBytes`.
- **Hard query deadlines:** Every query runs with a deadline task calling `duckdb_interrupt` on expiry.
- **QoS pool isolation:** Interactive MCP and Web UI stay on default/user-initiated priority; `fast` and `io` pools run at `.utility`; `heavy` and `backup` pools run at `.background` with free-RAM checks.

## Multi-Tenancy (Variant 2)

- `lake_shared` holds household/team-shared domains (`fin.*`, `ref.*`, `ops.*`, etc.).
- Each tenant gets its own catalog (`lake_<tenant>`), distinct Postgres role, and POSIX `0700` Parquet directory.
- `arisoo mcp --tenant <id>` attaches only `lake_shared` (`READ_ONLY`) and `lake_<tenant>`, then restricts external file access and enforces `SQLReadOnlyGuard` in read-only mode.

## Polyglot Worker Protocol

External jobs (`python`, `rust`, `java`, `exec`) receive:
- `ARISOO_CONTEXT_JSON`: JSON object containing `job_id`, `run_id`, `tenant`, `config_dir`, `args`, `timestamp_utc`, and `output_path`.
- Requested secrets injected strictly into child process environment variables (never argv or logs).
- Process executes in its own process group (`setpgid`) so timeout expiry cleanly terminates the entire subprocess tree (`SIGTERM` -> grace period -> `SIGKILL`).
- The final stdout JSON line (if matching `{"ok": ...}`) is captured as structured run metadata.
