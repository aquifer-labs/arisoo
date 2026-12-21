import Foundation

enum EmbeddedUI {
  static func page(projectName: String) -> String {
    let name = projectName.replacingOccurrences(of: "&", with: "&amp;")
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
    <title>Arisoo</title>
    <style>
      :root {
        color-scheme: light dark;
        --bg: #f0f5f6; --paper: #fff; --ink: #17323b; --muted: #4a6570;
        --line: #d3e2e6; --water: #075e71; --wash: #d9edf1;
        --apple: #305c26; --leaf: #e4f0dc; --bad: #a33324; --alert: #ffebe6;
        font: 15px/1.5 system-ui, sans-serif;
      }
      @media (prefers-color-scheme: dark) {
        :root {
          --bg: #10191d; --paper: #17252b; --ink: #e1eef1; --muted: #a8c0c8;
          --line: #36505a; --water: #9adee9; --wash: #263f49;
          --apple: #b7dfa1; --leaf: #263d2b; --bad: #ffb09f; --alert: #452c28;
        }
      }
      * { box-sizing: border-box; }
      body { margin: 0; background: var(--bg); color: var(--ink); }
      header { background: var(--paper); border-bottom: 1px solid var(--line); }
      .wrap { max-width: 76rem; margin: auto; padding: 0 clamp(1rem, 3vw, 2rem); }
      .masthead { display: flex; align-items: center; flex-wrap: wrap; gap: .75rem; }
      h1 { margin: .9rem auto .9rem 0; font-size: 1.65rem; letter-spacing: -.035em; }
      h2 { margin: 0 0 .75rem; font-size: 1.1rem; letter-spacing: -.015em; }
      .pill { border-radius: 2rem; background: var(--wash); color: var(--water); }
      .pill { padding: .18rem .66rem; font-size: .82rem; font-weight: 650; }
      .good { color: var(--apple); background: var(--leaf); }
      .bad { color: var(--bad); background: var(--alert); }
      nav { display: flex; overflow: auto; gap: .25rem; }
      button { font: inherit; color: inherit; cursor: pointer; }
      nav button {
        border: 0; border-bottom: 2px solid transparent; background: transparent;
        padding: .66rem .8rem; color: var(--muted); white-space: nowrap;
      }
      nav button[aria-selected="true"] { border-color: var(--water); color: var(--water); }
      :focus-visible { outline: 2px solid var(--water); outline-offset: -2px; }
      main.wrap { padding-top: 1.5rem; padding-bottom: 2rem; }
      .cards {
        display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 14rem), 1fr));
        gap: .75rem; margin-bottom: 1.5rem;
      }
      .card, .surface {
        background: var(--paper); border: 1px solid var(--line); border-radius: .75rem;
      }
      .card { padding: .85rem; overflow-wrap: anywhere; }
      .card strong { display: block; margin-bottom: .45rem; }
      .muted, output { color: var(--muted); }
      .error { color: var(--bad); }
      p:empty, output:empty { display: none; }
      p { margin: .55rem 0 0; }
      .scroll { overflow: auto; }
      table { width: 100%; border-collapse: collapse; font-variant-numeric: tabular-nums; }
      th, td { padding: .55rem .8rem; text-align: left; vertical-align: top; }
      th { font-size: .82rem; color: var(--muted); background: var(--paper); }
      tbody td { border-top: 1px solid var(--line); overflow-wrap: anywhere; }
      .action {
        border: 0; border-radius: .45rem; background: var(--water); color: var(--paper);
        font-weight: 650; padding: .35rem .7rem;
      }
      .action:focus-visible { outline-color: var(--paper); }
      .action:disabled { opacity: .65; cursor: wait; }
      form { display: grid; gap: .55rem; margin-bottom: 1rem; }
      textarea {
        width: 100%; resize: vertical; border: 1px solid var(--line); border-radius: .6rem;
        padding: .75rem; background: var(--paper); color: var(--ink);
        font: .9rem/1.5 ui-monospace, monospace;
      }
      .actions { display: flex; align-items: center; gap: .75rem; }
      .graph { padding: .5rem; min-height: 5rem; }
      svg { display: block; }
      .edge { stroke: var(--muted); fill: none; }
      .node { cursor: pointer; }
      .node rect { stroke: var(--line); fill: var(--paper); }
      .node text { fill: var(--ink); font-size: 13px; }
      .node:hover rect, .node:focus rect, .node[aria-pressed="true"] rect {
        stroke: var(--water); fill: var(--wash);
      }
    </style>
    </head>
    <body>
    <header>
      <div class="wrap">
        <div class="masthead">
          <h1>%PROJECT_NAME%</h1>
          <span id="health" class="pill" role="status">Checking health</span>
          <span id="tenant-count" class="pill" aria-live="polite">… tenants</span>
        </div>
        <nav role="tablist" aria-label="Dashboard">
          <button type="button" role="tab" id="tab-overview" aria-controls="overview"
            aria-selected="true">Overview</button>
          <button type="button" role="tab" id="tab-dag" aria-controls="dag"
            aria-selected="false" tabindex="-1">DAG</button>
          <button type="button" role="tab" id="tab-jobs" aria-controls="jobs"
            aria-selected="false" tabindex="-1">Jobs</button>
          <button type="button" role="tab" id="tab-sql" aria-controls="sql"
            aria-selected="false" tabindex="-1">SQL Explorer</button>
          <button type="button" role="tab" id="tab-tenants" aria-controls="tenants"
            aria-selected="false" tabindex="-1">Tenants</button>
        </nav>
      </div>
    </header>
    <main class="wrap">
      <section id="overview" role="tabpanel" aria-labelledby="tab-overview">
        <h2>Freshness SLAs</h2>
        <div id="freshness" class="cards"></div>
        <h2>Recent runs</h2>
        <div id="runs"></div>
      </section>
      <section id="dag" role="tabpanel" aria-labelledby="tab-dag" hidden>
        <div id="lineage" class="surface scroll graph"></div>
        <p id="node-detail" class="muted" aria-live="polite"></p>
      </section>
      <section id="jobs" role="tabpanel" aria-labelledby="tab-jobs" hidden>
        <div id="job-list"></div>
        <p id="job-status" role="status"></p>
      </section>
      <section id="sql" role="tabpanel" aria-labelledby="tab-sql" hidden>
        <form id="query-form">
          <label for="query">Read-only SQL</label>
          <textarea id="query" rows="5" spellcheck="false" required></textarea>
          <div class="actions">
            <button type="submit" class="action">Run</button>
            <output id="query-status" aria-live="polite"></output>
          </div>
        </form>
        <div id="query-result"></div>
      </section>
      <section id="tenants" role="tabpanel" aria-labelledby="tab-tenants" hidden>
        <div id="tenant-list"></div>
      </section>
    </main>
    <script>
      const byId = id => document.getElementById(id);
      function element(tag, value, className) {
        const node = document.createElement(tag);
        if (value != null) node.textContent = String(value);
        if (className) node.className = className;
        return node;
      }

      async function api(path, options) {
        const response = await fetch('/api/' + path, options);
        const data = await response.json();
        if (!response.ok) throw new Error(data.error ?? 'Request failed');
        return data;
      }

      function message(target, text, failed = false) {
        target.replaceChildren(element('p', text, failed ? 'error' : 'muted'));
      }

      async function load(target, fetchData, render) {
        try {
          render(await fetchData());
        } catch (error) {
          message(target, error.message, true);
        }
      }

      function table(target, columns, rows, empty) {
        if (!rows.length) {
          message(target, empty);
          return;
        }
        const wrapper = element('div', null, 'surface scroll');
        const grid = element('table');
        const header = grid.createTHead().insertRow();
        for (const column of columns) {
          const cell = element('th', column);
          cell.scope = 'col';
          header.append(cell);
        }
        const body = grid.createTBody();
        for (const values of rows) {
          const row = body.insertRow();
          for (const value of values) {
            const cell = row.insertCell();
            if (value instanceof Node) cell.append(value);
            else cell.textContent = value == null ? '—' : String(value);
          }
        }
        wrapper.append(grid);
        target.replaceChildren(wrapper);
      }

      function statusPill(status) {
        const tone = ['fresh', 'ok', 'healthy', 'succeeded'].includes(status) ? ' good'
          : ['stale', 'failed', 'timed_out', 'unhealthy', 'degraded'].includes(status) ? ' bad'
          : '';
        return element('span', status, 'pill' + tone);
      }

      function showTenants(tenants) {
        byId('tenant-count').textContent =
          tenants.length + (tenants.length === 1 ? ' tenant' : ' tenants');
        table(byId('tenant-list'), ['Tenant'], tenants.map(id => [id]), 'No active tenants.');
      }

      const tabs = Array.from(document.querySelectorAll('[role=tab]'));
      const recentRuns = () => api('runs?limit=50');
      const number = new Intl.NumberFormat(undefined, { maximumFractionDigits: 1 });
      const loaders = {
        overview() {
          load(byId('freshness'), () => api('freshness'), values => {
            if (!values.length) {
              message(byId('freshness'), 'No freshness SLAs configured.');
              return;
            }
            const cards = values.map(value => {
              const card = element('article', null, 'card');
              card.append(element('strong', value.model),
                statusPill(value.isStale ? 'stale' : 'fresh'));
              const age = value.ageMinutes == null
                ? 'No data timestamp' : number.format(value.ageMinutes) + ' min old';
              const limit = value.maxAgeMinutes == null
                ? '' : ' · SLA ' + value.maxAgeMinutes + ' min';
              card.append(element('p', age + limit, 'muted'));
              if (value.detail) card.append(element('p', value.detail, 'muted'));
              return card;
            });
            byId('freshness').replaceChildren(...cards);
          });
          load(byId('runs'), recentRuns, runs => {
            const rows = runs.map(run => [
              run.jobID, statusPill(run.status), run.startedAt
                ? new Date(run.startedAt).toLocaleString() : null,
              run.durationMs == null ? null : number.format(run.durationMs) + ' ms'
            ]);
            table(byId('runs'), ['Job', 'Status', 'Started', 'Duration'], rows, 'No recent runs.');
          });
        },
        dag() { load(byId('lineage'), () => api('lineage'), drawGraph); },
        jobs() {
          load(byId('job-list'), () => Promise.all([api('jobs'), recentRuns()]), ([jobs, runs]) => {
            const latest = new Map();
            for (const run of runs) {
              if (!latest.has(run.jobID)) latest.set(run.jobID, run.status);
            }
            const rows = jobs.map(job => {
              const trigger = element('button', 'Trigger', 'action');
              trigger.type = 'button';
              trigger.setAttribute('aria-label', 'Trigger ' + job.id);
              trigger.disabled = job.enabled === false;
              trigger.addEventListener('click', async () => {
                const status = byId('job-status');
                trigger.disabled = true;
                status.className = '';
                status.textContent = 'Triggering ' + job.id + '…';
                try {
                  const run = await api('jobs/' + encodeURIComponent(job.id) + '/trigger', {
                    method: 'POST'
                  });
                  status.textContent = job.id + ' · ' + run.status;
                  loaders.jobs();
                } catch (error) {
                  status.className = 'error';
                  status.textContent = error.message;
                } finally {
                  trigger.disabled = false;
                }
              });
              return [
                job.id,
                job.schedule ? job.schedule + ' ' + job.timezone : 'Manual',
                job.pool, statusPill(latest.get(job.id) ?? 'No runs'), trigger
              ];
            });
            table(byId('job-list'),
              ['Job', 'Schedule', 'Pool', 'Last status', 'Action'], rows, 'No jobs configured.');
          });
        },
        tenants() { load(byId('tenant-list'), () => api('tenants'), showTenants); }
      };

      function selectTab(tab) {
        for (const button of tabs) {
          const selected = button === tab;
          button.tabIndex = selected ? 0 : -1;
          button.setAttribute('aria-selected', selected);
          byId(button.getAttribute('aria-controls')).hidden = !selected;
        }
        loaders[tab.getAttribute('aria-controls')]?.();
      }

      for (const [index, tab] of tabs.entries()) {
        tab.addEventListener('click', () => selectTab(tab));
        tab.addEventListener('keydown', event => {
          const last = tabs.length - 1;
          const destination = {
            ArrowLeft: index === 0 ? last : index - 1,
            ArrowRight: index === last ? 0 : index + 1,
            Home: 0,
            End: last
          }[event.key];
          if (destination === undefined) return;
          event.preventDefault();
          tabs[destination].focus();
          selectTab(tabs[destination]);
        });
      }

      byId('query-form').addEventListener('submit', async event => {
        event.preventDefault();
        const button = event.currentTarget.querySelector('button');
        const status = byId('query-status');
        const target = byId('query-result');
        target.replaceChildren();
        button.disabled = true;
        status.className = '';
        status.textContent = 'Running…';
        try {
          const result = await api('sql', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ sql: byId('query').value, max_rows: 100 })
          });
          status.textContent = result.returnedRows + ' rows · '
            + number.format(result.elapsedMs) + ' ms' + (result.truncated ? ' · truncated' : '');
          table(target, result.columns.map(column => column.name), result.rows,
            'No rows returned.');
        } catch (error) {
          status.className = 'error';
          status.textContent = error.message;
        } finally {
          button.disabled = false;
        }
      });

      function svg(tag, attributes = {}) {
        const node = document.createElementNS('http://www.w3.org/2000/svg', tag);
        for (const [key, value] of Object.entries(attributes)) node.setAttribute(key, value);
        return node;
      }

      function drawGraph(graph) {
        const area = byId('lineage'), detail = byId('node-detail');
        detail.textContent = '';
        const nodes = new Map();
        for (const value of graph.nodes ?? []) {
          const id = typeof value === 'string' ? value : value.id ?? value.name;
          if (typeof id === 'string') {
            nodes.set(id, {
              id, label: String(value.label ?? id), pending: 0, depth: 0, next: [], previous: []
            });
          }
        }
        if (!nodes.size) {
          message(area, 'No lineage to display.');
          return;
        }

        for (const edge of graph.edges ?? []) {
          const from = nodes.get(edge.from ?? edge.source), to = nodes.get(edge.to ?? edge.target);
          if (!from || !to) continue;
          from.next.push(to);
          to.previous.push(from);
          to.pending++;
        }
        // Topological layout puts upstream nodes to the left of their dependents.
        const ready = [...nodes.values()].filter(node => node.pending === 0);
        for (let index = 0; index < ready.length; index++) {
          const from = ready[index];
          for (const to of from.next) {
            to.depth = Math.max(to.depth, from.depth + 1);
            if (--to.pending === 0) ready.push(to);
          }
        }
        const rowCounts = [];
        for (const node of nodes.values()) {
          const row = rowCounts[node.depth] ?? 0;
          rowCounts[node.depth] = row + 1;
          node.x = 12 + node.depth * 244;
          node.y = 12 + row * 52;
        }

        const graphSVG = svg('svg', {
          width: rowCounts.length * 244 - 24, height: 24 + Math.max(...rowCounts) * 52,
          role: 'group', 'aria-label': 'Model lineage'
        });
        const defs = svg('defs');
        const arrow = svg('marker', {
          id: 'arrow', viewBox: '0 0 10 10', refX: 9, refY: 5,
          markerWidth: 7, markerHeight: 7, orient: 'auto'
        });
        arrow.append(svg('path', { d: 'M 0 0 L 10 5 L 0 10 z', fill: 'currentColor' }));
        defs.append(arrow);
        graphSVG.append(defs);

        for (const from of nodes.values()) {
          for (const to of from.next) {
            const x1 = from.x + 196, y1 = from.y + 18, x2 = to.x, y2 = to.y + 18;
            const bend = (x1 + x2) / 2;
            graphSVG.append(svg('path', {
              d: 'M ' + x1 + ' ' + y1 + ' C ' + bend + ' ' + y1 + ' '
                + bend + ' ' + y2 + ' ' + x2 + ' ' + y2,
              class: 'edge', 'marker-end': 'url(#arrow)'
            }));
          }
        }
        let selected;
        for (const node of nodes.values()) {
          const group = svg('g', {
            class: 'node', tabindex: 0, role: 'button', 'aria-label': node.label,
            'aria-pressed': false, transform: 'translate(' + node.x + ' ' + node.y + ')'
          });
          const title = svg('title'), label = svg('text', { x: 10, y: 23 });
          title.textContent = node.label;
          label.textContent = node.label.length > 23 ? node.label.slice(0, 22) + '…' : node.label;
          group.append(title, svg('rect', { width: 196, height: 36, rx: 7 }), label);

          function select() {
            selected?.setAttribute('aria-pressed', false);
            if (selected === group) {
              selected = undefined;
              detail.textContent = '';
              return;
            }
            selected = group;
            group.setAttribute('aria-pressed', true);
            const names = items => items.map(item => item.label).join(', ') || 'None';
            detail.textContent = node.label + ' · Upstream: ' + names(node.previous)
              + ' · Downstream: ' + names(node.next);
          }
          group.addEventListener('click', select);
          group.addEventListener('keydown', event => {
            if (event.key === 'Enter' || event.key === ' ') {
              event.preventDefault();
              select();
            }
          });
          graphSVG.append(group);
        }
        area.replaceChildren(graphSVG);
      }

      api('health').then(data => {
        const health = statusPill(data.status ?? (data.ok === true ? 'ok' : 'Unknown'));
        byId('health').textContent = health.textContent;
        byId('health').className = health.className;
      }).catch(() => {
        byId('health').textContent = 'Unavailable';
        byId('health').classList.add('bad');
      });
      api('tenants').then(showTenants).catch(() => {
        byId('tenant-count').textContent = 'Tenants unavailable';
      });
      loaders.overview();
    </script>
    </body>
    </html>
    """#
}
