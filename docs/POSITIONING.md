# Why Arisoo vs. dbt, SQLMesh, Airflow, and Dagster

Traditional data stacks assume a cloud warehouse, a Kubernetes cluster, and a dedicated data engineering team. When applied to a personal, household, or small-team lakehouse driven by 24/7 AI agents, they impose massive operational and token overhead.

| Dimension | dbt / SQLMesh + Airflow / Dagster / Windmill | Arisoo (아리수) |
| --- | --- | --- |
| **Install & boot** | Docker Compose, JVM/Python venvs, Postgres metadata DBs, multiple workers, YAML/Jinja boilerplate | One native binary (`brew install aquifer-labs/tap/arisoo && arisoo init`), `<2s` to live lakehouse |
| **Idle memory** | ~1.5–2.5 GiB across scheduler, webserver, workers, and UI containers | ~15–30 MiB native Swift process |
| **Model layer** | Jinja macros, `profiles.yml`, hundreds of shadow `sqlmesh__*` catalog objects | Plain `.sql` files with a 3-line `-- @model(...)` header; zero shadow catalog bloat |
| **Scheduling** | Separate orchestrator with heavy workers and missed-run avalanches | Built-in 5/6-field cron + asset DAG, isolated QoS pools (`fast`, `io`, `heavy`, `backup`), coalesced missed ticks |
| **Multi-DB federation** | Requires external connectors or Trino/Presto | Native `dux`-inspired DuckDB 2.0 federation (DuckLake, Postgres, ClickHouse, SQLite, Parquet, JSON) |
| **Agent MCP latency** | Cold-start `uvx` or per-query CLI subprocess (~500–5000 ms) | In-process `libduckdb.dylib` with warm pooled connections (~2–15 ms) |
| **Agent token cost** | Verbose JSON arrays of objects + 4–5 discovery calls per task | Default compact `tsv` / columnar `compact_json`, hard `max_rows` & `max_bytes` budgets, single-call `arisoo_catalog` (~400 tokens) |
| **Agent safety & multi-tenancy** | Shared superuser creds or fragile prompt rules | Tenant-locked `lake_shared` (RO) + `lake_<tenant>` (`0700` Parquet + distinct PG role), `enable_external_access = false`, SQL lexer guard, read-only default with gated `--mode author` |
| **Language choice** | Python-only or SQL+Jinja | Swift-native first-class jobs + Spark-style Polyglot Worker SDK (Python, Rust, Java) |
| **Backup verification** | Dump-only or row-count checks (can pass on empty Parquet dirs!) | Built-in pinned-snapshot row-hash rehearsal comparing live vs. restored copy |

## Design Principles for AI Agents

1. **Cheap to discover:** `arisoo_catalog` returns schemas, tables, column types, docstrings, and freshness SLA status in one compact response.
2. **Hard token ceilings:** Every query respects `max_rows` (default 50, cap 500) and `max_bytes` (default 16 KiB, cap 64 KiB) during chunk streaming — stopping before wasting memory or context tokens.
3. **Self-healing autonomy:** Built-in DuckLake maintenance (`flush_inlined_data`, `rewrite_data_files(delete_threshold => ...)`, `merge_adjacent_files`, `expire_snapshots`, `cleanup_old_files`) prevents small-file degradation without external scripts.
4. **Safe authoring loop:** Builder agents using `--mode author` must dry-run with `arisoo_propose_model` (`EXPLAIN` + schema diff + audit preview) before `arisoo_apply_model` promotes a model atomically.
5. **Zero prompt-trust security:** Multi-tenant isolation is enforced by Postgres roles, POSIX `0700` directories, DuckDB runtime sandboxing, and SQL statement parsing — never by asking an LLM to behave nicely.
