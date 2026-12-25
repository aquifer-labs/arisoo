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
    <link rel="icon" type="image/png" sizes="192x192" href="/icon-192.png">
    <style>
    %STYLES%
    </style>
    </head>
    <body>
    <div class="app">
      <!-- Slim Discord-style Floating Liquid Glass Left Icon Rail -->
      <aside class="rail glass" aria-label="Primary navigation">
        <div class="rail-brand" title="Arisoo · %PROJECT_NAME%">
          <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" fill="none" role="img" aria-label="Arisoo logo"><defs><linearGradient id="ar-tile" x1="8" y1="6" x2="56" y2="58" gradientUnits="userSpaceOnUse"><stop offset="0%" stop-color="#FDFDFE"/><stop offset="100%" stop-color="#ECEEF3"/></linearGradient><linearGradient id="ar-arch" x1="32" y1="16" x2="32" y2="36" gradientUnits="userSpaceOnUse"><stop offset="0%" stop-color="#7C6BF5"/><stop offset="100%" stop-color="#5B5BD6"/></linearGradient><linearGradient id="ar-wave" x1="23" y1="27" x2="41" y2="33" gradientUnits="userSpaceOnUse"><stop offset="0%" stop-color="#AEB6C4"/><stop offset="50%" stop-color="#929BAA"/><stop offset="100%" stop-color="#747E8E"/></linearGradient><radialGradient id="ar-orb" cx="35%" cy="30%" r="72%"><stop offset="0%" stop-color="#D4D9E2"/><stop offset="60%" stop-color="#98A0AD"/><stop offset="100%" stop-color="#6F7785"/></radialGradient></defs><rect x="6" y="6" width="52" height="52" rx="12" fill="url(#ar-tile)" stroke="#DCE0E8" stroke-width="0.75"/><path d="M 23.60 30.40 C 27.00 28.10 29.70 28.10 32.00 30.40 C 34.30 32.70 37.00 32.70 40.40 30.40" stroke="url(#ar-wave)" stroke-width="3.25" stroke-linecap="round"/><path d="M 22.00 33.40 L 28.852 21.053 A 3.60 3.60 0 0 1 35.148 21.053 L 42.00 33.40" stroke="url(#ar-arch)" stroke-width="5.15" stroke-linecap="round" stroke-linejoin="round"/><circle cx="20.5" cy="43.1" r="2.75" fill="url(#ar-orb)"/><circle cx="32.0" cy="43.1" r="2.75" fill="url(#ar-orb)"/><circle cx="43.5" cy="43.1" r="2.75" fill="url(#ar-orb)"/></svg>
        </div>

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
          <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="28" height="28" fill="none" role="img" aria-label="Arisoo logo"><defs><linearGradient id="am-tile" x1="8" y1="6" x2="56" y2="58" gradientUnits="userSpaceOnUse"><stop offset="0%" stop-color="#FDFDFE"/><stop offset="100%" stop-color="#ECEEF3"/></linearGradient><linearGradient id="am-arch" x1="32" y1="16" x2="32" y2="36" gradientUnits="userSpaceOnUse"><stop offset="0%" stop-color="#7C6BF5"/><stop offset="100%" stop-color="#5B5BD6"/></linearGradient><linearGradient id="am-wave" x1="23" y1="27" x2="41" y2="33" gradientUnits="userSpaceOnUse"><stop offset="0%" stop-color="#AEB6C4"/><stop offset="50%" stop-color="#929BAA"/><stop offset="100%" stop-color="#747E8E"/></linearGradient><radialGradient id="am-orb" cx="35%" cy="30%" r="72%"><stop offset="0%" stop-color="#D4D9E2"/><stop offset="60%" stop-color="#98A0AD"/><stop offset="100%" stop-color="#6F7785"/></radialGradient></defs><rect x="6" y="6" width="52" height="52" rx="12" fill="url(#am-tile)" stroke="#DCE0E8" stroke-width="0.75"/><path d="M 23.60 30.40 C 27.00 28.10 29.70 28.10 32.00 30.40 C 34.30 32.70 37.00 32.70 40.40 30.40" stroke="url(#am-wave)" stroke-width="3.25" stroke-linecap="round"/><path d="M 22.00 33.40 L 28.852 21.053 A 3.60 3.60 0 0 1 35.148 21.053 L 42.00 33.40" stroke="url(#am-arch)" stroke-width="5.15" stroke-linecap="round" stroke-linejoin="round"/><circle cx="20.5" cy="43.1" r="2.75" fill="url(#am-orb)"/><circle cx="32.0" cy="43.1" r="2.75" fill="url(#am-orb)"/><circle cx="43.5" cy="43.1" r="2.75" fill="url(#am-orb)"/></svg>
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
            <input type="search" id="asset-dom-search" class="side-search" placeholder="Search domains...">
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
            <input type="search" id="wb-cat-search" class="side-search" placeholder="Search schemas...">
            <div class="side-list" id="wb-cat-tree"></div>
          </aside>

          <div class="wb-main">
            <div class="wb-editor-card">
              <div class="wb-top">
                <div class="wb-tabs" id="wb-tabs"></div>
                <div class="wb-actions">
                  <button type="button" class="btn capsule sm mobile-toggle" id="wb-schemas-btn" aria-controls="sheet-panel">Schemas</button>
                  <button type="button" class="btn capsule prominent sm" id="wb-run" title="Execute query (Cmd+Enter)">Run Query</button>
                  <button type="button" class="btn capsule sm" id="wb-format" title="Format &amp; compile diff (Cmd+Shift+F)">Format</button>
                  <button type="button" class="btn capsule sm" id="wb-explain">Explain</button>
                  <button type="button" class="btn capsule sm" id="wb-analyze">Analyze</button>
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
          <div class="assets-center">
            <div class="capsule-bar">
              <div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;">
                <div class="capsule-group glass seg" id="pipe-mode" role="group" aria-label="Display mode">
                  <button type="button" class="cap-btn active" data-mode="cells">Status Cells</button>
                  <button type="button" class="cap-btn" data-mode="bars">Duration Bars</button>
                </div>
                <div id="pipe-pool-lb"></div>
                <input type="search" id="pipe-search" class="side-search" style="width:200px;border-radius:999px;" placeholder="Filter pipelines...">
              </div>
              <div style="display:flex;align-items:center;gap:8px;">
                <button type="button" class="btn capsule sm mobile-toggle" id="pipe-inspector-btn" aria-controls="sheet-panel">Inspector</button>
                <button type="button" class="btn capsule prominent sm" id="pipe-run-all">Run All</button>
              </div>
            </div>
            <div class="table-scroll" id="pipe-matrix"></div>
          </div>
          <aside id="pipe-inspector" class="inspector-sheet" aria-label="Run inspector"></aside>
        </section>

        <!-- 5. MEMORY (Faceted Search + List & Interactive Relationship Graph + Markdown Reader) -->
        <section id="space-memory" class="space" role="tabpanel" aria-labelledby="tab-memory" hidden>
          <aside class="side-sheet" aria-label="Memory filters">
            <div style="display:flex;align-items:center;justify-content:space-between;">
              <h2 class="side-title">Memory</h2>
              <button type="button" id="mem-clear-filters" class="btn ghost sm" hidden>Reset</button>
            </div>
            <div class="mem-search-wrap">
              <input type="search" id="mem-search" class="side-search" placeholder="Search memories...">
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
              <div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;">
                <div class="capsule-group glass seg" id="mem-view-mode" role="group" aria-label="Memory view">
                  <button type="button" class="cap-btn active" data-view="list">List</button>
                  <button type="button" class="cap-btn" data-view="graph">Graph</button>
                </div>
                <div class="capsule-group glass seg" id="mem-filter" role="group" aria-label="Memory state">
                  <button type="button" class="cap-btn active" data-state="active">Active</button>
                  <button type="button" class="cap-btn" data-state="archived">Archived</button>
                  <button type="button" class="cap-btn" data-state="all">All</button>
                </div>
                <div id="mem-sort-lb"></div>
              </div>
              <div style="display:flex;align-items:center;gap:8px;">
                <button type="button" class="btn capsule sm mobile-toggle" id="mem-filters-btn" aria-controls="sheet-panel">Filters</button>
                <button type="button" class="btn capsule sm mobile-toggle" id="mem-reader-btn" aria-controls="sheet-panel">Reader</button>
                <span id="mem-count" class="muted num" style="font-size:var(--text-sub);"></span>
                <button type="button" class="btn capsule prominent sm" id="mem-new-btn">+ New Memory</button>
              </div>
            </div>
            <div id="mem-lock-bar" class="mem-lock-bar" hidden></div>
            <div id="mem-list-wrap" class="mem-list-wrap">
              <div class="mem-cards" id="mem-list"></div>
              <div class="mem-pager" id="mem-pager" hidden>
                <button type="button" class="btn capsule sm" id="mem-prev">Prev</button>
                <span id="mem-page-info" class="muted num" style="font-size:var(--text-sub);"></span>
                <button type="button" class="btn capsule sm" id="mem-next">Next</button>
              </div>
            </div>
            <div id="mem-graph-wrap" class="graph-canvas" hidden>
              <div class="mem-edge-filters glass seg" id="mem-edge-filters">
                <button type="button" class="cap-btn active" data-edge="relation">Relations</button>
                <button type="button" class="cap-btn active" data-edge="supersedes">Revisions</button>
                <button type="button" class="cap-btn active" data-edge="evidence">Evidence</button>
                <button type="button" class="cap-btn" data-edge="shared_tag">Shared Tags</button>
                <button type="button" class="cap-btn active" data-edge="clusters">Clusters</button>
                <button type="button" class="cap-btn" id="mg-focus-btn" hidden>Focus 1-hop</button>
              </div>
              <div id="mem-graph-mount"></div>
              <span id="mem-graph-note" class="graph-note"></span>
              <div class="graph-hud glass">
                <button type="button" class="cap-btn" id="mg-out" style="padding:0 10px;" aria-label="Zoom out">-</button>
                <span id="mg-pct" class="num muted" style="min-width:40px;text-align:center;font-size:12.5px;">100%</span>
                <button type="button" class="cap-btn" id="mg-in" style="padding:0 10px;" aria-label="Zoom in">+</button>
                <button type="button" class="cap-btn" id="mg-fit" style="padding:0 10px;">Fit</button>
              </div>
            </div>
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
