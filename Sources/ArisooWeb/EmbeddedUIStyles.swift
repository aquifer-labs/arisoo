enum EmbeddedUIStyles {
  static let css = #"""
    [hidden] { display: none !important; }

    :root {
      color-scheme: light;
      --canvas: #F4F5FA;
      --canvas-2: #FFFFFF;
      --canvas-grad:
        radial-gradient(ellipse 68% 58% at 14% 10%, rgba(90, 67, 212, 0.055), transparent 62%),
        radial-gradient(ellipse 56% 52% at 88% 82%, rgba(148, 163, 225, 0.085), transparent 60%),
        linear-gradient(180deg, #F4F5FA 0%, #F7F8FC 50%, #F2F4FA 100%);
      --glass-bg: rgba(255, 255, 255, 0.78);
      --glass-bg-strong: rgba(255, 255, 255, 0.88);
      --glass-border: rgba(17, 18, 24, 0.085);
      --glass-border-strong: rgba(17, 18, 24, 0.14);
      --glass-spec: rgba(255, 255, 255, 0.92);
      --glass-shadow: 0 8px 28px rgba(17, 22, 38, 0.06), 0 1px 3px rgba(17, 22, 38, 0.04);
      --glass-pill-bg: rgba(17, 18, 24, 0.045);
      --surface-plain: #FFFFFF;
      --surface-tint: rgba(17, 18, 24, 0.03);
      --line: rgba(17, 18, 24, 0.09);
      --line-strong: rgba(17, 18, 24, 0.16);
      --ink: #111218;
      --ink-2: #505561;
      --ink-3: #5E6472;
      --accent: #5238CC;
      --accent-fill: #5A43D4;
      --accent-hover: #4A34BE;
      --accent-soft: rgba(90, 67, 212, 0.10);
      --accent-line: rgba(90, 67, 212, 0.36);
      --ok: #166534;
      --ok-dot: #16A34A;
      --ok-soft: rgba(22, 163, 74, 0.10);
      --warn: #92400E;
      --warn-dot: #D97706;
      --warn-soft: rgba(217, 119, 6, 0.11);
      --err: #9F1239;
      --err-dot: #DC2626;
      --err-soft: rgba(220, 38, 38, 0.10);
      --run: #075985;
      --run-dot: #0284C7;
      --skip-dot: #CBD5E1;
      --conduit: rgba(82, 92, 118, 0.36);
      --conduit-hot: #5A43D4;
      --mem-edge: rgba(58, 68, 94, 0.56);
      --mem-node-bg: #FFFFFF;
      --mem-node-border: rgba(17, 18, 24, 0.36);
      --halo: #F5F6FB;
      --code-bg: rgba(17, 18, 24, 0.035);
      --syn-kw: #5238CC;
      --syn-fn: #075985;
      --syn-str: #166534;
      --syn-num: #92400E;
      --syn-com: #6B7280;
      --pop-shadow: 0 18px 46px rgba(17, 22, 38, 0.14), 0 2px 6px rgba(17, 22, 38, 0.06);
      --font-sans: -apple-system, BlinkMacSystemFont, "SF Pro Text", "SF Pro Display", system-ui, sans-serif;
      --font-mono: "SF Mono", ui-monospace, Menlo, monospace;
      --text-title: 18px;
      --text-base: 13.5px;
      --text-sub: 13px;
      --radius-panel: 18px;
      --radius-node: 12px;
      --radius-ctl: 10px;
      --ease: cubic-bezier(0.22, 1, 0.36, 1);
    }

    :root[data-theme="dark"] {
      color-scheme: dark;
      --canvas: #0B0D12;
      --canvas-2: #0F1219;
      --canvas-grad:
        radial-gradient(ellipse 64% 56% at 86% 8%, rgba(107, 85, 224, 0.11), transparent 62%),
        radial-gradient(ellipse 52% 48% at 10% 88%, rgba(56, 78, 128, 0.10), transparent 60%),
        linear-gradient(180deg, #0B0D12 0%, #0D1017 100%);
      --glass-bg: rgba(25, 29, 41, 0.72);
      --glass-bg-strong: rgba(27, 31, 44, 0.86);
      --glass-border: rgba(255, 255, 255, 0.09);
      --glass-border-strong: rgba(255, 255, 255, 0.16);
      --glass-spec: rgba(255, 255, 255, 0.14);
      --glass-shadow: 0 12px 36px rgba(0, 0, 0, 0.44), 0 1px 2px rgba(0, 0, 0, 0.35);
      --glass-pill-bg: rgba(255, 255, 255, 0.06);
      --surface-plain: rgba(255, 255, 255, 0.03);
      --surface-tint: rgba(255, 255, 255, 0.035);
      --line: rgba(255, 255, 255, 0.085);
      --line-strong: rgba(255, 255, 255, 0.16);
      --ink: #F2F4F8;
      --ink-2: #A3ABC0;
      --ink-3: #8B93A8;
      --accent: #B0A3FF;
      --accent-fill: #6B55E0;
      --accent-hover: #5C46CF;
      --accent-soft: rgba(176, 163, 255, 0.14);
      --accent-line: rgba(176, 163, 255, 0.42);
      --ok: #4ADE80;
      --ok-dot: #22C55E;
      --ok-soft: rgba(34, 197, 94, 0.13);
      --warn: #FBBF24;
      --warn-dot: #F59E0B;
      --warn-soft: rgba(245, 158, 11, 0.13);
      --err: #FB7185;
      --err-dot: #F43F5E;
      --err-soft: rgba(244, 63, 94, 0.14);
      --run: #38BDF8;
      --run-dot: #38BDF8;
      --skip-dot: #2D3342;
      --conduit: rgba(163, 171, 192, 0.28);
      --conduit-hot: #B0A3FF;
      --mem-edge: rgba(176, 188, 218, 0.48);
      --mem-node-bg: #1A1F2E;
      --mem-node-border: rgba(255, 255, 255, 0.34);
      --halo: #0C0E14;
      --code-bg: rgba(10, 12, 18, 0.55);
      --syn-kw: #B0A3FF;
      --syn-fn: #7DD3FC;
      --syn-str: #86EFAC;
      --syn-num: #FCD34D;
      --syn-com: #7B8499;
      --pop-shadow: 0 24px 60px rgba(0, 0, 0, 0.62);
    }

    *, *::before, *::after { box-sizing: border-box; }
    html, body { height: 100%; margin: 0; padding: 0; }
    body {
      font-family: var(--font-sans);
      font-size: var(--text-base);
      line-height: 1.45;
      color: var(--ink);
      background: var(--canvas-grad);
      background-attachment: fixed;
      -webkit-font-smoothing: antialiased;
      overflow: hidden;
    }
    button, input, textarea { font: inherit; color: inherit; }
    button { cursor: pointer; }
    :focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
    .mono { font-family: var(--font-mono); }
    .num { font-variant-numeric: tabular-nums; }
    .muted { color: var(--ink-2); }
    .dim { color: var(--ink-3); }
    .err-text { color: var(--err); }
    .null-val { color: var(--ink-3); font-style: italic; }

    /* Apple Liquid Glass Material (floating chrome only) */
    .glass {
      background: var(--glass-bg);
      backdrop-filter: blur(22px) saturate(185%);
      -webkit-backdrop-filter: blur(22px) saturate(185%);
      border: 1px solid var(--glass-border);
      box-shadow: inset 0 1px 0 var(--glass-spec), var(--glass-shadow);
    }
    .glass-strong {
      background: var(--glass-bg-strong);
      backdrop-filter: blur(26px) saturate(190%);
      -webkit-backdrop-filter: blur(26px) saturate(190%);
      border: 1px solid var(--glass-border-strong);
      box-shadow: inset 0 1px 0 var(--glass-spec), var(--pop-shadow);
    }

    /* App Shell */
    .app {
      display: grid;
      grid-template-columns: 60px minmax(0, 1fr);
      gap: 12px;
      height: 100vh;
      width: 100%;
      padding: 12px;
    }
    main { width: 100%; max-width: none; }

    /* Floating Discord Icon Rail */
    .rail {
      border-radius: var(--radius-panel);
      display: flex;
      flex-direction: column;
      align-items: center;
      padding: 12px 0;
      gap: 8px;
      z-index: 30;
    }
    .rail-brand {
      width: 38px;
      height: 38px;
      display: flex;
      align-items: center;
      justify-content: center;
      margin-bottom: 6px;
    }
    .rail-brand svg {
      width: 36px;
      height: 36px;
      border-radius: 10px;
      box-shadow: 0 3px 10px rgba(124, 92, 255, 0.28);
      transition: transform 160ms var(--ease);
    }
    .rail-brand:hover svg { transform: translateY(-1px) scale(1.03); }
    .rail-nav {
      display: flex;
      flex-direction: column;
      align-items: center;
      gap: 6px;
      flex: 1 1 auto;
    }
    .rail-util {
      display: flex;
      flex-direction: column;
      align-items: center;
      gap: 6px;
      padding-top: 8px;
      border-top: 1px solid var(--line);
      width: 34px;
    }
    .rail-btn {
      position: relative;
      width: 40px;
      height: 40px;
      border: 1px solid transparent;
      border-radius: 12px;
      background: transparent;
      color: var(--ink-2);
      display: flex;
      align-items: center;
      justify-content: center;
      transition: background-color 150ms var(--ease), color 150ms var(--ease), border-color 150ms var(--ease);
    }
    .rail-btn svg { width: 19px; height: 19px; }
    .rail-btn:hover { color: var(--ink); background: var(--glass-pill-bg); }
    .rail-btn[aria-selected="true"], .rail-btn.active {
      color: var(--accent);
      background: var(--accent-soft);
      border-color: var(--accent-line);
    }
    .rail-btn[data-dot="warn"]::after {
      content: "";
      position: absolute;
      top: 8px;
      right: 8px;
      width: 6px;
      height: 6px;
      border-radius: 50%;
      background: var(--warn-dot);
    }
    .rail-btn[data-dot="err"]::after {
      content: "";
      position: absolute;
      top: 8px;
      right: 8px;
      width: 6px;
      height: 6px;
      border-radius: 50%;
      background: var(--err-dot);
    }
    .rail-btn[data-tip]:hover::before {
      content: attr(data-tip);
      position: absolute;
      left: calc(100% + 12px);
      top: 50%;
      transform: translateY(-50%);
      padding: 5px 9px;
      border-radius: 8px;
      background: var(--glass-bg-strong);
      border: 1px solid var(--glass-border-strong);
      box-shadow: var(--glass-shadow);
      color: var(--ink);
      font-size: var(--text-sub);
      font-weight: 500;
      white-space: nowrap;
      pointer-events: none;
      z-index: 80;
    }

    /* Main Stage */
    .stage {
      min-width: 0;
      min-height: 0;
      height: calc(100vh - 24px);
      position: relative;
      display: flex;
      flex-direction: column;
    }
    .space {
      width: 100%;
      height: 100%;
      min-width: 0;
      min-height: 0;
      display: flex;
      gap: 12px;
    }
    .space.col { flex-direction: column; }
    .space.scroll { overflow-y: auto; padding-right: 4px; }

    /* Floating Sidebars */
    .side-sheet {
      width: 228px;
      flex: 0 0 228px;
      border-radius: var(--radius-panel);
      padding: 16px 12px;
      display: flex;
      flex-direction: column;
      gap: 10px;
      overflow-y: auto;
    }
    .side-title {
      margin: 0 4px;
      font-size: 16px;
      font-weight: 650;
      letter-spacing: -0.02em;
      color: var(--ink);
    }
    .side-search {
      width: 100%;
      height: 32px;
      padding: 0 10px;
      border: 1px solid var(--line);
      border-radius: 10px;
      background: var(--glass-pill-bg);
      color: var(--ink);
      font-size: var(--text-sub);
      outline: none;
      transition: border-color 140ms var(--ease), background-color 140ms var(--ease);
    }
    .side-search:focus {
      border-color: var(--accent);
      background: var(--surface-plain);
    }
    .side-list {
      display: flex;
      flex-direction: column;
      gap: 2px;
      overflow-y: auto;
      min-height: 0;
      flex: 1 1 auto;
    }
    .side-item {
      display: flex;
      align-items: center;
      gap: 8px;
      width: 100%;
      border: 0;
      border-radius: 9px;
      background: transparent;
      padding: 7px 9px;
      font-size: var(--text-sub);
      font-weight: 500;
      color: var(--ink-2);
      text-align: left;
      overflow: hidden;
      transition: background-color 130ms var(--ease), color 130ms var(--ease);
    }
    .side-item > span:first-of-type {
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
      flex: 1 1 auto;
      min-width: 0;
    }
    .side-item svg { width: 15px; height: 15px; flex: 0 0 auto; opacity: 0.85; }
    .side-item:hover { background: var(--glass-pill-bg); color: var(--ink); }
    .side-item.active {
      background: var(--accent-soft);
      color: var(--accent);
      font-weight: 600;
    }
    .side-count {
      margin-left: auto;
      font-size: 12px;
      font-variant-numeric: tabular-nums;
      color: var(--ink-3);
      flex: 0 0 auto;
    }
    .side-item.active .side-count { color: var(--accent); }

    /* Capsule Toolbar */
    .capsule-bar {
      display: flex;
      align-items: center;
      justify-content: space-between;
      flex-wrap: wrap;
      gap: 10px;
      flex-shrink: 0;
    }
    .capsule-group {
      display: inline-flex;
      align-items: center;
      gap: 2px;
      padding: 4px;
      border-radius: 999px;
    }
    .cap-btn {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      height: 30px;
      padding: 0 13px;
      border: 0;
      border-radius: 999px;
      background: transparent;
      color: var(--ink-2);
      font-size: var(--text-sub);
      font-weight: 500;
      white-space: nowrap;
      transition: background-color 140ms var(--ease), color 140ms var(--ease);
    }
    .cap-btn svg { width: 14px; height: 14px; flex: 0 0 auto; }
    .cap-btn:hover { color: var(--ink); background: var(--glass-pill-bg); }
    .cap-btn.active {
      color: var(--accent);
      background: var(--accent-soft);
      font-weight: 600;
    }

    /* Controls */
    .btn {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      gap: 6px;
      height: 32px;
      padding: 0 13px;
      border: 1px solid var(--glass-border-strong);
      border-radius: 9px;
      background: var(--glass-bg);
      color: var(--ink);
      font-size: var(--text-sub);
      font-weight: 500;
      white-space: nowrap;
      transition: background-color 140ms var(--ease), border-color 140ms var(--ease), color 140ms var(--ease);
    }
    .btn:hover { background: var(--glass-pill-bg); border-color: var(--line-strong); }
    .btn:disabled { opacity: 0.45; cursor: not-allowed; }
    .btn.capsule { border-radius: 999px; }
    .btn.prominent {
      background: var(--accent-fill);
      border-color: var(--accent-fill);
      color: #FFFFFF;
      font-weight: 600;
      box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.24), 0 4px 12px rgba(90, 67, 212, 0.22);
    }
    .btn.prominent:hover { background: var(--accent-hover); border-color: var(--accent-hover); }
    .btn.danger {
      color: var(--err);
      background: var(--err-soft);
      border-color: rgba(220, 38, 38, 0.26);
    }
    .btn.ghost {
      border-color: transparent;
      background: transparent;
      color: var(--ink-2);
    }
    .btn.ghost:hover { background: var(--glass-pill-bg); color: var(--ink); }
    .btn.sm { height: 28px; padding: 0 10px; }
    .btn.ghost.flush { padding-left: 0; padding-right: 4px; }
    .field {
      display: flex;
      flex-direction: column;
      gap: 4px;
      font-size: var(--text-sub);
      color: var(--ink-2);
    }
    .input {
      height: 32px;
      padding: 0 10px;
      border: 1px solid var(--line);
      border-radius: 9px;
      background: var(--surface-plain);
      color: var(--ink);
      font-size: var(--text-sub);
      outline: none;
    }
    textarea.input { height: auto; padding: 8px 10px; resize: vertical; }
    .input:focus { border-color: var(--accent); }

    .kbd {
      font-family: var(--font-mono);
      font-size: 12px;
      padding: 1px 6px;
      border-radius: 6px;
      background: var(--glass-pill-bg);
      color: var(--ink-2);
      border: 1px solid var(--line);
    }

    /* Custom Accessible Listbox */
    .lb-wrap { position: relative; display: inline-block; }
    .lb-btn {
      display: inline-flex;
      align-items: center;
      gap: 7px;
      height: 30px;
      padding: 0 11px;
      border: 1px solid var(--line);
      border-radius: 999px;
      background: var(--glass-bg);
      color: var(--ink);
      font-size: var(--text-sub);
      font-weight: 500;
      white-space: nowrap;
    }
    .lb-btn:hover { border-color: var(--line-strong); }
    .lb-btn svg { width: 13px; height: 13px; color: var(--ink-2); }
    .lb-menu {
      position: absolute;
      top: calc(100% + 6px);
      right: 0;
      min-width: 100%;
      max-height: 240px;
      overflow-y: auto;
      padding: 5px;
      border-radius: 12px;
      z-index: 60;
    }
    .lb-opt {
      display: block;
      width: 100%;
      border: 0;
      border-radius: 8px;
      background: transparent;
      padding: 6px 10px;
      text-align: left;
      font-size: var(--text-sub);
      color: var(--ink);
      white-space: nowrap;
    }
    .lb-opt:hover, .lb-opt.focused { background: var(--glass-pill-bg); }
    .lb-opt[aria-selected="true"] { background: var(--accent-soft); color: var(--accent); font-weight: 600; }

    /* Floating Right Inspector Sheet */
    .inspector-sheet {
      width: 332px;
      flex: 0 0 332px;
      border-radius: var(--radius-panel);
      padding: 18px;
      display: flex;
      flex-direction: column;
      gap: 14px;
      overflow-y: auto;
    }
    .insp-top {
      display: flex;
      align-items: flex-start;
      justify-content: space-between;
      gap: 10px;
      padding-bottom: 12px;
      border-bottom: 1px solid var(--line);
    }
    .insp-icon {
      width: 36px;
      height: 36px;
      border-radius: 10px;
      background: var(--glass-pill-bg);
      border: 1px solid var(--line);
      display: flex;
      align-items: center;
      justify-content: center;
      color: var(--ink-2);
      flex: 0 0 auto;
    }
    .insp-icon svg { width: 18px; height: 18px; }
    .insp-name {
      font-family: var(--font-mono);
      font-size: 13.5px;
      font-weight: 600;
      color: var(--ink);
      word-break: break-word;
    }
    .st-inline {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      font-size: var(--text-sub);
      font-weight: 500;
      white-space: nowrap;
    }
    .st-dot {
      width: 7px;
      height: 7px;
      border-radius: 50%;
      background: currentColor;
      flex: 0 0 auto;
    }
    .st-inline.ok { color: var(--ok); }
    .st-inline.warn { color: var(--warn); }
    .st-inline.err { color: var(--err); }
    .st-inline.run { color: var(--run); }
    .kv-rows { display: flex; flex-direction: column; }
    .kv-row {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      padding: 7px 0;
      border-bottom: 1px solid var(--line);
      font-size: var(--text-sub);
    }
    .kv-row:last-child { border-bottom: 0; }
    .kv-k { color: var(--ink-2); font-size: var(--text-sub); }
    .kv-v {
      color: var(--ink);
      font-weight: 500;
      font-variant-numeric: tabular-nums;
      text-align: right;
      min-width: 0;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }
    .hop-list { display: flex; flex-direction: column; gap: 6px; font-size: var(--text-sub); }
    .hop-line { display: flex; align-items: center; flex-wrap: wrap; gap: 6px; }
    .hop-chip {
      border: 1px solid var(--line);
      background: var(--glass-pill-bg);
      border-radius: 999px;
      padding: 2px 10px;
      font-family: var(--font-mono);
      font-size: 12px;
      color: var(--accent);
    }
    .hop-chip:hover { background: var(--accent-soft); border-color: var(--accent-line); }
    .sql-preview {
      margin: 0;
      padding: 11px 12px;
      border-radius: 10px;
      background: var(--code-bg);
      border: 1px solid var(--line);
      font-family: var(--font-mono);
      font-size: 12px;
      line-height: 1.5;
      white-space: pre;
      overflow-x: auto;
      overflow-x: auto;
      white-space: pre-wrap;
      word-break: break-word;
    }
    .insp-foot {
      margin-top: auto;
      padding-top: 12px;
      border-top: 1px solid var(--line);
      display: flex;
      gap: 8px;
    }
    .insp-foot .btn { flex: 1; }

    /* Empty State */
    .empty-state {
      padding: 28px 20px;
      color: var(--ink-2);
      max-width: 60ch;
    }
    .empty-state h3 { margin: 0 0 6px; font-size: var(--text-base); font-weight: 600; color: var(--ink); }
    .empty-state p { margin: 0; }

    /* HOME */
    .home-wrap {
      width: 100%;
      padding: 18px 26px 28px;
      display: flex;
      flex-direction: column;
      gap: 24px;
    }
    .home-hero {
      display: flex;
      align-items: center;
      justify-content: space-between;
      flex-wrap: wrap;
      gap: 20px;
      padding-bottom: 18px;
      border-bottom: 1px solid var(--line);
    }
    .home-ring-group { display: flex; align-items: center; gap: 20px; }
    .health-ring { width: 82px; height: 82px; flex: 0 0 auto; }
    .home-title {
      margin: 0 0 4px;
      font-size: 24px;
      font-weight: 680;
      letter-spacing: -0.025em;
      color: var(--ink);
    }
    .home-sub { margin: 0; font-size: var(--text-base); color: var(--ink-2); max-width: 56ch; }
    .home-stats { display: flex; align-items: stretch; gap: 0; }
    .h-stat {
      display: flex;
      flex-direction: column;
      gap: 2px;
      padding: 0 18px;
      border-left: 1px solid var(--line);
    }
    .h-stat:first-child { border-left: 0; padding-left: 0; }
    .h-stat-v { font-size: 19px; font-weight: 650; font-variant-numeric: tabular-nums; letter-spacing: -0.02em; }
    .h-stat-l { font-size: var(--text-sub); color: var(--ink-2); }
    .sec-row {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      margin-bottom: 10px;
    }
    .sec-row h2 { margin: 0; font-size: var(--text-title); font-weight: 650; letter-spacing: -0.02em; }
    .attn-grid {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(290px, 1fr));
      gap: 12px;
    }
    .attn-row {
      border-radius: 14px;
      padding: 14px 16px;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      min-width: 0;
      background: var(--surface-plain);
      border: 1px solid var(--line);
    }
    .attn-row > div { min-width: 0; flex: 1 1 auto; }
    .attn-row .st-inline { max-width: 100%; overflow: hidden; }
    .attn-row .st-inline > span:last-child {
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
      min-width: 0;
    }
    .attn-row .muted {
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }
    .attn-row .btn { flex-shrink: 0; }
    .domain-cards {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(175px, 1fr));
      gap: 10px;
    }
    .dom-card {
      display: flex;
      flex-direction: column;
      align-items: flex-start;
      gap: 6px;
      padding: 14px 16px;
      border-radius: 14px;
      background: var(--surface-plain);
      border: 1px solid var(--line);
      text-align: left;
      transition: border-color 140ms var(--ease), background-color 140ms var(--ease);
    }
    .dom-card:hover { border-color: var(--accent-line); background: var(--accent-soft); }
    .dom-card-top {
      display: flex;
      align-items: center;
      justify-content: space-between;
      width: 100%;
      color: var(--ink);
      font-weight: 600;
    }
    .dom-card-meta { font-size: var(--text-sub); color: var(--ink-2); font-variant-numeric: tabular-nums; }

    /* ASSETS & RIVER GRAPH */
    .assets-center {
      flex: 1 1 auto;
      min-width: 0;
      min-height: 0;
      display: flex;
      flex-direction: column;
      gap: 10px;
    }
    .graph-canvas {
      flex: 1 1 auto;
      min-height: 0;
      position: relative;
      overflow: hidden;
      cursor: grab;
      border-radius: var(--radius-panel);
    }
    .graph-canvas.panning { cursor: grabbing; }
    .graph-canvas svg {
      position: absolute;
      top: 0;
      left: 0;
      display: block;
      transform-origin: 0 0;
    }
    .graph-hud {
      position: absolute;
      bottom: 12px;
      right: 14px;
      display: inline-flex;
      align-items: center;
      gap: 4px;
      padding: 4px 6px;
      border-radius: 999px;
      z-index: 10;
    }
    .graph-note {
      position: absolute;
      bottom: 14px;
      left: 14px;
      font-size: var(--text-sub);
      color: var(--ink-2);
      z-index: 10;
    }
    .river-edge {
      fill: none;
      stroke: var(--conduit);
      stroke-width: 1.5;
      stroke-linecap: round;
      transition: stroke 150ms var(--ease), opacity 150ms var(--ease);
    }
    .river-edge.hot { stroke: var(--conduit-hot); stroke-width: 2; }
    .river-edge.dim { opacity: 0.34; }
    .river-node { cursor: pointer; }
    .river-node rect.r-box {
      fill: var(--glass-bg-strong);
      stroke: var(--line-strong);
      stroke-width: 1;
      transition: stroke 140ms var(--ease), fill 140ms var(--ease);
    }
    .river-node:hover rect.r-box { stroke: var(--accent-line); }
    .river-node.selected rect.r-box {
      stroke: var(--accent);
      stroke-width: 1.75;
      fill: var(--accent-soft);
    }
    .river-node.dim { opacity: 0.56; }
    .r-title {
      fill: var(--ink);
      font-family: var(--font-mono);
      font-size: 12.5px;
      font-weight: 600;
    }
    .r-meta {
      fill: var(--ink-2);
      font-family: var(--font-sans);
      font-size: 12px;
      font-variant-numeric: tabular-nums;
    }
    .r-halo {
      paint-order: stroke;
      stroke: var(--halo);
      stroke-width: 4px;
      stroke-linejoin: round;
    }
    .col-hdr {
      fill: var(--ink-3);
      font-family: var(--font-sans);
      font-size: 12px;
      font-weight: 600;
    }

    /* Hairline Tables */
    .table-scroll {
      flex: 1 1 auto;
      min-height: 0;
      overflow: auto;
      border-radius: var(--radius-panel);
      border: 1px solid var(--line);
      background: var(--surface-plain);
    }
    .table-scroll.hug { flex: 0 1 auto; max-height: 100%; }
    table.dt {
      width: 100%;
      border-collapse: collapse;
      font-variant-numeric: tabular-nums;
    }
    table.dt th, table.dt td {
      padding: 9px 14px;
      text-align: left;
      border-bottom: 1px solid var(--line);
      vertical-align: middle;
    }
    table.dt tbody tr:last-child td { border-bottom: 0; }
    table.dt th {
      font-size: var(--text-sub);
      font-weight: 500;
      color: var(--ink-2);
      background: var(--surface-tint);
      position: sticky;
      top: 0;
      z-index: 2;
      white-space: nowrap;
    }
    table.dt th.sortable { cursor: pointer; user-select: none; }
    table.dt tr.click { cursor: pointer; }
    table.dt tbody tr:hover { background: var(--surface-tint); }
    table.dt tbody tr.sel { background: var(--accent-soft); }

    /* WORKBENCH */
    .wb-main {
      flex: 1 1 auto;
      min-width: 0;
      min-height: 0;
      display: flex;
      flex-direction: column;
      gap: 10px;
    }
    .wb-editor-card {
      border-radius: var(--radius-panel);
      display: flex;
      flex-direction: column;
      overflow: hidden;
      background: var(--surface-plain);
      border: 1px solid var(--line);
      flex: 0 0 284px;
      min-height: 220px;
    }
    .wb-top {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 10px;
      padding: 8px 12px;
      border-bottom: 1px solid var(--line);
      background: var(--surface-tint);
    }
    .wb-tabs { display: flex; align-items: center; gap: 4px; overflow-x: auto; }
    .wb-tab {
      display: inline-flex;
      align-items: center;
      gap: 7px;
      height: 30px;
      padding: 0 12px;
      border: 1px solid transparent;
      border-radius: 999px;
      background: transparent;
      color: var(--ink-2);
      font-family: var(--font-mono);
      font-size: 12.5px;
      white-space: nowrap;
    }
    .wb-tab.active {
      background: var(--accent-soft);
      border-color: var(--accent-line);
      color: var(--accent);
      font-weight: 600;
    }
    .wb-tab-x { font-size: 11px; color: var(--ink-3); padding: 0 2px; }
    .wb-tab-x:hover { color: var(--err); }
    .wb-code-wrap {
      position: relative;
      flex: 1 1 auto;
      min-height: 150px;
      overflow: hidden;
      background: var(--code-bg);
    }
    .wb-pre, .wb-textarea {
      position: absolute;
      inset: 0;
      margin: 0;
      padding: 12px 16px;
      font-family: var(--font-mono);
      font-size: 13px;
      line-height: 1.5;
      white-space: pre;
      overflow: auto;
      border: 0;
      tab-size: 2;
    }
    .wb-pre { pointer-events: none; color: var(--ink); }
    .wb-textarea {
      background: transparent;
      color: transparent;
      caret-color: var(--accent);
      resize: none;
      outline: none;
    }
    .syn-kw { color: var(--syn-kw); font-weight: 600; }
    .syn-fn { color: var(--syn-fn); }
    .syn-str { color: var(--syn-str); }
    .syn-num { color: var(--syn-num); }
    .syn-com { color: var(--syn-com); font-style: italic; }

    .wb-comp {
      position: absolute;
      left: 16px;
      bottom: 10px;
      display: flex;
      flex-wrap: wrap;
      gap: 4px;
      padding: 4px;
      border-radius: 10px;
      z-index: 20;
    }
    .wb-comp button {
      border: 0;
      background: transparent;
      padding: 4px 8px;
      border-radius: 6px;
      font-family: var(--font-mono);
      font-size: 12.5px;
      color: var(--ink);
    }
    .wb-comp button:hover, .wb-comp button.active { background: var(--accent-soft); color: var(--accent); }

    .wb-lower {
      flex: 1 1 auto;
      min-height: 0;
      display: flex;
      flex-direction: column;
      gap: 10px;
    }
    .wb-lower-body {
      flex: 1 1 auto;
      min-height: 0;
      border-radius: var(--radius-panel);
      border: 1px solid var(--line);
      background: var(--surface-plain);
      overflow: hidden;
      display: flex;
      position: relative;
    }
    .wb-lower-main {
      flex: 1 1 auto;
      min-width: 0;
      overflow: auto;
      padding: 12px 14px;
    }
    .wb-lower-main.flush { padding: 0; }
    .wb-flow-svg { display: block; transform-origin: 0 0; }
    .op-insp {
      width: 292px;
      flex: 0 0 292px;
      margin: 12px;
      padding: 14px 16px;
      border-radius: 14px;
      display: flex;
      flex-direction: column;
      gap: 8px;
      overflow-y: auto;
    }
    .exp-row {
      display: grid;
      grid-template-columns: minmax(260px, 1fr) 92px 150px;
      align-items: center;
      gap: 10px;
      width: 100%;
      padding: 7px 10px;
      border: 0;
      border-radius: 8px;
      background: transparent;
      text-align: left;
      transition: background-color 120ms var(--ease);
    }
    .exp-row:hover { background: var(--surface-tint); }
    .exp-row.sel { background: var(--accent-soft); }
    .exp-tree-cell { display: flex; align-items: center; gap: 6px; min-width: 0; }
    .exp-elbow {
      display: inline-block;
      width: 12px;
      height: 14px;
      border-left: 1px solid var(--line-strong);
      border-bottom: 1px solid var(--line-strong);
      margin-top: -10px;
      margin-right: 4px;
      flex: 0 0 auto;
    }
    .exp-op { font-family: var(--font-mono); font-size: 12.5px; font-weight: 600; color: var(--ink); white-space: nowrap; }
    .exp-op.scan { color: var(--run); }
    .exp-op.agg { color: var(--accent); }
    .exp-op.join { color: var(--warn); }
    .exp-op.filter { color: var(--ok); }
    .exp-note { font-size: var(--text-sub); color: var(--ink-2); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .exp-bar { width: 78px; height: 6px; border-radius: 999px; background: var(--glass-pill-bg); overflow: hidden; }
    .exp-fill { height: 100%; background: var(--ink-3); border-radius: 999px; }
    .exp-fill.hot { background: var(--accent-fill); }
    .diff-grid {
      display: grid;
      grid-template-columns: repeat(2, minmax(0, 1fr));
      gap: 14px;
      padding: 14px;
      width: 100%;
      overflow: auto;
    }

    /* Schema Tree */
    .cat-sum {
      display: flex;
      align-items: center;
      justify-content: space-between;
      padding: 5px 8px;
      font-size: var(--text-sub);
      font-weight: 600;
      color: var(--ink);
      cursor: pointer;
      border-radius: 8px;
    }
    .cat-sum:hover { background: var(--glass-pill-bg); }
    .cat-tbl-row {
      display: flex;
      align-items: center;
      gap: 6px;
      padding: 4px 8px 4px 14px;
      border-radius: 7px;
      cursor: pointer;
    }
    .cat-tbl-row:hover { background: var(--glass-pill-bg); }
    .cat-tbl-btn {
      border: 0;
      background: transparent;
      padding: 0;
      font-family: var(--font-mono);
      font-size: 12.5px;
      color: var(--ink-2);
      text-align: left;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
      flex: 1;
    }
    .cat-tbl-btn:hover { color: var(--ink); }
    .cat-badge { font-family: var(--font-mono); font-size: 11px; color: var(--ink-3); min-width: 12px; }
    .cat-badge.v { color: var(--accent); }
    .cat-col {
      display: block;
      width: 100%;
      border: 0;
      background: transparent;
      padding: 2px 8px 2px 30px;
      font-family: var(--font-mono);
      font-size: 12px;
      color: var(--ink-3);
      text-align: left;
    }
    .cat-col:hover { color: var(--accent); }

    /* PIPELINES */
    .m-dot {
      display: inline-block;
      width: 14px;
      height: 14px;
      border: 0;
      padding: 0;
      border-radius: 3.5px;
      background: var(--skip-dot);
      vertical-align: middle;
      transition: transform 120ms var(--ease);
    }
    .m-dot:hover { transform: scale(1.26); }
    .m-dot.ok { background: var(--ok-dot); }
    .m-dot.err { background: var(--err-dot); }
    .m-dot.run { background: var(--run-dot); }
    .m-bar {
      display: inline-block;
      width: 10px;
      border: 0;
      padding: 0;
      border-radius: 2.5px;
      background: var(--ok-dot);
      min-height: 4px;
    }
    .m-bar.err { background: var(--err-dot); }
    .m-bar.run { background: var(--run-dot); }
    .m-bar.skip { background: var(--skip-dot); }
    .sw {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      border: 0;
      background: transparent;
      padding: 0;
      font-size: var(--text-sub);
      color: var(--ink-2);
    }
    .sw-track {
      width: 28px;
      height: 16px;
      border-radius: 999px;
      background: var(--line-strong);
      position: relative;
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
    .sw.on .sw-track { background: var(--ok-dot); }
    .sw.on .sw-track::after { transform: translateX(12px); }

    /* Log viewer */
    .log-lines {
      padding: 8px 10px;
      border-radius: 10px;
      background: var(--code-bg);
      border: 1px solid var(--line);
      font-family: var(--font-mono);
      font-size: 12px;
      line-height: 1.5;
      max-height: 300px;
      overflow: auto;
      white-space: pre-wrap;
      word-break: break-word;
    }
    .gantt-row {
      display: grid;
      grid-template-columns: 112px minmax(0, 1fr) 54px;
      align-items: center;
      gap: 8px;
      padding: 4px 0;
      font-size: 12px;
    }
    .gantt-track { position: relative; height: 10px; background: var(--glass-pill-bg); border-radius: 999px; }
    .gantt-bar { position: absolute; top: 0; bottom: 0; border-radius: 999px; background: var(--ok-dot); }
    .gantt-bar.failed, .gantt-bar.timed_out { background: var(--err-dot); }
    .gantt-bar.running { background: var(--run-dot); }

    /* MEMORY */
    .mem-search-wrap { position: relative; display: flex; align-items: center; }
    .mem-search-wrap .side-search { width: 100%; padding-right: 26px; }
    .mem-search-clear {
      position: absolute;
      right: 6px;
      border: 0;
      background: transparent;
      color: var(--ink-3);
      font-size: 13px;
      padding: 2px 5px;
      border-radius: 6px;
    }
    .mem-search-clear:hover { color: var(--ink); background: var(--glass-pill-bg); }
    .mem-facet-lbl {
      font-size: 11px;
      font-weight: 600;
      text-transform: uppercase;
      letter-spacing: 0.04em;
      color: var(--ink-3);
      margin: 6px 2px 2px;
    }
    .mem-pills, .mem-tag-chips {
      display: flex;
      flex-wrap: wrap;
      gap: 4px;
      max-height: 92px;
      overflow-y: auto;
    }
    .mem-pill {
      display: inline-flex;
      align-items: center;
      gap: 5px;
      border: 1px solid var(--line);
      background: var(--surface-tint);
      color: var(--ink-2);
      border-radius: 999px;
      padding: 3px 9px;
      font-size: 11.5px;
      font-weight: 500;
    }
    .mem-pill:hover { border-color: var(--line-strong); color: var(--ink); }
    .mem-pill.active {
      background: var(--accent-soft);
      border-color: var(--accent-line);
      color: var(--accent);
      font-weight: 600;
    }
    .mem-pill.lock { border-style: dashed; color: var(--warn); }
    .mem-ns-scroll { max-height: 220px; min-height: 90px; overflow-y: auto; }
    .mem-lock-bar {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 10px;
      padding: 8px 12px;
      border-radius: 12px;
      background: var(--surface-tint);
      border: 1px dashed var(--line-strong);
      font-size: var(--text-sub);
      color: var(--ink-2);
    }
    .mem-list-wrap {
      flex: 1 1 auto;
      min-height: 0;
      display: flex;
      flex-direction: column;
      gap: 8px;
    }
    .mem-cards {
      flex: 1 1 auto;
      min-height: 0;
      display: flex;
      flex-direction: column;
      gap: 8px;
      overflow-y: auto;
      padding-right: 4px;
    }
    .mem-card {
      padding: 13px 15px;
      border-radius: 13px;
      background: var(--surface-plain);
      border: 1px solid var(--line);
      cursor: pointer;
      transition: border-color 130ms var(--ease), background-color 130ms var(--ease);
    }
    .mem-card:hover { border-color: var(--line-strong); }
    .mem-card.sel { border-color: var(--accent); background: var(--accent-soft); }
    .mem-head {
      display: flex;
      align-items: baseline;
      justify-content: space-between;
      gap: 10px;
      margin-bottom: 4px;
    }
    .mem-title { font-size: 13.5px; font-weight: 620; color: var(--ink); }
    .mem-snippet {
      margin: 0 0 8px;
      color: var(--ink-2);
      font-size: var(--text-sub);
      line-height: 1.45;
      display: -webkit-box;
      -webkit-line-clamp: 3;
      -webkit-box-orient: vertical;
      overflow: hidden;
    }
    .mem-meta-row {
      display: flex;
      align-items: center;
      flex-wrap: wrap;
      gap: 6px;
      font-size: 11.5px;
      color: var(--ink-3);
    }
    .mem-pager {
      display: flex;
      align-items: center;
      justify-content: space-between;
      padding: 4px 2px 0;
    }
    .mem-edge-filters {
      position: absolute;
      top: 12px;
      left: 12px;
      z-index: 10;
      display: flex;
      gap: 2px;
      padding: 3px;
      border-radius: 999px;
    }
    .mem-graph-svg { position: absolute; top: 0; left: 0; transform-origin: 0 0; }
    .mem-edge { fill: none; stroke: var(--mem-edge); stroke-width: 1.45; transition: opacity 150ms var(--ease), stroke 150ms var(--ease); }
    .mem-edge.supersedes { stroke-dasharray: 4 3; stroke: var(--warn-dot); stroke-opacity: 0.9; }
    .mem-edge.evidence { stroke: var(--ok-dot); stroke-opacity: 0.9; }
    .mem-edge.shared_tag { stroke-dasharray: 2 3; opacity: 0.65; }
    .mem-edge.hot { stroke: var(--conduit-hot); stroke-width: 2.2; opacity: 1; }
    .mem-edge.dim { opacity: 0.34; }
    .mem-node { cursor: pointer; transition: opacity 150ms var(--ease); }
    .mem-node rect.m-box { fill: var(--mem-node-bg); stroke: var(--mem-node-border); stroke-width: 1.5; }
    .mem-node.kind-evidence rect.m-box { stroke: var(--ok-dot); stroke-width: 1.75; }
    .mem-node.kind-entity rect.m-box { stroke-dasharray: 4 2; }
    .mem-node:hover rect.m-box { stroke: var(--accent); }
    .mem-node.selected rect.m-box { stroke: var(--accent); stroke-width: 2.3; fill: var(--accent-soft); }
    .mem-node.dim { opacity: 0.78; }
    .mem-node text.m-label {
      fill: var(--ink);
      font-family: var(--font-mono);
      font-weight: 560;
      pointer-events: none;
    }
    .mem-md { font-size: 13px; line-height: 1.55; color: var(--ink); word-break: break-word; }
    .mem-md h1, .mem-md h2, .mem-md h3, .mem-md h4 { margin: 10px 0 4px; font-weight: 650; }
    .mem-md h1 { font-size: 16px; }
    .mem-md h2 { font-size: 14.5px; }
    .mem-md h3, .mem-md h4 { font-size: 13.5px; }
    .mem-md p { margin: 0 0 8px; }
    .mem-md ul, .mem-md ol { margin: 0 0 8px; padding-left: 18px; }
    .mem-md li { margin: 2px 0; }
    .mem-md blockquote { margin: 6px 0; padding: 4px 10px; border-left: 3px solid var(--accent-line); color: var(--ink-2); }
    .mem-md code { font-family: var(--font-mono); font-size: 12px; background: var(--code-bg); padding: 1px 4px; border-radius: 5px; }
    .mem-md pre { margin: 6px 0; padding: 9px 10px; background: var(--code-bg); border: 1px solid var(--line); border-radius: 9px; overflow-x: auto; font-family: var(--font-mono); font-size: 12px; }
    .mem-md pre code { background: transparent; padding: 0; }
    .mem-md a { color: var(--accent); text-decoration: underline; text-underline-offset: 2px; }
    .stat-grid {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(150px, 1fr));
      gap: 10px;
      margin-bottom: 12px;
    }
    .stat-card {
      padding: 12px 14px;
      border-radius: 13px;
      background: var(--surface-plain);
      border: 1px solid var(--line);
    }
    .stat-val { font-size: 20px; font-weight: 660; color: var(--ink); font-variant-numeric: tabular-nums; }
    .stat-lbl { font-size: 11.5px; color: var(--ink-3); margin-top: 2px; }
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
    .confirm-bar {
      display: flex;
      align-items: center;
      flex-wrap: wrap;
      gap: 8px;
      margin-top: 10px;
      padding: 8px 10px;
      border-radius: 10px;
      background: var(--surface-tint);
      border: 1px solid var(--line);
      font-size: var(--text-sub);
    }

    /* Drawer / Command Palette / Tooltip / Toast */
    .backdrop {
      position: fixed;
      inset: 0;
      z-index: 80;
      background: rgba(11, 13, 18, 0.36);
      backdrop-filter: blur(6px);
      display: flex;
      justify-content: center;
      align-items: flex-start;
      padding-top: 14vh;
    }
    .backdrop.end { justify-content: flex-end; align-items: stretch; padding: 12px; }
    .drawer-sheet {
      width: min(460px, 100%);
      border-radius: var(--radius-panel);
      padding: 20px;
      overflow-y: auto;
      display: flex;
      flex-direction: column;
      gap: 14px;
    }
    .cmd-sheet { width: min(560px, 92vw); border-radius: 18px; overflow: hidden; }
    .cmd-top {
      display: flex;
      align-items: center;
      gap: 8px;
      padding: 12px 16px;
      border-bottom: 1px solid var(--line);
    }
    .cmd-input { flex: 1; border: 0; background: transparent; outline: none; font-size: 15px; color: var(--ink); }
    .cmd-list { max-height: 320px; overflow-y: auto; padding: 6px; }
    .cmd-opt {
      display: flex;
      align-items: center;
      justify-content: space-between;
      width: 100%;
      border: 0;
      border-radius: 10px;
      background: transparent;
      padding: 8px 12px;
      text-align: left;
      font-size: var(--text-sub);
      color: var(--ink);
    }
    .cmd-opt:hover, .cmd-opt.active { background: var(--accent-soft); color: var(--accent); }
    .tooltip {
      position: fixed;
      z-index: 90;
      pointer-events: none;
      padding: 6px 10px;
      border-radius: 9px;
      font-size: var(--text-sub);
      white-space: nowrap;
    }
    .toast {
      position: fixed;
      bottom: 18px;
      right: 18px;
      z-index: 95;
      padding: 8px 14px;
      border-radius: 999px;
      font-size: var(--text-sub);
      font-weight: 500;
    }
    .toast.err { color: var(--err); }
    .meter { width: 110px; height: 6px; border-radius: 999px; background: var(--glass-pill-bg); overflow: hidden; }
    .meter-fill { height: 100%; background: var(--accent-fill); border-radius: 999px; }
    .toolbar { display: flex; align-items: center; flex-wrap: wrap; gap: 8px; }

    @media (max-width: 760px) {
      html, body { width: 100%; max-width: 100vw; overflow: hidden; }
      body { height: 100dvh; }
      .app {
        grid-template-columns: minmax(0, 1fr);
        grid-template-rows: auto minmax(0, 1fr);
        height: 100dvh;
        gap: 8px;
        padding:
          calc(8px + env(safe-area-inset-top))
          calc(8px + env(safe-area-inset-right))
          calc(8px + env(safe-area-inset-bottom))
          calc(8px + env(safe-area-inset-left));
      }
      .rail {
        flex-direction: row;
        align-items: center;
        justify-content: space-between;
        padding: 5px 7px;
        gap: 4px;
        border-radius: 14px;
        width: 100%;
        min-width: 0;
        overflow-x: auto;
      }
      .rail-brand { width: 30px; height: 30px; margin-bottom: 0; flex: 0 0 auto; }
      .rail-brand svg { width: 28px; height: 28px; border-radius: 8px; }
      .rail-nav { flex-direction: row; flex: 1 1 auto; justify-content: center; gap: 2px; min-width: 0; }
      .rail-util {
        flex-direction: row;
        padding-top: 0;
        padding-left: 5px;
        border-top: 0;
        border-left: 1px solid var(--line);
        width: auto;
        gap: 2px;
        flex: 0 0 auto;
      }
      .rail-btn { width: 32px; height: 32px; border-radius: 9px; flex: 0 0 auto; }
      .rail-btn svg { width: 17px; height: 17px; }
      .rail-btn[data-dot="warn"]::after, .rail-btn[data-dot="err"]::after { top: 5px; right: 5px; }
      .rail-btn[data-tip]:hover::before { display: none; }

      .stage { height: 100%; min-width: 0; min-height: 0; overflow: hidden; }
      .space {
        flex-direction: column;
        overflow-y: auto;
        overflow-x: hidden;
        gap: 10px;
        padding-right: 0;
        -webkit-overflow-scrolling: touch;
      }
      .home-wrap { padding: 12px 10px 22px; gap: 18px; }
      .home-hero {
        flex-direction: column;
        align-items: stretch;
        gap: 14px;
        padding-bottom: 14px;
      }
      .home-ring-group { gap: 14px; align-items: center; }
      .health-ring { width: 68px; height: 68px; }
      .home-title { font-size: 20px; }
      .home-sub { font-size: 12.5px; }
      .home-stats {
        display: grid;
        grid-template-columns: repeat(2, minmax(0, 1fr));
        gap: 10px 14px;
      }
      .h-stat { border-left: 0; padding: 0; }
      .h-stat-v { font-size: 17px; }
      .sec-row { flex-wrap: wrap; gap: 8px; }
      .attn-grid { grid-template-columns: minmax(0, 1fr); gap: 8px; }
      .attn-row { padding: 11px 12px; gap: 10px; }
      .domain-cards { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }
      .dom-card { padding: 11px 12px; }

      .side-sheet, .inspector-sheet {
        width: 100%;
        flex: 0 0 auto;
        padding: 12px;
        border-radius: 14px;
        max-height: none;
        overflow-y: visible;
      }
      .side-list { max-height: 156px; }
      .assets-center, .wb-main { flex: 0 0 auto; width: 100%; min-width: 0; }
      .capsule-bar {
        flex-direction: column;
        align-items: stretch;
        gap: 8px;
      }
      .capsule-bar > div { flex-wrap: wrap; max-width: 100%; }
      .capsule-group { max-width: 100%; overflow-x: auto; -webkit-overflow-scrolling: touch; }
      .cap-btn { height: 28px; padding: 0 10px; font-size: 12px; }
      .graph-canvas { flex: 0 0 360px; height: 360px; width: 100%; border-radius: 14px; }
      .mem-edge-filters {
        top: 8px;
        left: 8px;
        right: 8px;
        max-width: calc(100% - 16px);
        overflow-x: auto;
        flex-wrap: nowrap;
        -webkit-overflow-scrolling: touch;
      }
      .graph-note {
        left: 10px;
        right: 10px;
        bottom: 48px;
        font-size: 11px;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .graph-hud { bottom: 8px; right: 8px; padding: 3px 5px; }
      .table-scroll {
        flex: 0 0 auto;
        max-width: 100%;
        overflow-x: auto;
        -webkit-overflow-scrolling: touch;
        border-radius: 14px;
      }
      .table-scroll.hug { max-height: none; }
      table.dt th, table.dt td { padding: 8px 10px; font-size: 12.5px; }

      .wb-editor-card { flex: 0 0 220px; min-height: 190px; border-radius: 14px; }
      .wb-top { flex-wrap: wrap; padding: 6px 8px; gap: 6px; }
      .wb-tabs { width: 100%; }
      .wb-lower { flex: 0 0 auto; }
      .wb-lower-body { flex-direction: column; min-height: 260px; border-radius: 14px; }
      .wb-lower-main { max-height: 360px; overflow: auto; }
      .op-insp { width: auto; flex: 0 0 auto; margin: 8px; }
      .exp-row { grid-template-columns: minmax(140px, 1fr) 72px minmax(90px, 1fr); gap: 6px; }
      .diff-grid { grid-template-columns: minmax(0, 1fr); padding: 10px; }

      #pipe-search { width: 100% !important; min-width: 0; flex: 1 1 100%; }

      .mem-list-wrap { flex: 0 0 auto; }
      .mem-cards { overflow-y: visible; padding-right: 0; }
      .mem-head { flex-direction: column; align-items: flex-start; gap: 2px; }
      .mem-ns-scroll { max-height: 112px; min-height: 52px; }
      .mem-pills, .mem-tag-chips { max-height: 68px; }
      .mem-lock-bar { flex-wrap: wrap; }
      .stat-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }

      .backdrop { padding-top: 8vh; }
      .backdrop.end { padding: 8px; }
      .drawer-sheet { width: 100%; padding: 14px; }
      .cmd-sheet { width: calc(100vw - 16px); }
      .toast { right: 12px; left: 12px; bottom: calc(12px + env(safe-area-inset-bottom)); text-align: center; }
    }

    @media (prefers-reduced-motion: reduce) {
      *, *::before, *::after { transition: none !important; }
    }
    """#
}
