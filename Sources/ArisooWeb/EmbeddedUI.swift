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
    <div class="shell">
      <header class="topbar">
        <div class="brand-group">
          <svg class="brand-mark" viewBox="0 0 24 24" aria-hidden="true">
            <path d="M12 2.5C9.2 6.3 5 10.1 5 14.3a7 7 0 0 0 14 0c0-4.2-4.2-8-7-11.8z" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linejoin="round"/>
            <path d="M7.8 14.6c1.6-1.2 2.7 1.2 4.2 0s2.6-1.2 4.2 0" fill="none" stroke="var(--accent)" stroke-width="1.6" stroke-linecap="round"/>
            <path d="M8.8 17.5c1.2-.8 2.1.8 3.2 0s2-.8 3.2 0" fill="none" stroke="currentColor" stroke-opacity="0.45" stroke-width="1.3" stroke-linecap="round"/>
          </svg>
          <span class="brand-word">Arisoo</span>
          <span class="brand-sep">/</span>
          <h1 class="brand-project">%PROJECT_NAME%</h1>
          <span class="brand-sep">/</span>
          <span id="crumb" class="crumb-text">Overview &amp; Runs</span>
        </div>
        <div class="topbar-actions">
          <button type="button" id="cmd-open" class="btn subtle sm" title="Jump to any view, pipeline, or model">Search <span class="kbd">Cmd+K</span></button>
          <div id="refresh-listbox"></div>
          <span id="tenant-count" class="meta-inline" aria-live="polite"></span>
          <span id="health" class="status-inline" role="status"><span class="status-dot"></span><span id="engine-pill">checking</span></span>
          <button type="button" id="theme-toggle" class="btn sm" aria-label="Toggle color theme">Dark</button>
        </div>
      </header>

      <div id="body-frame" class="body-frame">
        <aside class="rail" aria-label="Primary navigation">
          <nav class="rail-nav" role="tablist" aria-label="Workspace views">
            <button type="button" role="tab" class="rail-tab" id="tab-overview" aria-controls="overview" aria-selected="true" title="Overview and Run Matrix">
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="4" width="18" height="16" rx="2"/><path d="M3 10h18M9 10v10"/></svg>
              <span class="rail-label">Overview &amp; Runs</span>
              <span class="rail-count" id="badge-overview"></span>
            </button>
            <button type="button" role="tab" class="rail-tab" id="tab-lineage" aria-controls="lineage-view" aria-selected="false" tabindex="-1" title="Hydrologic Lineage Graph">
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="5" cy="12" r="2.2"/><circle cx="19" cy="6" r="2.2"/><circle cx="19" cy="18" r="2.2"/><path d="M7.2 11.4c4 0 4.5-5.4 9.6-5.4M7.2 12.6c4 0 4.5 5.4 9.6 5.4"/></svg>
              <span class="rail-label">Lineage</span>
              <span class="rail-count" id="badge-lineage"></span>
            </button>
            <button type="button" role="tab" class="rail-tab" id="tab-explain" aria-controls="explain-view" aria-selected="false" tabindex="-1" title="Readable EXPLAIN Visualizer">
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 6h10M4 12h16M4 18h7"/><path d="M18 4v4M16 6h4"/></svg>
              <span class="rail-label">EXPLAIN</span>
            </button>
            <button type="button" role="tab" class="rail-tab" id="tab-sql" aria-controls="sql" aria-selected="false" tabindex="-1" title="ArisooSQL IDE Workbench">
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 7l5 5-5 5M12 17h7"/></svg>
              <span class="rail-label">ArisooSQL</span>
            </button>
            <button type="button" role="tab" class="rail-tab" id="tab-catalog" aria-controls="catalog-view" aria-selected="false" tabindex="-1" title="Catalog, Models, and Audits">
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><ellipse cx="12" cy="6" rx="8" ry="3"/><path d="M4 6v6c0 1.66 3.58 3 8 3s8-1.34 8-3V6M4 12v6c0 1.66 3.58 3 8 3s8-1.34 8-3v-6"/></svg>
              <span class="rail-label">Catalog</span>
              <span class="rail-count" id="badge-catalog"></span>
            </button>
            <button type="button" role="tab" class="rail-tab" id="tab-memory" aria-controls="memory" aria-selected="false" tabindex="-1" title="Memory, Context, and Operations">
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 6h16M4 12h10M4 18h14"/><circle cx="19" cy="12" r="2"/></svg>
              <span class="rail-label">Memory &amp; Ops</span>
            </button>
          </nav>
          <div class="rail-foot">
            <button type="button" id="rail-collapse" class="rail-tab rail-collapse-btn" title="Toggle sidebar ([)">
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="4" width="18" height="16" rx="2"/><path d="M9 4v16"/></svg>
              <span class="rail-collapse-text">Collapse</span>
            </button>
          </div>
        </aside>

        <main class="workspace">
          <!-- 1. OVERVIEW & RUNS -->
          <section id="overview" class="panel panel-pad" role="tabpanel" aria-labelledby="tab-overview">
            <div class="hero-stat-band">
              <div class="lead-metric">
                <span id="ov-rate" class="lead-num">-</span>
                <p id="ov-summary" class="lead-summary">Loading pipeline execution metrics and model freshness status.</p>
              </div>
              <div class="inline-metrics">
                <div class="inline-stat">
                  <span class="inline-stat-val num" id="ov-failed">-</span>
                  <span class="inline-stat-lbl">Failed runs</span>
                </div>
                <div class="inline-stat">
                  <span class="inline-stat-val num" id="ov-stale">-</span>
                  <span class="inline-stat-lbl">Stale SLAs</span>
                </div>
                <div class="inline-stat">
                  <span class="inline-stat-val num" id="ov-dur">-</span>
                  <span class="inline-stat-lbl">Median duration</span>
                </div>
                <div class="inline-stat">
                  <span class="inline-stat-val num" id="ov-mem">-</span>
                  <span class="inline-stat-lbl">Memory free</span>
                </div>
              </div>
            </div>

            <div class="fresh-strip" aria-label="Live freshness strip">
              <div class="fresh-items" id="fresh-strip-items"></div>
              <div class="fresh-actions">
                <div class="seg" id="ov-window" role="group" aria-label="Time window">
                  <button type="button" data-win="6h">6h</button>
                  <button type="button" data-win="24h" class="active">24h</button>
                  <button type="button" data-win="7d">7d</button>
                  <button type="button" data-win="all">All</button>
                </div>
                <button type="button" id="ov-primary-cta" class="btn primary sm">Refresh</button>
              </div>
            </div>

            <div class="sec-head">
              <h2>Run Matrix</h2>
              <div class="toolbar">
                <div class="seg" id="matrix-mode" role="group" aria-label="Matrix display mode">
                  <button type="button" data-mode="status" class="active">Status cells</button>
                  <button type="button" data-mode="duration">Duration bars</button>
                </div>
                <div id="matrix-pool-lb"></div>
              </div>
            </div>
            <div class="matrix-wrap" id="run-matrix"></div>

            <div class="sec-head">
              <h2>Recent Runs</h2>
              <div class="seg" id="runs-filter" role="group" aria-label="Filter recent runs">
                <button type="button" data-st="all" class="active">All</button>
                <button type="button" data-st="failed">Failed</button>
                <button type="button" data-st="running">Running</button>
                <button type="button" data-st="succeeded">Succeeded</button>
              </div>
            </div>
            <div class="data-table-wrap" id="recent-runs"></div>
          </section>

          <!-- 2. HYDROLOGIC LINEAGE GRAPH -->
          <section id="lineage-view" class="panel" role="tabpanel" aria-labelledby="tab-lineage" hidden>
            <div class="lineage-bar">
              <div class="toolbar">
                <div class="seg" id="dag-mode" role="group" aria-label="Lineage layout mode">
                  <button type="button" data-mode="river" class="active">River flow</button>
                  <button type="button" data-mode="domain">Domain map</button>
                  <button type="button" data-mode="focus">Focused asset</button>
                </div>
                <div class="seg" id="dag-dir" role="group" aria-label="Trace direction">
                  <button type="button" data-dir="both" class="active">Both</button>
                  <button type="button" data-dir="up">Upstream</button>
                  <button type="button" data-dir="down">Downstream</button>
                  <button type="button" data-dir="hop1">1-Hop</button>
                </div>
                <input type="search" id="dag-search" class="input" placeholder="Find asset..." style="width: 190px;">
              </div>
              <div class="toolbar">
                <button type="button" id="dag-zoom-out" class="btn sm" aria-label="Zoom out">-</button>
                <span id="dag-zoom-readout" class="muted num" style="min-width: 44px; text-align: center;">100%</span>
                <button type="button" id="dag-zoom-in" class="btn sm" aria-label="Zoom in">+</button>
                <button type="button" id="dag-fit" class="btn sm">Fit</button>
              </div>
            </div>
            <div id="lineage-stage" class="lineage-stage">
              <div id="lineage-canvas" class="lineage-canvas-wrap">
                <div id="lineage"></div>
                <div id="lineage-hint" class="lineage-status-bar">Loading lineage graph...</div>
              </div>
              <aside id="dag-inspector" class="inspector" aria-label="Asset inspector" hidden></aside>
            </div>
          </section>

          <!-- 3. READABLE EXPLAIN VISUALIZER -->
          <section id="explain-view" class="panel panel-pad" role="tabpanel" aria-labelledby="tab-explain" hidden>
            <div class="sec-head">
              <h2>Execution Plan</h2>
              <div class="toolbar">
                <div class="seg" id="explain-mode" role="group" aria-label="Explain mode">
                  <button type="button" data-view="tree" class="active">Operator tree</button>
                  <button type="button" data-view="flow">Cost flow graph</button>
                  <button type="button" data-view="raw">Raw JSON</button>
                </div>
                <button type="button" id="explain-fit" class="btn sm" hidden>Fit</button>
                <button type="button" id="explain-run-analyze" class="btn sm">Run Analyze</button>
                <button type="button" id="explain-open-sql" class="btn sm">Edit in ArisooSQL</button>
              </div>
            </div>
            <div id="explain-summary" class="explain-summary"></div>
            <div id="explain-body"></div>
          </section>

          <!-- 4. ARISOOSQL IDE WORKBENCH -->
          <section id="sql" class="panel" role="tabpanel" aria-labelledby="tab-sql" hidden>
            <div id="ide-shell" class="ide-shell">
              <aside class="ide-sidebar" aria-label="Catalog schema browser">
                <div class="sec-head" style="margin-bottom: 4px;">
                  <strong style="font-size: var(--text-sub);">Catalog</strong>
                  <button type="button" id="ide-cat-refresh" class="btn ghost sm">Reload</button>
                </div>
                <input type="search" id="ide-cat-search" class="input" placeholder="Filter tables...">
                <div id="catalog-tree"></div>
              </aside>
              <div class="ide-main">
                <div class="ide-tabs" id="ide-tabs"></div>
                <div class="ide-editor-wrap">
                  <textarea id="query" class="ide-textarea" spellcheck="false" aria-label="ArisooSQL editor" placeholder="SELECT * FROM ... or ArisooSQL: $a = SELECT 1 AS x, 2 AS y; SELECT * WITHOUT (y) FROM $a;"></textarea>
                  <div id="sql-completions" class="ide-completions" hidden></div>
                </div>
                <div class="ide-action-bar">
                  <div class="toolbar">
                    <button type="button" id="ide-toggle-cat" class="btn ghost sm">Catalog</button>
                    <button type="button" id="ide-run" class="btn primary sm" title="Execute read-only query (Cmd+Enter)">Run query</button>
                    <button type="button" id="ide-format" class="btn sm" title="Format and compile diff (Cmd+Shift+F)">Format diff</button>
                    <button type="button" id="ide-explain-btn" class="btn sm">Explain</button>
                    <button type="button" id="ide-analyze-btn" class="btn ghost sm">Analyze</button>
                    <button type="button" id="ide-comment-btn" class="btn ghost sm" title="Toggle SQL line comment (Cmd+/)">Comment</button>
                    <div id="ide-limit-lb"></div>
                  </div>
                  <div class="toolbar">
                    <input type="search" id="ide-result-filter" class="input" placeholder="Filter rows..." style="width: 150px;" hidden>
                    <output id="ide-receipt" class="ide-receipt">Ready. Press Cmd+Enter to execute.</output>
                    <button type="button" id="ide-copy-tsv" class="btn ghost sm" hidden>Copy TSV</button>
                    <button type="button" id="ide-export-csv" class="btn ghost sm" hidden>CSV</button>
                  </div>
                </div>
                <div id="ide-diff" class="ide-diff" hidden></div>
                <div class="ide-results" id="query-result"></div>
                <div id="ide-history" class="ide-history" hidden>
                  <div class="insp-k" style="margin-bottom: 6px;">Recent queries</div>
                  <div id="ide-history-list" class="toolbar"></div>
                </div>
              </div>
            </div>
          </section>

          <!-- 5. CATALOG & MODELS -->
          <section id="catalog-view" class="panel" role="tabpanel" aria-labelledby="tab-catalog" hidden>
            <div id="cat-split" class="split-catalog">
              <div class="panel-pad">
                <div class="sec-head">
                  <h2>Catalog</h2>
                  <div class="toolbar">
                    <div class="seg" id="cat-sub" role="group" aria-label="Catalog view">
                      <button type="button" data-sub="objects" class="active">Objects</button>
                      <button type="button" data-sub="models">Models</button>
                      <button type="button" data-sub="metrics">Semantic metrics</button>
                      <button type="button" data-sub="audits">Audits</button>
                      <button type="button" data-sub="plan">Plan</button>
                    </div>
                    <input type="search" id="cat-search" class="input" placeholder="Search catalog..." style="width: 190px;">
                    <div id="cat-layer-lb"></div>
                    <div id="cat-type-lb"></div>
                  </div>
                </div>
                <div class="toolbar" style="margin-bottom: 12px;">
                  <button type="button" id="cat-plan-btn" class="btn sm">Plan All</button>
                  <button type="button" id="cat-audit-btn" class="btn sm">Run Audits</button>
                  <button type="button" id="cat-apply-btn" class="btn primary sm">Apply All</button>
                  <button type="button" id="cat-propose-btn" class="btn ghost sm">Propose Model</button>
                </div>
                <div id="cat-output" style="margin-bottom: 12px;" hidden></div>
                <div id="cat-content"></div>
              </div>
              <aside id="cat-inspector" class="inspector" aria-label="Object detail inspector" hidden></aside>
            </div>
          </section>

          <!-- 6. MEMORY & OPERATIONS -->
          <section id="memory" class="panel panel-pad" role="tabpanel" aria-labelledby="tab-memory" hidden>
            <div class="sec-head">
              <h2>Memory &amp; Operations</h2>
              <div class="seg" id="ops-sub" role="group" aria-label="Operations section">
                <button type="button" data-sub="memory" class="active">Memory &amp; context</button>
                <button type="button" data-sub="jobs">Jobs &amp; schedules</button>
                <button type="button" data-sub="vars">Variables</button>
                <button type="button" data-sub="secrets">Secrets</button>
                <button type="button" data-sub="xcom">XCom</button>
                <button type="button" data-sub="tenants">Tenants</button>
                <button type="button" data-sub="maint">Maintenance</button>
              </div>
            </div>
            <div id="ops-toolbar" class="toolbar" style="margin-bottom: 12px;" hidden></div>
            <div id="ops-content"></div>
          </section>
        </main>
      </div>
    </div>

    <!-- Drawer -->
    <div id="drawer-bg" class="backdrop" hidden>
      <div class="drawer" role="dialog" aria-modal="true" aria-labelledby="drawer-title">
        <div class="insp-head">
          <div id="drawer-title" class="insp-title">Details</div>
          <button type="button" id="drawer-close" class="btn sm">Close</button>
        </div>
        <div id="drawer-body"></div>
      </div>
    </div>

    <!-- Command Palette -->
    <div id="cmd-bg" class="backdrop center" hidden>
      <div class="cmd-dialog" role="dialog" aria-modal="true" aria-label="Quick jump">
        <div class="cmd-head">
          <input type="text" id="cmd-input" class="cmd-input" placeholder="Jump to view, pipeline, model, or action..." autocomplete="off">
          <span class="kbd">ESC</span>
        </div>
        <div id="cmd-list" class="cmd-list"></div>
      </div>
    </div>

    <div id="tooltip" class="tooltip" hidden></div>
    <div id="toast" class="toast" hidden role="status"></div>

    <script>
    %SCRIPT%
    </script>
    </body>
    </html>
    """#
}
