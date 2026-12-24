import Foundation

enum EmbeddedUI {
  static func page(projectName: String) -> String {
    let name = projectName
      .replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
    return template
      .replacingOccurrences(of: "%PROJECT_NAME%", with: name)
      .replacingOccurrences(of: "%STYLES%", with: EmbeddedUIStyles.css)
      .replacingOccurrences(of: "%SCRIPT%", with: EmbeddedUIScript.js)
  }

  private static let template = #"""
    <!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Arisoo · %PROJECT_NAME%</title>
    <style>
    %STYLES%
    </style>
    </head>
    <body>
    <div id="app-shell" class="app-shell">
      <aside class="sidebar" aria-label="Primary navigation">
        <div class="rail-brand">
          <svg class="logo" viewBox="0 0 48 48" role="img" aria-label="Arisoo logo">
            <rect x="2" y="2" width="44" height="44" rx="12" fill="#7c5cff"/>
            <path d="M25.5 11.5c1.8-2.6 4.7-3.6 7-3-.2 2.8-1.9 5.2-4.8 5.6-1 .1-1.9-.1-2.2-.6z" fill="#d9f99d"/>
            <path d="M24 16.5c-2.6-2.1-6.5-1.7-8.7.9-2.8 3.2-2.7 10.6.8 15.8 2.1 3.1 4.2 5.4 6.5 4.8.9-.2 1.9-.2 2.8 0 2.3.6 4.4-1.7 6.5-4.8 3.5-5.2 3.6-12.6.8-15.8-2.2-2.6-6.1-3-8.7-.9z" fill="rgba(255,255,255,0.95)"/>
            <path d="M13 30c4-2.2 7.2 2.2 11 0s7-2.2 11 0" fill="none" stroke="#38bdf8" stroke-width="3" stroke-linecap="round"/>
          </svg>
          <div class="brand-copy">
            <span class="brand-kicker">Arisoo</span>
            <span class="brand-sub">Lakehouse Control</span>
          </div>
        </div>
        <nav role="tablist" aria-label="Dashboard">
          <div class="nav-group-label">Monitor</div>
          <button type="button" role="tab" id="tab-overview" aria-controls="overview" aria-selected="true" title="System health, failure triage, and freshness SLAs"><svg class="nav-ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/></svg>Overview</button>
          <button type="button" role="tab" id="tab-dag" aria-controls="dag" aria-selected="false" tabindex="-1" title="Domain map and focused asset lineage graph"><svg class="nav-ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="5" cy="12" r="2.2"/><circle cx="19" cy="6" r="2.2"/><circle cx="19" cy="18" r="2.2"/><path d="M7.2 11.2L16.8 6.8M7.2 12.8l9.6 4.4"/></svg>DAG</button>
          <button type="button" role="tab" id="tab-jobs" aria-controls="jobs" aria-selected="false" tabindex="-1" title="Pipelines, schedules, Gantt timelines, logs, and XCom"><svg class="nav-ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/></svg>Jobs</button>
          <div class="nav-group-label">Assets</div>
          <button type="button" role="tab" id="tab-models" aria-controls="models" aria-selected="false" tabindex="-1" title="SQL models, data quality audits, and execution plans"><svg class="nav-ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3l8 4.5-8 4.5-8-4.5L12 3z"/><path d="M4 12.5l8 4.5 8-4.5M4 17l8 4.5 8-4.5"/></svg>Models</button>
          <button type="button" role="tab" id="tab-sql" aria-controls="sql" aria-selected="false" tabindex="-1" title="Multi-tab DuckDB and ArisooSQL query workbench"><svg class="nav-ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 7l5 5-5 5M12 17h8"/></svg>SQL Explorer</button>
          <button type="button" role="tab" id="tab-memory" aria-controls="memory" aria-selected="false" tabindex="-1">Memory &amp; Context</button>
          <div class="nav-group-label">Platform</div>
          <button type="button" role="tab" id="tab-tenants" aria-controls="tenants" aria-selected="false" tabindex="-1" title="Isolated tenant catalogs and external storage connectors"><svg class="nav-ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M16 19v-1.5a3.5 3.5 0 00-7 0V19"/><circle cx="12.5" cy="9.5" r="3"/><path d="M5 19v-1a3 3 0 012.2-2.9M19 19v-1a3 3 0 00-2-2.8"/></svg>Tenants</button>
          <button type="button" role="tab" id="tab-operations" aria-controls="operations" aria-selected="false" tabindex="-1" title="Pools, Keychain secrets, variables, XCom browser, and maintenance"><svg class="nav-ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.6 1.6 0 00.3 1.8l.1.1-1.9 1.9-.1-.1a1.6 1.6 0 00-1.8-.3 1.6 1.6 0 00-1 1.5V20h-2.6v-.2a1.6 1.6 0 00-1-1.5 1.6 1.6 0 00-1.8.3l-.1.1-1.9-1.9.1-.1a1.6 1.6 0 00.3-1.8 1.6 1.6 0 00-1.5-1H4v-2.6h.2a1.6 1.6 0 001.5-1 1.6 1.6 0 00-.3-1.8l-.1-.1 1.9-1.9.1.1a1.6 1.6 0 001.8.3 1.6 1.6 0 001-1.5V4h2.6v.2a1.6 1.6 0 001 1.5 1.6 1.6 0 001.8-.3l.1-.1 1.9 1.9-.1.1a1.6 1.6 0 00-.3 1.8 1.6 1.6 0 001.5 1H20v2.6h-.2a1.6 1.6 0 00-1.5 1z"/></svg>Operations</button>
        </nav>
        <div class="rail-footer">
          <button type="button" id="rail-toggle" class="rail-btn" title="Collapse or expand navigation rail (shortcut: [)"><span>Collapse</span><kbd>[</kbd></button>
        </div>
      </aside>

      <div class="workspace">
        <header class="topbar frosted">
          <div class="topbar-left">
            <div id="breadcrumb" class="breadcrumb">Arisoo / Overview</div>
            <h1>%PROJECT_NAME%</h1>
          </div>
          <div class="topbar-right">
            <button type="button" id="cmd-open" class="cmd-trigger" title="Jump to any view, job, model, or table">Quick jump <kbd>Cmd+K</kbd></button>
            <select id="auto-refresh" aria-label="Auto refresh interval" title="Automatically refresh the active view while tab is visible">
              <option value="0">Auto-refresh: Off</option>
              <option value="10">Refresh: 10s</option>
              <option value="30">Refresh: 30s</option>
            </select>
            <span id="health" class="pill" role="status" title="Live daemon health status"><span class="dot"></span>Checking</span>
            <span id="engine-pill" class="pill accent" title="Attached primary lakehouse catalog engine">ducklake</span>
            <span id="tenant-count" class="pill" aria-live="polite" title="Configured tenant scopes">tenants</span>
            <button type="button" id="theme-toggle" class="icon-btn" title="Switch color theme (Auto / Light / Dark)">Auto</button>
          </div>
        </header>

        <main>
          <section id="overview" role="tabpanel" aria-labelledby="tab-overview">
            <div id="health-strip" class="health-strip"></div>
            <div class="section-head">
              <div>
                <h2>Cluster Overview</h2>
                <p class="lead">Recent execution status across scheduled pipelines and SQL model freshness SLAs.</p>
              </div>
              <div class="toolbar">
                <div id="overview-window" class="segmented" role="group" aria-label="Time window" title="Filter summary metrics by lookback window">
                  <button type="button" data-window="1">1h</button>
                  <button type="button" data-window="6">6h</button>
                  <button type="button" data-window="24">24h</button>
                  <button type="button" data-window="all" class="active">All</button>
                </div>
                <button type="button" id="overview-refresh" class="btn sm" title="Reload health, runs, and freshness now">Refresh</button>
              </div>
            </div>
            <div id="kpi-grid" class="kpi-grid"></div>
            <div id="seg-card" class="seg-card surface-card"></div>
            <div id="attention-banner" class="alert-banner" hidden></div>

            <div class="section-head">
              <div>
                <h2>Pipeline Activity Grid</h2>
                <p class="lead">Height scales with run duration. Click any bar to inspect that run and its logs.</p>
              </div>
            </div>
            <div id="activity-grid" class="activity-grid surface-card"></div>

            <div class="bento-2" style="margin-top:1rem;">
              <div>
                <div class="section-head" style="margin-top:0;">
                  <div>
                    <h2>Freshness SLAs</h2>
                    <p class="lead">Stale models sort first for quick remediation.</p>
                  </div>
                  <div class="toolbar">
                    <input type="search" id="freshness-search" placeholder="Filter models...">
                    <button type="button" id="freshness-stale-only" class="btn sm ghost" aria-pressed="false" title="Show only models exceeding max age SLA">Stale only</button>
                  </div>
                </div>
                <div id="freshness" class="cards"></div>
              </div>
              <div>
                <div class="section-head" style="margin-top:0;">
                  <div>
                    <h2>Recent Runs</h2>
                    <p class="lead">Click any row to open the full pipeline detail view.</p>
                  </div>
                  <div id="runs-status-chips" class="toolbar"></div>
                </div>
                <div id="runs"></div>
              </div>
            </div>
          </section>

          <section id="dag" role="tabpanel" aria-labelledby="tab-dag" hidden>
            <div class="section-head" style="margin-top:0;">
              <div>
                <h2>Data Lineage</h2>
                <p class="lead">Starts on a clean Domain Map so links stay readable. Select a domain or model to inspect its exact upstream and downstream flow.</p>
              </div>
              <div class="toolbar">
                <div id="dag-view-mode" class="segmented" role="group" aria-label="Lineage mode">
                  <button type="button" data-mode="domain" class="active" title="High-level architecture view grouped by domain schema">Domain Map</button>
                  <button type="button" data-mode="medallion" title="Left-to-right medallion layers with table stats">Medallion</button>
                  <button type="button" data-mode="focus" title="Show only upstream and downstream neighbors of the selected asset">Focused Asset</button>
                  <button type="button" data-mode="full" title="Render all assets with crossing-reduced layer layout">Full Graph</button>
                </div>
              </div>
            </div>
            <div id="dag-explorer" class="dag-explorer">
              <aside class="dag-tree-pane surface-card">
                <input type="search" id="dag-search" placeholder="Search assets..." style="width:100%;margin-bottom:.5rem;">
                <div id="dag-tree" class="muted">Loading domains...</div>
              </aside>
              <div class="dag-shell surface-card">
                <div class="dag-bar">
                  <div id="dag-focus-mode" class="segmented" role="group" aria-label="Focus direction">
                    <button type="button" data-focus="full" class="active" title="Show both upstream and downstream">Both</button>
                    <button type="button" data-focus="upstream" title="Trace upstream dependencies only">Upstream</button>
                    <button type="button" data-focus="downstream" title="Trace downstream dependents only">Downstream</button>
                    <button type="button" data-focus="neighborhood" title="Show direct 1-hop neighbors only">1-Hop</button>
                  </div>
                  <span style="flex:1"></span>
                  <button type="button" id="dag-zoom-out" class="btn ghost sm" title="Zoom out">-</button>
                  <span id="dag-zoom-pct" class="subtle mono" style="min-width:2.6rem;text-align:center;">100%</span>
                  <button type="button" id="dag-zoom-in" class="btn ghost sm" title="Zoom in">+</button>
                  <button type="button" id="dag-zoom-reset" class="btn sm" title="Fit the graph to the viewport">Fit</button>
                </div>
                <div id="dag-viewport" class="dag-viewport">
                  <div id="lineage"></div>
                </div>
              </div>
              <aside id="dag-inspector" class="inspector surface-card" hidden></aside>
            </div>
            <p id="node-detail" class="lead" aria-live="polite" style="margin-top:.55rem;"></p>
          </section>

          <section id="jobs" role="tabpanel" aria-labelledby="tab-jobs" hidden>
            <div id="jobs-list-view">
              <div class="section-head" style="margin-top:0;">
                <div>
                  <h2>Pipelines &amp; Schedules</h2>
                  <p class="lead">Select a job to inspect its Run Grid, Task Graph, Gantt timeline, Logs, XCom values, and Swift code.</p>
                </div>
                <div class="toolbar">
                  <div id="job-status-pills" class="segmented" role="group" aria-label="Job state filter">
                    <button type="button" data-status="all" class="active">All</button>
                    <button type="button" data-status="active">Active</button>
                    <button type="button" data-status="paused">Paused</button>
                    <button type="button" data-status="failed">Failed</button>
                    <button type="button" data-status="running">Running</button>
                  </div>
                  <select id="job-pool-filter" aria-label="Pool filter" title="Filter by execution worker pool">
                    <option value="">All pools</option>
                    <option value="fast">fast</option>
                    <option value="io">io</option>
                    <option value="heavy">heavy</option>
                    <option value="backup">backup</option>
                  </select>
                  <input type="search" id="job-search" placeholder="Search jobs...">
                  <div id="job-density" class="segmented" role="group" aria-label="View density">
                    <button type="button" data-density="table" class="active">Table</button>
                    <button type="button" data-density="card">Cards</button>
                  </div>
                  <button type="button" id="jobs-run-all" class="btn primary sm" title="Trigger every enabled job respecting dependencies">Run All</button>
                </div>
              </div>
              <div id="job-ns-chips" class="chip-list" style="margin-bottom:.65rem;"></div>
              <div id="job-list"></div>
            </div>
            <div id="jobs-detail-view" hidden></div>
          </section>

          <section id="models" role="tabpanel" aria-labelledby="tab-models" hidden>
            <div class="section-head" style="margin-top:0;">
              <div>
                <h2>SQL Models &amp; Audits</h2>
                <p class="lead">DuckDB and ArisooSQL transformation assets materialized in the external lakehouse catalog.</p>
              </div>
              <div class="toolbar">
                <div id="model-subtabs" class="subtabs">
                  <button type="button" data-subtab="models" class="active">Models</button>
                  <button type="button" data-subtab="catalog">Catalog</button>
                  <button type="button" data-subtab="audits">Audits</button>
                  <button type="button" data-subtab="plan">Plan</button>
                </div>
                <button type="button" id="models-plan" class="btn sm" title="Preview pending model DDL changes without executing">Plan All</button>
                <button type="button" id="models-audit" class="btn sm" title="Execute all SQL data-quality audit queries">Run Audits</button>
                <button type="button" id="models-apply" class="btn primary sm" title="Materialize all SQL models in dependency order">Apply All</button>
                <button type="button" id="models-propose" class="btn ghost sm" title="Dry-run a new SQL model and inspect its preview plan">+ Propose</button>
              </div>
            </div>
            <div class="toolbar" style="margin-bottom:.65rem;">
              <input type="search" id="model-search" placeholder="Filter models...">
              <select id="model-schema-filter" aria-label="Schema filter"><option value="">All schemas</option></select>
              <select id="model-fresh-filter" aria-label="Freshness filter">
                <option value="">All freshness</option>
                <option value="fresh">Fresh</option>
                <option value="stale">Stale</option>
              </select>
              <div id="model-kind-pills" class="toolbar">
                <button type="button" data-kind="" class="chip active">All</button>
                <button type="button" data-kind="view" class="chip">view</button>
                <button type="button" data-kind="table" class="chip">table</button>
                <button type="button" data-kind="incremental" class="chip">incremental</button>
                <button type="button" data-kind="seed" class="chip">seed</button>
              </div>
            </div>
            <div id="models-output" style="margin-bottom:.7rem;"></div>
            <div id="model-list"></div>
          </section>

          <section id="sql" role="tabpanel" aria-labelledby="tab-sql" hidden>
            <div class="sql-layout">
              <aside class="catalog-pane surface-card">
                <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:.45rem;">
                  <h3 style="margin:0;">Catalog</h3>
                  <button type="button" id="catalog-refresh" class="btn ghost sm" title="Reload table and column metadata">Reload</button>
                </div>
                <input type="search" id="catalog-search" placeholder="Filter tables..." style="width:100%;margin-bottom:.5rem;">
                <div id="catalog-tree" class="muted" style="font-size:.75rem;">Loading catalog...</div>
              </aside>
              <div class="sql-main">
                <form id="query-form" class="editor-card surface-card">
                  <div id="sql-tabs" class="sql-tabs"></div>
                  <div style="display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:.4rem;margin-bottom:.45rem;">
                    <label for="query" style="font-weight:660;font-size:.82rem;">Read-only ArisooSQL Editor</label>
                    <div class="toolbar" id="sql-presets"></div>
                  </div>
                  <textarea id="query" rows="7" spellcheck="false" required placeholder="SELECT * FROM ... or ArisooSQL: $a = SELECT 1 AS x, 2 AS y; SELECT * WITHOUT (y) FROM $a;"></textarea>
                  <div id="sql-completions" class="toolbar" aria-label="SQL suggestions" hidden></div>
                  <div class="toolbar" style="margin-top:.5rem;">
                    <button type="submit" class="btn primary" title="Execute read-only SQL query (Cmd+Enter)">Run Query</button>
                    <button type="button" id="sql-compile" class="btn sm" title="Show the compiled DuckDB SQL without running it">Compile Preview</button>
                    <button type="button" id="sql-explain" class="btn ghost sm" title="Inspect structured physical execution plan">Explain</button>
                    <button type="button" id="sql-analyze" class="btn ghost sm" title="Run query with operator timings and row counts">Analyze</button>
                    <select id="sql-limit" aria-label="Row limit" title="Maximum rows returned">
                      <option value="50">50 rows</option>
                      <option value="100" selected>100 rows</option>
                      <option value="500">500 rows</option>
                    </select>
                    <input type="search" id="sql-result-filter" placeholder="Filter rows..." hidden>
                    <button type="button" id="sql-copy-tsv" class="btn ghost sm" hidden>Copy TSV</button>
                    <button type="button" id="sql-download-csv" class="btn ghost sm" hidden>CSV</button>
                    <output id="query-status" class="muted" aria-live="polite" style="font-size:.76rem;"></output>
                  </div>
                  <div id="compiled-preview" hidden style="margin-top:.55rem;">
                    <div class="subtle" style="font-size:.7rem;font-weight:650;">Compiled DuckDB SQL</div>
                    <div id="compiled-sql" class="code"></div>
                  </div>
                </form>
                <div id="query-result"></div>
                <div id="sql-history" class="surface-card card" hidden>
                  <h3>Recent Queries</h3>
                  <div id="sql-history-list" class="chip-list"></div>
                </div>
              </div>
            </div>
          </section>

          <section id="tenants" role="tabpanel" aria-labelledby="tab-tenants" hidden>
            <div class="section-head" style="margin-top:0;">
              <div>
                <h2>Tenant Isolation</h2>
                <p class="lead">Shared read-only lake paired with isolated per-tenant catalogs and directory permissions.</p>
              </div>
            </div>
            <div id="tenant-list" class="cards"></div>
            <div class="section-head">
              <div>
                <h2>External Storage &amp; Federation</h2>
                <p class="lead">DuckLake and Iceberg remain external catalogs attached through DuckDB extensions.</p>
              </div>
            </div>
            <div id="source-list" class="cards"></div>
          </section>

          <section id="operations" role="tabpanel" aria-labelledby="tab-operations" hidden>
            <div class="section-head" style="margin-top:0;">
              <div>
                <h2>Operations &amp; Admin</h2>
                <p class="lead">Manage worker pools, macOS Keychain secrets, runtime variables, XCom payloads, and catalog maintenance.</p>
              </div>
              <div id="ops-subtabs" class="subtabs">
                <button type="button" data-subtab="cluster" class="active" title="Daemon health, pool limits, and runtimes">Cluster &amp; Pools</button>
                <button type="button" data-subtab="secrets" title="Manage encrypted credentials in macOS Keychain (names only)">Secrets (Keychain)</button>
                <button type="button" data-subtab="variables" title="Non-secret configuration variables stored in SQLite">Variables</button>
                <button type="button" data-subtab="xcom" title="Cross-task payloads exchanged between DAG tasks">XCom Browser</button>
                <button type="button" data-subtab="storage" title="DuckLake compaction, PostgreSQL vacuum, and Swift code examples">Storage &amp; Code</button>
              </div>
            </div>
            <div id="ops-pane-cluster">
              <div class="toolbar" style="margin-bottom:.7rem;">
                <button type="button" id="ops-refresh" class="btn sm">Refresh</button>
              </div>
              <div id="ops-system" class="kpi-grid"></div>
              <div class="section-head"><h2>Worker Pool Capacity</h2></div>
              <div id="ops-pools" class="cards"></div>
              <div class="section-head"><h2>Deployment Runtimes</h2></div>
              <div id="ops-runtimes" class="cards"></div>
            </div>
            <div id="ops-pane-secrets" hidden>
              <div class="toolbar" style="margin-bottom:.7rem;justify-content:space-between;">
                <p class="lead" style="margin:0;">Values are stored base64-encoded in macOS Keychain over stdin and are never returned to the browser.</p>
                <button type="button" id="secret-add-btn" class="btn primary sm">+ Add / Rotate Secret</button>
              </div>
              <div id="secrets-list"></div>
            </div>
            <div id="ops-pane-variables" hidden>
              <div class="toolbar" style="margin-bottom:.7rem;justify-content:space-between;">
                <p class="lead" style="margin:0;">Non-secret key/value settings accessible to jobs and DAGs.</p>
                <button type="button" id="var-add-btn" class="btn primary sm">+ Add Variable</button>
              </div>
              <div id="variables-list"></div>
            </div>
            <div id="ops-pane-xcom" hidden>
              <div class="toolbar" style="margin-bottom:.7rem;justify-content:space-between;">
                <input type="search" id="xcom-filter" placeholder="Filter by DAG or key...">
                <button type="button" id="xcom-add-btn" class="btn primary sm">+ Push XCom</button>
              </div>
              <div id="xcom-list"></div>
            </div>
            <div id="ops-pane-storage" hidden>
              <div class="surface-card card" style="margin-bottom:.85rem;">
                <h3>DuckLake &amp; Catalog Maintenance</h3>
                <p class="lead" style="margin-bottom:.65rem;">Flush inlined rows, compact small Parquet files, expire snapshots, or vacuum PostgreSQL catalog metadata.</p>
                <div class="toolbar">
                  <label class="field" style="flex-direction:row;align-items:center;gap:.35rem;">Delete ratio <input type="number" id="ops-del-thresh" value="0.25" step="0.05" min="0" max="1" style="width:4.6rem;"></label>
                  <label class="field" style="flex-direction:row;align-items:center;gap:.35rem;">Expire days <input type="number" id="ops-expire-days" value="2" min="0" max="365" style="width:4.2rem;"></label>
                  <button type="button" id="ops-maintenance" class="btn sm">Run Maintenance</button>
                  <button type="button" id="ops-vacuum" class="btn primary sm">Catalog Vacuum</button>
                </div>
                <div id="ops-status" style="margin-top:.6rem;"></div>
              </div>
              <div class="section-head">
                <h2>Native Swift 6.4 Authoring Snippets</h2>
                <div id="ops-snippet-tabs" class="subtabs"></div>
              </div>
              <div id="ops-snippets"></div>
            </div>
          </section>
          <section id="memory" role="tabpanel" aria-labelledby="tab-memory" hidden>
            <div class="section-head"><h2>Memory &amp; Context</h2></div>
            <div class="sql-layout">
              <aside class="surface-card card" id="memory-namespaces" aria-label="Namespaces"></aside>
              <div>
                <div class="toolbar">
                  <input id="memory-query" type="search" aria-label="Search memory" placeholder="Search memory">
                  <select id="memory-filter" aria-label="Memory status">
                    <option value="active">Active</option>
                    <option value="archived">Archived</option>
                  </select>
                </div>
                <div id="memory-results" aria-live="polite"></div>
              </div>
            </div>
          </section>
        </main>
      </div>
    </div>

    <div id="cmd-backdrop" class="cmd-backdrop" hidden>
      <div id="cmd-palette" role="dialog" aria-modal="true" aria-label="Command palette">
        <div class="cmd-input-wrap">
          <input type="text" id="cmd-input" placeholder="Search views, jobs, models, catalog tables, or actions..." autocomplete="off">
          <kbd>ESC</kbd>
        </div>
        <div id="cmd-results"></div>
      </div>
    </div>

    <div id="drawer-backdrop" class="drawer-backdrop" hidden>
      <div class="drawer" role="dialog" aria-modal="true" aria-labelledby="drawer-title">
        <div class="drawer-head">
          <h2 id="drawer-title">Details</h2>
          <button type="button" id="drawer-close" class="btn ghost sm">Close</button>
        </div>
        <div id="drawer-body"></div>
      </div>
    </div>
    <div id="toast" class="toast" hidden role="status"></div>

    <script>
    %SCRIPT%
    </script>
    </body>
    </html>
    """#
}
