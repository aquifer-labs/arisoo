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
            <defs>
              <linearGradient id="logoGlass" x1="0" y1="0" x2="1" y2="1">
                <stop offset="0%" stop-color="#c4b5fd"/>
                <stop offset="50%" stop-color="#7c5cff"/>
                <stop offset="100%" stop-color="#38bdf8"/>
              </linearGradient>
              <linearGradient id="logoRiver" x1="0" y1="0" x2="1" y2="0">
                <stop offset="0%" stop-color="#e0f2fe"/>
                <stop offset="50%" stop-color="#ffffff"/>
                <stop offset="100%" stop-color="#bae6fd"/>
              </linearGradient>
            </defs>
            <rect x="2" y="2" width="44" height="44" rx="13" fill="url(#logoGlass)"/>
            <rect x="3" y="3" width="42" height="20" rx="12" fill="rgba(255,255,255,0.22)"/>
            <path d="M25.5 11.5c1.8-2.6 4.7-3.6 7-3-.2 2.8-1.9 5.2-4.8 5.6-1 .1-1.9-.1-2.2-.6z" fill="#d9f99d"/>
            <path d="M24 16.5c-2.6-2.1-6.5-1.7-8.7.9-2.8 3.2-2.7 10.6.8 15.8 2.1 3.1 4.2 5.4 6.5 4.8.9-.2 1.9-.2 2.8 0 2.3.6 4.4-1.7 6.5-4.8 3.5-5.2 3.6-12.6.8-15.8-2.2-2.6-6.1-3-8.7-.9z" fill="rgba(255,255,255,0.92)"/>
            <path d="M12.5 29.5c4.2-2.6 7.5 2.4 11.5 0s7.3-2.6 11.5 0" fill="none" stroke="url(#logoRiver)" stroke-width="3.2" stroke-linecap="round"/>
            <path d="M14.5 34.2c3.5-1.8 6.4 1.8 9.5 0s6.1-1.8 9.5 0" fill="none" stroke="#38bdf8" stroke-width="2" stroke-linecap="round" opacity="0.9"/>
          </svg>
          <div class="brand-copy">
            <span class="brand-kicker">Arisoo · 아리수</span>
            <span class="brand-sub">Control Plane</span>
          </div>
        </div>
        <nav role="tablist" aria-label="Dashboard">
          <div class="nav-group-label">Monitor</div>
          <button type="button" role="tab" id="tab-overview" aria-controls="overview" aria-selected="true"><svg class="nav-ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/></svg>Overview</button>
          <button type="button" role="tab" id="tab-dag" aria-controls="dag" aria-selected="false" tabindex="-1"><svg class="nav-ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="5" cy="12" r="2.2"/><circle cx="19" cy="6" r="2.2"/><circle cx="19" cy="18" r="2.2"/><path d="M7.2 11.2L16.8 6.8M7.2 12.8l9.6 4.4"/></svg>DAG</button>
          <button type="button" role="tab" id="tab-jobs" aria-controls="jobs" aria-selected="false" tabindex="-1"><svg class="nav-ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/></svg>Jobs</button>
          <div class="nav-group-label">Assets</div>
          <button type="button" role="tab" id="tab-models" aria-controls="models" aria-selected="false" tabindex="-1"><svg class="nav-ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3l8 4.5-8 4.5-8-4.5L12 3z"/><path d="M4 12.5l8 4.5 8-4.5M4 17l8 4.5 8-4.5"/></svg>Models</button>
          <button type="button" role="tab" id="tab-sql" aria-controls="sql" aria-selected="false" tabindex="-1"><svg class="nav-ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 7l5 5-5 5M12 17h8"/></svg>SQL Explorer</button>
          <div class="nav-group-label">Admin</div>
          <button type="button" role="tab" id="tab-tenants" aria-controls="tenants" aria-selected="false" tabindex="-1"><svg class="nav-ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M16 19v-1.5a3.5 3.5 0 00-7 0V19"/><circle cx="12.5" cy="9.5" r="3"/><path d="M5 19v-1a3 3 0 012.2-2.9M19 19v-1a3 3 0 00-2-2.8"/></svg>Tenants</button>
          <button type="button" role="tab" id="tab-operations" aria-controls="operations" aria-selected="false" tabindex="-1"><svg class="nav-ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.6 1.6 0 00.3 1.8l.1.1-1.9 1.9-.1-.1a1.6 1.6 0 00-1.8-.3 1.6 1.6 0 00-1 1.5V20h-2.6v-.2a1.6 1.6 0 00-1-1.5 1.6 1.6 0 00-1.8.3l-.1.1-1.9-1.9.1-.1a1.6 1.6 0 00.3-1.8 1.6 1.6 0 00-1.5-1H4v-2.6h.2a1.6 1.6 0 001.5-1 1.6 1.6 0 00-.3-1.8l-.1-.1 1.9-1.9.1.1a1.6 1.6 0 001.8.3 1.6 1.6 0 001-1.5V4h2.6v.2a1.6 1.6 0 001 1.5 1.6 1.6 0 001.8-.3l.1-.1 1.9 1.9-.1.1a1.6 1.6 0 00-.3 1.8 1.6 1.6 0 001.5 1H20v2.6h-.2a1.6 1.6 0 00-1.5 1z"/></svg>Operations</button>
        </nav>
        <div class="rail-footer">
          <button type="button" id="rail-toggle" class="rail-btn" title="Collapse sidebar ([)"><span>Collapse Rail</span><kbd>[</kbd></button>
        </div>
      </aside>

      <div class="workspace">
        <header class="topbar glass">
          <div class="topbar-left">
            <div class="title-stack">
              <div id="breadcrumb" class="breadcrumb">Arisoo / Overview</div>
              <h1>%PROJECT_NAME%</h1>
            </div>
          </div>
          <div class="topbar-right">
            <button type="button" id="cmd-open" class="cmd-trigger" title="Command palette">Search &amp; jump… <kbd>⌘K</kbd></button>
            <select id="auto-refresh" aria-label="Auto refresh interval" title="Auto-refresh">
              <option value="0">Refresh: Off</option>
              <option value="10">Live: 10s</option>
              <option value="30">Live: 30s</option>
            </select>
            <span id="health" class="pill" role="status"><span class="dot"></span>Checking</span>
            <span id="engine-pill" class="pill aqua">ducklake</span>
            <span id="tenant-count" class="pill neutral" aria-live="polite">… tenants</span>
            <button type="button" id="theme-toggle" class="icon-btn" title="Cycle theme">Auto</button>
          </div>
        </header>

        <main>
          <section id="overview" role="tabpanel" aria-labelledby="tab-overview">
            <div id="health-strip" class="health-strip"></div>
            <div class="section-head">
              <h2>Cluster Telemetry &amp; Flow</h2>
              <div class="toolbar">
                <div id="overview-window" class="segmented" role="group" aria-label="Time window">
                  <button type="button" data-window="1">1h</button>
                  <button type="button" data-window="6">6h</button>
                  <button type="button" data-window="24">24h</button>
                  <button type="button" data-window="all" class="active">All</button>
                </div>
                <button type="button" id="overview-refresh" class="btn soft sm">Refresh</button>
              </div>
            </div>
            <div id="kpi-grid" class="kpi-grid"></div>
            <div id="seg-card" class="seg-card glass"></div>
            <div id="attention-banner" class="alert-banner" hidden></div>

            <div class="section-head">
              <h2>Job Activity &amp; Duration Grid</h2>
              <span class="subtle">Bar height scales with runtime · click any run to inspect Grid &amp; Logs</span>
            </div>
            <div id="activity-grid" class="activity-grid glass"></div>

            <div class="bento-2" style="margin-top:.85rem;">
              <div>
                <div class="section-head" style="margin-top:0;">
                  <h2>Freshness SLAs</h2>
                  <div class="toolbar">
                    <input type="search" id="freshness-search" placeholder="Filter models…">
                    <button type="button" id="freshness-stale-only" class="btn ghost sm" aria-pressed="false">Stale only</button>
                  </div>
                </div>
                <div id="freshness" class="cards"></div>
              </div>
              <div>
                <div class="section-head" style="margin-top:0;">
                  <h2>Recent Runs Feed</h2>
                  <div id="runs-status-chips" class="toolbar"></div>
                </div>
                <div id="runs"></div>
              </div>
            </div>
          </section>

          <section id="dag" role="tabpanel" aria-labelledby="tab-dag" hidden>
            <div id="dag-layout" class="dag-layout">
              <div class="dag-shell glass">
                <div class="dag-bar">
                  <input type="search" id="dag-search" placeholder="Find model or source…">
                  <div id="dag-schemas" class="toolbar"></div>
                  <div id="dag-focus-mode" class="segmented" role="group" aria-label="Lineage focus">
                    <button type="button" data-focus="full" class="active">Full</button>
                    <button type="button" data-focus="upstream">Up</button>
                    <button type="button" data-focus="downstream">Down</button>
                    <button type="button" data-focus="neighborhood">1-Hop</button>
                  </div>
                  <span style="flex:1"></span>
                  <button type="button" id="dag-zoom-out" class="btn ghost sm" title="Zoom out">−</button>
                  <span id="dag-zoom-pct" class="subtle mono" style="min-width:2.6rem;text-align:center;">90%</span>
                  <button type="button" id="dag-zoom-in" class="btn ghost sm" title="Zoom in">+</button>
                  <button type="button" id="dag-zoom-reset" class="btn ghost sm">Fit</button>
                </div>
                <div id="dag-viewport" class="dag-viewport">
                  <div id="lineage"></div>
                </div>
              </div>
              <aside id="dag-inspector" class="inspector glass" hidden></aside>
            </div>
            <p id="node-detail" class="muted" aria-live="polite" style="margin:.55rem 0 0;font-size:.8rem;"></p>
          </section>

          <section id="jobs" role="tabpanel" aria-labelledby="tab-jobs" hidden>
            <div id="jobs-list-view">
              <div class="section-head">
                <h2>Jobs &amp; Schedules</h2>
                <div class="toolbar">
                  <div id="job-status-pills" class="segmented" role="group" aria-label="Job state filter">
                    <button type="button" data-status="all" class="active">All</button>
                    <button type="button" data-status="active">Active</button>
                    <button type="button" data-status="paused">Paused</button>
                    <button type="button" data-status="failed">Failed</button>
                    <button type="button" data-status="running">Running</button>
                  </div>
                  <select id="job-pool-filter" aria-label="Pool filter">
                    <option value="">All pools</option>
                    <option value="fast">fast</option>
                    <option value="io">io</option>
                    <option value="heavy">heavy</option>
                    <option value="backup">backup</option>
                  </select>
                  <input type="search" id="job-search" placeholder="Search jobs…">
                  <div id="job-density" class="segmented" role="group" aria-label="View density">
                    <button type="button" data-density="table" class="active">Table</button>
                    <button type="button" data-density="card">Cards</button>
                  </div>
                  <button type="button" id="jobs-run-all" class="btn primary sm">Run All</button>
                </div>
              </div>
              <div id="job-ns-chips" class="chip-list" style="margin-bottom:.6rem;"></div>
              <div id="job-list"></div>
            </div>
            <div id="jobs-detail-view" hidden></div>
          </section>

          <section id="models" role="tabpanel" aria-labelledby="tab-models" hidden>
            <div class="section-head">
              <h2>Assets, SQL Models &amp; Audits</h2>
              <div class="toolbar">
                <div id="model-subtabs" class="subtabs">
                  <button type="button" data-subtab="models" class="active">Models</button>
                  <button type="button" data-subtab="audits">Audits</button>
                  <button type="button" data-subtab="plan">Execution Plan</button>
                </div>
                <button type="button" id="models-plan" class="btn soft sm">Plan All</button>
                <button type="button" id="models-audit" class="btn soft sm">Run Audits</button>
                <button type="button" id="models-apply" class="btn primary sm">Apply All</button>
                <button type="button" id="models-propose" class="btn ghost sm">+ Propose</button>
              </div>
            </div>
            <div class="toolbar" style="margin-bottom:.6rem;">
              <input type="search" id="model-search" placeholder="Filter models…">
              <select id="model-schema-filter" aria-label="Schema filter"><option value="">All schemas</option></select>
              <select id="model-fresh-filter" aria-label="Freshness filter">
                <option value="">All freshness</option>
                <option value="fresh">Fresh</option>
                <option value="stale">Stale</option>
              </select>
              <div id="model-kind-pills" class="toolbar">
                <button type="button" data-kind="" class="chip active">All</button>
                <button type="button" data-kind="view" class="chip neutral">view</button>
                <button type="button" data-kind="table" class="chip neutral">table</button>
                <button type="button" data-kind="incremental" class="chip neutral">incremental</button>
                <button type="button" data-kind="seed" class="chip neutral">seed</button>
              </div>
            </div>
            <div id="models-output" style="margin-bottom:.7rem;"></div>
            <div id="model-list"></div>
          </section>

          <section id="sql" role="tabpanel" aria-labelledby="tab-sql" hidden>
            <div class="sql-layout">
              <aside class="catalog-pane glass">
                <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:.45rem;">
                  <h3 style="margin:0;">Catalog</h3>
                  <button type="button" id="catalog-refresh" class="btn ghost sm">↻</button>
                </div>
                <input type="search" id="catalog-search" placeholder="Filter tables…" style="width:100%;margin-bottom:.5rem;">
                <div id="catalog-tree" class="muted" style="font-size:.75rem;">Loading catalog…</div>
              </aside>
              <div class="sql-main">
                <form id="query-form" class="editor-card glass">
                  <div id="sql-tabs" class="sql-tabs"></div>
                  <div style="display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:.4rem;margin-bottom:.45rem;">
                    <label for="query" style="font-weight:670;font-size:.82rem;">ArisooSQL · DuckDB + YQL Studio</label>
                    <div class="toolbar" id="sql-presets"></div>
                  </div>
                  <textarea id="query" rows="7" spellcheck="false" required placeholder="SELECT * FROM ... or YQL: $a = SELECT 1 AS x, 2 AS y; SELECT * WITHOUT (y) FROM $a;"></textarea>
                  <div class="toolbar" style="margin-top:.5rem;">
                    <button type="submit" class="btn primary">Run <kbd style="background:rgba(255,255,255,.22);color:#fff;border-color:rgba(255,255,255,.28);">⌘↵</kbd></button>
                    <button type="button" id="sql-compile" class="btn soft">Compile</button>
                    <button type="button" id="sql-explain" class="btn ghost">Explain</button>
                    <select id="sql-limit" aria-label="Row limit">
                      <option value="50">50 rows</option>
                      <option value="100" selected>100 rows</option>
                      <option value="500">500 rows</option>
                    </select>
                    <input type="search" id="sql-result-filter" placeholder="Filter result…" hidden>
                    <button type="button" id="sql-copy-tsv" class="btn ghost sm" hidden>Copy TSV</button>
                    <button type="button" id="sql-download-csv" class="btn ghost sm" hidden>CSV</button>
                    <output id="query-status" class="muted" aria-live="polite" style="font-size:.76rem;"></output>
                  </div>
                  <div id="compiled-preview" hidden style="margin-top:.5rem;">
                    <div class="subtle" style="font-size:.7rem;font-weight:660;">Compiled DuckDB SQL</div>
                    <pre id="compiled-sql" class="code"></pre>
                  </div>
                </form>
                <div id="query-result"></div>
                <div id="sql-history" class="glass card" hidden>
                  <h3>Recent Queries</h3>
                  <div id="sql-history-list" class="chip-list"></div>
                </div>
              </div>
            </div>
          </section>

          <section id="tenants" role="tabpanel" aria-labelledby="tab-tenants" hidden>
            <div class="section-head">
              <h2>Tenant Isolation</h2>
              <span class="subtle">Shared read-only lake + isolated per-tenant catalogs</span>
            </div>
            <div id="tenant-list" class="cards"></div>
            <div class="section-head">
              <h2>External Storage &amp; Federation Connectors</h2>
              <span class="subtle">Arisoo orchestrates &amp; computes — DuckLake / Iceberg remain external catalogs</span>
            </div>
            <div id="source-list" class="cards"></div>
          </section>

          <section id="operations" role="tabpanel" aria-labelledby="tab-operations" hidden>
            <div class="section-head">
              <h2>Storage &amp; Daemon Operations</h2>
              <div class="toolbar">
                <label class="subtle" style="font-size:.74rem;">Delete ≥ <input type="number" id="ops-del-thresh" value="0.25" step="0.05" min="0" max="1" style="width:4.4rem;"></label>
                <label class="subtle" style="font-size:.74rem;">Expire d <input type="number" id="ops-expire-days" value="2" min="0" max="365" style="width:4rem;"></label>
                <button type="button" id="ops-refresh" class="btn ghost sm">Refresh</button>
                <button type="button" id="ops-maintenance" class="btn soft sm">Run Maintenance</button>
                <button type="button" id="ops-vacuum" class="btn primary sm">Catalog Vacuum</button>
              </div>
            </div>
            <div id="ops-status" style="margin-bottom:.7rem;"></div>
            <div id="ops-system" class="kpi-grid"></div>
            <div class="section-head"><h2>Worker Pool Capacity</h2></div>
            <div id="ops-pools" class="cards"></div>
            <div class="section-head"><h2>Deployment Runtimes</h2></div>
            <div id="ops-runtimes" class="cards"></div>
            <div class="section-head">
              <h2>Native Swift 6.4 &amp; Polyglot Authoring</h2>
              <div id="ops-snippet-tabs" class="subtabs"></div>
            </div>
            <div id="ops-snippets"></div>
          </section>
        </main>
      </div>
    </div>

    <div id="cmd-backdrop" class="cmd-backdrop" hidden>
      <div id="cmd-palette" class="glass" role="dialog" aria-modal="true" aria-label="Command palette">
        <div class="cmd-input-wrap">
          <input type="text" id="cmd-input" placeholder="Search views, jobs, models, catalog tables, or actions…" autocomplete="off">
          <kbd>ESC</kbd>
        </div>
        <div id="cmd-results"></div>
      </div>
    </div>

    <div id="drawer-backdrop" class="drawer-backdrop" hidden>
      <div class="drawer glass" role="dialog" aria-modal="true" aria-labelledby="drawer-title">
        <div class="drawer-head">
          <h2 id="drawer-title">Details</h2>
          <button type="button" id="drawer-close" class="btn ghost sm">Close</button>
        </div>
        <div id="drawer-body"></div>
      </div>
    </div>
    <div id="toast" class="toast glass" hidden role="status"></div>

    <script>
    %SCRIPT%
    </script>
    </body>
    </html>
    """#
}
