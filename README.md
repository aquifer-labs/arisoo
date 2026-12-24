# Arisoo (아리수)

**A single native Swift 6.4 binary for personal & small-team AI-era Data Lakehouses on Apple Silicon.**

Arisoo replaces the heavyweight stack of **Airflow / Dagster** + **dbt / SQLMesh** + **ad-hoc MCP wrappers** with one fast, low-memory macOS-first engine built directly on **DuckDB 2.0** and **DuckLake 1.1**.

The name comes from **Arisoo (아리수)** — the modern Korean apple cultivar bred by the Rural Development Administration (RDA), famous for resisting browning on the slice (fresh data), and the ancient name of the Han River in Seoul (clean flowing water). Arisoo is unrelated to **Arisu** (such as `Perlmint/ARISU`).

## Quick Start

```bash
brew install aquifer-labs/tap/arisoo
arisoo init my-lake && cd my-lake
arisoo sql apply
arisoo ui              # http://127.0.0.1:8780
arisoo mcp --stdio     # native Swift MCP server for AI agents
```

## CLI Overview

| Command | Purpose |
| --- | --- |
| `arisoo init [dir]` | Scaffold config, sample SQL model, audit, local DuckLake, and MCP snippets |
| `arisoo run <job-id\|--all>` | Run one job or the full dependency DAG immediately |
| `arisoo sql <plan\|apply\|audit\|freshness\|lineage\|query>` | Manage SQL models, seeds, incremental watermarks, and audits |
| `arisoo mcp [--stdio \| --http 127.0.0.1:8781] [--tenant id] [--mode readonly\|author]` | Fast, token-budgeted native Swift MCP server |
| `arisoo ui [--bind 127.0.0.1:8780]` | Embedded local Web UI (DAG, runs, freshness SLAs, SQL explorer) |
| `arisoo daemon [--config path]` | Combined scheduler + Web UI + optional HTTP MCP under `launchd` |
| `arisoo backup [--verify-hashes] [--dest dir]` | Verified DuckLake backup comparing pinned-snapshot row hashes |
| `arisoo maintenance [--delete-threshold 0.25] [--expire-days 2]` | Apply `[[retention]]`, flush, compact, merge, expire snapshots, and clean orphan Parquet files |
| `arisoo tenant <list\|verify\|init\|bootstrap>` | Verify POSIX `0700` dirs, Postgres roles, tenant schemas, and isolation |
| `arisoo doctor` | Check DuckDB/DuckLake versions, disk headroom, secrets, and freshness |
| `arisoo icloud-sync --from <src> --to <dst>` | Native macOS additive iCloud Drive sync with APFS `SF_DATALESS` hydration & zero-`mmap` I/O |
| `arisoo migrate-sqlmesh --from dir --to dir` | Import SQLMesh models, seeds, incremental tables, and audits |

## Native ingestion and semantic tools

- Register the loopback redirect URI in the Oura application and supply
  `oura.<tenant>.client_id` and `oura.<tenant>.client_secret` through the configured
  secret providers. Run `arisoo oura auth --tenant <tenant>`, then schedule a Swift
  job with command `arisoo:oura_sync` and that tenant. The OAuth grant itself lives
  in Keychain. An indeterminate refresh requires authorizing again.
- `arisoo doc-extract <file> --tenant <tenant> --domain <domain>` accepts PDF,
  HL7 CDA or employment-event XML, and ZIP-based Numbers workbooks with modern
  scalar cells. It stores a digest, extracted chunks, and the current evidence
  head in the tenant catalog. Pass `--id` to keep a stable document ID across renames.
- Swift jobs `arisoo:host_metrics` and `arisoo:eventkit_sync` collect host counters
  and calendar events. Calendar imports require a tenant and a comma-separated
  `calendars` parameter containing calendar IDs the process can read. Run the
  job with `request_access = "true"` in the foreground to request Calendar access.
- Add semantic entries under `semantic/` as JSON or JSON-compatible YAML. Each
  entry has `id`, `title`, `description`, `tenant`, `domain`, and `classification`
  (`public`, `internal`, `nda`, or `restricted`). Metric entries also specify a relative
  `sql_file`, its `sql_sha256`, and ordered `parameters` for positional SQL
  bindings. `arisoo semantic sync-metabase --url <url>` reads the instance
  glossary and reports the diff for public shared terms.
- Evidence search uses the current authorized head. An optional `[rag]`
  `projection_path` may use `{tenant}` and `{domain}` to select a DuckDB file
  for one scope, with a `main.docs_fts_projection` table containing `id`, `tenant`, `domain`, `document_id`, `digest`, `ordinal`,
  and `text`. Build the DuckDB FTS index with a Unicode RU/EN ignore pattern
  `[^a-zа-яё]+`, no stemming or stopwords, and accent stripping disabled.
- The local Web control plane reads Memory & Context from `memory.json` in
  the configured state directory. Entries contain UUIDs for `id` and `revision`,
  `namespace` (for example `work/example/project`), `title`, `content`, `archived`,
  and an optional `evidence_ref` of the form `doc:<document-id>`.
- `arisoo backup` marks a snapshot complete after restoring its catalog and
  verifying row hashes, the destination volume, and the additive file copy.
  Set `--volume-uuid` to pin the destination by UUID.

## Highlights in `v0.3.2`

- **Native macOS `arisoo icloud-sync`** — Detects evicted APFS `SF_DATALESS` placeholders, hydrates via `startDownloadingUbiquitousItem`, and copies additively with 64 KB POSIX `read`/`write` + `fsync` + atomic `rename` (zero `mmap`).
- **Multi-tenant blueprints (`scope: "tenant"`)** — Write domain models once (`domain: "health"`, `"media"`, etc.), enable per-tenant `domains = [...]`, and let tenant-specific models override blueprints cleanly.
- **Per-tenant shared-schema ACLs (`shared_allowed_schemas`)** — Restrict tenant MCP SQL & catalog discovery strictly to permitted shared schemas (e.g. `["fin", "ref", "dim"]`) while blocking other users' private schemas.

## Highlights in `v0.3.1`

- **Declarative retention (`[[retention]]`)** — Rolling `keep_days` pruning executed safely inside `arisoo:maintenance` before compaction.
- **Config-driven freshness (`[[freshness]]`)** — Zero hardcoded tables; populates `ops.data_freshness`, `/api/freshness`, MCP `arisoo_freshness`, and Lineage badges.
- **6-dimension DQ audits** — Optional `dimension` (`completeness`, `uniqueness`, `validity`, `accuracy`, `consistency`, `timeliness`) and `severity` (`error` | `warn`, where `warn` reports findings without blocking builds) on `@audit`.
- **Visual Explain, Data Catalog & Medallion Lineage** — `POST /api/sql/explain` (`EXPLAIN [ANALYZE] (FORMAT JSON)`), DuckLake file/row/partition telemetry in `/api/catalog`, and Medallion DAG view.

## Architecture & Positioning

- [docs/POSITIONING.md](docs/POSITIONING.md) — Why Arisoo outperforms dbt, SQLMesh, Airflow, and Dagster for AI-agent personal lakehouses.
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — Module layout, DuckDB C API zero-copy engine, multi-tenancy, polyglot workers, and MCP security model.
- [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) — Native bare-metal macOS (`launchd`), Apple `container`, and Docker / OrbStack deployment guide.

## Build From Source (macOS 15+, Swift 6.4, DuckDB)

```bash
export ARISOO_DUCKDB_PREFIX=/opt/homebrew/opt/duckdb
swift build --scratch-path /path/to/external-build-cache
swift test  --scratch-path /path/to/external-build-cache
```

## License

MIT — see [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
