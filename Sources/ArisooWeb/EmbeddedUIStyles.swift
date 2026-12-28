enum EmbeddedUIStyles {
  static let css = #"""
    [hidden] { display: none !important; }

    :root {
      color-scheme: light;
      /* Opaque neutral content layer */
      --canvas: #F6F6F8;
      --surface: #FFFFFF;
      --surface-elevated: #FFFFFF;
      --surface-sunken: #EEEFF3;

      /* Floating chrome layer ONLY */
      --glass-bg: rgba(250, 250, 252, 0.80);
      --glass-bg-strong: rgba(255, 255, 255, 0.92);
      --glass-border: rgba(17, 17, 24, 0.09);
      --glass-border-strong: rgba(17, 17, 24, 0.14);
      --glass-spec: rgba(255, 255, 255, 0.88);
      --glass-blur: 18px;
      --glass-pill-bg: rgba(17, 17, 24, 0.05);
      --glass-shadow: 0 2px 8px rgba(17, 17, 24, 0.05), 0 1px 2px rgba(17, 17, 24, 0.04);
      --pop-shadow: 0 12px 32px rgba(17, 17, 24, 0.14), 0 2px 6px rgba(17, 17, 24, 0.06);

      /* Ink & hairlines (WCAG AA+ >= 4.5:1 on #FFFFFF and #F6F6F8) */
      --ink: #141418;
      --ink-2: #4B4E5A;
      --ink-3: #5C606E;
      --line: rgba(17, 17, 24, 0.09);
      --line-strong: rgba(17, 17, 24, 0.16);

      /* Single restrained lavender-indigo accent */
      --accent: #4F4EC7;
      --accent-fill: #5B5BD6;
      --accent-hover: #4F4EC7;
      --accent-soft: rgba(91, 91, 214, 0.10);
      --accent-line: rgba(91, 91, 214, 0.34);
      --accent-contrast: #FFFFFF;

      /* Semantic status ONLY */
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

      /* Graph & syntax */
      --conduit: rgba(75, 78, 90, 0.34);
      --conduit-hot: #5B5BD6;
      --mem-edge: rgba(75, 78, 90, 0.48);
      --mem-node-bg: #FFFFFF;
      --mem-node-border: rgba(17, 17, 24, 0.30);
      --halo: #F6F6F8;
      --code-bg: #F1F2F6;
      --syn-kw: #4F4EC7;
      --syn-fn: #075985;
      --syn-str: #166534;
      --syn-num: #92400E;
      --syn-com: #5C606E;

      /* Typography & rhythm (4/8/12/16/24/32px scale) */
      --font-sans: -apple-system, BlinkMacSystemFont, "SF Pro Text", "SF Pro Display", system-ui, sans-serif;
      --font-mono: "SF Mono", ui-monospace, Menlo, monospace;
      --text-title: 18px;
      --text-base: 14px;
      --text-sub: 13px;
      --text-micro: 11px;

      /* Concentric radii (child <= parent) */
      --radius-ctl: 8px;
      --radius-node: 10px;
      --radius-panel: 12px;
      --radius-sheet: 18px;

      /* Motion (compositor-only) */
      --ease-out: cubic-bezier(0.22, 1, 0.36, 1);
      --ease-sheet: cubic-bezier(0.32, 0.72, 0, 1);
      --dur-fast: 120ms;
      --dur-base: 180ms;
      --dur-sheet: 260ms;

      /* Artesian Spillway Profile v3.0.0 design tokens (Light — WCAG 2.2 AA+) */
      --at-cerulean: #0B7FA0;
      --at-cerulean-text: #096D8C;
      --at-teal: #0B5D54;
      --at-teal-text: #0B5D54;
      --at-tier-t0-fg: #2E3338; --at-tier-t0-bg: #E9E7E0; --at-tier-t0-stroke: #B8B2A3;
      --at-tier-t1-fg: #075E78; --at-tier-t1-bg: #E1F1F5; --at-tier-t1-stroke: #88C9D9;
      --at-tier-t2-fg: #0B5D54; --at-tier-t2-bg: #DFF2EE; --at-tier-t2-stroke: #7DC4BA;
      --at-tier-t3-fg: #1A3A52; --at-tier-t3-bg: #DFE9F0; --at-tier-t3-stroke: #94B2C9;
      --at-tier-t4-fg: #4A525A; --at-tier-t4-bg: #ECEAE3; --at-tier-t4-stroke: #C8C3B6;
      --at-tier-t4-dot-opacity: 0.75; /* #4A525A@0.75 on #ECEAE3 -> #72787C = 3.72:1 (on #FFFFFF = 4.16:1) */
      --at-status-human-fg: #1A5C38; --at-status-human-bg: #DCF0E4;
      --at-status-machine-fg: #075E78; --at-status-machine-bg: #E1F1F5;
      --at-status-unverified-fg: #7A4B08; --at-status-unverified-bg: #F7ECD4;
      --at-status-stale-fg: #8A3B12; --at-status-stale-bg: #F8E5D8;
      --at-status-contradicts-fg: #8F1D1D; --at-status-contradicts-bg: #F9DFDF;
      --at-status-immutable-fg: #5C3D1E; --at-status-immutable-bg: #F0E6DA;
    }

    :root[data-theme="dark"] {
      color-scheme: dark;
      --canvas: #0F1014;
      --surface: #17181F;
      --surface-elevated: #1E2029;
      --surface-sunken: #121318;

      --glass-bg: rgba(23, 24, 31, 0.80);
      --glass-bg-strong: rgba(30, 32, 41, 0.92);
      --glass-border: rgba(255, 255, 255, 0.09);
      --glass-border-strong: rgba(255, 255, 255, 0.16);
      --glass-spec: rgba(255, 255, 255, 0.10);
      --glass-pill-bg: rgba(255, 255, 255, 0.06);
      --glass-shadow: 0 2px 8px rgba(0, 0, 0, 0.32), 0 1px 2px rgba(0, 0, 0, 0.24);
      --pop-shadow: 0 16px 40px rgba(0, 0, 0, 0.52);

      --ink: #F3F4F7;
      --ink-2: #B4B8C5;
      --ink-3: #8E93A4;
      --line: rgba(255, 255, 255, 0.09);
      --line-strong: rgba(255, 255, 255, 0.16);

      --accent: #98A1FA;
      --accent-fill: #5B5BD6;
      --accent-hover: #6E6EE0;
      --accent-soft: rgba(129, 140, 248, 0.14);
      --accent-line: rgba(152, 161, 250, 0.40);
      --accent-contrast: #FFFFFF;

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
      --skip-dot: #2D3140;

      --conduit: rgba(180, 184, 197, 0.26);
      --conduit-hot: #98A1FA;
      --mem-edge: rgba(180, 184, 197, 0.44);
      --mem-node-bg: #1E2029;
      --mem-node-border: rgba(255, 255, 255, 0.28);
      --halo: #0F1014;
      --code-bg: #121318;
      --syn-kw: #98A1FA;
      --syn-fn: #7DD3FC;
      --syn-str: #86EFAC;
      --syn-num: #FCD34D;
      --syn-com: #8E93A4;

      /* Artesian Spillway Profile v3.0.0 design tokens (Dark — WCAG 2.2 AAA) */
      --at-cerulean: #25B8D9;
      --at-cerulean-text: #25B8D9;
      --at-teal: #74DEC9;
      --at-teal-text: #74DEC9;
      --at-tier-t0-fg: #D4D8DC; --at-tier-t0-bg: #22272B; --at-tier-t0-stroke: #49525A;
      --at-tier-t1-fg: #82E6F5; --at-tier-t1-bg: #0F2B34; --at-tier-t1-stroke: #1F748B;
      --at-tier-t2-fg: #74DEC9; --at-tier-t2-bg: #0E2B2A; --at-tier-t2-stroke: #1D736B;
      --at-tier-t3-fg: #A7CBE3; --at-tier-t3-bg: #162633; --at-tier-t3-stroke: #3C6382;
      --at-tier-t4-fg: #9AA3AC; --at-tier-t4-bg: #1B2024; --at-tier-t4-stroke: #323940;
      --at-tier-t4-dot-opacity: 0.75; /* #9AA3AC@0.75 on #1B2024 -> #7A828A = 4.21:1 (on #17181F = 4.43:1) */
      --at-status-human-fg: #8CE0AE; --at-status-human-bg: #0E2A1B;
      --at-status-machine-fg: #82E6F5; --at-status-machine-bg: #0F2B34;
      --at-status-unverified-fg: #F4CE74; --at-status-unverified-bg: #2E2209;
      --at-status-stale-fg: #F7B283; --at-status-stale-bg: #311C0E;
      --at-status-contradicts-fg: #F6A0A0; --at-status-contradicts-bg: #331415;
      --at-status-immutable-fg: #DEC09E; --at-status-immutable-bg: #2C2217;
    }

    @media (prefers-color-scheme: dark) {
      :root:not([data-theme="light"]) {
        color-scheme: dark;
        --canvas: #0F1014;
        --surface: #17181F;
        --surface-elevated: #1E2029;
        --surface-sunken: #121318;
        --glass-bg: rgba(23, 24, 31, 0.80);
        --glass-bg-strong: rgba(30, 32, 41, 0.92);
        --glass-border: rgba(255, 255, 255, 0.09);
        --glass-border-strong: rgba(255, 255, 255, 0.16);
        --glass-spec: rgba(255, 255, 255, 0.10);
        --glass-pill-bg: rgba(255, 255, 255, 0.06);
        --glass-shadow: 0 2px 8px rgba(0, 0, 0, 0.32), 0 1px 2px rgba(0, 0, 0, 0.24);
        --pop-shadow: 0 16px 40px rgba(0, 0, 0, 0.52);
        --ink: #F3F4F7;
        --ink-2: #B4B8C5;
        --ink-3: #8E93A4;
        --line: rgba(255, 255, 255, 0.09);
        --line-strong: rgba(255, 255, 255, 0.16);
        --accent: #98A1FA;
        --accent-fill: #5B5BD6;
        --accent-hover: #6E6EE0;
        --accent-soft: rgba(129, 140, 248, 0.14);
        --accent-line: rgba(152, 161, 250, 0.40);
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
        --skip-dot: #2D3140;
        --conduit: rgba(180, 184, 197, 0.26);
        --conduit-hot: #98A1FA;
        --mem-edge: rgba(180, 184, 197, 0.44);
        --mem-node-bg: #1E2029;
        --mem-node-border: rgba(255, 255, 255, 0.28);
        --halo: #0F1014;
        --code-bg: #121318;
        --syn-kw: #98A1FA;
        --syn-fn: #7DD3FC;
        --syn-str: #86EFAC;
        --syn-num: #FCD34D;
        --syn-com: #8E93A4;

        /* Artesian Spillway Profile v3.0.0 design tokens (Dark — WCAG 2.2 AAA) */
        --at-cerulean: #25B8D9;
        --at-cerulean-text: #25B8D9;
        --at-teal: #74DEC9;
        --at-teal-text: #74DEC9;
        --at-tier-t0-fg: #D4D8DC; --at-tier-t0-bg: #22272B; --at-tier-t0-stroke: #49525A;
        --at-tier-t1-fg: #82E6F5; --at-tier-t1-bg: #0F2B34; --at-tier-t1-stroke: #1F748B;
        --at-tier-t2-fg: #74DEC9; --at-tier-t2-bg: #0E2B2A; --at-tier-t2-stroke: #1D736B;
        --at-tier-t3-fg: #A7CBE3; --at-tier-t3-bg: #162633; --at-tier-t3-stroke: #3C6382;
        --at-tier-t4-fg: #9AA3AC; --at-tier-t4-bg: #1B2024; --at-tier-t4-stroke: #323940;
        --at-tier-t4-dot-opacity: 0.75;
        --at-status-human-fg: #8CE0AE; --at-status-human-bg: #0E2A1B;
        --at-status-machine-fg: #82E6F5; --at-status-machine-bg: #0F2B34;
        --at-status-unverified-fg: #F4CE74; --at-status-unverified-bg: #2E2209;
        --at-status-stale-fg: #F7B283; --at-status-stale-bg: #311C0E;
        --at-status-contradicts-fg: #F6A0A0; --at-status-contradicts-bg: #331415;
        --at-status-immutable-fg: #DEC09E; --at-status-immutable-bg: #2C2217;
      }
    }

    *, *::before, *::after { box-sizing: border-box; }
    html, body { height: 100%; margin: 0; padding: 0; background: var(--canvas); }
    @media (display-mode: standalone) {
      html, body, .app {
        position: fixed;
        inset: 0;
        width: 100%;
        height: 100%;
        overflow: hidden;
      }
    }
    body {
      font-family: var(--font-sans);
      font-size: var(--text-base);
      line-height: 1.45;
      color: var(--ink);
      background: var(--canvas);
      -webkit-font-smoothing: subpixel-antialiased;
      -moz-osx-font-smoothing: auto;
      overflow: hidden;
    }
    :root[data-theme="dark"] body {
      -webkit-font-smoothing: antialiased;
      -moz-osx-font-smoothing: grayscale;
    }
    @media (prefers-color-scheme: dark) {
      :root:not([data-theme="light"]) body {
        -webkit-font-smoothing: antialiased;
        -moz-osx-font-smoothing: grayscale;
      }
    }
    button, input, textarea { font: inherit; color: inherit; }
    button {
      cursor: pointer;
      touch-action: manipulation;
      -webkit-tap-highlight-color: transparent;
    }
    button:active:not(:disabled) { transform: scale(0.97); }
    :focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
    .mono { font-family: var(--font-mono); }
    .num { font-variant-numeric: tabular-nums; }
    .muted { color: var(--ink-2); }
    .dim { color: var(--ink-3); }
    .err-text { color: var(--err); }
    .null-val { color: var(--ink-3); font-style: italic; }

    /* Liquid Glass Material (floating navigation & control chrome ONLY) */
    .glass {
      background: var(--glass-bg);
      backdrop-filter: blur(var(--glass-blur)) saturate(170%);
      -webkit-backdrop-filter: blur(var(--glass-blur)) saturate(170%);
      border: 1px solid var(--glass-border);
      box-shadow: inset 0 1px 0 var(--glass-spec), var(--glass-shadow);
    }
    .glass-strong {
      background: var(--glass-bg-strong);
      backdrop-filter: blur(20px) saturate(180%);
      -webkit-backdrop-filter: blur(20px) saturate(180%);
      border: 1px solid var(--glass-border-strong);
      box-shadow: inset 0 1px 0 var(--glass-spec), var(--pop-shadow);
    }

    /* App Shell */
    .app {
      display: grid;
      grid-template-columns: 60px minmax(0, 1fr);
      gap: 12px;
      height: 100dvh;
      width: 100%;
      padding:
        calc(12px + env(safe-area-inset-top))
        calc(12px + env(safe-area-inset-right))
        calc(12px + env(safe-area-inset-bottom))
        calc(12px + env(safe-area-inset-left));
    }
    main { width: 100%; max-width: none; }

    /* Mobile-only chrome hidden on Tablet & Desktop */
    .mobile-topbar,
    .bottom-bar { display: none; }

    /* Floating Left Icon Rail */
    .rail {
      border-radius: var(--radius-panel);
      display: flex;
      flex-direction: column;
      align-items: center;
      padding: 12px 0;
      gap: 8px;
      z-index: 30;
    }
    .brand-home-btn {
      padding: 0;
      border: 0;
      background: transparent;
      border-radius: 9px;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      flex-shrink: 0;
      transition: transform var(--dur-fast) var(--ease-out), box-shadow var(--dur-fast) var(--ease-out), opacity var(--dur-fast) var(--ease-out);
    }
    .brand-home-btn:focus-visible {
      outline: 2px solid var(--accent);
      outline-offset: 2px;
    }
    .brand-home-btn:active:not(:disabled) { transform: scale(0.95); }
    .mobile-brand-btn svg { width: 28px; height: 28px; border-radius: 7px; display: block; }
    .rail-brand {
      width: 38px;
      height: 38px;
      display: flex;
      align-items: center;
      justify-content: center;
      margin-bottom: 6px;
      flex: 0 0 auto;
    }
    .rail-brand svg {
      width: 36px;
      height: 36px;
      border-radius: 9px;
      box-shadow: var(--glass-shadow);
    }
    .rail-nav {
      display: flex;
      flex-direction: column;
      align-items: center;
      gap: 6px;
      flex: 0 0 auto;
    }
    .rail-sep {
      width: 28px;
      height: 1px;
      background: var(--line);
      flex: 0 0 auto;
      margin: 2px 0;
    }
    .rail-plugins {
      display: flex;
      flex-direction: column;
      align-items: center;
      gap: 6px;
      flex: 1 1 auto;
      min-height: 0;
      overflow-y: auto;
      scrollbar-width: none;
    }
    .rail-plugins::-webkit-scrollbar { display: none; }
    .rail-plugin-btn .rail-plugin-status {
      position: absolute;
      bottom: 6px;
      right: 6px;
      width: 6px;
      height: 6px;
      border-radius: 50%;
      background: var(--ink-3);
      border: 1px solid var(--surface);
      pointer-events: none;
    }
    .rail-plugin-btn .rail-plugin-status.ok { background: var(--ok-dot); }
    .rail-plugin-btn .rail-plugin-status.warn { background: var(--warn-dot); }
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
      border-radius: var(--radius-node);
      background: transparent;
      color: var(--ink-2);
      display: flex;
      align-items: center;
      justify-content: center;
      transition: background-color var(--dur-fast) var(--ease-out), color var(--dur-fast) var(--ease-out), border-color var(--dur-fast) var(--ease-out), transform var(--dur-fast) var(--ease-out);
    }
    .rail-btn svg { width: 19px; height: 19px; flex-shrink: 0; }
    .rail-btn[aria-selected="true"], .rail-btn.active {
      color: var(--accent);
      background: var(--accent-soft);
      border-color: var(--accent-line);
    }
    .rail-btn[data-dot="warn"]::after {
      content: "";
      position: absolute;
      top: 7px;
      right: 7px;
      width: 6px;
      height: 6px;
      border-radius: 50%;
      background: var(--warn-dot);
    }
    .rail-btn[data-dot="err"]::after {
      content: "";
      position: absolute;
      top: 7px;
      right: 7px;
      width: 6px;
      height: 6px;
      border-radius: 50%;
      background: var(--err-dot);
    }

    /* Main Stage */
    .stage {
      min-width: 0;
      min-height: 0;
      height: 100%;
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
    .space.scroll {
      overflow-y: auto;
      padding-right: 4px;
      scroll-padding-bottom: 16px;
      overscroll-behavior: contain;
    }

    /* Supporting Sidebars & Inspectors (Opaque content layer per Apple HIG) */
    .side-sheet {
      width: 228px;
      flex: 0 0 228px;
      border-radius: var(--radius-panel);
      padding: 16px 12px;
      display: flex;
      flex-direction: column;
      gap: 10px;
      overflow-y: auto;
      overscroll-behavior: contain;
      background: var(--surface);
      backdrop-filter: none;
      -webkit-backdrop-filter: none;
      border: 1px solid var(--line);
      box-shadow: none;
      min-width: 0;
    }
    .side-sheet.in-sheet,
    .inspector-sheet.in-sheet {
      width: 100%;
      flex: 1 1 auto;
      border: 0;
      padding: 0;
      background: transparent;
      border-radius: 0;
      box-shadow: none;
      max-height: none;
      overflow: visible;
    }
    .side-title {
      margin: 0 4px;
      font-size: 16px;
      font-weight: 650;
      letter-spacing: -0.02em;
      color: var(--ink);
      text-wrap: balance;
    }
    .side-search {
      width: 100%;
      height: 32px;
      padding: 0 10px;
      border: 1px solid var(--line);
      border-radius: var(--radius-ctl);
      background: var(--surface-sunken);
      color: var(--ink);
      font-size: var(--text-sub);
      outline: none;
      transition: border-color var(--dur-fast) var(--ease-out), background-color var(--dur-fast) var(--ease-out);
    }
    .side-search:focus {
      border-color: var(--accent);
      background: var(--surface);
    }
    .side-list {
      display: flex;
      flex-direction: column;
      gap: 2px;
      overflow-y: auto;
      min-height: 0;
      flex: 1 1 auto;
      overscroll-behavior: contain;
    }
    .side-item {
      display: flex;
      align-items: center;
      gap: 8px;
      width: 100%;
      border: 0;
      border-radius: var(--radius-ctl);
      background: transparent;
      padding: 7px 9px;
      font-size: var(--text-sub);
      font-weight: 500;
      color: var(--ink-2);
      text-align: left;
      overflow: hidden;
      min-width: 0;
      transition: background-color var(--dur-fast) var(--ease-out), color var(--dur-fast) var(--ease-out), transform var(--dur-fast) var(--ease-out);
    }
    .side-item > span:first-of-type {
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
      flex: 1 1 auto;
      min-width: 0;
    }
    .side-item svg { width: 15px; height: 15px; flex: 0 0 auto; opacity: 0.85; }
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
      min-width: 0;
    }
    .capsule-group, .seg {
      display: inline-flex;
      flex-wrap: nowrap;
      align-items: center;
      gap: 2px;
      padding: 4px;
      border-radius: 999px;
      max-width: 100%;
      overflow-x: auto;
      scrollbar-width: none;
      -webkit-overflow-scrolling: touch;
    }
    .capsule-group::-webkit-scrollbar, .seg::-webkit-scrollbar { display: none; }
    .capsule-group > button, .seg > button { flex: 0 0 auto; white-space: nowrap; }
    .cap-btn {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      flex: 0 0 auto;
      gap: 6px;
      height: 30px;
      padding: 0 12px;
      border: 0;
      border-radius: 999px;
      background: transparent;
      color: var(--ink-2);
      font-size: var(--text-sub);
      font-weight: 550;
      white-space: nowrap;
      transition: background-color var(--dur-fast) var(--ease-out), color var(--dur-fast) var(--ease-out), transform var(--dur-fast) var(--ease-out);
    }
    .cap-btn svg { width: 14px; height: 14px; flex: 0 0 auto; }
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
      padding: 0 12px;
      border: 1px solid var(--line-strong);
      border-radius: var(--radius-ctl);
      background: var(--surface);
      color: var(--ink);
      font-size: var(--text-sub);
      font-weight: 500;
      white-space: nowrap;
      transition: background-color var(--dur-fast) var(--ease-out), border-color var(--dur-fast) var(--ease-out), color var(--dur-fast) var(--ease-out), transform var(--dur-fast) var(--ease-out);
    }
    .btn:disabled { opacity: 0.45; cursor: not-allowed; }
    .btn.capsule { border-radius: 999px; }
    .btn.prominent {
      background: var(--accent-fill);
      border-color: var(--accent-fill);
      color: var(--accent-contrast);
      font-weight: 600;
      box-shadow: 0 1px 2px rgba(0, 0, 0, 0.08);
    }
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
    .btn.sm { height: 28px; padding: 0 10px; }
    .btn.ghost.flush { padding-left: 0; padding-right: 4px; }
    .icon-btn {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      min-width: 44px;
      min-height: 44px;
      border: 0;
      border-radius: var(--radius-ctl);
      background: transparent;
      color: var(--ink-2);
      transition: background-color var(--dur-fast) var(--ease-out), color var(--dur-fast) var(--ease-out), transform var(--dur-fast) var(--ease-out);
    }
    .icon-btn svg { width: 20px; height: 20px; flex-shrink: 0; }
    .field {
      display: flex;
      flex-direction: column;
      gap: 4px;
      font-size: var(--text-sub);
      color: var(--ink-2);
    }
    .input {
      height: 34px;
      padding: 0 10px;
      border: 1px solid var(--line-strong);
      border-radius: var(--radius-ctl);
      background: var(--surface);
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
      background: var(--surface);
      color: var(--ink);
      font-size: var(--text-sub);
      font-weight: 500;
      white-space: nowrap;
      transition: border-color var(--dur-fast) var(--ease-out), transform var(--dur-fast) var(--ease-out);
    }
    .lb-btn svg { width: 13px; height: 13px; color: var(--ink-2); flex-shrink: 0; }
    .lb-menu,
    .lb-menu.glass-strong {
      position: absolute;
      top: calc(100% + 6px);
      left: 0;
      right: auto;
      min-width: 100%;
      max-width: calc(100vw - 24px);
      max-height: 240px;
      overflow-y: auto;
      overscroll-behavior: contain;
      padding: 5px;
      border-radius: var(--radius-panel);
      background: #FFFFFF !important;
      backdrop-filter: none !important;
      -webkit-backdrop-filter: none !important;
      border: 1px solid var(--line-strong);
      box-shadow: var(--pop-shadow);
      z-index: 60;
    }
    :root[data-theme="dark"] .lb-menu,
    :root[data-theme="dark"] .lb-menu.glass-strong {
      background: #1E2029 !important;
    }
    @media (prefers-color-scheme: dark) {
      :root:not([data-theme="light"]) .lb-menu,
      :root:not([data-theme="light"]) .lb-menu.glass-strong {
        background: #1E2029 !important;
      }
    }
    .lb-menu.align-right { left: auto; right: 0; }
    .lb-opt {
      display: block;
      width: 100%;
      border: 0;
      border-radius: var(--radius-ctl);
      background: transparent;
      padding: 6px 10px;
      text-align: left;
      font-size: var(--text-sub);
      color: var(--ink);
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }
    .lb-opt.focused { background: var(--glass-pill-bg); }
    .lb-opt[aria-selected="true"] { background: var(--accent-soft); color: var(--accent); font-weight: 600; }

    /* Right Inspector Sheet (Opaque content layer per Apple HIG) */
    .inspector-sheet {
      width: 332px;
      flex: 0 0 332px;
      border-radius: var(--radius-panel);
      padding: 18px;
      display: flex;
      flex-direction: column;
      gap: 14px;
      overflow-y: auto;
      overscroll-behavior: contain;
      background: var(--surface);
      backdrop-filter: none;
      -webkit-backdrop-filter: none;
      border: 1px solid var(--line);
      box-shadow: none;
      min-width: 0;
    }
    .insp-top {
      display: flex;
      align-items: flex-start;
      justify-content: space-between;
      gap: 10px;
      padding-bottom: 12px;
      border-bottom: 1px solid var(--line);
      min-width: 0;
    }
    .insp-icon {
      width: 36px;
      height: 36px;
      border-radius: var(--radius-node);
      background: var(--surface-sunken);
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
      min-width: 0;
      overflow-wrap: anywhere;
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
      min-width: 0;
    }
    .kv-row:last-child { border-bottom: 0; }
    .kv-k { color: var(--ink-2); font-size: var(--text-sub); flex-shrink: 0; }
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
      background: var(--surface-sunken);
      border-radius: 999px;
      padding: 3px 10px;
      font-family: var(--font-mono);
      font-size: 12px;
      color: var(--accent);
      transition: background-color var(--dur-fast) var(--ease-out), border-color var(--dur-fast) var(--ease-out), transform var(--dur-fast) var(--ease-out);
    }
    .sql-preview {
      margin: 0;
      padding: 11px 12px;
      border-radius: var(--radius-node);
      background: var(--code-bg);
      border: 1px solid var(--line);
      font-family: var(--font-mono);
      font-size: 12px;
      line-height: 1.5;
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
      flex-wrap: wrap;
    }
    .insp-foot .btn { flex: 1 1 auto; }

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
      padding: 18px 24px 28px;
      display: flex;
      flex-direction: column;
      gap: 24px;
      min-width: 0;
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
    .home-ring-group { display: flex; align-items: center; gap: 20px; min-width: 0; }
    .health-ring { width: 82px; height: 82px; flex: 0 0 auto; }
    .home-title {
      margin: 0 0 4px;
      font-size: 24px;
      font-weight: 680;
      letter-spacing: -0.025em;
      color: var(--ink);
      text-wrap: balance;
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
    .sec-row h2 { margin: 0; font-size: var(--text-title); font-weight: 650; letter-spacing: -0.02em; text-wrap: balance; }
    .attn-grid {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(340px, 1fr));
      gap: 12px;
    }
    .attn-row {
      border-radius: var(--radius-panel);
      padding: 14px 16px;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      min-width: 0;
      background: var(--surface);
      border: 1px solid var(--line);
      overflow: hidden;
    }
    .attn-row > :first-child { min-width: 0; flex: 1 1 auto; }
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
    .attn-actions { display: flex; align-items: center; gap: 6px; flex: 0 0 auto; flex-wrap: nowrap; }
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
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
      text-align: left;
      min-width: 0;
      transition: border-color var(--dur-fast) var(--ease-out), background-color var(--dur-fast) var(--ease-out), transform var(--dur-fast) var(--ease-out);
    }
    .dom-card-top {
      display: flex;
      align-items: center;
      justify-content: space-between;
      width: 100%;
      gap: 8px;
      color: var(--ink);
      font-weight: 600;
      min-width: 0;
    }
    .dom-card-top > span:first-child { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 0; }
    .dom-card-meta { font-size: var(--text-sub); color: var(--ink-2); font-variant-numeric: tabular-nums; }

    /* Mobile compact cards for Home/Pipelines/Settings */
    .pipe-cards, .kv-cards {
      display: flex;
      flex-direction: column;
      gap: 8px;
      width: 100%;
      min-width: 0;
    }
    .pipe-card, .kv-card {
      display: flex;
      flex-direction: column;
      gap: 8px;
      padding: 12px 14px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
      min-width: 0;
      width: 100%;
      text-align: left;
    }
    .pipe-card.click { cursor: pointer; transition: border-color var(--dur-fast) var(--ease-out), background-color var(--dur-fast) var(--ease-out), transform var(--dur-fast) var(--ease-out); }
    .pipe-card.sel { border-color: var(--accent); background: var(--accent-soft); }
    .pipe-card-top {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 10px;
      min-width: 0;
    }
    .pipe-card-title {
      font-family: var(--font-mono);
      font-size: 13.5px;
      font-weight: 600;
      color: var(--ink);
      min-width: 0;
      overflow-wrap: anywhere;
      word-break: break-word;
      flex: 1 1 auto;
    }
    .pipe-card-meta {
      display: flex;
      align-items: center;
      justify-content: space-between;
      flex-wrap: wrap;
      gap: 8px;
      font-size: var(--text-sub);
      color: var(--ink-2);
      min-width: 0;
    }
    .pipe-strip {
      display: flex;
      align-items: center;
      gap: 4px;
      flex-shrink: 0;
    }
    .pipe-strip.bars { align-items: flex-end; height: 18px; }
    .pipe-strip-dot {
      display: inline-block;
      width: 10px;
      height: 10px;
      border-radius: 3px;
      background: var(--skip-dot);
    }
    .pipe-strip-dot.ok { background: var(--ok-dot); }
    .pipe-strip-dot.err { background: var(--err-dot); }
    .pipe-strip-dot.run { background: var(--run-dot); }
    .pipe-strip-bar {
      display: inline-block;
      width: 8px;
      min-height: 4px;
      border-radius: 2px;
      background: var(--ok-dot);
    }
    .pipe-strip-bar.err { background: var(--err-dot); }
    .pipe-strip-bar.run { background: var(--run-dot); }
    .pipe-strip-bar.skip { background: var(--skip-dot); }
    .kv-card-head {
      display: flex;
      align-items: flex-start;
      justify-content: space-between;
      gap: 10px;
      min-width: 0;
    }
    .kv-card-title {
      font-family: var(--font-mono);
      font-size: 13.5px;
      font-weight: 600;
      color: var(--ink);
      min-width: 0;
      overflow-wrap: anywhere;
      word-break: break-word;
    }
    .kv-card-meta {
      display: flex;
      flex-direction: column;
      gap: 4px;
      font-size: var(--text-sub);
      color: var(--ink-2);
      min-width: 0;
      overflow-wrap: anywhere;
      word-break: break-word;
    }
    .kv-card-actions {
      display: flex;
      flex-wrap: wrap;
      gap: 8px;
      padding-top: 6px;
      border-top: 1px solid var(--line);
    }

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
      border: 1px solid var(--line);
      background: var(--surface-sunken);
      touch-action: none;
      user-select: none;
      -webkit-user-select: none;
    }
    .graph-canvas.panning { cursor: grabbing; }
    .graph-canvas > svg,
    #asset-graph-mount > svg {
      position: absolute;
      top: 0;
      left: 0;
      display: block;
    }
    #asset-graph-mount, .mem-graph-mount {
      position: absolute;
      inset: 0;
      overflow: hidden;
    }
    #mem-graph-canvas {
      display: block;
      width: 100%;
      height: 100%;
      touch-action: none;
    }
    .graph-hud {
      position: absolute;
      bottom: 12px;
      right: 14px;
      display: inline-flex;
      align-items: center;
      gap: 2px;
      padding: 4px 6px;
      border-radius: 999px;
      z-index: 10;
    }
    .graph-note {
      position: absolute;
      bottom: 12px;
      left: 12px;
      padding: 3px 10px;
      border-radius: 999px;
      background: var(--surface);
      border: 1px solid var(--line);
      font-size: 12px;
      color: var(--ink-2);
      z-index: 10;
      pointer-events: none;
    }
    .river-edge {
      fill: none;
      stroke: var(--conduit);
      stroke-width: 1.5;
      stroke-linecap: round;
      transition: stroke var(--dur-fast) var(--ease-out), opacity var(--dur-fast) var(--ease-out);
    }
    .river-edge.hot { stroke: var(--conduit-hot); stroke-width: 2; }
    .river-edge.dim { opacity: 0.34; }
    .river-node { cursor: pointer; }
    .river-node rect.r-box {
      fill: var(--surface);
      stroke: var(--line-strong);
      stroke-width: 1;
      transition: stroke var(--dur-fast) var(--ease-out), fill var(--dur-fast) var(--ease-out);
    }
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
    .col-hdr {
      fill: var(--ink-3);
      font-family: var(--font-sans);
      font-size: 12px;
      font-weight: 600;
    }

    /* Hairline Tables (Opaque content surface) */
    .table-scroll {
      display: block;
      width: 100%;
      max-width: 100%;
      flex: 1 1 auto;
      min-height: 0;
      min-width: 0;
      overflow: auto;
      -webkit-overflow-scrolling: touch;
      overscroll-behavior: contain;
      border-radius: var(--radius-panel);
      border: 1px solid var(--line);
      background: var(--surface);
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
      background: var(--surface-sunken);
      position: sticky;
      top: 0;
      z-index: 2;
      white-space: nowrap;
    }
    table.dt th.sortable { cursor: pointer; user-select: none; }
    table.dt tr.click { cursor: pointer; }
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
      background: var(--surface);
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
      background: var(--surface-sunken);
    }
    .wb-tabs {
      display: flex;
      flex-wrap: nowrap;
      align-items: center;
      gap: 6px;
      overflow-x: auto;
      min-width: 0;
      flex: 1 1 auto;
      scrollbar-width: none;
      -webkit-overflow-scrolling: touch;
    }
    .wb-tabs::-webkit-scrollbar { display: none; }
    .wb-actions { display: flex; align-items: center; gap: 6px; flex-shrink: 0; }
    .wb-stmt-badge {
      display: inline-flex;
      align-items: center;
      height: 24px;
      padding: 0 8px;
      border-radius: 999px;
      background: var(--accent-soft);
      border: 1px solid var(--accent-line);
      color: var(--accent);
      font-family: var(--font-mono);
      font-size: 11.5px;
      font-weight: 600;
      white-space: nowrap;
      flex-shrink: 0;
    }
    .wb-tab {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      flex: 0 0 auto;
      height: 30px;
      max-width: 200px;
      padding: 0 12px;
      border: 1px solid transparent;
      border-radius: 999px;
      background: transparent;
      color: var(--ink-2);
      font-family: var(--font-mono);
      font-size: 12.5px;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
      transition: background-color var(--dur-fast) var(--ease-out), border-color var(--dur-fast) var(--ease-out), color var(--dur-fast) var(--ease-out);
    }
    .wb-tab > span:first-child {
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
      min-width: 0;
    }
    .wb-tab.active {
      background: var(--accent-soft);
      border-color: var(--accent-line);
      color: var(--accent);
      font-weight: 600;
    }
    .wb-tab-x { font-size: 12px; color: var(--ink-3); padding: 0 3px; flex: 0 0 auto; }
    .wb-code-wrap {
      position: relative;
      flex: 1 1 auto;
      min-height: 150px;
      overflow: hidden;
      background: var(--code-bg);
    }
    .wb-pre, .wb-textarea, .wb-caret-mirror {
      position: absolute;
      inset: 0;
      margin: 0;
      padding: 12px 16px;
      font-family: var(--font-mono);
      font-size: 13px;
      font-weight: 400;
      font-style: normal;
      line-height: 1.5;
      letter-spacing: 0;
      word-spacing: 0;
      font-variant-ligatures: none;
      text-indent: 0;
      white-space: pre;
      overflow: auto;
      border: 0;
      tab-size: 2;
      -moz-tab-size: 2;
      box-sizing: border-box;
      -webkit-font-smoothing: subpixel-antialiased;
    }
    :root[data-theme="dark"] .wb-pre,
    :root[data-theme="dark"] .wb-textarea,
    :root[data-theme="dark"] .wb-caret-mirror {
      -webkit-font-smoothing: antialiased;
    }
    .wb-caret-mirror { visibility: hidden; pointer-events: none; overflow: hidden; }
    .wb-pre { pointer-events: none; color: var(--ink); }
    .wb-textarea {
      background: transparent;
      color: transparent;
      caret-color: var(--accent);
      resize: none;
      outline: none;
    }
    .syn-kw { color: var(--syn-kw); font-weight: 400; }
    .syn-fn { color: var(--syn-fn); }
    .syn-str { color: var(--syn-str); }
    .syn-num { color: var(--syn-num); }
    .syn-com { color: var(--syn-com); font-style: normal; }

    .wb-comp {
      position: absolute;
      left: 16px;
      top: 36px;
      display: flex;
      flex-direction: column;
      flex-wrap: nowrap;
      gap: 2px;
      padding: 4px;
      border-radius: var(--radius-node);
      z-index: 25;
      min-width: 220px;
      max-width: min(380px, calc(100% - 16px));
      max-height: 236px;
      overflow-y: auto;
      overscroll-behavior: contain;
    }
    .wb-comp-item {
      display: flex;
      align-items: center;
      gap: 8px;
      width: 100%;
      border: 0;
      background: transparent;
      padding: 5px 8px;
      border-radius: 6px;
      font-family: var(--font-mono);
      font-size: 12.5px;
      color: var(--ink);
      text-align: left;
      flex-shrink: 0;
    }
    .wb-comp-item .comp-lbl {
      flex: 1 1 auto;
      min-width: 0;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }
    .wb-comp-item .comp-meta {
      font-size: 11px;
      color: var(--ink-3);
      white-space: nowrap;
      flex-shrink: 0;
    }
    .comp-kind {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      min-width: 44px;
      padding: 1px 5px;
      border-radius: 4px;
      font-family: var(--font-mono);
      font-size: 10px;
      font-weight: 600;
      letter-spacing: 0.03em;
      flex-shrink: 0;
      background: var(--surface-sunken);
      color: var(--ink-2);
    }
    .comp-kind.kw { background: var(--accent-soft); color: var(--accent); }
    .comp-kind.fn { background: rgba(2, 132, 199, 0.12); color: var(--run); }
    .comp-kind.schema { background: var(--warn-soft); color: var(--warn); }
    .comp-kind.tbl { background: var(--ok-soft); color: var(--ok); }
    .comp-kind.col { background: var(--surface-sunken); color: var(--ink-2); }
    .wb-comp-item.active { background: var(--accent-soft); color: var(--accent); }
    .wb-error-card {
      margin: 12px;
      padding: 14px 16px;
      border-radius: var(--radius-panel);
      background: var(--err-soft);
      border: 1px solid rgba(220, 38, 38, 0.28);
      display: flex;
      flex-direction: column;
      gap: 10px;
    }
    .wb-error-head {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 10px;
      color: var(--err);
      font-weight: 600;
      font-size: var(--text-sub);
    }
    .wb-error-msg {
      margin: 0;
      font-family: var(--font-mono);
      font-size: 12.5px;
      line-height: 1.5;
      color: var(--ink);
      white-space: pre-wrap;
      word-break: break-word;
    }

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
      background: var(--surface);
      overflow: hidden;
      display: flex;
      position: relative;
    }
    .wb-lower-main {
      flex: 1 1 auto;
      min-width: 0;
      overflow: auto;
      padding: 12px 14px;
      overscroll-behavior: contain;
    }
    .wb-lower-main.flush { padding: 0; }
    .wb-flow-svg { display: block; transform-origin: 0 0; }
    .op-insp {
      width: 292px;
      flex: 0 0 292px;
      margin: 12px;
      padding: 14px 16px;
      border-radius: var(--radius-panel);
      display: flex;
      flex-direction: column;
      gap: 8px;
      overflow-y: auto;
      overscroll-behavior: contain;
      background: var(--surface-elevated);
      backdrop-filter: none;
      -webkit-backdrop-filter: none;
      border: 1px solid var(--line);
      box-shadow: none;
    }
    .exp-row {
      display: grid;
      grid-template-columns: minmax(260px, 1fr) 92px 150px;
      align-items: center;
      gap: 10px;
      width: 100%;
      padding: 7px 10px;
      border: 0;
      border-radius: var(--radius-ctl);
      background: transparent;
      text-align: left;
      transition: background-color var(--dur-fast) var(--ease-out);
    }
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
    .exp-note { font-size: var(--text-sub); color: var(--ink-2); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 0; }
    .exp-bar { width: 78px; height: 6px; border-radius: 999px; background: var(--glass-pill-bg); overflow: hidden; flex-shrink: 0; }
    .exp-fill { height: 100%; background: var(--ink-3); border-radius: 999px; }
    .exp-fill.hot { background: var(--accent-fill); }
    .diff-grid {
      display: grid;
      grid-template-columns: repeat(2, minmax(0, 1fr));
      gap: 14px;
      padding: 4px 0;
      width: 100%;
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
      border-radius: var(--radius-ctl);
    }
    .cat-tbl-row {
      display: flex;
      align-items: center;
      gap: 4px;
      padding: 3px 8px 3px 10px;
      border-radius: var(--radius-ctl);
    }
    .cat-toggle-btn {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      width: 18px;
      height: 18px;
      padding: 0;
      border: 0;
      border-radius: 4px;
      background: transparent;
      color: var(--ink-3);
      flex: 0 0 auto;
      transition: transform var(--dur-fast) var(--ease-out), color var(--dur-fast) var(--ease-out);
    }
    .cat-toggle-btn svg { width: 12px; height: 12px; display: block; }
    .cat-toggle-btn[aria-expanded="true"] svg { transform: rotate(90deg); }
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
      min-width: 0;
    }
    .cat-badge { font-family: var(--font-mono); font-size: 11px; color: var(--ink-3); min-width: 12px; }
    .cat-badge.v { color: var(--accent); }
    .cat-col {
      display: block;
      width: 100%;
      border: 0;
      background: transparent;
      padding: 3px 8px 3px 30px;
      font-family: var(--font-mono);
      font-size: 12px;
      color: var(--ink-3);
      text-align: left;
    }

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
      transition: opacity var(--dur-fast) var(--ease-out), outline-color var(--dur-fast) var(--ease-out);
    }
    @keyframes pulse-run {
      0%, 100% { opacity: 1; transform: scale(1); }
      50% { opacity: 0.42; transform: scale(0.84); }
    }
    .m-dot.ok { background: var(--ok-dot); }
    .m-dot.err { background: var(--err-dot); }
    .m-dot.run { background: var(--run-dot); animation: pulse-run 1.15s var(--ease-out) infinite; }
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
    .m-bar.run { background: var(--run-dot); animation: pulse-run 1.15s var(--ease-out) infinite; }
    .m-bar.skip { background: var(--skip-dot); }
    .pipe-strip-dot.run, .pipe-strip-bar.run, .st-inline.run .st-dot { animation: pulse-run 1.15s var(--ease-out) infinite; }
    .run-live-meta { display: inline-flex; align-items: center; gap: 8px; color: var(--run); font-size: var(--text-sub); font-variant-numeric: tabular-nums; }
    .log-err { color: var(--err); }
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
      flex-shrink: 0;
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
      transition: transform var(--dur-fast) var(--ease-out);
    }
    .sw.on { color: var(--ok); }
    .sw.on .sw-track { background: var(--ok-dot); }
    .sw.on .sw-track::after { transform: translateX(12px); }

    /* Log viewer */
    .log-lines {
      padding: 8px 10px;
      border-radius: var(--radius-node);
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

    /* Pipeline List & Full-Page Detail View */
    .pipe-list-view {
      display: flex;
      gap: 12px;
      width: 100%;
      height: 100%;
      min-width: 0;
      min-height: 0;
    }
    .pipe-detail-view {
      width: 100%;
      height: 100%;
      min-width: 0;
      min-height: 0;
      overflow-y: auto;
      overscroll-behavior: contain;
      display: flex;
      flex-direction: column;
      gap: 14px;
      padding: 2px 2px 20px;
    }
    .pd-back-btn {
      align-self: flex-start;
      display: inline-flex;
      align-items: center;
      gap: 6px;
    }
    .pd-back-btn svg { width: 15px; height: 15px; flex-shrink: 0; }
    .pd-head {
      display: flex;
      align-items: flex-start;
      justify-content: space-between;
      flex-wrap: wrap;
      gap: 14px;
      padding: 16px 18px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
    }
    .pd-head-main { display: flex; flex-direction: column; gap: 8px; min-width: 0; flex: 1 1 260px; }
    .pd-title-row { display: flex; align-items: center; flex-wrap: wrap; gap: 10px; min-width: 0; }
    .pd-title {
      margin: 0;
      font-family: var(--font-mono);
      font-size: 18px;
      font-weight: 680;
      color: var(--ink);
      overflow-wrap: anywhere;
      word-break: break-word;
      text-wrap: balance;
    }
    .pd-meta-chips { display: flex; align-items: center; flex-wrap: wrap; gap: 6px; }
    .pd-chip {
      display: inline-flex;
      align-items: center;
      gap: 5px;
      padding: 3px 9px;
      border-radius: 999px;
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      font-size: 12px;
      color: var(--ink-2);
    }
    .pd-chip.btn-chip { color: var(--accent); cursor: pointer; }
    .pd-chip.warn { background: var(--warn-soft); border-color: rgba(217, 119, 6, 0.30); color: var(--warn); }
    .pd-chip.ok { background: var(--ok-soft); border-color: rgba(22, 163, 74, 0.25); color: var(--ok); }
    .pd-desc { margin: 0; font-size: var(--text-sub); color: var(--ink-2); max-width: 72ch; }
    .pd-actions { display: flex; align-items: center; flex-wrap: wrap; gap: 10px; flex-shrink: 0; }
    .pd-kpis {
      display: grid;
      grid-template-columns: repeat(4, minmax(0, 1fr));
      gap: 10px;
    }
    .pd-kpi {
      padding: 13px 15px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
      display: flex;
      flex-direction: column;
      gap: 3px;
      min-width: 0;
    }
    .pd-kpi-k { font-size: 12px; color: var(--ink-3); font-weight: 500; }
    .pd-kpi-v { font-size: 21px; font-weight: 680; color: var(--ink); font-variant-numeric: tabular-nums; letter-spacing: -0.02em; }
    .pd-kpi-s { font-size: 12px; color: var(--ink-2); font-variant-numeric: tabular-nums; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .pd-strip-card {
      padding: 13px 16px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
      display: flex;
      flex-direction: column;
      gap: 10px;
    }
    .pd-strip-head { display: flex; align-items: center; justify-content: space-between; gap: 6px 10px; flex-wrap: wrap; min-width: 0; }
    .pd-strip-head > * { min-width: 0; overflow-wrap: anywhere; }
    .pd-strip-head h3 { margin: 0; font-size: 13.5px; font-weight: 640; color: var(--ink); }
    .pd-strip {
      display: flex;
      align-items: center;
      gap: 4px;
      overflow-x: auto;
      padding-bottom: 2px;
      scrollbar-width: thin;
    }
    .pd-strip-cell {
      flex: 0 0 14px;
      height: 28px;
      border: 0;
      padding: 0;
      border-radius: 4px;
      background: var(--skip-dot);
    }
    .pd-strip-cell.ok { background: var(--ok-dot); }
    .pd-strip-cell.err { background: var(--err-dot); }
    .pd-strip-cell.run { background: var(--run-dot); animation: pulse-run 1.15s var(--ease-out) infinite; }
    .pd-grid {
      display: grid;
      grid-template-columns: repeat(2, minmax(0, 1fr));
      gap: 12px;
    }
    .pd-card {
      padding: 14px 16px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
      display: flex;
      flex-direction: column;
      gap: 10px;
      min-width: 0;
    }
    .pd-card h3 { margin: 0; font-size: 13.5px; font-weight: 640; color: var(--ink); }
    .pd-runs-card { padding: 0; overflow: hidden; flex-shrink: 0; }
    .pd-runs-head {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      padding: 12px 16px;
      border-bottom: 1px solid var(--line);
    }
    .pd-runs-head h3 { margin: 0; font-size: 13.5px; font-weight: 640; color: var(--ink); }
    .pd-runs-scroll { max-height: 440px; min-height: 220px; overflow: auto; overscroll-behavior: contain; }
    .pd-run-cards { display: flex; flex-direction: column; gap: 8px; padding: 12px; }
    .pipe-name-btn {
      border: 0;
      background: transparent;
      padding: 0;
      font-family: var(--font-mono);
      font-size: 13px;
      font-weight: 600;
      color: var(--accent);
      text-align: left;
      overflow-wrap: anywhere;
    }

    /* Full-Width Searchable Run Log Viewer */
    .log-viewer-backdrop {
      position: fixed;
      inset: 0;
      z-index: 85;
      background: rgba(11, 13, 18, 0.56);
      display: flex;
      padding: calc(16px + env(safe-area-inset-top)) calc(16px + env(safe-area-inset-right)) calc(16px + env(safe-area-inset-bottom)) calc(16px + env(safe-area-inset-left));
    }
    .log-viewer-pane {
      width: 100%;
      height: 100%;
      min-width: 0;
      min-height: 0;
      display: flex;
      flex-direction: column;
      border-radius: var(--radius-sheet);
      background: var(--surface);
      border: 1px solid var(--line-strong);
      overflow: hidden;
      box-shadow: var(--pop-shadow);
    }
    .lv-head {
      display: flex;
      align-items: center;
      justify-content: space-between;
      flex-wrap: wrap;
      gap: 10px;
      padding: 12px 16px;
      border-bottom: 1px solid var(--line);
      background: var(--surface-sunken);
      flex-shrink: 0;
    }
    .lv-title-group {
      display: flex;
      align-items: center;
      flex-wrap: wrap;
      gap: 10px;
      min-width: 0;
    }
    .lv-title { font-size: 15px; font-weight: 650; color: var(--ink); overflow-wrap: anywhere; text-wrap: balance; }
    .lv-run-id { font-size: 12px; }
    .lv-head-actions { display: flex; align-items: center; flex-wrap: wrap; gap: 6px; flex-shrink: 0; }
    .lv-toolbar {
      display: flex;
      align-items: center;
      flex-wrap: wrap;
      gap: 10px;
      padding: 10px 16px;
      border-bottom: 1px solid var(--line);
      background: var(--surface);
      flex-shrink: 0;
    }
    .lv-streams {
      background: var(--surface-sunken);
      border: 1px solid var(--line);
    }
    .lv-search-wrap {
      display: flex;
      align-items: center;
      gap: 4px;
      flex: 1 1 240px;
      min-width: 0;
      max-width: 440px;
    }
    .lv-search { flex: 1 1 auto; min-width: 0; border-radius: 999px; }
    .lv-match-count { font-size: 12px; white-space: nowrap; flex-shrink: 0; padding: 0 4px; }
    .lv-toggles { display: flex; align-items: center; gap: 6px; margin-left: auto; flex-shrink: 0; }
    .lv-toggles .btn[aria-pressed="true"] {
      background: var(--accent-soft);
      border-color: var(--accent-line);
      color: var(--accent);
      font-weight: 600;
    }
    .lv-body {
      flex: 1 1 auto;
      min-height: 0;
      overflow: auto;
      background: var(--code-bg);
      padding: 10px 0;
      font-family: var(--font-mono);
      font-size: 12.5px;
      line-height: 1.55;
      overscroll-behavior: contain;
    }
    .lv-body.nowrap .log-txt { white-space: pre; word-break: normal; }
    .lv-body:not(.nowrap) .log-txt { white-space: pre-wrap; word-break: break-word; overflow-wrap: anywhere; }
    .log-line {
      display: grid;
      grid-template-columns: 52px minmax(0, 1fr);
      gap: 12px;
      padding: 1px 16px 1px 10px;
      min-width: 0;
    }
    .log-line.stderr { background: var(--err-soft); }
    .log-ln {
      color: var(--ink-3);
      text-align: right;
      user-select: none;
      -webkit-user-select: none;
      font-variant-numeric: tabular-nums;
      font-size: 11.5px;
      padding-top: 1px;
    }
    .log-txt { color: var(--ink); min-width: 0; }
    .log-line.stderr .log-txt { color: var(--err); }
    .log-hit {
      background: var(--warn-soft);
      color: var(--ink);
      border-radius: 3px;
      padding: 0 2px;
      box-shadow: inset 0 0 0 1px rgba(217, 119, 6, 0.45);
    }
    .log-hit.active {
      background: var(--warn-dot);
      color: #141418;
      box-shadow: none;
    }

    /* MEMORY */
    .mem-search-wrap { position: relative; display: flex; align-items: center; }
    .mem-search-wrap .side-search { width: 100%; padding-right: 30px; }
    .mem-search-clear {
      position: absolute;
      right: 4px;
      border: 0;
      background: transparent;
      color: var(--ink-3);
      font-size: 13px;
      padding: 4px 8px;
      border-radius: 6px;
    }
    .mem-facet-lbl {
      font-size: 12px;
      font-weight: 600;
      color: var(--ink-2);
      margin: 6px 2px 2px;
    }
    .mem-pills {
      display: flex;
      flex-wrap: wrap;
      gap: 4px;
      overflow: visible;
      padding: 1px 0 3px;
    }
    .mem-tag-chips {
      display: flex;
      flex-wrap: wrap;
      gap: 4px;
      max-height: 140px;
      overflow-y: auto;
      padding: 1px 2px 4px 0;
    }
    .mem-pill {
      display: inline-flex;
      align-items: center;
      gap: 5px;
      border: 1px solid var(--line);
      background: var(--surface-sunken);
      color: var(--ink-2);
      border-radius: 999px;
      padding: 3px 9px;
      font-size: 12px;
      font-weight: 500;
      transition: background-color var(--dur-fast) var(--ease-out), border-color var(--dur-fast) var(--ease-out), color var(--dur-fast) var(--ease-out), transform var(--dur-fast) var(--ease-out);
    }
    .mem-pill.active {
      background: var(--accent-soft);
      border-color: var(--accent-line);
      color: var(--accent);
      font-weight: 600;
    }
    .mem-pill.lock { border-style: dashed; color: var(--warn); }
    .mem-ns-scroll { max-height: 240px; min-height: 76px; overflow-y: auto; padding: 2px 2px 4px 0; }
    .mem-ns-group { display: flex; flex-direction: column; gap: 1px; margin-bottom: 4px; }
    .mem-ns-summary {
      display: flex;
      align-items: center;
      justify-content: space-between;
      padding: 5px 7px;
      border-radius: var(--radius-ctl);
      font-size: 12px;
      font-weight: 650;
      color: var(--ink);
      cursor: pointer;
      list-style: none;
      user-select: none;
    }
    .mem-ns-summary::-webkit-details-marker { display: none; }
    .mem-ns-children { display: flex; flex-direction: column; gap: 1px; padding-left: 10px; border-left: 1px solid var(--line); margin-left: 8px; }
    .mem-unlock-hint {
      padding: 10px 12px;
      border-radius: var(--radius-node);
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      font-size: 12.5px;
      line-height: 1.5;
      color: var(--ink-2);
      display: flex;
      flex-direction: column;
      gap: 6px;
    }
    .mem-unlock-cmd {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      padding: 6px 8px;
      border-radius: var(--radius-ctl);
      background: var(--code-bg);
      border: 1px solid var(--line);
      font-family: var(--font-mono);
      font-size: 12px;
      color: var(--ink);
      overflow-x: auto;
    }
    .mem-unlock-err {
      padding: 8px 10px;
      border-radius: var(--radius-ctl);
      background: var(--err-soft);
      border: 1px solid rgba(220, 38, 38, 0.25);
      color: var(--err);
      font-size: var(--text-sub);
    }
    .secret-val-wrap { display: inline-flex; align-items: center; gap: 6px; min-width: 0; max-width: 280px; }
    .secret-mask { font-family: var(--font-mono); font-size: 12.5px; letter-spacing: 0.06em; color: var(--ink-3); }
    .secret-plain { font-family: var(--font-mono); font-size: 12.5px; color: var(--ink); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; max-width: 190px; }
    .secret-cd { font-size: 11px; color: var(--warn); font-variant-numeric: tabular-nums; flex-shrink: 0; }
    .mcp-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(290px, 1fr)); gap: 12px; padding: 14px; }
    .mcp-card { display: flex; flex-direction: column; gap: 10px; padding: 14px 16px; border-radius: var(--radius-panel); background: var(--surface); border: 1px solid var(--line); min-width: 0; }
    .mcp-head { display: flex; align-items: center; justify-content: space-between; gap: 8px; }
    .mcp-badge { display: inline-flex; align-items: center; padding: 2px 8px; border-radius: 999px; font-size: 11.5px; font-weight: 600; background: var(--ok-soft); color: var(--ok); }
    .mcp-badge.author { background: var(--warn-soft); color: var(--warn); }
    .mcp-chips { display: flex; flex-wrap: wrap; gap: 4px; }
    .mcp-chip { padding: 2px 7px; border-radius: 6px; background: var(--surface-sunken); border: 1px solid var(--line); font-family: var(--font-mono); font-size: 11.5px; color: var(--ink-2); }
    .mcp-cmd { display: flex; align-items: center; justify-content: space-between; gap: 8px; padding: 7px 10px; border-radius: var(--radius-ctl); background: var(--code-bg); border: 1px solid var(--line); font-family: var(--font-mono); font-size: 12px; overflow-x: auto; }
    .set-nav-pills { display: none; }
    #set-nav-btn { display: none !important; }
    .mem-lock-bar {
      display: flex;
      align-items: center;
      justify-content: space-between;
      flex-wrap: wrap;
      gap: 10px;
      padding: 8px 12px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px dashed var(--line-strong);
      font-size: var(--text-sub);
      color: var(--ink-2);
    }
    .mem-list-wrap {
      flex: 1 1 auto;
      min-height: 0;
      min-width: 0;
      display: flex;
      flex-direction: column;
      gap: 8px;
    }
    .mem-cards {
      flex: 1 1 auto;
      min-height: 0;
      min-width: 0;
      display: flex;
      flex-direction: column;
      gap: 8px;
      overflow-y: auto;
      overscroll-behavior: contain;
      padding-right: 4px;
    }
    .mem-card {
      padding: 13px 15px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
      cursor: pointer;
      min-width: 0;
      transition: border-color var(--dur-fast) var(--ease-out), background-color var(--dur-fast) var(--ease-out);
    }
    .mem-card.sel { border-color: var(--accent); background: var(--accent-soft); }
    .mem-head {
      display: flex;
      align-items: baseline;
      justify-content: space-between;
      gap: 10px;
      margin-bottom: 4px;
      min-width: 0;
    }
    .mem-title {
      font-size: 13.5px;
      font-weight: 620;
      color: var(--ink);
      min-width: 0;
      overflow-wrap: anywhere;
      word-break: break-word;
    }
    .mem-snippet {
      margin: 0 0 8px;
      color: var(--ink-2);
      font-size: var(--text-sub);
      line-height: 1.45;
      display: -webkit-box;
      -webkit-line-clamp: 3;
      -webkit-box-orient: vertical;
      overflow: hidden;
      min-width: 0;
      overflow-wrap: anywhere;
      word-break: break-word;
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
    .mem-live-badge {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      height: 26px;
      padding: 0 10px;
      border-radius: 999px;
      background: var(--surface);
      border: 1px solid var(--line);
      font-size: 12px;
      font-weight: 550;
      color: var(--ink-2);
      white-space: nowrap;
      flex-shrink: 0;
    }
    .live-dot {
      width: 7px;
      height: 7px;
      border-radius: 50%;
      background: var(--ink-3);
      flex-shrink: 0;
    }
    .live-dot.ok { background: var(--ok-dot); animation: pulse-run 2.4s var(--ease-out) infinite; }
    .live-dot.warn { background: var(--warn-dot); }
    .live-dot.run { background: var(--run-dot); animation: pulse-run 1.15s var(--ease-out) infinite; }
    .mem-live-badge.live { color: var(--ok); border-color: rgba(22, 163, 74, 0.25); background: var(--ok-soft); }
    .mem-live-badge.warn { color: var(--warn); border-color: rgba(217, 119, 6, 0.28); background: var(--warn-soft); }

    .mem-graph-canvas { background: var(--surface-sunken); }
    .mem-graph-topbar {
      position: absolute;
      top: 12px;
      left: 12px;
      right: 12px;
      z-index: 15;
      display: flex;
      align-items: flex-start;
      justify-content: space-between;
      flex-wrap: wrap;
      gap: 8px;
      pointer-events: none;
    }
    .mem-graph-topbar > * { pointer-events: auto; }
    .mem-header-bar {
      flex-direction: column !important;
      align-items: stretch !important;
      gap: 6px !important;
    }
    .mem-header-row {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      min-width: 0;
      width: 100%;
    }
    .mem-header-row-1 {
      overflow-x: auto;
      -webkit-overflow-scrolling: touch;
      scrollbar-width: none;
    }
    .mem-header-row-1::-webkit-scrollbar { display: none; }
    .mem-header-row-2 { flex-wrap: wrap; }
    .mem-header-group {
      display: flex;
      align-items: center;
      gap: 6px;
      flex-wrap: wrap;
      min-width: 0;
    }
    .mem-header-right { margin-left: auto; }
    .mem-graph-controls-left {
      display: flex;
      align-items: center;
      flex-wrap: wrap;
      gap: 8px 10px;
      flex: 1 1 auto;
      min-width: 0;
      max-width: 100%;
    }
    .mg-secondary-controls {
      display: flex;
      align-items: center;
      flex-wrap: wrap;
      gap: 6px;
    }
    .mg-more-btn { display: none; }
    .mg-comm-btn[aria-pressed="true"] {
      background: var(--accent-soft);
      border-color: var(--accent-line);
      color: var(--accent);
    }
    .mem-comm-overlay {
      position: absolute;
      inset: 58px 12px 12px 12px;
      z-index: 25;
      overflow-y: auto;
      padding: 14px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
      display: flex;
      flex-direction: column;
      gap: 12px;
      box-shadow: var(--shadow-lg, 0 12px 32px rgba(0, 0, 0, 0.16));
    }
    .mem-comm-head {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      flex-wrap: wrap;
    }
    .mem-comm-grid {
      display: grid;
      grid-template-columns: repeat(auto-fill, minmax(240px, 1fr));
      gap: 10px;
    }
    .mem-comm-card {
      min-width: 0;
      overflow: hidden;
      padding: 12px;
      border-radius: var(--radius-node);
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      display: flex;
      flex-direction: column;
      gap: 6px;
      text-align: left;
      transition: border-color var(--dur-fast) var(--ease-out);
    }
    .mem-comm-card:hover { border-color: var(--accent); }
    .mem-comm-meta {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 6px;
      font-size: 11px;
      color: var(--ink-3);
      font-family: var(--font-mono);
      overflow-wrap: anywhere;
      word-break: break-word;
    }
    .mem-comm-title { font-size: 13.5px; font-weight: 650; color: var(--ink); line-height: 1.3; overflow-wrap: anywhere; word-break: break-word; }
    .mem-comm-summary { font-size: 12px; color: var(--ink-2); line-height: 1.45; display: -webkit-box; -webkit-line-clamp: 3; -webkit-box-orient: vertical; overflow: hidden; overflow-wrap: anywhere; word-break: break-word; }
    .mem-card-actions {
      display: flex;
      align-items: center;
      gap: 6px;
      flex-wrap: wrap;
      margin-top: 4px;
      padding-top: 6px;
      border-top: 1px solid var(--line);
    }
    .mem-card-actions .btn { height: 26px; min-height: 26px; padding: 0 9px; font-size: 11.5px; }
    .home-run-rel {
      font-size: 12px;
      color: var(--ink-2);
      font-variant-numeric: tabular-nums;
      white-space: nowrap;
    }
    .home-run-rel.running { color: var(--accent); font-weight: 600; }
    .ob-mobile-bar { display: none; }
    .ob-mobile-inst-lb {
      min-width: 0;
      flex: 1 1 150px;
    }
    .ob-status-pills .cap-btn { height: 28px; min-height: 28px; padding: 0 10px; font-size: 12px; }
    .ob-agent-chip {
      background: var(--accent-soft) !important;
      border-color: var(--accent-line) !important;
      color: var(--accent) !important;
      font-size: 12px;
    }
    .ob-agent-link {
      border: 0;
      background: transparent;
      padding: 0;
      font: inherit;
      color: var(--accent);
      text-decoration: underline;
      text-underline-offset: 2px;
      cursor: pointer;
    }
    .ob-agent-link:hover { opacity: 0.85; }
    .btn.ob-copied {
      background: var(--ok-soft) !important;
      border-color: rgba(22, 163, 74, 0.35) !important;
      color: var(--ok) !important;
    }
    .obs-side-switch {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 6px;
    }
    .obs-src-seg { flex: 1 1 auto; display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); }
    .obs-src-seg .cap-btn { justify-content: center; height: 30px; min-height: 30px; font-size: 12.5px; }
    .obs-side-body {
      display: flex;
      flex-direction: column;
      gap: 10px;
      min-height: 0;
      flex: 1 1 auto;
      overflow-y: auto;
      overflow-x: hidden;
      padding-right: 2px;
    }
    .obs-view-seg {
      max-width: 100%;
      flex-wrap: nowrap;
      overflow-x: auto;
      -webkit-overflow-scrolling: touch;
      scrollbar-width: none;
      border-radius: 999px;
      padding: 3px;
    }
    .obs-view-seg::-webkit-scrollbar { display: none; }
    .obs-view-seg .cap-btn {
      flex-shrink: 0;
      white-space: nowrap;
      height: 28px;
      padding: 0 10px;
      font-size: 12.5px;
    }
    .wiki-side-actions {
      display: grid;
      grid-template-columns: auto minmax(0, 1fr);
      gap: 6px;
    }
    .wiki-tree-scroll {
      flex: 1 1 auto;
      min-height: 0;
      overflow-y: auto;
      display: flex;
      flex-direction: column;
      gap: 4px;
      padding-right: 2px;
    }
    .wiki-group { display: flex; flex-direction: column; gap: 2px; }
    .wiki-group-sum {
      display: flex;
      align-items: center;
      justify-content: space-between;
      padding: 4px 8px;
      font-size: 11.5px;
      font-weight: 650;
      letter-spacing: 0.02em;
      text-transform: uppercase;
      color: var(--ink-3);
      cursor: pointer;
      list-style: none;
    }
    .wiki-group-sum::-webkit-details-marker { display: none; }
    .graphify-badge {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 6px;
      padding: 6px 9px;
      border-radius: var(--radius-ctl);
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      font-size: 11.5px;
      color: var(--ink-2);
      font-family: var(--font-mono);
      font-variant-numeric: tabular-nums;
    }
    .mem-graph-footer {
      position: absolute;
      left: 12px;
      right: 12px;
      bottom: 12px;
      z-index: 12;
      display: flex;
      align-items: flex-end;
      justify-content: space-between;
      gap: 10px;
      pointer-events: none;
    }
    .mem-graph-footer-left {
      display: flex;
      flex-direction: column;
      align-items: flex-start;
      gap: 5px;
      min-width: 0;
      flex: 1 1 auto;
    }
    .mem-graph-footer .graph-hud {
      position: static;
      flex: 0 0 auto;
      pointer-events: auto;
    }
    .mem-graph-footer .graph-note {
      position: static;
      max-width: 100%;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
      pointer-events: none;
    }
    .mem-graph-footer .mem-graph-legend {
      position: static;
      max-width: 100%;
    }
    .mem-graph-footer .mg-insights-strip {
      position: static;
      max-width: 100%;
    }
    .mg-insights-strip {
      display: flex;
      flex-wrap: wrap;
      gap: 8px;
      padding: 5px 11px;
      border-radius: var(--radius-ctl);
      background: var(--surface);
      border: 1px solid var(--line);
      font-size: 11.5px;
      color: var(--ink-2);
      max-width: 100%;
      pointer-events: auto;
    }
    .mg-insight-btn {
      border: 0;
      background: transparent;
      color: var(--ink);
      font: inherit;
      font-weight: 560;
      cursor: pointer;
      padding: 0 2px;
      text-decoration: underline;
      text-underline-offset: 2px;
      text-decoration-color: var(--line-strong);
    }
    .mg-insight-btn:hover { color: var(--accent); text-decoration-color: var(--accent); }
    .wiki-view-wrap { gap: 12px; }
    .wiki-page-card { gap: 14px; }
    .wiki-page-head {
      display: flex;
      align-items: flex-start;
      justify-content: space-between;
      gap: 12px;
      flex-wrap: wrap;
      padding-bottom: 10px;
      border-bottom: 1px solid var(--line);
    }
    .wiki-page-title { margin: 0; font-size: 19px; font-weight: 680; color: var(--ink); line-height: 1.25; }
    .wiki-page-path { font-family: var(--font-mono); font-size: 12px; color: var(--ink-3); }
    .wiki-meta-card {
      padding: 10px 12px;
      border-radius: var(--radius-ctl);
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(150px, 1fr));
      gap: 8px 14px;
    }
    .wiki-meta-item { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
    .wiki-meta-k { font-size: 11px; text-transform: uppercase; letter-spacing: 0.03em; color: var(--ink-3); font-weight: 600; }
    .wiki-meta-v { font-size: 12.5px; color: var(--ink); font-family: var(--font-mono); overflow-wrap: anywhere; }
    .wikilink-btn {
      display: inline;
      border: 0;
      background: var(--accent-soft);
      color: var(--accent);
      font: inherit;
      font-weight: 560;
      padding: 1px 5px;
      border-radius: 5px;
      cursor: pointer;
      text-decoration: none;
    }
    .wikilink-btn:hover { text-decoration: underline; text-underline-offset: 2px; }
    .wikilink-btn.unresolved {
      background: var(--warn-soft);
      color: var(--warn);
      border-bottom: 1px dotted var(--warn-dot);
    }
    .wiki-table-wrap { overflow-x: auto; margin: 8px 0; border: 1px solid var(--line); border-radius: var(--radius-ctl); }
    .wiki-md-table { width: 100%; border-collapse: collapse; font-size: 12.5px; }
    .wiki-md-table th, .wiki-md-table td { padding: 7px 10px; border-bottom: 1px solid var(--line); text-align: left; vertical-align: top; }
    .wiki-md-table th { background: var(--surface-sunken); font-weight: 620; color: var(--ink-2); }
    .wiki-md-table tr:last-child td { border-bottom: 0; }
    .wiki-img-placeholder {
      display: inline-block;
      padding: 2px 6px;
      border-radius: 5px;
      background: var(--surface-sunken);
      border: 1px dashed var(--line-strong);
      color: var(--ink-3);
      font-size: 12px;
      font-family: var(--font-mono);
    }
    .wiki-lint-panel { gap: 10px; }
    .wiki-lint-head { display: flex; align-items: center; justify-content: space-between; gap: 8px; flex-wrap: wrap; }
    .wiki-lint-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); gap: 8px; }
    .wiki-lint-bucket {
      padding: 9px 11px;
      border-radius: var(--radius-ctl);
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      display: flex;
      flex-direction: column;
      gap: 6px;
    }
    .wiki-lint-bucket h4 { margin: 0; font-size: 12px; font-weight: 650; color: var(--ink); display: flex; justify-content: space-between; }
    .wiki-lint-issue { font-size: 12px; color: var(--ink-2); display: flex; flex-direction: column; gap: 2px; border-top: 1px solid var(--line); padding-top: 5px; }
    .conn-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(320px, 1fr)); gap: 12px; padding: 14px; }
    .conn-card {
      display: flex;
      flex-direction: column;
      gap: 10px;
      padding: 15px 16px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
      min-width: 0;
    }
    .conn-head { display: flex; align-items: center; justify-content: space-between; gap: 8px; flex-wrap: wrap; }
    .conn-policy {
      font-size: 11px;
      font-weight: 650;
      padding: 2px 8px;
      border-radius: 999px;
      border: 1px solid var(--line);
      background: var(--surface-sunken);
      color: var(--ink-2);
    }
    .conn-policy.admin { border-color: rgba(217, 119, 6, 0.35); background: var(--warn-soft); color: var(--warn); }
    .conn-item {
      padding: 8px 10px;
      border-radius: var(--radius-ctl);
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      display: flex;
      flex-direction: column;
      gap: 4px;
      min-width: 0;
    }
    .conn-item-head { display: flex; align-items: center; justify-content: space-between; gap: 8px; flex-wrap: wrap; font-size: 12.5px; font-weight: 620; color: var(--ink); }
    .conn-item-meta { font-family: var(--font-mono); font-size: 11.5px; color: var(--ink-3); overflow-wrap: anywhere; }
    .lg-dot.community { background: #0284C7; }
    .lg-dot.hub { background: var(--surface); border: 2.5px solid var(--accent); }
    .lg-dot.gap { background: var(--surface); border: 1.5px dashed var(--warn-dot); }
    .lg-line.cross { border-top: 2px dashed #CD2E3A; }
    #mem-graph-canvas:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
    .mem-edge-filters {
      display: flex;
      gap: 2px;
      padding: 3px;
      border-radius: 999px;
      max-width: 100%;
      overflow-x: auto;
      scrollbar-width: none;
    }
    .mem-edge-filters::-webkit-scrollbar { display: none; }
    .mem-graph-nav {
      display: flex;
      align-items: center;
      gap: 6px;
      flex: 0 0 auto;
      margin-left: auto;
      position: relative;
      z-index: 16;
      pointer-events: auto;
    }
    .mem-graph-nav .btn { font-weight: 560; pointer-events: auto; }
    .mem-graph-nav .btn svg { position: static; width: 14px; height: 14px; flex-shrink: 0; display: block; }
    .mem-graph-legend {
      display: flex;
      align-items: center;
      flex-wrap: wrap;
      gap: 10px;
      padding: 4px 10px;
      border-radius: 999px;
      background: var(--surface);
      border: 1px solid var(--line);
      font-size: 11.5px;
      color: var(--ink-2);
      pointer-events: none;
      max-width: 100%;
    }
    .mg-leg { display: inline-flex; align-items: center; gap: 5px; white-space: nowrap; }
    .lg-dot { display: inline-block; width: 8px; height: 8px; border-radius: 50%; flex-shrink: 0; }
    .lg-dot.active { background: var(--accent-fill); }
    .lg-dot.dream { background: transparent; border: 2px solid var(--run-dot); }
    .lg-dot.archived { background: transparent; border: 1.5px dashed var(--ink-3); }
    .lg-dot.retracted { background: var(--err-dot); opacity: 0.75; }
    .lg-dot.evidence { border-radius: 2px; background: var(--ok-dot); }
    .lg-line { display: inline-block; width: 14px; height: 0; border-top: 2px dashed var(--warn-dot); flex-shrink: 0; }
    .mem-canvas-tip {
      position: absolute;
      z-index: 20;
      pointer-events: none;
      max-width: 280px;
      padding: 9px 11px;
      border-radius: var(--radius-node);
      background: var(--surface-elevated);
      border: 1px solid var(--line-strong);
      box-shadow: var(--pop-shadow);
      color: var(--ink);
      font-size: 12px;
      line-height: 1.4;
      display: flex;
      flex-direction: column;
      gap: 3px;
    }
    .mem-canvas-tip .ct-title { font-weight: 650; color: var(--ink); overflow-wrap: anywhere; }
    .mem-canvas-tip .ct-meta { font-family: var(--font-mono); font-size: 11px; color: var(--ink-3); }
    .mem-canvas-tip .ct-snip { color: var(--ink-2); display: -webkit-box; -webkit-line-clamp: 3; -webkit-box-orient: vertical; overflow: hidden; }

    /* Memory Flow & Lifecycle + Timeline views (opaque content surfaces, zero blur) */
    .mem-scroll-pane {
      flex: 1 1 auto;
      min-height: 0;
      min-width: 0;
      overflow-y: auto;
      overscroll-behavior: contain;
      display: flex;
      flex-direction: column;
      gap: 12px;
      padding-right: 4px;
      padding-bottom: 16px;
    }
    .obs-card {
      padding: 15px 16px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
      display: flex;
      flex-direction: column;
      align-items: stretch;
      gap: 12px;
      min-width: 0;
      max-width: 100%;
    }
    .obs-card h3 { margin: 0; font-size: 14px; font-weight: 650; color: var(--ink); text-wrap: balance; }
    .obs-stage-flow {
      display: grid;
      grid-template-columns: repeat(4, minmax(0, 1fr));
      gap: 10px;
    }
    .obs-stage {
      padding: 12px 13px;
      border-radius: var(--radius-node);
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      display: flex;
      flex-direction: column;
      gap: 4px;
      min-width: 0;
    }
    .obs-stage-k { font-size: 12px; color: var(--ink-2); font-weight: 550; }
    .obs-stage-v { font-size: 22px; font-weight: 680; color: var(--ink); font-variant-numeric: tabular-nums; }
    .obs-stage-bar { height: 5px; border-radius: 999px; background: var(--line); overflow: hidden; margin-top: 4px; }
    .obs-stage-fill { height: 100%; border-radius: 999px; background: var(--accent-fill); }
    .obs-stage-fill.dream { background: var(--run-dot); }
    .obs-stage-fill.archived { background: var(--ink-3); }
    .obs-stage-fill.retracted { background: var(--err-dot); }
    .obs-grid {
      display: grid;
      grid-template-columns: repeat(2, minmax(0, 1fr));
      gap: 12px;
    }
    .obs-bar-list { display: flex; flex-direction: column; gap: 7px; }
    .obs-bar-row { display: grid; grid-template-columns: minmax(90px, 140px) minmax(0, 1fr) 52px; align-items: center; gap: 10px; font-size: 12.5px; }
    .obs-bar-lbl { color: var(--ink-2); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-family: var(--font-mono); font-size: 12px; }
    .obs-bar-track { height: 7px; border-radius: 999px; background: var(--surface-sunken); overflow: hidden; }
    .obs-bar-fill { height: 100%; border-radius: 999px; background: var(--accent-fill); }
    .obs-bar-val { text-align: right; color: var(--ink); font-variant-numeric: tabular-nums; font-weight: 550; }
    .tl-filters { display: flex; flex-wrap: wrap; gap: 6px; align-items: center; }
    .tl-group { display: flex; flex-direction: column; gap: 6px; }
    .tl-day {
      font-size: 12.5px;
      font-weight: 650;
      color: var(--ink-2);
      padding: 6px 2px 4px;
      border-bottom: 1px solid var(--line);
    }
    .tl-item {
      display: grid;
      grid-template-columns: 56px 10px minmax(0, 1fr);
      gap: 10px;
      align-items: start;
      padding: 10px 12px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
      text-align: left;
      width: 100%;
    }
    .tl-item.click { cursor: pointer; }
    .tl-time { font-family: var(--font-mono); font-size: 11.5px; color: var(--ink-3); font-variant-numeric: tabular-nums; padding-top: 2px; }
    .tl-rail-dot { width: 8px; height: 8px; border-radius: 50%; background: var(--accent-fill); margin-top: 6px; }
    .tl-rail-dot.dream { background: var(--run-dot); }
    .tl-rail-dot.event { background: var(--warn-dot); }
    .tl-rail-dot.archived { background: var(--ink-3); }
    .tl-rail-dot.retracted { background: var(--err-dot); }
    .tl-content { display: flex; flex-direction: column; gap: 3px; min-width: 0; }
    .tl-title { font-size: 13px; font-weight: 600; color: var(--ink); overflow-wrap: anywhere; }
    .tl-desc { font-size: 12.5px; color: var(--ink-2); display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; overflow-wrap: anywhere; }
    .tl-meta { display: flex; align-items: center; flex-wrap: wrap; gap: 6px; font-size: 11.5px; color: var(--ink-3); }
    .mem-md {
      font-size: 13.5px;
      line-height: 1.6;
      color: var(--ink);
      max-width: 68ch;
      overflow-wrap: anywhere;
      word-break: break-word;
    }
    .mem-md h1, .mem-md h2, .mem-md h3, .mem-md h4 { margin: 12px 0 4px; font-weight: 650; }
    .mem-md h1 { font-size: 16px; }
    .mem-md h2 { font-size: 14.5px; }
    .mem-md h3, .mem-md h4 { font-size: 13.5px; }
    .mem-md p { margin: 0 0 8px; }
    .mem-md ul, .mem-md ol { margin: 0 0 8px; padding-left: 18px; }
    .mem-md li { margin: 2px 0; }
    .mem-md blockquote { margin: 6px 0; padding: 4px 10px; border-left: 3px solid var(--accent-line); color: var(--ink-2); }
    .mem-md code { font-family: var(--font-mono); font-size: 12px; background: var(--code-bg); padding: 1px 4px; border-radius: 5px; }
    .mem-md pre { margin: 6px 0; padding: 9px 10px; background: var(--code-bg); border: 1px solid var(--line); border-radius: var(--radius-ctl); overflow-x: auto; font-family: var(--font-mono); font-size: 12px; }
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
      border-radius: var(--radius-panel);
      background: var(--surface);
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
      text-align: left;
      overflow-wrap: anywhere;
      word-break: break-word;
    }
    .confirm-bar {
      display: flex;
      align-items: center;
      flex-wrap: wrap;
      gap: 8px;
      margin-top: 10px;
      padding: 8px 10px;
      border-radius: var(--radius-node);
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      font-size: var(--text-sub);
    }

    /* Settings: Appearance & App */
    .pwa-stack { display: flex; flex-direction: column; gap: 14px; padding: 16px; }
    .pwa-card {
      display: flex;
      flex-direction: column;
      gap: 12px;
      padding: 16px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
    }
    .pwa-card h3 { margin: 0; font-size: 14.5px; font-weight: 650; color: var(--ink); }
    .seg-theme {
      display: inline-flex;
      padding: 4px;
      gap: 2px;
      border-radius: 999px;
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      align-self: flex-start;
    }
    .pwa-row {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      padding: 8px 0;
      border-bottom: 1px solid var(--line);
      font-size: var(--text-sub);
    }
    .pwa-row:last-child { border-bottom: 0; }
    .pwa-actions { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }

    /* Drawer / Sheet / Command Palette / Banners / Tooltip / Toast */
    .backdrop {
      position: fixed;
      inset: 0;
      z-index: 80;
      background: rgba(11, 13, 18, 0.36);
      backdrop-filter: blur(6px);
      -webkit-backdrop-filter: blur(6px);
      display: flex;
      justify-content: center;
      align-items: flex-start;
      padding-top: 14vh;
    }
    .backdrop.end { justify-content: flex-end; align-items: stretch; padding: 12px; }
    .drawer-sheet {
      width: min(460px, 100%);
      border-radius: var(--radius-sheet);
      padding: 20px;
      overflow-y: auto;
      overscroll-behavior: contain;
      display: flex;
      flex-direction: column;
      gap: 14px;
    }
    .sheet-backdrop {
      position: fixed;
      inset: 0;
      z-index: 75;
      background: rgba(11, 13, 18, 0.38);
      display: flex;
      align-items: flex-end;
      justify-content: center;
      opacity: 0;
      transition: opacity var(--dur-base) var(--ease-out);
    }
    .sheet-backdrop.open { opacity: 1; }
    .bottom-sheet {
      width: 100%;
      max-width: 560px;
      max-height: 85dvh;
      border-radius: var(--radius-sheet) var(--radius-sheet) 0 0;
      padding: 8px 16px calc(16px + env(safe-area-inset-bottom));
      display: flex;
      flex-direction: column;
      gap: 10px;
      overflow: hidden;
      transform: translateY(100%);
      transition: transform var(--dur-sheet) var(--ease-sheet);
      overscroll-behavior: contain;
    }
    .sheet-backdrop.open .bottom-sheet { transform: translateY(0); }
    .bottom-sheet.expanded { max-height: 92dvh; height: 92dvh; }
    .bottom-sheet.dragging { transition: none; }
    .sheet-handle-wrap {
      display: flex;
      align-items: center;
      justify-content: center;
      min-height: 44px;
      margin: -8px -16px -6px;
      padding: 8px 0 4px;
      cursor: grab;
      touch-action: none;
      flex-shrink: 0;
    }
    .sheet-handle {
      width: 40px;
      height: 5px;
      border-radius: 999px;
      background: var(--line-strong);
      pointer-events: none;
    }
    .sheet-head {
      align-items: center;
      padding-bottom: 10px;
      touch-action: none;
      cursor: grab;
    }
    .sheet-head button { touch-action: manipulation; cursor: pointer; }
    .sheet-title {
      margin: 0;
      font-size: 16px;
      font-weight: 650;
      color: var(--ink);
      min-width: 0;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }
    .sheet-body {
      flex: 1 1 auto;
      min-height: 0;
      min-width: 0;
      overflow-y: auto;
      overscroll-behavior: contain;
      display: flex;
      flex-direction: column;
      gap: 12px;
      padding: 0 4px 12px;
    }
    .sheet-body > .ob-reader,
    .sheet-body > .ob-sidebar,
    .sheet-body > .side-sheet,
    .sheet-body > #mem-inspector,
    .sheet-body > #asset-inspector,
    .sheet-body > #pipe-inspector,
    .sheet-body > #wb-schema-sheet {
      display: flex !important;
      flex-direction: column;
      width: 100% !important;
      max-width: none !important;
      min-width: 0;
      flex: 1 0 auto;
      border: 0;
      background: transparent;
      padding: 0;
      overflow: visible;
    }
    .more-menu-list {
      display: flex;
      flex-direction: column;
      gap: 4px;
    }
    .more-menu-item {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      width: 100%;
      min-height: 48px;
      padding: 10px 14px;
      border: 1px solid var(--line);
      border-radius: var(--radius-panel);
      background: var(--surface);
      color: var(--ink);
      font-size: var(--text-base);
      font-weight: 500;
      text-align: left;
      transition: background-color var(--dur-fast) var(--ease-out), border-color var(--dur-fast) var(--ease-out), transform var(--dur-fast) var(--ease-out);
    }
    .more-menu-item.active {
      background: var(--accent-soft);
      border-color: var(--accent-line);
      color: var(--accent);
    }

    .sw-banner {
      position: fixed;
      right: 16px;
      bottom: 16px;
      z-index: 92;
      display: flex;
      align-items: center;
      gap: 10px;
      padding: 10px 14px;
      border-radius: var(--radius-panel);
      font-size: var(--text-sub);
      color: var(--ink);
    }
    .offline-banner {
      position: fixed;
      top: calc(8px + env(safe-area-inset-top));
      left: 50%;
      transform: translateX(-50%);
      z-index: 94;
      padding: 6px 14px;
      border-radius: 999px;
      font-size: var(--text-sub);
      font-weight: 500;
      color: var(--warn);
      border-color: rgba(217, 119, 6, 0.35);
    }

    .cmd-sheet { width: min(560px, 92vw); border-radius: var(--radius-sheet); overflow: hidden; }
    .cmd-top {
      display: flex;
      align-items: center;
      gap: 8px;
      padding: 12px 16px;
      border-bottom: 1px solid var(--line);
    }
    .cmd-input { flex: 1; border: 0; background: transparent; outline: none; font-size: 15px; color: var(--ink); min-width: 0; }
    .cmd-list { max-height: 320px; overflow-y: auto; overscroll-behavior: contain; padding: 6px; }
    .cmd-opt {
      display: flex;
      align-items: center;
      justify-content: space-between;
      width: 100%;
      border: 0;
      border-radius: var(--radius-node);
      background: transparent;
      padding: 8px 12px;
      text-align: left;
      font-size: var(--text-sub);
      color: var(--ink);
      gap: 10px;
    }
    .cmd-opt > span:first-child { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 0; }
    .cmd-opt.active { background: var(--accent-soft); color: var(--accent); }
    .tooltip {
      position: fixed;
      z-index: 90;
      pointer-events: none;
      padding: 6px 10px;
      border-radius: var(--radius-ctl);
      font-size: var(--text-sub);
      white-space: nowrap;
    }
    .toast {
      position: fixed;
      bottom: calc(64px + env(safe-area-inset-bottom));
      right: 18px;
      z-index: 95;
      display: flex;
      align-items: flex-start;
      gap: 10px;
      max-width: min(460px, calc(100vw - 24px));
      max-height: 40vh;
      overflow-y: auto;
      padding: 10px 14px;
      border-radius: 14px;
      font-size: var(--text-sub);
      font-weight: 500;
      line-height: 1.45;
      text-align: left;
      white-space: pre-wrap;
      overflow-wrap: anywhere;
      cursor: pointer;
    }
    .toast.err { color: var(--err); border-color: rgba(220, 38, 38, 0.32); }
    .toast-msg { flex: 1 1 auto; min-width: 0; white-space: pre-wrap; overflow-wrap: anywhere; }
    .toast-x {
      flex: 0 0 auto;
      border: 0;
      background: transparent;
      color: var(--ink-2);
      font-size: 16px;
      line-height: 1;
      padding: 2px 6px;
      margin: -2px -4px -2px 0;
      min-width: 28px;
      min-height: 28px;
      border-radius: 6px;
    }
    .meter { width: 110px; height: 6px; border-radius: 999px; background: var(--glass-pill-bg); overflow: hidden; }
    .meter-fill { height: 100%; background: var(--accent-fill); border-radius: 999px; }
    .toolbar { display: flex; align-items: center; flex-wrap: wrap; gap: 8px; }

    /* Hover strictly gated behind fine pointer devices (eliminates sticky touch hover) */
    @media (hover: hover) and (pointer: fine) {
      .rail-btn:hover { color: var(--ink); background: var(--glass-pill-bg); }
      .rail-btn[data-tip]:hover::before {
        content: attr(data-tip);
        position: absolute;
        left: calc(100% + 12px);
        top: 50%;
        transform: translateY(-50%);
        padding: 5px 9px;
        border-radius: var(--radius-ctl);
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
      .side-item:hover { background: var(--glass-pill-bg); color: var(--ink); }
      .cap-btn:hover { color: var(--ink); background: var(--glass-pill-bg); }
      .btn:hover { background: var(--surface-sunken); border-color: var(--line-strong); }
      .btn.prominent:hover { background: var(--accent-hover); border-color: var(--accent-hover); }
      .btn.ghost:hover { background: var(--glass-pill-bg); color: var(--ink); }
      .icon-btn:hover { background: var(--glass-pill-bg); color: var(--ink); }
      .lb-btn:hover { border-color: var(--line-strong); }
      .lb-opt:hover { background: var(--glass-pill-bg); }
      .hop-chip:hover { background: var(--accent-soft); border-color: var(--accent-line); }
      .dom-card:hover { border-color: var(--accent-line); background: var(--accent-soft); }
      .pipe-card.click:hover { border-color: var(--line-strong); background: var(--surface-sunken); }
      .river-node:hover rect.r-box { stroke: var(--accent-line); }
      table.dt tbody tr:hover { background: var(--surface-sunken); }
      .wb-tab-x:hover { color: var(--err); }
      .wb-comp-item:hover { background: var(--accent-soft); color: var(--accent); }
      .mem-ns-summary:hover { background: var(--glass-pill-bg); }
      .exp-row:hover { background: var(--surface-sunken); }
      .cat-sum:hover { background: var(--glass-pill-bg); }
      .cat-tbl-row:hover { background: var(--glass-pill-bg); }
      .cat-tbl-btn:hover { color: var(--ink); }
      .cat-col:hover { color: var(--accent); }
      .m-dot:hover { outline: 2px solid var(--accent-line); outline-offset: 1px; }
      .mem-search-clear:hover { color: var(--ink); background: var(--glass-pill-bg); }
      .mem-pill:hover { border-color: var(--line-strong); color: var(--ink); }
      .mem-card:hover { border-color: var(--line-strong); }
      .brand-home-btn:hover { transform: scale(1.05); }
      .pipe-name-btn:hover { text-decoration: underline; text-underline-offset: 2px; }
      .pd-strip-cell:hover { outline: 2px solid var(--accent-line); outline-offset: 1px; }
      .tl-item.click:hover { border-color: var(--line-strong); }
      .cmd-opt:hover { background: var(--accent-soft); color: var(--accent); }
      .more-menu-item:hover { border-color: var(--line-strong); background: var(--surface-sunken); }
    }

    /* Desktop (>= 1024px): canonical multi-pane, hide mobile toggle buttons */
    @media (min-width: 1024px) {
      .mobile-toggle { display: none !important; }
    }

    /* Tablet & Mobile (< 1024px): collapse supporting panes & inspectors into #sheet-panel */
    @media (max-width: 1023px) {
      .btn, .btn.sm, .cap-btn, .lb-btn, .lb-opt, .side-item, .icon-btn, .hop-chip, .wb-tab, .mem-pill, .sw, .mem-link {
        min-height: 44px;
      }
      .cap-btn { padding: 0 13px; min-width: 44px; justify-content: center; }
      .wb-tab { min-width: 44px; justify-content: center; }
      .exp-row { min-height: 44px; }
      .lb-opt { display: flex; align-items: center; }
      .hop-chip { display: inline-flex; align-items: center; }
      .mem-search-clear { min-width: 44px; min-height: 44px; display: inline-flex; align-items: center; justify-content: center; right: 0; }
      .mem-search-wrap .side-search { padding-right: 44px; }
      .side-search { height: 44px; }
      .input { height: 44px; }
      textarea.input { height: auto; min-height: 88px; }
      .wb-tab-x { min-width: 36px; min-height: 44px; display: inline-flex; align-items: center; justify-content: center; margin-right: -8px; }
      .graph-hud .cap-btn { min-width: 44px; }
      .mobile-brand-btn { min-width: 44px; min-height: 44px; margin-left: -6px; }
      .pd-strip-cell { min-height: 36px; }

      /* Hide persistent supporting panes & inspectors on < 1024px; they open in #sheet-panel */
      #space-assets > .side-sheet,
      #space-assets > #asset-inspector,
      #space-workbench > #wb-schema-sheet,
      #pipe-list-view > #pipe-inspector,
      #space-memory > .side-sheet,
      #space-memory > #mem-inspector {
        display: none;
      }
      .pd-kpis { grid-template-columns: repeat(2, minmax(0, 1fr)); }
      .pd-grid { grid-template-columns: minmax(0, 1fr); }
      .obs-stage-flow { grid-template-columns: repeat(2, minmax(0, 1fr)); }
      .obs-grid { grid-template-columns: minmax(0, 1fr); }
    }

    /* Tablet portrait & landscape (768px - 1239px): balanced 3-col Domains grid */
    @media (min-width: 768px) and (max-width: 1239px) {
      .domain-cards { grid-template-columns: repeat(3, minmax(0, 1fr)); }
    }

    /* Desktop wide (>= 1240px): single clean row for up to 6 Domains */
    @media (min-width: 1240px) {
      .domain-cards { grid-template-columns: repeat(6, minmax(0, 1fr)); }
    }

    /* Tablet (768px - 1023px): compact 56px rail + List-Detail / Canvas */
    @media (min-width: 768px) and (max-width: 1023px) {
      #set-nav-btn { display: none !important; }
      .app {
        grid-template-columns: 56px minmax(0, 1fr);
        gap: 12px;
        padding:
          calc(12px + env(safe-area-inset-top))
          calc(12px + env(safe-area-inset-right))
          calc(12px + env(safe-area-inset-bottom))
          calc(12px + env(safe-area-inset-left));
      }
      .rail { width: 56px; padding: 10px 0; }
      .rail-btn { width: 44px; height: 44px; }
      .rail-util { width: 40px; }
      #space-settings > .side-sheet { width: 196px; flex: 0 0 196px; }
      .sheet-backdrop { align-items: flex-end; justify-content: flex-end; padding: 16px; }
      .bottom-sheet { width: min(440px, 92vw); border-radius: var(--radius-sheet); max-height: calc(100dvh - 32px); }
    }

    /* Mobile (< 768px): floating top bar + 1-pane canvas + bottom tab bar + slide-up sheets */
    @media (max-width: 767px) {
      html { width: 100%; height: 100%; background: var(--canvas); overflow: hidden; }
      body {
        width: 100%;
        max-width: 100vw;
        height: 100%;
        min-height: 100%;
        background: var(--canvas);
        overflow: hidden;
        overscroll-behavior: none;
      }
      .rail { display: none; }
      .app {
        position: fixed;
        inset: 0;
        height: 100%;
        min-height: 0;
        width: 100%;
        display: grid;
        grid-template-columns: minmax(0, 1fr);
        grid-template-rows: auto minmax(0, 1fr) auto;
        padding: 0;
        gap: 0;
        background: var(--canvas);
        overflow: hidden;
      }

      .mobile-topbar {
        position: relative;
        top: 0;
        left: 0;
        right: 0;
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 8px;
        padding:
          env(safe-area-inset-top, 0px)
          calc(10px + env(safe-area-inset-right, 0px))
          6px
          calc(10px + env(safe-area-inset-left, 0px));
        background: var(--surface);
        backdrop-filter: none;
        -webkit-backdrop-filter: none;
        border-radius: 0;
        border-left: 0;
        border-right: 0;
        border-top: 0;
        border-bottom: 1px solid var(--line);
        box-shadow: none;
        z-index: 30;
        min-height: calc(46px + env(safe-area-inset-top, 0px));
      }
      .mobile-brand {
        display: flex;
        align-items: center;
        gap: 10px;
        min-width: 0;
      }
      .mobile-brand svg { width: 28px; height: 28px; border-radius: 7px; flex-shrink: 0; }
      .mobile-page-title {
        margin: 0;
        font-size: 16px;
        font-weight: 650;
        letter-spacing: -0.02em;
        color: var(--ink);
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .mobile-ctx-actions { display: flex; align-items: center; gap: 4px; flex-shrink: 0; }

      .bottom-bar {
        position: relative;
        bottom: 0;
        left: 0;
        right: 0;
        display: grid;
        grid-template-columns: repeat(5, minmax(0, 1fr));
        align-items: center;
        gap: 2px;
        padding:
          6px
          calc(6px + env(safe-area-inset-right, 0px))
          calc(6px + env(safe-area-inset-bottom, 0px))
          calc(6px + env(safe-area-inset-left, 0px));
        background: var(--surface);
        backdrop-filter: none;
        -webkit-backdrop-filter: none;
        border-radius: 0;
        border-left: 0;
        border-right: 0;
        border-bottom: 0;
        border-top: 1px solid var(--line);
        box-shadow: none;
        z-index: 30;
      }
      .btab-btn {
        position: relative;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        gap: 3px;
        min-height: 48px;
        padding: 4px 2px;
        border: 0;
        border-radius: var(--radius-node);
        background: transparent;
        color: var(--ink-2);
        font-size: 11px;
        font-weight: 500;
        min-width: 0;
        transition: color var(--dur-fast) var(--ease-out), background-color var(--dur-fast) var(--ease-out), transform var(--dur-fast) var(--ease-out);
      }
      .btab-btn svg { width: 20px; height: 20px; flex-shrink: 0; }
      .btab-btn > span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; max-width: 100%; }
      .btab-btn.active,
      .btab-btn[aria-current="page"] {
        color: var(--accent);
        background: var(--accent-soft);
        font-weight: 600;
      }
      .btab-dot {
        position: absolute;
        top: 6px;
        right: calc(50% - 14px);
        width: 7px;
        height: 7px;
        border-radius: 50%;
        background: transparent;
      }
      .btab-dot.warn { background: var(--warn-dot); }
      .btab-dot.err { background: var(--err-dot); }

      /* Main stage between top bar and bottom bar */
      .stage {
        height: 100%;
        min-width: 0;
        min-height: 0;
        overflow: hidden;
        padding: 10px calc(12px + env(safe-area-inset-right)) 0 calc(12px + env(safe-area-inset-left));
      }
      .space {
        flex-direction: column;
        overflow-y: auto;
        overflow-x: hidden;
        gap: 10px;
        padding-right: 0;
        padding-bottom: calc(28px + env(safe-area-inset-bottom));
        scroll-padding-bottom: 24px;
        overscroll-behavior: contain;
      }

      /* Prevent iOS Safari auto-zoom on focus */
      input, textarea, .input, .side-search, .cmd-input, .wb-textarea, .wb-pre {
        font-size: 16px !important;
      }

      /* Settings horizontal scrollable pill bar on mobile */
      #space-settings > .side-sheet { display: none; }
      .set-nav-pills { display: flex; width: 100%; }
      .set-top-bar { flex-direction: column; align-items: stretch; gap: 8px; }

      .home-wrap { padding: 6px 0 16px; gap: 18px; }
      .home-hero { flex-direction: column; align-items: stretch; gap: 14px; padding-bottom: 14px; }
      .home-ring-group { gap: 14px; align-items: center; }
      .health-ring { width: 68px; height: 68px; }
      .home-title { font-size: 20px; }
      .home-sub { font-size: 13px; }
      .home-stats { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px 14px; }
      .h-stat { border-left: 0; padding: 0; }
      .h-stat-v { font-size: 17px; }
      .sec-row { flex-wrap: wrap; gap: 8px; }
      .attn-grid { grid-template-columns: minmax(0, 1fr); gap: 8px; }
      .attn-row { padding: 12px; gap: 10px; }
      .domain-cards { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }
      .dom-card { padding: 12px; }

      .assets-center, .wb-main { flex: 0 0 auto; width: 100%; min-width: 0; }
      .capsule-bar { flex-direction: column; align-items: stretch; gap: 8px; }
      .capsule-bar > div:not(.capsule-group):not(.seg) { display: flex; flex-wrap: wrap; gap: 6px; max-width: 100%; align-items: center; }
      .capsule-group, .seg { display: flex; flex-wrap: nowrap; max-width: 100%; overflow-x: auto; scrollbar-width: none; -webkit-overflow-scrolling: touch; }
      .capsule-group > button, .seg > button { flex: 0 0 auto; white-space: nowrap; }
      .graph-canvas { flex: 0 0 auto; height: 420px; width: 100%; border-radius: var(--radius-panel); }
      .graph-note {
        left: 8px;
        right: auto;
        max-width: calc(100% - 16px);
        bottom: 60px;
        font-size: 11px;
        padding: 2px 8px;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .graph-hud { bottom: 8px; right: 8px; padding: 3px 5px; }
      .table-scroll {
        flex: 0 0 auto;
        width: 100%;
        max-width: 100%;
        overflow-x: auto;
        border-radius: var(--radius-panel);
      }
      .table-scroll.hug { max-height: none; }
      .table-scroll.card-mode {
        border: 0;
        background: transparent;
        overflow-x: visible;
        border-radius: 0;
      }
      table.dt th, table.dt td { padding: 8px 10px; font-size: 12.5px; }

      .wb-editor-card { flex: 0 0 auto; min-height: 240px; border-radius: var(--radius-panel); }
      .wb-top {
        flex-direction: column;
        align-items: stretch;
        padding: 8px;
        gap: 6px;
        position: sticky;
        top: 0;
        z-index: 4;
      }
      .wb-tabs { width: 100%; flex-wrap: nowrap; overflow-x: auto; gap: 6px; }
      .wb-actions { width: 100%; flex-wrap: wrap; overflow-x: visible; justify-content: flex-start; gap: 6px; flex-shrink: 1 !important; }
      .wb-code-wrap { min-height: 180px; }
      .wb-pre, .wb-textarea, .wb-caret-mirror {
        white-space: pre-wrap;
        overflow-wrap: anywhere;
        word-break: break-word;
        overflow-x: hidden;
        overflow-y: auto;
        padding: 10px 12px;
      }
      .wb-lower { flex: 0 0 auto; }
      .wb-lower-body { flex-direction: column; min-height: 260px; border-radius: var(--radius-panel); }
      .wb-lower-main { max-height: 400px; overflow: auto; }
      .op-insp { display: none; }
      .exp-row {
        display: flex;
        flex-direction: column;
        align-items: stretch;
        gap: 6px;
        padding: 10px;
        border-bottom: 1px solid var(--line);
        border-radius: 0;
      }
      .exp-tree-cell { flex-wrap: wrap; }
      .exp-note { white-space: normal; overflow-wrap: anywhere; }
      .exp-metrics {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 10px;
        font-size: var(--text-sub);
      }
      .diff-grid { grid-template-columns: minmax(0, 1fr); padding: 4px 0; }

      #pipe-search { width: 100% !important; min-width: 0; flex: 1 1 100%; }
      .pipe-list-view { flex-direction: column; height: auto; flex: 0 0 auto; padding-bottom: calc(20px + env(safe-area-inset-bottom)); }
      .pipe-cards { padding-bottom: 12px; }
      .pipe-detail-view { height: auto; flex: 0 0 auto; overflow: visible; padding: 0 0 calc(28px + env(safe-area-inset-bottom)); }
      .pd-kpis { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }
      .pd-grid { grid-template-columns: minmax(0, 1fr); gap: 8px; }
      .pd-title { font-size: 16px; }
      .pd-strip { gap: 2px; overflow-x: visible; }
      .pd-strip-cell { flex: 1 1 0; min-width: 2px; height: 26px; min-height: 26px; border-radius: 2px; }
      .log-viewer-backdrop { padding: 0; }
      .log-viewer-pane { border-radius: 0; border: 0; }
      .lv-head { padding: calc(10px + env(safe-area-inset-top)) 12px 10px; }
      .lv-toolbar { padding: 8px 12px; gap: 8px; }
      .lv-toggles { margin-left: 0; width: 100%; justify-content: flex-start; }
      .log-line { grid-template-columns: 40px minmax(0, 1fr); gap: 8px; padding: 1px 10px 1px 6px; }

      .mem-graph-canvas { display: flex; flex-direction: column; height: auto; min-height: 440px; }
      .mem-graph-mount { position: relative; inset: auto; flex: 1 1 340px; min-height: 340px; width: 100%; }
      .mem-graph-topbar { position: relative; top: auto; left: auto; right: auto; display: flex; flex-direction: column; align-items: stretch; gap: 6px; margin: 8px 8px 4px; }
      .mem-graph-controls-left { flex: 0 0 auto !important; width: 100%; max-width: 100%; gap: 6px; align-items: center; flex-wrap: nowrap; overflow-x: auto; -webkit-overflow-scrolling: touch; scrollbar-width: none; }
      .mem-graph-controls-left::-webkit-scrollbar { display: none; }
      .mg-more-btn { display: inline-flex; height: 36px; min-height: 36px; padding: 0 10px; font-size: 12px; flex: 0 0 auto; }
      .mg-comm-btn { height: 36px; min-height: 36px; padding: 0 10px; font-size: 12px; flex: 0 0 auto; }
      .mg-secondary-controls { display: none; width: 100%; gap: 6px; padding-top: 2px; flex-wrap: wrap; }
      .mg-secondary-controls.open { display: flex; flex-basis: 100%; }
      .mem-graph-controls-left:has(.mg-secondary-controls.open) { flex-wrap: wrap; overflow-x: visible; }
      .mem-edge-filters { padding: 2px; gap: 2px; align-self: flex-start; max-width: 100%; flex-wrap: nowrap; overflow-x: auto; -webkit-overflow-scrolling: touch; scrollbar-width: none; flex: 0 0 auto; }
      .mem-edge-filters::-webkit-scrollbar { display: none; }
      .mem-edge-filters .cap-btn { height: 34px; min-height: 34px; padding: 0 10px; font-size: 12px; min-width: 0; }
      .mem-graph-nav { display: flex; justify-content: flex-end; gap: 6px; margin-bottom: 0; }
      .mem-graph-nav .btn { min-height: 34px; height: 34px; padding: 0 10px; font-size: 12px; }
      .mem-comm-overlay { position: relative; inset: auto; margin: 6px 8px 8px; max-height: 460px; }
      .mem-graph-legend { display: none; }
      .mg-insights-strip { display: none; }
      .mem-graph-footer { position: relative; left: auto; right: auto; bottom: auto; margin: 0 8px 8px; flex-direction: column; align-items: stretch; gap: 6px; }
      .mem-graph-footer .graph-hud { align-self: flex-end; }
      .mem-graph-footer .graph-note { font-size: 11px; padding: 2px 8px; align-self: flex-start; }
      .mem-header-row-2 {
        flex-wrap: wrap;
        overflow-x: visible;
        gap: 6px 8px;
        align-items: center;
      }
      .mem-header-group { flex-wrap: wrap; flex: 0 1 auto; max-width: 100%; gap: 6px; }
      .mem-header-right { margin-left: 0; width: 100%; justify-content: space-between; flex: 1 1 100%; gap: 6px; }
      .obs-view-seg { width: auto; flex-wrap: nowrap !important; overflow-x: auto !important; }
      .obs-view-seg .cap-btn { min-height: 36px; height: 36px; padding: 0 12px; font-size: 12.5px; }
      .mem-card-actions .btn { min-height: 36px; height: 36px; padding: 0 12px; font-size: 12.5px; }
      #space-plugin-openbot,
      .ob-workspace {
        flex-direction: column;
        flex: 1 1 auto;
        min-height: 0;
        height: 100%;
        overflow-y: auto;
        overflow-x: hidden;
        padding-bottom: 12px;
      }
      #space-plugin-openbot > .ob-sidebar,
      #space-plugin-openbot > .ob-reader,
      .ob-workspace > .ob-sidebar,
      .ob-workspace > .ob-reader { display: none; }
      .ob-center { flex: 0 0 auto; width: 100%; min-width: 0; min-height: 0; padding-bottom: 0; }
      .ob-list { flex: 0 0 auto; min-width: 0; min-height: 0; overflow-y: visible; padding-right: 0; padding-bottom: 8px; }
      .ob-mobile-bar {
        display: flex;
        flex-direction: column;
        align-items: stretch;
        gap: 8px;
        width: 100%;
      }
      .ob-mobile-inst-lb { width: 100%; flex: 0 0 auto; }
      .ob-mobile-views {
        width: 100%;
        flex: 0 0 auto;
        display: flex;
        flex-wrap: nowrap;
        overflow-x: auto;
        -webkit-overflow-scrolling: touch;
        scrollbar-width: none;
      }
      .ob-mobile-views::-webkit-scrollbar { display: none; }
      .ob-mobile-views .cap-btn { justify-content: center; height: 40px; min-height: 40px; font-size: 12.5px; padding: 0 12px; flex: 0 0 auto; }
      .ob-mobile-inst-lb .lb-btn { min-height: 44px; height: 44px; width: 100%; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
      .ob-status-pills .cap-btn { min-height: 36px; height: 36px; }
      .ob-row { flex: 0 0 auto; min-height: 44px; padding: 12px; }
      .conn-grid { grid-template-columns: minmax(0, 1fr); padding: 8px 0; }
      .mem-scroll-pane { flex: 0 0 auto; overflow: visible; padding-right: 0; }
      .obs-stage-flow { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }
      .obs-grid { grid-template-columns: minmax(0, 1fr); gap: 8px; }
      .obs-bar-row { grid-template-columns: minmax(72px, 110px) minmax(0, 1fr) 44px; gap: 8px; }

      .mem-list-wrap { flex: 0 0 auto; width: 100%; min-width: 0; }
      .mem-cards { overflow-y: visible; padding-right: 0; }
      .mem-head { flex-direction: column; align-items: flex-start; gap: 2px; }
      .mem-lock-bar {
        flex-wrap: nowrap;
        padding: 6px 10px;
        gap: 8px;
        font-size: 12px;
      }
      .mem-lock-bar > span { flex: 1 1 auto; min-width: 0; }
      .mem-lock-bar > button { flex: 0 0 auto; }
      .stat-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }

      .pwa-stack { padding: 4px 0; }
      .seg-theme { width: 100%; display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); }

      .backdrop { padding-top: 8vh; }
      .backdrop.end { padding: 0; align-items: flex-end; }
      .drawer-sheet {
        width: 100%;
        max-height: 88dvh;
        border-radius: var(--radius-sheet) var(--radius-sheet) 0 0;
        padding: 16px 16px calc(16px + env(safe-area-inset-bottom));
      }
      .cmd-sheet { width: calc(100vw - 16px); }
      .sw-banner {
        left: 12px;
        right: 12px;
        bottom: calc(74px + env(safe-area-inset-bottom));
        justify-content: space-between;
        flex-wrap: wrap;
      }
      .toast {
        top: calc(50px + env(safe-area-inset-top) + 8px);
        bottom: auto;
        right: 12px;
        left: 12px;
        max-width: none;
        text-align: left;
      }
      .toast-x { min-width: 44px; min-height: 44px; margin: -10px -10px -10px 0; }
    }

    @media (prefers-reduced-transparency: reduce) {
      .glass, .glass-strong, .rail, .mobile-topbar, .bottom-bar, .sw-banner, .offline-banner {
        background: var(--surface) !important;
        backdrop-filter: none !important;
        -webkit-backdrop-filter: none !important;
      }
    }

    @media (prefers-reduced-motion: reduce) {
      *, *::before, *::after {
        animation-duration: 0.01ms !important;
        animation-iteration-count: 1 !important;
        transition-duration: 0.01ms !important;
        scroll-behavior: auto !important;
      }
    }

    /* Observatory v2 & Work-Item Explorer (opaque content layers) */
    .obs-tier-grid {
      display: grid;
      grid-template-columns: repeat(5, minmax(0, 1fr));
      gap: 10px;
    }
    .obs-tier-pill {
      display: inline-flex; align-items: center; gap: 5px;
      font-size: 12px; font-weight: 600; padding: 2px 8px;
      border-radius: 6px; font-variant-numeric: tabular-nums;
    }
    .obs-tier-pill.t0 { color: var(--at-tier-t0-fg); background: var(--at-tier-t0-bg); }
    .obs-tier-pill.t1 { color: var(--at-tier-t1-fg); background: var(--at-tier-t1-bg); }
    .obs-tier-pill.t2 { color: var(--at-tier-t2-fg); background: var(--at-tier-t2-bg); }
    .obs-tier-pill.t3 { color: var(--at-tier-t3-fg); background: var(--at-tier-t3-bg); }
    .obs-tier-pill.t4 { color: var(--at-tier-t4-fg); background: var(--at-tier-t4-bg); }
    .at-tier-dot-t4 { opacity: var(--at-tier-t4-dot-opacity); }
    .obs-status-chip {
      display: inline-flex; align-items: center; gap: 4px; flex-wrap: wrap;
      font-size: 12px; font-weight: 600; padding: 2px 8px; border-radius: 6px;
      max-width: 100%; min-width: 0; overflow-wrap: anywhere; word-break: break-word;
    }
    .wi-evidence {
      display: flex; flex-wrap: wrap; align-items: center; gap: 6px;
      max-width: 100%; min-width: 0;
      overflow-wrap: anywhere; word-break: break-word;
      font-size: 11.5px;
    }
    .obs-status-chip.human { color: var(--at-status-human-fg); background: var(--at-status-human-bg); }
    .obs-status-chip.machine { color: var(--at-status-machine-fg); background: var(--at-status-machine-bg); }
    .obs-status-chip.unverified { color: var(--at-status-unverified-fg); background: var(--at-status-unverified-bg); }
    .obs-status-chip.stale { color: var(--at-status-stale-fg); background: var(--at-status-stale-bg); }
    .obs-status-chip.contradicts { color: var(--at-status-contradicts-fg); background: var(--at-status-contradicts-bg); }
    .obs-status-chip.immutable { color: var(--at-status-immutable-fg); background: var(--at-status-immutable-bg); }
    .obs-status-chip {
      white-space: nowrap;
      word-break: normal;
      overflow-wrap: normal;
    }
    .dreams-card-metrics {
      display: grid;
      grid-template-columns: repeat(2, minmax(0, 1fr));
      gap: 8px;
    }
    .dreams-kpi {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      padding: 8px 10px;
      border-radius: 10px;
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      min-width: 0;
    }
    .dreams-kpi .obs-status-chip {
      white-space: nowrap;
      word-break: normal;
      overflow-wrap: normal;
      flex: 0 0 auto;
    }
    .dreams-kpi .pd-kpi-v {
      font-size: 15px;
      font-weight: 660;
      color: var(--ink);
      flex: 0 0 auto;
    }
    .obs-watchlist-row {
      display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 10px;
    }
    .obs-watchlist-row .obs-status-chip {
      white-space: nowrap;
      word-break: normal;
      overflow-wrap: normal;
      align-self: flex-start;
    }
    .obs-diff-grid {
      display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px;
      margin-top: 8px;
    }
    .obs-diff-pane {
      background: var(--surface-sunken); border: 1px solid var(--line);
      border-radius: 8px; padding: 10px; font-size: 12.5px; line-height: 1.45;
    }
    .obs-bridge-grid {
      display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 10px;
    }
    .wi-toolbar {
      display: flex; flex-wrap: wrap; align-items: center; gap: 8px;
      margin-bottom: 12px;
    }
    .wi-banner-partial {
      display: flex; align-items: center; justify-content: space-between; gap: 12px;
      padding: 10px 14px; border-radius: 10px;
      background: var(--at-status-unverified-bg); color: var(--at-status-unverified-fg);
      border: 1px solid var(--line-strong); font-size: 13px; font-weight: 550;
      margin-bottom: 10px;
    }
    .wi-kanban {
      display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 10px;
    }
    .wi-col {
      background: var(--surface-sunken); border: 1px solid var(--line);
      border-radius: 12px; padding: 10px; display: flex; flex-direction: column; gap: 8px;
    }
    .wi-col-head {
      display: flex; align-items: center; justify-content: space-between;
      font-size: 12.5px; font-weight: 650; color: var(--ink-2);
    }
    .wi-card {
      text-align: left; background: var(--surface); border: 1px solid var(--line);
      border-radius: 10px; padding: 10px; display: flex; flex-direction: column; gap: 6px;
      min-width: 0; max-width: 100%; overflow-wrap: anywhere; word-break: break-word;
      transition: border-color var(--dur-fast) var(--ease-out);
    }
    .wi-card:hover, .wi-card.sel { border-color: var(--at-cerulean); }
    .wi-card.cycle { border: 1.5px dashed var(--at-status-contradicts-fg); }
    .wi-ref { font-family: var(--font-mono); font-size: 12px; font-weight: 600; color: var(--at-cerulean-text); overflow-wrap: anywhere; word-break: break-word; }
    .wi-meta { display: flex; flex-wrap: wrap; gap: 5px; align-items: center; font-size: 11.5px; color: var(--ink-2); min-width: 0; max-width: 100%; overflow-wrap: anywhere; }
    .wi-projects { display: flex; flex-wrap: wrap; gap: 4px; align-items: center; min-width: 0; }
    .wi-proj-pill {
      display: inline-flex; align-items: center; gap: 3px;
      padding: 2px 8px; border-radius: 999px;
      font-family: var(--font-mono); font-size: 11px; font-weight: 560;
      color: var(--ink-2); background: var(--surface-sunken); border: 1px solid var(--line);
      white-space: nowrap; overflow: hidden; text-overflow: ellipsis; max-width: 180px;
      line-height: 1.4;
    }
    .wi-table td.wi-ref-cell, .wi-table th.wi-ref-cell { white-space: nowrap; }
    .wi-table td.wi-links-cell { white-space: nowrap; }
    .wi-table td.wi-title-cell { min-width: 160px; max-width: 300px; overflow-wrap: anywhere; }
    .wi-table td.wi-scope-cell { min-width: 150px; }
    .wi-mobile-cards { display: flex; flex-direction: column; gap: 8px; }
    .wi-card-top { display: flex; align-items: center; justify-content: space-between; gap: 8px; min-width: 0; }
    .wi-card-top .wi-ref { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .wi-dag-empty {
      display: flex; flex-direction: column; gap: 6px; padding: 18px 14px;
      border-radius: 10px; border: 1px dashed var(--line-strong);
      background: var(--surface-sunken); color: var(--ink-2); font-size: 13px;
    }
    .wi-dag-empty strong { color: var(--ink); font-size: 13.5px; }
    .wi-dag-wrap {
      background: var(--surface); border: 1px solid var(--line); border-radius: 12px;
      padding: 12px; overflow: auto; min-height: 280px;
    }
    .wi-dag-stack { display: none; flex-direction: column; gap: 10px; }
    .wi-ext-link {
      color: var(--at-cerulean-text); text-decoration: underline; text-underline-offset: 2px;
      font-family: var(--font-mono); font-size: 12px; word-break: break-all;
    }
    .wi-ext-inert {
      color: var(--ink-3); font-family: var(--font-mono); font-size: 12px; word-break: break-all;
    }
    .wi-legacy-details {
      margin-top: 12px; border: 1px solid var(--line); border-radius: 10px;
      background: var(--surface); padding: 10px 12px;
    }
    .wi-legacy-details summary {
      cursor: pointer; font-weight: 600; font-size: 13px; color: var(--ink-2);
    }
    .obs-chain-node {
      border-left: 2px solid var(--at-cerulean); padding-left: 10px; margin-left: 6px;
      display: flex; flex-direction: column; gap: 4px;
      min-width: 0; overflow-wrap: anywhere; word-break: break-word;
    }
    .obs-chain-node > strong, .obs-chain-node > span { min-width: 0; overflow-wrap: anywhere; word-break: break-word; }
    .obs-chain-node.t4 { border-left-style: dashed; border-left-color: var(--at-tier-t4-stroke); opacity: 0.8; }
    @media (max-width: 900px) {
      .obs-tier-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
      .obs-watchlist-row, .obs-bridge-grid, .obs-diff-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
      .wi-kanban { grid-template-columns: 1fr; }
      .wi-dag-svg-desktop { display: none; }
      .wi-dag-stack { display: flex; }
    }
    /* Official Plugin System & Full-Bleed OpenBot Plugin Workspace */
    .ui-switch {
      position: relative;
      display: inline-flex;
      align-items: center;
      width: 34px;
      height: 20px;
      border-radius: 999px;
      background: var(--line-strong);
      border: 1px solid transparent;
      flex: 0 0 auto;
      transition: background-color var(--dur-fast) var(--ease-out);
    }
    .ui-switch-thumb {
      width: 14px;
      height: 14px;
      border-radius: 50%;
      background: #fff;
      box-shadow: 0 1px 2px rgba(0, 0, 0, 0.2);
      transform: translateX(2px);
      transition: transform var(--dur-fast) var(--ease-out);
    }
    [aria-checked="true"] .ui-switch {
      background: var(--accent-fill);
    }
    [aria-checked="true"] .ui-switch-thumb {
      transform: translateX(16px);
    }
    .plugin-section-title {
      font-size: 12px;
      font-weight: 650;
      text-transform: uppercase;
      letter-spacing: 0.04em;
      color: var(--ink-3);
      padding: 14px 14px 0;
      margin: 0;
    }
    .plugin-grid {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(320px, 1fr));
      gap: 12px;
      padding: 12px 14px;
    }
    .plugin-card {
      display: flex;
      flex-direction: column;
      gap: 10px;
      padding: 16px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
      min-width: 0;
    }
    .plugin-card-head {
      display: flex;
      align-items: flex-start;
      justify-content: space-between;
      gap: 10px;
    }
    .plugin-card-ident {
      display: flex;
      align-items: center;
      gap: 10px;
      min-width: 0;
    }
    .plugin-icon-tile {
      width: 36px;
      height: 36px;
      border-radius: 10px;
      background: var(--accent-soft);
      border: 1px solid var(--accent-line);
      color: var(--accent);
      display: flex;
      align-items: center;
      justify-content: center;
      flex: 0 0 auto;
    }
    .plugin-icon-tile svg { width: 19px; height: 19px; }
    .plugin-card-title { font-size: 14.5px; font-weight: 650; color: var(--ink); }
    .plugin-card-desc { margin: 0; font-size: 12.5px; color: var(--ink-2); line-height: 1.45; }
    .plugin-card-foot {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 10px;
      flex-wrap: wrap;
      padding-top: 8px;
      border-top: 1px solid var(--line);
      margin-top: auto;
    }
    .plugin-pin-btn {
      display: inline-flex;
      align-items: center;
      gap: 8px;
      border: 0;
      background: transparent;
      padding: 2px 0;
      font-size: 12.5px;
      font-weight: 560;
      color: var(--ink-2);
    }
    .plugin-tag {
      font-size: 11px;
      font-weight: 620;
      padding: 2px 8px;
      border-radius: 999px;
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      color: var(--ink-2);
    }
    .plugin-tag.official {
      background: var(--accent-soft);
      border-color: var(--accent-line);
      color: var(--accent);
    }

    .ob-workspace { gap: 12px; }
    .ob-sidebar { width: 248px; flex: 0 0 248px; }
    .ob-brand-row {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
    }
    .ob-brand-title { display: flex; align-items: center; gap: 8px; }
    .ob-bot-badge {
      width: 28px;
      height: 28px;
      border-radius: 8px;
      background: var(--accent-soft);
      border: 1px solid var(--accent-line);
      color: var(--accent);
      display: inline-flex;
      align-items: center;
      justify-content: center;
      flex-shrink: 0;
    }
    .ob-bot-badge svg { width: 16px; height: 16px; }
    .ob-ro-pill {
      font-size: 10.5px;
      font-weight: 650;
      letter-spacing: 0.02em;
      padding: 2px 7px;
      border-radius: 999px;
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      color: var(--ink-2);
      white-space: nowrap;
    }
    .ob-instance-list { max-height: 280px; overflow-y: auto; flex: 0 0 auto; }
    .ob-inst-btn {
      display: flex;
      flex-direction: column;
      align-items: flex-start;
      gap: 3px;
      width: 100%;
      padding: 8px 10px;
      border-radius: var(--radius-ctl);
      border: 1px solid transparent;
      background: transparent;
      text-align: left;
    }
    .ob-inst-btn:hover { background: var(--surface-sunken); }
    .ob-inst-btn.active {
      background: var(--accent-soft);
      border-color: var(--accent-line);
    }
    .ob-inst-top {
      display: flex;
      align-items: center;
      justify-content: space-between;
      width: 100%;
      gap: 6px;
      font-size: 13px;
      font-weight: 600;
      color: var(--ink);
    }
    .ob-mode-pill {
      font-family: var(--font-mono);
      font-size: 10.5px;
      color: var(--ink-3);
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      border-radius: 5px;
      padding: 1px 6px;
    }
    .ob-view-tabs {
      width: 100%;
      display: flex;
      flex-direction: column;
      gap: 2px;
    }
    .ob-view-tabs .side-item {
      padding: 7px 10px;
      font-size: 13px;
    }
    .ob-usage-pills .cap-btn { height: 28px; min-height: 28px; padding: 0 10px; font-size: 12px; }
    .ob-ro-pill.live {
      background: var(--ok-soft);
      border-color: rgba(22, 163, 74, 0.35);
      color: var(--ok);
    }
    .ob-banner {
      display: flex;
      align-items: flex-start;
      justify-content: space-between;
      gap: 10px;
      flex-wrap: wrap;
      padding: 12px 14px;
      border-radius: var(--radius-panel);
      background: var(--warn-soft);
      border: 1px solid rgba(217, 119, 6, 0.28);
      color: var(--ink);
      font-size: 13px;
      line-height: 1.45;
    }
    .ob-banner strong { color: var(--warn); }
    .ob-spark {
      display: inline-flex;
      align-items: flex-end;
      gap: 2px;
      height: 14px;
      flex: 0 0 auto;
    }
    .ob-spark-bar {
      width: 4px;
      height: 10px;
      border-radius: 2px;
      background: var(--skip-dot);
    }
    .ob-spark-bar.ok { height: 14px; background: var(--ok-dot); }
    .ob-spark-bar.err { height: 14px; background: var(--err-dot); }
    .ob-spark-bar.warn { height: 12px; background: var(--warn-dot); }
    .ob-spark-bar.run { height: 12px; background: var(--run-dot); }
    .ob-badges { display: flex; flex-wrap: wrap; gap: 4px; align-items: center; }
    .ob-badge {
      display: inline-flex;
      align-items: center;
      padding: 1px 6px;
      border-radius: 5px;
      font-size: 11px;
      font-weight: 600;
      font-family: var(--font-mono);
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      color: var(--ink-2);
      white-space: nowrap;
    }
    .ob-badge.ok { color: var(--ok); background: var(--ok-soft); border-color: rgba(22, 163, 74, 0.28); }
    .ob-badge.warn { color: var(--warn); background: var(--warn-soft); border-color: rgba(217, 119, 6, 0.28); }
    .ob-badge.err { color: var(--err); background: var(--err-soft); border-color: rgba(220, 38, 38, 0.28); }
    .ob-badge.accent { color: var(--accent); background: var(--accent-soft); border-color: var(--accent-line); }
    .ob-run-err {
      margin: 6px 0 0;
      padding: 8px 10px;
      border-radius: var(--radius-ctl);
      background: var(--err-soft);
      border: 1px solid rgba(220, 38, 38, 0.25);
      color: var(--err);
      font-family: var(--font-mono);
      font-size: 11.5px;
      line-height: 1.45;
      white-space: pre-wrap;
      overflow-wrap: anywhere;
    }
    .ob-bar-list { display: flex; flex-direction: column; gap: 8px; }
    .ob-bar-row {
      display: grid;
      grid-template-columns: minmax(90px, 160px) minmax(0, 1fr) auto;
      align-items: center;
      gap: 10px;
      font-size: 12.5px;
    }
    .ob-bar-lbl { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: var(--ink); font-weight: 550; }
    .ob-bar-track { height: 7px; border-radius: 999px; background: var(--surface-sunken); overflow: hidden; }
    .ob-bar-fill { height: 100%; border-radius: 999px; background: var(--accent-fill); }
    .ob-bar-val { font-family: var(--font-mono); font-size: 12px; color: var(--ink-2); font-variant-numeric: tabular-nums; white-space: nowrap; }
    .ob-matrix-wrap {
      display: block;
      width: 100%;
      max-width: 100%;
      min-width: 0;
      overflow-x: auto;
      -webkit-overflow-scrolling: touch;
      border: 1px solid var(--line);
      border-radius: var(--radius-panel);
      background: var(--surface);
    }
    .ob-matrix-cell { text-align: center !important; font-family: var(--font-mono); font-size: 11.5px; white-space: nowrap; }
    .ob-panel {
      display: flex;
      flex-direction: column;
      align-items: stretch;
      gap: 8px;
      min-width: 0;
      max-width: 100%;
      padding: 12px 14px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
    }
    .ob-panel-head {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      flex-wrap: wrap;
    }
    .ob-panel-title { font-size: 13.5px; font-weight: 650; color: var(--ink); margin: 0; }
    .ob-quick-actions { display: flex; flex-wrap: wrap; gap: 6px; }
    .ob-act-bar { display: flex; flex-wrap: wrap; gap: 6px; align-items: center; }
    .ob-form { display: flex; flex-direction: column; gap: 10px; }
    .ob-form textarea.input { min-height: 110px; font-family: var(--font-mono); font-size: 12.5px; }
    .ob-delivery {
      padding: 10px 12px;
      border-radius: var(--radius-ctl);
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      font-size: 12.5px;
      display: flex;
      flex-direction: column;
      gap: 4px;
    }
    .ob-toggle-row {
      display: flex;
      align-items: center;
      justify-content: space-between;
      width: 100%;
      padding: 8px 10px;
      border-radius: var(--radius-ctl);
      border: 1px solid var(--line);
      background: var(--surface-sunken);
      font-size: 12.5px;
      font-weight: 560;
      color: var(--ink);
    }
    .ob-center {
      flex: 1 1 360px;
      min-width: 0;
      min-height: 0;
      display: flex;
      flex-direction: column;
      gap: 10px;
    }
    .ob-heading {
      font-size: 15px;
      font-weight: 650;
      color: var(--ink);
    }
    .ob-list {
      flex: 1 1 auto;
      min-height: 0;
      overflow-y: auto;
      overscroll-behavior: contain;
      display: flex;
      flex-direction: column;
      gap: 8px;
      padding-right: 4px;
    }
    .ob-row {
      flex: 0 0 auto;
      width: 100%;
      text-align: left;
      padding: 12px 14px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
      display: flex;
      flex-direction: column;
      gap: 5px;
      transition: border-color var(--dur-fast) var(--ease-out), background-color var(--dur-fast) var(--ease-out);
    }
    .ob-row:hover { border-color: var(--line-strong); }
    .ob-row.sel {
      border-color: var(--accent);
      background: var(--accent-soft);
    }
    .ob-row-head {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      min-width: 0;
    }
    .ob-row-title {
      font-size: 13.5px;
      font-weight: 620;
      color: var(--ink);
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
      min-width: 0;
    }
    .ob-row-meta {
      display: flex;
      align-items: center;
      flex-wrap: wrap;
      gap: 6px;
      font-size: 11.5px;
      color: var(--ink-3);
      font-family: var(--font-mono);
    }
    .ob-row-snip {
      font-size: 12px;
      color: var(--ink-2);
      display: -webkit-box;
      -webkit-line-clamp: 2;
      -webkit-box-orient: vertical;
      overflow: hidden;
      line-height: 1.4;
    }
    .ob-dot {
      display: inline-block;
      width: 7px;
      height: 7px;
      border-radius: 50%;
      background: var(--ink-3);
      flex: 0 0 auto;
    }
    .ob-dot.ok { background: var(--ok-dot); }
    .ob-dot.warn { background: var(--warn-dot); }
    .ob-reader {
      width: min(520px, 42%);
      flex: 0 0 min(520px, 42%);
      overflow-y: auto;
      overscroll-behavior: contain;
    }
    .ob-reader-inner {
      max-width: 72ch;
      display: flex;
      flex-direction: column;
      gap: 14px;
    }
    .ob-reader-head {
      display: flex;
      align-items: flex-start;
      justify-content: space-between;
      gap: 10px;
      flex-wrap: wrap;
      padding-bottom: 10px;
      border-bottom: 1px solid var(--line);
    }
    .ob-reader-title {
      margin: 0;
      font-size: 18px;
      font-weight: 680;
      line-height: 1.25;
      color: var(--ink);
    }
    .ob-meta-grid {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(135px, 1fr));
      gap: 8px 12px;
      padding: 11px 13px;
      border-radius: var(--radius-node);
      background: var(--surface-sunken);
      border: 1px solid var(--line);
    }
    .ob-meta-cell { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
    .ob-meta-cell.full { grid-column: 1 / -1; }
    .ob-meta-k {
      font-size: 10.5px;
      font-weight: 650;
      text-transform: uppercase;
      letter-spacing: 0.03em;
      color: var(--ink-3);
    }
    .ob-meta-v {
      font-size: 12.5px;
      color: var(--ink);
      font-family: var(--font-mono);
      overflow-wrap: anywhere;
    }
    .ob-prompt {
      margin: 0;
      padding: 14px 16px;
      border-radius: var(--radius-node);
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      font-family: var(--font-sans);
      font-size: 13.5px;
      line-height: 1.62;
      color: var(--ink);
      white-space: pre-wrap;
      overflow-wrap: anywhere;
      max-width: 72ch;
    }
    .ob-section-lbl {
      font-size: 11.5px;
      font-weight: 650;
      text-transform: uppercase;
      letter-spacing: 0.03em;
      color: var(--ink-3);
      margin: 2px 0 4px;
    }
    .ob-overview-stats {
      display: grid;
      grid-template-columns: repeat(2, minmax(0, 1fr));
      gap: 10px;
    }
    @media (min-width: 900px) {
      .ob-overview-stats { grid-template-columns: repeat(3, minmax(0, 1fr)); }
      .ob-usage-kpis { grid-template-columns: repeat(4, minmax(0, 1fr)); }
    }
    .ob-stat-card {
      padding: 14px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
      display: flex;
      flex-direction: column;
      gap: 4px;
      min-width: 0;
    }
    .ob-stat-v { font-size: 22px; font-weight: 700; font-variant-numeric: tabular-nums; color: var(--ink); }
    .ob-stat-l { font-size: 12px; color: var(--ink-2); }

    /* Navigation Back Button & Skeleton Loading Cards */
    .nav-back-btn {
      padding: 0 8px;
      min-height: 30px;
      max-width: 120px;
      overflow: hidden;
      text-overflow: ellipsis;
      font-size: 12.5px;
      font-weight: 600;
      color: var(--accent);
      white-space: nowrap;
      flex-shrink: 0;
    }
    #mobile-back-btn {
      max-width: 112px;
      display: inline-block;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
      flex: 0 0 auto;
      line-height: 30px;
    }
    .ob-back-bar {
      display: flex;
      align-items: center;
      gap: 8px;
      padding-bottom: 6px;
      border-bottom: 1px solid var(--line);
    }
    @keyframes skel-pulse {
      0%, 100% { opacity: 0.55; }
      50% { opacity: 0.92; }
    }
    .skel-card {
      padding: 15px 16px;
      border-radius: var(--radius-panel);
      background: var(--surface);
      border: 1px solid var(--line);
      display: flex;
      flex-direction: column;
      gap: 10px;
      min-width: 0;
    }
    .skel-line {
      height: 12px;
      border-radius: 6px;
      background: var(--surface-sunken);
      animation: skel-pulse 1.3s var(--ease-out) infinite;
    }
    .skel-line.lg { height: 20px; width: 42%; }
    .skel-line.md { width: 70%; }
    .skel-line.sm { width: 35%; }
    .skel-grid {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(120px, 1fr));
      gap: 10px;
    }
    .skel-box {
      height: 58px;
      border-radius: var(--radius-node);
      background: var(--surface-sunken);
      animation: skel-pulse 1.3s var(--ease-out) infinite;
    }

    /* T3Code-Style Thread Chat, Activity, Context Meter & Run Flow Steps */
    .ob-chat-stream {
      display: flex;
      flex-direction: column;
      gap: 10px;
      max-width: 72ch;
    }
    .ob-msg {
      padding: 10px 12px;
      border-radius: var(--radius-panel);
      border: 1px solid var(--line);
      background: var(--surface);
      display: flex;
      flex-direction: column;
      gap: 6px;
      min-width: 0;
    }
    .ob-msg.user {
      background: var(--accent-soft);
      border-color: var(--accent-line);
    }
    .ob-msg-meta {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      font-size: 11px;
      font-family: var(--font-mono);
      color: var(--ink-3);
      flex-wrap: wrap;
    }
    .ob-msg-author { font-weight: 650; color: var(--ink-2); }
    .ob-msg.user .ob-msg-author { color: var(--accent); }
    .ob-activity {
      border: 1px solid var(--line);
      border-radius: var(--radius-ctl);
      background: var(--surface-sunken);
      padding: 6px 10px;
      font-size: 12px;
    }
    .ob-activity summary {
      cursor: pointer;
      color: var(--ink-2);
      font-family: var(--font-mono);
      font-size: 11.5px;
      font-weight: 550;
    }
    .ob-ctx-bar {
      display: flex;
      flex-direction: column;
      gap: 4px;
      padding: 8px 10px;
      border-radius: var(--radius-ctl);
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      font-size: 12px;
    }
    .ob-ctx-track {
      height: 6px;
      border-radius: 999px;
      background: var(--line);
      overflow: hidden;
    }
    .ob-ctx-fill {
      height: 100%;
      border-radius: 999px;
      background: var(--accent-fill);
    }
    .ob-ctx-fill.warn { background: var(--warn-dot); }
    .ob-step-card {
      padding: 10px 12px;
      border-radius: var(--radius-node);
      border: 1px solid var(--line);
      background: var(--surface);
      display: flex;
      flex-direction: column;
      gap: 6px;
      min-width: 0;
    }
    .ob-composer {
      display: flex;
      flex-direction: column;
      gap: 8px;
      padding: 10px;
      border-radius: var(--radius-panel);
      border: 1px solid var(--line-strong);
      background: var(--surface);
    }
    .ob-composer textarea.input { min-height: 68px; }
    .ob-click-card {
      width: 100%;
      text-align: left;
      padding: 10px 12px;
      border-radius: var(--radius-node);
      border: 1px solid var(--line);
      background: var(--surface);
      display: flex;
      flex-direction: column;
      gap: 4px;
      min-width: 0;
      cursor: pointer;
    }
    .ob-click-card:hover { border-color: var(--line-strong); }
    .ob-click-card.sel { border-color: var(--accent); background: var(--accent-soft); }
    .mem-ev-chip {
      display: inline-flex;
      align-items: center;
      gap: 5px;
      padding: 5px 10px;
      border-radius: 999px;
      border: 1px solid var(--accent-line);
      background: var(--accent-soft);
      color: var(--accent);
      font-family: var(--font-mono);
      font-size: 11.5px;
      font-weight: 560;
      max-width: 100%;
      overflow-wrap: anywhere;
      text-align: left;
    }
    .mem-ev-chip:hover { opacity: 0.88; }
    .tv2-head-right {
      display: flex;
      align-items: center;
      gap: 8px;
      flex-wrap: wrap;
      min-width: 0;
    }

    /* Responsive OpenBot overrides consolidated into @media (max-width: 767px) */

    /* v0.5.5 Antigravity-inspired precision controls */
    .mem-lang-toggle {
      display: inline-flex;
      align-items: center;
      gap: 2px;
      padding: 2px;
      border-radius: 999px;
      border: 1px solid var(--line);
      background: var(--surface-sunken);
      flex: 0 0 auto;
    }
    .mem-lang-btn {
      border: 0;
      background: transparent;
      color: var(--ink-2);
      font-family: var(--font-mono);
      font-size: 10.5px;
      font-weight: 650;
      padding: 2px 7px;
      border-radius: 999px;
      line-height: 1.4;
      cursor: pointer;
    }
    .mem-lang-btn.active {
      background: var(--surface);
      color: var(--ink);
      box-shadow: 0 1px 2px rgba(0, 0, 0, 0.08);
    }
    .mem-lang-btn:disabled { opacity: 0.55; cursor: wait; }
    .mem-lang-note {
      font-size: 11px;
      color: var(--ink-3);
      font-family: var(--font-mono);
    }
    .mem-reader-title-row {
      display: flex;
      align-items: flex-start;
      justify-content: space-between;
      gap: 8px;
      min-width: 0;
    }
    .doc-chip {
      display: inline-flex;
      align-items: center;
      gap: 4px;
      padding: 1px 6px;
      margin: 0 1px;
      border-radius: 6px;
      border: 1px solid var(--accent-line);
      background: var(--accent-soft);
      color: var(--accent);
      font-family: var(--font-mono);
      font-size: 11.5px;
      font-weight: 550;
      line-height: 1.45;
      max-width: 100%;
      overflow-wrap: anywhere;
      word-break: break-word;
      text-align: left;
      vertical-align: baseline;
    }
    .doc-chip:hover { opacity: 0.85; }
    .doc-preview-wrap { display: flex; flex-direction: column; gap: 12px; min-width: 0; }
    .doc-preview-frame {
      border-radius: var(--radius-panel);
      border: 1px solid var(--line);
      background: var(--surface-sunken);
      overflow: hidden;
      display: flex;
      align-items: center;
      justify-content: center;
      min-height: 180px;
      max-height: 420px;
    }
    .doc-preview-img { max-width: 100%; max-height: 420px; width: auto; height: auto; display: block; object-fit: contain; }
    .doc-preview-actions { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }

    /* OpenBot Thread Sticky Header + Scroll Stream + Bottom-Pinned Composer */
    .ob-reader.ob-thread-mode {
      display: flex;
      flex-direction: column;
      overflow: hidden;
      padding: 0;
    }
    .ob-thread-shell {
      display: flex;
      flex-direction: column;
      height: 100%;
      min-height: 0;
      width: 100%;
      position: relative;
    }
    .ob-thread-head {
      flex: 0 0 auto;
      display: flex;
      flex-direction: column;
      gap: 6px;
      padding: 12px 14px 10px;
      background: var(--surface);
      border-bottom: 1px solid var(--line);
      z-index: 2;
    }
    .ob-thread-head-row {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      min-width: 0;
    }
    .ob-thread-title {
      margin: 0;
      font-size: 14.5px;
      font-weight: 660;
      color: var(--ink);
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
      min-width: 0;
    }
    .ob-thread-sub {
      font-size: 11.5px;
      color: var(--ink-3);
      font-family: var(--font-mono);
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }
    .ob-chat-scroll {
      flex: 1 1 auto;
      min-height: 0;
      overflow-y: auto;
      overscroll-behavior: contain;
      padding: 12px 14px;
      display: flex;
      flex-direction: column;
      gap: 10px;
    }
    .ob-jump-latest {
      position: absolute;
      right: 16px;
      bottom: 116px;
      z-index: 4;
      box-shadow: var(--pop-shadow);
      background: var(--surface);
      border: 1px solid var(--line-strong);
      color: var(--ink);
    }
    .ob-composer-pinned {
      flex: 0 0 auto;
      display: flex;
      flex-direction: column;
      gap: 6px;
      padding: 10px 14px calc(10px + env(safe-area-inset-bottom));
      background: var(--surface);
      border-top: 1px solid var(--line);
      z-index: 3;
    }
    .ob-composer-row {
      display: flex;
      align-items: flex-end;
      gap: 8px;
    }
    .ob-composer-pinned textarea.input {
      flex: 1 1 auto;
      min-height: 40px;
      max-height: 120px;
      resize: vertical;
      padding: 8px 10px;
      font-size: 13.5px;
    }
    .ob-delivery-inline {
      font-size: 11.5px;
      padding: 6px 8px;
      border-radius: var(--radius-ctl);
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      color: var(--ink-2);
      overflow-wrap: anywhere;
    }
    .ob-delivery-inline.err { color: var(--err); border-color: var(--err-dot); background: var(--err-soft); }
    @media (max-width: 767px) {
      .sheet-body:has(.ob-thread-shell) { padding: 0; overflow: hidden; display: flex; flex-direction: column; }
      .sheet-body > .ob-reader.ob-thread-mode { flex: 1 1 auto; height: 100%; min-height: 0; display: flex; }
      .ob-jump-latest { bottom: 104px; }
    }

    /* Non-breaking horizontal scroll for mono command paths in MCP reader */
    .ob-meta-v.mono-scroll {
      white-space: nowrap;
      overflow-x: auto;
      overflow-wrap: normal;
      word-break: normal;
      font-size: 12px;
      padding-bottom: 2px;
      scrollbar-width: thin;
      display: block;
      max-width: 100%;
    }
    .ob-acl-controls {
      display: flex;
      flex-direction: column;
      gap: 10px;
      padding: 12px;
      border-radius: var(--radius-node);
      border: 1px solid var(--line);
      background: var(--surface);
    }
    .ob-acl-chips { display: flex; flex-wrap: wrap; gap: 6px; }
    .ob-acl-chip {
      display: inline-flex;
      align-items: center;
      gap: 4px;
      padding: 4px 10px;
      border-radius: 999px;
      border: 1px solid var(--line-strong);
      background: var(--surface-sunken);
      color: var(--ink-2);
      font-size: 12px;
      font-weight: 550;
      cursor: pointer;
    }
    .ob-acl-chip.on {
      border-color: var(--accent-line);
      background: var(--accent-soft);
      color: var(--accent);
      font-weight: 600;
    }
    .ob-acl-chip:disabled { opacity: 0.6; cursor: not-allowed; }
    .ob-test-result {
      padding: 8px 10px;
      border-radius: var(--radius-ctl);
      border: 1px solid var(--line);
      background: var(--surface-sunken);
      font-family: var(--font-mono);
      font-size: 12px;
      color: var(--ink-2);
      overflow-wrap: anywhere;
    }
    .ob-test-result.ok { border-color: var(--ok-dot); background: var(--ok-soft); color: var(--ok); }
    .ob-test-result.err { border-color: var(--err-dot); background: var(--err-soft); color: var(--err); }

    /* Searchable listbox menu input (custom accessible listbox, zero native dropdowns) */
    .lb-search-wrap {
      padding: 4px 4px 6px;
      border-bottom: 1px solid var(--line);
      margin-bottom: 4px;
      position: sticky;
      top: 0;
      background: var(--surface-elevated);
      z-index: 1;
    }
    .lb-search-input {
      width: 100%;
      padding: 5px 8px;
      font-size: 12.5px;
      border: 1px solid var(--line-strong);
      border-radius: 6px;
      background: var(--surface);
      color: var(--ink);
    }
    .lb-menu-scroll { max-height: 220px; overflow-y: auto; display: flex; flex-direction: column; gap: 2px; }
    .lb-empty { padding: 8px 10px; font-size: 12px; color: var(--ink-3); }
    .pipe-live-elapsed-badge {
      display: inline-flex;
      align-items: center;
      gap: 4px;
      padding: 2px 7px;
      border-radius: 999px;
      font-family: var(--font-mono);
      font-size: 11px;
      font-weight: 600;
      background: var(--accent-soft);
      color: var(--run);
    }

    /* Pipeline detail live log follow toggle */
    .pd-live-bar {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      flex-wrap: wrap;
      padding: 8px 12px;
      border-radius: 10px;
      background: var(--accent-soft);
      border: 1px solid var(--accent-line);
      font-size: 12.5px;
      color: var(--ink);
    }
    .pd-live-bar .pd-live-left {
      display: inline-flex;
      align-items: center;
      gap: 8px;
      min-width: 0;
      font-weight: 560;
    }

    /* Memory Tabs HIG Subtitle Banner & Inspector Hygiene */
    .obs-subtitle-banner {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 10px;
      flex-wrap: wrap;
      padding: 8px 12px;
      border-radius: 10px;
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      font-size: 12.5px;
      line-height: 1.4;
      color: var(--ink-2);
      flex: 0 0 auto;
    }
    .obs-subtitle-banner strong { color: var(--ink); font-weight: 620; }
    .obs-subtitle-actions { display: flex; align-items: center; gap: 6px; flex-wrap: wrap; }

    .mem-lang-pill {
      display: inline-flex;
      align-items: center;
      gap: 4px;
      padding: 2px 8px;
      border-radius: 999px;
      font-family: var(--font-mono);
      font-size: 10.5px;
      font-weight: 620;
      border: 1px solid var(--line-strong);
      background: var(--surface-sunken);
      color: var(--ink-2);
      white-space: nowrap;
    }
    .mem-lang-pill.translated {
      color: var(--accent);
      background: var(--accent-soft);
      border-color: var(--accent-line);
    }

    /* Clickable lifecycle & timeline rows */
    .ev-row-click {
      cursor: pointer;
      transition: background-color var(--dur-fast) var(--ease-out);
    }
    .ev-row-click:hover { background: var(--surface-sunken); }
    .ev-row-click.sel { background: var(--accent-soft); }
    .tl-item.click {
      width: 100%;
      text-align: left;
      background: var(--surface);
      border: 1px solid var(--line);
      border-radius: 10px;
      padding: 9px 11px;
      cursor: pointer;
      transition: border-color var(--dur-fast) var(--ease-out), background-color var(--dur-fast) var(--ease-out);
    }
    .tl-item.click:hover, .tl-item.click.sel {
      border-color: var(--accent-line);
      background: var(--accent-soft);
    }

    /* Clickable OKF tier cards (T0-T4) */
    .obs-tier-btn {
      text-align: left;
      width: 100%;
      cursor: pointer;
      border: 1px solid var(--line);
      background: var(--surface-sunken);
      border-radius: var(--radius-node);
      padding: 12px 13px;
      display: flex;
      flex-direction: column;
      gap: 5px;
      min-width: 0;
      transition: border-color var(--dur-fast) var(--ease-out), background-color var(--dur-fast) var(--ease-out);
    }
    .obs-tier-btn:hover { border-color: var(--line-strong); background: var(--surface); }
    .obs-tier-btn[aria-pressed="true"] {
      border-color: var(--accent);
      background: var(--accent-soft);
      box-shadow: inset 0 0 0 1px var(--accent-line);
    }
    .okf-node-row {
      display: flex;
      align-items: flex-start;
      justify-content: space-between;
      gap: 10px;
      width: 100%;
      text-align: left;
      padding: 10px 12px;
      border-radius: 10px;
      border: 1px solid var(--line);
      background: var(--surface);
      cursor: pointer;
      transition: border-color var(--dur-fast) var(--ease-out), background-color var(--dur-fast) var(--ease-out);
    }
    .okf-node-row:hover { border-color: var(--accent-line); background: var(--accent-soft); }
    .okf-node-main { min-width: 0; flex: 1 1 auto; display: flex; flex-direction: column; gap: 3px; }
    .okf-node-title { font-size: 13px; font-weight: 600; color: var(--ink); overflow-wrap: anywhere; }
    .okf-node-meta { font-size: 11.5px; color: var(--ink-3); font-family: var(--font-mono); overflow-wrap: anywhere; }

    /* Work Items Scroll Fix + Rich Filters + Drag-and-Drop Kanban */
    #mem-work-items-wrap.wi-active-pane {
      overflow: hidden;
      display: flex;
      flex-direction: column;
      gap: 10px;
      min-height: 0;
      height: 100%;
      padding-right: 0;
      padding-bottom: 0;
    }
    .wi-layout {
      flex: 1 1 auto;
      min-height: 0;
      min-width: 0;
      display: flex;
      flex-direction: column;
      gap: 10px;
      overflow-y: auto;
      overscroll-behavior: contain;
      padding-right: 4px;
      padding-bottom: 14px;
    }
    .wi-layout.wi-board-mode {
      overflow: hidden;
    }
    .wi-list-wrap {
      flex: 1 1 auto;
      min-height: 0;
      min-width: 0;
      overflow-y: auto;
      overscroll-behavior: contain;
      display: flex;
      flex-direction: column;
      gap: 10px;
    }
    .wi-filter-bar {
      display: flex;
      flex-direction: column;
      gap: 8px;
      flex: 0 0 auto;
    }
    .wi-filter-row {
      display: flex;
      flex-wrap: wrap;
      align-items: center;
      gap: 8px;
    }
    .wi-chip-row {
      display: flex;
      flex-wrap: wrap;
      align-items: center;
      gap: 5px;
    }
    .wi-chip {
      display: inline-flex;
      align-items: center;
      gap: 4px;
      padding: 3px 9px;
      border-radius: 999px;
      border: 1px solid var(--line);
      background: var(--surface);
      color: var(--ink-2);
      font-size: 11.5px;
      font-weight: 560;
      cursor: pointer;
      white-space: nowrap;
      transition: background-color var(--dur-fast) var(--ease-out), border-color var(--dur-fast) var(--ease-out), color var(--dur-fast) var(--ease-out);
    }
    .wi-chip:hover { border-color: var(--line-strong); color: var(--ink); }
    .wi-chip.active {
      background: var(--accent-soft);
      border-color: var(--accent-line);
      color: var(--accent);
      font-weight: 620;
    }
    .wi-board {
      flex: 1 1 auto;
      min-height: 0;
      min-width: 0;
      display: grid;
      grid-template-columns: repeat(4, minmax(0, 1fr));
      gap: 8px;
      overflow-x: auto;
      overflow-y: hidden;
      overscroll-behavior: contain;
      padding-bottom: 6px;
    }
    .wi-col {
      min-height: 0;
      min-width: 0;
      max-height: 100%;
      padding: 8px;
      display: flex;
      flex-direction: column;
      gap: 6px;
      overflow: hidden;
      transition: border-color var(--dur-fast) var(--ease-out), background-color var(--dur-fast) var(--ease-out);
    }
    .wi-col.drag-over {
      border: 1.5px dashed var(--accent);
      background: var(--accent-soft);
    }
    .wi-col-cards {
      flex: 1 1 auto;
      min-height: 0;
      overflow-y: auto;
      overscroll-behavior: contain;
      display: flex;
      flex-direction: column;
      gap: 6px;
      padding-right: 2px;
    }
    .wi-card {
      cursor: pointer;
      padding: 8px 9px;
      gap: 5px;
      font-size: 12.5px;
    }
    .wi-card[draggable="true"] { cursor: grab; }
    .wi-card.dragging { opacity: 0.48; cursor: grabbing; }
    .wi-card-stack-top {
      display: flex;
      flex-direction: column;
      align-items: flex-start;
      gap: 3px;
      min-width: 0;
      width: 100%;
    }
    .wi-card-stack-top .wi-ref {
      max-width: 100%;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
      font-size: 11.5px;
    }
    .wi-card-title-clamp {
      display: -webkit-box;
      -webkit-line-clamp: 2;
      -webkit-box-orient: vertical;
      overflow: hidden;
      line-height: 1.35;
      color: var(--ink);
    }
    .wi-table {
      width: 100%;
      table-layout: fixed;
    }
    .wi-table th, .wi-table td {
      padding: 8px 10px;
      font-size: 12.5px;
      vertical-align: middle;
    }
    .wi-table th.wi-col-task, .wi-table td.wi-col-task { width: 44%; }
    .wi-table th.wi-col-ns, .wi-table td.wi-col-ns { width: 28%; }
    .wi-table th.wi-col-st, .wi-table td.wi-col-st { width: 15%; }
    .wi-table th.wi-col-mem, .wi-table td.wi-col-mem { width: 13%; text-align: right; white-space: nowrap; }
    .wi-task-cell-title {
      font-size: 12px;
      color: var(--ink-2);
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
      margin-top: 2px;
    }
    .wi-card-ns-badge {
      display: inline-flex;
      align-items: center;
      gap: 4px;
      padding: 2px 7px;
      border-radius: 999px;
      font-family: var(--font-mono);
      font-size: 10.5px;
      font-weight: 600;
      color: var(--accent);
      background: var(--accent-soft);
      border: 1px solid var(--accent-line);
      max-width: 100%;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }
    .wi-board .wi-status-select {
      font-size: 10.5px;
      padding: 1px 4px;
      min-height: 22px;
      max-width: 72px;
    }
    .wi-status-select {
      font-size: 11px;
      font-family: var(--font-mono);
      padding: 2px 6px;
      border-radius: 6px;
      border: 1px solid var(--line-strong);
      background: var(--surface);
      color: var(--ink);
      min-height: 26px;
    }
    .wi-dag-head {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      flex-wrap: wrap;
      font-size: 12.5px;
      color: var(--ink-2);
    }
    .wi-dag-head strong { color: var(--ink); }
    .wi-linked-mem-btn {
      width: 100%;
      text-align: left;
      padding: 8px 10px;
      border-radius: 8px;
      border: 1px solid var(--line);
      background: var(--surface-sunken);
      display: flex;
      flex-direction: column;
      gap: 2px;
      cursor: pointer;
      transition: border-color var(--dur-fast) var(--ease-out), background-color var(--dur-fast) var(--ease-out);
    }
    .wi-linked-mem-btn:hover { border-color: var(--accent-line); background: var(--accent-soft); }
    .wi-linked-mem-title { font-size: 12.5px; font-weight: 600; color: var(--ink); overflow-wrap: anywhere; }
    .wi-linked-mem-meta { font-size: 11px; color: var(--ink-3); font-family: var(--font-mono); }

    @media (max-width: 900px) {
      .wi-board {
        grid-template-columns: 1fr;
        overflow-y: auto;
        overflow-x: hidden;
      }
      .wi-col { max-height: none; overflow: visible; }
      .wi-col-cards { overflow: visible; }
      .wi-layout.wi-board-mode { overflow-y: auto; }
    }
    @media (max-width: 767px) {
      #mem-work-items-wrap.wi-active-pane {
        overflow: visible;
        height: auto;
      }
      .wi-layout, .wi-list-wrap { overflow: visible; }
      .wi-status-select { font-size: 16px !important; min-height: 36px; }
    }

    /* Orca-Style Interactive OpenBot Chat (Prompt Cards, Approval Cards, Queued Banner, Fullscreen) */
    .ob-waiting-chip {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      padding: 3px 9px;
      border-radius: 999px;
      font-size: 11.5px;
      font-weight: 620;
      background: var(--warn-soft);
      color: var(--warn);
      border: 1px solid var(--warn-dot);
      white-space: nowrap;
    }
    .ob-waiting-dot {
      width: 6px;
      height: 6px;
      border-radius: 50%;
      background: var(--warn-dot);
      animation: obPulse 1.4s ease-in-out infinite;
    }
    @keyframes obPulse {
      0%, 100% { opacity: 1; transform: scale(1); }
      50% { opacity: 0.45; transform: scale(0.85); }
    }
    .ob-prompt-card, .ob-approval-card {
      display: flex;
      flex-direction: column;
      gap: 10px;
      padding: 13px 14px;
      border-radius: 12px;
      background: var(--surface);
      border: 1.5px solid var(--accent-line);
      box-shadow: 0 2px 10px rgba(0, 0, 0, 0.05);
    }
    .ob-approval-card {
      border-color: var(--warn-dot);
    }
    .ob-card-eyebrow {
      font-size: 11.5px;
      font-weight: 660;
      color: var(--accent);
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
    }
    .ob-approval-card .ob-card-eyebrow { color: var(--warn); }
    .ob-prompt-q-block {
      display: flex;
      flex-direction: column;
      gap: 6px;
    }
    .ob-prompt-q-text {
      font-size: 13.5px;
      font-weight: 560;
      color: var(--ink);
      line-height: 1.4;
    }
    .ob-prompt-options {
      display: flex;
      flex-wrap: wrap;
      gap: 6px;
    }
    .ob-opt-pill {
      display: inline-flex;
      flex-direction: column;
      align-items: flex-start;
      gap: 2px;
      padding: 7px 12px;
      border-radius: 10px;
      border: 1px solid var(--line-strong);
      background: var(--surface-sunken);
      color: var(--ink);
      font-size: 12.5px;
      font-weight: 560;
      cursor: pointer;
      text-align: left;
      transition: border-color var(--dur-fast) var(--ease-out), background-color var(--dur-fast) var(--ease-out);
    }
    .ob-opt-pill:hover { border-color: var(--accent-line); background: var(--surface); }
    .ob-opt-pill.sel {
      border-color: var(--accent);
      background: var(--accent-soft);
      color: var(--accent);
      box-shadow: inset 0 0 0 1px var(--accent-line);
    }
    .ob-opt-desc {
      font-size: 11px;
      font-weight: 400;
      color: var(--ink-2);
    }
    .ob-card-actions {
      display: flex;
      align-items: center;
      justify-content: flex-end;
      gap: 8px;
      flex-wrap: wrap;
      padding-top: 2px;
    }
    .ob-card-actions .ob-act-spacer { margin-right: auto; }
    .ob-queued-banner {
      display: flex;
      align-items: center;
      gap: 8px;
      padding: 6px 10px;
      border-radius: 8px;
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      font-size: 12px;
      color: var(--ink-2);
      min-width: 0;
    }
    .ob-queued-banner .ob-qb-text {
      flex: 1 1 auto;
      min-width: 0;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
      color: var(--ink);
    }
    .ob-queued-banner .ob-qb-tag {
      flex: 0 0 auto;
      font-family: var(--font-mono);
      font-size: 11px;
      font-weight: 600;
      color: var(--run);
    }
    .ob-model-pill {
      display: inline-flex;
      align-items: center;
      padding: 2px 8px;
      border-radius: 999px;
      background: var(--surface-sunken);
      border: 1px solid var(--line);
      font-family: var(--font-mono);
      font-size: 11px;
      color: var(--ink-2);
      white-space: nowrap;
    }
    /* Fullscreen Expanded Chat Overlay */
    .ob-fs-overlay {
      position: fixed;
      inset: 0;
      z-index: 80;
      background: var(--canvas);
      display: flex;
      flex-direction: column;
      overflow: hidden;
    }
    .ob-fs-overlay[hidden] { display: none !important; }
    .ob-thread-shell.is-fullscreen {
      width: 100%;
      height: 100%;
      background: var(--canvas);
    }
    .ob-thread-shell.is-fullscreen .ob-thread-head {
      padding: calc(12px + env(safe-area-inset-top, 0px)) max(16px, calc((100% - 860px) / 2)) 10px;
      background: var(--surface);
    }
    .ob-thread-shell.is-fullscreen .ob-chat-scroll {
      padding: 18px max(16px, calc((100% - 860px) / 2)) 24px;
      gap: 14px;
    }
    .ob-thread-shell.is-fullscreen .ob-composer-pinned {
      padding: 10px max(16px, calc((100% - 860px) / 2)) calc(12px + env(safe-area-inset-bottom, 0px));
      background: var(--surface);
    }
    .ob-thread-shell.is-fullscreen .ob-jump-latest {
      right: max(16px, calc((100% - 860px) / 2));
      bottom: 110px;
    }
    @media (max-width: 767px) {
      .ob-thread-shell.is-fullscreen .ob-thread-head {
        padding: calc(10px + env(safe-area-inset-top, 0px)) 12px 10px;
      }
      .ob-thread-shell.is-fullscreen .ob-chat-scroll {
        padding: 12px 12px 18px;
      }
      .ob-thread-shell.is-fullscreen .ob-composer-pinned {
        padding: 8px 12px calc(10px + env(safe-area-inset-bottom, 0px));
      }
      .ob-thread-shell.is-fullscreen .ob-jump-latest {
        right: 12px;
        bottom: 98px;
      }
    }
    @media (prefers-reduced-motion: reduce) {
      .ob-waiting-dot { animation: none; }
    }
    .mem-provider-switcher {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      flex-wrap: nowrap;
      flex-shrink: 0;
    }
    .mem-provider-pill {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      height: 30px;
      padding: 0 10px;
      border-radius: 999px;
      border: 1px solid var(--border);
      background: var(--surface-2);
      color: var(--ink);
      font-size: 12px;
      font-weight: 500;
      cursor: pointer;
    }
    .mem-provider-pill.active {
      border-color: var(--accent);
      background: color-mix(in srgb, var(--accent) 14%, var(--surface-2));
    }
    .mem-provider-rec {
      font-size: 10px;
      font-weight: 600;
      padding: 1px 6px;
      border-radius: 999px;
      background: color-mix(in srgb, var(--accent) 18%, transparent);
      color: var(--accent);
    }
    .sched-status-card .sched-meta-row {
      display: flex;
      flex-wrap: wrap;
      gap: 10px 18px;
      font-size: 12.5px;
      color: var(--ink-2);
    }
    .host-badges {
      display: flex;
      flex-wrap: wrap;
      gap: 6px;
      margin: 8px 0;
    }
    .host-port-check {
      width: 128px;
      height: 30px;
      margin: 0;
    }
    .host-log-pre {
      max-height: 220px;
      overflow: auto;
      font-size: 11px;
      line-height: 1.4;
      padding: 8px 10px;
      border-radius: 8px;
      background: var(--surface-2);
      border: 1px solid var(--border);
      white-space: pre-wrap;
      word-break: break-all;
    }
    .host-drift-row {
      font-size: 12px;
      padding: 4px 0;
      border-bottom: 1px solid var(--border);
    }
    """#
}
