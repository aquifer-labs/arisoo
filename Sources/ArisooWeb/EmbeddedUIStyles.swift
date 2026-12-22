enum EmbeddedUIStyles {
  static let css = #"""
    :root {
      color-scheme: light dark;
      --bg-base: #f4f1fc;
      --mesh-1: rgba(139, 108, 255, 0.24);
      --mesh-2: rgba(56, 189, 248, 0.19);
      --mesh-3: rgba(196, 181, 253, 0.28);
      --mesh-4: rgba(52, 211, 153, 0.11);
      --glass: rgba(255, 255, 255, 0.66);
      --glass-strong: rgba(255, 255, 255, 0.84);
      --glass-rail: rgba(255, 255, 255, 0.72);
      --glass-border: rgba(124, 92, 255, 0.16);
      --glass-rim: rgba(255, 255, 255, 0.9);
      --shadow: 0 8px 28px rgba(74, 52, 148, 0.09), 0 1px 4px rgba(34, 24, 72, 0.05);
      --shadow-lg: 0 22px 60px rgba(64, 42, 138, 0.18), 0 4px 14px rgba(24, 16, 56, 0.08);
      --ink: #1a1530;
      --muted: #5a5277;
      --subtle: #7b7399;
      --line: rgba(124, 92, 255, 0.13);
      --lav: #7c5cff;
      --lav-2: #6366f1;
      --lav-soft: rgba(124, 92, 255, 0.12);
      --aqua: #0284c7;
      --aqua-bright: #38bdf8;
      --aqua-soft: rgba(14, 165, 233, 0.13);
      --good: #15803d;
      --good-solid: #16a34a;
      --good-bg: rgba(22, 163, 74, 0.13);
      --warn: #b45309;
      --warn-solid: #d97706;
      --warn-bg: rgba(217, 119, 6, 0.13);
      --bad: #be123c;
      --bad-solid: #e11d48;
      --bad-bg: rgba(225, 29, 72, 0.13);
      --skip-solid: #94a3b8;
      --conduit: rgba(124, 92, 255, 0.22);
      --code-bg: rgba(24, 18, 48, 0.048);
      --log-bg: #f8f7fc;
      --log-ink: #231c3d;
      --rail-w: 15.2rem;
      --rail-collapsed: 4.1rem;
      font: 13.5px/1.46 -apple-system, BlinkMacSystemFont, "SF Pro Text", "SF Pro Display", system-ui, sans-serif;
    }
    @media (prefers-color-scheme: dark) {
      :root:not([data-theme="light"]) {
        --bg-base: #0b0914;
        --mesh-1: rgba(124, 92, 255, 0.28);
        --mesh-2: rgba(14, 165, 233, 0.20);
        --mesh-3: rgba(91, 33, 182, 0.22);
        --mesh-4: rgba(16, 185, 129, 0.09);
        --glass: rgba(22, 17, 40, 0.66);
        --glass-strong: rgba(28, 22, 50, 0.86);
        --glass-rail: rgba(18, 14, 34, 0.78);
        --glass-border: rgba(196, 181, 253, 0.16);
        --glass-rim: rgba(255, 255, 255, 0.12);
        --shadow: 0 12px 36px rgba(0, 0, 0, 0.42), 0 1px 0 rgba(255, 255, 255, 0.04) inset;
        --shadow-lg: 0 24px 64px rgba(0, 0, 0, 0.64), 0 1px 0 rgba(255, 255, 255, 0.06) inset;
        --ink: #f1edff;
        --muted: #b8aed6;
        --subtle: #8b81ad;
        --line: rgba(196, 181, 253, 0.12);
        --lav: #a78bfa;
        --lav-2: #818cf8;
        --lav-soft: rgba(167, 139, 250, 0.17);
        --aqua: #38bdf8;
        --aqua-bright: #38bdf8;
        --aqua-soft: rgba(56, 189, 248, 0.16);
        --good: #4ade80;
        --good-solid: #22c55e;
        --good-bg: rgba(34, 197, 94, 0.16);
        --warn: #fbbf24;
        --warn-solid: #f59e0b;
        --warn-bg: rgba(245, 158, 11, 0.16);
        --bad: #fb7185;
        --bad-solid: #f43f5e;
        --bad-bg: rgba(244, 63, 94, 0.18);
        --skip-solid: #64748b;
        --conduit: rgba(167, 139, 250, 0.28);
        --code-bg: rgba(255, 255, 255, 0.055);
        --log-bg: #110d20;
        --log-ink: #e9e4ff;
      }
    }
    :root[data-theme="dark"] {
      color-scheme: dark;
      --bg-base: #0b0914;
      --mesh-1: rgba(124, 92, 255, 0.28);
      --mesh-2: rgba(14, 165, 233, 0.20);
      --mesh-3: rgba(91, 33, 182, 0.22);
      --mesh-4: rgba(16, 185, 129, 0.09);
      --glass: rgba(22, 17, 40, 0.66);
      --glass-strong: rgba(28, 22, 50, 0.86);
      --glass-rail: rgba(18, 14, 34, 0.78);
      --glass-border: rgba(196, 181, 253, 0.16);
      --glass-rim: rgba(255, 255, 255, 0.12);
      --shadow: 0 12px 36px rgba(0, 0, 0, 0.42), 0 1px 0 rgba(255, 255, 255, 0.04) inset;
      --shadow-lg: 0 24px 64px rgba(0, 0, 0, 0.64), 0 1px 0 rgba(255, 255, 255, 0.06) inset;
      --ink: #f1edff;
      --muted: #b8aed6;
      --subtle: #8b81ad;
      --line: rgba(196, 181, 253, 0.12);
      --lav: #a78bfa;
      --lav-2: #818cf8;
      --lav-soft: rgba(167, 139, 250, 0.17);
      --aqua: #38bdf8;
      --aqua-bright: #38bdf8;
      --aqua-soft: rgba(56, 189, 248, 0.16);
      --good: #4ade80;
      --good-solid: #22c55e;
      --good-bg: rgba(34, 197, 94, 0.16);
      --warn: #fbbf24;
      --warn-solid: #f59e0b;
      --warn-bg: rgba(245, 158, 11, 0.16);
      --bad: #fb7185;
      --bad-solid: #f43f5e;
      --bad-bg: rgba(244, 63, 94, 0.18);
      --skip-solid: #64748b;
      --conduit: rgba(167, 139, 250, 0.28);
      --code-bg: rgba(255, 255, 255, 0.055);
      --log-bg: #110d20;
      --log-ink: #e9e4ff;
    }

    * { box-sizing: border-box; }
    html, body { min-height: 100%; }
    body {
      margin: 0;
      color: var(--ink);
      background-color: var(--bg-base);
      background-image:
        radial-gradient(64rem 46rem at 8% -8%, var(--mesh-1), transparent 62%),
        radial-gradient(52rem 40rem at 96% 4%, var(--mesh-2), transparent 56%),
        radial-gradient(48rem 44rem at 70% 98%, var(--mesh-3), transparent 60%),
        radial-gradient(36rem 32rem at 18% 84%, var(--mesh-4), transparent 60%);
      background-attachment: fixed;
      -webkit-font-smoothing: antialiased;
    }
    button, input, select, textarea { font: inherit; color: inherit; }
    button { cursor: pointer; }
    :focus-visible { outline: 2px solid var(--lav); outline-offset: 2px; }

    .glass {
      background: var(--glass);
      border: 1px solid var(--glass-border);
      box-shadow: var(--shadow), inset 0 1px 0 var(--glass-rim);
      backdrop-filter: blur(22px) saturate(180%);
      -webkit-backdrop-filter: blur(22px) saturate(180%);
    }

    /* Airflow 3.0+ App Shell: Collapsible Sidebar Rail + Sticky Topbar */
    .app-shell {
      display: grid;
      grid-template-columns: var(--rail-w) minmax(0, 1fr);
      min-height: 100vh;
      gap: 0;
    }
    .app-shell.rail-collapsed {
      grid-template-columns: var(--rail-collapsed) minmax(0, 1fr);
    }
    .sidebar {
      position: sticky;
      top: 0;
      height: 100vh;
      z-index: 35;
      background: var(--glass-rail);
      border-right: 1px solid var(--glass-border);
      backdrop-filter: blur(26px) saturate(185%);
      -webkit-backdrop-filter: blur(26px) saturate(185%);
      display: flex;
      flex-direction: column;
      padding: .75rem .6rem;
      gap: .65rem;
      overflow: hidden auto;
      transition: width .16s ease;
    }
    .rail-brand {
      display: flex; align-items: center; gap: .6rem;
      padding: .25rem .35rem .55rem;
      border-bottom: 1px solid var(--line);
      min-width: 0;
    }
    .logo {
      width: 2.1rem; height: 2.1rem; flex: 0 0 auto;
      filter: drop-shadow(0 5px 12px rgba(124, 92, 255, .32));
    }
    .brand-copy { display: flex; flex-direction: column; min-width: 0; }
    .brand-kicker {
      font-size: .64rem; font-weight: 760; letter-spacing: .11em;
      text-transform: uppercase; color: var(--lav);
    }
    .brand-sub {
      font-size: .78rem; font-weight: 680; color: var(--ink);
      white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
    }
    .nav-group { display: flex; flex-direction: column; gap: .18rem; }
    .nav-group-label {
      font-size: .63rem; font-weight: 720; text-transform: uppercase;
      letter-spacing: .09em; color: var(--subtle);
      padding: .45rem .55rem .2rem;
    }
    .sidebar nav[role="tablist"] {
      display: flex; flex-direction: column; gap: .2rem;
      flex: 1 1 auto;
    }
    .sidebar button[role="tab"] {
      position: relative;
      display: flex; align-items: center; gap: .6rem;
      width: 100%; border: 1px solid transparent; border-radius: .78rem;
      background: transparent; color: var(--muted);
      padding: .5rem .62rem; font-size: .83rem; font-weight: 600;
      text-align: left; white-space: nowrap; overflow: hidden;
      transition: background .15s ease, color .15s ease, border-color .15s ease;
    }
    .sidebar button[role="tab"]:hover {
      color: var(--ink); background: var(--lav-soft);
    }
    .sidebar button[role="tab"][aria-selected="true"] {
      color: #fff;
      background: linear-gradient(135deg, #7c5cff 0%, #6366f1 56%, #0ea5e9 100%);
      box-shadow: 0 5px 16px rgba(124, 92, 255, .32), inset 0 1px 0 rgba(255, 255, 255, .30);
    }
    .sidebar button[role="tab"][data-badge]::after {
      content: attr(data-badge);
      margin-left: auto;
      font-size: .67rem; font-weight: 720; font-variant-numeric: tabular-nums;
      padding: .08rem .42rem; border-radius: 999px;
      background: var(--code-bg); color: var(--muted);
    }
    .sidebar button[role="tab"][data-badge-tone="bad"]::after {
      background: var(--bad-solid); color: #fff;
    }
    .sidebar button[role="tab"][data-badge-tone="warn"]::after {
      background: var(--warn-bg); color: var(--warn);
    }
    .sidebar button[role="tab"][aria-selected="true"][data-badge]::after {
      background: rgba(255, 255, 255, .24); color: #fff;
    }
    .nav-ico { width: 1.05rem; height: 1.05rem; flex: 0 0 auto; opacity: .92; }
    .rail-footer {
      border-top: 1px solid var(--line);
      padding-top: .55rem;
      display: flex; flex-direction: column; gap: .35rem;
    }
    .rail-btn {
      display: flex; align-items: center; justify-content: center; gap: .45rem;
      width: 100%; border: 1px solid var(--glass-border); border-radius: .7rem;
      background: var(--code-bg); color: var(--muted);
      padding: .36rem .55rem; font-size: .74rem; font-weight: 620;
    }
    .rail-btn:hover { color: var(--ink); border-color: var(--lav); }
    .app-shell.rail-collapsed .brand-copy,
    .app-shell.rail-collapsed .nav-group-label,
    .app-shell.rail-collapsed .rail-btn span,
    .app-shell.rail-collapsed .sidebar button[role="tab"]::after {
      display: none;
    }
    .app-shell.rail-collapsed .sidebar button[role="tab"] {
      font-size: 0; justify-content: center; padding: .55rem;
    }
    .app-shell.rail-collapsed .nav-ico { margin: 0; width: 1.18rem; height: 1.18rem; }
    .app-shell.rail-collapsed .rail-brand { justify-content: center; padding-inline: 0; }

    /* Main Column & Compact Topbar */
    .workspace {
      display: flex; flex-direction: column; min-width: 0;
      padding: .7rem clamp(.8rem, 2.2vw, 1.5rem) 2.5rem;
      gap: .95rem;
    }
    header.topbar {
      position: sticky; top: .55rem; z-index: 25;
      border-radius: 1.1rem;
      padding: .52rem .85rem;
      display: flex; align-items: center; flex-wrap: wrap; gap: .55rem;
    }
    .topbar-left {
      display: flex; align-items: center; gap: .55rem; min-width: 0; margin-right: auto;
    }
    .title-stack { display: flex; flex-direction: column; min-width: 0; }
    .breadcrumb {
      font-size: .68rem; font-weight: 620; color: var(--subtle);
      display: flex; align-items: center; gap: .28rem;
      white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
    }
    h1 {
      margin: 0; font-size: 1.05rem; font-weight: 740; letter-spacing: -.025em;
      line-height: 1.15; white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
    }
    h2 { margin: 0; font-size: .98rem; font-weight: 700; letter-spacing: -.018em; }
    h3 { margin: 0 0 .45rem; font-size: .86rem; font-weight: 670; }
    .topbar-right { display: flex; align-items: center; flex-wrap: wrap; gap: .38rem; }

    .cmd-trigger {
      display: inline-flex; align-items: center; gap: .5rem;
      border: 1px solid var(--glass-border); background: var(--glass-strong);
      border-radius: .7rem; padding: .3rem .62rem;
      font-size: .76rem; font-weight: 560; color: var(--muted);
    }
    .cmd-trigger:hover { border-color: var(--lav); color: var(--ink); }
    kbd {
      display: inline-block; padding: .04rem .34rem; border-radius: .34rem;
      font: 10.5px/1.35 ui-monospace, "SF Mono", Menlo, monospace;
      background: var(--code-bg); border: 1px solid var(--line); color: var(--muted);
    }

    .pill {
      display: inline-flex; align-items: center; gap: .3rem;
      border-radius: 999px; padding: .18rem .58rem;
      font-size: .72rem; font-weight: 630;
      background: var(--lav-soft); color: var(--lav);
      border: 1px solid rgba(124, 92, 255, .14);
      white-space: nowrap;
    }
    .pill.aqua { background: var(--aqua-soft); color: var(--aqua); border-color: rgba(14, 165, 233, .22); }
    .pill.good { background: var(--good-bg); color: var(--good); border-color: rgba(22, 163, 74, .22); }
    .pill.warn { background: var(--warn-bg); color: var(--warn); border-color: rgba(217, 119, 6, .22); }
    .pill.bad { background: var(--bad-bg); color: var(--bad); border-color: rgba(225, 29, 72, .22); }
    .pill.neutral { background: var(--code-bg); color: var(--muted); border-color: var(--line); }
    .dot { width: .44rem; height: .44rem; border-radius: 50%; background: currentColor; flex: 0 0 auto; }

    .btn {
      display: inline-flex; align-items: center; justify-content: center; gap: .36rem;
      border: 1px solid transparent; border-radius: .68rem;
      padding: .38rem .78rem; font-size: .78rem; font-weight: 640;
      transition: transform .1s ease, opacity .14s ease, border-color .14s ease;
    }
    .btn:active { transform: translateY(1px); }
    .btn:disabled { opacity: .5; cursor: wait; }
    .btn.primary {
      color: #fff;
      background: linear-gradient(135deg, #7c5cff 0%, #0ea5e9 100%);
      box-shadow: 0 5px 16px rgba(124, 92, 255, .26), inset 0 1px 0 rgba(255, 255, 255, .28);
    }
    .btn.soft { color: var(--lav); background: var(--lav-soft); border-color: var(--glass-border); }
    .btn.soft:hover { border-color: var(--lav); }
    .btn.ghost { color: var(--muted); background: var(--code-bg); border-color: var(--line); }
    .btn.ghost:hover { color: var(--ink); border-color: var(--glass-border); }
    .btn.danger { color: var(--bad); background: var(--bad-bg); border-color: rgba(225, 29, 72, .22); }
    .btn.sm { padding: .24rem .56rem; font-size: .72rem; border-radius: .56rem; }
    .btn.icon-only { padding: .26rem .46rem; }
    .icon-btn {
      border: 1px solid var(--glass-border); background: var(--glass);
      border-radius: 999px; padding: .24rem .62rem; font-size: .72rem; font-weight: 630;
      color: var(--muted);
    }
    .icon-btn:hover { color: var(--ink); border-color: var(--lav); }

    .section-head {
      display: flex; align-items: center; justify-content: space-between;
      flex-wrap: wrap; gap: .55rem; margin: 1rem 0 .55rem;
    }
    .section-head:first-child { margin-top: .1rem; }
    .toolbar { display: flex; align-items: center; flex-wrap: wrap; gap: .4rem; }
    .segmented {
      display: inline-flex; padding: .16rem; border-radius: .65rem;
      background: var(--code-bg); border: 1px solid var(--line); gap: .12rem;
    }
    .segmented button {
      border: 0; border-radius: .5rem; background: transparent;
      padding: .22rem .58rem; font-size: .72rem; font-weight: 630; color: var(--muted);
    }
    .segmented button:hover { color: var(--ink); }
    .segmented button.active {
      background: var(--glass-strong); color: var(--ink);
      box-shadow: 0 1px 4px rgba(24, 16, 56, .12);
    }

    input[type="search"], input[type="text"], input[type="number"], select, textarea {
      border: 1px solid var(--glass-border); border-radius: .65rem;
      background: var(--glass-strong); padding: .34rem .62rem; outline: none;
      font-size: .8rem;
    }
    input:focus, select:focus, textarea:focus {
      border-color: var(--lav); box-shadow: 0 0 0 3px var(--lav-soft);
    }
    textarea {
      width: 100%; resize: vertical;
      font: 12.5px/1.52 ui-monospace, "SF Mono", Menlo, monospace;
    }

    /* Airflow 3.0+ Home: Subsystem Health Strip + Segmented Bar + Bento */
    .health-strip {
      display: grid; grid-template-columns: repeat(auto-fit, minmax(11.5rem, 1fr));
      gap: .55rem; margin-bottom: .8rem;
    }
    .health-tile {
      border-radius: .95rem; padding: .62rem .82rem;
      display: flex; align-items: center; justify-content: space-between; gap: .5rem;
    }
    .health-tile .ht-meta { display: flex; flex-direction: column; min-width: 0; }
    .health-tile .ht-name { font-size: .68rem; font-weight: 680; text-transform: uppercase; letter-spacing: .06em; color: var(--subtle); }
    .health-tile .ht-val { font-size: .88rem; font-weight: 700; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }

    .kpi-grid {
      display: grid; grid-template-columns: repeat(auto-fit, minmax(11.8rem, 1fr));
      gap: .65rem; margin-bottom: .8rem;
    }
    .kpi {
      border-radius: 1rem; padding: .78rem .95rem;
      display: flex; flex-direction: column; gap: .2rem;
      text-align: left; width: 100%;
    }
    button.kpi { cursor: pointer; transition: border-color .14s ease, transform .1s ease; }
    button.kpi:hover { border-color: var(--lav); transform: translateY(-1px); }
    .kpi-label { font-size: .67rem; font-weight: 700; color: var(--muted); text-transform: uppercase; letter-spacing: .06em; }
    .kpi-val { font-size: 1.42rem; font-weight: 780; letter-spacing: -.03em; font-variant-numeric: tabular-nums; }
    .kpi-sub { font-size: .72rem; color: var(--subtle); }

    .seg-card { border-radius: 1rem; padding: .75rem .95rem; margin-bottom: .85rem; }
    .seg-head { display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: .5rem; margin-bottom: .45rem; }
    .seg-bar {
      display: flex; height: .62rem; border-radius: 999px; overflow: hidden;
      background: var(--code-bg); gap: 2px;
    }
    .seg-bar span { display: block; height: 100%; transition: width .25s ease; }
    .seg-ok { background: var(--good-solid); }
    .seg-run { background: linear-gradient(90deg, #7c5cff, #38bdf8, #7c5cff); background-size: 200% 100%; animation: shimmer 1.6s linear infinite; }
    .seg-bad { background: var(--bad-solid); }
    .seg-skip { background: var(--skip-solid); }
    @keyframes shimmer { from { background-position: 200% 0; } to { background-position: -200% 0; } }
    .seg-legend { display: flex; flex-wrap: wrap; gap: .75rem; margin-top: .48rem; font-size: .73rem; color: var(--muted); font-variant-numeric: tabular-nums; }
    .seg-legend i { display: inline-block; width: .52rem; height: .52rem; border-radius: 2px; margin-right: .3rem; vertical-align: middle; }

    .alert-banner {
      border-radius: 1rem; padding: .72rem .92rem; margin-bottom: .85rem;
      border: 1px solid rgba(225, 29, 72, .28); background: var(--bad-bg);
      display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: .55rem;
    }
    .alert-banner.warn { border-color: rgba(217, 119, 6, .28); background: var(--warn-bg); }
    .alert-title { font-weight: 700; font-size: .82rem; color: var(--bad); }
    .alert-banner.warn .alert-title { color: var(--warn); }

    .bento-2 {
      display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1.15fr); gap: .8rem;
      align-items: start;
    }
    .cards {
      display: grid; grid-template-columns: repeat(auto-fill, minmax(15rem, 1fr)); gap: .62rem;
    }
    .card { border-radius: .95rem; padding: .78rem .9rem; overflow-wrap: anywhere; }
    .card-top { display: flex; align-items: flex-start; justify-content: space-between; gap: .4rem; margin-bottom: .3rem; }
    .card strong { font-size: .83rem; }
    .muted { color: var(--muted); }
    .subtle { color: var(--subtle); }
    .error { color: var(--bad); font-weight: 620; }
    .mono { font-family: ui-monospace, "SF Mono", Menlo, monospace; font-size: .79em; }

    /* Tables */
    .surface { border-radius: 1rem; overflow: hidden; }
    .scroll { overflow: auto; }
    table { width: 100%; border-collapse: collapse; font-variant-numeric: tabular-nums; }
    th, td { padding: .5rem .72rem; text-align: left; vertical-align: middle; }
    th {
      font-size: .68rem; font-weight: 720; text-transform: uppercase; letter-spacing: .05em;
      color: var(--muted); background: var(--code-bg); white-space: nowrap;
      position: sticky; top: 0; z-index: 2;
    }
    th.sortable { cursor: pointer; user-select: none; }
    th.sortable:hover { color: var(--lav); }
    tbody tr { transition: background .1s ease; }
    tbody tr.clickable { cursor: pointer; }
    tbody tr:hover { background: rgba(124, 92, 255, .06); }
    tbody td { border-top: 1px solid var(--line); overflow-wrap: anywhere; font-size: .8rem; }
    .null-badge {
      font-size: .66rem; font-weight: 680; padding: .04rem .34rem; border-radius: .3rem;
      background: var(--code-bg); color: var(--subtle); font-style: italic;
    }

    /* Duration-scaled Sparkbars & Activity Grid */
    .spark { display: inline-flex; gap: 3px; align-items: flex-end; height: 22px; }
    .spark i {
      display: block; width: 7px; min-height: 5px; border-radius: 2.5px;
      background: var(--code-bg); transition: transform .1s ease;
    }
    .spark i:hover { transform: scaleY(1.16) scaleX(1.22); }
    .spark i.succeeded { background: var(--good-solid); }
    .spark i.failed, .spark i.timed_out { background: var(--bad-solid); }
    .spark i.running { background: var(--aqua-bright); }
    .spark i.skipped { background: var(--skip-solid); }
    .activity-grid { border-radius: 1rem; padding: .72rem .9rem; overflow: auto; }
    .act-row {
      display: grid; grid-template-columns: minmax(10.5rem, 15rem) 1fr auto;
      align-items: center; gap: .6rem; padding: .28rem 0;
      border-top: 1px solid var(--line);
    }
    .act-row:first-child { border-top: 0; }
    .act-name {
      border: 0; background: transparent; padding: 0; text-align: left;
      font-size: .77rem; font-weight: 620; color: var(--ink);
      white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
    }
    .act-name:hover { color: var(--lav); }

    /* Airflow 3.0+ Job Detail Split View: Grid, Gantt, Logs, Code */
    .job-detail-head {
      border-radius: 1.05rem; padding: .82rem 1rem; margin-bottom: .75rem;
      display: flex; flex-direction: column; gap: .55rem;
    }
    .subtabs {
      display: inline-flex; align-items: center; gap: .2rem; padding: .2rem;
      border-radius: .78rem; background: var(--code-bg); border: 1px solid var(--line);
      flex-wrap: wrap;
    }
    .subtabs button {
      border: 0; border-radius: .6rem; background: transparent;
      padding: .3rem .72rem; font-size: .76rem; font-weight: 640; color: var(--muted);
    }
    .subtabs button:hover { color: var(--ink); }
    .subtabs button.active {
      background: var(--glass-strong); color: var(--lav);
      box-shadow: 0 2px 6px rgba(24, 16, 56, .1);
    }
    .split-view {
      display: grid; grid-template-columns: minmax(0, 1.08fr) minmax(19rem, 1fr); gap: .8rem;
      align-items: start;
    }
    .grid-runs {
      border-radius: 1rem; padding: .85rem .95rem; overflow-x: auto;
    }
    .grid-strip {
      display: flex; align-items: flex-end; gap: 6px; padding: .4rem 0 .2rem;
      min-height: 7.4rem;
    }
    .grid-col {
      display: flex; flex-direction: column; align-items: center; gap: 4px;
      background: transparent; border: 1px solid transparent; border-radius: .5rem;
      padding: .25rem .2rem; min-width: 24px;
    }
    .grid-col:hover { background: var(--lav-soft); }
    .grid-col.selected { border-color: var(--lav); background: var(--lav-soft); }
    .dur-bar { width: 12px; border-radius: 4px; min-height: 6px; background: var(--skip-solid); }
    .dur-bar.succeeded { background: var(--good-solid); }
    .dur-bar.failed, .dur-bar.timed_out { background: var(--bad-solid); }
    .dur-bar.running { background: var(--aqua-bright); }
    .state-tile { width: 14px; height: 14px; border-radius: 4px; background: var(--skip-solid); }
    .state-tile.succeeded { background: var(--good-solid); }
    .state-tile.failed, .state-tile.timed_out { background: var(--bad-solid); }
    .state-tile.running { background: var(--aqua-bright); }
    .grid-ts { font-size: .62rem; color: var(--subtle); font-variant-numeric: tabular-nums; white-space: nowrap; }
    .run-inspector { border-radius: 1rem; padding: .9rem 1rem; }

    /* Gantt Timeline */
    .gantt-wrap { border-radius: 1rem; padding: .85rem 1rem; overflow-x: auto; }
    .gantt-axis {
      display: flex; justify-content: space-between; font-size: .66rem;
      color: var(--subtle); padding: 0 0 .4rem 12.6rem; font-variant-numeric: tabular-nums;
      border-bottom: 1px solid var(--line); margin-bottom: .35rem;
    }
    .gantt-row {
      display: grid; grid-template-columns: 12rem minmax(16rem, 1fr) 4.6rem;
      align-items: center; gap: .6rem; padding: .22rem 0;
      border-top: 1px solid var(--line); cursor: pointer;
    }
    .gantt-row:first-of-type { border-top: 0; }
    .gantt-row:hover { background: rgba(124, 92, 255, .05); }
    .gantt-label { font-size: .74rem; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .gantt-track { position: relative; height: 1.15rem; border-radius: .35rem; background: var(--code-bg); }
    .gantt-bar {
      position: absolute; top: 2px; bottom: 2px; min-width: 5px; border-radius: .3rem;
      background: var(--skip-solid); opacity: .92;
    }
    .gantt-bar.succeeded { background: linear-gradient(90deg, #16a34a, #22c55e); }
    .gantt-bar.failed, .gantt-bar.timed_out { background: linear-gradient(90deg, #be123c, #f43f5e); }
    .gantt-bar.running { background: linear-gradient(90deg, #7c5cff, #38bdf8); }
    .gantt-dur { font-size: .7rem; color: var(--muted); text-align: right; font-variant-numeric: tabular-nums; }

    /* Airflow 3.0+ Structured Log Viewer */
    .log-viewer {
      border-radius: 1rem; overflow: hidden;
      background: var(--log-bg); color: var(--log-ink);
      border: 1px solid var(--glass-border);
    }
    .log-toolbar {
      display: flex; align-items: center; justify-content: space-between;
      flex-wrap: wrap; gap: .45rem; padding: .55rem .75rem;
      background: var(--code-bg); border-bottom: 1px solid var(--line);
    }
    .log-group { border-bottom: 1px solid var(--line); }
    .log-group:last-child { border-bottom: 0; }
    .log-group summary {
      cursor: pointer; padding: .42rem .75rem; font-size: .76rem; font-weight: 680;
      background: rgba(124, 92, 255, .05); display: flex; align-items: center; gap: .45rem;
    }
    .log-body {
      max-height: 24rem; overflow: auto;
      font: 12px/1.55 ui-monospace, "SF Mono", Menlo, monospace;
      padding: .25rem 0;
    }
    .log-line {
      display: grid; grid-template-columns: 3.1rem 2.6rem minmax(0, 1fr);
      gap: .45rem; padding: .04rem .6rem; align-items: baseline;
    }
    .log-line:hover { background: rgba(124, 92, 255, .08); }
    .log-ln { color: var(--subtle); text-align: right; user-select: none; font-size: 11px; }
    .log-lvl {
      font-size: 10px; font-weight: 760; border-radius: 4px; text-align: center;
      padding: 0 .25rem;
    }
    .log-lvl.ERR { background: var(--bad-bg); color: var(--bad); }
    .log-lvl.WRN { background: var(--warn-bg); color: var(--warn); }
    .log-lvl.INF { background: var(--aqua-soft); color: var(--aqua); }
    .log-txt { white-space: pre-wrap; word-break: break-word; }

    /* Hydraulic Water-Flow DAG */
    .dag-layout { display: grid; grid-template-columns: 1fr; gap: .8rem; }
    .dag-layout.with-inspector { grid-template-columns: minmax(0, 1fr) minmax(19rem, 27rem); }
    .dag-shell { border-radius: 1.15rem; overflow: hidden; display: flex; flex-direction: column; }
    .dag-bar {
      display: flex; align-items: center; flex-wrap: wrap; gap: .4rem;
      padding: .58rem .75rem; border-bottom: 1px solid var(--line);
    }
    .dag-viewport {
      position: relative; height: 36rem; overflow: hidden; cursor: grab;
      background-image: radial-gradient(circle, rgba(124, 92, 255, .13) 1px, transparent 1px);
      background-size: 22px 22px;
    }
    .dag-viewport.dragging { cursor: grabbing; }
    .dag-viewport svg { display: block; transform-origin: 0 0; }
    .dag-layer-hdr { fill: var(--subtle); font-size: 10px; font-weight: 720; text-transform: uppercase; letter-spacing: .08em; }
    @keyframes waterFlow { from { stroke-dashoffset: 36; } to { stroke-dashoffset: 0; } }
    .edge-pipe { stroke: var(--conduit); stroke-width: 5.5; fill: none; stroke-linecap: round; }
    .edge-stream {
      stroke: url(#arisooFlow); stroke-width: 2.2; fill: none;
      stroke-dasharray: 8 10; stroke-linecap: round;
      animation: waterFlow 1.7s linear infinite;
    }
    .edge-pipe.dim, .edge-stream.dim { opacity: .14; }
    .edge-pipe.hot { stroke: rgba(56, 189, 248, .44); stroke-width: 7.5; }
    .edge-stream.hot { stroke-width: 3; animation-duration: .8s; }
    .g-node { cursor: pointer; }
    .g-node rect.bg {
      fill: var(--glass-strong); stroke: var(--glass-border); stroke-width: 1.25;
      filter: drop-shadow(0 4px 12px rgba(74, 52, 148, .12));
    }
    .g-node.selected rect.bg { stroke: var(--lav); stroke-width: 2.3; }
    .g-node.dim { opacity: .22; }
    .g-node text.title { fill: var(--ink); font-size: 11.8px; font-weight: 660; }
    .g-node text.meta { fill: var(--muted); font-size: 9.8px; font-weight: 560; }
    .inspector { border-radius: 1.15rem; padding: .9rem 1rem; max-height: 40.5rem; overflow: auto; }

    /* Chips & Switches */
    .chip-list { display: flex; flex-wrap: wrap; gap: .3rem; margin: .3rem 0 .6rem; }
    .chip {
      border: 1px solid var(--glass-border); background: var(--lav-soft); color: var(--lav);
      border-radius: 999px; padding: .15rem .54rem; font-size: .71rem; font-weight: 620;
    }
    .chip.aqua { background: var(--aqua-soft); color: var(--aqua); border-color: rgba(14, 165, 233, .22); }
    .chip.neutral { background: var(--code-bg); color: var(--muted); border-color: var(--line); }
    .chip.active { background: var(--lav); color: #fff; border-color: transparent; }
    .switch {
      position: relative; display: inline-flex; align-items: center; gap: .35rem;
      border: 1px solid var(--line); border-radius: 999px;
      background: var(--code-bg); padding: .14rem .5rem .14rem .2rem;
      font-size: .71rem; font-weight: 630; color: var(--muted);
    }
    .switch .knob {
      width: 1.08rem; height: .72rem; border-radius: 999px; background: rgba(148, 163, 184, .55);
      position: relative; transition: background .14s ease;
    }
    .switch .knob::after {
      content: ""; position: absolute; top: 2px; left: 2px; width: 7.5px; height: 7.5px;
      border-radius: 50%; background: #fff; transition: transform .14s ease;
    }
    .switch.on { color: var(--good); background: var(--good-bg); border-color: rgba(22, 163, 74, .25); }
    .switch.on .knob { background: var(--good-solid); }
    .switch.on .knob::after { transform: translateX(6px); }

    /* Multi-tab SQL Explorer */
    .sql-layout { display: grid; grid-template-columns: 16.2rem minmax(0, 1fr); gap: .75rem; }
    .catalog-pane { border-radius: 1.05rem; padding: .7rem; max-height: 45rem; overflow: auto; }
    .cat-schema { margin-bottom: .45rem; }
    .cat-schema summary { cursor: pointer; font-size: .76rem; font-weight: 720; color: var(--lav); padding: .18rem .2rem; }
    .cat-tbl {
      display: block; width: 100%; text-align: left; border: 0; background: transparent;
      padding: .16rem .4rem .16rem .8rem; border-radius: .42rem; font-size: .73rem; color: var(--ink);
    }
    .cat-tbl:hover { background: var(--lav-soft); }
    .cat-col { padding: .06rem .4rem .06rem 1.45rem; font-size: .68rem; color: var(--subtle); cursor: pointer; }
    .cat-col:hover { color: var(--lav); }
    .sql-main { display: flex; flex-direction: column; gap: .7rem; min-width: 0; }
    .sql-tabs { display: flex; align-items: center; gap: .25rem; flex-wrap: wrap; margin-bottom: .45rem; }
    .sql-tab {
      display: inline-flex; align-items: center; gap: .32rem;
      border: 1px solid var(--line); background: var(--code-bg); color: var(--muted);
      border-radius: .58rem; padding: .22rem .58rem; font-size: .72rem; font-weight: 620;
    }
    .sql-tab.active { background: var(--lav-soft); color: var(--lav); border-color: var(--glass-border); }
    .sql-tab-close { opacity: .65; padding-left: .12rem; }
    .sql-tab-close:hover { opacity: 1; color: var(--bad); }
    .editor-card { border-radius: 1.05rem; padding: .82rem; }
    pre.code {
      margin: .35rem 0 0; padding: .66rem .78rem; border-radius: .7rem;
      background: var(--code-bg); border: 1px solid var(--line);
      overflow: auto; font: 12px/1.5 ui-monospace, "SF Mono", Menlo, monospace;
      white-space: pre-wrap; word-break: break-word; max-height: 19rem;
    }

    /* Pool Capacity Gauges */
    .pool-card { border-radius: .95rem; padding: .75rem .9rem; }
    .pool-bar { height: .48rem; border-radius: 999px; background: var(--code-bg); overflow: hidden; margin-top: .4rem; }
    .pool-fill { height: 100%; border-radius: 999px; background: linear-gradient(90deg, #7c5cff, #38bdf8); transition: width .2s ease; }

    /* Operations Snippets */
    .ops-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(19.5rem, 1fr)); gap: .7rem; }
    .snippet-card { border-radius: 1rem; padding: .82rem; }
    .snippet-head { display: flex; align-items: center; justify-content: space-between; gap: .5rem; }

    /* Command Palette (Cmd+K) & Drawer */
    .cmd-backdrop, .drawer-backdrop {
      position: fixed; inset: 0; z-index: 70;
      background: rgba(12, 8, 28, .42);
      backdrop-filter: blur(8px); -webkit-backdrop-filter: blur(8px);
    }
    .cmd-backdrop { display: flex; justify-content: center; align-items: flex-start; padding-top: 12vh; }
    .drawer-backdrop { display: flex; justify-content: flex-end; align-items: stretch; z-index: 60; }
    .cmd-backdrop[hidden], .drawer-backdrop[hidden] { display: none; }
    #cmd-palette {
      width: min(39rem, 92vw); border-radius: 1.2rem; overflow: hidden;
      box-shadow: var(--shadow-lg);
    }
    .cmd-input-wrap {
      display: flex; align-items: center; gap: .55rem; padding: .72rem .9rem;
      border-bottom: 1px solid var(--line);
    }
    #cmd-input {
      flex: 1; border: 0; background: transparent; padding: .2rem;
      font-size: .95rem; box-shadow: none;
    }
    #cmd-results { max-height: 22rem; overflow: auto; padding: .4rem; }
    .cmd-item {
      display: flex; align-items: center; justify-content: space-between; gap: .6rem;
      width: 100%; border: 0; background: transparent; text-align: left;
      padding: .48rem .68rem; border-radius: .65rem; font-size: .82rem;
    }
    .cmd-item:hover, .cmd-item.active { background: var(--lav-soft); color: var(--lav); }
    .cmd-group { font-size: .64rem; font-weight: 720; text-transform: uppercase; letter-spacing: .08em; color: var(--subtle); padding: .45rem .68rem .18rem; }
    .drawer {
      width: min(38rem, 100vw); height: 100%; overflow: auto;
      padding: 1.1rem 1.2rem; border-left: 1px solid var(--glass-border);
      border-radius: 1.25rem 0 0 1.25rem; box-shadow: var(--shadow-lg);
    }
    .drawer-head {
      display: flex; align-items: center; justify-content: space-between; gap: .5rem;
      margin-bottom: .8rem; padding-bottom: .55rem; border-bottom: 1px solid var(--line);
    }
    .toast {
      position: fixed; bottom: 1rem; right: 1rem; z-index: 90;
      padding: .56rem .95rem; border-radius: .85rem; font-size: .8rem; font-weight: 620;
      box-shadow: var(--shadow-lg);
    }
    .toast[hidden] { display: none; }

    /* Responsive */
    @media (max-width: 980px) {
      .bento-2, .split-view, .sql-layout, .dag-layout.with-inspector { grid-template-columns: 1fr; }
    }
    @media (max-width: 820px) {
      .app-shell, .app-shell.rail-collapsed { grid-template-columns: 1fr; }
      .sidebar {
        position: static; height: auto; border-right: 0; border-bottom: 1px solid var(--glass-border);
        flex-direction: row; align-items: center; overflow-x: auto; padding: .45rem .6rem;
      }
      .rail-brand { border-bottom: 0; padding: 0; }
      .brand-copy, .nav-group-label, .rail-footer { display: none; }
      .sidebar nav[role="tablist"] { flex-direction: row; overflow-x: auto; }
      .sidebar button[role="tab"] { width: auto; padding: .38rem .68rem; font-size: .78rem; }
      .app-shell.rail-collapsed .sidebar button[role="tab"] { font-size: .78rem; padding: .38rem .68rem; }
    }
    @media (prefers-reduced-motion: reduce) {
      .edge-stream, .seg-run { animation: none; }
      * { transition: none !important; }
    }
    """#
}
