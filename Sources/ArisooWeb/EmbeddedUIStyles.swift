enum EmbeddedUIStyles {
  static let css = #"""
    :root {
      color-scheme: light dark;
      --bg-canvas: #f6f7f9;
      --bg-rail: #ffffff;
      --bg-surface: #ffffff;
      --bg-inset: #eef0f4;
      --bg-header: rgba(255, 255, 255, 0.86);
      --border: #dfe3ec;
      --border-strong: #c8cedb;
      --ink: #141720;
      --muted: #5a6375;
      --subtle: #6b7385;
      --accent: #7c5cff;
      --accent-hover: #6a49f0;
      --accent-soft: rgba(124, 92, 255, 0.10);
      --accent-border: rgba(124, 92, 255, 0.34);
      --good: #15803d;
      --good-dot: #16a34a;
      --good-bg: rgba(22, 163, 74, 0.10);
      --warn: #b45309;
      --warn-dot: #d97706;
      --warn-bg: rgba(217, 119, 6, 0.10);
      --bad: #be123c;
      --bad-dot: #e11d48;
      --bad-bg: rgba(225, 29, 72, 0.10);
      --info: #0369a1;
      --info-dot: #0ea5e9;
      --info-bg: rgba(14, 165, 233, 0.10);
      --skip-dot: #64748b;
      --conduit: #d4d9e4;
      --shadow-sm: 0 1px 2px rgba(20, 23, 32, 0.05);
      --shadow-lg: 0 18px 48px rgba(20, 23, 32, 0.16);
      --log-bg: #f8f9fb;
      --log-ink: #1c202c;
      --rail-w: 14.8rem;
      --rail-collapsed: 3.8rem;
      font: 13.5px/1.48 -apple-system, BlinkMacSystemFont, "SF Pro Text", "Inter", system-ui, sans-serif;
    }
    @media (prefers-color-scheme: dark) {
      :root:not([data-theme="light"]) {
        --bg-canvas: #0e1015;
        --bg-rail: #12141b;
        --bg-surface: #161922;
        --bg-inset: #1c202b;
        --bg-header: rgba(18, 20, 27, 0.84);
        --border: #262b38;
        --border-strong: #343b4d;
        --ink: #eef0f6;
        --muted: #9aa2b5;
        --subtle: #788298;
        --accent: #8b75ff;
        --accent-hover: #9a86ff;
        --accent-soft: rgba(139, 117, 255, 0.14);
        --accent-border: rgba(139, 117, 255, 0.42);
        --good: #4ade80;
        --good-dot: #22c55e;
        --good-bg: rgba(34, 197, 94, 0.12);
        --warn: #fbbf24;
        --warn-dot: #f59e0b;
        --warn-bg: rgba(245, 158, 11, 0.12);
        --bad: #fb7185;
        --bad-dot: #f43f5e;
        --bad-bg: rgba(244, 63, 94, 0.14);
        --info: #38bdf8;
        --info-dot: #38bdf8;
        --info-bg: rgba(56, 189, 248, 0.12);
        --skip-dot: #64748b;
        --conduit: #2a3142;
        --shadow-sm: 0 1px 2px rgba(0, 0, 0, 0.35);
        --shadow-lg: 0 24px 64px rgba(0, 0, 0, 0.62);
        --log-bg: #101218;
        --log-ink: #e2e6f0;
      }
    }
    :root[data-theme="dark"] {
      color-scheme: dark;
      --bg-canvas: #0e1015;
      --bg-rail: #12141b;
      --bg-surface: #161922;
      --bg-inset: #1c202b;
      --bg-header: rgba(18, 20, 27, 0.84);
      --border: #262b38;
      --border-strong: #343b4d;
      --ink: #eef0f6;
      --muted: #9aa2b5;
      --subtle: #788298;
      --accent: #8b75ff;
      --accent-hover: #9a86ff;
      --accent-soft: rgba(139, 117, 255, 0.14);
      --accent-border: rgba(139, 117, 255, 0.42);
      --good: #4ade80;
      --good-dot: #22c55e;
      --good-bg: rgba(34, 197, 94, 0.12);
      --warn: #fbbf24;
      --warn-dot: #f59e0b;
      --warn-bg: rgba(245, 158, 11, 0.12);
      --bad: #fb7185;
      --bad-dot: #f43f5e;
      --bad-bg: rgba(244, 63, 94, 0.14);
      --info: #38bdf8;
      --info-dot: #38bdf8;
      --info-bg: rgba(56, 189, 248, 0.12);
      --skip-dot: #64748b;
      --conduit: #2a3142;
      --shadow-sm: 0 1px 2px rgba(0, 0, 0, 0.35);
      --shadow-lg: 0 24px 64px rgba(0, 0, 0, 0.62);
      --log-bg: #101218;
      --log-ink: #e2e6f0;
    }

    * { box-sizing: border-box; }
    html, body { min-height: 100%; }
    body {
      margin: 0;
      color: var(--ink);
      background: var(--bg-canvas);
      -webkit-font-smoothing: antialiased;
    }
    button, input, select, textarea { font: inherit; color: inherit; }
    button { cursor: pointer; }
    :focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }

    .surface-card {
      background: var(--bg-surface);
      border: 1px solid var(--border);
      border-radius: .75rem;
    }
    .frosted {
      background: var(--bg-header);
      backdrop-filter: blur(12px);
      -webkit-backdrop-filter: blur(12px);
    }

    /* App Shell: Discord / OrbStack calm left rail */
    .app-shell {
      display: grid;
      grid-template-columns: var(--rail-w) minmax(0, 1fr);
      min-height: 100vh;
    }
    .app-shell.rail-collapsed {
      grid-template-columns: var(--rail-collapsed) minmax(0, 1fr);
    }
    .sidebar {
      position: sticky;
      top: 0;
      height: 100vh;
      z-index: 30;
      background: var(--bg-rail);
      border-right: 1px solid var(--border);
      display: flex;
      flex-direction: column;
      padding: .75rem .55rem;
      gap: .65rem;
      overflow: hidden auto;
    }
    .rail-brand {
      display: flex; align-items: center; gap: .6rem;
      padding: .15rem .35rem .65rem;
      border-bottom: 1px solid var(--border);
      min-width: 0;
    }
    .logo { width: 1.95rem; height: 1.95rem; flex: 0 0 auto; }
    .brand-copy { display: flex; flex-direction: column; min-width: 0; }
    .brand-kicker { font-size: .78rem; font-weight: 720; letter-spacing: -.01em; color: var(--ink); }
    .brand-sub { font-size: .68rem; color: var(--subtle); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .nav-group-label {
      font-size: .64rem; font-weight: 680; text-transform: uppercase;
      letter-spacing: .07em; color: var(--subtle);
      padding: .55rem .55rem .2rem;
    }
    .sidebar nav[role="tablist"] {
      display: flex; flex-direction: column; gap: 2px; flex: 1 1 auto;
    }
    .sidebar button[role="tab"] {
      display: flex; align-items: center; gap: .55rem;
      width: 100%; border: 1px solid transparent; border-radius: .5rem;
      background: transparent; color: var(--muted);
      padding: .44rem .6rem; font-size: .82rem; font-weight: 560;
      text-align: left; white-space: nowrap; overflow: hidden;
      min-height: 32px;
      transition: background .12s ease, color .12s ease, border-color .12s ease;
    }
    .sidebar button[role="tab"]:hover {
      color: var(--ink); background: var(--bg-inset);
    }
    .sidebar button[role="tab"][aria-selected="true"] {
      color: var(--ink);
      background: var(--accent-soft);
      border-color: var(--accent-border);
      font-weight: 640;
    }
    .sidebar button[role="tab"][aria-selected="true"] .nav-ico { color: var(--accent); }
    .sidebar button[role="tab"][data-badge]::after {
      content: attr(data-badge);
      margin-left: auto;
      font-size: .66rem; font-weight: 700; font-variant-numeric: tabular-nums;
      padding: .06rem .4rem; border-radius: 999px;
      background: var(--bg-inset); color: var(--muted);
      border: 1px solid var(--border);
    }
    .sidebar button[role="tab"][data-badge-tone="bad"]::after {
      background: var(--bad-bg); color: var(--bad); border-color: rgba(244, 63, 94, .32);
    }
    .sidebar button[role="tab"][data-badge-tone="warn"]::after {
      background: var(--warn-bg); color: var(--warn); border-color: rgba(245, 158, 11, .32);
    }
    .nav-ico { width: 1rem; height: 1rem; flex: 0 0 auto; color: var(--subtle); }
    .rail-footer {
      border-top: 1px solid var(--border); padding-top: .55rem;
      display: flex; flex-direction: column; gap: .35rem;
    }
    .rail-btn {
      display: flex; align-items: center; justify-content: space-between; gap: .4rem;
      width: 100%; border: 1px solid var(--border); border-radius: .5rem;
      background: transparent; color: var(--muted);
      padding: .34rem .55rem; font-size: .74rem; font-weight: 560;
    }
    .rail-btn:hover { color: var(--ink); background: var(--bg-inset); }
    .app-shell.rail-collapsed .brand-copy,
    .app-shell.rail-collapsed .nav-group-label,
    .app-shell.rail-collapsed .rail-btn span,
    .app-shell.rail-collapsed .sidebar button[role="tab"]::after { display: none; }
    .app-shell.rail-collapsed .sidebar button[role="tab"] {
      font-size: 0; justify-content: center; padding: .48rem;
    }
    .app-shell.rail-collapsed .rail-brand,
    .app-shell.rail-collapsed .rail-btn { justify-content: center; padding-inline: 0; }

    /* Workspace & Sticky Topbar */
    .workspace { display: flex; flex-direction: column; min-width: 0; }
    header.topbar {
      position: sticky; top: 0; z-index: 25;
      border-bottom: 1px solid var(--border);
      padding: .62rem clamp(.9rem, 2.2vw, 1.5rem);
      display: flex; align-items: center; flex-wrap: wrap; gap: .6rem;
    }
    main { padding: 1.15rem clamp(.9rem, 2.2vw, 1.5rem) 2.5rem; width: 100%; max-width: none; }
    .topbar-left { display: flex; flex-direction: column; min-width: 0; margin-right: auto; }
    .breadcrumb { font-size: .7rem; font-weight: 560; color: var(--subtle); }
    h1 { margin: 0; font-size: 1rem; font-weight: 700; letter-spacing: -.02em; line-height: 1.2; }
    h2 { margin: 0; font-size: .96rem; font-weight: 680; letter-spacing: -.015em; }
    h3 { margin: 0 0 .45rem; font-size: .84rem; font-weight: 660; }
    .lead { margin: .15rem 0 0; font-size: .76rem; color: var(--muted); }
    .topbar-right { display: flex; align-items: center; flex-wrap: wrap; gap: .4rem; }

    .cmd-trigger {
      display: inline-flex; align-items: center; gap: .5rem;
      border: 1px solid var(--border); background: var(--bg-inset);
      border-radius: .5rem; padding: .28rem .6rem;
      font-size: .75rem; color: var(--muted); min-height: 30px;
    }
    .cmd-trigger:hover { border-color: var(--border-strong); color: var(--ink); }
    kbd {
      display: inline-block; padding: .04rem .32rem; border-radius: .3rem;
      font: 10.5px/1.35 ui-monospace, "SF Mono", Menlo, monospace;
      background: var(--bg-surface); border: 1px solid var(--border); color: var(--muted);
    }

    /* Controls & Buttons (strictly restrained Antigravity/OrbStack palette) */
    .btn {
      display: inline-flex; align-items: center; justify-content: center; gap: .36rem;
      border: 1px solid var(--border); border-radius: .5rem;
      background: var(--bg-surface); color: var(--ink);
      padding: .34rem .72rem; font-size: .78rem; font-weight: 600;
      min-height: 30px;
      transition: background .12s ease, border-color .12s ease;
    }
    .btn:hover { background: var(--bg-inset); border-color: var(--border-strong); }
    .btn:disabled { opacity: .5; cursor: not-allowed; }
    .btn.primary {
      background: var(--accent); border-color: var(--accent); color: #fff;
    }
    .btn.primary:hover { background: var(--accent-hover); border-color: var(--accent-hover); }
    .btn.soft {
      background: var(--accent-soft); border-color: var(--accent-border); color: var(--accent);
    }
    .btn.soft:hover { background: var(--accent-soft); border-color: var(--accent); }
    .btn.ghost { background: transparent; border-color: var(--border); color: var(--muted); }
    .btn.ghost:hover { background: var(--bg-inset); color: var(--ink); }
    .btn.danger { background: var(--bad-bg); border-color: rgba(244, 63, 94, .32); color: var(--bad); }
    .btn.danger:hover { border-color: var(--bad); }
    .btn.sm { padding: .22rem .54rem; font-size: .72rem; min-height: 26px; }
    .icon-btn {
      border: 1px solid var(--border); background: var(--bg-surface);
      border-radius: .5rem; padding: .24rem .58rem; font-size: .73rem; font-weight: 600;
      color: var(--muted); min-height: 28px;
    }
    .icon-btn:hover { color: var(--ink); border-color: var(--border-strong); }

    .pill {
      display: inline-flex; align-items: center; gap: .32rem;
      border-radius: 999px; padding: .14rem .52rem;
      font-size: .71rem; font-weight: 600;
      background: var(--bg-inset); color: var(--muted);
      border: 1px solid var(--border);
      white-space: nowrap;
    }
    .pill.good { color: var(--good); background: var(--good-bg); border-color: rgba(22, 163, 74, .24); }
    .pill.warn { color: var(--warn); background: var(--warn-bg); border-color: rgba(217, 119, 6, .24); }
    .pill.bad { color: var(--bad); background: var(--bad-bg); border-color: rgba(225, 29, 72, .26); }
    .pill.info { color: var(--info); background: var(--info-bg); border-color: rgba(14, 165, 233, .24); }
    .pill.accent { color: var(--accent); background: var(--accent-soft); border-color: var(--accent-border); }
    .dot { width: .42rem; height: .42rem; border-radius: 50%; background: currentColor; flex: 0 0 auto; }

    .section-head {
      display: flex; align-items: flex-end; justify-content: space-between;
      flex-wrap: wrap; gap: .6rem; margin: 1.25rem 0 .6rem;
    }
    .section-head:first-child { margin-top: 0; }
    .toolbar { display: flex; align-items: center; flex-wrap: wrap; gap: .4rem; }

    .segmented, .subtabs {
      display: inline-flex; align-items: center; gap: 2px; padding: 2px;
      border-radius: .55rem; background: var(--bg-inset); border: 1px solid var(--border);
      flex-wrap: wrap;
    }
    .segmented button, .subtabs button {
      border: 0; border-radius: .4rem; background: transparent;
      padding: .24rem .6rem; font-size: .74rem; font-weight: 580; color: var(--muted);
      min-height: 26px;
    }
    .segmented button:hover, .subtabs button:hover { color: var(--ink); }
    .segmented button.active, .subtabs button.active {
      background: var(--bg-surface); color: var(--ink);
      font-weight: 640; box-shadow: var(--shadow-sm);
    }

    input[type="search"], input[type="text"], input[type="password"], input[type="number"], select, textarea {
      border: 1px solid var(--border); border-radius: .5rem;
      background: var(--bg-surface); padding: .34rem .6rem; outline: none;
      font-size: .8rem; min-height: 30px;
    }
    input:focus, select:focus, textarea:focus {
      border-color: var(--accent); box-shadow: 0 0 0 3px var(--accent-soft);
    }
    textarea {
      width: 100%; resize: vertical;
      font: 12.5px/1.52 ui-monospace, "SF Mono", Menlo, monospace;
    }
    label.field {
      display: flex; flex-direction: column; gap: .25rem;
      font-size: .74rem; font-weight: 620; color: var(--muted);
    }
    .form-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(13rem, 1fr)); gap: .65rem; }

    /* Overview: Health Strip, KPIs, Segmented Bar, Bento */
    .health-strip {
      display: grid; grid-template-columns: repeat(auto-fit, minmax(12rem, 1fr));
      gap: .6rem; margin-bottom: .95rem;
    }
    .health-tile {
      padding: .68rem .85rem; display: flex; align-items: center; justify-content: space-between; gap: .5rem;
    }
    .ht-name { font-size: .68rem; font-weight: 640; text-transform: uppercase; letter-spacing: .05em; color: var(--subtle); }
    .ht-val { font-size: .86rem; font-weight: 680; display: block; margin-top: .12rem; }

    .kpi-grid {
      display: grid; grid-template-columns: repeat(auto-fit, minmax(11.5rem, 1fr));
      gap: .6rem; margin-bottom: .85rem;
    }
    .kpi {
      padding: .8rem .95rem; display: flex; flex-direction: column; gap: .18rem;
      text-align: left; width: 100%;
    }
    button.kpi:hover { border-color: var(--border-strong); background: var(--bg-inset); }
    .kpi-label { font-size: .68rem; font-weight: 640; color: var(--muted); text-transform: uppercase; letter-spacing: .05em; }
    .kpi-val { font-size: 1.48rem; font-weight: 740; letter-spacing: -.03em; font-variant-numeric: tabular-nums; }
    .kpi-sub { font-size: .72rem; color: var(--subtle); }

    .seg-card { padding: .78rem .95rem; margin-bottom: .9rem; }
    .seg-head { display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: .5rem; margin-bottom: .48rem; }
    .seg-bar { display: flex; height: .52rem; border-radius: 999px; overflow: hidden; background: var(--bg-inset); gap: 2px; }
    .seg-bar span { display: block; height: 100%; }
    .seg-ok { background: var(--good-dot); }
    .seg-run { background: var(--info-dot); }
    .seg-bad { background: var(--bad-dot); }
    .seg-skip { background: var(--skip-dot); }
    .seg-legend { display: flex; flex-wrap: wrap; gap: .85rem; margin-top: .45rem; font-size: .73rem; color: var(--muted); font-variant-numeric: tabular-nums; }
    .seg-legend i { display: inline-block; width: .5rem; height: .5rem; border-radius: 2px; margin-right: .3rem; vertical-align: middle; }

    .alert-banner {
      border-radius: .75rem; padding: .72rem .92rem; margin-bottom: .9rem;
      border: 1px solid rgba(225, 29, 72, .32); background: var(--bad-bg);
      display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: .6rem;
    }
    .alert-banner.warn { border-color: rgba(217, 119, 6, .32); background: var(--warn-bg); }
    .alert-title { font-weight: 680; font-size: .82rem; color: var(--bad); }
    .alert-banner.warn .alert-title { color: var(--warn); }

    .bento-2 { display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1.15fr); gap: .85rem; align-items: start; }
    .cards { display: grid; grid-template-columns: repeat(auto-fill, minmax(15.5rem, 1fr)); gap: .6rem; }
    .card { padding: .8rem .92rem; overflow-wrap: anywhere; }
    .card-top { display: flex; align-items: flex-start; justify-content: space-between; gap: .45rem; margin-bottom: .3rem; }
    .card strong { font-size: .82rem; }
    .muted { color: var(--muted); }
    .subtle { color: var(--subtle); }
    .error { color: var(--bad); font-weight: 600; }
    .mono { font-family: ui-monospace, "SF Mono", Menlo, monospace; font-size: .79em; }

    /* Tables */
    .table-wrap { overflow: auto; }
    table { width: 100%; border-collapse: collapse; font-variant-numeric: tabular-nums; }
    th, td { padding: .5rem .72rem; text-align: left; vertical-align: middle; }
    th {
      font-size: .68rem; font-weight: 680; text-transform: uppercase; letter-spacing: .04em;
      color: var(--muted); background: var(--bg-inset); white-space: nowrap;
      position: sticky; top: 0; z-index: 2;
    }
    th.sortable { cursor: pointer; user-select: none; }
    th.sortable:hover { color: var(--ink); }
    tbody tr.clickable { cursor: pointer; }
    tbody tr:hover { background: var(--bg-inset); }
    tbody td { border-top: 1px solid var(--border); overflow-wrap: anywhere; font-size: .8rem; }
    .null-badge { font-size: .65rem; font-weight: 650; padding: .04rem .32rem; border-radius: .28rem; background: var(--bg-inset); color: var(--subtle); font-style: italic; }

    /* Sparkbars & Activity Grid */
    .spark { display: inline-flex; gap: 3px; align-items: flex-end; height: 22px; }
    .spark i { display: block; width: 6px; min-height: 4px; border-radius: 2px; background: var(--bg-inset); }
    .spark i:hover { transform: scaleY(1.18) scaleX(1.25); }
    .spark i.succeeded { background: var(--good-dot); }
    .spark i.failed, .spark i.timed_out { background: var(--bad-dot); }
    .spark i.running { background: var(--info-dot); }
    .spark i.skipped { background: var(--skip-dot); }
    .activity-grid { padding: .65rem .9rem; overflow: auto; }
    .act-row {
      display: grid; grid-template-columns: minmax(11rem, 15.5rem) 1fr auto;
      align-items: center; gap: .6rem; padding: .3rem 0; border-top: 1px solid var(--border);
    }
    .act-row:first-child { border-top: 0; }
    .act-name {
      border: 0; background: transparent; padding: 0; text-align: left;
      font-size: .78rem; font-weight: 600; color: var(--ink);
      white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
    }
    .act-name:hover { color: var(--accent); }

    /* Job Detail Split View */
    .job-detail-head { padding: .85rem 1rem; margin-bottom: .8rem; display: flex; flex-direction: column; gap: .6rem; }
    .split-view { display: grid; grid-template-columns: minmax(0, 1.08fr) minmax(19rem, 1fr); gap: .8rem; align-items: start; }
    .grid-runs { padding: .85rem .95rem; overflow-x: auto; }
    .grid-strip { display: flex; align-items: flex-end; gap: 6px; padding: .4rem 0 .2rem; min-height: 7.4rem; }
    .grid-col {
      display: flex; flex-direction: column; align-items: center; gap: 4px;
      background: transparent; border: 1px solid transparent; border-radius: .42rem;
      padding: .25rem .2rem; min-width: 24px;
    }
    .grid-col:hover { background: var(--bg-inset); }
    .grid-col.selected { border-color: var(--accent); background: var(--accent-soft); }
    .dur-bar { width: 11px; border-radius: 3px; min-height: 6px; background: var(--skip-dot); }
    .dur-bar.succeeded { background: var(--good-dot); }
    .dur-bar.failed, .dur-bar.timed_out { background: var(--bad-dot); }
    .dur-bar.running { background: var(--info-dot); }
    .state-tile { width: 13px; height: 13px; border-radius: 3px; background: var(--skip-dot); }
    .state-tile.succeeded { background: var(--good-dot); }
    .state-tile.failed, .state-tile.timed_out { background: var(--bad-dot); }
    .state-tile.running { background: var(--info-dot); }
    .grid-ts { font-size: .62rem; color: var(--subtle); font-variant-numeric: tabular-nums; white-space: nowrap; }
    .run-inspector { padding: .9rem 1rem; }

    /* Gantt Timeline */
    .gantt-wrap { padding: .85rem 1rem; overflow-x: auto; }
    .gantt-axis {
      display: flex; justify-content: space-between; font-size: .66rem; color: var(--subtle);
      padding: 0 0 .4rem 12.6rem; font-variant-numeric: tabular-nums;
      border-bottom: 1px solid var(--border); margin-bottom: .35rem;
    }
    .gantt-row {
      display: grid; grid-template-columns: 12rem minmax(16rem, 1fr) 4.8rem;
      align-items: center; gap: .6rem; padding: .24rem 0; border-top: 1px solid var(--border); cursor: pointer;
    }
    .gantt-row:first-of-type { border-top: 0; }
    .gantt-row:hover { background: var(--bg-inset); }
    .gantt-label { font-size: .74rem; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .gantt-track { position: relative; height: 1.05rem; border-radius: .3rem; background: var(--bg-inset); }
    .gantt-bar { position: absolute; top: 2px; bottom: 2px; min-width: 5px; border-radius: .25rem; background: var(--skip-dot); }
    .gantt-bar.succeeded { background: var(--good-dot); }
    .gantt-bar.failed, .gantt-bar.timed_out { background: var(--bad-dot); }
    .gantt-bar.running { background: var(--info-dot); }
    .gantt-dur { font-size: .7rem; color: var(--muted); text-align: right; font-variant-numeric: tabular-nums; }

    /* Structured Log Viewer */
    .log-viewer { border-radius: .75rem; overflow: hidden; background: var(--log-bg); color: var(--log-ink); border: 1px solid var(--border); }
    .log-toolbar {
      display: flex; align-items: center; justify-content: space-between;
      flex-wrap: wrap; gap: .45rem; padding: .5rem .72rem;
      background: var(--bg-inset); border-bottom: 1px solid var(--border);
    }
    .log-group { border-bottom: 1px solid var(--border); }
    .log-group:last-child { border-bottom: 0; }
    .log-group summary {
      cursor: pointer; padding: .42rem .72rem; font-size: .75rem; font-weight: 660;
      display: flex; align-items: center; gap: .45rem;
    }
    .log-body { max-height: 24rem; overflow: auto; font: 12px/1.55 ui-monospace, "SF Mono", Menlo, monospace; padding: .2rem 0; }
    .log-line { display: grid; grid-template-columns: 3.1rem 2.6rem minmax(0, 1fr); gap: .45rem; padding: .04rem .6rem; align-items: baseline; }
    .log-line:hover { background: var(--accent-soft); }
    .log-ln { color: var(--subtle); text-align: right; user-select: none; font-size: 11px; }
    .log-lvl { font-size: 10px; font-weight: 740; border-radius: 3px; text-align: center; padding: 0 .22rem; border: 1px solid var(--border); }
    .log-lvl.ERR { background: var(--bad-bg); color: var(--bad); border-color: rgba(244, 63, 94, .3); }
    .log-lvl.WRN { background: var(--warn-bg); color: var(--warn); border-color: rgba(245, 158, 11, .3); }
    .log-lvl.INF { background: var(--info-bg); color: var(--info); border-color: rgba(56, 189, 248, .28); }
    .log-txt { white-space: pre-wrap; word-break: break-word; }

    /* Clean 2-Pane Lineage Explorer (Domain Map + Sugiyama Barycenter) */
    .dag-explorer { display: grid; grid-template-columns: 15.5rem minmax(0, 1fr); gap: .75rem; align-items: start; }
    .dag-explorer.with-inspector { grid-template-columns: 14.5rem minmax(0, 1fr) minmax(18rem, 23rem); }
    .dag-tree-pane { padding: .7rem; max-height: 41rem; overflow: auto; }
    .domain-group summary {
      cursor: pointer; font-size: .77rem; font-weight: 680; padding: .24rem .3rem;
      border-radius: .4rem; display: flex; align-items: center; justify-content: space-between;
    }
    .domain-group summary:hover { background: var(--bg-inset); }
    .tree-node {
      display: flex; align-items: center; justify-content: space-between; gap: .35rem;
      width: 100%; border: 0; background: transparent; text-align: left;
      padding: .2rem .45rem .2rem .9rem; border-radius: .38rem;
      font-size: .73rem; color: var(--muted);
    }
    .tree-node:hover { background: var(--bg-inset); color: var(--ink); }
    .tree-node.active { background: var(--accent-soft); color: var(--accent); font-weight: 640; }

    .dag-shell { overflow: hidden; display: flex; flex-direction: column; }
    .dag-bar {
      display: flex; align-items: center; flex-wrap: wrap; gap: .45rem;
      padding: .56rem .75rem; border-bottom: 1px solid var(--border); background: var(--bg-surface);
    }
    .dag-viewport {
      position: relative; height: 36.5rem; overflow: hidden; cursor: grab;
      background-color: var(--bg-canvas);
      background-image: radial-gradient(circle, var(--border) 1px, transparent 1px);
      background-size: 20px 20px;
    }
    .dag-viewport.dragging { cursor: grabbing; }
    .dag-viewport svg { display: block; transform-origin: 0 0; }
    .dag-layer-hdr { fill: var(--subtle); font-size: 10px; font-weight: 700; text-transform: uppercase; letter-spacing: .07em; }
    @keyframes waterFlow { from { stroke-dashoffset: 32; } to { stroke-dashoffset: 0; } }
    .edge-pipe { stroke: var(--conduit); stroke-width: 2; fill: none; }
    .edge-pipe.domain { stroke-width: 4; stroke-linecap: round; }
    .edge-stream {
      stroke: url(#arisooFlow); stroke-width: 2; fill: none;
      stroke-dasharray: 6 10; stroke-linecap: round;
      animation: waterFlow 1.8s linear infinite;
    }
    .edge-pipe.dim, .edge-stream.dim { opacity: .16; }
    .edge-pipe.hot { stroke: var(--accent); stroke-width: 2.6; opacity: .5; }
    .edge-stream.hot { stroke-width: 2.5; animation-duration: .85s; }
    .g-node { cursor: pointer; }
    .g-node rect.bg { fill: var(--bg-surface); stroke: var(--border-strong); stroke-width: 1; }
    .g-node:hover rect.bg { stroke: var(--accent); }
    .g-node.selected rect.bg { stroke: var(--accent); stroke-width: 2; }
    .g-node.dim { opacity: .24; }
    .g-node text.title { fill: var(--ink); font-size: 11.5px; font-weight: 650; }
    .g-node text.meta { fill: var(--subtle); font-size: 9.8px; font-weight: 540; }
    .edge-badge-bg { fill: var(--bg-surface); stroke: var(--border); stroke-width: 1; }
    .edge-badge-txt { fill: var(--muted); font-size: 9.6px; font-weight: 640; }
    .inspector { padding: .88rem .95rem; max-height: 41rem; overflow: auto; }

    /* Chips & Switches */
    .chip-list { display: flex; flex-wrap: wrap; gap: .3rem; margin: .3rem 0 .55rem; }
    .chip {
      border: 1px solid var(--border); background: var(--bg-inset); color: var(--muted);
      border-radius: 999px; padding: .15rem .54rem; font-size: .71rem; font-weight: 600;
    }
    .chip:hover { color: var(--ink); border-color: var(--border-strong); }
    .chip.active { background: var(--accent-soft); color: var(--accent); border-color: var(--accent-border); }
    .switch {
      display: inline-flex; align-items: center; gap: .36rem;
      border: 1px solid var(--border); border-radius: 999px;
      background: var(--bg-inset); padding: .14rem .5rem .14rem .22rem;
      font-size: .71rem; font-weight: 600; color: var(--muted);
    }
    .switch .knob { width: 1.06rem; height: .7rem; border-radius: 999px; background: var(--border-strong); position: relative; }
    .switch .knob::after {
      content: ""; position: absolute; top: 2px; left: 2px; width: 7px; height: 7px;
      border-radius: 50%; background: #fff; transition: transform .12s ease;
    }
    .switch.on { color: var(--good); background: var(--good-bg); border-color: rgba(22, 163, 74, .28); }
    .switch.on .knob { background: var(--good-dot); }
    .switch.on .knob::after { transform: translateX(6px); }

    /* Multi-tab SQL Explorer */
    .sql-layout { display: grid; grid-template-columns: 16rem minmax(0, 1fr); gap: .75rem; }
    .catalog-pane { padding: .7rem; max-height: 45rem; overflow: auto; }
    .cat-schema { margin-bottom: .45rem; }
    .cat-schema summary { cursor: pointer; font-size: .76rem; font-weight: 680; color: var(--ink); padding: .18rem .2rem; }
    .cat-tbl {
      display: block; width: 100%; text-align: left; border: 0; background: transparent;
      padding: .16rem .4rem .16rem .8rem; border-radius: .38rem; font-size: .73rem; color: var(--muted);
    }
    .cat-tbl:hover { background: var(--bg-inset); color: var(--ink); }
    .cat-tbl-wrap { margin: .08rem 0; }
    .cat-tbl-wrap > summary {
      list-style: none; display: flex; align-items: center; gap: .32rem;
      padding: .18rem .32rem .18rem .45rem; border-radius: .38rem; cursor: pointer; font-size: .72rem;
    }
    .cat-tbl-wrap > summary:hover { background: var(--bg-inset); }
    .cat-tbl-wrap > summary::-webkit-details-marker { display: none; }
    .cat-badge {
      display: inline-flex; align-items: center; justify-content: center;
      width: 1.05rem; height: 1.05rem; border-radius: .28rem; font-size: .62rem; font-weight: 700;
      background: var(--bg-inset); color: var(--muted); border: 1px solid var(--border); flex: 0 0 auto;
    }
    .cat-badge.v { color: var(--accent); border-color: var(--accent-border); background: var(--accent-soft); }
    .cat-name {
      flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap;
      border: 0; background: transparent; text-align: left; color: var(--ink); font-size: .72rem; padding: 0;
    }
    .cat-name:hover { color: var(--accent); }
    .cat-stat { font-size: .62rem; color: var(--subtle); white-space: nowrap; flex: 0 0 auto; }
    .cat-info {
      border: 0; background: transparent; color: var(--subtle); font-size: .66rem;
      padding: .04rem .26rem; border-radius: .28rem; flex: 0 0 auto;
    }
    .cat-info:hover { color: var(--accent); background: var(--accent-soft); }
    .cat-col { padding: .06rem .4rem .06rem 1.85rem; font-size: .66rem; color: var(--subtle); cursor: pointer; }
    .cat-col:hover { color: var(--accent); }
    .cat-kpis {
      display: grid; grid-template-columns: repeat(auto-fit, minmax(9.5rem, 1fr));
      gap: .55rem; margin-bottom: .75rem;
    }
    .cat-kpi {
      padding: .62rem .78rem; border: 1px solid var(--border); border-radius: .6rem; background: var(--bg-surface);
    }
    .cat-kpi .k { font-size: .66rem; font-weight: 640; color: var(--subtle); text-transform: uppercase; letter-spacing: .04em; }
    .cat-kpi .v { font-size: 1.05rem; font-weight: 720; color: var(--ink); margin-top: .16rem; }
    .cat-kpi .s { font-size: .68rem; color: var(--muted); margin-top: .08rem; }

    /* Visual Explain Plan */
    .explain-panel { padding: .82rem; display: flex; flex-direction: column; gap: .68rem; }
    .explain-head { display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: .5rem; }
    .explain-tree { overflow-x: auto; }
    .explain-row {
      margin-inline-start: var(--depth, 0rem); display: flex; align-items: center;
      gap: .45rem; min-height: 2rem; padding: 0 .45rem; position: relative;
    }
    .explain-row[data-branch]::before {
      content: ""; height: 1.06rem; width: .65rem; position: absolute; inset: 0 auto auto -.65rem;
      border-left: 1px solid var(--border-strong); border-bottom: 1px solid var(--border-strong);
    }
    .explain-flow { overflow: auto; }
    .explain-flow svg { display: block; min-width: 26rem; }
    .explain-flow path { stroke: var(--border-strong); stroke-width: 1; fill: none; }
    .explain-flow rect { fill: var(--bg-inset); stroke: var(--border-strong); }
    .explain-flow g { cursor: pointer; }
    .explain-flow g:focus rect { stroke: var(--accent); stroke-width: 2; }
    .explain-flow text { fill: var(--ink); font-size: 12px; }
    .explain-inspector { padding: .6rem; border-top: 1px solid var(--border); }
    .memory-entries { display: grid; gap: .5rem; padding-top: .5rem; }
    .memory-entries p { white-space: pre-wrap; overflow-wrap: anywhere; }
    .memory-namespace { padding-inline-start: .7rem; }
    .sql-preview-diff { display: grid; gap: .5rem; grid-template-columns: repeat(auto-fit, minmax(16rem, 1fr)); }
    .sql-preview-diff pre { overflow: auto; }
    .explain-op {
      display: inline-flex; align-items: center; border-radius: .36rem;
      padding: .1rem .44rem; font-size: .68rem; font-weight: 700; letter-spacing: .02em;
      border: 1px solid var(--border); background: var(--bg-inset); color: var(--ink);
    }
    .explain-op.scan { background: var(--info-bg); color: var(--info); border-color: rgba(14, 165, 233, .28); }
    .explain-op.join { background: var(--warn-bg); color: var(--warn); border-color: rgba(217, 119, 6, .28); }
    .explain-op.agg { background: var(--accent-soft); color: var(--accent); border-color: var(--accent-border); }
    .explain-op.filter { background: var(--good-bg); color: var(--good); border-color: rgba(22, 163, 74, .28); }
    .explain-op.cte { background: var(--bg-inset); color: var(--ink); border-color: var(--border-strong); }
    pre.explain-raw {
      margin: 0; padding: .68rem .8rem; border-radius: .55rem;
      background: var(--log-bg); color: var(--log-ink); border: 1px solid var(--border);
      overflow: auto; font: 11.5px/1.45 ui-monospace, "SF Mono", Menlo, monospace;
      white-space: pre; max-height: 28rem;
    }
    .sql-main { display: flex; flex-direction: column; gap: .7rem; min-width: 0; }
    .sql-tabs { display: flex; align-items: center; gap: .25rem; flex-wrap: wrap; margin-bottom: .45rem; }
    .sql-tab {
      display: inline-flex; align-items: center; gap: .32rem;
      border: 1px solid var(--border); background: var(--bg-inset); color: var(--muted);
      border-radius: .45rem; padding: .22rem .58rem; font-size: .72rem; font-weight: 600;
    }
    .sql-tab.active { background: var(--bg-surface); color: var(--ink); border-color: var(--accent-border); }
    .sql-tab-close { opacity: .65; padding-left: .12rem; }
    .sql-tab-close:hover { opacity: 1; color: var(--bad); }
    .editor-card { padding: .82rem; }
    pre.code {
      margin: .35rem 0 0; padding: .66rem .78rem; border-radius: .55rem;
      background: var(--log-bg); color: var(--log-ink); border: 1px solid var(--border);
      overflow: auto; font: 12px/1.5 ui-monospace, "SF Mono", Menlo, monospace;
      white-space: pre-wrap; word-break: break-word; max-height: 20rem;
    }

    /* Pool Capacity Gauges */
    .pool-card { padding: .78rem .9rem; }
    .pool-bar { height: .44rem; border-radius: 999px; background: var(--bg-inset); overflow: hidden; margin-top: .45rem; }
    .pool-fill { height: 100%; border-radius: 999px; background: var(--accent); }
    .snippet-card { padding: .82rem; }
    .snippet-head { display: flex; align-items: center; justify-content: space-between; gap: .5rem; }
    .ops-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(20rem, 1fr)); gap: .75rem; }

    /* Command Palette & Drawer */
    .cmd-backdrop, .drawer-backdrop {
      position: fixed; inset: 0; z-index: 70;
      background: rgba(10, 12, 18, .48);
      backdrop-filter: blur(8px); -webkit-backdrop-filter: blur(8px);
    }
    .cmd-backdrop { display: flex; justify-content: center; align-items: flex-start; padding-top: 12vh; }
    .drawer-backdrop { display: flex; justify-content: flex-end; align-items: stretch; z-index: 60; }
    [hidden] { display: none !important; }
    #cmd-palette {
      width: min(38rem, 92vw); background: var(--bg-surface); border: 1px solid var(--border);
      border-radius: .85rem; overflow: hidden; box-shadow: var(--shadow-lg);
    }
    .cmd-input-wrap { display: flex; align-items: center; gap: .55rem; padding: .68rem .85rem; border-bottom: 1px solid var(--border); }
    #cmd-input { flex: 1; border: 0; background: transparent; padding: .2rem; font-size: .92rem; box-shadow: none; }
    #cmd-results { max-height: 22rem; overflow: auto; padding: .35rem; }
    .cmd-item {
      display: flex; align-items: center; justify-content: space-between; gap: .6rem;
      width: 100%; border: 0; background: transparent; text-align: left;
      padding: .46rem .65rem; border-radius: .48rem; font-size: .8rem;
    }
    .cmd-item:hover, .cmd-item.active { background: var(--accent-soft); color: var(--accent); }
    .cmd-group { font-size: .64rem; font-weight: 700; text-transform: uppercase; letter-spacing: .07em; color: var(--subtle); padding: .45rem .65rem .18rem; }
    .drawer {
      width: min(38rem, 100vw); height: 100%; overflow: auto;
      padding: 1.1rem 1.2rem; background: var(--bg-surface); border-left: 1px solid var(--border);
      box-shadow: var(--shadow-lg);
    }
    .drawer-head {
      display: flex; align-items: center; justify-content: space-between; gap: .5rem;
      margin-bottom: .8rem; padding-bottom: .55rem; border-bottom: 1px solid var(--border);
    }
    .toast {
      position: fixed; bottom: 1rem; right: 1rem; z-index: 90;
      padding: .52rem .9rem; border-radius: .6rem; font-size: .79rem; font-weight: 600;
      background: var(--bg-surface); border: 1px solid var(--border-strong); box-shadow: var(--shadow-lg);
    }

    /* Responsive */
    @media (max-width: 1080px) {
      .bento-2, .split-view, .sql-layout, .dag-explorer, .dag-explorer.with-inspector { grid-template-columns: 1fr; }
    }
    @media (max-width: 820px) {
      .app-shell, .app-shell.rail-collapsed { grid-template-columns: 1fr; }
      .sidebar {
        position: static; height: auto; border-right: 0; border-bottom: 1px solid var(--border);
        flex-direction: row; align-items: center; overflow-x: auto; padding: .4rem .6rem;
      }
      .rail-brand { border-bottom: 0; padding: 0; }
      .brand-copy, .nav-group-label, .rail-footer { display: none; }
      .sidebar nav[role="tablist"] { flex-direction: row; overflow-x: auto; }
      .sidebar button[role="tab"] { width: auto; padding: .35rem .65rem; font-size: .78rem; }
    }
    @media (prefers-reduced-motion: reduce) {
      .edge-stream { animation: none; }
      * { transition: none !important; }
    }
    """#
}
