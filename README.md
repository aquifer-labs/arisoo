<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/arisoo-hero-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="docs/assets/arisoo-hero-light.svg">
  <img alt="Arisoo (아리수): One native Swift 6.4 lakehouse binary for Apple Silicon." src="docs/assets/arisoo-hero-light.svg" width="100%">
</picture>

<p align="center">
  <img alt="Swift 6.4, DuckDB 2.0, DuckLake 1.1, Zero 3rd-Party Deps, macOS 15+, Native MCP, MIT" src="docs/assets/arisoo-badges.svg">
</p>

**One native Swift 6.4 binary for personal and small-team AI-era Data Lakehouses on Apple Silicon.**

Arisoo replaces the heavy stack of **Airflow / Dagster** + **dbt / SQLMesh** + **ad-hoc MCP wrappers** with one low-memory macOS-first engine built directly on **DuckDB 2.0** and **DuckLake 1.1**, with zero third-party SwiftPM dependencies.

---

## Why Arisoo (아리수)?

The name **Arisoo (아리수)** unites four ideas behind the project:

1. **The apple cultivar (fresh data):** *Arisoo* is a modern Korean apple bred by the Rural Development Administration (RDA), prized for **resisting browning after slicing**, a fitting metaphor for a lakehouse whose tables stay crisp and fresh under strict SLAs.
2. **The river (flowing water):** *Arisoo* is also the ancient name of the **Han River** running through Seoul, symbolizing pure, continuous data flow from raw ingestion to executive marts.
3. **Apple Silicon craft:** A quiet nod to the Macintosh ecosystem, engineered with native `Swift 6.4` strict concurrency, `Security.framework` Keychain storage, `launchd` orchestration, and Liquid Glass ergonomics.
4. **Distinct lineage:** Arisoo is completely unrelated to **Arisu** projects (such as `Perlmint/ARISU`).

---

## Architecture

<p align="center">
  <img alt="Arisoo single-binary lakehouse architecture" src="docs/assets/arisoo-architecture.svg" width="100%">
</p>

Every subsystem ships inside one signed binary: zero-copy `~Copyable` DuckDB C API wrappers, multi-tenant DuckLake catalogs (`lake_shared` read-only + isolated `lake_<tenant>` with POSIX `0700` Parquet directories and dedicated Postgres roles), a Liquid Glass Web control plane, a native MCP server, and an interactive Memory & Relationship Graph.

---

## Core Pillars

- **Hydrologic River Graph:** Layered left-to-right asset lineage with smooth Bezier conduits, domain-first scoping (no zoomed-out hairball), live freshness badges, upstream/downstream tracing, and a floating inspector sheet.
- **Unified SQL, Explain & Cost-Flow Workbench:** Multi-tab `ArisooSQL` editor (`Cmd+Enter`, `Cmd+Shift+F`, `Cmd+/`, dynamic schema/column autocomplete) paired with flat hairline `Explain Tree`, cardinality-scaled `Cost Flow` SVG graph, `Format Diff`, and tabular results.
- **AI-Native Progressive MCP:** Low-latency in-process `libduckdb.dylib` (`~2 to 15 ms` warm pool) with token-budgeted TSV/columnar responses, read-only default enforced by `SQLReadOnlyGuard`, and gated `--mode author` writes (`SQLWriteGuard`, tenant-scoped model apply, append-only `mcp-write-audit.jsonl`).
- **Interactive Memory & Relationship Graph:** Searchable, faceted context browser with Markdown reader, inline create/revise/archive/restore, clickable `evidence_ref` links into SQL Explorer, interactive SVG relationship graph, and optional HMAC cookie unlock gate for private collections over non-loopback proxies.
- **Native macOS Superpowers:** Zero-`mmap` iCloud Drive hydration (`SF_DATALESS`), `Security.framework` Keychain integration (zero password argv exposure), `EventKit` calendar ingestion, `PDF` / `HL7 CDA` / `Numbers` extraction, QoS pool isolation, and free-RAM guards.

---

## Arisoo vs. Traditional Stacks

| Dimension | Airflow / Dagster + dbt / SQLMesh + MCP wrappers | Arisoo (아리수) |
| --- | --- | --- |
| **Install & boot** | Docker Compose, Python venvs, JVM/Node workers, YAML/Jinja boilerplate | Single native binary (`brew install aquifer-labs/tap/arisoo && arisoo init`), `<2s` startup |
| **Idle memory** | ~1.5 to 2.5 GiB across scheduler, webserver, workers, and UI containers | ~15 to 30 MiB native Swift process |
| **Models & audits** | Jinja macros, profiles, hundreds of shadow catalog objects | Plain `.sql` files with a 3-line `-- @model(...)` header; zero shadow bloat |
| **MCP latency** | Cold-start subprocesses (~500 to 5,000 ms) | In-process warm DuckDB pool (~2 to 15 ms) |
| **Agent token budget** | Verbose JSON object arrays across 4 to 5 calls | Compact TSV/columnar responses, hard `max_rows` / `max_bytes` ceilings |
| **Multi-tenancy & safety** | Shared superuser credentials or fragile prompt rules | Distinct PG roles, POSIX `0700` dirs, `SQLReadOnlyGuard`, gated `SQLWriteGuard` + audit JSONL |
| **Backup trust** | Dump-only or row-count checks | Pinned-snapshot row-hash rehearsal verifying restored catalog vs. live |

See [docs/POSITIONING.md](docs/POSITIONING.md) for the full design rationale.

---

## Quick Start

```bash
brew install aquifer-labs/tap/arisoo
arisoo init my-lake && cd my-lake
arisoo sql apply
arisoo ui              # http://127.0.0.1:8780
arisoo mcp --stdio     # native Swift MCP server for AI agents
```

---

## CLI Overview

| Command | Purpose |
| --- | --- |
| `arisoo init [dir]` | Scaffold config, sample SQL model, audit, local DuckLake, and MCP snippets |
| `arisoo run <job-id\|--all>` | Run one job or the full dependency DAG immediately |
| `arisoo sql <plan\|apply\|audit\|freshness\|lineage\|query>` | Manage SQL models, seeds, incremental watermarks, and audits |
| `arisoo mcp [--stdio \| --http 127.0.0.1:8781] [--tenant id] [--mode readonly\|author]` | Token-budgeted native Swift MCP server (optional `--allow-shared-write` in author mode) |
| `arisoo ui [--bind 127.0.0.1:8780]` | Embedded Liquid Glass Web UI (Home, Assets, Workbench, Pipelines, Memory, Settings) |
| `arisoo daemon [--config path]` | Combined scheduler + Web UI + optional HTTP MCP under `launchd` |
| `arisoo backup [--verify-hashes] [--dest dir] [--volume-uuid uuid]` | Verified DuckLake backup comparing pinned-snapshot row hashes |
| `arisoo maintenance [--delete-threshold 0.25] [--expire-days 2]` | Apply `[[retention]]`, flush, compact, expire snapshots, and clean orphan Parquet files |
| `arisoo tenant <list\|verify\|init\|bootstrap>` | Verify POSIX `0700` dirs, Postgres roles, tenant schemas, and isolation |
| `arisoo doctor` | Check DuckDB/DuckLake versions, disk headroom, secrets, and freshness |
| `arisoo icloud-sync --from <src> --to <dst>` | Native macOS additive iCloud Drive sync with APFS `SF_DATALESS` hydration |
| `arisoo migrate-sqlmesh --from dir --to dir` | Import SQLMesh models, seeds, incremental tables, and audits |

---

## Native Ingestion, Semantic Layer & Memory

- **OAuth & Calendar connectors:** Register a loopback redirect URI in your Oura app, provide `oura.<tenant>.client_id` and `oura.<tenant>.client_secret` via configured secret providers, run `arisoo oura auth --tenant <tenant>`, and schedule `arisoo:oura_sync`. For calendars, schedule `arisoo:eventkit_sync` with `calendars` (comma-separated IDs) and run once with `request_access = "true"` in the foreground.
- **Document extraction:** `arisoo doc-extract <file> --tenant <tenant> --domain <domain>` ingests PDF, HL7 CDA or employment XML, and ZIP-based Numbers workbooks, storing digests, chunks, and the active evidence head in the tenant catalog. Pass `--id` for stable IDs across renames.
- **Semantic Layer:** Place JSON or JSON-compatible YAML entries under `semantic/` with `id`, `title`, `description`, `tenant`, `domain`, and `classification` (`public`, `internal`, `nda`, or `restricted`). Metrics include `sql_file`, `sql_sha256`, and ordered `parameters`. `arisoo semantic sync-metabase --url <url>` diffs public shared terms against the Metabase glossary.
- **Authorized Evidence Search (RAG):** Optional `[rag]` `projection_path` supports `{tenant}` and `{domain}` placeholders pointing to a DuckDB FTS file (`main.docs_fts_projection`) indexed with Unicode pattern `[^a-zа-яё]+`, no stemming/stopwords, and accent stripping disabled.
- **Memory & Context:** Works against either local `memory.json` or live Qdrant collections configured via `[memory]`, supporting full-text/faceted search, CRUD, link/supersede relations, interactive SVG relationship graphs, and optional `private_collections` + `unlock_secret` protection for non-loopback proxy traffic.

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
