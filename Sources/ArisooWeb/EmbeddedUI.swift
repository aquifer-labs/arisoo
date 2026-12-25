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
    <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
    <meta name="color-scheme" content="light dark">
    <meta name="theme-color" content="#F6F6F8" media="(prefers-color-scheme: light)">
    <meta name="theme-color" content="#0F1014" media="(prefers-color-scheme: dark)">
    <meta name="apple-mobile-web-app-capable" content="yes">
    <meta name="mobile-web-app-capable" content="yes">
    <meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
    <meta name="apple-mobile-web-app-title" content="Arisoo">
    <title>Arisoo · %PROJECT_NAME%</title>
    <link rel="manifest" href="/manifest.webmanifest">
    <link rel="apple-touch-icon" sizes="180x180" href="/apple-touch-icon.png">
    <link rel="icon" type="image/svg+xml" href="/favicon.ico">
    <link rel="icon" type="image/png" sizes="192x192" href="/icon-192.png">
    <style>
    %STYLES%
    </style>
    </head>
    <body>
    <div class="app">
      <!-- Slim Discord-style Floating Liquid Glass Left Icon Rail -->
      <aside class="rail glass" aria-label="Primary navigation">
        <button type="button" class="rail-brand brand-home-btn" id="brand-home-desktop" title="Arisoo · %PROJECT_NAME%" aria-label="Arisoo Home">
          <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="36" height="36" fill="none" role="img" aria-hidden="true"><defs><linearGradient id="ar-tile" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="0" y2="64"><stop offset="0%" stop-color="#FCFDFE"/><stop offset="100%" stop-color="#EBF0F6"/></linearGradient><linearGradient id="ar-cobalt" gradientUnits="userSpaceOnUse" x1="0" y1="14" x2="0" y2="40"><stop offset="0%" stop-color="#2260C4"/><stop offset="55%" stop-color="#1D56B8"/><stop offset="100%" stop-color="#0047A0"/></linearGradient><radialGradient id="ar-crimson" cx="38%" cy="32%" r="68%"><stop offset="0%" stop-color="#E24856"/><stop offset="65%" stop-color="#CD2E3A"/><stop offset="100%" stop-color="#A61F2A"/></radialGradient><radialGradient id="ar-obsidian" cx="38%" cy="32%" r="68%"><stop offset="0%" stop-color="#383E4A"/><stop offset="65%" stop-color="#1C1F26"/><stop offset="100%" stop-color="#101217"/></radialGradient></defs><rect x="1.5" y="1.5" width="61" height="61" rx="15" fill="url(#ar-tile)" stroke="#1C1F26" stroke-opacity="0.10" stroke-width="1"/><path d="M18.6 35.4 L27.0 21.0 C29.1 17.4 34.9 17.4 37.0 21.0 L45.4 35.4" fill="none" stroke="url(#ar-cobalt)" stroke-width="6.8" stroke-linecap="round" stroke-linejoin="round"/><line x1="22.4" y1="31.2" x2="41.6" y2="31.2" stroke="url(#ar-cobalt)" stroke-width="5.8" stroke-linecap="round"/><circle cx="17.8" cy="45.2" r="3.9" fill="url(#ar-obsidian)"/><circle cx="32" cy="45.2" r="3.9" fill="url(#ar-crimson)"/><circle cx="46.2" cy="45.2" r="3.9" fill="url(#ar-obsidian)"/></svg>
        </button>

        <nav class="rail-nav" role="tablist" aria-label="Spaces">
          <button type="button" role="tab" class="rail-btn" id="tab-home" aria-controls="space-home" aria-selected="true" title="Home" data-tip="Home">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 10.5L12 3l9 7.5"/><path d="M5 9.5V20h14V9.5"/></svg>
          </button>
          <button type="button" role="tab" class="rail-btn" id="tab-assets" aria-controls="space-assets" aria-selected="false" tabindex="-1" title="Assets" data-tip="Assets">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/></svg>
          </button>
          <button type="button" role="tab" class="rail-btn" id="tab-workbench" aria-controls="space-workbench" aria-selected="false" tabindex="-1" title="Workbench" data-tip="Workbench">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 7l5 5-5 5M12 17h7"/></svg>
          </button>
          <button type="button" role="tab" class="rail-btn" id="tab-pipelines" aria-controls="space-pipelines" aria-selected="false" tabindex="-1" title="Pipelines" data-tip="Pipelines">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="6" cy="6" r="2.2"/><circle cx="18" cy="6" r="2.2"/><circle cx="18" cy="18" r="2.2"/><path d="M8.2 6h7.6M6 8.2v6.3a3.5 3.5 0 0 0 3.5 3.5h6.3"/></svg>
          </button>
          <button type="button" role="tab" class="rail-btn" id="tab-memory" aria-controls="space-memory" aria-selected="false" tabindex="-1" title="Memory" data-tip="Memory">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="5.5" r="2.2"/><circle cx="5.5" cy="17.5" r="2.2"/><circle cx="18.5" cy="17.5" r="2.2"/><circle cx="12" cy="13.5" r="1.8"/><path d="M12 7.7v4M10.4 14.5l-3.1 2M13.6 14.5l3.1 2M7.7 17.5h8.6"/></svg>
          </button>
        </nav>

        <div class="rail-util">
          <button type="button" class="rail-btn" id="cmd-open" title="Quick jump (Cmd+K)" data-tip="Search Cmd+K">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M18 3a3 3 0 0 0-3 3v12a3 3 0 0 0 3 3 3 3 0 0 0 3-3 3 3 0 0 0-3-3H6a3 3 0 0 0-3 3 3 3 0 0 0 3 3 3 3 0 0 0 3-3V6a3 3 0 0 0-3-3 3 3 0 0 0-3 3 3 3 0 0 0 3 3h12a3 3 0 0 0 3-3 3 3 0 0 0-3-3z"/></svg>
          </button>
          <button type="button" class="rail-btn" id="theme-toggle" title="Switch theme" data-tip="Theme">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/></svg>
          </button>
          <button type="button" role="tab" class="rail-btn" id="tab-settings" aria-controls="space-settings" aria-selected="false" tabindex="-1" title="Settings" data-tip="Settings">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.6 1.6 0 0 0 .3 1.8l.1.1-1.9 1.9-.1-.1a1.6 1.6 0 0 0-1.8-.3 1.6 1.6 0 0 0-1 1.5V20h-2.6v-.2a1.6 1.6 0 0 0-1-1.5 1.6 1.6 0 0 0-1.8.3l-.1.1-1.9-1.9.1-.1a1.6 1.6 0 0 0 .3-1.8 1.6 1.6 0 0 0-1.5-1H4v-2.6h.2a1.6 1.6 0 0 0 1.5-1 1.6 1.6 0 0 0-.3-1.8l-.1-.1 1.9-1.9.1.1a1.6 1.6 0 0 0 1.8.3 1.6 1.6 0 0 0 1-1.5V4h2.6v.2a1.6 1.6 0 0 0 1 1.5 1.6 1.6 0 0 0 1.8-.3l.1-.1 1.9 1.9-.1.1a1.6 1.6 0 0 0-.3 1.8 1.6 1.6 0 0 0 1.5 1H20v2.6h-.2a1.6 1.6 0 0 0-1.5 1z"/></svg>
          </button>
        </div>
      </aside>

      <header id="mobile-topbar" class="mobile-topbar glass" aria-label="Mobile header">
        <div class="mobile-brand">
          <button type="button" class="brand-home-btn mobile-brand-btn" id="brand-home-mobile" aria-label="Arisoo Home">
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="28" height="28" fill="none" role="img" aria-hidden="true"><defs><linearGradient id="am-tile" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="0" y2="64"><stop offset="0%" stop-color="#FCFDFE"/><stop offset="100%" stop-color="#EBF0F6"/></linearGradient><linearGradient id="am-cobalt" gradientUnits="userSpaceOnUse" x1="0" y1="14" x2="0" y2="40"><stop offset="0%" stop-color="#2260C4"/><stop offset="55%" stop-color="#1D56B8"/><stop offset="100%" stop-color="#0047A0"/></linearGradient><radialGradient id="am-crimson" cx="38%" cy="32%" r="68%"><stop offset="0%" stop-color="#E24856"/><stop offset="65%" stop-color="#CD2E3A"/><stop offset="100%" stop-color="#A61F2A"/></radialGradient><radialGradient id="am-obsidian" cx="38%" cy="32%" r="68%"><stop offset="0%" stop-color="#383E4A"/><stop offset="65%" stop-color="#1C1F26"/><stop offset="100%" stop-color="#101217"/></radialGradient></defs><rect x="1.5" y="1.5" width="61" height="61" rx="15" fill="url(#am-tile)" stroke="#1C1F26" stroke-opacity="0.10" stroke-width="1"/><path d="M18.6 35.4 L27.0 21.0 C29.1 17.4 34.9 17.4 37.0 21.0 L45.4 35.4" fill="none" stroke="url(#am-cobalt)" stroke-width="6.8" stroke-linecap="round" stroke-linejoin="round"/><line x1="22.4" y1="31.2" x2="41.6" y2="31.2" stroke="url(#am-cobalt)" stroke-width="5.8" stroke-linecap="round"/><circle cx="17.8" cy="45.2" r="3.9" fill="url(#am-obsidian)"/><circle cx="32" cy="45.2" r="3.9" fill="url(#am-crimson)"/><circle cx="46.2" cy="45.2" r="3.9" fill="url(#am-obsidian)"/></svg>
          </button>
          <span id="mobile-page-title" class="mobile-page-title">Home</span>
        </div>
        <div id="mobile-ctx-actions" class="mobile-ctx-actions">
          <button type="button" class="icon-btn" id="mobile-cmd-btn" aria-label="Quick jump" title="Quick jump">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="11" cy="11" r="7"/><path d="M20 20l-3.5-3.5"/></svg>
          </button>
        </div>
      </header>

      <main class="stage">
        <!-- 1. HOME -->
        <section id="space-home" class="space col scroll" role="tabpanel" aria-labelledby="tab-home">
          <div class="home-wrap">
            <div class="home-hero">
              <div class="home-ring-group">
                <svg id="home-ring" class="health-ring" viewBox="0 0 88 88" role="img" aria-label="Cluster health">
                  <circle cx="44" cy="44" r="36" fill="none" stroke="var(--line)" stroke-width="6"/>
                  <circle id="home-ring-arc" cx="44" cy="44" r="36" fill="none" stroke="var(--accent)" stroke-width="6" stroke-linecap="round" stroke-dasharray="226 226" transform="rotate(-90 44 44)"/>
                  <text id="home-ring-text" x="44" y="48" text-anchor="middle" fill="var(--ink)" font-size="16" font-weight="700" font-family="var(--font-sans)">-</text>
                </svg>
                <div>
                  <h1 class="home-title">%PROJECT_NAME%</h1>
                  <p id="home-sub" class="home-sub">Loading cluster pulse and model freshness status.</p>
                </div>
              </div>
              <div class="home-stats">
                <div class="h-stat"><span id="hs-assets" class="h-stat-v num">-</span><span class="h-stat-l">Assets</span></div>
                <div class="h-stat"><span id="hs-stale" class="h-stat-v num">-</span><span class="h-stat-l">Stale SLAs</span></div>
                <div class="h-stat"><span id="hs-dur" class="h-stat-v num">-</span><span class="h-stat-l">Median run</span></div>
                <div class="h-stat"><span id="hs-mem" class="h-stat-v num">-</span><span class="h-stat-l">Memory free</span></div>
              </div>
            </div>

            <div>
              <div class="sec-row">
                <h2>Needs Attention</h2>
                <button type="button" class="btn capsule sm" id="home-open-pipelines">Open Pipelines</button>
              </div>
              <div class="attn-grid" id="home-attn"></div>
            </div>

            <div>
              <div class="sec-row">
                <h2>Domains</h2>
                <button type="button" class="btn ghost sm" id="home-open-assets">Browse Assets</button>
              </div>
              <div class="domain-cards" id="home-domains"></div>
            </div>

            <div>
              <div class="sec-row">
                <h2>Top Active Pipelines</h2>
                <span class="muted num">Last 14 runs per job</span>
              </div>
              <div class="table-scroll hug" id="home-mini-grid"></div>
            </div>
          </div>
        </section>

        <!-- 2. ASSETS (Domains + River Graph + Assets + Semantic + Audits + Inspector) -->
        <section id="space-assets" class="space" role="tabpanel" aria-labelledby="tab-assets" hidden>
          <aside class="side-sheet" aria-label="Domains">
            <h2 class="side-title">Domains</h2>
            <input type="search" id="asset-dom-search" class="side-search" placeholder="Search domains..." aria-label="Search domains">
            <div class="side-list" id="asset-dom-list"></div>
          </aside>

          <div class="assets-center">
            <div class="capsule-bar">
              <div class="capsule-group glass seg" id="asset-sub-nav" role="group" aria-label="Asset subview">
                <button type="button" class="cap-btn active" data-sub="graph">
                  <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="5" cy="12" r="2"/><circle cx="19" cy="6" r="2"/><circle cx="19" cy="18" r="2"/><path d="M7 11.4c4 0 4.5-5.4 10-5.4M7 12.6c4 0 4.5 5.4 10 5.4"/></svg>
                  <span>River Graph</span>
                </button>
                <button type="button" class="cap-btn" data-sub="list">
                  <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="4" y="4" width="16" height="16" rx="2"/><path d="M4 10h16M10 4v16"/></svg>
                  <span>Assets</span>
                </button>
                <button type="button" class="cap-btn" data-sub="semantic">
                  <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 19h16M7 15l4-5 4 3 4-6"/></svg>
                  <span>Semantic</span>
                </button>
                <button type="button" class="cap-btn" data-sub="audits">
                  <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 12l2 2 4-4"/><rect x="4" y="4" width="16" height="16" rx="2"/></svg>
                  <span>Audits</span>
                </button>
              </div>
              <div style="display:flex;align-items:center;gap:8px;">
                <button type="button" class="btn capsule sm mobile-toggle" id="asset-domains-btn" aria-controls="sheet-panel">Domains</button>
                <button type="button" class="btn capsule sm mobile-toggle" id="asset-inspector-btn" aria-controls="sheet-panel">Inspector</button>
                <button type="button" class="btn capsule sm" id="asset-run-audits" hidden>Run Audits</button>
                <button type="button" class="btn capsule sm" id="asset-propose-btn">+ Propose</button>
                <button type="button" class="btn capsule sm" id="asset-plan-btn">Plan</button>
                <button type="button" class="btn capsule sm" id="asset-cmd-btn"><span class="kbd" style="border:0;background:transparent;padding:0;">Cmd+K</span></button>
                <button type="button" class="btn capsule prominent sm" id="asset-materialize">Materialize</button>
              </div>
            </div>

            <div id="asset-graph-wrap" class="graph-canvas">
              <div id="asset-graph-mount"></div>
              <span id="asset-graph-note" class="graph-note"></span>
              <div class="graph-hud glass">
                <button type="button" class="cap-btn" id="g-out" style="padding:0 10px;" aria-label="Zoom out">-</button>
                <span id="g-pct" class="num muted" style="min-width:40px;text-align:center;font-size:12.5px;">100%</span>
                <button type="button" class="cap-btn" id="g-in" style="padding:0 10px;" aria-label="Zoom in">+</button>
                <button type="button" class="cap-btn" id="g-fit" style="padding:0 10px;">Fit</button>
              </div>
            </div>

            <div id="asset-table-wrap" class="table-scroll" hidden></div>
          </div>

          <aside id="asset-inspector" class="inspector-sheet" aria-label="Asset inspector"></aside>
        </section>

        <!-- 3. WORKBENCH (Schema Sidebar + Syntax Highlighted ArisooSQL + Unified Results / Explain / Flow / Raw / Diff) -->
        <section id="space-workbench" class="space" role="tabpanel" aria-labelledby="tab-workbench" hidden>
          <aside id="wb-schema-sheet" class="side-sheet" aria-label="Schemas">
            <div style="display:flex;align-items:center;justify-content:space-between;">
              <h2 class="side-title">Schemas</h2>
              <button type="button" id="wb-cat-reload" class="btn ghost sm">Reload</button>
            </div>
            <div id="wb-catalog-lb"></div>
            <input type="search" id="wb-cat-search" class="side-search" placeholder="Search schemas..." aria-label="Search schemas">
            <div class="side-list" id="wb-cat-tree"></div>
          </aside>

          <div class="wb-main">
            <div class="wb-editor-card">
              <div class="wb-top">
                <div class="wb-tabs" id="wb-tabs"></div>
                <div class="wb-actions">
                  <span id="wb-stmt-badge" class="wb-stmt-badge num" hidden></span>
                  <button type="button" class="btn capsule sm mobile-toggle" id="wb-schemas-btn" aria-controls="sheet-panel">Schemas</button>
                  <button type="button" class="btn capsule prominent sm" id="wb-run" title="Execute statement at cursor or selection (Cmd+Enter)">Run Query</button>
                  <button type="button" class="btn capsule sm" id="wb-format" title="Format &amp; compile diff (Cmd+Shift+F)">Format</button>
                  <button type="button" class="btn capsule sm" id="wb-explain" title="Explain statement at cursor or selection">Explain</button>
                  <button type="button" class="btn capsule sm" id="wb-analyze" title="Analyze statement at cursor or selection">Analyze</button>
                </div>
              </div>
              <div class="wb-code-wrap" id="wb-code-wrap">
                <pre id="wb-pre" class="wb-pre" aria-hidden="true"></pre>
                <div id="wb-caret-mirror" class="wb-caret-mirror" aria-hidden="true"></div>
                <textarea id="wb-textarea" class="wb-textarea" spellcheck="false" autocomplete="off" autocorrect="off" autocapitalize="off" aria-label="ArisooSQL editor"></textarea>
                <div id="sql-completions" class="wb-comp glass-strong" role="listbox" aria-label="SQL completions" hidden></div>
              </div>
            </div>

            <div class="wb-lower">
              <div class="capsule-bar">
                <div class="capsule-group glass seg" id="wb-lower-tabs" role="group" aria-label="Output view">
                  <button type="button" class="cap-btn" data-out="results">Results</button>
                  <button type="button" class="cap-btn active" data-out="tree">Explain Tree</button>
                  <button type="button" class="cap-btn" data-out="flow">Cost Flow</button>
                  <button type="button" class="cap-btn" data-out="raw">Raw JSON</button>
                  <button type="button" class="cap-btn" data-out="diff">Format Diff</button>
                </div>
                <div style="display:flex;align-items:center;gap:8px;">
                  <span id="wb-receipt" class="muted num" style="font-size:var(--text-sub);">Ready. Press Cmd+Enter to execute.</span>
                  <div id="wb-limit-lb"></div>
                  <button type="button" class="btn capsule sm" id="wb-fit-flow" hidden>Fit</button>
                  <button type="button" class="btn capsule sm" id="wb-copy-tsv" hidden>TSV</button>
                  <button type="button" class="btn capsule sm" id="wb-export-csv" hidden>CSV</button>
                </div>
              </div>
              <div class="wb-lower-body" id="wb-lower-body"></div>
            </div>
          </div>
        </section>

        <!-- 4. PIPELINES -->
        <section id="space-pipelines" class="space" role="tabpanel" aria-labelledby="tab-pipelines" hidden>
          <div id="pipe-list-view" class="pipe-list-view">
            <div class="assets-center">
              <div class="capsule-bar">
                <div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;">
                  <div class="capsule-group glass seg" id="pipe-mode" role="group" aria-label="Display mode">
                    <button type="button" class="cap-btn active" data-mode="cells">Status Cells</button>
                    <button type="button" class="cap-btn" data-mode="bars">Duration Bars</button>
                  </div>
                  <div id="pipe-pool-lb"></div>
                  <input type="search" id="pipe-search" class="side-search" style="width:200px;border-radius:999px;" placeholder="Filter pipelines..." aria-label="Filter pipelines">
                </div>
                <div style="display:flex;align-items:center;gap:8px;">
                  <button type="button" class="btn capsule sm mobile-toggle" id="pipe-inspector-btn" aria-controls="sheet-panel">Inspector</button>
                  <button type="button" class="btn capsule prominent sm" id="pipe-run-all">Run All</button>
                </div>
              </div>
              <div class="table-scroll" id="pipe-matrix"></div>
            </div>
            <aside id="pipe-inspector" class="inspector-sheet" aria-label="Run inspector"></aside>
          </div>
          <div id="pipe-detail-view" class="pipe-detail-view" hidden></div>
        </section>

        <!-- 5. MEMORY (Observatory: Graph, Flow & Lifecycle, Timeline, List + Live SSE Sync) -->
        <section id="space-memory" class="space" role="tabpanel" aria-labelledby="tab-memory" hidden>
          <aside class="side-sheet" aria-label="Memory filters">
            <div style="display:flex;align-items:center;justify-content:space-between;">
              <h2 class="side-title">Memory</h2>
              <button type="button" id="mem-clear-filters" class="btn ghost sm" hidden>Reset</button>
            </div>
            <div class="mem-search-wrap">
              <input type="search" id="mem-search" class="side-search" placeholder="Search memories..." aria-label="Search memories">
              <button type="button" id="mem-search-clear" class="mem-search-clear" aria-label="Clear search" hidden>x</button>
            </div>
            <div class="mem-facet-lbl">Collections</div>
            <div class="mem-pills" id="mem-col-pills"></div>
            <div class="mem-facet-lbl">Kind</div>
            <div class="mem-pills" id="mem-kind-pills"></div>
            <div class="mem-facet-lbl">Namespaces</div>
            <div class="side-list mem-ns-scroll" id="mem-ns-list"></div>
            <div class="mem-facet-lbl">Tags</div>
            <div class="mem-tag-chips" id="mem-tag-chips"></div>
          </aside>
          <div class="assets-center">
            <div class="capsule-bar">
              <div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;min-width:0;">
                <div class="capsule-group glass seg" id="mem-view-mode" role="group" aria-label="Memory observatory view">
                  <button type="button" class="cap-btn active" data-view="graph">Graph</button>
                  <button type="button" class="cap-btn" data-view="telemetry">Flow &amp; Lifecycle</button>
                  <button type="button" class="cap-btn" data-view="timeline">Timeline</button>
                  <button type="button" class="cap-btn" data-view="list">List</button>
                </div>
                <div class="capsule-group glass seg" id="mem-filter" role="group" aria-label="Memory state">
                  <button type="button" class="cap-btn active" data-state="active">Active</button>
                  <button type="button" class="cap-btn" data-state="archived">Archived</button>
                  <button type="button" class="cap-btn" data-state="all">All</button>
                </div>
                <div id="mem-sort-lb"></div>
              </div>
              <div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;">
                <span id="mem-live-badge" class="mem-live-badge" title="Real-time memory stream status" aria-live="polite">
                  <span class="live-dot"></span><span id="mem-live-text">Connecting</span>
                </span>
                <button type="button" class="btn capsule sm mobile-toggle" id="mem-filters-btn" aria-controls="sheet-panel">Filters</button>
                <button type="button" class="btn capsule sm mobile-toggle" id="mem-reader-btn" aria-controls="sheet-panel">Reader</button>
                <span id="mem-count" class="muted num" style="font-size:var(--text-sub);"></span>
                <button type="button" class="btn capsule prominent sm" id="mem-new-btn">+ New Memory</button>
              </div>
            </div>
            <div id="mem-lock-bar" class="mem-lock-bar" hidden></div>
            <div id="mem-list-wrap" class="mem-list-wrap" hidden>
              <div class="mem-cards" id="mem-list"></div>
              <div class="mem-pager" id="mem-pager" hidden>
                <button type="button" class="btn capsule sm" id="mem-prev">Prev</button>
                <span id="mem-page-info" class="muted num" style="font-size:var(--text-sub);"></span>
                <button type="button" class="btn capsule sm" id="mem-next">Next</button>
              </div>
            </div>
            <div id="mem-graph-wrap" class="graph-canvas mem-graph-canvas">
              <div class="mem-graph-topbar">
                <div class="mem-edge-filters glass seg" id="mem-edge-filters">
                  <button type="button" class="cap-btn active" data-edge="relation">Relations</button>
                  <button type="button" class="cap-btn active" data-edge="supersedes">Supersedes</button>
                  <button type="button" class="cap-btn active" data-edge="evidence">Evidence</button>
                  <button type="button" class="cap-btn" data-edge="shared_tag">Tags</button>
                  <button type="button" class="cap-btn" id="mg-focus-btn" hidden>Focus</button>
                </div>
                <div class="mem-graph-nav">
                  <button type="button" class="btn capsule sm glass" id="mg-back-all" hidden aria-label="Back to all memories">
                    <svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M10 3L5 8l5 5"/><path d="M5 8h8"/></svg>
                    <span>Back to All</span>
                  </button>
                  <button type="button" class="btn capsule sm glass" id="mg-reset" aria-label="Reset graph view and filters">
                    <svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M2.5 8a5.5 5.5 0 1 1 1.6 3.9"/><path d="M2.5 12.5v-3.5H6"/></svg>
                    <span>Reset</span>
                  </button>
                </div>
              </div>
              <div id="mem-graph-mount" class="mem-graph-mount">
                <canvas id="mem-graph-canvas" aria-label="Interactive memory force-directed graph" role="img"></canvas>
              </div>
              <div id="mem-canvas-tip" class="mem-canvas-tip" hidden></div>
              <div class="mem-graph-legend" id="mem-graph-legend" aria-label="Graph legend">
                <span class="mg-leg"><i class="lg-dot active"></i>Active</span>
                <span class="mg-leg"><i class="lg-dot dream"></i>Dream</span>
                <span class="mg-leg"><i class="lg-dot archived"></i>Archived</span>
                <span class="mg-leg"><i class="lg-dot retracted"></i>Retracted</span>
                <span class="mg-leg"><i class="lg-line supersedes"></i>Supersedes</span>
                <span class="mg-leg"><i class="lg-dot evidence"></i>Evidence</span>
              </div>
              <span id="mem-graph-note" class="graph-note"></span>
              <div class="graph-hud glass">
                <button type="button" class="cap-btn" id="mg-physics-toggle" style="padding:0 10px;" aria-label="Pause physics">Pause</button>
                <button type="button" class="cap-btn" id="mg-out" style="padding:0 10px;" aria-label="Zoom out">-</button>
                <span id="mg-pct" class="num muted" style="min-width:40px;text-align:center;font-size:12.5px;">100%</span>
                <button type="button" class="cap-btn" id="mg-in" style="padding:0 10px;" aria-label="Zoom in">+</button>
                <button type="button" class="cap-btn" id="mg-fit" style="padding:0 10px;">Fit</button>
              </div>
            </div>
            <div id="mem-telemetry-wrap" class="mem-scroll-pane" hidden></div>
            <div id="mem-timeline-wrap" class="mem-scroll-pane" hidden></div>
          </div>
          <aside id="mem-inspector" class="inspector-sheet" aria-label="Memory reader"></aside>
        </section>

        <!-- 6. SETTINGS -->
        <section id="space-settings" class="space" role="tabpanel" aria-labelledby="tab-settings" hidden>
          <aside class="side-sheet" aria-label="Settings sections">
            <h2 class="side-title">Settings</h2>
            <div class="side-list" id="set-nav">
              <button type="button" class="side-item active" data-sec="tenants">Tenants &amp; Sources</button>
              <button type="button" class="side-item" data-sec="access">Access &amp; MCP</button>
              <button type="button" class="side-item" data-sec="secrets">Secrets (Keychain)</button>
              <button type="button" class="side-item" data-sec="vars">Variables</button>
              <button type="button" class="side-item" data-sec="xcom">XCom Browser</button>
              <button type="button" class="side-item" data-sec="maint">Maintenance &amp; Health</button>
              <button type="button" class="side-item" data-sec="appearance">Appearance &amp; App</button>
            </div>
          </aside>
          <div class="assets-center">
            <div class="capsule-bar set-top-bar">
              <div id="set-nav-pills" class="capsule-group glass seg set-nav-pills" role="tablist" aria-label="Settings sections"></div>
              <div style="display:flex;align-items:center;gap:8px;min-width:0;justify-content:space-between;width:100%;">
                <button type="button" class="btn capsule sm mobile-toggle" id="set-nav-btn" aria-controls="sheet-panel" hidden>Sections</button>
                <h2 id="set-heading" class="side-title" style="margin:0;">Tenants &amp; Sources</h2>
                <div id="set-actions" style="display:flex;gap:8px;align-items:center;"></div>
              </div>
            </div>
            <div class="table-scroll hug" id="set-body"></div>
          </div>
        </section>
      </main>

      <nav id="bottom-tab-bar" class="bottom-bar glass" role="navigation" aria-label="Mobile navigation">
        <button type="button" class="btab-btn active" id="btab-home" data-space="home" aria-current="page">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 10.5L12 3l9 7.5"/><path d="M5 9.5V20h14V9.5"/></svg>
          <span>Home</span>
        </button>
        <button type="button" class="btab-btn" id="btab-assets" data-space="assets">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/></svg>
          <span>Assets</span>
          <span id="btab-assets-dot" class="btab-dot" hidden aria-hidden="true"></span>
        </button>
        <button type="button" class="btab-btn" id="btab-workbench" data-space="workbench">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 7l5 5-5 5M12 17h7"/></svg>
          <span>SQL</span>
        </button>
        <button type="button" class="btab-btn" id="btab-pipelines" data-space="pipelines">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="6" cy="6" r="2.2"/><circle cx="18" cy="6" r="2.2"/><circle cx="18" cy="18" r="2.2"/><path d="M8.2 6h7.6M6 8.2v6.3a3.5 3.5 0 0 0 3.5 3.5h6.3"/></svg>
          <span>Pipelines</span>
          <span id="btab-pipe-dot" class="btab-dot" hidden aria-hidden="true"></span>
        </button>
        <button type="button" class="btab-btn" id="btab-more" data-space="more" aria-expanded="false" aria-controls="sheet-panel">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="5" cy="12" r="1.5"/><circle cx="12" cy="12" r="1.5"/><circle cx="19" cy="12" r="1.5"/></svg>
          <span>More</span>
        </button>
      </nav>
    </div>

    <!-- Reusable Mobile/Tablet Slide-Up Bottom Sheet -->
    <div id="sheet-bg" class="sheet-backdrop" hidden>
      <div id="sheet-panel" class="bottom-sheet glass-strong" role="dialog" aria-modal="true" aria-labelledby="sheet-title">
        <div id="sheet-handle-wrap" class="sheet-handle-wrap" aria-hidden="true">
          <div id="sheet-handle" class="sheet-handle"></div>
        </div>
        <div class="insp-top sheet-head">
          <div id="sheet-title" class="sheet-title">Details</div>
          <button type="button" id="sheet-close" class="btn capsule sm">Close</button>
        </div>
        <div id="sheet-body" class="sheet-body"></div>
      </div>
    </div>

    <!-- Mobile More Navigation Sheet Hook -->
    <div id="more-sheet" class="more-sheet" role="menu" aria-label="More navigation" hidden></div>

    <!-- Offline Indicator Banner -->
    <div id="offline-banner" class="offline-banner glass-strong" role="status" aria-live="polite" hidden>Offline — showing cached data where available.</div>

    <!-- Service Worker Update Banner -->
    <div id="sw-update-banner" class="sw-banner glass-strong" role="status" aria-live="polite" hidden>
      <span>A new version of Arisoo is ready.</span>
      <div style="display:flex;align-items:center;gap:6px;">
        <button type="button" id="sw-update-btn" class="btn capsule prominent sm">Update</button>
        <button type="button" id="sw-dismiss-btn" class="btn capsule sm">Later</button>
      </div>
    </div>

    <!-- Full-Width Searchable Run Log Viewer -->
    <div id="log-viewer-bg" class="log-viewer-backdrop" hidden>
      <div class="log-viewer-pane" role="dialog" aria-modal="true" aria-labelledby="lv-title">
        <header class="lv-head">
          <div class="lv-title-group">
            <span id="lv-title" class="lv-title mono">Run Logs</span>
            <span id="lv-run-id" class="lv-run-id mono dim"></span>
            <span id="lv-status-slot"></span>
            <span id="lv-live-meta" class="run-live-meta" hidden><span class="live-dot run"></span><span>Live</span><span id="lv-elapsed" class="mono">0s</span></span>
          </div>
          <div class="lv-head-actions">
            <button type="button" class="btn capsule sm" id="lv-copy">Copy</button>
            <button type="button" class="btn capsule sm" id="lv-download">Download .log</button>
            <button type="button" class="btn capsule sm" id="lv-close">Close</button>
          </div>
        </header>
        <div class="lv-toolbar">
          <div class="capsule-group seg lv-streams" id="lv-streams" role="group" aria-label="Log stream filter">
            <button type="button" class="cap-btn active" data-stream="all">All</button>
            <button type="button" class="cap-btn" data-stream="stdout">stdout</button>
            <button type="button" class="cap-btn" data-stream="stderr">stderr</button>
          </div>
          <div class="lv-search-wrap">
            <input type="search" id="lv-search" class="side-search lv-search" placeholder="Search logs..." aria-label="Search log lines">
            <span id="lv-match-count" class="lv-match-count num muted"></span>
            <button type="button" class="btn ghost sm" id="lv-prev" aria-label="Previous match" disabled>
              <svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 10l4-4 4 4"/></svg>
            </button>
            <button type="button" class="btn ghost sm" id="lv-next" aria-label="Next match" disabled>
              <svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 6l4 4 4-4"/></svg>
            </button>
          </div>
          <div class="lv-toggles">
            <button type="button" class="btn capsule sm" id="lv-wrap" aria-pressed="true">Wrap</button>
            <button type="button" class="btn capsule sm" id="lv-autoscroll" aria-pressed="true">Auto-scroll</button>
          </div>
        </div>
        <div id="lv-body" class="lv-body" role="log" aria-live="off"></div>
      </div>
    </div>

    <!-- Drawer -->
    <div id="drawer-bg" class="backdrop end" hidden>
      <div class="drawer-sheet glass-strong" role="dialog" aria-modal="true" aria-labelledby="drawer-title">
        <div class="insp-top">
          <div id="drawer-title" class="insp-name">Details</div>
          <button type="button" id="drawer-close" class="btn capsule sm">Close</button>
        </div>
        <div id="drawer-body"></div>
      </div>
    </div>

    <!-- Floating Liquid Glass Command Palette -->
    <div id="cmd-bg" class="backdrop" hidden>
      <div class="cmd-sheet glass-strong" role="dialog" aria-modal="true" aria-label="Quick jump">
        <div class="cmd-top">
          <input type="text" id="cmd-input" class="cmd-input" placeholder="Jump to domain, asset, metric, pipeline, or action..." autocomplete="off">
          <span class="kbd">ESC</span>
        </div>
        <div id="cmd-list" class="cmd-list"></div>
      </div>
    </div>

    <div id="tooltip" class="tooltip glass-strong" hidden></div>
    <div id="toast" class="toast glass-strong" hidden role="status"></div>

    <script>
    %SCRIPT%
    </script>
    </body>
    </html>
    """#
}
