<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/arisoo-hero-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/arisoo-hero-light.svg">
    <img alt="Arisoo (아리수) v0.5.1 — native Swift 6.4 lakehouse engine for Apple Silicon" src="docs/assets/arisoo-hero-light.svg" width="100%">
  </picture>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/arisoo-badges-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/arisoo-badges.svg">
    <img alt="v0.5.1, Swift 6.4, DuckDB 2.0, DuckLake 1.1, Zero 3rd-Party Deps, macOS 15+, MCP, MIT" src="docs/assets/arisoo-badges.svg">
  </picture>
</p>

**One native Swift 6.4 binary for personal and small-team lakehouses on Apple Silicon.**

Arisoo replaces the multi-container stack of **Airflow / Dagster** + **dbt / SQLMesh** + **ad-hoc MCP wrappers** with one low-memory macOS-first engine built directly on **DuckDB 2.0** and **DuckLake 1.1**, with zero third-party SwiftPM dependencies.

---

## Why Arisoo (아리수)?

- **The river (flowing water):** *Arisoo* is the ancient name of the **Han River** running through Seoul, reflecting continuous, unpolluted flow from raw ingestion to analytical marts.
- **Mineral clarity:** Our visual identity draws from Korean mineral pigments—porcelain, royal cobalt, obsidian, and a restrained crimson focal point—mirroring a quiet, high-signal control plane with zero visual noise.
- **Apple Silicon craft:** Engineered in native `Swift 6.4` strict concurrency with `Security.framework` Keychain storage, `launchd` orchestration, and an adaptive Liquid Glass PWA.
- **Distinct lineage:** Arisoo is unrelated to *Arisu* projects (such as `Perlmint/ARISU`).

Standalone marks and lockups live at [`docs/assets/arisoo-icon.png`](docs/assets/arisoo-icon.png), [`docs/assets/arisoo-logo.svg`](docs/assets/arisoo-logo.svg), [`docs/assets/arisoo-lockup-light.svg`](docs/assets/arisoo-lockup-light.svg), and [`docs/assets/arisoo-lockup-dark.svg`](docs/assets/arisoo-lockup-dark.svg).

---

## Architecture

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/arisoo-architecture-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/arisoo-architecture.svg">
    <img alt="Arisoo v0.5.1 single-binary lakehouse architecture" src="docs/assets/arisoo-architecture.svg" width="100%">
  </picture>
</p>

Every subsystem ships inside one signed binary: zero-copy `~Copyable` DuckDB C API wrappers, multi-tenant DuckLake catalogs (`lake_shared` read-only + isolated `lake_<tenant>` with POSIX `0700` Parquet directories and dedicated Postgres roles), an adaptive Liquid Glass PWA, an interactive Memory Observatory, and a unified RBAC MCP server.

---

## What's New in v0.5.1

- **Official Plugin System & Full-Bleed OpenBot Workspace**: Declarative plugin registry (`GET /api/plugins`, `POST /api/plugins/pin`) backed by SQLite variables, pinned plugin icons on the left navigation rail (`OpenBot` pinned by default, `Graphify` pinnable), `Cmd+K` plugin shortcuts, and a 3-pane OpenBot workspace (Instances, Routines/Agents/Overview, readable prompt reader with copy action).
- **UI & Click Fixes**: Fixed `← Back to All` / `Reset` click capture in the graph canvas, scoped Needs Attention flex layout so actions never overflow cards, wrapped memory toolbar tabs and sidebar filter pills cleanly, and replaced overlapping graph footer anchors with a non-overlapping flex footer.
- **Performance**: Parallelized Qdrant telemetry fan-out with 15s TTL caching, added indexed `work-items` Qdrant pre-filtering + 15s TTL caching, parallelized frontend `memory/graph` fetch with client-side facets cache, debounced SSE soft refreshes, and capped graph canvas `dpr` at `2.0`.

## What's New in v0.5.0

- **Observatory v2 (`ARI-05..11`):** Added the `telemetry_v2` reader (`MemoryTelemetry`) and Observatory v2 views in the Web UI for inspecting scoped memory tiers, facets, and telemetry.
- **Read-Only Qdrant Boundary:** Enforced a fail-closed read-only Qdrant boundary and fixed relation-direction handling across memory graph queries and views.
- **Private Session Unlock & Persistent Allowlist:** Added persistent unlock/secrets CLI flows and fail-closed private-session gating with persistent allowlist protection for sensitive collections and endpoints.
- **Read-Only Work-Item Explorer (`TASK-04..06`):** Added `WorkItemStore` and the read-only Web UI Work-Item Explorer for browsing project work items, timelines, and dependency DAGs.
- **Headgate Spillway Semantic Tokens (`BRAND-03`):** Mirrored the Aquifer Labs Headgate Spillway semantic color tokens and verified T4 contrast into the Observatory UI.

### Previous Highlights (`v0.4.4` & `v0.4.3`)

- **`v0.4.4`:** Crisp screen-pixel Canvas2D Knowledge & Memory Graph (`Type | Community | Insights`), 3-pane Obsidian-compatible LLM Wiki vault (`WikiVault`) with lint diagnostics and `[[wikilinks]]`, Apache Ossie `0.3.0.dev0` & governed ingest with `.author`/`.admin` RBAC ceilings, read-only-by-default `ArisooConnectors` (`OpenBotConnector`), Arisoo (`아리수`) v3 Han River S-estuary brand identity, and hardened fail-closed security.
- **`v0.4.3`:** Statement-at-cursor SQL Workbench, full-page Pipeline Detail & live searchable logs, unified `[mcp.profiles.<name>]` RBAC, and the multi-harness `plugin/` bundle.

---

## Arisoo vs. Traditional Stacks

| Dimension | Airflow / Dagster + dbt / SQLMesh + MCP wrappers | Arisoo (아리수) |
| --- | --- | --- |
| **Install & boot** | Docker Compose, Python venvs, JVM/Node workers, YAML/Jinja boilerplate | Single native binary (`brew install aquifer-labs/tap/arisoo && arisoo init`), `<2s` startup |
| **Idle memory** | ~1.5 to 2.5 GiB across scheduler, webserver, workers, and UI containers | ~15 to 30 MiB native Swift process |
| **Models & audits** | Jinja macros, profiles, hundreds of shadow catalog objects | Plain `.sql` files with a 3-line `-- @model(...)` header; zero shadow bloat |
| **MCP latency** | Cold-start subprocesses (~500 to 5,000 ms) | In-process warm DuckDB pool (~2 to 15 ms) |
| **Agent token budget** | Verbose JSON object arrays across 4 to 5 calls | Compact TSV/columnar responses, hard `max_rows` / `max_bytes` ceilings |
| **Multi-tenancy & safety** | Shared superuser credentials or fragile prompt rules | Distinct PG roles, POSIX `0700` dirs, `SQLScopeGuard`, `SQLReadOnlyGuard` / `SQLWriteGuard` + audit JSONL |
| **Backup trust** | Dump-only or row-count checks | Pinned-snapshot row-hash rehearsal verifying restored catalog vs. live |

See [docs/POSITIONING.md](docs/POSITIONING.md) for the full design rationale.

---

## Quick Start

```bash
brew install aquifer-labs/tap/arisoo
arisoo init my-lake && cd my-lake
arisoo sql apply
arisoo ui                             # http://127.0.0.1:8780
arisoo mcp --stdio --profile readonly # unified RBAC MCP server for AI agents
```

---

## CLI Overview

| Command | Purpose |
| --- | --- |
| `arisoo init [dir]` | Scaffold config, sample SQL model, audit, local DuckLake, and MCP snippets |
| `arisoo run <job-id\|--all>` | Run one job or the full dependency DAG immediately |
| `arisoo sql <plan\|apply\|audit\|freshness\|lineage\|query>` | Manage SQL models, seeds, incremental watermarks, and audits |
| `arisoo mcp [--stdio \| --http 127.0.0.1:8781] [--profile name]` | Token-budgeted native Swift MCP server with `[mcp.profiles.<name>]` RBAC |
| `arisoo plugin <install\|status\|uninstall>` | Manage the unified plugin across `agy`, `claude`, `codex`, `pi`, and `openbot` |
| `arisoo wiki <rebuild\|lint\|search\|read>` | Compile, lint, search, and read the Obsidian-compatible local LLM Wiki vault |
| `arisoo connectors <list\|agents\|routines>` | Inspect read-only-by-default external agent connectors (e.g. `openbot`) |
| `arisoo ui [--bind 127.0.0.1:8780]` | Adaptive Liquid Glass PWA (Home, Assets, Workbench, Pipelines, Memory & Wiki, Settings) |
| `arisoo daemon [--config path]` | Combined scheduler + Web UI + optional HTTP MCP under `launchd` |
| `arisoo backup [--verify-hashes] [--dest dir] [--volume-uuid uuid]` | Verified DuckLake backup comparing pinned-snapshot row hashes |
| `arisoo maintenance [--delete-threshold 0.25] [--expire-days 2]` | Apply `[[retention]]`, flush, compact, expire snapshots, and clean orphan Parquet files |
| `arisoo tenant <list\|verify\|init\|bootstrap>` | Verify POSIX `0700` dirs, Postgres roles, tenant schemas, and isolation |
| `arisoo doctor` | Check DuckDB/DuckLake versions, disk headroom, secrets, and freshness |
| `arisoo icloud-sync --from <src> --to <dst>` | Native macOS additive iCloud Drive sync with APFS `SF_DATALESS` hydration |
| `arisoo migrate-sqlmesh --from dir --to dir` | Import SQLMesh models, seeds, incremental tables, and audits |

---

## Native Ingestion, Semantic Layer & Memory

- **OAuth & Calendar collectors:** Register a loopback redirect URI in your Oura app, provide `oura.<tenant>.client_id` and `oura.<tenant>.client_secret` via configured secret providers, run `arisoo oura auth --tenant <tenant>`, and schedule `arisoo:oura_sync`. For calendars, schedule `arisoo:eventkit_sync` with `calendars` (comma-separated IDs) and run once with `request_access = "true"` in the foreground.
- **Document extraction:** `arisoo doc-extract <file> --tenant <tenant> --domain <domain>` ingests PDF, HL7 CDA or employment XML, and ZIP-based Numbers workbooks, storing digests, chunks, and the active evidence head in the tenant catalog. Pass `--id` for stable IDs across renames.
- **Semantic Layer:** Place JSON or JSON-compatible YAML entries under `semantic/` with `id`, `title`, `description`, `tenant`, `domain`, and `classification` (`public`, `internal`, `nda`, or `restricted`). Metrics include `sql_file`, `sql_sha256`, and ordered `parameters`. `arisoo semantic sync-metabase --url <url>` diffs public shared terms against the Metabase glossary.
- **Authorized Evidence Search (RAG):** Optional `[rag]` `projection_path` supports `{tenant}` and `{domain}` placeholders pointing to a DuckDB FTS file (`main.docs_fts_projection`) indexed with Unicode pattern `[^a-zа-яё]+`, no stemming/stopwords, and accent stripping disabled.
- **Memory & Context:** Connects to either local `memory.json` or live Qdrant collections configured via `[memory]`, powering the Canvas2D force graph, real-time SSE updates, facet telemetry, link/supersede relations, and optional `private_collections` + `unlock_secret` HMAC protection for non-loopback proxy traffic.

---

## Documentation

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): Module layout, DuckDB C API zero-copy engine, multi-tenancy, polyglot workers, and security model.
- [docs/POSITIONING.md](docs/POSITIONING.md): Detailed comparison against dbt, SQLMesh, Airflow, and Dagster.
- [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md): Native macOS (`launchd`), Apple `container`, and Docker / OrbStack deployment guide.
- [docs/SWIFT_DATA_ECOSYSTEM.md](docs/SWIFT_DATA_ECOSYSTEM.md): Swift 6.4 data ecosystem design notes.

## Build From Source (macOS 15+, Swift 6.4, DuckDB)

```bash
export ARISOO_DUCKDB_PREFIX=/opt/homebrew/opt/duckdb
swift build --scratch-path /path/to/external-build-cache
swift test  --scratch-path /path/to/external-build-cache
```

## License

MIT. See [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
