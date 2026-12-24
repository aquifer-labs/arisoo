enum EmbeddedUIStyles {
  static let css = #"""
    [hidden] { display: none !important; }

    :root {
      color-scheme: light;
      --bg: #FFFFFF;
      --bg-subtle: #F5F5F7;
      --bg-active: #ECEEF2;
      --bg-code: #F8F9FB;
      --line: #D8DCE0;
      --line-strong: #B8BEC6;
      --ink: #111111;
      --ink-2: #575B5F;
      --ink-3: #62686E;
      --accent: #5B42D6;
      --accent-fill: #5B42D6;
      --accent-hover: #4A32BF;
      --accent-soft: rgba(91, 66, 214, 0.08);
      --accent-line: rgba(91, 66, 214, 0.36);
      --ok: #166534;
      --ok-mark: #16A34A;
      --ok-soft: rgba(22, 163, 74, 0.09);
      --warn: #92400E;
      --warn-mark: #D97706;
      --warn-soft: rgba(217, 119, 6, 0.09);
      --err: #9F1239;
      --err-mark: #DC2626;
      --err-soft: rgba(220, 38, 38, 0.09);
      --run: #075985;
      --run-mark: #0284C7;
      --run-soft: rgba(2, 132, 199, 0.09);
      --skip: #575B5F;
      --skip-mark: #94A3B8;
      --conduit: #C5CBD3;
      --conduit-hot: #5B42D6;
      --halo: #FFFFFF;
      --shadow-pop: 0 12px 32px rgba(17, 17, 17, 0.12);
      --font-sans: -apple-system, BlinkMacSystemFont, "SF Pro Text", "SF Pro Display", system-ui, sans-serif;
      --font-mono: "SF Mono", ui-monospace, Menlo, monospace;
      --text-title: 18px;
      --text-base: 13.5px;
      --text-sub: 13px;
      --rail-w: 204px;
      --rail-cw: 52px;
      --head-h: 50px;
      --ease: cubic-bezier(0.22, 1, 0.36, 1);
    }

    :root[data-theme="dark"] {
      color-scheme: dark;
      --bg: #0B0D11;
      --bg-subtle: #13161C;
      --bg-active: #1B1F28;
      --bg-code: #0F1218;
      --line: #232732;
      --line-strong: #363C4C;
      --ink: #F2F4F8;
      --ink-2: #9DA5B4;
      --ink-3: #838C9E;
      --accent: #A799FF;
      --accent-fill: #6B55E0;
      --accent-hover: #5E48D1;
      --accent-soft: rgba(167, 153, 255, 0.12);
      --accent-line: rgba(167, 153, 255, 0.40);
      --ok: #4ADE80;
      --ok-mark: #22C55E;
      --ok-soft: rgba(34, 197, 94, 0.12);
      --warn: #FBBF24;
      --warn-mark: #F59E0B;
      --warn-soft: rgba(245, 158, 11, 0.12);
      --err: #FB7185;
      --err-mark: #F43F5E;
      --err-soft: rgba(244, 63, 94, 0.14);
      --run: #38BDF8;
      --run-mark: #38BDF8;
      --run-soft: rgba(56, 189, 248, 0.12);
      --skip: #9DA5B4;
      --skip-mark: #4B5563;
      --conduit: #313849;
      --conduit-hot: #A799FF;
      --halo: #0B0D11;
      --shadow-pop: 0 18px 48px rgba(0, 0, 0, 0.56);
    }

    *, *::before, *::after { box-sizing: border-box; }
    html, body { height: 100%; margin: 0; padding: 0; }
    body {
      font-family: var(--font-sans);
      font-size: var(--text-base);
      line-height: 1.45;
      color: var(--ink);
      background: var(--bg);
      -webkit-font-smoothing: antialiased;
      overflow-x: hidden;
    }
    button, input, textarea { font: inherit; color: inherit; }
    button { cursor: pointer; }
    :focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
    .mono { font-family: var(--font-mono); }
    .num { font-variant-numeric: tabular-nums; }
    .muted { color: var(--ink-2); }
    .dim { color: var(--ink-3); }
    .err-text { color: var(--err); }

    /* Shell */
    .shell {
      display: flex;
      flex-direction: column;
      min-height: 100vh;
      width: 100%;
    }
    .topbar {
      position: sticky;
      top: 0;
      z-index: 40;
      height: var(--head-h);
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      padding: 0 16px;
      background: var(--bg);
      border-bottom: 1px solid var(--line);
    }
    .brand-group {
      display: flex;
      align-items: center;
      gap: 10px;
      min-width: 0;
      white-space: nowrap;
    }
    .brand-mark { width: 22px; height: 22px; flex: 0 0 auto; }
    .brand-word {
      font-size: 15px;
      font-weight: 700;
      letter-spacing: -0.02em;
      color: var(--ink);
    }
    .brand-sep { color: var(--line-strong); }
    .brand-project {
      margin: 0;
      font-size: var(--text-base);
      font-weight: 500;
      color: var(--ink-2);
      overflow: hidden;
      text-overflow: ellipsis;
    }
    .crumb-text {
      font-size: var(--text-sub);
      color: var(--ink-3);
      overflow: hidden;
      text-overflow: ellipsis;
    }
    .topbar-actions {
      display: flex;
      align-items: center;
      gap: 8px;
      flex-shrink: 0;
    }
    .status-inline {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      font-size: var(--text-sub);
      color: var(--ok);
      padding: 0 6px;
      white-space: nowrap;
    }
    .status-inline.err { color: var(--err); }
    .status-inline.warn { color: var(--warn); }
    .status-dot {
      width: 7px;
      height: 7px;
      border-radius: 50%;
      background: currentColor;
      flex: 0 0 auto;
    }
    .meta-inline {
      font-size: var(--text-sub);
      color: var(--ink-3);
      white-space: nowrap;
    }
    .kbd {
      font-family: var(--font-mono);
      font-size: 12px;
      padding: 1px 5px;
      border: 1px solid var(--line);
      border-radius: 4px;
      color: var(--ink-2);
      background: var(--bg-subtle);
    }

    /* Body & Rail */
    .body-frame {
      display: flex;
      flex-direction: column;
      flex: 1 1 auto;
      min-width: 0;
    }
    .rail {
      display: flex;
      flex-direction: row;
      align-items: center;
      gap: 4px;
      padding: 6px 12px;
      background: var(--bg-subtle);
      border-bottom: 1px solid var(--line);
      overflow-x: auto;
      flex-shrink: 0;
    }
    .rail-nav {
      display: flex;
      flex-direction: row;
      gap: 2px;
      flex: 1 1 auto;
    }
    .rail-tab {
      display: flex;
      align-items: center;
      gap: 8px;
      padding: 6px 10px;
      border: 1px solid transparent;
      border-radius: 6px;
      background: transparent;
      color: var(--ink-2);
      font-size: var(--text-base);
      font-weight: 500;
      white-space: nowrap;
      min-height: 32px;
      transition: background-color 140ms var(--ease), color 140ms var(--ease);
    }
    .rail-tab:hover {
      color: var(--ink);
      background: var(--bg-active);
    }
    .rail-tab[aria-selected="true"] {
      color: var(--accent);
      background: var(--accent-soft);
      font-weight: 600;
    }
    .rail-tab svg { width: 16px; height: 16px; flex: 0 0 auto; }
    .rail-count {
      margin-left: auto;
      font-size: var(--text-sub);
      font-variant-numeric: tabular-nums;
      color: var(--ink-3);
    }
    .rail-tab[aria-selected="true"] .rail-count { color: var(--accent); }
    .rail-count.warn { color: var(--warn); font-weight: 600; }
    .rail-count.err { color: var(--err); font-weight: 600; }
    .rail-foot { display: none; }

    @media (min-width: 820px) {
      .body-frame {
        display: grid;
        grid-template-columns: var(--rail-w) minmax(0, 1fr);
        min-height: calc(100vh - var(--head-h));
      }
      .body-frame.collapsed {
        grid-template-columns: var(--rail-cw) minmax(0, 1fr);
      }
      .rail {
        position: sticky;
        top: var(--head-h);
        height: calc(100vh - var(--head-h));
        flex-direction: column;
        align-items: stretch;
        padding: 12px 8px;
        border-bottom: 0;
        border-right: 1px solid var(--line);
        overflow-y: auto;
        overflow-x: hidden;
      }
      .rail-nav {
        flex-direction: column;
        gap: 2px;
      }
      .rail-foot {
        display: flex;
        padding-top: 10px;
        border-top: 1px solid var(--line);
        margin-top: auto;
      }
      .body-frame.collapsed .rail-label,
      .body-frame.collapsed .rail-count,
      .body-frame.collapsed .rail-collapse-text { display: none; }
      .body-frame.collapsed .rail-tab {
        justify-content: center;
        padding: 7px 0;
      }
      .body-frame.collapsed .rail-collapse-btn {
        justify-content: center;
        padding: 6px 0;
      }
    }

    main { width: 100%; max-width: none; }
    .workspace {
      min-width: 0;
      width: 100%;
      max-width: none;
      display: flex;
      flex-direction: column;
    }
    .panel {
      width: 100%;
      min-width: 0;
      flex: 1 1 auto;
    }
    .panel-pad {
      padding: 18px 24px 28px;
    }

    /* Buttons & Inputs */
    .btn {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      gap: 6px;
      min-height: 30px;
      padding: 4px 10px;
      border: 1px solid var(--line);
      border-radius: 6px;
      background: var(--bg);
      color: var(--ink);
      font-size: var(--text-sub);
      font-weight: 500;
      white-space: nowrap;
      transition: background-color 140ms var(--ease), border-color 140ms var(--ease), color 140ms var(--ease);
    }
    .btn:hover { background: var(--bg-subtle); border-color: var(--line-strong); }
    .btn:active { background: var(--bg-active); }
    .btn:disabled { opacity: 0.45; cursor: not-allowed; }
    .btn.primary {
      background: var(--accent-fill);
      border-color: var(--accent-fill);
      color: #FFFFFF;
    }
    .btn.primary:hover { background: var(--accent-hover); border-color: var(--accent-hover); }
    .btn.danger {
      color: var(--err);
      border-color: var(--err-soft);
      background: var(--err-soft);
    }
    .btn.danger:hover { border-color: var(--err); }
    .btn.ghost {
      background: transparent;
      border-color: transparent;
      color: var(--ink-2);
    }
    .btn.ghost:hover { background: var(--bg-subtle); color: var(--ink); }
    .btn.subtle {
      background: var(--bg-subtle);
      border-color: var(--line);
    }
    .btn.active {
      background: var(--accent-soft);
      border-color: var(--accent-line);
      color: var(--accent);
    }
    .btn.sm { min-height: 26px; padding: 2px 8px; }
    .btn.inline-act { padding-left: 0; padding-right: 4px; }

    .input {
      min-height: 30px;
      padding: 4px 10px;
      border: 1px solid var(--line);
      border-radius: 6px;
      background: var(--bg);
      color: var(--ink);
      font-size: var(--text-sub);
      outline: none;
      transition: border-color 140ms var(--ease), box-shadow 140ms var(--ease);
    }
    .input:hover { border-color: var(--line-strong); }
    .input:focus {
      border-color: var(--accent);
      box-shadow: 0 0 0 3px var(--accent-soft);
    }
    .field {
      display: flex;
      flex-direction: column;
      gap: 4px;
      font-size: var(--text-sub);
      color: var(--ink-2);
    }

    /* Segmented controls */
    .seg {
      display: inline-flex;
      align-items: center;
      padding: 2px;
      gap: 2px;
      background: var(--bg-subtle);
      border: 1px solid var(--line);
      border-radius: 6px;
    }
    .seg button {
      border: 0;
      background: transparent;
      color: var(--ink-2);
      font-size: var(--text-sub);
      font-weight: 500;
      padding: 3px 10px;
      border-radius: 4px;
      min-height: 24px;
      white-space: nowrap;
      transition: background-color 140ms var(--ease), color 140ms var(--ease);
    }
    .seg button:hover { color: var(--ink); }
    .seg button.active {
      background: var(--bg);
      color: var(--ink);
      font-weight: 600;
      box-shadow: 0 1px 2px rgba(17, 17, 17, 0.08);
    }

    /* Custom accessible listbox */
    .listbox-wrap { position: relative; display: inline-block; }
    .listbox-btn {
      display: inline-flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      min-height: 30px;
      padding: 4px 10px;
      border: 1px solid var(--line);
      border-radius: 6px;
      background: var(--bg);
      color: var(--ink);
      font-size: var(--text-sub);
      font-weight: 500;
      white-space: nowrap;
      transition: border-color 140ms var(--ease), background-color 140ms var(--ease);
    }
    .listbox-btn:hover { border-color: var(--line-strong); background: var(--bg-subtle); }
    .listbox-btn svg { width: 14px; height: 14px; color: var(--ink-2); flex: 0 0 auto; }
    .listbox-menu {
      position: absolute;
      top: calc(100% + 4px);
      right: 0;
      min-width: 100%;
      max-height: 260px;
      overflow-y: auto;
      background: var(--bg);
      border: 1px solid var(--line-strong);
      border-radius: 8px;
      padding: 4px;
      z-index: 60;
      box-shadow: var(--shadow-pop);
    }
    .listbox-opt {
      display: flex;
      align-items: center;
      justify-content: space-between;
      width: 100%;
      text-align: left;
      border: 0;
      background: transparent;
      padding: 6px 10px;
      border-radius: 5px;
      font-size: var(--text-sub);
      color: var(--ink);
      white-space: nowrap;
    }
    .listbox-opt:hover, .listbox-opt.focused { background: var(--bg-subtle); }
    .listbox-opt[aria-selected="true"] {
      color: var(--accent);
      font-weight: 600;
      background: var(--accent-soft);
    }

    /* Section headers */
    .sec-head {
      display: flex;
      align-items: center;
      justify-content: space-between;
      flex-wrap: wrap;
      gap: 12px;
      margin-bottom: 12px;
    }
    .sec-head h2 {
      margin: 0;
      font-size: var(--text-title);
      font-weight: 650;
      letter-spacing: -0.02em;
      color: var(--ink);
    }
    .sec-subhead {
      margin: 18px 0 8px;
      font-size: var(--text-base);
      font-weight: 650;
      color: var(--ink);
    }
    .toolbar {
      display: flex;
      align-items: center;
      flex-wrap: wrap;
      gap: 8px;
    }

    /* Overview */
    .hero-stat-band {
      display: flex;
      align-items: flex-end;
      justify-content: space-between;
      flex-wrap: wrap;
      gap: 20px;
      padding-bottom: 14px;
      border-bottom: 1px solid var(--line);
    }
    .lead-metric {
      display: flex;
      flex-direction: column;
      gap: 4px;
    }
    .lead-num {
      font-size: 38px;
      font-weight: 700;
      line-height: 1;
      letter-spacing: -0.035em;
      font-variant-numeric: tabular-nums;
      color: var(--ink);
    }
    .lead-summary {
      margin: 0;
      font-size: var(--text-base);
      color: var(--ink-2);
      max-width: 60ch;
    }
    .inline-metrics {
      display: flex;
      align-items: stretch;
      flex-wrap: wrap;
      gap: 0;
    }
    .inline-stat {
      display: flex;
      flex-direction: column;
      gap: 2px;
      padding: 0 20px;
      border-left: 1px solid var(--line);
    }
    .inline-stat:first-child { border-left: 0; padding-left: 0; }
    .inline-stat-val {
      font-size: 18px;
      font-weight: 650;
      letter-spacing: -0.02em;
      font-variant-numeric: tabular-nums;
      color: var(--ink);
    }
    .inline-stat-val.warn { color: var(--warn); }
    .inline-stat-val.err { color: var(--err); }
    .inline-stat-lbl { font-size: var(--text-sub); color: var(--ink-2); }

    /* Freshness strip */
    .fresh-strip {
      display: flex;
      align-items: center;
      justify-content: space-between;
      flex-wrap: nowrap;
      gap: 16px;
      padding: 10px 0;
      border-bottom: 1px solid var(--line);
      margin-bottom: 18px;
    }
    .fresh-items {
      display: flex;
      align-items: center;
      flex-wrap: wrap;
      gap: 6px 16px;
      font-size: var(--text-sub);
      min-width: 0;
    }
    .fresh-actions {
      display: flex;
      align-items: center;
      gap: 8px;
      flex-shrink: 0;
    }
    @media (max-width: 980px) {
      .fresh-strip { flex-wrap: wrap; }
    }
    .fresh-link {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      border: 0;
      background: transparent;
      padding: 2px 0;
      color: var(--ink-2);
      font-size: var(--text-sub);
    }
    .fresh-link:hover { color: var(--ink); }
    .fresh-link.stale { color: var(--warn); font-weight: 600; }

    /* Run Matrix */
    .matrix-wrap {
      width: 100%;
      overflow-x: auto;
      border-top: 1px solid var(--line);
      border-bottom: 1px solid var(--line);
      margin-bottom: 20px;
    }
    .matrix-table {
      width: 100%;
      border-collapse: collapse;
      min-width: 760px;
    }
    .matrix-table th, .matrix-table td {
      padding: 5px 8px;
      text-align: left;
      border-bottom: 1px solid var(--line);
      vertical-align: middle;
    }
    .matrix-table tbody tr:last-child td { border-bottom: 0; }
    .matrix-table th {
      font-size: var(--text-sub);
      font-weight: 500;
      color: var(--ink-3);
      background: var(--bg-subtle);
      white-space: nowrap;
    }
    .matrix-table th.slot-th {
      text-align: center;
      padding: 6px 2px;
      font-variant-numeric: tabular-nums;
      width: 28px;
    }
    .matrix-row:hover { background: var(--bg-subtle); }
    .matrix-dag-cell { min-width: 210px; }
    .matrix-dag-btn {
      border: 0;
      background: transparent;
      padding: 0;
      font-family: var(--font-mono);
      font-size: var(--text-sub);
      font-weight: 500;
      color: var(--ink);
      text-align: left;
    }
    .matrix-dag-btn:hover { color: var(--accent); }
    .matrix-cell { text-align: center; padding: 6px 2px !important; }
    .m-dot {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      width: 14px;
      height: 14px;
      border: 0;
      padding: 0;
      border-radius: 3px;
      background: var(--line);
      vertical-align: middle;
      transition: transform 120ms var(--ease);
    }
    .m-dot:hover { transform: scale(1.28); }
    .m-dot.ok { background: var(--ok-mark); }
    .m-dot.err { background: var(--err-mark); }
    .m-dot.run { background: var(--run-mark); }
    .m-dot.warn { background: var(--warn-mark); }
    .m-dot.skip { background: var(--line); }
    .m-dot.sel { outline: 2px solid var(--accent); outline-offset: 2px; }
    .matrix-bars { display: flex; align-items: flex-end; gap: 3px; height: 18px; justify-content: center; }
    .m-bar {
      width: 12px;
      border: 0;
      padding: 0;
      border-radius: 2px;
      background: var(--ok-mark);
      min-height: 4px;
    }
    .m-bar.err { background: var(--err-mark); }
    .m-bar.run { background: var(--run-mark); }
    .m-bar.skip { background: var(--line); }
    .m-bar.sel { outline: 2px solid var(--accent); outline-offset: 1px; }

    /* Hairline Data Tables */
    .data-table-wrap {
      width: 100%;
      overflow-x: auto;
      border-top: 1px solid var(--line);
      border-bottom: 1px solid var(--line);
    }
    table.dt {
      width: 100%;
      border-collapse: collapse;
      font-variant-numeric: tabular-nums;
    }
    table.dt th, table.dt td {
      padding: 8px 12px;
      text-align: left;
      border-bottom: 1px solid var(--line);
      vertical-align: middle;
    }
    table.dt tbody tr:last-child td { border-bottom: 0; }
    table.dt th {
      font-size: var(--text-sub);
      font-weight: 500;
      color: var(--ink-2);
      background: var(--bg-subtle);
      white-space: nowrap;
    }
    table.dt th.sortable { cursor: pointer; user-select: none; }
    table.dt th.sortable:hover { color: var(--ink); }
    table.dt tr.click { cursor: pointer; }
    table.dt tbody tr:hover { background: var(--bg-subtle); }
    table.dt tbody tr.sel-row { background: var(--accent-soft); }
    .st-text {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      font-size: var(--text-sub);
      font-weight: 500;
      white-space: nowrap;
    }
    .st-text.ok { color: var(--ok); }
    .st-text.err { color: var(--err); }
    .st-text.warn { color: var(--warn); }
    .st-text.run { color: var(--run); }
    .st-text.skip { color: var(--ink-2); }
    .null-val { color: var(--ink-3); font-style: italic; }

    /* Tooltip */
    .tooltip {
      position: fixed;
      z-index: 90;
      pointer-events: none;
      padding: 8px 10px;
      background: var(--bg);
      border: 1px solid var(--line-strong);
      border-radius: 6px;
      font-size: var(--text-sub);
      color: var(--ink);
      box-shadow: var(--shadow-pop);
      white-space: nowrap;
    }

    /* Lineage */
    .lineage-bar {
      display: flex;
      align-items: center;
      justify-content: space-between;
      flex-wrap: wrap;
      gap: 10px;
      padding: 10px 20px;
      border-bottom: 1px solid var(--line);
      background: var(--bg);
    }
    .lineage-stage {
      display: grid;
      grid-template-columns: minmax(0, 1fr);
      height: calc(100vh - var(--head-h) - 52px);
      min-height: 540px;
    }
    .lineage-stage.has-inspector {
      grid-template-columns: minmax(0, 1fr) 320px;
    }
    .lineage-canvas-wrap {
      position: relative;
      overflow: hidden;
      background: var(--bg);
      cursor: grab;
      height: 100%;
      min-height: 540px;
    }
    .lineage-canvas-wrap.panning { cursor: grabbing; }
    .lineage-canvas-wrap svg {
      position: absolute;
      top: 0;
      left: 0;
      display: block;
      transform-origin: 0 0;
    }
    .lineage-status-bar {
      position: absolute;
      bottom: 12px;
      left: 20px;
      font-size: var(--text-sub);
      color: var(--ink-2);
      background: var(--bg);
      padding: 3px 8px;
      border: 1px solid var(--line);
      border-radius: 5px;
    }
    .dag-col-label {
      fill: var(--ink-2);
      font-family: var(--font-sans);
      font-size: 13px;
      font-weight: 600;
    }
    .dag-col-count {
      fill: var(--ink-3);
      font-family: var(--font-sans);
      font-size: 13px;
      font-variant-numeric: tabular-nums;
    }
    .dag-col-line { stroke: var(--line); stroke-width: 1; }
    .dag-edge {
      fill: none;
      stroke: var(--conduit);
      stroke-linecap: round;
      transition: stroke 160ms var(--ease), opacity 160ms var(--ease);
    }
    .dag-edge.hot { stroke: var(--conduit-hot); }
    .dag-edge.dim { opacity: 0.22; }
    .dag-node { cursor: pointer; }
    .dag-node rect.node-box {
      fill: var(--bg);
      stroke: var(--line-strong);
      stroke-width: 1;
      transition: stroke 140ms var(--ease), fill 140ms var(--ease);
    }
    .dag-node:hover rect.node-box {
      stroke: var(--accent);
      fill: var(--bg-subtle);
    }
    .dag-node.selected rect.node-box {
      stroke: var(--accent);
      stroke-width: 1.75;
      fill: var(--accent-soft);
    }
    .dag-node.in-path rect.node-box {
      stroke: var(--accent-line);
      stroke-width: 1.25;
    }
    .dag-node.dim { opacity: 0.5; }
    .dag-halo {
      paint-order: stroke;
      stroke: var(--halo);
      stroke-width: 5px;
      stroke-linejoin: round;
    }
    .dag-node-title {
      fill: var(--ink);
      font-family: var(--font-mono);
      font-size: 12.5px;
      font-weight: 600;
    }
    .dag-node-meta {
      fill: var(--ink-2);
      font-family: var(--font-sans);
      font-size: 12px;
      font-variant-numeric: tabular-nums;
    }

    /* Inspector */
    .inspector {
      border-left: 1px solid var(--line);
      background: var(--bg-subtle);
      padding: 18px 20px;
      overflow-y: auto;
      display: flex;
      flex-direction: column;
      gap: 14px;
    }
    .insp-head {
      display: flex;
      align-items: flex-start;
      justify-content: space-between;
      gap: 8px;
      padding-bottom: 12px;
      border-bottom: 1px solid var(--line);
    }
    .insp-title {
      font-family: var(--font-mono);
      font-size: var(--text-base);
      font-weight: 600;
      color: var(--ink);
      word-break: break-word;
    }
    .insp-kv {
      display: grid;
      grid-template-columns: 96px minmax(0, 1fr);
      gap: 6px 10px;
      font-size: var(--text-sub);
    }
    .insp-k { color: var(--ink-2); font-size: var(--text-sub); }
    .insp-v { color: var(--ink); font-variant-numeric: tabular-nums; }
    .code-block {
      margin: 0;
      padding: 10px 12px;
      background: var(--bg-code);
      border: 1px solid var(--line);
      border-radius: 6px;
      font-family: var(--font-mono);
      font-size: 12.5px;
      line-height: 1.5;
      overflow-x: auto;
      white-space: pre-wrap;
      word-break: break-word;
    }
    .link-list { display: flex; flex-direction: column; gap: 4px; }
    .link-item {
      display: flex;
      align-items: center;
      justify-content: space-between;
      border: 0;
      background: transparent;
      padding: 4px 6px;
      border-radius: 4px;
      font-family: var(--font-mono);
      font-size: var(--text-sub);
      color: var(--accent);
      text-align: left;
    }
    .link-item:hover { background: var(--accent-soft); }

    /* EXPLAIN */
    .explain-summary {
      display: flex;
      align-items: stretch;
      flex-wrap: wrap;
      gap: 0;
      padding: 14px 0;
      border-top: 1px solid var(--line);
      border-bottom: 1px solid var(--line);
      margin-bottom: 18px;
    }
    .explain-split {
      display: grid;
      grid-template-columns: minmax(0, 1fr);
      border-top: 1px solid var(--line);
      border-bottom: 1px solid var(--line);
    }
    @media (min-width: 1020px) {
      .explain-split { grid-template-columns: minmax(0, 1fr) 340px; }
    }
    .explain-main { min-width: 0; overflow-x: auto; padding: 8px 0; }
    .exp-row {
      display: grid;
      grid-template-columns: minmax(280px, 1fr) 110px 160px;
      align-items: center;
      gap: 12px;
      width: 100%;
      min-height: 40px;
      padding: 6px 14px;
      border: 0;
      border-bottom: 1px solid var(--line);
      background: transparent;
      text-align: left;
      transition: background-color 120ms var(--ease);
    }
    .exp-row:last-child { border-bottom: 0; }
    .exp-row:hover { background: var(--bg-subtle); }
    .exp-row.selected { background: var(--accent-soft); }
    .exp-tree-cell {
      display: flex;
      align-items: center;
      gap: 8px;
      min-width: 0;
    }
    .exp-guide {
      display: inline-flex;
      align-items: center;
      flex-shrink: 0;
      height: 28px;
    }
    .exp-elbow {
      display: inline-block;
      width: 14px;
      height: 16px;
      border-left: 1px solid var(--line-strong);
      border-bottom: 1px solid var(--line-strong);
      margin-top: -12px;
      margin-right: 4px;
    }
    .exp-op-name {
      font-family: var(--font-mono);
      font-size: var(--text-sub);
      font-weight: 600;
      color: var(--ink);
      white-space: nowrap;
    }
    .exp-op-name.scan { color: var(--run); }
    .exp-op-name.agg { color: var(--accent); }
    .exp-op-name.join { color: var(--warn); }
    .exp-op-name.filter { color: var(--ok); }
    .exp-op-note {
      font-size: var(--text-sub);
      color: var(--ink-2);
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }
    .exp-rows-col {
      text-align: right;
      font-variant-numeric: tabular-nums;
      font-size: var(--text-sub);
      color: var(--ink-2);
      white-space: nowrap;
    }
    .exp-time-col {
      display: flex;
      align-items: center;
      gap: 8px;
      justify-content: flex-end;
    }
    .exp-bar-track {
      width: 84px;
      height: 6px;
      background: var(--bg-active);
      border-radius: 3px;
      overflow: hidden;
      flex-shrink: 0;
    }
    .exp-bar-fill {
      height: 100%;
      background: var(--ink-3);
      border-radius: 3px;
    }
    .exp-bar-fill.hot { background: var(--accent-fill); }
    .exp-time-num {
      min-width: 58px;
      text-align: right;
      font-size: var(--text-sub);
      font-variant-numeric: tabular-nums;
      color: var(--ink);
    }
    .explain-flow-wrap {
      position: relative;
      overflow: auto;
      min-height: 460px;
      height: calc(100vh - var(--head-h) - 210px);
    }
    .explain-flow-svg { display: block; transform-origin: 0 0; }

    /* ArisooSQL IDE */
    .ide-shell {
      display: grid;
      grid-template-columns: minmax(0, 1fr);
      min-height: calc(100vh - var(--head-h));
    }
    @media (min-width: 900px) {
      .ide-shell { grid-template-columns: 248px minmax(0, 1fr); }
      .ide-shell.cat-hidden { grid-template-columns: minmax(0, 1fr); }
      .ide-shell.cat-hidden .ide-sidebar { display: none; }
    }
    .ide-sidebar {
      border-right: 1px solid var(--line);
      background: var(--bg-subtle);
      padding: 12px;
      display: flex;
      flex-direction: column;
      gap: 8px;
      overflow-y: auto;
      max-height: calc(100vh - var(--head-h));
    }
    .ide-main {
      display: flex;
      flex-direction: column;
      min-width: 0;
    }
    .ide-tabs {
      display: flex;
      align-items: center;
      gap: 2px;
      padding: 0 12px;
      border-bottom: 1px solid var(--line);
      background: var(--bg-subtle);
      overflow-x: auto;
    }
    .ide-tab {
      display: inline-flex;
      align-items: center;
      gap: 8px;
      padding: 9px 12px;
      border: 0;
      border-bottom: 2px solid transparent;
      background: transparent;
      color: var(--ink-2);
      font-size: var(--text-sub);
      font-weight: 500;
      white-space: nowrap;
    }
    .ide-tab:hover { color: var(--ink); }
    .ide-tab.active {
      color: var(--ink);
      font-weight: 600;
      border-bottom-color: var(--accent);
      background: var(--bg);
    }
    .ide-tab-close {
      color: var(--ink-3);
      padding: 0 2px;
      font-size: 12px;
    }
    .ide-tab-close:hover { color: var(--err); }
    .ide-editor-wrap {
      position: relative;
      border-bottom: 1px solid var(--line);
      background: var(--bg-code);
    }
    .ide-textarea {
      width: 100%;
      min-height: 170px;
      padding: 14px 16px;
      border: 0;
      background: transparent;
      font-family: var(--font-mono);
      font-size: var(--text-base);
      line-height: 1.55;
      color: var(--ink);
      resize: vertical;
      outline: none;
    }
    .ide-completions {
      position: absolute;
      left: 16px;
      bottom: 8px;
      display: flex;
      flex-wrap: wrap;
      gap: 4px;
      padding: 4px 6px;
      background: var(--bg);
      border: 1px solid var(--line-strong);
      border-radius: 6px;
      box-shadow: var(--shadow-pop);
      z-index: 20;
    }
    .ide-comp-btn {
      border: 0;
      background: transparent;
      padding: 3px 8px;
      border-radius: 4px;
      font-family: var(--font-mono);
      font-size: var(--text-sub);
      color: var(--ink);
    }
    .ide-comp-btn:hover, .ide-comp-btn.active {
      background: var(--accent-soft);
      color: var(--accent);
    }
    .ide-action-bar {
      display: flex;
      align-items: center;
      justify-content: space-between;
      flex-wrap: wrap;
      gap: 10px;
      padding: 8px 16px;
      border-bottom: 1px solid var(--line);
      background: var(--bg);
    }
    .ide-receipt {
      font-size: var(--text-sub);
      font-variant-numeric: tabular-nums;
      color: var(--ink-2);
    }
    .ide-receipt.err { color: var(--err); }
    .ide-diff {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(260px, 1fr));
      gap: 12px;
      padding: 12px 16px;
      border-bottom: 1px solid var(--line);
      background: var(--bg-subtle);
    }
    .ide-results { flex: 1 1 auto; overflow: auto; }
    .ide-history {
      padding: 12px 16px;
      border-top: 1px solid var(--line);
      background: var(--bg-subtle);
    }
    .cat-group-summary {
      display: flex;
      align-items: center;
      justify-content: space-between;
      padding: 5px 4px;
      font-size: var(--text-sub);
      font-weight: 600;
      color: var(--ink);
      cursor: pointer;
    }
    .cat-obj-row {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 6px;
      padding: 3px 4px 3px 10px;
      border-radius: 4px;
      cursor: pointer;
    }
    .cat-obj-row:hover { background: var(--bg-active); }
    .cat-obj-btn {
      border: 0;
      background: transparent;
      padding: 0;
      font-family: var(--font-mono);
      font-size: var(--text-sub);
      color: var(--ink-2);
      text-align: left;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
      flex: 1;
    }
    .cat-obj-btn:hover { color: var(--ink); }
    .cat-badge {
      font-family: var(--font-mono);
      font-size: 11px;
      color: var(--ink-3);
      min-width: 14px;
      text-align: center;
    }
    .cat-badge.v { color: var(--accent); }
    .cat-col-btn {
      display: block;
      width: 100%;
      border: 0;
      background: transparent;
      padding: 2px 6px 2px 24px;
      font-family: var(--font-mono);
      font-size: 12.5px;
      color: var(--ink-3);
      text-align: left;
    }
    .cat-col-btn:hover { color: var(--accent); }

    /* Catalog */
    .split-catalog {
      display: grid;
      grid-template-columns: minmax(0, 1fr);
      min-height: calc(100vh - var(--head-h));
    }
    .split-catalog.has-inspector {
      grid-template-columns: minmax(0, 1fr) 340px;
    }

    /* Memory & Operations */
    .mem-grid {
      display: grid;
      grid-template-columns: minmax(0, 1fr);
      border-top: 1px solid var(--line);
    }
    @media (min-width: 860px) {
      .mem-grid { grid-template-columns: 230px minmax(0, 1fr); }
    }
    .mem-tree {
      padding: 14px 12px 14px 0;
      border-right: 1px solid var(--line);
      max-height: calc(100vh - var(--head-h) - 180px);
      overflow-y: auto;
    }
    .ns-btn {
      display: block;
      width: 100%;
      border: 0;
      background: transparent;
      text-align: left;
      padding: 5px 8px;
      border-radius: 5px;
      font-family: var(--font-mono);
      font-size: var(--text-sub);
      color: var(--ink-2);
    }
    .ns-btn:hover { background: var(--bg-subtle); color: var(--ink); }
    .ns-btn.active { background: var(--accent-soft); color: var(--accent); font-weight: 600; }
    .mem-list { padding: 12px 0 24px 20px; }
    .mem-entry {
      padding: 14px 0;
      border-bottom: 1px solid var(--line);
    }
    .mem-entry:last-child { border-bottom: 0; }
    .mem-entry-head {
      display: flex;
      align-items: baseline;
      justify-content: space-between;
      gap: 12px;
      margin-bottom: 4px;
    }
    .mem-entry-title {
      font-size: var(--text-base);
      font-weight: 600;
      color: var(--ink);
    }
    .mem-entry-body {
      margin: 0 0 8px;
      color: var(--ink-2);
      max-width: 68ch;
      white-space: pre-wrap;
    }
    .mem-link {
      border: 0;
      background: transparent;
      padding: 0;
      color: var(--accent);
      font-size: var(--text-sub);
      font-weight: 500;
      text-decoration: underline;
      text-underline-offset: 2px;
    }
    .mem-entry-actions { display: flex; align-items: center; gap: 14px; }
    .confirm-bar {
      display: flex;
      align-items: center;
      flex-wrap: wrap;
      gap: 8px;
      margin-top: 8px;
      padding: 8px 10px;
      background: var(--bg-subtle);
      border: 1px solid var(--line);
      border-radius: 6px;
      font-size: var(--text-sub);
    }
    .empty-state {
      padding: 28px 0;
      color: var(--ink-2);
      max-width: 60ch;
    }
    .empty-state h3 {
      margin: 0 0 6px;
      font-size: var(--text-base);
      font-weight: 600;
      color: var(--ink);
    }
    .empty-state p { margin: 0; }

    /* Switch */
    .sw {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      border: 0;
      background: transparent;
      padding: 2px 0;
      font-size: var(--text-sub);
      color: var(--ink-2);
    }
    .sw-track {
      width: 28px;
      height: 16px;
      border-radius: 999px;
      background: var(--line-strong);
      position: relative;
      transition: background-color 140ms var(--ease);
    }
    .sw-track::after {
      content: "";
      position: absolute;
      top: 2px;
      left: 2px;
      width: 12px;
      height: 12px;
      border-radius: 50%;
      background: #FFFFFF;
      transition: transform 140ms var(--ease);
    }
    .sw.on { color: var(--ok); }
    .sw.on .sw-track { background: var(--ok-mark); }
    .sw.on .sw-track::after { transform: translateX(12px); }

    /* Pool meter */
    .meter-track {
      width: 96px;
      height: 6px;
      border-radius: 3px;
      background: var(--bg-active);
      overflow: hidden;
    }
    .meter-fill {
      height: 100%;
      background: var(--accent-fill);
      border-radius: 3px;
    }

    /* Structured log viewer */
    .log-box {
      border: 1px solid var(--line);
      border-radius: 6px;
      background: var(--bg-code);
      overflow: hidden;
    }
    .log-bar {
      display: flex;
      align-items: center;
      justify-content: space-between;
      flex-wrap: wrap;
      gap: 8px;
      padding: 8px 10px;
      background: var(--bg-subtle);
      border-bottom: 1px solid var(--line);
    }
    .log-lines {
      padding: 8px 0;
      max-height: 360px;
      overflow-y: auto;
      font-family: var(--font-mono);
      font-size: 12px;
      line-height: 1.5;
    }
    .log-line {
      display: grid;
      grid-template-columns: 38px 34px minmax(0, 1fr);
      gap: 8px;
      padding: 1px 10px;
    }
    .log-ln { color: var(--ink-3); text-align: right; user-select: none; }
    .log-lvl { font-weight: 600; color: var(--ink-2); }
    .log-lvl.ERR { color: var(--err); }
    .log-lvl.WRN { color: var(--warn); }
    .log-txt { white-space: pre-wrap; word-break: break-word; }

    /* Gantt */
    .gantt-row {
      display: grid;
      grid-template-columns: 160px minmax(0, 1fr) 64px;
      align-items: center;
      gap: 10px;
      padding: 5px 0;
      border-bottom: 1px solid var(--line);
      font-size: var(--text-sub);
    }
    .gantt-row:last-child { border-bottom: 0; }
    .gantt-track {
      position: relative;
      height: 12px;
      background: var(--bg-active);
      border-radius: 3px;
    }
    .gantt-bar {
      position: absolute;
      top: 0;
      bottom: 0;
      border-radius: 3px;
      background: var(--ok-mark);
    }
    .gantt-bar.failed, .gantt-bar.timed_out { background: var(--err-mark); }
    .gantt-bar.running { background: var(--run-mark); }
    .gantt-bar.skipped { background: var(--skip-mark); }

    /* Drawer & Command Palette */
    .backdrop {
      position: fixed;
      inset: 0;
      z-index: 70;
      background: rgba(11, 13, 17, 0.42);
      display: flex;
      justify-content: flex-end;
    }
    .backdrop.center {
      justify-content: center;
      align-items: flex-start;
      padding-top: 12vh;
    }
    .drawer {
      width: min(560px, 100vw);
      height: 100%;
      background: var(--bg);
      border-left: 1px solid var(--line);
      padding: 20px;
      overflow-y: auto;
      display: flex;
      flex-direction: column;
      gap: 14px;
      box-shadow: var(--shadow-pop);
    }
    .cmd-dialog {
      width: min(560px, 92vw);
      background: var(--bg);
      border: 1px solid var(--line-strong);
      border-radius: 10px;
      overflow: hidden;
      box-shadow: var(--shadow-pop);
    }
    .cmd-head {
      display: flex;
      align-items: center;
      gap: 8px;
      padding: 10px 14px;
      border-bottom: 1px solid var(--line);
    }
    .cmd-input {
      flex: 1;
      border: 0;
      background: transparent;
      outline: none;
      font-size: var(--text-base);
    }
    .cmd-list { max-height: 360px; overflow-y: auto; padding: 6px; }
    .cmd-group {
      padding: 6px 10px 3px;
      font-size: 12px;
      font-weight: 600;
      color: var(--ink-3);
    }
    .cmd-opt {
      display: flex;
      align-items: center;
      justify-content: space-between;
      width: 100%;
      border: 0;
      background: transparent;
      text-align: left;
      padding: 8px 10px;
      border-radius: 6px;
      font-size: var(--text-sub);
    }
    .cmd-opt:hover, .cmd-opt.active { background: var(--accent-soft); color: var(--accent); }

    .toast {
      position: fixed;
      bottom: 16px;
      right: 16px;
      z-index: 95;
      padding: 8px 14px;
      border: 1px solid var(--line-strong);
      border-radius: 6px;
      background: var(--bg);
      color: var(--ink);
      font-size: var(--text-sub);
      font-weight: 500;
      box-shadow: var(--shadow-pop);
    }
    .toast.err { color: var(--err); border-color: var(--err); }

    @media (prefers-reduced-motion: reduce) {
      *, *::before, *::after { transition: none !important; }
    }
    """#
}
