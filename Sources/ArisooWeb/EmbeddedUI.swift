import Foundation

enum EmbeddedUI {
  static func page(projectName: String) -> String {
    let name = projectName
      .replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
    return template.replacingOccurrences(of: "%PROJECT_NAME%", with: name)
  }

  private static let template = #"""
    <!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Arisoo · %PROJECT_NAME%</title>
    <style>
      :root {
        color-scheme: light dark;
        --bg-base: #f4f1fc;
        --mesh-1: rgba(139, 108, 255, 0.24);
        --mesh-2: rgba(56, 189, 248, 0.20);
        --mesh-3: rgba(196, 181, 253, 0.30);
        --mesh-4: rgba(52, 211, 153, 0.12);
        --glass: rgba(255, 255, 255, 0.64);
        --glass-strong: rgba(255, 255, 255, 0.80);
        --glass-border: rgba(124, 92, 255, 0.16);
        --glass-rim: rgba(255, 255, 255, 0.88);
        --shadow: 0 10px 32px rgba(74, 52, 148, 0.10), 0 2px 6px rgba(34, 24, 72, 0.05);
        --shadow-lg: 0 20px 56px rgba(64, 42, 138, 0.18), 0 4px 12px rgba(24, 16, 56, 0.08);
        --ink: #1a1530;
        --muted: #5d557a;
        --subtle: #7e769c;
        --line: rgba(124, 92, 255, 0.14);
        --lav: #7c5cff;
        --lav-2: #9b7bff;
        --lav-soft: rgba(124, 92, 255, 0.13);
        --aqua: #06b6d4;
        --aqua-soft: rgba(6, 182, 212, 0.13);
        --good: #15803d;
        --good-bg: rgba(22, 163, 74, 0.14);
        --warn: #b45309;
        --warn-bg: rgba(217, 119, 6, 0.14);
        --bad: #be123c;
        --bad-bg: rgba(225, 29, 72, 0.14);
        --conduit: rgba(124, 92, 255, 0.22);
        --code-bg: rgba(24, 18, 48, 0.05);
        font: 14px/1.48 -apple-system, BlinkMacSystemFont, "SF Pro Text", "SF Pro Display", system-ui, sans-serif;
      }
      @media (prefers-color-scheme: dark) {
        :root:not([data-theme="light"]) {
          --bg-base: #0b0914;
          --mesh-1: rgba(124, 92, 255, 0.30);
          --mesh-2: rgba(14, 165, 233, 0.22);
          --mesh-3: rgba(91, 33, 182, 0.22);
          --mesh-4: rgba(16, 185, 129, 0.10);
          --glass: rgba(23, 18, 42, 0.62);
          --glass-strong: rgba(29, 22, 52, 0.84);
          --glass-border: rgba(196, 181, 253, 0.18);
          --glass-rim: rgba(255, 255, 255, 0.14);
          --shadow: 0 12px 36px rgba(0, 0, 0, 0.42), 0 1px 0 rgba(255, 255, 255, 0.04) inset;
          --shadow-lg: 0 24px 64px rgba(0, 0, 0, 0.62), 0 1px 0 rgba(255, 255, 255, 0.06) inset;
          --ink: #f1edff;
          --muted: #b8aed6;
          --subtle: #8b81ad;
          --line: rgba(196, 181, 253, 0.13);
          --lav: #a78bfa;
          --lav-2: #c4b5fd;
          --lav-soft: rgba(167, 139, 250, 0.18);
          --aqua: #38bdf8;
          --aqua-soft: rgba(56, 189, 248, 0.16);
          --good: #4ade80;
          --good-bg: rgba(52, 211, 153, 0.16);
          --warn: #fbbf24;
          --warn-bg: rgba(251, 191, 36, 0.16);
          --bad: #fb7185;
          --bad-bg: rgba(251, 113, 133, 0.18);
          --conduit: rgba(167, 139, 250, 0.28);
          --code-bg: rgba(255, 255, 255, 0.06);
        }
      }
      :root[data-theme="dark"] {
        color-scheme: dark;
        --bg-base: #0b0914;
        --mesh-1: rgba(124, 92, 255, 0.30);
        --mesh-2: rgba(14, 165, 233, 0.22);
        --mesh-3: rgba(91, 33, 182, 0.22);
        --mesh-4: rgba(16, 185, 129, 0.10);
        --glass: rgba(23, 18, 42, 0.62);
        --glass-strong: rgba(29, 22, 52, 0.84);
        --glass-border: rgba(196, 181, 253, 0.18);
        --glass-rim: rgba(255, 255, 255, 0.14);
        --shadow: 0 12px 36px rgba(0, 0, 0, 0.42), 0 1px 0 rgba(255, 255, 255, 0.04) inset;
        --shadow-lg: 0 24px 64px rgba(0, 0, 0, 0.62), 0 1px 0 rgba(255, 255, 255, 0.06) inset;
        --ink: #f1edff;
        --muted: #b8aed6;
        --subtle: #8b81ad;
        --line: rgba(196, 181, 253, 0.13);
        --lav: #a78bfa;
        --lav-2: #c4b5fd;
        --lav-soft: rgba(167, 139, 250, 0.18);
        --aqua: #38bdf8;
        --aqua-soft: rgba(56, 189, 248, 0.16);
        --good: #4ade80;
        --good-bg: rgba(52, 211, 153, 0.16);
        --warn: #fbbf24;
        --warn-bg: rgba(251, 191, 36, 0.16);
        --bad: #fb7185;
        --bad-bg: rgba(251, 113, 133, 0.18);
        --conduit: rgba(167, 139, 250, 0.28);
        --code-bg: rgba(255, 255, 255, 0.06);
      }
      * { box-sizing: border-box; }
      html, body { min-height: 100%; }
      body {
        margin: 0;
        color: var(--ink);
        background-color: var(--bg-base);
        background-image:
          radial-gradient(60rem 44rem at 12% -6%, var(--mesh-1), transparent 62%),
          radial-gradient(52rem 40rem at 92% 8%, var(--mesh-2), transparent 58%),
          radial-gradient(48rem 44rem at 68% 96%, var(--mesh-3), transparent 60%),
          radial-gradient(36rem 30rem at 18% 82%, var(--mesh-4), transparent 60%);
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
        backdrop-filter: blur(24px) saturate(185%);
        -webkit-backdrop-filter: blur(24px) saturate(185%);
      }
      .shell { max-width: 92rem; margin: 0 auto; padding: .9rem clamp(.85rem, 2.6vw, 1.8rem) 2.5rem; }
      header.topbar {
        position: sticky; top: .65rem; z-index: 30;
        border-radius: 1.35rem;
        padding: .7rem 1rem;
        margin-bottom: 1.15rem;
        display: flex; flex-direction: column; gap: .6rem;
      }
      .brand-row {
        display: flex; align-items: center; flex-wrap: wrap; gap: .65rem;
      }
      .brand { display: flex; align-items: center; gap: .65rem; margin-right: auto; min-width: 0; }
      .logo { width: 2.35rem; height: 2.35rem; flex: 0 0 auto; filter: drop-shadow(0 6px 14px rgba(124,92,255,.32)); }
      .title-stack { display: flex; flex-direction: column; min-width: 0; }
      .brand-kicker {
        font-size: .68rem; font-weight: 700; letter-spacing: .1em; text-transform: uppercase;
        color: var(--lav);
      }
      h1 {
        margin: 0; font-size: 1.18rem; font-weight: 720; letter-spacing: -.028em; line-height: 1.15;
        white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
      }
      h2 { margin: 0; font-size: 1.02rem; font-weight: 680; letter-spacing: -.018em; }
      h3 { margin: 0 0 .5rem; font-size: .92rem; font-weight: 650; }
      .header-pills { display: flex; align-items: center; flex-wrap: wrap; gap: .4rem; }
      .pill {
        display: inline-flex; align-items: center; gap: .32rem;
        border-radius: 999px; padding: .2rem .64rem;
        font-size: .74rem; font-weight: 620;
        background: var(--lav-soft); color: var(--lav);
        border: 1px solid rgba(124, 92, 255, 0.14);
        white-space: nowrap;
      }
      .pill.aqua { background: var(--aqua-soft); color: var(--aqua); border-color: rgba(6,182,212,.22); }
      .pill.good { background: var(--good-bg); color: var(--good); border-color: rgba(22,163,74,.22); }
      .pill.warn { background: var(--warn-bg); color: var(--warn); border-color: rgba(217,119,6,.22); }
      .pill.bad { background: var(--bad-bg); color: var(--bad); border-color: rgba(225,29,72,.22); }
      .pill.neutral { background: var(--code-bg); color: var(--muted); border-color: var(--line); }
      .dot { width: .46rem; height: .46rem; border-radius: 50%; background: currentColor; }
      nav[role="tablist"] {
        display: flex; align-items: center; gap: .25rem; overflow-x: auto; padding: .2rem;
        border-radius: 999px; background: var(--code-bg); border: 1px solid var(--line);
      }
      nav button[role="tab"] {
        border: 0; border-radius: 999px; background: transparent;
        padding: .42rem .92rem; font-size: .82rem; font-weight: 600;
        color: var(--muted); white-space: nowrap;
        transition: background .18s ease, color .18s ease, box-shadow .18s ease;
      }
      nav button[role="tab"]:hover { color: var(--ink); background: rgba(124, 92, 255, 0.08); }
      nav button[role="tab"][aria-selected="true"] {
        color: #fff;
        background: linear-gradient(135deg, #7c5cff 0%, #6366f1 55%, #0ea5e9 100%);
        box-shadow: 0 4px 14px rgba(124, 92, 255, 0.34), inset 0 1px 0 rgba(255,255,255,.32);
      }
      .icon-btn {
        border: 1px solid var(--glass-border); background: var(--glass);
        border-radius: 999px; padding: .28rem .66rem; font-size: .74rem; font-weight: 620;
        color: var(--muted);
      }
      .icon-btn:hover { color: var(--ink); border-color: var(--lav); }
      .btn {
        display: inline-flex; align-items: center; justify-content: center; gap: .38rem;
        border: 1px solid transparent; border-radius: .75rem;
        padding: .42rem .85rem; font-size: .8rem; font-weight: 640;
        transition: transform .12s ease, opacity .15s ease, box-shadow .15s ease;
      }
      .btn:active { transform: translateY(1px); }
      .btn:disabled { opacity: .52; cursor: wait; }
      .btn.primary {
        color: #fff;
        background: linear-gradient(135deg, #7c5cff, #0ea5e9);
        box-shadow: 0 6px 18px rgba(124, 92, 255, 0.28), inset 0 1px 0 rgba(255,255,255,.28);
      }
      .btn.soft {
        color: var(--lav); background: var(--lav-soft); border-color: var(--glass-border);
      }
      .btn.soft:hover { border-color: var(--lav); }
      .btn.ghost {
        color: var(--muted); background: var(--code-bg); border-color: var(--line);
      }
      .btn.ghost:hover { color: var(--ink); }
      .btn.danger { color: var(--bad); background: var(--bad-bg); border-color: rgba(225,29,72,.22); }
      .btn.sm { padding: .28rem .6rem; font-size: .74rem; border-radius: .6rem; }
      .section-head {
        display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap;
        gap: .6rem; margin: 1.15rem 0 .65rem;
      }
      .section-head:first-child { margin-top: .15rem; }
      .toolbar { display: flex; align-items: center; flex-wrap: wrap; gap: .45rem; }
      input[type="search"], input[type="text"], input[type="number"], select, textarea {
        border: 1px solid var(--glass-border);
        border-radius: .7rem;
        background: var(--glass-strong);
        padding: .4rem .68rem;
        outline: none;
      }
      input:focus, select:focus, textarea:focus {
        border-color: var(--lav);
        box-shadow: 0 0 0 3px var(--lav-soft);
      }
      textarea {
        width: 100%; resize: vertical;
        font: 13px/1.52 ui-monospace, "SF Mono", Menlo, monospace;
      }
      .kpi-grid {
        display: grid; grid-template-columns: repeat(auto-fit, minmax(12.5rem, 1fr));
        gap: .75rem; margin-bottom: 1rem;
      }
      .kpi { border-radius: 1.15rem; padding: .9rem 1rem; display: flex; flex-direction: column; gap: .26rem; }
      .kpi-label { font-size: .72rem; font-weight: 650; color: var(--muted); text-transform: uppercase; letter-spacing: .06em; }
      .kpi-val { font-size: 1.48rem; font-weight: 760; letter-spacing: -.03em; font-variant-numeric: tabular-nums; }
      .kpi-sub { font-size: .74rem; color: var(--subtle); }
      .cards {
        display: grid; grid-template-columns: repeat(auto-fill, minmax(15.5rem, 1fr));
        gap: .68rem;
      }
      .card { border-radius: 1rem; padding: .85rem .95rem; overflow-wrap: anywhere; }
      .card-top { display: flex; align-items: flex-start; justify-content: space-between; gap: .45rem; margin-bottom: .35rem; }
      .card strong { font-size: .86rem; }
      .muted { color: var(--muted); }
      .subtle { color: var(--subtle); }
      .error { color: var(--bad); font-weight: 600; }
      .mono { font-family: ui-monospace, "SF Mono", Menlo, monospace; font-size: .8em; }
      .surface { border-radius: 1.1rem; overflow: hidden; }
      .scroll { overflow: auto; }
      table { width: 100%; border-collapse: collapse; font-variant-numeric: tabular-nums; }
      th, td { padding: .58rem .82rem; text-align: left; vertical-align: middle; }
      th {
        font-size: .71rem; font-weight: 700; text-transform: uppercase; letter-spacing: .05em;
        color: var(--muted); background: var(--code-bg); white-space: nowrap;
      }
      tbody tr { transition: background .12s ease; }
      tbody tr.clickable { cursor: pointer; }
      tbody tr:hover { background: rgba(124, 92, 255, 0.06); }
      tbody td { border-top: 1px solid var(--line); overflow-wrap: anywhere; font-size: .83rem; }
      .spark { display: inline-flex; gap: 3px; align-items: center; }
      .spark i {
        display: block; width: 7px; height: 15px; border-radius: 3px; background: var(--code-bg);
      }
      .spark i.succeeded { background: #16a34a; }
      .spark i.failed, .spark i.timed_out { background: #e11d48; }
      .spark i.running { background: #0ea5e9; }
      .spark i.skipped { background: #a8a29e; }
      .activity-grid { border-radius: 1.1rem; padding: .85rem .95rem; overflow: auto; }
      .act-row {
        display: grid; grid-template-columns: minmax(11rem, 15rem) 1fr auto;
        align-items: center; gap: .6rem; padding: .26rem 0;
        border-top: 1px solid var(--line);
      }
      .act-row:first-child { border-top: 0; }
      .act-name { font-size: .78rem; font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
      .dag-layout {
        display: grid; grid-template-columns: 1fr; gap: .8rem;
      }
      .dag-layout.with-inspector { grid-template-columns: minmax(0, 1fr) minmax(18rem, 26rem); }
      .dag-shell { border-radius: 1.2rem; overflow: hidden; display: flex; flex-direction: column; }
      .dag-bar {
        display: flex; align-items: center; flex-wrap: wrap; gap: .45rem;
        padding: .65rem .8rem; border-bottom: 1px solid var(--line);
      }
      .dag-viewport {
        position: relative; height: 34rem; overflow: hidden; cursor: grab;
        background-image: radial-gradient(circle, rgba(124, 92, 255, 0.12) 1px, transparent 1px);
        background-size: 22px 22px;
      }
      .dag-viewport.dragging { cursor: grabbing; }
      .dag-viewport svg { display: block; transform-origin: 0 0; }
      @keyframes waterFlow {
        from { stroke-dashoffset: 36; }
        to { stroke-dashoffset: 0; }
      }
      .edge-pipe { stroke: var(--conduit); stroke-width: 6; fill: none; stroke-linecap: round; }
      .edge-stream {
        stroke: url(#arisooFlow); stroke-width: 2.3; fill: none;
        stroke-dasharray: 8 10; stroke-linecap: round;
        animation: waterFlow 1.6s linear infinite;
      }
      .edge-pipe.dim, .edge-stream.dim { opacity: 0.18; }
      .edge-pipe.hot { stroke: rgba(56, 189, 248, 0.42); stroke-width: 7.5; }
      .edge-stream.hot { stroke-width: 3; animation-duration: .85s; }
      .g-node { cursor: pointer; }
      .g-node rect.bg {
        fill: var(--glass-strong); stroke: var(--glass-border); stroke-width: 1.3;
        filter: drop-shadow(0 5px 12px rgba(74, 52, 148, 0.12));
      }
      .g-node.selected rect.bg { stroke: var(--lav); stroke-width: 2.4; }
      .g-node.dim { opacity: 0.25; }
      .g-node text.title { fill: var(--ink); font-size: 12px; font-weight: 640; }
      .g-node text.meta { fill: var(--muted); font-size: 10px; font-weight: 560; }
      .inspector { border-radius: 1.2rem; padding: .95rem 1.05rem; max-height: 38.5rem; overflow: auto; }
      .chip-list { display: flex; flex-wrap: wrap; gap: .32rem; margin: .35rem 0 .7rem; }
      .chip {
        border: 1px solid var(--glass-border); background: var(--lav-soft); color: var(--lav);
        border-radius: 999px; padding: .16rem .56rem; font-size: .72rem; font-weight: 600;
      }
      .chip.aqua { background: var(--aqua-soft); color: var(--aqua); border-color: rgba(6,182,212,.22); }
      .sql-layout { display: grid; grid-template-columns: 16.5rem minmax(0, 1fr); gap: .8rem; }
      @media (max-width: 900px) {
        .sql-layout { grid-template-columns: 1fr; }
        .dag-layout.with-inspector { grid-template-columns: 1fr; }
      }
      .catalog-pane { border-radius: 1.15rem; padding: .75rem; max-height: 44rem; overflow: auto; }
      .cat-schema { margin-bottom: .55rem; }
      .cat-schema summary { cursor: pointer; font-size: .78rem; font-weight: 700; color: var(--lav); padding: .2rem .25rem; }
      .cat-tbl {
        display: block; width: 100%; text-align: left; border: 0; background: transparent;
        padding: .18rem .45rem .18rem .85rem; border-radius: .45rem; font-size: .75rem; color: var(--ink);
      }
      .cat-tbl:hover { background: var(--lav-soft); }
      .cat-col { padding: .08rem .45rem .08rem 1.55rem; font-size: .69rem; color: var(--subtle); cursor: pointer; }
      .cat-col:hover { color: var(--lav); }
      .sql-main { display: flex; flex-direction: column; gap: .75rem; min-width: 0; }
      .editor-card { border-radius: 1.15rem; padding: .9rem; }
      pre.code {
        margin: .4rem 0 0; padding: .7rem .82rem; border-radius: .75rem;
        background: var(--code-bg); border: 1px solid var(--line);
        overflow: auto; font: 12px/1.5 ui-monospace, "SF Mono", Menlo, monospace;
        white-space: pre-wrap; word-break: break-word; max-height: 18rem;
      }
      .switch {
        position: relative; display: inline-flex; align-items: center; gap: .38rem;
        border: 1px solid var(--line); border-radius: 999px;
        background: var(--code-bg); padding: .16rem .52rem .16rem .22rem;
        font-size: .72rem; font-weight: 620; color: var(--muted);
      }
      .switch .knob {
        width: 1.1rem; height: .75rem; border-radius: 999px; background: rgba(148,163,184,.5);
        position: relative; transition: background .15s ease;
      }
      .switch .knob::after {
        content: ""; position: absolute; top: 2px; left: 2px; width: 8px; height: 8px;
        border-radius: 50%; background: #fff; transition: transform .15s ease;
      }
      .switch.on { color: var(--good); background: var(--good-bg); border-color: rgba(22,163,74,.25); }
      .switch.on .knob { background: #16a34a; }
      .switch.on .knob::after { transform: translateX(6px); }
      .drawer-backdrop {
        position: fixed; inset: 0; z-index: 60;
        background: rgba(15, 10, 32, 0.36);
        backdrop-filter: blur(6px); -webkit-backdrop-filter: blur(6px);
        display: flex; justify-content: flex-end; align-items: stretch;
      }
      .drawer-backdrop[hidden] { display: none; }
      .drawer {
        width: min(36rem, 100vw); height: 100%; overflow: auto;
        padding: 1.2rem 1.3rem;
        border-left: 1px solid var(--glass-border);
        border-radius: 1.4rem 0 0 1.4rem;
        box-shadow: var(--shadow-lg);
      }
      .drawer-head {
        display: flex; align-items: center; justify-content: space-between; gap: .6rem;
        margin-bottom: .9rem; padding-bottom: .65rem; border-bottom: 1px solid var(--line);
      }
      .ops-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(20rem, 1fr)); gap: .8rem; }
      .snippet-card { border-radius: 1.1rem; padding: .9rem; }
      .snippet-head { display: flex; align-items: center; justify-content: space-between; gap: .5rem; }
      .toast {
        position: fixed; bottom: 1.1rem; right: 1.1rem; z-index: 80;
        padding: .62rem 1rem; border-radius: .9rem; font-size: .82rem; font-weight: 600;
        box-shadow: var(--shadow-lg);
      }
      .toast[hidden] { display: none; }
    </style>
    </head>
    <body>
    <div class="shell">
      <header class="topbar glass">
        <div class="brand-row">
          <div class="brand">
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
            <div class="title-stack">
              <span class="brand-kicker">Arisoo · 아리수</span>
              <h1>%PROJECT_NAME%</h1>
            </div>
          </div>
          <div class="header-pills">
            <span id="health" class="pill" role="status"><span class="dot"></span>Checking</span>
            <span id="engine-pill" class="pill aqua">ducklake</span>
            <span id="tenant-count" class="pill neutral" aria-live="polite">… tenants</span>
            <button type="button" id="theme-toggle" class="icon-btn" title="Cycle theme">Auto</button>
          </div>
        </div>
        <nav role="tablist" aria-label="Dashboard">
          <button type="button" role="tab" id="tab-overview" aria-controls="overview" aria-selected="true">Overview</button>
          <button type="button" role="tab" id="tab-dag" aria-controls="dag" aria-selected="false" tabindex="-1">DAG</button>
          <button type="button" role="tab" id="tab-jobs" aria-controls="jobs" aria-selected="false" tabindex="-1">Jobs</button>
          <button type="button" role="tab" id="tab-models" aria-controls="models" aria-selected="false" tabindex="-1">Models</button>
          <button type="button" role="tab" id="tab-sql" aria-controls="sql" aria-selected="false" tabindex="-1">SQL Explorer</button>
          <button type="button" role="tab" id="tab-tenants" aria-controls="tenants" aria-selected="false" tabindex="-1">Tenants</button>
          <button type="button" role="tab" id="tab-operations" aria-controls="operations" aria-selected="false" tabindex="-1">Operations</button>
        </nav>
      </header>

      <main>
        <section id="overview" role="tabpanel" aria-labelledby="tab-overview">
          <div id="kpi-grid" class="kpi-grid"></div>
          <div class="section-head">
            <h2>Job Activity Matrix</h2>
            <div class="toolbar">
              <button type="button" id="overview-refresh" class="btn soft sm">Refresh</button>
            </div>
          </div>
          <div id="activity-grid" class="activity-grid glass"></div>
          <div class="section-head">
            <h2>Freshness SLAs</h2>
            <div class="toolbar">
              <input type="search" id="freshness-search" placeholder="Filter models…">
              <button type="button" id="freshness-stale-only" class="btn ghost sm" aria-pressed="false">Stale only</button>
            </div>
          </div>
          <div id="freshness" class="cards"></div>
          <div class="section-head">
            <h2>Recent Runs</h2>
            <span class="subtle" id="runs-hint">Click any row to inspect stdout / stderr logs</span>
          </div>
          <div id="runs"></div>
        </section>

        <section id="dag" role="tabpanel" aria-labelledby="tab-dag" hidden>
          <div id="dag-layout" class="dag-layout">
            <div class="dag-shell glass">
              <div class="dag-bar">
                <input type="search" id="dag-search" placeholder="Find model or source…">
                <div id="dag-schemas" class="toolbar"></div>
                <span style="flex:1"></span>
                <button type="button" id="dag-zoom-out" class="btn ghost sm" title="Zoom out">−</button>
                <button type="button" id="dag-zoom-reset" class="btn ghost sm">Fit</button>
                <button type="button" id="dag-zoom-in" class="btn ghost sm" title="Zoom in">+</button>
              </div>
              <div id="dag-viewport" class="dag-viewport">
                <div id="lineage"></div>
              </div>
            </div>
            <aside id="dag-inspector" class="inspector glass" hidden></aside>
          </div>
          <p id="node-detail" class="muted" aria-live="polite" style="margin:.6rem 0 0;font-size:.82rem;"></p>
        </section>

        <section id="jobs" role="tabpanel" aria-labelledby="tab-jobs" hidden>
          <div class="section-head">
            <h2>Jobs & Schedules</h2>
            <div class="toolbar">
              <input type="search" id="job-search" placeholder="Search jobs…">
              <select id="job-pool-filter">
                <option value="">All pools</option>
                <option value="fast">fast</option>
                <option value="io">io</option>
                <option value="heavy">heavy</option>
                <option value="backup">backup</option>
              </select>
              <button type="button" id="jobs-run-all" class="btn primary sm">Run All</button>
            </div>
          </div>
          <div id="job-list"></div>
          <p id="job-status" role="status" class="muted" style="margin-top:.6rem;"></p>
        </section>

        <section id="models" role="tabpanel" aria-labelledby="tab-models" hidden>
          <div class="section-head">
            <h2>SQL Models & Data Quality Audits</h2>
            <div class="toolbar">
              <input type="search" id="model-search" placeholder="Filter models…">
              <button type="button" id="models-plan" class="btn soft sm">Plan All</button>
              <button type="button" id="models-audit" class="btn soft sm">Run Audits</button>
              <button type="button" id="models-apply" class="btn primary sm">Apply All</button>
              <button type="button" id="models-propose" class="btn ghost sm">+ Propose Model</button>
            </div>
          </div>
          <div id="models-output" style="margin-bottom:.75rem;"></div>
          <div id="model-list"></div>
        </section>

        <section id="sql" role="tabpanel" aria-labelledby="tab-sql" hidden>
          <div class="sql-layout">
            <aside class="catalog-pane glass">
              <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:.5rem;">
                <h3 style="margin:0;">Catalog</h3>
                <button type="button" id="catalog-refresh" class="btn ghost sm">↻</button>
              </div>
              <input type="search" id="catalog-search" placeholder="Filter tables…" style="width:100%;margin-bottom:.55rem;">
              <div id="catalog-tree" class="muted" style="font-size:.76rem;">Loading catalog…</div>
            </aside>
            <div class="sql-main">
              <form id="query-form" class="editor-card glass">
                <div style="display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:.4rem;margin-bottom:.5rem;">
                  <label for="query" style="font-weight:660;">ArisooSQL · DuckDB + YQL Studio</label>
                  <div class="toolbar" id="sql-presets"></div>
                </div>
                <textarea id="query" rows="7" spellcheck="false" required placeholder="SELECT * FROM ...  or YQL: $a = SELECT 1 AS x, 2 AS y; SELECT * WITHOUT (y) FROM $a;"></textarea>
                <div class="toolbar" style="margin-top:.55rem;">
                  <button type="submit" class="btn primary">Run Query</button>
                  <button type="button" id="sql-compile" class="btn soft">Compile Preview</button>
                  <button type="button" id="sql-explain" class="btn ghost">Explain</button>
                  <select id="sql-limit" aria-label="Row limit">
                    <option value="50">50 rows</option>
                    <option value="100" selected>100 rows</option>
                    <option value="500">500 rows</option>
                  </select>
                  <button type="button" id="sql-copy-tsv" class="btn ghost sm" hidden>Copy TSV</button>
                  <button type="button" id="sql-download-csv" class="btn ghost sm" hidden>CSV</button>
                  <output id="query-status" class="muted" aria-live="polite" style="font-size:.78rem;"></output>
                </div>
                <div id="compiled-preview" hidden style="margin-top:.55rem;">
                  <div class="subtle" style="font-size:.72rem;font-weight:650;">Compiled DuckDB SQL</div>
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
            <h2>External Storage & Federation Connectors</h2>
            <span class="subtle">Arisoo orchestrates & computes — DuckLake / Iceberg remain external catalogs</span>
          </div>
          <div id="source-list" class="cards"></div>
        </section>

        <section id="operations" role="tabpanel" aria-labelledby="tab-operations" hidden>
          <div class="section-head">
            <h2>Storage & Daemon Operations</h2>
            <div class="toolbar">
              <button type="button" id="ops-refresh" class="btn ghost sm">Refresh</button>
              <button type="button" id="ops-maintenance" class="btn soft sm">Run Maintenance</button>
              <button type="button" id="ops-vacuum" class="btn primary sm">Catalog Vacuum</button>
            </div>
          </div>
          <div id="ops-status" style="margin-bottom:.75rem;"></div>
          <div id="ops-system" class="kpi-grid"></div>
          <div class="section-head"><h2>Deployment Runtimes</h2></div>
          <div id="ops-runtimes" class="cards"></div>
          <div class="section-head"><h2>Native Swift 6.4 & Polyglot Authoring</h2></div>
          <div id="ops-snippets" class="ops-grid"></div>
        </section>
      </main>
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
      const byId = id => document.getElementById(id);
      const number = new Intl.NumberFormat(undefined, { maximumFractionDigits: 1 });
      const state = {
        health: null,
        runs: [],
        jobs: [],
        models: [],
        freshness: [],
        graph: { nodes: [], edges: [] },
        dagSchema: '',
        dagZoom: 1,
        dagPan: { x: 24, y: 24 },
        dagSelected: null,
        lastQueryResult: null,
        queryHistory: [],
        freshnessStaleOnly: false,
      };

      function el(tag, text, className) {
        const node = document.createElement(tag);
        if (text != null) node.textContent = String(text);
        if (className) node.className = className;
        return node;
      }

      function svgEl(tag, attrs = {}) {
        const node = document.createElementNS('http://www.w3.org/2000/svg', tag);
        for (const [k, v] of Object.entries(attrs)) node.setAttribute(k, String(v));
        return node;
      }

      function toast(text, isError = false) {
        const box = byId('toast');
        box.textContent = text;
        box.style.color = isError ? 'var(--bad)' : 'var(--ink)';
        box.hidden = false;
        clearTimeout(toast.timer);
        toast.timer = setTimeout(() => { box.hidden = true; }, 3200);
      }

      async function api(path, options) {
        const response = await fetch('/api/' + path, options);
        const data = await response.json();
        if (!response.ok) throw new Error(data.error ?? ('HTTP ' + response.status));
        return data;
      }

      function message(target, text, failed = false) {
        target.replaceChildren(el('p', text, failed ? 'error' : 'muted'));
      }

      function statusTone(status) {
        const s = String(status || '').toLowerCase();
        if (['fresh', 'ok', 'healthy', 'succeeded', 'pass', 'available'].includes(s)) return 'good';
        if (['running', 'queued', 'pending'].includes(s)) return 'aqua';
        if (['skipped', 'paused', 'disabled'].includes(s)) return 'warn';
        if (['stale', 'failed', 'timed_out', 'unhealthy', 'degraded', 'error'].includes(s)) return 'bad';
        return 'neutral';
      }

      function statusPill(status) {
        const pill = el('span', null, 'pill ' + statusTone(status));
        pill.append(el('span', null, 'dot'), el('span', status));
        return pill;
      }

      function table(target, columns, rows, empty, onRowClick) {
        if (!rows.length) { message(target, empty); return; }
        const wrap = el('div', null, 'surface glass scroll');
        const tbl = el('table');
        const hr = tbl.createTHead().insertRow();
        for (const col of columns) {
          const th = el('th', col);
          th.scope = 'col';
          hr.append(th);
        }
        const tb = tbl.createTBody();
        rows.forEach((vals, idx) => {
          const tr = tb.insertRow();
          if (onRowClick) {
            tr.className = 'clickable';
            tr.addEventListener('click', ev => {
              if (ev.target.closest('button')) return;
              onRowClick(idx);
            });
          }
          for (const val of vals) {
            const td = tr.insertCell();
            if (val instanceof Node) td.append(val);
            else td.textContent = val == null ? '—' : String(val);
          }
        });
        wrap.append(tbl);
        target.replaceChildren(wrap);
      }

      function openDrawer(title, contentNode) {
        byId('drawer-title').textContent = title;
        byId('drawer-body').replaceChildren(contentNode);
        byId('drawer-backdrop').hidden = false;
      }
      function closeDrawer() { byId('drawer-backdrop').hidden = true; }
      byId('drawer-close').addEventListener('click', closeDrawer);
      byId('drawer-backdrop').addEventListener('click', ev => {
        if (ev.target === byId('drawer-backdrop')) closeDrawer();
      });

      function showRunDrawer(run) {
        const box = el('div');
        const meta = el('div', null, 'cards');
        const addMeta = (k, v) => {
          const c = el('div', null, 'card glass');
          c.append(el('div', k, 'kpi-label'));
          c.append(v instanceof Node ? v : el('strong', v == null ? '—' : String(v)));
          meta.append(c);
        };
        addMeta('Job', run.jobID);
        addMeta('Status', statusPill(run.status));
        addMeta('Pool / Trigger', run.pool + ' / ' + run.trigger);
        addMeta('Duration', run.durationMs == null ? '—' : number.format(run.durationMs) + ' ms');
        addMeta('Started', run.startedAt ? new Date(run.startedAt).toLocaleString() : '—');
        addMeta('Exit Code', run.exitCode == null ? '—' : String(run.exitCode));
        box.append(meta);
        if (run.summary) {
          const s = el('div', null, 'card glass');
          s.style.marginTop = '.75rem';
          s.append(el('h3', 'Summary'), el('pre', run.summary, 'code'));
          box.append(s);
        }
        if (run.errorDetail) {
          const e = el('div', null, 'card glass');
          e.style.marginTop = '.75rem';
          e.append(el('h3', 'Error Detail'), el('pre', run.errorDetail, 'code'));
          box.append(e);
        }
        if (run.stdoutTail) {
          const o = el('div', null, 'card glass');
          o.style.marginTop = '.75rem';
          o.append(el('h3', 'stdout tail'), el('pre', run.stdoutTail, 'code'));
          box.append(o);
        }
        if (run.stderrTail) {
          const err = el('div', null, 'card glass');
          err.style.marginTop = '.75rem';
          err.append(el('h3', 'stderr tail'), el('pre', run.stderrTail, 'code'));
          box.append(err);
        }
        openDrawer('Run · ' + run.jobID, box);
      }

      // Theme switcher
      const themes = ['auto', 'light', 'dark'];
      let themeIdx = themes.indexOf(localStorage.getItem('arisoo-theme') || 'auto');
      if (themeIdx < 0) themeIdx = 0;
      function applyTheme() {
        const mode = themes[themeIdx];
        if (mode === 'auto') document.documentElement.removeAttribute('data-theme');
        else document.documentElement.setAttribute('data-theme', mode);
        byId('theme-toggle').textContent = mode === 'auto' ? 'Auto' : (mode === 'light' ? 'Light' : 'Dark');
        localStorage.setItem('arisoo-theme', mode);
      }
      applyTheme();
      byId('theme-toggle').addEventListener('click', () => {
        themeIdx = (themeIdx + 1) % themes.length;
        applyTheme();
      });

      // KPI + Overview
      function renderKPIs() {
        const h = state.health || {};
        const runs = state.runs || [];
        const terminal = runs.filter(r => ['succeeded', 'failed', 'timed_out'].includes(r.status));
        const okCount = terminal.filter(r => r.status === 'succeeded').length;
        const rate = terminal.length ? Math.round((okCount / terminal.length) * 100) + '%' : '—';
        const freshCount = state.freshness.filter(f => !f.isStale).length;
        const kpis = [
          ['Control Plane', h.status || 'ok', (h.version ? 'v' + h.version : 'local') + ' · ' + (h.storage_engine || 'ducklake')],
          ['Run Success', rate, okCount + '/' + terminal.length + ' recent attempts'],
          ['SQL Models', String(h.models_count ?? state.models.length), (h.jobs_count ?? state.jobs.length) + ' scheduled jobs'],
          ['Freshness SLAs', freshCount + '/' + state.freshness.length, state.freshness.length - freshCount + ' stale'],
          ['Free Memory', h.available_memory_mb ? number.format(h.available_memory_mb) + ' MB' : '—', 'Apple Silicon headroom'],
        ];
        const nodes = kpis.map(([label, val, sub]) => {
          const c = el('div', null, 'kpi glass');
          c.append(el('div', label, 'kpi-label'), el('div', val, 'kpi-val'), el('div', sub, 'kpi-sub'));
          return c;
        });
        byId('kpi-grid').replaceChildren(...nodes);
      }

      function renderActivity() {
        const target = byId('activity-grid');
        const byJob = new Map();
        for (const run of state.runs) {
          if (!byJob.has(run.jobID)) byJob.set(run.jobID, []);
          const arr = byJob.get(run.jobID);
          if (arr.length < 18) arr.push(run);
        }
        const entries = [...byJob.entries()].sort((a, b) => a[0].localeCompare(b[0])).slice(0, 14);
        if (!entries.length) { message(target, 'No recent job activity yet.'); return; }
        const rows = entries.map(([jobID, list]) => {
          const row = el('div', null, 'act-row');
          row.append(el('div', jobID, 'act-name mono'));
          const strip = el('div', null, 'spark');
          for (const run of list.slice().reverse()) {
            const bar = el('i', null, run.status);
            bar.title = run.status + ' · ' + new Date(run.startedAt).toLocaleString();
            bar.style.cursor = 'pointer';
            bar.addEventListener('click', () => showRunDrawer(run));
            strip.append(bar);
          }
          row.append(strip, statusPill(list[0].status));
          return row;
        });
        target.replaceChildren(...rows);
      }

      function renderFreshness() {
        const needle = (byId('freshness-search').value || '').toLowerCase();
        const items = state.freshness.filter(f => {
          if (state.freshnessStaleOnly && !f.isStale) return false;
          return !needle || f.model.toLowerCase().includes(needle);
        });
        if (!items.length) { message(byId('freshness'), 'No matching freshness SLAs.'); return; }
        const cards = items.map(v => {
          const c = el('article', null, 'card glass');
          const top = el('div', null, 'card-top');
          top.append(el('strong', v.model), statusPill(v.isStale ? 'stale' : 'fresh'));
          const age = v.ageMinutes == null ? 'No timestamp' : number.format(v.ageMinutes) + ' min old';
          const limit = v.maxAgeMinutes == null ? '' : ' · SLA ' + v.maxAgeMinutes + 'm';
          c.append(top, el('div', age + limit, 'muted'));
          if (v.detail) c.append(el('div', v.detail, 'subtle'));
          return c;
        });
        byId('freshness').replaceChildren(...cards);
      }

      byId('freshness-search').addEventListener('input', renderFreshness);
      byId('freshness-stale-only').addEventListener('click', ev => {
        state.freshnessStaleOnly = !state.freshnessStaleOnly;
        ev.currentTarget.setAttribute('aria-pressed', String(state.freshnessStaleOnly));
        ev.currentTarget.className = state.freshnessStaleOnly ? 'btn primary sm' : 'btn ghost sm';
        renderFreshness();
      });

      // DAG Hydraulic Water-Flow Canvas
      function applyDagTransform() {
        const svg = byId('lineage').querySelector('svg');
        if (!svg) return;
        svg.style.transform = 'translate(' + state.dagPan.x + 'px, ' + state.dagPan.y + 'px) scale(' + state.dagZoom + ')';
      }

      const dagViewport = byId('dag-viewport');
      let dragStart = null;
      dagViewport.addEventListener('pointerdown', ev => {
        if (ev.target.closest('.g-node')) return;
        dragStart = { x: ev.clientX - state.dagPan.x, y: ev.clientY - state.dagPan.y };
        dagViewport.classList.add('dragging');
      });
      window.addEventListener('pointermove', ev => {
        if (!dragStart) return;
        state.dagPan.x = ev.clientX - dragStart.x;
        state.dagPan.y = ev.clientY - dragStart.y;
        applyDagTransform();
      });
      window.addEventListener('pointerup', () => {
        dragStart = null;
        dagViewport.classList.remove('dragging');
      });
      byId('dag-zoom-in').addEventListener('click', () => { state.dagZoom = Math.min(2.2, state.dagZoom * 1.18); applyDagTransform(); });
      byId('dag-zoom-out').addEventListener('click', () => { state.dagZoom = Math.max(0.32, state.dagZoom / 1.18); applyDagTransform(); });
      byId('dag-zoom-reset').addEventListener('click', () => { state.dagZoom = 0.85; state.dagPan = { x: 20, y: 20 }; applyDagTransform(); });
      byId('dag-search').addEventListener('input', () => drawGraph(state.graph));

      function renderInspector(node, nodesMap) {
        const panel = byId('dag-inspector');
        const layout = byId('dag-layout');
        if (!node) {
          panel.hidden = true;
          layout.classList.remove('with-inspector');
          byId('node-detail').textContent = '';
          return;
        }
        panel.hidden = false;
        layout.classList.add('with-inspector');
        const box = el('div');
        const head = el('div', null, 'card-top');
        head.append(el('strong', node.label), statusPill(node.freshness || node.kind || 'model'));
        box.append(head);
        const badges = el('div', null, 'chip-list');
        badges.append(el('span', node.kind || 'model', 'chip'));
        if (node.schema) badges.append(el('span', node.schema, 'chip aqua'));
        if (node.scope) badges.append(el('span', 'scope: ' + node.scope, 'chip'));
        box.append(badges);
        if (node.doc) box.append(el('p', node.doc, 'muted'));

        const addLinks = (title, list) => {
          box.append(el('h3', title + ' (' + list.length + ')'));
          const chips = el('div', null, 'chip-list');
          if (!list.length) chips.append(el('span', 'None', 'subtle'));
          for (const target of list) {
            const b = el('button', target.label, 'chip');
            b.type = 'button';
            b.addEventListener('click', () => {
              state.dagSelected = target.id;
              drawGraph(state.graph);
            });
            chips.append(b);
          }
          box.append(chips);
        };
        addLinks('Upstream', node.previous);
        addLinks('Downstream', node.next);

        if (node.audits && node.audits.length) {
          box.append(el('h3', 'Audits'));
          const ac = el('div', null, 'chip-list');
          for (const a of node.audits) ac.append(el('span', a, 'chip aqua'));
          box.append(ac);
        }

        if (node.sql) {
          box.append(el('h3', 'SQL Definition'));
          const pre = el('pre', node.sql, 'code');
          box.append(pre);
          const actions = el('div', null, 'toolbar');
          actions.style.marginTop = '.65rem';
          const openSQL = el('button', 'Open in SQL Explorer', 'btn soft sm');
          openSQL.type = 'button';
          openSQL.addEventListener('click', () => {
            byId('query').value = node.sql;
            selectTab(byId('tab-sql'));
          });
          const applyBtn = el('button', 'Apply Model', 'btn primary sm');
          applyBtn.type = 'button';
          applyBtn.addEventListener('click', async () => {
            applyBtn.disabled = true;
            try {
              const res = await api('models/apply', {
                method: 'POST', headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ only: [node.id] })
              });
              toast('Applied ' + node.id + ' (' + (res[0]?.status || 'ok') + ')');
            } catch (e) { toast(e.message, true); }
            finally { applyBtn.disabled = false; }
          });
          actions.append(openSQL, applyBtn);
          box.append(actions);
        }
        panel.replaceChildren(box);
        byId('node-detail').textContent = node.label + ' · Upstream: ' + node.previous.length + ' · Downstream: ' + node.next.length;
      }

      function drawGraph(graph) {
        state.graph = graph || { nodes: [], edges: [] };
        const area = byId('lineage');
        const schemasWrap = byId('dag-schemas');
        const search = (byId('dag-search').value || '').toLowerCase();

        const nodes = new Map();
        const schemas = new Set();
        for (const value of state.graph.nodes || []) {
          const id = typeof value === 'string' ? value : (value.id ?? value.name);
          if (typeof id !== 'string') continue;
          const schema = value.schema || (id.includes('.') ? id.split('.')[0] : 'main');
          schemas.add(schema);
          nodes.set(id, {
            id,
            label: String(value.label ?? id),
            kind: value.kind || 'model',
            schema,
            scope: value.scope || 'shared',
            doc: value.doc || '',
            sql: value.sql || '',
            audits: value.audits || [],
            freshness: value.freshness || '',
            pending: 0,
            depth: 0,
            next: [],
            previous: [],
          });
        }

        const pillButtons = [''].concat([...schemas].sort()).map(s => {
          const b = el('button', s || 'All', state.dagSchema === s ? 'btn primary sm' : 'btn ghost sm');
          b.type = 'button';
          b.addEventListener('click', () => { state.dagSchema = s; drawGraph(state.graph); });
          return b;
        });
        schemasWrap.replaceChildren(...pillButtons);

        if (!nodes.size) { message(area, 'No lineage to display.'); renderInspector(null, nodes); return; }

        for (const edge of state.graph.edges || []) {
          const from = nodes.get(edge.from ?? edge.source), to = nodes.get(edge.to ?? edge.target);
          if (!from || !to) continue;
          from.next.push(to);
          to.previous.push(from);
          to.pending++;
        }

        const ready = [...nodes.values()].filter(n => n.pending === 0);
        for (let i = 0; i < ready.length; i++) {
          const from = ready[i];
          for (const to of from.next) {
            to.depth = Math.max(to.depth, from.depth + 1);
            if (--to.pending === 0) ready.push(to);
          }
        }

        const colCounts = [];
        for (const node of nodes.values()) {
          const row = colCounts[node.depth] || 0;
          colCounts[node.depth] = row + 1;
          node.x = 24 + node.depth * 268;
          node.y = 24 + row * 68;
        }

        const width = Math.max(640, colCounts.length * 268 + 60);
        const height = Math.max(360, Math.max(...colCounts, 1) * 68 + 60);
        const root = svgEl('svg', { width, height, role: 'group', 'aria-label': 'Hydraulic model lineage' });
        const defs = svgEl('defs');
        const grad = svgEl('linearGradient', { id: 'arisooFlow', x1: '0%', y1: '0%', x2: '100%', y2: '0%' });
        grad.append(svgEl('stop', { offset: '0%', 'stop-color': '#7c5cff' }));
        grad.append(svgEl('stop', { offset: '60%', 'stop-color': '#38bdf8' }));
        grad.append(svgEl('stop', { offset: '100%', 'stop-color': '#a78bfa' }));
        defs.append(grad);
        root.append(defs);

        const sel = state.dagSelected ? nodes.get(state.dagSelected) : null;
        const related = new Set();
        if (sel) {
          related.add(sel.id);
          for (const p of sel.previous) related.add(p.id);
          for (const n of sel.next) related.add(n.id);
        }

        const matchesFilter = node => {
          if (state.dagSchema && node.schema !== state.dagSchema) return false;
          if (search && !node.label.toLowerCase().includes(search)) return false;
          return true;
        };

        for (const from of nodes.values()) {
          for (const to of from.next) {
            const x1 = from.x + 216, y1 = from.y + 24, x2 = to.x, y2 = to.y + 24;
            const bend = (x1 + x2) / 2;
            const d = 'M ' + x1 + ' ' + y1 + ' C ' + bend + ' ' + y1 + ' ' + bend + ' ' + y2 + ' ' + x2 + ' ' + y2;
            const hot = sel && (from.id === sel.id || to.id === sel.id);
            const dim = (sel && !hot) || (!matchesFilter(from) && !matchesFilter(to));
            root.append(svgEl('path', { d, class: 'edge-pipe' + (hot ? ' hot' : '') + (dim ? ' dim' : '') }));
            root.append(svgEl('path', { d, class: 'edge-stream' + (hot ? ' hot' : '') + (dim ? ' dim' : '') }));
          }
        }

        for (const node of nodes.values()) {
          const isSel = sel && sel.id === node.id;
          const dim = (sel && !related.has(node.id)) || !matchesFilter(node);
          const g = svgEl('g', {
            class: 'g-node' + (isSel ? ' selected' : '') + (dim ? ' dim' : ''),
            tabindex: 0, role: 'button', 'aria-label': node.label,
            transform: 'translate(' + node.x + ' ' + node.y + ')'
          });
          const titleTag = svgEl('title');
          titleTag.textContent = node.label + ' (' + node.kind + ')';
          const bg = svgEl('rect', { class: 'bg', width: 216, height: 48, rx: 13 });
          const accentColor = node.freshness === 'stale' ? '#e11d48'
            : node.kind === 'source' ? '#0ea5e9'
            : node.kind === 'seed' ? '#16a34a'
            : '#7c5cff';
          const dot = svgEl('circle', { cx: 14, cy: 24, r: 4.5, fill: accentColor });
          const label = svgEl('text', { class: 'title', x: 26, y: 21 });
          label.textContent = node.label.length > 24 ? node.label.slice(0, 23) + '…' : node.label;
          const meta = svgEl('text', { class: 'meta', x: 26, y: 36 });
          meta.textContent = node.kind + ' · ' + node.schema + (node.freshness ? ' · ' + node.freshness : '');
          g.append(titleTag, bg, dot, label, meta);
          const pick = () => {
            state.dagSelected = state.dagSelected === node.id ? null : node.id;
            drawGraph(state.graph);
          };
          g.addEventListener('click', pick);
          g.addEventListener('keydown', ev => { if (ev.key === 'Enter' || ev.key === ' ') { ev.preventDefault(); pick(); } });
          root.append(g);
        }

        area.replaceChildren(root);
        applyDagTransform();
        renderInspector(sel, nodes);
      }

      // Jobs view
      function renderJobs() {
        const needle = (byId('job-search').value || '').toLowerCase();
        const pool = byId('job-pool-filter').value;
        const runsByJob = new Map();
        for (const r of state.runs) {
          if (!runsByJob.has(r.jobID)) runsByJob.set(r.jobID, []);
          if (runsByJob.get(r.jobID).length < 8) runsByJob.get(r.jobID).push(r);
        }
        const filtered = state.jobs.filter(j => {
          if (pool && j.pool !== pool) return false;
          return !needle || j.id.toLowerCase().includes(needle) || (j.kind || '').includes(needle);
        });
        const rows = filtered.map(job => {
          const hist = runsByJob.get(job.id) || [];
          const spark = el('div', null, 'spark');
          for (let i = 7; i >= 0; i--) {
            const item = hist[i];
            const bar = el('i', null, item ? item.status : '');
            if (item) {
              bar.title = item.status + ' · ' + new Date(item.startedAt).toLocaleString();
              bar.style.cursor = 'pointer';
              bar.addEventListener('click', () => showRunDrawer(item));
            }
            spark.append(bar);
          }
          const sw = el('button', null, 'switch' + (job.enabled !== false ? ' on' : ''));
          sw.type = 'button';
          sw.append(el('span', null, 'knob'), el('span', job.enabled !== false ? 'Active' : 'Paused'));
          sw.addEventListener('click', async () => {
            sw.disabled = true;
            try {
              const updated = await api('jobs/' + encodeURIComponent(job.id) + '/toggle', {
                method: 'POST', headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ enabled: job.enabled === false })
              });
              job.enabled = updated.enabled;
              toast(job.id + (updated.enabled ? ' resumed' : ' paused'));
              renderJobs();
            } catch (e) { toast(e.message, true); }
            finally { sw.disabled = false; }
          });

          const actions = el('div', null, 'toolbar');
          const runBtn = el('button', 'Trigger', 'btn primary sm');
          runBtn.type = 'button';
          runBtn.disabled = job.enabled === false;
          runBtn.addEventListener('click', async () => {
            runBtn.disabled = true;
            byId('job-status').textContent = 'Triggering ' + job.id + '…';
            try {
              const run = await api('jobs/' + encodeURIComponent(job.id) + '/trigger', { method: 'POST' });
              byId('job-status').textContent = job.id + ' · ' + run.status;
              toast(job.id + ' · ' + run.status);
              await loaders.jobs();
            } catch (e) { toast(e.message, true); }
            finally { runBtn.disabled = false; }
          });
          const paramBtn = el('button', 'Params', 'btn ghost sm');
          paramBtn.type = 'button';
          paramBtn.addEventListener('click', () => {
            const form = el('form');
            const input = el('textarea');
            input.rows = 4;
            input.value = JSON.stringify(job.params || {}, null, 2);
            const submit = el('button', 'Trigger with Params', 'btn primary');
            submit.type = 'submit';
            submit.style.marginTop = '.6rem';
            form.append(el('label', 'JSON parameter overrides'), input, submit);
            form.addEventListener('submit', async ev => {
              ev.preventDefault();
              try {
                const params = JSON.parse(input.value || '{}');
                closeDrawer();
                const run = await api('jobs/' + encodeURIComponent(job.id) + '/trigger', {
                  method: 'POST', headers: { 'Content-Type': 'application/json' },
                  body: JSON.stringify({ params })
                });
                showRunDrawer(run);
                await loaders.jobs();
              } catch (e) { toast(e.message, true); }
            });
            openDrawer('Trigger · ' + job.id, form);
          });
          actions.append(runBtn, paramBtn);

          return [
            el('span', job.id, 'mono'),
            el('span', job.kind, 'pill'),
            job.schedule ? job.schedule + ' ' + job.timezone : 'Manual',
            el('span', job.pool, 'pill neutral'),
            spark,
            sw,
            actions
          ];
        });
        table(byId('job-list'),
          ['Job', 'Kind', 'Schedule', 'Pool', 'History', 'State', 'Actions'],
          rows, 'No matching jobs.',
          idx => {
            const job = filtered[idx];
            const hist = runsByJob.get(job.id) || [];
            if (hist[0]) showRunDrawer(hist[0]);
          });
      }
      byId('job-search').addEventListener('input', renderJobs);
      byId('job-pool-filter').addEventListener('change', renderJobs);
      byId('jobs-run-all').addEventListener('click', async ev => {
        const b = ev.currentTarget; b.disabled = true;
        try {
          const runs = await api('jobs/run-all', { method: 'POST' });
          toast('Completed ' + runs.length + ' jobs');
          await loaders.jobs();
        } catch (e) { toast(e.message, true); }
        finally { b.disabled = false; }
      });

      // Models view
      function renderModels() {
        const needle = (byId('model-search').value || '').toLowerCase();
        const freshMap = new Map(state.freshness.map(f => [f.model.toLowerCase(), f]));
        const items = state.models.filter(m => !needle || m.name.toLowerCase().includes(needle) || (m.doc || '').toLowerCase().includes(needle));
        const rows = items.map(m => {
          const f = freshMap.get(m.name.toLowerCase());
          const actions = el('div', null, 'toolbar');
          const inspect = el('button', 'Inspect', 'btn ghost sm');
          inspect.type = 'button';
          inspect.addEventListener('click', () => {
            const box = el('div');
            box.append(el('p', m.doc || 'No documentation.', 'muted'));
            box.append(el('pre', m.sqlBody || '(seed model)', 'code'));
            openDrawer('Model · ' + m.name, box);
          });
          const apply = el('button', 'Apply', 'btn soft sm');
          apply.type = 'button';
          apply.addEventListener('click', async () => {
            apply.disabled = true;
            try {
              const out = await api('models/apply', {
                method: 'POST', headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ only: [m.name] })
              });
              toast(m.name + ' · ' + (out[0]?.status || 'ok'));
            } catch (e) { toast(e.message, true); }
            finally { apply.disabled = false; }
          });
          actions.append(inspect, apply);
          return [
            el('span', m.name, 'mono'),
            el('span', m.kind, 'pill'),
            el('span', typeof m.scope === 'string' ? m.scope : (m.scope?.tenant ? 'tenant:' + m.scope.tenant : 'shared'), 'pill aqua'),
            f ? statusPill(f.isStale ? 'stale' : 'fresh') : el('span', '—', 'subtle'),
            String((m.audits || []).length),
            actions
          ];
        });
        table(byId('model-list'), ['Model', 'Kind', 'Scope', 'Freshness', 'Audits', 'Actions'], rows, 'No matching models.');
      }
      byId('model-search').addEventListener('input', renderModels);
      byId('models-plan').addEventListener('click', async ev => {
        const b = ev.currentTarget; b.disabled = true;
        try {
          const data = await api('models/plan', { method: 'POST' });
          const card = el('div', null, 'card glass');
          card.append(el('h3', 'Execution Plan'), el('pre', (data.plan || []).join('\n') || 'Empty plan', 'code'));
          byId('models-output').replaceChildren(card);
        } catch (e) { toast(e.message, true); }
        finally { b.disabled = false; }
      });
      byId('models-audit').addEventListener('click', async ev => {
        const b = ev.currentTarget; b.disabled = true;
        try {
          const audits = await api('audits/run', { method: 'POST' });
          const rows = audits.map(a => [a.audit, statusPill(a.passed ? 'pass' : 'failed'), String(a.failingRowCount), a.error || '—']);
          table(byId('models-output'), ['Audit', 'Result', 'Failing Rows', 'Error'], rows, 'No audits defined.');
        } catch (e) { toast(e.message, true); }
        finally { b.disabled = false; }
      });
      byId('models-apply').addEventListener('click', async ev => {
        const b = ev.currentTarget; b.disabled = true;
        try {
          const out = await api('models/apply', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' });
          const rows = out.map(o => [o.model, o.kind, statusPill(o.status), number.format(o.elapsedMs) + ' ms', o.detail || 'OK']);
          table(byId('models-output'), ['Model', 'Kind', 'Status', 'Elapsed', 'Detail'], rows, 'No models applied.');
          toast('Applied ' + out.length + ' models');
        } catch (e) { toast(e.message, true); }
        finally { b.disabled = false; }
      });
      byId('models-propose').addEventListener('click', () => {
        const form = el('form');
        const name = el('input'); name.type = 'text'; name.placeholder = 'mart.sample_view'; name.required = true;
        const kind = el('select');
        for (const k of ['view', 'table', 'incremental']) { const o = el('option', k); o.value = k; kind.append(o); }
        const sql = el('textarea'); sql.rows = 6; sql.required = true; sql.placeholder = "SELECT * FROM ref('ops.host_metrics') LIMIT 10";
        const out = el('div'); out.style.marginTop = '.75rem';
        const btn = el('button', 'Validate Proposal (Dry-Run)', 'btn primary'); btn.type = 'submit'; btn.style.marginTop = '.6rem';
        form.append(el('label', 'Model name'), name, el('label', 'Kind'), kind, el('label', 'SQL (DuckDB or ArisooSQL/YQL)'), sql, btn, out);
        form.addEventListener('submit', async ev => {
          ev.preventDefault();
          try {
            const report = await api('models/propose', {
              method: 'POST', headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({ name: name.value, kind: kind.value, sql: sql.value })
            });
            out.replaceChildren(el('h3', 'Preview Plan'), el('pre', JSON.stringify(report, null, 2), 'code'));
          } catch (e) { message(out, e.message, true); }
        });
        openDrawer('Propose SQL Model', form);
      });

      // SQL Explorer + YQL Studio
      const presets = [
        ['YQL $named + WITHOUT', "$sample = SELECT 1 AS id, 'arisoo' AS name, 'secret' AS token;\nSELECT * WITHOUT (token) FROM $sample"],
        ['DECLARE $param', "DECLARE $limit AS INT = 5;\nSELECT version() AS duckdb_version, current_timestamp AS ts LIMIT $limit"],
        ['Tables', "SELECT table_schema, table_name, table_type FROM information_schema.tables ORDER BY 1, 2"],
      ];
      const presetsEl = byId('sql-presets');
      for (const [title, sql] of presets) {
        const b = el('button', title, 'chip');
        b.type = 'button';
        b.addEventListener('click', () => { byId('query').value = sql; });
        presetsEl.append(b);
      }

      async function loadCatalog() {
        const tree = byId('catalog-tree');
        try {
          const cat = await api('catalog');
          const needle = (byId('catalog-search').value || '').toLowerCase();
          const frag = document.createDocumentFragment();
          for (const schema of cat.schemas || []) {
            const tbls = (schema.tables || []).filter(t => !needle || (schema.name + '.' + t.name).toLowerCase().includes(needle));
            if (!tbls.length) continue;
            const det = el('details', null, 'cat-schema');
            det.open = !!needle || frag.childNodes.length < 3;
            det.append(el('summary', schema.name + ' (' + tbls.length + ')'));
            for (const tbl of tbls) {
              const btn = el('button', tbl.name, 'cat-tbl mono');
              btn.type = 'button';
              btn.addEventListener('click', () => {
                byId('query').value = 'SELECT * FROM "' + schema.name + '"."' + tbl.name + '" LIMIT 50';
              });
              det.append(btn);
              for (const col of (tbl.columns || []).slice(0, 10)) {
                const c = el('div', col.name + ' : ' + col.type, 'cat-col mono');
                c.addEventListener('click', () => {
                  const ta = byId('query');
                  ta.value += (ta.value && !/\s$/.test(ta.value) ? ' ' : '') + col.name;
                  ta.focus();
                });
                det.append(c);
              }
            }
            frag.append(det);
          }
          tree.replaceChildren(frag.childNodes.length ? frag : el('p', 'No catalog objects.', 'subtle'));
        } catch (e) { message(tree, e.message, true); }
      }
      byId('catalog-refresh').addEventListener('click', loadCatalog);
      byId('catalog-search').addEventListener('input', loadCatalog);

      function renderQueryHistory() {
        const wrap = byId('sql-history');
        const list = byId('sql-history-list');
        if (!state.queryHistory.length) { wrap.hidden = true; return; }
        wrap.hidden = false;
        list.replaceChildren(...state.queryHistory.map(q => {
          const b = el('button', q.slice(0, 48) + (q.length > 48 ? '…' : ''), 'chip');
          b.type = 'button';
          b.title = q;
          b.addEventListener('click', () => { byId('query').value = q; });
          return b;
        }));
      }

      async function runSQL(sqlText) {
        const status = byId('query-status');
        const target = byId('query-result');
        target.replaceChildren();
        status.className = 'muted';
        status.textContent = 'Running…';
        try {
          const result = await api('sql', {
            method: 'POST', headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ sql: sqlText, max_rows: Number(byId('sql-limit').value) || 100 })
          });
          state.lastQueryResult = result;
          byId('sql-copy-tsv').hidden = false;
          byId('sql-download-csv').hidden = false;
          if (result.compiledSql) {
            byId('compiled-preview').hidden = false;
            byId('compiled-sql').textContent = result.compiledSql;
          } else {
            byId('compiled-preview').hidden = true;
          }
          status.textContent = result.returnedRows + ' rows · ' + number.format(result.elapsedMs) + ' ms' + (result.truncated ? ' · truncated' : '');
          table(target, result.columns.map(c => c.name + ' (' + c.type + ')'), result.rows, 'No rows returned.');
          state.queryHistory = [sqlText, ...state.queryHistory.filter(x => x !== sqlText)].slice(0, 8);
          renderQueryHistory();
        } catch (e) {
          status.className = 'error';
          status.textContent = e.message;
        }
      }

      byId('query-form').addEventListener('submit', ev => { ev.preventDefault(); runSQL(byId('query').value); });
      byId('query').addEventListener('keydown', ev => {
        if ((ev.metaKey || ev.ctrlKey) && ev.key === 'Enter') { ev.preventDefault(); runSQL(byId('query').value); }
      });
      byId('sql-compile').addEventListener('click', async () => {
        try {
          const res = await api('sql/compile', {
            method: 'POST', headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ sql: byId('query').value })
          });
          byId('compiled-preview').hidden = false;
          byId('compiled-sql').textContent = res.sql;
          byId('query-status').textContent = 'Features: ' + ((res.usedFeatures || []).join(', ') || 'plain DuckDB');
        } catch (e) { toast(e.message, true); }
      });
      byId('sql-explain').addEventListener('click', () => runSQL('EXPLAIN ' + byId('query').value));
      byId('sql-copy-tsv').addEventListener('click', async () => {
        const r = state.lastQueryResult; if (!r) return;
        const lines = [r.columns.map(c => c.name).join('\t'), ...r.rows.map(row => row.map(v => v == null ? '' : String(v)).join('\t'))];
        await navigator.clipboard.writeText(lines.join('\n'));
        toast('Copied TSV');
      });
      byId('sql-download-csv').addEventListener('click', () => {
        const r = state.lastQueryResult; if (!r) return;
        const esc = v => '"' + String(v ?? '').replace(/"/g, '""') + '"';
        const csv = [r.columns.map(c => esc(c.name)).join(','), ...r.rows.map(row => row.map(esc).join(','))].join('\n');
        const url = URL.createObjectURL(new Blob([csv], { type: 'text/csv' }));
        const a = el('a'); a.href = url; a.download = 'arisoo-query.csv'; a.click(); URL.revokeObjectURL(url);
      });

      // Tenants & External Sources
      function renderTenants(tenants) {
        byId('tenant-count').textContent = tenants.length + (tenants.length === 1 ? ' tenant' : ' tenants');
        const cards = tenants.map(id => {
          const c = el('article', null, 'card glass');
          const top = el('div', null, 'card-top');
          top.append(el('strong', id), statusPill(id === 'shared' ? 'ok' : 'fresh'));
          c.append(top, el('div', id === 'shared' ? 'Read-only shared lake catalog (lake)' : 'Isolated tenant catalog (lake_' + id + ')', 'muted'));
          return c;
        });
        byId('tenant-list').replaceChildren(...cards);
      }

      function renderSources(sources) {
        const target = byId('source-list');
        if (!sources.length) {
          const card = el('article', null, 'card glass');
          card.append(el('strong', 'Primary Catalog: ' + (state.health?.storage_engine || 'ducklake')), statusPill('ok'),
            el('div', 'External pluggable storage engine attached via DuckDB extensions.', 'muted'));
          target.replaceChildren(card);
          return;
        }
        target.replaceChildren(...sources.map(s => {
          const c = el('article', null, 'card glass');
          const top = el('div', null, 'card-top');
          top.append(el('strong', s.name), el('span', s.kind, 'pill aqua'));
          c.append(top, el('div', s.readOnly ? 'Read-only federation' : 'Read/write federation', 'muted'));
          return c;
        }));
      }

      // Operations + Swift / Polyglot Snippets
      const snippets = [
        ['Swift @DAGBuilder', "let dag = ArisooDAG(\"daily\", schedule: \"0 0 6 * * *\") {\n  DAGTask.swift(\"extract\") { ctx, _ in .init(ok: true, exitCode: 0) }\n  DAGTask.sql(\"transform\", models: [\"mart.daily\"]).after(\"extract\")\n  DAGTask.python(\"check\", script: \"check.py\").after(\"transform\")\n  DAGTask.rust(\"agg\", binary: \"./agg\").after(\"transform\")\n  DAGTask.java(\"export\", jarOrClass: \"Export.jar\").after(\"transform\")\n}"],
        ['ArisooSession + DataFrame', "let session = try ArisooSession.builder.engine(engine).catalog(\"lake\").build()\nlet df = session.table(\"fin.transactions\")\n  .filter(col(\"amount\") > 1000 && col(\"category\").isNotNull)\n  .groupBy(\"category\").agg(.sum(\"amount\", alias: \"total\"))\nlet batch = try await df.collectColumnar() // Arrow C Data layout"],
        ['MLX-Swift / Arrow Bridge', "let matrix = try await session.table(\"mart.features\")\n  .toFloatMatrix(columns: [\"sleep\", \"hrv\", \"rhr\"])\n// ContiguousArray<Float> ready for MLXArray / vDSP / arrow-swift"],
        ['ArisooSQL (YQL + DuckDB)', "DECLARE $days AS INT = 7;\n$recent = SELECT * FROM ref('ops.host_metrics') LIMIT 100;\nSELECT * WITHOUT (dim) FROM $recent"],
      ];
      function renderSnippets() {
        byId('ops-snippets').replaceChildren(...snippets.map(([title, code]) => {
          const c = el('div', null, 'snippet-card glass');
          const h = el('div', null, 'snippet-head');
          const copy = el('button', 'Copy', 'btn ghost sm');
          copy.type = 'button';
          copy.addEventListener('click', async () => { await navigator.clipboard.writeText(code); toast('Copied ' + title); });
          h.append(el('h3', title), copy);
          c.append(h, el('pre', code, 'code'));
          return c;
        }));
      }
      renderSnippets();

      async function loadOperations() {
        try {
          const info = await api('system');
          const items = [
            ['Version', 'v' + info.version, info.project],
            ['Storage Engine', info.storageEngine, 'Catalog: ' + info.catalogAlias],
            ['Timezone', info.timezone, 'Models: ' + info.modelsCount + ' · Audits: ' + info.auditsCount],
            ['Free Memory', number.format(info.availableMemoryMB) + ' MB', 'Jobs: ' + info.jobsCount + ' · Tenants: ' + info.tenantsCount],
          ];
          byId('ops-system').replaceChildren(...items.map(([k, v, sub]) => {
            const c = el('div', null, 'kpi glass');
            c.append(el('div', k, 'kpi-label'), el('div', v, 'kpi-val'), el('div', sub, 'kpi-sub'));
            return c;
          }));
          byId('ops-runtimes').replaceChildren(...(info.runtimes || []).map(rt => {
            const c = el('article', null, 'card glass');
            const top = el('div', null, 'card-top');
            top.append(el('strong', rt.runtime + (rt.recommended ? ' ★' : '')), statusPill(rt.available ? 'available' : 'disabled'));
            c.append(top, el('div', rt.version || 'Not detected', 'muted'));
            return c;
          }));
        } catch (e) { message(byId('ops-status'), e.message, true); }
      }
      byId('ops-refresh').addEventListener('click', loadOperations);
      byId('ops-maintenance').addEventListener('click', async ev => {
        const b = ev.currentTarget; b.disabled = true;
        try {
          const res = await api('ops/maintenance', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' });
          toast('Maintenance completed');
          byId('ops-status').replaceChildren(el('pre', JSON.stringify(res, null, 2), 'code'));
        } catch (e) { toast(e.message, true); }
        finally { b.disabled = false; }
      });
      byId('ops-vacuum').addEventListener('click', async ev => {
        const b = ev.currentTarget; b.disabled = true;
        try {
          const res = await api('ops/vacuum', { method: 'POST' });
          toast('Vacuum completed');
          byId('ops-status').replaceChildren(el('pre', JSON.stringify(res, null, 2), 'code'));
        } catch (e) { toast(e.message, true); }
        finally { b.disabled = false; }
      });

      // Tabs & Loaders
      const tabs = Array.from(document.querySelectorAll('[role=tab]'));
      const loaders = {
        async overview() {
          try {
            const [h, f, r] = await Promise.all([api('health'), api('freshness'), api('runs?limit=60')]);
            state.health = h; state.freshness = f; state.runs = r;
            renderHealth(h); renderKPIs(); renderActivity(); renderFreshness();
            table(byId('runs'), ['Job', 'Status', 'Pool', 'Started', 'Duration', 'Summary'],
              r.map(run => [
                el('span', run.jobID, 'mono'),
                statusPill(run.status),
                el('span', run.pool, 'pill neutral'),
                run.startedAt ? new Date(run.startedAt).toLocaleString() : '—',
                run.durationMs == null ? '—' : number.format(run.durationMs) + ' ms',
                (run.summary || run.errorDetail || '—').slice(0, 72)
              ]), 'No recent runs.', idx => showRunDrawer(r[idx]));
          } catch (e) { message(byId('runs'), e.message, true); }
        },
        async dag() {
          try { drawGraph(await api('lineage')); }
          catch (e) { message(byId('lineage'), e.message, true); }
        },
        async jobs() {
          try {
            const [j, r] = await Promise.all([api('jobs'), api('runs?limit=200')]);
            state.jobs = j; state.runs = r; renderJobs();
          } catch (e) { message(byId('job-list'), e.message, true); }
        },
        async models() {
          try {
            const [m, f] = await Promise.all([api('models'), api('freshness')]);
            state.models = m; state.freshness = f; renderModels();
          } catch (e) { message(byId('model-list'), e.message, true); }
        },
        sql() { loadCatalog(); },
        async tenants() {
          try {
            const [t, s] = await Promise.all([api('tenants'), api('sources')]);
            renderTenants(t); renderSources(s);
          } catch (e) { message(byId('tenant-list'), e.message, true); }
        },
        operations() { loadOperations(); },
      };
      byId('overview-refresh').addEventListener('click', loaders.overview);

      function selectTab(tab) {
        for (const button of tabs) {
          const selected = button === tab;
          button.tabIndex = selected ? 0 : -1;
          button.setAttribute('aria-selected', String(selected));
          byId(button.getAttribute('aria-controls')).hidden = !selected;
        }
        loaders[tab.getAttribute('aria-controls')]?.();
      }
      for (const [index, tab] of tabs.entries()) {
        tab.addEventListener('click', () => selectTab(tab));
        tab.addEventListener('keydown', ev => {
          const last = tabs.length - 1;
          const dest = { ArrowLeft: index === 0 ? last : index - 1, ArrowRight: index === last ? 0 : index + 1, Home: 0, End: last }[ev.key];
          if (dest === undefined) return;
          ev.preventDefault();
          tabs[dest].focus();
          selectTab(tabs[dest]);
        });
      }

      function renderHealth(data) {
        const pill = byId('health');
        const status = data.status ?? (data.ok === true ? 'ok' : 'unknown');
        pill.className = 'pill ' + statusTone(status);
        pill.replaceChildren(el('span', null, 'dot'), el('span', status));
        if (data.storage_engine) byId('engine-pill').textContent = data.storage_engine;
      }

      api('health').then(data => { state.health = data; renderHealth(data); }).catch(() => {
        const pill = byId('health');
        pill.className = 'pill bad';
        pill.replaceChildren(el('span', null, 'dot'), el('span', 'offline'));
      });
      api('tenants').then(renderTenants).catch(() => { byId('tenant-count').textContent = 'Tenants n/a'; });
      loaders.overview();
    </script>
    </body>
    </html>
    """#
}
