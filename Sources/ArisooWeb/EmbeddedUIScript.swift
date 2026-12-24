enum EmbeddedUIScript {
  static let js = #"""
    const byId = id => document.getElementById(id);
    const numFmt = new Intl.NumberFormat(undefined, { maximumFractionDigits: 1 });
    const state = {
      health: null,
      system: null,
      dags: [],
      runs: [],
      jobs: [],
      models: [],
      audits: [],
      auditResults: null,
      planLines: null,
      freshness: [],
      secrets: [],
      variables: [],
      xcom: [],
      catalog: null,
      graph: { nodes: [], edges: [] },
      activeTab: 'overview',
      overviewWindow: 'all',
      runsStatusFilter: '',
      freshnessStaleOnly: false,
      jobStatusFilter: 'all',
      jobNamespace: '',
      jobDensity: 'table',
      selectedJobId: null,
      jobSubTab: 'grid',
      selectedRunId: null,
      ganttScope: 'job',
      logFilter: 'all',
      logSearch: '',
      logPrettyJson: true,
      dagViewMode: 'domain',
      dagFocus: 'full',
      dagInspectorTab: 'details',
      dagZoom: 1,
      dagPan: { x: 24, y: 24 },
      dagSelected: null,
      dagSelectedDomain: null,
      modelSubTab: 'models',
      modelSchema: '',
      modelKind: '',
      modelFresh: '',
      catLayer: '',
      catType: '',
      catHealth: '',
      opsSubTab: 'cluster',
      sqlTabs: [],
      activeSqlTab: 0,
      lastQueryResult: null,
      explainResult: null,
      explainView: 'tree',
      sqlSortCol: -1,
      sqlSortAsc: true,
      sqlResultFilter: '',
      queryHistory: [],
      autoRefreshSec: 0,
      autoRefreshTimer: null,
      cmdItems: [],
      cmdActive: 0,
      activeSnippet: 0,
    };

    const tabLabels = {
      overview: 'Overview',
      dag: 'DAG',
      jobs: 'Jobs',
      models: 'Models',
      sql: 'SQL Explorer',
      memory: 'Memory & Context',
      tenants: 'Tenants',
      operations: 'Operations',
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
      if (['fresh', 'ok', 'healthy', 'succeeded', 'pass', 'available', 'active'].includes(s)) return 'good';
      if (['running', 'queued', 'pending'].includes(s)) return 'info';
      if (['skipped', 'paused', 'disabled'].includes(s)) return 'warn';
      if (['stale', 'failed', 'timed_out', 'unhealthy', 'degraded', 'error'].includes(s)) return 'bad';
      return '';
    }

    function statusPill(status) {
      const pill = el('span', null, 'pill ' + statusTone(status));
      pill.append(el('span', null, 'dot'), el('span', status));
      return pill;
    }

    function fmtDuration(ms) {
      if (ms == null || Number.isNaN(Number(ms))) return '-';
      const v = Number(ms);
      if (v < 1000) return numFmt.format(v) + ' ms';
      if (v < 60000) return numFmt.format(v / 1000) + ' s';
      return Math.floor(v / 60000) + 'm ' + Math.round((v % 60000) / 1000) + 's';
    }

    function relTime(iso) {
      if (!iso) return '-';
      const diff = (Date.now() - new Date(iso).getTime()) / 1000;
      if (Number.isNaN(diff)) return '-';
      if (diff < 60) return Math.max(0, Math.round(diff)) + 's ago';
      if (diff < 3600) return Math.round(diff / 60) + 'm ago';
      if (diff < 86400) return Math.round(diff / 3600) + 'h ago';
      return Math.round(diff / 86400) + 'd ago';
    }

    function shortClock(iso) {
      if (!iso) return '';
      const d = new Date(iso);
      return Number.isNaN(d.getTime()) ? '' : d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    }

    function jobNamespace(id) {
      const idx = String(id || '').indexOf('/');
      return idx > 0 ? id.slice(0, idx) : 'core';
    }

    function table(target, columns, rows, empty, onRowClick, opts = {}) {
      if (!rows.length) { message(target, empty); return; }
      const wrap = el('div', null, 'surface-card table-wrap');
      const tbl = el('table');
      const hr = tbl.createTHead().insertRow();
      columns.forEach((col, ci) => {
        const th = el('th', col);
        th.scope = 'col';
        if (opts.onSort) {
          th.className = 'sortable';
          if (opts.sortCol === ci) th.textContent = col + (opts.sortAsc ? ' ^' : ' v');
          th.addEventListener('click', () => opts.onSort(ci));
        }
        hr.append(th);
      });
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
          else if (val == null) td.append(el('span', 'NULL', 'null-badge'));
          else td.textContent = String(val);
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

    function openJobDetail(jobId, runId = null, subTab = 'grid') {
      state.selectedJobId = jobId;
      state.selectedRunId = runId;
      state.jobSubTab = subTab;
      if (state.activeTab !== 'jobs') selectTab(byId('tab-jobs'), false);
      updateBreadcrumb();
      loaders.jobs();
    }

    function showRunDrawer(run) {
      if (state.jobs.some(j => j.id === run.jobID)) {
        openJobDetail(run.jobID, run.runID, 'grid');
        return;
      }
      const box = el('div');
      box.append(buildLogViewer(run));
      openDrawer('Run: ' + run.jobID, box);
    }

    function updateBreadcrumb() {
      const parts = ['Arisoo', tabLabels[state.activeTab] || state.activeTab];
      if (state.activeTab === 'jobs' && state.selectedJobId) parts.push(state.selectedJobId);
      if (state.activeTab === 'dag' && state.dagSelected) parts.push(state.dagSelected);
      else if (state.activeTab === 'dag' && state.dagSelectedDomain) parts.push(state.dagSelectedDomain);
      byId('breadcrumb').textContent = parts.join(' / ');
    }

    function updateNavBadges() {
      const jobsTab = byId('tab-jobs');
      const modelsTab = byId('tab-models');
      const latestByJob = new Map();
      for (const r of state.runs) {
        if (!latestByJob.has(r.jobID)) latestByJob.set(r.jobID, r);
      }
      const failedJobs = [...latestByJob.values()].filter(r => r.status === 'failed' || r.status === 'timed_out').length;
      if (failedJobs > 0) {
        jobsTab.setAttribute('data-badge', String(failedJobs));
        jobsTab.setAttribute('data-badge-tone', 'bad');
      } else if (state.jobs.length > 0) {
        jobsTab.setAttribute('data-badge', String(state.jobs.length));
        jobsTab.removeAttribute('data-badge-tone');
      }
      const stale = state.freshness.filter(f => f.isStale).length;
      if (stale > 0) {
        modelsTab.setAttribute('data-badge', stale + '!');
        modelsTab.setAttribute('data-badge-tone', 'warn');
      } else if (state.models.length > 0 || state.health?.models_count) {
        modelsTab.setAttribute('data-badge', String(state.models.length || state.health.models_count));
        modelsTab.removeAttribute('data-badge-tone');
      }
    }

    // Theme & Sidebar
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
    byId('theme-toggle').addEventListener('click', () => { themeIdx = (themeIdx + 1) % themes.length; applyTheme(); });

    const shell = byId('app-shell');
    function applyRail(collapsed) {
      shell.classList.toggle('rail-collapsed', collapsed);
      localStorage.setItem('arisoo-rail', collapsed ? '1' : '0');
    }
    applyRail(localStorage.getItem('arisoo-rail') === '1');
    byId('rail-toggle').addEventListener('click', () => applyRail(!shell.classList.contains('rail-collapsed')));

    function setAutoRefresh(sec) {
      state.autoRefreshSec = sec;
      clearInterval(state.autoRefreshTimer);
      state.autoRefreshTimer = null;
      byId('auto-refresh').value = String(sec);
      if (sec > 0) {
        state.autoRefreshTimer = setInterval(() => {
          if (document.visibilityState !== 'visible') return;
          if (!byId('cmd-backdrop').hidden || !byId('drawer-backdrop').hidden) return;
          if (state.activeTab === 'sql') return;
          loaders[state.activeTab]?.();
        }, sec * 1000);
      }
    }
    byId('auto-refresh').addEventListener('change', ev => setAutoRefresh(Number(ev.target.value) || 0));

    function durationSpark(runsList, maxBars, onPick) {
      const slice = runsList.slice(0, maxBars).reverse();
      const maxDur = Math.max(100, ...slice.map(r => Number(r.durationMs || 0)));
      const strip = el('div', null, 'spark');
      for (const r of slice) {
        const bar = el('i', null, r.status);
        const h = Math.max(4, Math.min(22, Math.round(4 + (Math.sqrt(Math.max(0, Number(r.durationMs || 0))) / Math.sqrt(maxDur)) * 18)));
        bar.style.height = h + 'px';
        bar.title = r.status + ' | ' + fmtDuration(r.durationMs) + ' | ' + new Date(r.startedAt).toLocaleString();
        if (onPick) {
          bar.style.cursor = 'pointer';
          bar.addEventListener('click', ev => { ev.stopPropagation(); onPick(r); });
        }
        strip.append(bar);
      }
      return strip;
    }

    // Overview
    function filteredWindowRuns() {
      const runs = state.runs || [];
      if (state.overviewWindow === 'all') return runs;
      const cutoff = Date.now() - Number(state.overviewWindow) * 3600 * 1000;
      return runs.filter(r => r.startedAt && new Date(r.startedAt).getTime() >= cutoff);
    }

    function renderHealthStrip() {
      const h = state.health || {};
      const ok = (h.status || 'ok') === 'ok';
      const activeJobs = state.jobs.length ? state.jobs.filter(j => j.enabled !== false).length : (h.jobs_count ?? '-');
      const tiles = [
        ['Control Plane', ok ? 'Healthy' : (h.status || 'Offline'), ok ? 'ok' : 'bad'],
        ['Catalog Engine', (h.storage_engine || 'ducklake') + ' / ' + (h.catalog_alias || 'lake'), 'ok'],
        ['Scheduler', activeJobs + ' active jobs', 'running'],
        ['Free Memory', h.available_memory_mb ? numFmt.format(h.available_memory_mb) + ' MB' : '-', (h.available_memory_mb || 9999) > 2048 ? 'ok' : 'warn'],
      ];
      byId('health-strip').replaceChildren(...tiles.map(([name, val, tone]) => {
        const t = el('div', null, 'health-tile surface-card');
        const meta = el('div');
        meta.append(el('span', name, 'ht-name'), el('span', val, 'ht-val'));
        t.append(meta, statusPill(tone));
        return t;
      }));
    }

    function renderKPIsAndBar() {
      const h = state.health || {};
      const runs = filteredWindowRuns();
      const succeeded = runs.filter(r => r.status === 'succeeded').length;
      const running = runs.filter(r => r.status === 'running').length;
      const failed = runs.filter(r => r.status === 'failed' || r.status === 'timed_out').length;
      const skipped = runs.filter(r => r.status === 'skipped').length;
      const total = Math.max(1, succeeded + running + failed + skipped);
      const terminal = succeeded + failed;
      const rate = terminal ? Math.round((succeeded / terminal) * 100) + '%' : '-';
      const durs = runs.map(r => r.durationMs).filter(v => v != null);
      const avgDur = durs.length ? durs.reduce((a, b) => a + b, 0) / durs.length : null;
      const stale = state.freshness.filter(f => f.isStale).length;

      const cards = [
        ['Success Rate', rate, succeeded + '/' + terminal + ' terminal runs', () => { state.runsStatusFilter = 'succeeded'; renderOverviewRuns(); }],
        ['Failed Runs', String(failed), failed ? 'Click to filter failures' : 'No failures', () => { state.runsStatusFilter = failed ? 'failed' : ''; renderOverviewRuns(); }],
        ['SQL Models', String(h.models_count ?? state.models.length), (h.jobs_count ?? state.jobs.length) + ' schedules', () => selectTab(byId('tab-models'))],
        ['Freshness SLAs', (state.freshness.length - stale) + '/' + state.freshness.length, stale ? stale + ' stale' : 'All fresh', () => { state.freshnessStaleOnly = stale > 0; syncStaleToggle(); renderFreshness(); }],
        ['Avg Duration', fmtDuration(avgDur), runs.length + ' attempts', () => { if (state.jobs[0]) openJobDetail(state.jobs[0].id, null, 'gantt'); }],
      ];
      byId('kpi-grid').replaceChildren(...cards.map(([label, val, sub, onClick]) => {
        const b = el('button', null, 'kpi surface-card');
        b.type = 'button';
        b.append(el('span', label, 'kpi-label'), el('span', val, 'kpi-val'), el('span', sub, 'kpi-sub'));
        b.addEventListener('click', onClick);
        return b;
      }));

      const segCard = byId('seg-card');
      const head = el('div', null, 'seg-head');
      head.append(el('strong', 'Execution Summary'), el('span', runs.length + ' runs, avg ' + fmtDuration(avgDur), 'subtle'));
      const bar = el('div', null, 'seg-bar');
      const addSeg = (cls, count) => { if (!count) return; const s = el('span', null, cls); s.style.width = ((count / total) * 100).toFixed(2) + '%'; bar.append(s); };
      addSeg('seg-ok', succeeded); addSeg('seg-run', running); addSeg('seg-bad', failed); addSeg('seg-skip', skipped);
      const legend = el('div', null, 'seg-legend');
      const addLeg = (color, label, count) => { const sp = el('span'); const sw = el('i'); sw.style.background = color; sp.append(sw, label + ': ' + count); legend.append(sp); };
      addLeg('var(--good-dot)', 'Succeeded', succeeded);
      addLeg('var(--info-dot)', 'Running', running);
      addLeg('var(--bad-dot)', 'Failed', failed);
      addLeg('var(--skip-dot)', 'Skipped', skipped);
      segCard.replaceChildren(head, bar, legend);

      const banner = byId('attention-banner');
      if (failed > 0 || stale > 0) {
        banner.hidden = false;
        banner.className = failed > 0 ? 'alert-banner' : 'alert-banner warn';
        const left = el('div');
        const parts = [];
        if (failed > 0) parts.push(failed + ' failed run' + (failed === 1 ? '' : 's'));
        if (stale > 0) parts.push(stale + ' stale SLA' + (stale === 1 ? '' : 's'));
        left.append(el('div', 'Needs Attention: ' + parts.join(', '), 'alert-title'));
        left.append(el('div', 'Open the latest failed log or apply stale models.', 'subtle'));
        const right = el('div', null, 'toolbar');
        if (failed > 0) {
          const btn = el('button', 'Inspect Failure', 'btn danger sm');
          btn.type = 'button';
          btn.addEventListener('click', () => {
            const bad = runs.find(r => r.status === 'failed' || r.status === 'timed_out');
            if (bad) openJobDetail(bad.jobID, bad.runID, 'logs');
          });
          right.append(btn);
        }
        if (stale > 0) {
          const btn = el('button', 'Show Stale SLAs', 'btn sm');
          btn.type = 'button';
          btn.addEventListener('click', () => { state.freshnessStaleOnly = true; syncStaleToggle(); renderFreshness(); });
          right.append(btn);
        }
        banner.replaceChildren(left, right);
      } else {
        banner.hidden = true;
      }
    }

    function renderActivity() {
      const target = byId('activity-grid');
      const byJob = new Map();
      for (const run of filteredWindowRuns()) {
        if (!byJob.has(run.jobID)) byJob.set(run.jobID, []);
        const arr = byJob.get(run.jobID);
        if (arr.length < 18) arr.push(run);
      }
      const entries = [...byJob.entries()].sort((a, b) => {
        const aBad = a[1][0]?.status === 'failed' ? 0 : 1;
        const bBad = b[1][0]?.status === 'failed' ? 0 : 1;
        return aBad - bBad || a[0].localeCompare(b[0]);
      }).slice(0, 14);
      if (!entries.length) { message(target, 'No job activity in this window.'); return; }
      target.replaceChildren(...entries.map(([jobID, list]) => {
        const row = el('div', null, 'act-row');
        const nameBtn = el('button', jobID, 'act-name mono');
        nameBtn.type = 'button';
        nameBtn.addEventListener('click', () => openJobDetail(jobID, list[0]?.runID, 'grid'));
        row.append(nameBtn, durationSpark(list, 18, r => openJobDetail(jobID, r.runID, 'grid')), statusPill(list[0].status));
        return row;
      }));
    }

    function syncStaleToggle() {
      const btn = byId('freshness-stale-only');
      btn.setAttribute('aria-pressed', String(state.freshnessStaleOnly));
      btn.className = state.freshnessStaleOnly ? 'btn primary sm' : 'btn ghost sm';
    }

    function renderFreshness() {
      const needle = (byId('freshness-search').value || '').toLowerCase();
      const items = state.freshness
        .filter(f => (!state.freshnessStaleOnly || f.isStale) && (!needle || f.model.toLowerCase().includes(needle)))
        .sort((a, b) => (b.isStale ? 1 : 0) - (a.isStale ? 1 : 0) || (b.ageMinutes || 0) - (a.ageMinutes || 0));
      if (!items.length) { message(byId('freshness'), 'No matching freshness SLAs.'); return; }
      byId('freshness').replaceChildren(...items.slice(0, 18).map(v => {
        const c = el('article', null, 'card surface-card');
        const top = el('div', null, 'card-top');
        top.append(el('strong', v.model, 'mono'), statusPill(v.isStale ? 'stale' : 'fresh'));
        const age = v.ageMinutes == null ? 'No timestamp' : numFmt.format(v.ageMinutes) + ' min old';
        const limit = v.maxAgeMinutes == null ? '' : ' / SLA ' + v.maxAgeMinutes + 'm';
        c.append(top, el('div', age + limit, 'muted'));
        if (v.isStale) {
          const foot = el('div', null, 'toolbar');
          foot.style.marginTop = '.45rem';
          const applyBtn = el('button', 'Apply Model', 'btn soft sm');
          applyBtn.type = 'button';
          applyBtn.addEventListener('click', async () => {
            applyBtn.disabled = true;
            try {
              const out = await api('models/apply', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ only: [v.model] }) });
              toast(v.model + ': ' + (out[0]?.status || 'ok'));
              loaders.overview();
            } catch (e) { toast(e.message, true); }
            finally { applyBtn.disabled = false; }
          });
          foot.append(applyBtn);
          c.append(foot);
        }
        return c;
      }));
    }

    function renderOverviewRuns() {
      const chips = byId('runs-status-chips');
      chips.replaceChildren(...[['', 'All'], ['failed', 'Failed'], ['running', 'Running'], ['succeeded', 'Succeeded']].map(([val, lbl]) => {
        const b = el('button', lbl, state.runsStatusFilter === val ? 'chip active' : 'chip');
        b.type = 'button';
        b.addEventListener('click', () => { state.runsStatusFilter = val; renderOverviewRuns(); });
        return b;
      }));
      const list = filteredWindowRuns().filter(r => {
        if (!state.runsStatusFilter) return true;
        if (state.runsStatusFilter === 'failed') return r.status === 'failed' || r.status === 'timed_out';
        return r.status === state.runsStatusFilter;
      });
      table(byId('runs'), ['Job', 'Status', 'Pool', 'Started', 'Duration'],
        list.slice(0, 40).map(run => [
          el('span', run.jobID, 'mono'),
          statusPill(run.status),
          el('span', run.pool, 'pill'),
          relTime(run.startedAt),
          fmtDuration(run.durationMs)
        ]), 'No matching runs.', idx => showRunDrawer(list[idx]));
    }

    byId('freshness-search').addEventListener('input', renderFreshness);
    byId('freshness-stale-only').addEventListener('click', () => { state.freshnessStaleOnly = !state.freshnessStaleOnly; syncStaleToggle(); renderFreshness(); });
    for (const btn of byId('overview-window').querySelectorAll('button')) {
      btn.addEventListener('click', () => {
        state.overviewWindow = btn.dataset.window;
        for (const b of byId('overview-window').querySelectorAll('button')) b.classList.toggle('active', b === btn);
        renderKPIsAndBar(); renderActivity(); renderOverviewRuns();
      });
    }

    // Structured Log Viewer
    function classifyLine(line) {
      if (/\b(ERROR|TRACEBACK|EXCEPTION|FATAL|FAILED|TIMEOUT|PANIC)\b/i.test(line)) return 'ERR';
      if (/\b(WARN|WARNING|RETRY|DEPRECATED)\b/i.test(line)) return 'WRN';
      return 'INF';
    }
    function formatLogText(raw) {
      if (!raw) return '';
      if (!state.logPrettyJson) return raw;
      const trimmed = String(raw).trim();
      if ((trimmed.startsWith('{') && trimmed.endsWith('}')) || (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
        try { return JSON.stringify(JSON.parse(trimmed), null, 2); } catch (_) { return raw; }
      }
      return raw;
    }
    function buildLogViewer(run) {
      const wrap = el('div', null, 'log-viewer');
      const bar = el('div', null, 'log-toolbar');
      const filters = el('div', null, 'toolbar');
      for (const [k, lbl] of [['all', 'All'], ['err', 'Errors'], ['stdout', 'Stdout'], ['stderr', 'Stderr']]) {
        const b = el('button', lbl, state.logFilter === k ? 'chip active' : 'chip');
        b.type = 'button';
        b.addEventListener('click', () => { state.logFilter = k; renderJobView(); });
        filters.append(b);
      }
      const search = el('input');
      search.type = 'search'; search.placeholder = 'Filter log lines...'; search.value = state.logSearch;
      search.addEventListener('input', () => { state.logSearch = search.value; renderLogGroups(); });
      const tools = el('div', null, 'toolbar');
      const prettyBtn = el('button', state.logPrettyJson ? 'Pretty JSON' : 'Raw', 'btn ghost sm');
      prettyBtn.type = 'button';
      prettyBtn.addEventListener('click', () => { state.logPrettyJson = !state.logPrettyJson; renderJobView(); });
      const combined = [
        run.summary ? '=== SUMMARY ===\n' + run.summary : '',
        run.errorDetail ? '=== ERROR ===\n' + run.errorDetail : '',
        run.stdoutTail ? '=== STDOUT ===\n' + run.stdoutTail : '',
        run.stderrTail ? '=== STDERR ===\n' + run.stderrTail : '',
      ].filter(Boolean).join('\n\n');
      const copyBtn = el('button', 'Copy', 'btn ghost sm');
      copyBtn.type = 'button';
      copyBtn.addEventListener('click', async () => { await navigator.clipboard.writeText(combined || '(empty)'); toast('Copied log'); });
      const dlBtn = el('button', 'Download .log', 'btn ghost sm');
      dlBtn.type = 'button';
      dlBtn.addEventListener('click', () => {
        const url = URL.createObjectURL(new Blob([combined || '(empty)'], { type: 'text/plain' }));
        const a = el('a'); a.href = url; a.download = run.jobID.replace(/\//g, '_') + '-' + run.runID.slice(0, 8) + '.log';
        a.click(); URL.revokeObjectURL(url);
      });
      tools.append(prettyBtn, copyBtn, dlBtn);
      bar.append(filters, search, tools);
      wrap.append(bar);
      const groupsWrap = el('div');
      wrap.append(groupsWrap);
      function renderLogGroups() {
        const needle = (state.logSearch || '').toLowerCase();
        const sections = [
          ['summary', 'Execution Summary', formatLogText(run.summary), false],
          ['err', 'Error Detail', formatLogText(run.errorDetail), true],
          ['stdout', 'Stdout Tail', formatLogText(run.stdoutTail), false],
          ['stderr', 'Stderr Tail', formatLogText(run.stderrTail), true],
        ].filter(([key, , text]) => {
          if (!text) return false;
          if (state.logFilter === 'stdout' && key !== 'stdout' && key !== 'summary') return false;
          if (state.logFilter === 'stderr' && key !== 'stderr' && key !== 'err') return false;
          if (state.logFilter === 'err' && key !== 'err' && key !== 'stderr' && !/ERROR|WARN|EXCEPTION/i.test(text)) return false;
          return true;
        });
        if (!sections.length) {
          const p = el('p', 'No captured log lines match this filter.', 'muted');
          p.style.padding = '.85rem 1rem';
          groupsWrap.replaceChildren(p);
          return;
        }
        groupsWrap.replaceChildren(...sections.map(([key, title, text, defaultErr]) => {
          const det = el('details', null, 'log-group');
          det.open = true;
          const shown = String(text).split('\n')
            .map((line, i) => ({ line, num: i + 1, lvl: defaultErr ? (classifyLine(line) === 'INF' ? 'ERR' : classifyLine(line)) : classifyLine(line) }))
            .filter(item => (!needle || item.line.toLowerCase().includes(needle)) && (state.logFilter !== 'err' || item.lvl !== 'INF'));
          const sum = el('summary');
          sum.append(el('span', title), el('span', shown.length + ' lines', 'pill'));
          det.append(sum);
          const body = el('div', null, 'log-body');
          for (const item of shown) {
            const row = el('div', null, 'log-line');
            row.append(el('span', item.num, 'log-ln'), el('span', item.lvl, 'log-lvl ' + item.lvl), el('span', item.line, 'log-txt'));
            body.append(row);
          }
          det.append(body);
          return det;
        }));
      }
      renderLogGroups();
      return wrap;
    }

    // Gantt Timeline
    function buildGantt(runsList, labelFn) {
      const box = el('div', null, 'gantt-wrap surface-card');
      const items = runsList.filter(r => r.startedAt).slice(0, 32);
      if (!items.length) { message(box, 'No timed runs available for Gantt chart.'); return box; }
      const starts = items.map(r => new Date(r.startedAt).getTime());
      const ends = items.map(r => {
        const s = new Date(r.startedAt).getTime();
        return r.finishedAt ? Math.max(s + 50, new Date(r.finishedAt).getTime()) : s + Math.max(50, Number(r.durationMs || 500));
      });
      const minT = Math.min(...starts), maxT = Math.max(...ends, minT + 1000), span = maxT - minT;
      const axis = el('div', null, 'gantt-axis');
      axis.append(el('span', new Date(minT).toLocaleTimeString()), el('span', new Date(minT + span / 2).toLocaleTimeString()), el('span', new Date(maxT).toLocaleTimeString()));
      box.append(axis);
      items.forEach((r, idx) => {
        const row = el('div', null, 'gantt-row');
        const track = el('div', null, 'gantt-track');
        const bar = el('div', null, 'gantt-bar ' + r.status);
        const leftPct = ((starts[idx] - minT) / span) * 100;
        bar.style.left = leftPct.toFixed(2) + '%';
        bar.style.width = Math.min(100 - leftPct, Math.max(1.2, ((ends[idx] - starts[idx]) / span) * 100)).toFixed(2) + '%';
        track.append(bar);
        row.append(el('div', labelFn(r), 'gantt-label mono'), track, el('span', fmtDuration(r.durationMs), 'gantt-dur'));
        row.addEventListener('click', () => { state.selectedJobId = r.jobID; state.selectedRunId = r.runID; state.jobSubTab = 'logs'; renderJobView(); });
        box.append(row);
      });
      return box;
    }

    // Pipeline / Task Graph SVG helper
    function buildTaskGraphSVG(tasks) {
      const box = el('div', null, 'surface-card');
      box.style.padding = '.85rem';
      box.style.overflow = 'auto';
      if (!tasks.length) { message(box, 'No tasks defined in this DAG.'); return box; }
      const nodes = new Map();
      for (const t of tasks) nodes.set(t.id, Object.assign({}, t, { depth: 0, pending: 0, next: [], prev: [] }));
      for (const n of nodes.values()) {
        for (const dep of n.dependsOn || []) {
          const p = nodes.get(dep);
          if (p) { p.next.push(n); n.prev.push(p); n.pending++; }
        }
      }
      const q = [...nodes.values()].filter(n => n.pending === 0);
      for (let i = 0; i < q.length; i++) {
        for (const nxt of q[i].next) {
          nxt.depth = Math.max(nxt.depth, q[i].depth + 1);
          if (--nxt.pending === 0) q.push(nxt);
        }
      }
      const cols = [];
      for (const n of nodes.values()) {
        const r = cols[n.depth] || 0; cols[n.depth] = r + 1;
        n.x = 20 + n.depth * 260; n.y = 24 + r * 68;
      }
      const w = Math.max(540, cols.length * 260 + 40), h = Math.max(180, Math.max(...cols, 1) * 68 + 40);
      const svg = svgEl('svg', { width: w, height: h });
      for (const a of nodes.values()) {
        for (const b of a.next) {
          const x1 = a.x + 216, y1 = a.y + 24, x2 = b.x, y2 = b.y + 24, mx = (x1 + x2) / 2;
          svg.append(svgEl('path', { d: 'M ' + x1 + ' ' + y1 + ' C ' + mx + ' ' + y1 + ' ' + mx + ' ' + y2 + ' ' + x2 + ' ' + y2, class: 'edge-pipe' }));
        }
      }
      for (const n of nodes.values()) {
        const g = svgEl('g', { class: 'g-node', transform: 'translate(' + n.x + ' ' + n.y + ')' });
        g.append(svgEl('rect', { class: 'bg', width: 216, height: 48, rx: 10 }));
        const dot = svgEl('circle', { cx: 14, cy: 24, r: 4, fill: n.enabled !== false ? 'var(--good-dot)' : 'var(--warn-dot)' });
        const ttl = svgEl('text', { class: 'title', x: 26, y: 21 });
        ttl.textContent = n.id.length > 26 ? n.id.slice(0, 25) + '...' : n.id;
        const meta = svgEl('text', { class: 'meta', x: 26, y: 36 });
        meta.textContent = n.kind + ' / ' + n.pool;
        g.append(dot, ttl, meta);
        svg.append(g);
      }
      box.append(svg);
      return box;
    }

    // Jobs List & Detail
    function renderJobView() {
      const listView = byId('jobs-list-view');
      const detailView = byId('jobs-detail-view');
      if (state.selectedJobId) {
        const job = state.jobs.find(j => j.id === state.selectedJobId);
        if (job) { listView.hidden = true; detailView.hidden = false; renderJobDetail(job, detailView); updateBreadcrumb(); return; }
        state.selectedJobId = null;
      }
      listView.hidden = false; detailView.hidden = true;
      updateBreadcrumb();
      renderJobsList();
    }

    function renderJobsList() {
      const needle = (byId('job-search').value || '').toLowerCase();
      const pool = byId('job-pool-filter').value;
      const runsByJob = new Map();
      for (const r of state.runs) {
        if (!runsByJob.has(r.jobID)) runsByJob.set(r.jobID, []);
        runsByJob.get(r.jobID).push(r);
      }
      const namespaces = [...new Set(state.jobs.map(j => jobNamespace(j.id)))].sort();
      byId('job-ns-chips').replaceChildren(...[''].concat(namespaces).map(ns => {
        const b = el('button', ns || 'All domains', state.jobNamespace === ns ? 'chip active' : 'chip');
        b.type = 'button';
        b.addEventListener('click', () => { state.jobNamespace = ns; renderJobsList(); });
        return b;
      }));
      const filtered = state.jobs.filter(j => {
        if (pool && j.pool !== pool) return false;
        if (state.jobNamespace && jobNamespace(j.id) !== state.jobNamespace) return false;
        const last = (runsByJob.get(j.id) || [])[0];
        if (state.jobStatusFilter === 'active' && j.enabled === false) return false;
        if (state.jobStatusFilter === 'paused' && j.enabled !== false) return false;
        if (state.jobStatusFilter === 'failed' && !(last && (last.status === 'failed' || last.status === 'timed_out'))) return false;
        if (state.jobStatusFilter === 'running' && !(last && last.status === 'running')) return false;
        return !needle || j.id.toLowerCase().includes(needle) || (j.kind || '').includes(needle);
      });
      const makeToggle = job => {
        const sw = el('button', null, 'switch' + (job.enabled !== false ? ' on' : ''));
        sw.type = 'button';
        sw.title = job.enabled !== false ? 'Pause scheduled runs for this job' : 'Resume scheduled runs for this job';
        sw.append(el('span', null, 'knob'), el('span', job.enabled !== false ? 'Active' : 'Paused'));
        sw.addEventListener('click', async ev => {
          ev.stopPropagation(); sw.disabled = true;
          try {
            const updated = await api('jobs/' + encodeURIComponent(job.id) + '/toggle', {
              method: 'POST', headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({ enabled: job.enabled === false })
            });
            job.enabled = updated.enabled;
            toast(job.id + (updated.enabled ? ' resumed' : ' paused'));
            renderJobView();
          } catch (e) { toast(e.message, true); }
          finally { sw.disabled = false; }
        });
        return sw;
      };
      const makeActions = job => {
        const actions = el('div', null, 'toolbar');
        const runBtn = el('button', 'Trigger', 'btn primary sm');
        runBtn.type = 'button'; runBtn.disabled = job.enabled === false;
        runBtn.title = 'Run this job immediately';
        runBtn.addEventListener('click', async ev => {
          ev.stopPropagation(); runBtn.disabled = true;
          try {
            const run = await api('jobs/' + encodeURIComponent(job.id) + '/trigger', { method: 'POST' });
            toast(job.id + ': ' + run.status);
            await loaders.jobs();
          } catch (e) { toast(e.message, true); }
          finally { runBtn.disabled = false; }
        });
        const paramBtn = el('button', 'Params', 'btn ghost sm');
        paramBtn.type = 'button'; paramBtn.title = 'Run with JSON parameter overrides';
        paramBtn.addEventListener('click', ev => { ev.stopPropagation(); openParamsDrawer(job); });
        actions.append(runBtn, paramBtn);
        return actions;
      };
      if (state.jobDensity === 'card') {
        const grid = el('div', null, 'cards');
        for (const job of filtered) {
          const hist = runsByJob.get(job.id) || [];
          const c = el('article', null, 'card surface-card');
          c.style.cursor = 'pointer';
          c.addEventListener('click', () => openJobDetail(job.id, hist[0]?.runID, 'grid'));
          const top = el('div', null, 'card-top');
          top.append(el('strong', job.id, 'mono'), makeToggle(job));
          const meta = el('div', null, 'chip-list');
          meta.append(el('span', job.kind, 'chip'), el('span', job.pool, 'chip'));
          if (job.schedule) meta.append(el('span', job.schedule, 'chip'));
          const bot = el('div', null, 'card-top');
          bot.style.marginTop = '.45rem';
          bot.append(durationSpark(hist, 10, r => openJobDetail(job.id, r.runID, 'grid')), makeActions(job));
          c.append(top, meta, el('div', 'Last run: ' + relTime(hist[0]?.startedAt), 'subtle'), bot);
          grid.append(c);
        }
        byId('job-list').replaceChildren(filtered.length ? grid : el('p', 'No matching jobs.', 'muted'));
        return;
      }
      table(byId('job-list'),
        ['Job', 'Kind', 'Schedule', 'Pool', 'Duration', 'Last Run', 'State', 'Actions'],
        filtered.map(job => {
          const hist = runsByJob.get(job.id) || [];
          return [
            el('span', job.id, 'mono'),
            el('span', job.kind, 'pill'),
            job.schedule || 'Manual',
            el('span', job.pool, 'pill'),
            durationSpark(hist, 10, r => openJobDetail(job.id, r.runID, 'grid')),
            relTime(hist[0]?.startedAt),
            makeToggle(job),
            makeActions(job),
          ];
        }), 'No matching jobs.',
        idx => { const job = filtered[idx]; const hist = runsByJob.get(job.id) || []; openJobDetail(job.id, hist[0]?.runID, 'grid'); });
    }

    function openParamsDrawer(job) {
      const form = el('form');
      const lbl = el('label', 'JSON parameter overrides', 'field');
      const input = el('textarea'); input.rows = 6; input.value = JSON.stringify(job.params || {}, null, 2);
      lbl.append(input);
      const submit = el('button', 'Trigger with Params', 'btn primary');
      submit.type = 'submit'; submit.style.marginTop = '.65rem';
      form.append(lbl, submit);
      form.addEventListener('submit', async ev => {
        ev.preventDefault();
        try {
          const params = JSON.parse(input.value || '{}');
          closeDrawer();
          const run = await api('jobs/' + encodeURIComponent(job.id) + '/trigger', {
            method: 'POST', headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ params })
          });
          toast(job.id + ': ' + run.status);
          openJobDetail(job.id, run.runID, 'logs');
        } catch (e) { toast(e.message, true); }
      });
      openDrawer('Trigger: ' + job.id, form);
    }

    function renderJobDetail(job, container) {
      const jobRuns = state.runs.filter(r => r.jobID === job.id);
      const selectedRun = jobRuns.find(r => r.runID === state.selectedRunId) || jobRuns[0] || null;
      if (selectedRun && state.selectedRunId !== selectedRun.runID) state.selectedRunId = selectedRun.runID;
      const dagId = jobNamespace(job.id);
      const dagObj = state.dags.find(d => d.id === dagId) || { id: dagId, tasks: [{ id: job.id, kind: job.kind, pool: job.pool, dependsOn: job.dependsOn || [], enabled: job.enabled }] };

      const head = el('div', null, 'job-detail-head surface-card');
      const topRow = el('div', null, 'toolbar');
      const back = el('button', 'Back to Jobs', 'btn ghost sm');
      back.type = 'button';
      back.addEventListener('click', () => { state.selectedJobId = null; renderJobView(); });
      const title = el('h2', job.id, 'mono'); title.style.marginRight = 'auto';
      const sw = el('button', null, 'switch' + (job.enabled !== false ? ' on' : ''));
      sw.type = 'button';
      sw.append(el('span', null, 'knob'), el('span', job.enabled !== false ? 'Active' : 'Paused'));
      sw.addEventListener('click', async () => {
        try {
          const updated = await api('jobs/' + encodeURIComponent(job.id) + '/toggle', {
            method: 'POST', headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ enabled: job.enabled === false })
          });
          job.enabled = updated.enabled;
          renderJobView();
        } catch (e) { toast(e.message, true); }
      });
      const trig = el('button', 'Trigger Run', 'btn primary sm');
      trig.type = 'button'; trig.disabled = job.enabled === false;
      trig.addEventListener('click', async () => {
        trig.disabled = true;
        try {
          const run = await api('jobs/' + encodeURIComponent(job.id) + '/trigger', { method: 'POST' });
          toast(job.id + ': ' + run.status);
          state.selectedRunId = run.runID;
          await loaders.jobs();
        } catch (e) { toast(e.message, true); }
        finally { trig.disabled = false; }
      });
      const paramsBtn = el('button', 'With Params', 'btn sm');
      paramsBtn.type = 'button';
      paramsBtn.addEventListener('click', () => openParamsDrawer(job));
      topRow.append(back, title, sw, paramsBtn, trig);

      const metaRow = el('div', null, 'toolbar');
      const chips = el('div', null, 'chip-list'); chips.style.margin = '0';
      chips.append(el('span', job.kind, 'pill'), el('span', 'pool: ' + job.pool, 'pill'));
      chips.append(el('span', job.schedule ? job.schedule + ' ' + (job.timezone || '') : 'manual', 'pill info'));
      chips.append(el('span', 'timeout: ' + job.timeoutSeconds + 's', 'pill'));
      if (selectedRun) chips.append(statusPill(selectedRun.status));

      const subtabs = el('div', null, 'subtabs'); subtabs.style.marginLeft = 'auto';
      for (const [key, lbl] of [['grid', 'Grid'], ['graph', 'Graph'], ['gantt', 'Gantt'], ['logs', 'Logs'], ['xcom', 'XCom'], ['code', 'Config & Swift']]) {
        const b = el('button', lbl, state.jobSubTab === key ? 'active' : '');
        b.type = 'button';
        b.addEventListener('click', () => { state.jobSubTab = key; renderJobView(); });
        subtabs.append(b);
      }
      metaRow.append(chips, subtabs);
      head.append(topRow, metaRow);

      const body = el('div');
      if (state.jobSubTab === 'grid') {
        const split = el('div', null, 'split-view');
        const gridCard = el('div', null, 'grid-runs surface-card');
        gridCard.append(el('h3', 'Run History Grid (' + jobRuns.length + ')'));
        if (!jobRuns.length) message(gridCard, 'No runs recorded for this job yet.');
        else {
          const ordered = jobRuns.slice(0, 24).reverse();
          const maxDur = Math.max(100, ...ordered.map(r => Number(r.durationMs || 0)));
          const strip = el('div', null, 'grid-strip');
          for (const r of ordered) {
            const col = el('button', null, 'grid-col' + (selectedRun && r.runID === selectedRun.runID ? ' selected' : ''));
            col.type = 'button';
            col.title = r.status + ' | ' + fmtDuration(r.durationMs) + ' | ' + new Date(r.startedAt).toLocaleString();
            const bar = el('div', null, 'dur-bar ' + r.status);
            bar.style.height = Math.max(8, Math.round(8 + (Math.sqrt(Math.max(0, Number(r.durationMs || 0))) / Math.sqrt(maxDur)) * 68)) + 'px';
            col.append(bar, el('div', null, 'state-tile ' + r.status), el('span', shortClock(r.startedAt), 'grid-ts'));
            col.addEventListener('click', () => { state.selectedRunId = r.runID; renderJobView(); });
            strip.append(col);
          }
          gridCard.append(strip);
        }
        split.append(gridCard);
        const insp = el('div', null, 'run-inspector surface-card');
        if (selectedRun) {
          const top = el('div', null, 'card-top');
          top.append(el('h3', 'Attempt #' + (selectedRun.attempt || 1)), statusPill(selectedRun.status));
          insp.append(top);
          const meta = el('div', null, 'cards');
          const add = (k, v) => { const c = el('div', null, 'card surface-card'); c.append(el('div', k, 'kpi-label'), el('strong', v == null ? '-' : String(v))); meta.append(c); };
          add('Run ID', selectedRun.runID.slice(0, 12));
          add('Trigger', selectedRun.trigger);
          add('Duration', fmtDuration(selectedRun.durationMs));
          add('Exit Code', selectedRun.exitCode);
          add('Started', selectedRun.startedAt ? new Date(selectedRun.startedAt).toLocaleString() : '-');
          add('Finished', selectedRun.finishedAt ? new Date(selectedRun.finishedAt).toLocaleString() : '-');
          insp.append(meta);
          if (selectedRun.summary || selectedRun.errorDetail) insp.append(el('pre', formatLogText(selectedRun.errorDetail || selectedRun.summary), 'code'));
          const foot = el('div', null, 'toolbar'); foot.style.marginTop = '.65rem';
          const logBtn = el('button', 'Open Structured Logs', 'btn primary sm');
          logBtn.type = 'button'; logBtn.addEventListener('click', () => { state.jobSubTab = 'logs'; renderJobView(); });
          foot.append(logBtn); insp.append(foot);
        } else message(insp, 'Trigger this job to inspect metadata.');
        split.append(insp);
        body.append(split);
      } else if (state.jobSubTab === 'graph') {
        body.append(buildTaskGraphSVG(dagObj.tasks || []));
      } else if (state.jobSubTab === 'gantt') {
        const bar = el('div', null, 'toolbar'); bar.style.marginBottom = '.55rem';
        const seg = el('div', null, 'segmented');
        for (const [scope, lbl] of [['job', 'This Job'], ['cluster', 'Cluster Overlap']]) {
          const b = el('button', lbl, state.ganttScope === scope ? 'active' : '');
          b.type = 'button'; b.addEventListener('click', () => { state.ganttScope = scope; renderJobView(); });
          seg.append(b);
        }
        bar.append(seg); body.append(bar);
        body.append(state.ganttScope === 'cluster' ? buildGantt(state.runs, r => r.jobID) : buildGantt(jobRuns, r => shortClock(r.startedAt) + ' / ' + r.trigger));
      } else if (state.jobSubTab === 'logs') {
        if (selectedRun) body.append(buildLogViewer(selectedRun));
        else message(body, 'No runs to display logs for.');
      } else if (state.jobSubTab === 'xcom') {
        const xWrap = el('div');
        const list = state.xcom.filter(x => x.dagID === dagId || x.taskID === job.id);
        table(xWrap, ['Task', 'Key', 'Run', 'Value', 'Created'],
          list.map(x => [el('span', x.taskID, 'mono'), el('span', x.key, 'mono'), x.runID.slice(0, 10), el('span', JSON.stringify(x.value), 'mono'), relTime(x.createdAt)]),
          'No XCom entries recorded for DAG "' + dagId + '".');
        body.append(xWrap);
      } else {
        const cfg = el('div', null, 'ops-grid');
        const c1 = el('div', null, 'snippet-card surface-card');
        c1.append(el('h3', 'Job Spec (Secret Names Only)'));
        c1.append(el('pre', JSON.stringify(Object.assign({}, job, { secretEnvMap: Object.keys(job.secretEnvMap || {}) }), null, 2), 'code'));
        const c2 = el('div', null, 'snippet-card surface-card');
        c2.append(el('h3', 'Swift @DAGBuilder Equivalent'));
        const sched = job.schedule ? ', schedule: "' + job.schedule + '"' : '';
        const swift = 'ArisooDAG("' + dagId + '", domain: "' + dagId + '"' + sched + ') {\n'
          + '  DAGTask.' + job.kind + '("' + job.id + '", command: "' + job.command + '")\n'
          + '    .pool(.' + job.pool + ')\n'
          + '    .retries(' + (job.maxRetries ?? 1) + ')\n'
          + (job.dependsOn?.length ? '    .after(' + job.dependsOn.map(d => '"' + d + '"').join(', ') + ')\n' : '')
          + '}';
        c2.append(el('pre', swift, 'code'));
        cfg.append(c1, c2);
        body.append(cfg);
      }
      container.replaceChildren(head, body);
    }

    byId('job-search').addEventListener('input', renderJobsList);
    byId('job-pool-filter').addEventListener('change', renderJobsList);
    for (const btn of byId('job-status-pills').querySelectorAll('button')) {
      btn.addEventListener('click', () => {
        state.jobStatusFilter = btn.dataset.status;
        for (const b of byId('job-status-pills').querySelectorAll('button')) b.classList.toggle('active', b === btn);
        renderJobsList();
      });
    }
    for (const btn of byId('job-density').querySelectorAll('button')) {
      btn.addEventListener('click', () => {
        state.jobDensity = btn.dataset.density;
        for (const b of byId('job-density').querySelectorAll('button')) b.classList.toggle('active', b === btn);
        renderJobsList();
      });
    }
    byId('jobs-run-all').addEventListener('click', async ev => {
      const b = ev.currentTarget; b.disabled = true;
      try { const runs = await api('jobs/run-all', { method: 'POST' }); toast('Completed ' + runs.length + ' jobs'); await loaders.jobs(); }
      catch (e) { toast(e.message, true); }
      finally { b.disabled = false; }
    });

    // Clean 2-Pane Lineage Explorer: Domain Map + Sugiyama Barycenter Ordering
    function applyDagTransform() {
      const svg = byId('lineage').querySelector('svg');
      if (!svg) return;
      svg.style.transform = 'translate(' + state.dagPan.x + 'px, ' + state.dagPan.y + 'px) scale(' + state.dagZoom + ')';
      byId('dag-zoom-pct').textContent = Math.round(state.dagZoom * 100) + '%';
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
      state.dagPan.x = ev.clientX - dragStart.x; state.dagPan.y = ev.clientY - dragStart.y;
      applyDagTransform();
    });
    window.addEventListener('pointerup', () => { dragStart = null; dagViewport.classList.remove('dragging'); });
    dagViewport.addEventListener('wheel', ev => {
      if (!(ev.ctrlKey || ev.metaKey)) return;
      ev.preventDefault();
      state.dagZoom = Math.min(2.2, Math.max(0.28, state.dagZoom * (ev.deltaY < 0 ? 1.12 : 0.89)));
      applyDagTransform();
    }, { passive: false });

    function fitDag() {
      const svg = byId('lineage').querySelector('svg');
      if (!svg) return;
      const vw = dagViewport.clientWidth || 860, vh = dagViewport.clientHeight || 560;
      const sw = Number(svg.getAttribute('width')) || 800, sh = Number(svg.getAttribute('height')) || 400;
      state.dagZoom = Math.min(1.05, Math.max(0.3, Math.min((vw - 36) / sw, (vh - 36) / sh)));
      state.dagPan = { x: Math.max(16, (vw - sw * state.dagZoom) / 2), y: Math.max(16, (vh - sh * state.dagZoom) / 2) };
      applyDagTransform();
    }
    byId('dag-zoom-in').addEventListener('click', () => { state.dagZoom = Math.min(2.2, state.dagZoom * 1.18); applyDagTransform(); });
    byId('dag-zoom-out').addEventListener('click', () => { state.dagZoom = Math.max(0.28, state.dagZoom / 1.18); applyDagTransform(); });
    byId('dag-zoom-reset').addEventListener('click', fitDag);
    byId('dag-search').addEventListener('input', () => drawGraph(state.graph));

    function setDagViewMode(mode) {
      state.dagViewMode = mode;
      for (const b of byId('dag-view-mode').querySelectorAll('button')) b.classList.toggle('active', b.dataset.mode === mode);
      drawGraph(state.graph);
      fitDag();
    }
    for (const b of byId('dag-view-mode').querySelectorAll('button')) {
      b.addEventListener('click', () => setDagViewMode(b.dataset.mode));
    }
    for (const b of byId('dag-focus-mode').querySelectorAll('button')) {
      b.addEventListener('click', () => {
        state.dagFocus = b.dataset.focus;
        for (const x of byId('dag-focus-mode').querySelectorAll('button')) x.classList.toggle('active', x === b);
        drawGraph(state.graph);
      });
    }

    function collectTransitive(start, dir) {
      const seen = new Set([start.id]); const stack = [start];
      while (stack.length) {
        const cur = stack.pop();
        for (const n of (dir === 'up' ? cur.previous : cur.next)) {
          if (!seen.has(n.id)) { seen.add(n.id); stack.push(n); }
        }
      }
      return seen;
    }

    function makeFlowDefs() {
      const defs = svgEl('defs');
      const grad = svgEl('linearGradient', { id: 'arisooFlow', x1: '0%', y1: '0%', x2: '100%', y2: '0%' });
      grad.append(svgEl('stop', { offset: '0%', 'stop-color': '#7c5cff' }));
      grad.append(svgEl('stop', { offset: '100%', 'stop-color': '#38bdf8' }));
      defs.append(grad);
      return defs;
    }

    // 3-pass Sugiyama barycenter ordering to eliminate spaghetti crossings
    function layoutLayers(visibleNodes) {
      const inDeg = new Map();
      for (const n of visibleNodes) { n.depth = 0; inDeg.set(n.id, 0); }
      const visSet = new Set(visibleNodes.map(n => n.id));
      for (const n of visibleNodes) {
        for (const nxt of n.next) if (visSet.has(nxt.id)) inDeg.set(nxt.id, (inDeg.get(nxt.id) || 0) + 1);
      }
      const q = visibleNodes.filter(n => inDeg.get(n.id) === 0).sort((a, b) => a.label.localeCompare(b.label));
      for (let i = 0; i < q.length; i++) {
        const u = q[i];
        for (const v of u.next) if (visSet.has(v.id)) {
          v.depth = Math.max(v.depth, u.depth + 1);
          const rem = inDeg.get(v.id) - 1; inDeg.set(v.id, rem);
          if (rem === 0) q.push(v);
        }
      }
      const layers = [];
      for (const n of visibleNodes) {
        if (!layers[n.depth]) layers[n.depth] = [];
        layers[n.depth].push(n);
      }
      layers.forEach(arr => arr.sort((a, b) => a.schema.localeCompare(b.schema) || a.label.localeCompare(b.label)));
      const orderIndex = () => {
        const idx = new Map();
        layers.forEach(arr => arr.forEach((n, i) => idx.set(n.id, i)));
        return idx;
      };
      for (let pass = 0; pass < 3; pass++) {
        let idx = orderIndex();
        for (let l = 1; l < layers.length; l++) {
          layers[l].sort((a, b) => {
            const ap = a.previous.filter(p => visSet.has(p.id));
            const bp = b.previous.filter(p => visSet.has(p.id));
            const am = ap.length ? ap.reduce((s, p) => s + (idx.get(p.id) ?? 0), 0) / ap.length : (idx.get(a.id) ?? 0);
            const bm = bp.length ? bp.reduce((s, p) => s + (idx.get(p.id) ?? 0), 0) / bp.length : (idx.get(b.id) ?? 0);
            return am - bm || a.label.localeCompare(b.label);
          });
        }
        idx = orderIndex();
        for (let l = layers.length - 2; l >= 0; l--) {
          layers[l].sort((a, b) => {
            const an = a.next.filter(x => visSet.has(x.id));
            const bn = b.next.filter(x => visSet.has(x.id));
            const am = an.length ? an.reduce((s, x) => s + (idx.get(x.id) ?? 0), 0) / an.length : (idx.get(a.id) ?? 0);
            const bm = bn.length ? bn.reduce((s, x) => s + (idx.get(x.id) ?? 0), 0) / bn.length : (idx.get(b.id) ?? 0);
            return am - bm || a.label.localeCompare(b.label);
          });
        }
      }
      layers.forEach((arr, d) => arr.forEach((n, r) => { n.x = 28 + d * 290; n.y = 52 + r * 72; }));
      return layers;
    }

    function renderDagTree(allNodes) {
      const search = (byId('dag-search').value || '').toLowerCase();
      const byDomain = new Map();
      for (const n of allNodes.values()) {
        if (search && !n.label.toLowerCase().includes(search)) continue;
        if (!byDomain.has(n.schema)) byDomain.set(n.schema, []);
        byDomain.get(n.schema).push(n);
      }
      const frag = document.createDocumentFragment();
      const overviewBtn = el('button', 'All domains (Domain Map)', 'tree-node' + (state.dagViewMode === 'domain' && !state.dagSelectedDomain ? ' active' : ''));
      overviewBtn.type = 'button'; overviewBtn.style.paddingLeft = '.45rem'; overviewBtn.style.marginBottom = '.35rem';
      overviewBtn.addEventListener('click', () => { state.dagSelected = null; state.dagSelectedDomain = null; setDagViewMode('domain'); });
      frag.append(overviewBtn);
      for (const schema of [...byDomain.keys()].sort()) {
        const list = byDomain.get(schema).sort((a, b) => a.label.localeCompare(b.label));
        const staleCount = list.filter(n => n.freshness === 'stale').length;
        const det = el('details', null, 'domain-group');
        det.open = !!search || state.dagSelectedDomain === schema || (state.dagSelected && list.some(n => n.id === state.dagSelected));
        const sum = el('summary');
        sum.append(el('span', schema), el('span', staleCount ? staleCount + ' stale' : String(list.length), 'pill' + (staleCount ? ' bad' : '')));
        sum.addEventListener('click', () => { state.dagSelectedDomain = schema; });
        det.append(sum);
        for (const n of list) {
          const btn = el('button', null, 'tree-node' + (state.dagSelected === n.id ? ' active' : ''));
          btn.type = 'button';
          btn.append(el('span', n.label.includes('.') ? n.label.split('.').slice(1).join('.') : n.label, 'mono'));
          btn.addEventListener('click', () => {
            state.dagSelected = n.id; state.dagSelectedDomain = n.schema;
            state.dagViewMode = 'focus';
            for (const b of byId('dag-view-mode').querySelectorAll('button')) b.classList.toggle('active', b.dataset.mode === 'focus');
            drawGraph(state.graph); fitDag();
          });
          det.append(btn);
        }
        frag.append(det);
      }
      byId('dag-tree').replaceChildren(frag);
    }

    function renderInspector(node) {
      const panel = byId('dag-inspector');
      const explorer = byId('dag-explorer');
      if (!node) {
        panel.hidden = true;
        explorer.classList.remove('with-inspector');
        return;
      }
      panel.hidden = false;
      explorer.classList.add('with-inspector');
      const box = el('div');
      const head = el('div', null, 'card-top');
      head.append(el('strong', node.label, 'mono'), statusPill(node.freshness || node.kind || 'model'));
      const closeBtn = el('button', 'x', 'btn ghost sm'); closeBtn.type = 'button';
      closeBtn.addEventListener('click', () => { state.dagSelected = null; drawGraph(state.graph); });
      head.append(closeBtn);
      box.append(head);

      const tabs = el('div', null, 'subtabs'); tabs.style.marginBottom = '.6rem';
      for (const [k, lbl] of [['details', 'Details'], ['sql', 'SQL'], ['audits', 'Audits (' + (node.audits?.length || 0) + ')']]) {
        const b = el('button', lbl, state.dagInspectorTab === k ? 'active' : '');
        b.type = 'button'; b.addEventListener('click', () => { state.dagInspectorTab = k; renderInspector(node); });
        tabs.append(b);
      }
      box.append(tabs);
      if (state.dagInspectorTab === 'details') {
        const badges = el('div', null, 'chip-list');
        badges.append(el('span', node.kind, 'pill'), el('span', node.schema, 'pill'), el('span', 'scope: ' + node.scope, 'pill'));
        if (node.layer) badges.append(el('span', node.layer, 'pill accent'));
        if (node.rowCount != null) badges.append(el('span', fmtCount(node.rowCount) + ' rows', 'pill'));
        if (node.sizeMB != null && node.sizeMB > 0) badges.append(el('span', node.sizeMB.toFixed(1) + ' MB', 'pill'));
        if (node.deleteFiles > 0) badges.append(el('span', node.deleteFiles + ' del files', 'pill warn'));
        box.append(badges);
        if (node.doc) box.append(el('p', node.doc, 'muted'));
        const qAct = el('div', null, 'toolbar'); qAct.style.marginBottom = '.55rem';
        const prevBtn = el('button', 'Preview SQL', 'btn sm'); prevBtn.type = 'button';
        prevBtn.addEventListener('click', () => openInSQLExplorer('SELECT * FROM ' + node.id + ' LIMIT 100', node.label));
        const expBtn = el('button', 'Explain', 'btn ghost sm'); expBtn.type = 'button';
        expBtn.addEventListener('click', () => { openInSQLExplorer('SELECT * FROM ' + node.id + ' LIMIT 100', node.label); setTimeout(() => runExplain(false), 60); });
        qAct.append(prevBtn, expBtn);
        box.append(qAct);
        const addLinks = (title, list) => {
          box.append(el('h3', title + ' (' + list.length + ')'));
          const chips = el('div', null, 'chip-list');
          if (!list.length) chips.append(el('span', 'None', 'subtle'));
          for (const target of list) {
            const b = el('button', target.label, 'chip'); b.type = 'button';
            b.addEventListener('click', () => { state.dagSelected = target.id; state.dagViewMode = 'focus'; drawGraph(state.graph); fitDag(); });
            chips.append(b);
          }
          box.append(chips);
        };
        addLinks('Upstream', node.previous); addLinks('Downstream', node.next);
      } else if (state.dagInspectorTab === 'sql') {
        if (node.sql) {
          box.append(el('pre', node.sql, 'code'));
          const actions = el('div', null, 'toolbar'); actions.style.marginTop = '.6rem';
          const openSQL = el('button', 'Open in SQL Explorer', 'btn sm'); openSQL.type = 'button';
          openSQL.addEventListener('click', () => openInSQLExplorer(node.sql, node.label));
          const applyBtn = el('button', 'Apply Model', 'btn primary sm'); applyBtn.type = 'button';
          applyBtn.addEventListener('click', async () => {
            applyBtn.disabled = true;
            try { const res = await api('models/apply', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ only: [node.id] }) }); toast(node.id + ': ' + (res[0]?.status || 'ok')); }
            catch (e) { toast(e.message, true); } finally { applyBtn.disabled = false; }
          });
          actions.append(openSQL, applyBtn); box.append(actions);
        } else message(box, 'External source node without SQL definition.');
      } else {
        const ac = el('div', null, 'chip-list');
        if (node.audits?.length) node.audits.forEach(a => ac.append(el('span', a, 'chip')));
        else ac.append(el('span', 'No audits attached.', 'subtle'));
        box.append(ac);
      }
      panel.replaceChildren(box);
    }

    function drawDomainMap(allNodes, area) {
      const domainStats = new Map();
      for (const n of allNodes.values()) {
        if (!domainStats.has(n.schema)) domainStats.set(n.schema, { id: n.schema, count: 0, stale: 0, out: new Map(), inCnt: 0 });
        const d = domainStats.get(n.schema); d.count++; if (n.freshness === 'stale') d.stale++;
      }
      const edgeCounts = new Map();
      for (const n of allNodes.values()) {
        for (const nxt of n.next) {
          if (n.schema === nxt.schema) continue;
          const key = n.schema + '->' + nxt.schema;
          edgeCounts.set(key, (edgeCounts.get(key) || 0) + 1);
          domainStats.get(n.schema).out.set(nxt.schema, (domainStats.get(n.schema).out.get(nxt.schema) || 0) + 1);
          domainStats.get(nxt.schema).inCnt++;
        }
      }
      const rankOrder = ['raw', 'external', 'ref', 'stg', 'fin', 'ops', 'mart'];
      const domains = [...domainStats.values()].sort((a, b) => {
        const ai = rankOrder.indexOf(a.id), bi = rankOrder.indexOf(b.id);
        return (ai < 0 ? 50 : ai) - (bi < 0 ? 50 : bi) || a.id.localeCompare(b.id);
      });
      const cols = Math.min(3, Math.max(1, Math.ceil(domains.length / 2)));
      const gapX = 270, gapY = 140;
      domains.forEach((d, i) => {
        const c = i % cols, r = Math.floor(i / cols);
        d.x = 60 + c * gapX; d.y = 60 + r * gapY;
      });
      const w = Math.max(760, cols * gapX + 120), h = Math.max(360, Math.ceil(domains.length / cols) * gapY + 110);
      const svg = svgEl('svg', { width: w, height: h, role: 'group', 'aria-label': 'Domain lineage map' });
      svg.append(makeFlowDefs());
      for (const [key, cnt] of edgeCounts.entries()) {
        const [fs, ts] = key.split('->');
        const f = domainStats.get(fs), t = domainStats.get(ts);
        if (!f || !t) continue;
        const x1 = f.x + 190, y1 = f.y + 38, x2 = t.x, y2 = t.y + 38, mx = (x1 + x2) / 2;
        const d = 'M ' + x1 + ' ' + y1 + ' C ' + mx + ' ' + y1 + ' ' + mx + ' ' + y2 + ' ' + x2 + ' ' + y2;
        svg.append(svgEl('path', { d, class: 'edge-pipe domain' }));
        svg.append(svgEl('path', { d, class: 'edge-stream' }));
        const bx = mx, by = (y1 + y2) / 2;
        svg.append(svgEl('rect', { class: 'edge-badge-bg', x: bx - 22, y: by - 10, width: 44, height: 20, rx: 10 }));
        const bt = svgEl('text', { class: 'edge-badge-txt', x: bx, y: by + 3.5, 'text-anchor': 'middle' });
        bt.textContent = cnt + ' ->';
        svg.append(bt);
      }
      for (const dom of domains) {
        const g = svgEl('g', { class: 'g-node' + (state.dagSelectedDomain === dom.id ? ' selected' : ''), tabindex: 0, role: 'button', transform: 'translate(' + dom.x + ' ' + dom.y + ')' });
        g.append(svgEl('rect', { class: 'bg', width: 190, height: 76, rx: 12 }));
        const dot = svgEl('circle', { cx: 18, cy: 26, r: 4.5, fill: dom.stale ? 'var(--bad-dot)' : 'var(--accent)' });
        const ttl = svgEl('text', { class: 'title', x: 30, y: 30 }); ttl.textContent = dom.id;
        const sub = svgEl('text', { class: 'meta', x: 18, y: 54 }); sub.textContent = dom.count + ' assets' + (dom.stale ? ' | ' + dom.stale + ' stale' : '');
        g.append(dot, ttl, sub);
        g.addEventListener('click', () => {
          state.dagSelectedDomain = dom.id;
          state.dagSelected = null;
          state.dagViewMode = 'full';
          for (const b of byId('dag-view-mode').querySelectorAll('button')) b.classList.toggle('active', b.dataset.mode === 'full');
          drawGraph(state.graph); fitDag();
        });
        svg.append(g);
      }
      area.replaceChildren(svg);
      byId('node-detail').textContent = 'Domain Map: ' + domains.length + ' domains, ' + edgeCounts.size + ' cross-domain links. Click any domain to inspect its models.';
      renderInspector(null);
    }

    function fmtCount(n) {
      if (n == null) return '-';
      const v = Number(n);
      if (v >= 1e6) return (v / 1e6).toFixed(1) + 'M';
      if (v >= 1e3) return (v / 1e3).toFixed(1) + 'k';
      return String(v);
    }

    function drawMedallionMap(allNodes, area) {
      const colsDef = [
        ['raw', 'RAW / SOURCES'],
        ['ref', 'REF / DIM'],
        ['stg', 'STG'],
        ['dds', 'DDS (FIN / OPS)'],
        ['mart', 'MARTS'],
        ['tenant', 'TENANTS'],
      ];
      const byCol = new Map(colsDef.map(([k]) => [k, []]));
      for (const n of allNodes.values()) {
        const lk = byCol.has(n.layer) ? n.layer : (n.kind === 'source' ? 'raw' : n.kind === 'seed' ? 'ref' : 'dds');
        byCol.get(lk).push(n);
      }
      const activeCols = colsDef.filter(([k]) => byCol.get(k).length > 0);
      const colW = 248, colGap = 44, nodeH = 54, nodeGap = 12, padX = 28, padTop = 52;
      let maxRows = 1;
      activeCols.forEach(([k], ci) => {
        const arr = byCol.get(k).sort((a, b) => a.label.localeCompare(b.label));
        maxRows = Math.max(maxRows, arr.length);
        arr.forEach((n, ri) => {
          n.x = padX + ci * (colW + colGap);
          n.y = padTop + ri * (nodeH + nodeGap);
        });
      });
      const w = Math.max(820, padX * 2 + activeCols.length * (colW + colGap));
      const h = Math.max(380, padTop + maxRows * (nodeH + nodeGap) + 32);
      const svg = svgEl('svg', { width: w, height: h, role: 'group', 'aria-label': 'Medallion layers lineage' });
      svg.append(makeFlowDefs());
      activeCols.forEach(([k, title], ci) => {
        const x = padX + ci * (colW + colGap);
        svg.append(svgEl('rect', { x: x - 8, y: 12, width: colW + 16, height: h - 24, rx: 12, fill: 'var(--bg-inset)', stroke: 'var(--border)', 'stroke-width': 1 }));
        const hdr = svgEl('text', { class: 'dag-layer-hdr', x: x + 2, y: 34 });
        hdr.textContent = title + ' (' + byCol.get(k).length + ')';
        svg.append(hdr);
      });
      const sel = state.dagSelected ? allNodes.get(state.dagSelected) : null;
      for (const from of allNodes.values()) {
        for (const to of from.next) {
          const x1 = from.x + colW, y1 = from.y + nodeH / 2, x2 = to.x, y2 = to.y + nodeH / 2, mx = (x1 + x2) / 2;
          const d = 'M ' + x1 + ' ' + y1 + ' C ' + mx + ' ' + y1 + ' ' + mx + ' ' + y2 + ' ' + x2 + ' ' + y2;
          const hot = sel && (from.id === sel.id || to.id === sel.id);
          svg.append(svgEl('path', { d, class: 'edge-pipe' + (hot ? ' hot' : '') }));
          if (hot) svg.append(svgEl('path', { d, class: 'edge-stream hot' }));
        }
      }
      for (const n of allNodes.values()) {
        const isSel = sel && sel.id === n.id;
        const g = svgEl('g', { class: 'g-node' + (isSel ? ' selected' : ''), tabindex: 0, role: 'button', transform: 'translate(' + n.x + ' ' + n.y + ')' });
        g.append(svgEl('rect', { class: 'bg', width: colW, height: nodeH, rx: 9 }));
        const dotColor = n.freshness === 'stale' ? 'var(--bad-dot)' : n.deleteFiles > 0 ? 'var(--warn-dot)' : n.kind === 'source' ? 'var(--info-dot)' : n.kind === 'seed' ? 'var(--good-dot)' : 'var(--accent)';
        g.append(svgEl('circle', { cx: 13, cy: nodeH / 2, r: 4, fill: dotColor }));
        const lbl = svgEl('text', { class: 'title', x: 24, y: 22 }); lbl.textContent = n.label.length > 29 ? n.label.slice(0, 28) + '...' : n.label;
        const parts = [n.kind];
        if (n.rowCount != null) parts.push(fmtCount(n.rowCount) + ' rows');
        if (n.sizeMB != null && n.sizeMB >= 0.1) parts.push(n.sizeMB.toFixed(1) + ' MB');
        const meta = svgEl('text', { class: 'meta', x: 24, y: 39 }); meta.textContent = parts.join(' / ');
        g.append(lbl, meta);
        g.addEventListener('click', () => { state.dagSelected = state.dagSelected === n.id ? null : n.id; drawGraph(state.graph); });
        svg.append(g);
      }
      area.replaceChildren(svg);
      applyDagTransform();
      renderInspector(sel);
      byId('node-detail').textContent = 'Medallion Map: ' + allNodes.size + ' objects across ' + activeCols.length + ' layers. Click any asset to inspect storage stats, SQL, and lineage.';
    }

    function drawGraph(graph) {
      state.graph = graph || { nodes: [], edges: [] };
      const area = byId('lineage');
      const allNodes = new Map();
      for (const value of state.graph.nodes || []) {
        const id = typeof value === 'string' ? value : (value.id ?? value.name);
        if (typeof id !== 'string') continue;
        const schema = value.schema || (id.includes('.') ? id.split('.')[0] : 'main');
        allNodes.set(id, {
          id, label: String(value.label ?? id), kind: value.kind || 'model',
          schema, layer: value.layer || schema, scope: value.scope || 'shared', doc: value.doc || '',
          sql: value.sql || '', audits: value.audits || [], freshness: value.freshness || '',
          rowCount: value.rowCount ?? null, sizeMB: value.sizeMB ?? null,
          dataFiles: value.dataFiles ?? null, deleteFiles: value.deleteFiles ?? 0,
          depth: 0, pending: 0, next: [], previous: [],
        });
      }
      for (const edge of state.graph.edges || []) {
        const from = allNodes.get(edge.from ?? edge.source), to = allNodes.get(edge.to ?? edge.target);
        if (!from || !to) continue;
        from.next.push(to); to.previous.push(from);
      }
      renderDagTree(allNodes);
      updateBreadcrumb();
      if (!allNodes.size) { message(area, 'No lineage to display.'); renderInspector(null); return; }

      if (state.dagViewMode === 'domain') {
        drawDomainMap(allNodes, area);
        return;
      }
      if (state.dagViewMode === 'medallion') {
        drawMedallionMap(allNodes, area);
        return;
      }

      const sel = state.dagSelected ? allNodes.get(state.dagSelected) : null;
      let visible;
      if (state.dagViewMode === 'focus' && sel) {
        let keep;
        if (state.dagFocus === 'upstream') keep = collectTransitive(sel, 'up');
        else if (state.dagFocus === 'downstream') keep = collectTransitive(sel, 'down');
        else if (state.dagFocus === 'neighborhood') keep = new Set([sel.id, ...sel.previous.map(p => p.id), ...sel.next.map(n => n.id)]);
        else keep = new Set([...collectTransitive(sel, 'up'), ...collectTransitive(sel, 'down')]);
        visible = [...allNodes.values()].filter(n => keep.has(n.id));
      } else if (state.dagSelectedDomain) {
        const inDomain = [...allNodes.values()].filter(n => n.schema === state.dagSelectedDomain);
        const keep = new Set(inDomain.map(n => n.id));
        inDomain.forEach(n => { n.previous.forEach(p => keep.add(p.id)); n.next.forEach(x => keep.add(x.id)); });
        visible = [...allNodes.values()].filter(n => keep.has(n.id));
      } else {
        visible = [...allNodes.values()];
      }
      const visSet = new Set(visible.map(n => n.id));
      const layers = layoutLayers(visible);
      const w = Math.max(700, layers.length * 290 + 60);
      const h = Math.max(360, Math.max(...layers.map(l => l.length), 1) * 72 + 90);
      const root = svgEl('svg', { width: w, height: h, role: 'group', 'aria-label': 'Asset lineage graph' });
      root.append(makeFlowDefs());
      layers.forEach((arr, d) => {
        const t = svgEl('text', { class: 'dag-layer-hdr', x: 28 + d * 290, y: 26 });
        t.textContent = (d === 0 ? 'Sources' : 'Layer ' + d) + ' (' + arr.length + ')';
        root.append(t);
      });
      for (const from of visible) {
        for (const to of from.next) {
          if (!visSet.has(to.id)) continue;
          const x1 = from.x + 230, y1 = from.y + 26, x2 = to.x, y2 = to.y + 26, mx = (x1 + x2) / 2;
          const d = 'M ' + x1 + ' ' + y1 + ' C ' + mx + ' ' + y1 + ' ' + mx + ' ' + y2 + ' ' + x2 + ' ' + y2;
          const hot = sel && (from.id === sel.id || to.id === sel.id || state.dagViewMode === 'focus');
          root.append(svgEl('path', { d, class: 'edge-pipe' + (hot ? ' hot' : '') }));
          if (hot) root.append(svgEl('path', { d, class: 'edge-stream hot' }));
        }
      }
      for (const node of visible) {
        const isSel = sel && sel.id === node.id;
        const g = svgEl('g', { class: 'g-node' + (isSel ? ' selected' : ''), tabindex: 0, role: 'button', transform: 'translate(' + node.x + ' ' + node.y + ')' });
        g.append(svgEl('rect', { class: 'bg', width: 230, height: 52, rx: 10 }));
        const dotColor = node.freshness === 'stale' ? 'var(--bad-dot)' : node.kind === 'source' ? 'var(--info-dot)' : node.kind === 'seed' ? 'var(--good-dot)' : 'var(--accent)';
        g.append(svgEl('circle', { cx: 14, cy: 26, r: 4, fill: dotColor }));
        const lbl = svgEl('text', { class: 'title', x: 26, y: 22 }); lbl.textContent = node.label.length > 26 ? node.label.slice(0, 25) + '...' : node.label;
        const meta = svgEl('text', { class: 'meta', x: 26, y: 38 }); meta.textContent = node.kind + ' / ' + node.schema + (node.freshness ? ' / ' + node.freshness : '');
        g.append(lbl, meta);
        g.addEventListener('click', () => {
          state.dagSelected = state.dagSelected === node.id ? null : node.id;
          if (state.dagSelected) state.dagViewMode = 'focus';
          drawGraph(state.graph); fitDag();
        });
        root.append(g);
      }
      area.replaceChildren(root);
      applyDagTransform();
      renderInspector(sel);
      byId('node-detail').textContent = 'Showing ' + visible.length + ' assets across ' + layers.length + ' layers (crossing-reduced layout).';
    }

    function openCatalogDrawer(schemaName, tbl) {
      const box = el('div');
      const badges = el('div', null, 'chip-list');
      badges.append(el('span', tbl.type || 'TABLE', 'pill'), el('span', tbl.layer || schemaName, 'pill accent'));
      if (tbl.scope) badges.append(el('span', 'scope: ' + tbl.scope, 'pill'));
      if (tbl.partitioned) badges.append(el('span', 'partitioned', 'pill good'));
      if (tbl.sorted) badges.append(el('span', 'sorted', 'pill good'));
      if (tbl.needsCompaction) badges.append(el('span', 'needs compaction', 'pill warn'));
      if (tbl.freshness) badges.append(statusPill(tbl.freshness));
      box.append(badges);
      if (tbl.doc) box.append(el('p', tbl.doc, 'muted'));

      const kpis = el('div', null, 'cat-kpis');
      const addKpi = (k, v, s) => { const c = el('div', null, 'cat-kpi'); c.append(el('div', k, 'k'), el('div', v, 'v'), s ? el('div', s, 's') : ''); kpis.append(c); };
      if (tbl.rowCount != null) addKpi('Rows', fmtCount(tbl.rowCount), String(tbl.rowCount));
      if (tbl.sizeMB != null) addKpi('Parquet Size', tbl.sizeMB.toFixed(2) + ' MB', '');
      if (tbl.dataFiles != null) addKpi('Files', tbl.dataFiles + ' data', (tbl.deleteFiles || 0) + ' delete');
      addKpi('Columns', String((tbl.columns || []).length), tbl.managed ? 'managed model' : 'source table');
      box.append(kpis);

      const act = el('div', null, 'toolbar'); act.style.marginBottom = '.75rem';
      const q = 'SELECT * FROM "' + schemaName + '"."' + tbl.name + '" LIMIT 100';
      const prevBtn = el('button', 'Preview 100 Rows', 'btn primary sm'); prevBtn.type = 'button';
      prevBtn.addEventListener('click', () => { closeDrawer(); openInSQLExplorer(q, tbl.fullName || tbl.name); runSQL(q); });
      const expBtn = el('button', 'Explain', 'btn sm'); expBtn.type = 'button';
      expBtn.addEventListener('click', () => { closeDrawer(); openInSQLExplorer(q, tbl.fullName || tbl.name); setTimeout(() => runExplain(false), 60); });
      const linBtn = el('button', 'Lineage', 'btn ghost sm'); linBtn.type = 'button';
      linBtn.addEventListener('click', () => { closeDrawer(); state.dagSelected = schemaName + '.' + tbl.name; state.dagViewMode = 'focus'; selectTab(byId('tab-dag')); });
      act.append(prevBtn, expBtn, linBtn);
      box.append(act);

      box.append(el('h3', 'Columns (' + (tbl.columns || []).length + ')'));
      table(box, ['Column', 'Type'], (tbl.columns || []).map(c => [el('span', c.name, 'mono'), el('span', c.type, 'mono muted')]), 'No columns.');
      openDrawer(schemaName + '.' + tbl.name, box);
    }

    async function renderCatalogSubTab(list) {
      if (!state.catalog) {
        message(list, 'Loading catalog metadata...');
        try { state.catalog = await api('catalog'); }
        catch (e) { message(list, e.message, true); return; }
      }
      const cat = state.catalog;
      const sum = cat.summary || {};
      const wrap = el('div');

      const kpis = el('div', null, 'cat-kpis');
      const addKpi = (k, v, s) => { const c = el('div', null, 'cat-kpi'); c.append(el('div', k, 'k'), el('div', v, 'v'), el('div', s, 's')); kpis.append(c); };
      addKpi('Objects', String(sum.totalObjects || 0), (sum.totalTables || 0) + ' tables / ' + (sum.totalViews || 0) + ' views');
      addKpi('Total Rows', fmtCount(sum.totalRows || 0), 'across DuckLake tables');
      addKpi('Parquet Size', (sum.totalSizeMB || 0).toFixed(1) + ' MB', (sum.snapshotsCount || 0) + ' snapshots');
      addKpi('Data / Delete Files', String(sum.activeDataFiles || 0), (sum.activeDeleteFiles || 0) + ' delete files');
      addKpi('Partitioned', String(sum.partitionedTables || 0), (sum.sortedTables || 0) + ' sorted tables');
      addKpi('Compaction Alerts', String(sum.compactionAlerts || 0), 'delete files or small fragments');
      wrap.append(kpis);

      const bar = el('div', null, 'toolbar'); bar.style.marginBottom = '.65rem';
      const layerSel = el('select');
      ['', 'raw', 'ref', 'stg', 'dds', 'mart', 'sandbox', 'other'].forEach(l => { const o = el('option', l || 'All layers'); o.value = l; layerSel.append(o); });
      layerSel.value = state.catLayer;
      layerSel.addEventListener('change', () => { state.catLayer = layerSel.value; renderCatalogSubTab(list); });
      const typeSel = el('select');
      [['', 'All types'], ['TABLE', 'Tables'], ['VIEW', 'Views']].forEach(([v, t]) => { const o = el('option', t); o.value = v; typeSel.append(o); });
      typeSel.value = state.catType;
      typeSel.addEventListener('change', () => { state.catType = typeSel.value; renderCatalogSubTab(list); });
      const hSel = el('select');
      [['', 'All health'], ['compact', 'Needs compaction'], ['stale', 'Stale']].forEach(([v, t]) => { const o = el('option', t); o.value = v; hSel.append(o); });
      hSel.value = state.catHealth;
      hSel.addEventListener('change', () => { state.catHealth = hSel.value; renderCatalogSubTab(list); });
      const rBtn = el('button', 'Refresh Stats', 'btn ghost sm'); rBtn.type = 'button';
      rBtn.addEventListener('click', async () => { state.catalog = null; await renderCatalogSubTab(list); });
      bar.append(layerSel, typeSel, hSel, rBtn);
      wrap.append(bar);

      const needle = (byId('model-search').value || '').toLowerCase();
      const rows = [];
      for (const s of cat.schemas || []) {
        for (const t of s.tables || []) {
          const full = (t.fullName || (s.name + '.' + t.name));
          if (state.catLayer && t.layer !== state.catLayer) continue;
          if (state.catType && t.type !== state.catType) continue;
          if (state.catHealth === 'compact' && !t.needsCompaction) continue;
          if (state.catHealth === 'stale' && t.freshness !== 'stale') continue;
          if (needle && !full.toLowerCase().includes(needle) && !(t.doc || '').toLowerCase().includes(needle)) continue;
          rows.push({ schema: s.name, tbl: t, full });
        }
      }
      const tblWrap = el('div');
      table(tblWrap, ['Object', 'Layer', 'Type', 'Rows', 'Size', 'Files', 'Flags'],
        rows.map(({ tbl, full }) => {
          const flags = el('div', null, 'toolbar');
          if (tbl.partitioned) flags.append(el('span', 'PART', 'pill good'));
          if (tbl.sorted) flags.append(el('span', 'SORT', 'pill'));
          if (tbl.needsCompaction) flags.append(el('span', 'COMPACT', 'pill warn'));
          if (tbl.freshness === 'stale') flags.append(statusPill('stale'));
          return [
            el('span', full, 'mono'),
            el('span', tbl.layer || '-', 'pill'),
            el('span', tbl.type, 'pill'),
            tbl.rowCount != null ? fmtCount(tbl.rowCount) : '-',
            tbl.sizeMB != null ? tbl.sizeMB.toFixed(2) + ' MB' : '-',
            tbl.dataFiles != null ? tbl.dataFiles + (tbl.deleteFiles ? ' / ' + tbl.deleteFiles + 'd' : '') : '-',
            flags,
          ];
        }), 'No catalog objects match filters.', idx => openCatalogDrawer(rows[idx].schema, rows[idx].tbl));
      wrap.append(tblWrap);
      list.replaceChildren(wrap);
    }

    // Models & Audits
    function renderModelsView() {
      for (const b of byId('model-subtabs').querySelectorAll('button')) b.classList.toggle('active', b.dataset.subtab === state.modelSubTab);
      const list = byId('model-list');
      if (state.modelSubTab === 'catalog') {
        renderCatalogSubTab(list);
        return;
      }
      if (state.modelSubTab === 'audits') {
        if (state.auditResults) {
          table(list, ['Audit', 'Result', 'Failing Rows', 'Error'],
            state.auditResults.map(a => [a.audit, statusPill(a.passed ? 'pass' : 'failed'), String(a.failingRowCount), a.error || '-']),
            'No audits defined.');
        } else {
          table(list, ['Audit', 'Model', 'Description'],
            state.audits.map(a => [el('span', a.name, 'mono'), a.modelName || '-', a.doc || '-']),
            'No audits defined. Click Run Audits.');
        }
        return;
      }
      if (state.modelSubTab === 'plan') {
        const c = el('div', null, 'card surface-card');
        c.append(el('h3', 'Execution Plan'), el('pre', state.planLines ? (state.planLines.join('\n') || 'Everything is up to date.') : 'Click Plan All to preview pending changes.', 'code'));
        list.replaceChildren(c);
        return;
      }
      const needle = (byId('model-search').value || '').toLowerCase();
      const freshMap = new Map(state.freshness.map(f => [f.model.toLowerCase(), f]));
      const schemas = [...new Set(state.models.map(m => m.name.split('.')[0]))].sort();
      const sel = byId('model-schema-filter'), curSchema = state.modelSchema;
      sel.replaceChildren(el('option', 'All schemas'), ...schemas.map(s => { const o = el('option', s); o.value = s; return o; }));
      sel.options[0].value = ''; sel.value = curSchema;
      const items = state.models.filter(m => {
        if (state.modelSchema && !m.name.startsWith(state.modelSchema + '.')) return false;
        if (state.modelKind && m.kind !== state.modelKind) return false;
        const f = freshMap.get(m.name.toLowerCase());
        if (state.modelFresh === 'stale' && !(f && f.isStale)) return false;
        if (state.modelFresh === 'fresh' && !(f && !f.isStale)) return false;
        return !needle || m.name.toLowerCase().includes(needle) || (m.doc || '').toLowerCase().includes(needle);
      });
      table(list, ['Model', 'Kind', 'Scope', 'Freshness', 'Audits', 'Actions'],
        items.map(m => {
          const f = freshMap.get(m.name.toLowerCase());
          const actions = el('div', null, 'toolbar');
          const dagBtn = el('button', 'Lineage', 'btn ghost sm'); dagBtn.type = 'button';
          dagBtn.addEventListener('click', ev => { ev.stopPropagation(); state.dagSelected = m.name; state.dagViewMode = 'focus'; selectTab(byId('tab-dag')); });
          const apply = el('button', 'Apply', 'btn soft sm'); apply.type = 'button';
          apply.addEventListener('click', async ev => {
            ev.stopPropagation(); apply.disabled = true;
            try { const out = await api('models/apply', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ only: [m.name] }) }); toast(m.name + ': ' + (out[0]?.status || 'ok')); }
            catch (e) { toast(e.message, true); } finally { apply.disabled = false; }
          });
          actions.append(dagBtn, apply);
          return [el('span', m.name, 'mono'), el('span', m.kind, 'pill'), el('span', typeof m.scope === 'string' ? m.scope : (m.scope?.tenant ? 'tenant:' + m.scope.tenant : 'shared'), 'pill'), f ? statusPill(f.isStale ? 'stale' : 'fresh') : '-', String((m.audits || []).length), actions];
        }), 'No matching models.', idx => {
          const m = items[idx]; const box = el('div');
          box.append(el('p', m.doc || 'No documentation.', 'muted'), el('pre', m.sqlBody || '(seed model)', 'code'));
          openDrawer('Model: ' + m.name, box);
        });
    }
    for (const b of byId('model-subtabs').querySelectorAll('button')) b.addEventListener('click', () => { state.modelSubTab = b.dataset.subtab; renderModelsView(); });
    byId('model-search').addEventListener('input', renderModelsView);
    byId('model-schema-filter').addEventListener('change', ev => { state.modelSchema = ev.target.value; renderModelsView(); });
    byId('model-fresh-filter').addEventListener('change', ev => { state.modelFresh = ev.target.value; renderModelsView(); });
    for (const b of byId('model-kind-pills').querySelectorAll('button')) {
      b.addEventListener('click', () => { state.modelKind = b.dataset.kind; for (const x of byId('model-kind-pills').querySelectorAll('button')) x.classList.toggle('active', x === b); renderModelsView(); });
    }
    byId('models-plan').addEventListener('click', async ev => { const b = ev.currentTarget; b.disabled = true; try { const d = await api('models/plan', { method: 'POST' }); state.planLines = d.plan || []; state.modelSubTab = 'plan'; renderModelsView(); } catch (e) { toast(e.message, true); } finally { b.disabled = false; } });
    byId('models-audit').addEventListener('click', async ev => { const b = ev.currentTarget; b.disabled = true; try { state.auditResults = await api('audits/run', { method: 'POST' }); state.modelSubTab = 'audits'; renderModelsView(); toast('Evaluated ' + state.auditResults.length + ' audits'); } catch (e) { toast(e.message, true); } finally { b.disabled = false; } });
    byId('models-apply').addEventListener('click', async ev => { const b = ev.currentTarget; b.disabled = true; try { const out = await api('models/apply', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' }); table(byId('models-output'), ['Model', 'Kind', 'Status', 'Elapsed'], out.map(o => [o.model, o.kind, statusPill(o.status), fmtDuration(o.elapsedMs)]), 'None.'); } catch (e) { toast(e.message, true); } finally { b.disabled = false; } });
    byId('models-propose').addEventListener('click', () => {
      const form = el('form'); form.style.display = 'flex'; form.style.flexDirection = 'column'; form.style.gap = '.65rem';
      const nLbl = el('label', 'Model name', 'field'); const name = el('input'); name.type = 'text'; name.placeholder = 'mart.sample_view'; name.required = true; nLbl.append(name);
      const kLbl = el('label', 'Kind', 'field'); const kind = el('select'); ['view', 'table', 'incremental'].forEach(k => { const o = el('option', k); o.value = k; kind.append(o); }); kLbl.append(kind);
      const sLbl = el('label', 'SQL (DuckDB or ArisooSQL)', 'field'); const sql = el('textarea'); sql.rows = 6; sql.required = true; sLbl.append(sql);
      const out = el('div'); const btn = el('button', 'Validate Dry-Run', 'btn primary'); btn.type = 'submit';
      form.append(nLbl, kLbl, sLbl, btn, out);
      form.addEventListener('submit', async ev => {
        ev.preventDefault();
        try { const r = await api('models/propose', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: name.value, kind: kind.value, sql: sql.value }) }); out.replaceChildren(el('pre', JSON.stringify(r, null, 2), 'code')); }
        catch (e) { message(out, e.message, true); }
      });
      openDrawer('Propose SQL Model', form);
    });

    // SQL Explorer
    function initSqlTabs() {
      try { const saved = JSON.parse(localStorage.getItem('arisoo-sql-tabs') || '[]'); if (Array.isArray(saved) && saved.length) { state.sqlTabs = saved; return; } } catch (_) {}
      state.sqlTabs = [{ title: 'Query 1', sql: "$sample = SELECT 1 AS id, 'arisoo' AS name, 'secret' AS token;\nSELECT * WITHOUT (token) FROM $sample" }];
    }
    initSqlTabs();
    function saveSqlTabs() { localStorage.setItem('arisoo-sql-tabs', JSON.stringify(state.sqlTabs)); }
    function renderSqlTabs() {
      const wrap = byId('sql-tabs');
      const btns = state.sqlTabs.map((t, i) => {
        const b = el('button', null, 'sql-tab' + (i === state.activeSqlTab ? ' active' : '')); b.type = 'button';
        b.append(el('span', t.title));
        if (state.sqlTabs.length > 1) {
          const x = el('span', 'x', 'sql-tab-close');
          x.addEventListener('click', ev => { ev.stopPropagation(); state.sqlTabs.splice(i, 1); state.activeSqlTab = Math.min(state.activeSqlTab, state.sqlTabs.length - 1); saveSqlTabs(); renderSqlTabs(); });
          b.append(x);
        }
        b.addEventListener('click', () => { state.sqlTabs[state.activeSqlTab].sql = byId('query').value; state.activeSqlTab = i; byId('query').value = state.sqlTabs[i].sql; saveSqlTabs(); renderSqlTabs(); });
        return b;
      });
      const add = el('button', '+ Tab', 'btn ghost sm'); add.type = 'button';
      add.addEventListener('click', () => { state.sqlTabs[state.activeSqlTab].sql = byId('query').value; state.sqlTabs.push({ title: 'Query ' + (state.sqlTabs.length + 1), sql: '' }); state.activeSqlTab = state.sqlTabs.length - 1; byId('query').value = ''; saveSqlTabs(); renderSqlTabs(); byId('query').focus(); });
      wrap.replaceChildren(...btns, add);
      byId('query').value = state.sqlTabs[state.activeSqlTab]?.sql || '';
    }
    renderSqlTabs();
    byId('query').addEventListener('input', () => { if (state.sqlTabs[state.activeSqlTab]) { state.sqlTabs[state.activeSqlTab].sql = byId('query').value; saveSqlTabs(); } });
    function openInSQLExplorer(sql, title = 'Inspect') {
      state.sqlTabs[state.activeSqlTab].sql = byId('query').value;
      state.sqlTabs.push({ title: title.slice(0, 18), sql });
      state.activeSqlTab = state.sqlTabs.length - 1;
      saveSqlTabs(); renderSqlTabs(); selectTab(byId('tab-sql'));
    }
    for (const [title, sql] of [
      ['ArisooSQL $named', "$sample = SELECT 1 AS id, 'arisoo' AS name, 'secret' AS token;\nSELECT * WITHOUT (token) FROM $sample"],
      ['DECLARE', "DECLARE $limit AS INT = 5;\nSELECT version() AS duckdb_version, current_timestamp AS ts LIMIT $limit"],
      ['Tables', "SELECT table_schema, table_name, table_type FROM information_schema.tables ORDER BY 1, 2"],
    ]) {
      const b = el('button', title, 'chip'); b.type = 'button';
      b.addEventListener('click', () => { byId('query').value = sql; state.sqlTabs[state.activeSqlTab].sql = sql; saveSqlTabs(); });
      byId('sql-presets').append(b);
    }
    let explorerCatalog = [];
    let catalogRequest = 0;
    const tableDetails = new Map();
    const quoteIdentifier = value => '"' + value.replaceAll('"', '""') + '"';
    async function detailFor(schema, table) {
      const key = JSON.stringify([schema, table]);
      if (!tableDetails.has(key)) {
        const query = new URLSearchParams({ level: '1', schema, table });
        const promise = api('catalog?' + query).then(data => data.schemas?.[0]?.tables?.[0]);
        tableDetails.set(key, promise);
        promise.catch(() => tableDetails.delete(key));
      }
      return tableDetails.get(key);
    }
    function insertSQL(text) {
      const query = byId('query');
      query.setRangeText(text, query.selectionStart, query.selectionEnd, 'end');
      query.dispatchEvent(new Event('input'));
      query.focus();
    }
    async function loadCatalog() {
      const tree = byId('catalog-tree');
      const request = ++catalogRequest;
      const needle = byId('catalog-search').value.trim();
      try {
        const params = new URLSearchParams({ level: '0', search: needle });
        const cat = await api('catalog?' + params);
        if (request !== catalogRequest) return;
        if (!needle) explorerCatalog = cat.schemas || [];
        const frag = document.createDocumentFragment();
        for (const schema of cat.schemas || []) {
          const det = el('details', null, 'cat-schema');
          det.open = !!needle || frag.childNodes.length < 2;
          det.append(el('summary', schema.name + ' (' + schema.tables.length + ')'));
          for (const table of schema.tables) {
            const node = el('details', null, 'cat-tbl-wrap');
            const summary = el('summary');
            const name = el('button', table.name, 'cat-name mono');
            name.type = 'button';
            name.title = 'Load a preview query';
            name.addEventListener('click', event => {
              event.preventDefault();
              const query = byId('query');
              query.value = 'SELECT * FROM ' + [schema.name, table.name].map(quoteIdentifier).join('.') + ' LIMIT 50';
              query.dispatchEvent(new Event('input'));
            });
            const info = el('button', 'i', 'cat-info');
            info.type = 'button';
            info.setAttribute('aria-label', 'Inspect ' + table.name);
            info.addEventListener('click', async event => {
              event.preventDefault();
              try { const details = await detailFor(schema.name, table.name); if (details) openCatalogDrawer(schema.name, details); }
              catch (error) { toast(error.message, true); }
            });
            summary.append(el('span', table.type === 'VIEW' ? 'V' : 'T', 'cat-badge'), name, info);
            if (table.doc) summary.title = table.doc;
            node.append(summary);
            const columns = el('div');
            node.append(columns);
            node.addEventListener('toggle', async () => {
              if (!node.open || columns.childNodes.length) return;
              try {
                const details = await detailFor(schema.name, table.name);
                for (const col of details?.columns || []) {
                  const chip = el('button', col.name + ': ' + col.type, 'cat-col mono');
                  chip.type = 'button';
                  chip.addEventListener('click', () => insertSQL(quoteIdentifier(col.name)));
                  columns.append(chip);
                }
              } catch (error) { message(columns, error.message, true); }
            });
            det.append(node);
          }
          frag.append(det);
        }
        tree.replaceChildren(frag.childNodes.length ? frag : el('p', 'No catalog objects.', 'subtle'));
      } catch (error) { if (request === catalogRequest) message(tree, error.message, true); }
    }
    byId('catalog-refresh').addEventListener('click', () => { tableDetails.clear(); loadCatalog(); });
    let catalogSearchTimer;
    byId('catalog-search').addEventListener('input', () => {
      clearTimeout(catalogSearchTimer); catalogSearchTimer = setTimeout(loadCatalog, 150);
    });
    let completionTimer;
    let completionRequest = 0;
    function sqlCompletionContext() {
      const query = byId('query');
      const end = query.selectionStart;
      const before = query.value.slice(0, end);
      const token = before.match(/[\p{L}\p{N}_.]*$/u)[0];
      return { before, token, end, query };
    }
    async function suggestSQL() {
      const request = ++completionRequest;
      const { before, token, end, query } = sqlCompletionContext();
      const list = byId('sql-completions');
      if (!token && !/\b(?:FROM|JOIN)\s+$/i.test(before)) { list.hidden = true; return; }
      const [first, second] = token.split('.');
      let choices = [];
      const schema = explorerCatalog.find(item => item.name.toLowerCase() === first.toLowerCase());
      if (schema && second !== undefined) {
        choices = schema.tables.filter(t => t.name.toLowerCase().startsWith(second.toLowerCase()))
          .map(t => [t.name, [schema.name, t.name].map(quoteIdentifier).join('.')]);
      } else {
        const schemas = explorerCatalog.filter(s => s.name.toLowerCase().startsWith(token.toLowerCase()));
        choices = schemas.flatMap(s => [[s.name, s.name + '.'],
          ...s.tables.filter(t => t.name.toLowerCase().startsWith(token.toLowerCase()))
            .map(t => [s.name + '.' + t.name, [s.name, t.name].map(quoteIdentifier).join('.')])]);
        const relations = [...query.value.matchAll(/\b(?:FROM|JOIN)\s+"?([\w]+)"?\."?([\w]+)"?/gi)].slice(0, 4);
        try {
          const details = await Promise.all(relations.map(match => detailFor(match[1], match[2])));
          const cols = new Set(details.flatMap(t => t?.columns.map(c => c.name) || []));
          choices = [...[...cols].filter(c => c.toLowerCase().startsWith(token.toLowerCase()))
            .map(c => [c, quoteIdentifier(c)]), ...choices];
        } catch { /* Table suggestions remain available after a metadata request fails. */ }
      }
      if (request !== completionRequest || query.selectionStart !== end || sqlCompletionContext().before !== before) return;
      list.replaceChildren(...choices.slice(0, 8).map(([label, replacement]) => {
        const button = el('button', label, 'chip');
        button.type = 'button';
        button.addEventListener('click', () => {
          query.setSelectionRange(end - token.length, end);
          insertSQL(replacement);
          list.hidden = true;
        });
        return button;
      }));
      list.hidden = !list.childNodes.length;
    }
    byId('query').addEventListener('input', () => {
      byId('sql-completions').hidden = true;
      completionRequest++;
      clearTimeout(completionTimer);
      completionTimer = setTimeout(suggestSQL, 120);
    });
    function renderQueryResult() {
      const r = state.lastQueryResult; if (!r) return;
      const needle = (state.sqlResultFilter || '').toLowerCase();
      let rows = r.rows.slice();
      if (needle) rows = rows.filter(row => row.some(v => v != null && String(v).toLowerCase().includes(needle)));
      if (state.sqlSortCol >= 0) {
        const ci = state.sqlSortCol, asc = state.sqlSortAsc ? 1 : -1;
        rows.sort((a, b) => {
          const av = a[ci], bv = b[ci];
          if (av == null && bv == null) return 0; if (av == null) return 1; if (bv == null) return -1;
          return typeof av === 'number' && typeof bv === 'number' ? (av - bv) * asc : String(av).localeCompare(String(bv)) * asc;
        });
      }
      table(byId('query-result'), r.columns.map(c => c.name + ' (' + c.type + ')'), rows, 'No rows returned.', null, {
        sortCol: state.sqlSortCol, sortAsc: state.sqlSortAsc,
        onSort: ci => { if (state.sqlSortCol === ci) state.sqlSortAsc = !state.sqlSortAsc; else { state.sqlSortCol = ci; state.sqlSortAsc = true; } renderQueryResult(); }
      });
    }
    async function runSQL(sqlText) {
      const status = byId('query-status'); byId('query-result').replaceChildren(); status.className = 'muted'; status.textContent = 'Running...';
      try {
        const result = await api('sql', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ sql: sqlText, max_rows: Number(byId('sql-limit').value) || 100 }) });
        state.lastQueryResult = result; state.sqlSortCol = -1;
        byId('sql-copy-tsv').hidden = false; byId('sql-download-csv').hidden = false; byId('sql-result-filter').hidden = false;
        byId('compiled-preview').hidden = !result.compiledSql;
        if (result.compiledSql) byId('compiled-sql').replaceChildren(el('pre', result.compiledSql));
        status.textContent = result.returnedRows + ' rows in ' + fmtDuration(result.elapsedMs) + (result.truncated ? ' (truncated)' : '');
        renderQueryResult();
        state.queryHistory = [sqlText, ...state.queryHistory.filter(x => x !== sqlText)].slice(0, 8);
        byId('sql-history').hidden = !state.queryHistory.length;
        byId('sql-history-list').replaceChildren(...state.queryHistory.map(q => { const b = el('button', q.slice(0, 46), 'chip'); b.type = 'button'; b.addEventListener('click', () => { byId('query').value = q; }); return b; }));
      } catch (e) { status.className = 'error'; status.textContent = e.message; }
    }
    byId('sql-result-filter').addEventListener('input', ev => { state.sqlResultFilter = ev.target.value; renderQueryResult(); });
    byId('query-form').addEventListener('submit', ev => { ev.preventDefault(); runSQL(byId('query').value); });
    byId('query').addEventListener('keydown', event => {
      const cmd = event.metaKey || event.ctrlKey;
      const query = byId('query');
      const suggestions = byId('sql-completions');
      if (event.key === 'Escape') { suggestions.hidden = true; return; }
      if (event.key === 'Tab' && !event.shiftKey && !suggestions.hidden) {
        event.preventDefault(); suggestions.querySelector('button')?.click();
      } else if (cmd && event.key === 'Enter') {
        event.preventDefault(); runSQL(query.value);
      } else if (cmd && event.shiftKey && event.key.toLowerCase() === 'f') {
        event.preventDefault(); compilePreview(true);
      } else if (cmd && event.key === '/') {
        event.preventDefault();
        const start = query.value.lastIndexOf('\n', query.selectionStart - 1) + 1;
        const endLine = query.value.indexOf('\n', query.selectionEnd);
        const end = endLine < 0 ? query.value.length : endLine;
        const lines = query.value.slice(start, end).split('\n');
        const uncomment = lines.every(line => /^\s*--/.test(line));
        const text = lines.map(line => uncomment ? line.replace(/^(\s*)-- ?/, '$1') : '-- ' + line).join('\n');
        query.setRangeText(text, start, end, 'select');
        query.dispatchEvent(new Event('input'));
      }
    });
    async function compilePreview(apply) {
      const query = byId('query');
      const sql = query.value;
      try {
        const res = await api('sql/compile', {
          method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ sql })
        });
        const output = byId('compiled-sql');
        const diff = el('div', null, 'sql-preview-diff');
        for (const [label, text] of [['Original', sql], ['Formatted', res.sql]]) {
          const part = el('div'); part.append(el('strong', label), el('pre', text)); diff.append(part);
        }
        output.replaceChildren(diff);
        byId('compiled-preview').hidden = false;
        byId('query-status').textContent = res.changed === false ? 'SQL already formatted' : 'SQL preview';
        if (apply && query.value === sql) {
          query.value = res.sql; query.dispatchEvent(new Event('input'));
        }
      } catch (error) { toast(error.message, true); }
    }
    byId('sql-compile').addEventListener('click', () => compilePreview(false));
    function opCategory(name) {
      const n = String(name || '').toUpperCase();
      if (n.includes('SCAN')) return 'scan';
      if (n.includes('JOIN') || n.includes('CROSS_PRODUCT')) return 'join';
      if (n.includes('AGGREGATE') || n.includes('GROUP')) return 'agg';
      if (n.includes('FILTER')) return 'filter';
      if (n.includes('CTE')) return 'cte';
      return '';
    }
    function walkExplainStats(node, acc) {
      if (!node || typeof node !== 'object') return;
      acc.ops += 1;
      const t = Number(node.operator_timing ?? node.timing ?? 0);
      const card = Number(node.operator_cardinality ?? node.extra_info?.['Estimated Cardinality'] ?? 0);
      if (card > acc.maxRows) acc.maxRows = card;
      if (t >= acc.slowestTime && (t > 0 || !acc.slowest)) { acc.slowestTime = t; acc.slowest = node.operator_name || node.name || '-'; }
      acc.totalTime += t;
      for (const ch of node.children || []) walkExplainStats(ch, acc);
    }
    function flattenOperators(roots) {
      const rows = [];
      const visit = (node, parent, depth) => {
        if (!node || rows.length >= 400) return;
        const index = rows.length;
        rows.push({ node, parent, depth });
        for (const child of node.children || []) visit(child, index, depth + 1);
      };
      roots.forEach(node => visit(node, -1, 0));
      return rows;
    }
    function renderOperatorView(roots, flow) {
      const rows = flattenOperators(roots);
      const panel = el('div');
      const inspector = el('div', null, 'explain-inspector');
      const inspect = ({ node }) => {
        inspector.replaceChildren(el('strong', node.operator_name || node.name || 'Operator'));
        const details = { ...(node.extra_info || {}) };
        if (node.operator_cardinality != null) details['Actual rows'] = node.operator_cardinality;
        if (node.operator_timing != null) details['Time (ms)'] = node.operator_timing * 1000;
        inspector.append(el('pre', JSON.stringify(details, null, 2), 'explain-raw'));
      };
      if (flow) {
        const chart = el('div', null, 'explain-flow');
        const width = Math.max(440, ...rows.map(row => row.depth * 36 + 250));
        const svg = svgEl('svg', { viewBox: '0 0 ' + width + ' ' + (rows.length * 38 + 12), width, role: 'group', 'aria-label': 'Operator flow graph' });
        const position = (row, index) => [row.depth * 36 + 12, index * 38 + 6];
        rows.forEach((row, index) => {
          if (row.parent < 0) return;
          const [px, py] = position(rows[row.parent], row.parent);
          const [x, y] = position(row, index);
          svg.append(svgEl('path', { d: 'M ' + (px + 12) + ' ' + (py + 30) + ' V ' + (y + 15) + ' H ' + x }));
        });
        rows.forEach((row, index) => {
          const [x, y] = position(row, index);
          const group = svgEl('g', { transform: 'translate(' + x + ' ' + y + ')', role: 'button', tabindex: 0 });
          group.append(svgEl('rect', { width: 228, height: 30, rx: 4 }));
          const name = svgEl('text', { x: 10, y: 19 });
          name.textContent = row.node.operator_name || row.node.name || 'OPERATOR';
          group.append(name); svg.append(group);
          group.addEventListener('click', () => inspect(row));
          group.addEventListener('keydown', event => {
            if (event.key === 'Enter' || event.key === ' ') { event.preventDefault(); inspect(row); }
          });
        });
        chart.append(svg); panel.append(chart);
      } else {
        const tree = el('div', null, 'explain-tree');
        for (const row of rows) {
          const name = row.node.operator_name || row.node.name || 'OPERATOR';
          const line = el('div', null, 'explain-row');
          line.style.setProperty('--depth', (1.2 * row.depth) + 'rem');
          if (row.parent >= 0) line.dataset.branch = '';
          const button = el('button', name, 'explain-op ' + opCategory(name));
          button.type = 'button'; button.addEventListener('click', () => inspect(row));
          line.append(button);
          const cardinality = row.node.operator_cardinality ?? row.node.extra_info?.['Estimated Cardinality'];
          if (cardinality != null) line.append(el('span', fmtCount(cardinality) + ' rows', 'muted'));
          tree.append(line);
        }
        panel.append(tree);
      }
      if (rows.length) inspect(rows[0]);
      panel.append(inspector); return panel;
    }
    function renderExplainPlan() {
      const res = state.explainResult; if (!res) return;
      const target = byId('query-result');
      const card = el('div', null, 'surface-card explain-panel');
      const head = el('div', null, 'explain-head');
      head.append(el('strong', res.mode === 'analyze' ? 'Execution Plan (ANALYZE)' : 'Logical / Physical Plan (EXPLAIN)'));
      const toggle = el('div', null, 'segmented');
      for (const [k, lbl] of [['tree', 'Tree'], ['flow', 'Flow Graph'], ['raw', 'Raw JSON']]) {
        const b = el('button', lbl, state.explainView === k ? 'active' : ''); b.type = 'button';
        b.addEventListener('click', () => { state.explainView = k; renderExplainPlan(); });
        toggle.append(b);
      }
      head.append(toggle);
      card.append(head);
      const roots = Array.isArray(res.plan) ? res.plan : (res.plan ? [res.plan] : []);
      const acc = { ops: 0, totalTime: 0, maxRows: 0, slowest: '-', slowestTime: 0 };
      roots.forEach(r => walkExplainStats(r, acc));
      const kpis = el('div', null, 'cat-kpis');
      const addKpi = (k, v, s) => { const c = el('div', null, 'cat-kpi'); c.append(el('div', k, 'k'), el('div', v, 'v'), el('div', s, 's')); kpis.append(c); };
      addKpi('Operators', String(acc.ops), res.mode === 'analyze' ? 'actual execution' : 'estimated plan');
      addKpi('Peak Rows', fmtCount(acc.maxRows), 'operator cardinality');
      addKpi('Wall Time', fmtDuration(res.elapsedMs || 0), acc.totalTime > 0 ? (acc.totalTime * 1000).toFixed(1) + ' ms op sum' : 'no timings (use Analyze)');
      addKpi('Heaviest Op', acc.slowest || '-', acc.slowestTime > 0 ? (acc.slowestTime * 1000).toFixed(2) + ' ms' : 'plan only');
      card.append(kpis);
      if (state.explainView === 'raw' || !roots.length) {
        card.append(el('pre', res.plan ? JSON.stringify(res.plan, null, 2) : (res.rawText || 'No plan.'), 'explain-raw'));
      } else {
        card.append(renderOperatorView(roots, state.explainView === 'flow'));
      }
      target.replaceChildren(card);
    }
    async function runExplain(analyze) {
      const sqlText = byId('query').value;
      const status = byId('query-status'); byId('query-result').replaceChildren();
      status.className = 'muted'; status.textContent = analyze ? 'Analyzing...' : 'Planning...';
      try {
        const res = await api('sql/explain', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ sql: sqlText, analyze: !!analyze }) });
        state.explainResult = res; state.explainView = 'tree';
        byId('sql-copy-tsv').hidden = true; byId('sql-download-csv').hidden = true; byId('sql-result-filter').hidden = true;
        byId('compiled-preview').hidden = !res.compiledSql;
        if (res.compiledSql) byId('compiled-sql').replaceChildren(el('pre', res.compiledSql));
        status.textContent = (analyze ? 'Analyzed' : 'Planned') + ' in ' + fmtDuration(res.elapsedMs || 0);
        renderExplainPlan();
      } catch (e) { status.className = 'error'; status.textContent = e.message; }
    }
    byId('sql-explain').addEventListener('click', () => runExplain(false));
    byId('sql-analyze').addEventListener('click', () => runExplain(true));
    byId('sql-copy-tsv').addEventListener('click', async () => { const r = state.lastQueryResult; if (!r) return; await navigator.clipboard.writeText([r.columns.map(c => c.name).join('\t'), ...r.rows.map(row => row.map(v => v == null ? '' : String(v)).join('\t'))].join('\n')); toast('Copied TSV'); });
    byId('sql-download-csv').addEventListener('click', () => { const r = state.lastQueryResult; if (!r) return; const esc = v => '"' + String(v ?? '').replace(/"/g, '""') + '"'; const url = URL.createObjectURL(new Blob([[r.columns.map(c => esc(c.name)).join(','), ...r.rows.map(row => row.map(esc).join(','))].join('\n')], { type: 'text/csv' })); const a = el('a'); a.href = url; a.download = 'arisoo-query.csv'; a.click(); URL.revokeObjectURL(url); });

    // Tenants & Operations (Cluster, Secrets, Variables, XCom, Storage)
    function renderTenants(tenants) {
      byId('tenant-count').textContent = tenants.length + (tenants.length === 1 ? ' tenant' : ' tenants');
      byId('tenant-list').replaceChildren(...tenants.map(id => {
        const c = el('article', null, 'card surface-card');
        const top = el('div', null, 'card-top');
        top.append(el('strong', id), statusPill(id === 'shared' ? 'ok' : 'fresh'));
        c.append(top, el('div', id === 'shared' ? 'Read-only shared lake catalog (lake)' : 'Isolated tenant catalog (lake_' + id + ')', 'muted'));
        return c;
      }));
    }
    function renderSources(sources) {
      const target = byId('source-list');
      if (!sources.length) {
        const c = el('article', null, 'card surface-card');
        const top = el('div', null, 'card-top'); top.append(el('strong', 'Primary: ' + (state.health?.storage_engine || 'ducklake')), statusPill('ok'));
        c.append(top, el('div', 'External pluggable storage engine attached through DuckDB.', 'muted'));
        target.replaceChildren(c); return;
      }
      target.replaceChildren(...sources.map(s => {
        const c = el('article', null, 'card surface-card');
        const top = el('div', null, 'card-top'); top.append(el('strong', s.name), el('span', s.kind, 'pill info'));
        c.append(top, el('div', s.readOnly ? 'Read-only federation' : 'Read/write federation', 'muted'));
        return c;
      }));
    }

    function setOpsSubTab(tab) {
      state.opsSubTab = tab;
      for (const b of byId('ops-subtabs').querySelectorAll('button')) b.classList.toggle('active', b.dataset.subtab === tab);
      for (const p of ['cluster', 'secrets', 'variables', 'xcom', 'storage']) byId('ops-pane-' + p).hidden = (p !== tab);
      if (tab === 'secrets') loadSecrets();
      if (tab === 'variables') loadVariables();
      if (tab === 'xcom') loadXCom();
    }
    for (const b of byId('ops-subtabs').querySelectorAll('button')) b.addEventListener('click', () => setOpsSubTab(b.dataset.subtab));

    async function loadSecrets() {
      try {
        const [secrets, namespaces] = await Promise.all([
          api('secrets'),
          api('secrets/namespaces').catch(() => ['arisoo']),
        ]);
        state.secrets = secrets;
        state.secretNamespaces = Array.isArray(namespaces) && namespaces.length ? namespaces : ['arisoo'];
        table(byId('secrets-list'), ['Secret Name', 'Namespace', 'Source', 'Status', 'Actions'],
          state.secrets.map(s => {
            const act = el('div', null, 'toolbar');
            const rot = el('button', 'Rotate', 'btn ghost sm'); rot.type = 'button';
            rot.addEventListener('click', () => openSecretDrawer(s.name, s.namespace));
            const del = el('button', 'Delete', 'btn danger sm'); del.type = 'button';
            del.addEventListener('click', async () => {
              if (!confirm('Delete secret "' + s.name + '" from ' + s.namespace + '?')) return;
              try { await api('secrets/delete', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: s.name, namespace: s.namespace }) }); toast('Deleted ' + s.name); loadSecrets(); }
              catch (e) { toast(e.message, true); }
            });
            act.append(rot, del);
            return [el('span', s.name, 'mono'), el('span', s.namespace, 'pill'), s.source, statusPill('ok'), act];
          }), 'No secrets found in macOS Keychain.');
      } catch (e) { message(byId('secrets-list'), e.message, true); }
    }
    function openSecretDrawer(presetName = '', presetNS = '') {
      const namespaces = state.secretNamespaces && state.secretNamespaces.length ? state.secretNamespaces : ['arisoo'];
      const selectedNS = presetNS && namespaces.includes(presetNS) ? presetNS : namespaces[0];
      const form = el('form'); form.style.display = 'flex'; form.style.flexDirection = 'column'; form.style.gap = '.65rem';
      const nLbl = el('label', 'Secret Name', 'field'); const name = el('input'); name.type = 'text'; name.value = presetName; name.required = true; name.placeholder = 'postgres_password'; nLbl.append(name);
      const nsLbl = el('label', 'Keychain Namespace', 'field'); const ns = el('select');
      namespaces.forEach(v => { const o = el('option', v); o.value = v; ns.append(o); }); ns.value = selectedNS; nsLbl.append(ns);
      const vLbl = el('label', 'Secret Value (write-only, never shown again)', 'field'); const val = el('input'); val.type = 'password'; val.required = true; vLbl.append(val);
      const sub = el('button', 'Save to macOS Keychain', 'btn primary'); sub.type = 'submit';
      form.append(nLbl, nsLbl, vLbl, sub);
      form.addEventListener('submit', async ev => {
        ev.preventDefault();
        try { await api('secrets', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: name.value.trim(), value: val.value, namespace: ns.value }) }); closeDrawer(); toast('Saved secret ' + name.value.trim()); loadSecrets(); }
        catch (e) { toast(e.message, true); }
      });
      openDrawer(presetName ? 'Rotate Secret: ' + presetName : 'Add Secret', form);
    }
    byId('secret-add-btn').addEventListener('click', () => openSecretDrawer());

    async function loadVariables() {
      try {
        state.variables = await api('variables');
        table(byId('variables-list'), ['Key', 'Value', 'Description', 'Updated', 'Actions'],
          state.variables.map(v => {
            const act = el('div', null, 'toolbar');
            const edit = el('button', 'Edit', 'btn ghost sm'); edit.type = 'button';
            edit.addEventListener('click', () => openVariableDrawer(v));
            const del = el('button', 'Delete', 'btn danger sm'); del.type = 'button';
            del.addEventListener('click', async () => {
              try { await api('variables/delete', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ key: v.key }) }); toast('Deleted ' + v.key); loadVariables(); }
              catch (e) { toast(e.message, true); }
            });
            act.append(edit, del);
            return [el('span', v.key, 'mono'), el('span', v.value, 'mono'), v.description || '-', relTime(v.updatedAt), act];
          }), 'No runtime variables stored yet.');
      } catch (e) { message(byId('variables-list'), e.message, true); }
    }
    function openVariableDrawer(existing = null) {
      const form = el('form'); form.style.display = 'flex'; form.style.flexDirection = 'column'; form.style.gap = '.65rem';
      const kLbl = el('label', 'Key', 'field'); const key = el('input'); key.type = 'text'; key.value = existing?.key || ''; key.required = true; kLbl.append(key);
      const vLbl = el('label', 'Value', 'field'); const val = el('textarea'); val.rows = 3; val.value = existing?.value || ''; vLbl.append(val);
      const dLbl = el('label', 'Description (optional)', 'field'); const desc = el('input'); desc.type = 'text'; desc.value = existing?.description || ''; dLbl.append(desc);
      const sub = el('button', 'Save Variable', 'btn primary'); sub.type = 'submit';
      form.append(kLbl, vLbl, dLbl, sub);
      form.addEventListener('submit', async ev => {
        ev.preventDefault();
        try { await api('variables', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ key: key.value.trim(), value: val.value, description: desc.value || null }) }); closeDrawer(); toast('Saved ' + key.value.trim()); loadVariables(); }
        catch (e) { toast(e.message, true); }
      });
      openDrawer(existing ? 'Edit Variable' : 'Add Variable', form);
    }
    byId('var-add-btn').addEventListener('click', () => openVariableDrawer());

    async function loadXCom() {
      try {
        state.xcom = await api('xcom?limit=200');
        renderXComList();
      } catch (e) { message(byId('xcom-list'), e.message, true); }
    }
    function renderXComList() {
      const needle = (byId('xcom-filter').value || '').toLowerCase();
      const rows = state.xcom.filter(x => !needle || (x.dagID + ' ' + x.taskID + ' ' + x.key).toLowerCase().includes(needle));
      table(byId('xcom-list'), ['DAG', 'Task', 'Key', 'Run', 'Value', 'Created', 'Action'],
        rows.map(x => {
          const del = el('button', 'Delete', 'btn danger sm'); del.type = 'button';
          del.addEventListener('click', async () => {
            try { await api('xcom/delete', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ dagID: x.dagID, runID: x.runID, taskID: x.taskID, key: x.key }) }); toast('Removed XCom ' + x.key); loadXCom(); }
            catch (e) { toast(e.message, true); }
          });
          return [el('span', x.dagID, 'pill'), el('span', x.taskID, 'mono'), el('span', x.key, 'mono'), x.runID.slice(0, 10), el('span', JSON.stringify(x.value), 'mono'), relTime(x.createdAt), del];
        }), 'No XCom entries yet.');
    }
    byId('xcom-filter').addEventListener('input', renderXComList);
    byId('xcom-add-btn').addEventListener('click', () => {
      const form = el('form'); form.style.display = 'flex'; form.style.flexDirection = 'column'; form.style.gap = '.65rem';
      const dLbl = el('label', 'DAG ID', 'field'); const d = el('input'); d.type = 'text'; d.value = 'ops'; d.required = true; dLbl.append(d);
      const tLbl = el('label', 'Task ID', 'field'); const t = el('input'); t.type = 'text'; t.value = 'manual'; t.required = true; tLbl.append(t);
      const kLbl = el('label', 'Key', 'field'); const k = el('input'); k.type = 'text'; k.placeholder = 'date_from'; k.required = true; kLbl.append(k);
      const vLbl = el('label', 'JSON Value', 'field'); const v = el('textarea'); v.rows = 3; v.value = '"2026-12-22"'; vLbl.append(v);
      const sub = el('button', 'Push XCom', 'btn primary'); sub.type = 'submit';
      form.append(dLbl, tLbl, kLbl, vLbl, sub);
      form.addEventListener('submit', async ev => {
        ev.preventDefault();
        try { const parsed = JSON.parse(v.value); await api('xcom', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ dagID: d.value.trim(), taskID: t.value.trim(), key: k.value.trim(), value: parsed }) }); closeDrawer(); toast('Pushed XCom ' + k.value.trim()); loadXCom(); }
        catch (e) { toast(e.message, true); }
      });
      openDrawer('Push XCom Value', form);
    });

    const snippets = [
      ['Swift @DAGBuilder', "let dag = ArisooDAG(\"daily\", domain: \"ops\", schedule: \"0 0 6 * * *\") {\n  DAGTask.swift(\"extract\") { ctx, _ in\n    try await ctx.pushXCom(key: \"rows\", value: .integer(42))\n    return .init(ok: true, exitCode: 0)\n  }\n  DAGTask.sqlQuery(\"transform\", sql: \"SELECT 1\").after(\"extract\")\n}"],
      ['ArisooSession + DataFrame', "let session = try ArisooSession.builder.engine(engine).catalog(\"lake\").build()\nlet df = session.table(\"fin.transactions\")\n  .filter(col(\"amount\") > 1000 && col(\"category\").isNotNull)\nlet batch = try await df.collectColumnar()"],
      ['ArisooSQL + DuckDB', "DECLARE $days AS INT = 7;\n$recent = SELECT * FROM ref('ops.host_metrics') LIMIT 100;\nSELECT * WITHOUT (dim) FROM $recent"],
    ];
    function renderSnippets() {
      byId('ops-snippet-tabs').replaceChildren(...snippets.map(([title], i) => {
        const b = el('button', title, i === state.activeSnippet ? 'active' : ''); b.type = 'button';
        b.addEventListener('click', () => { state.activeSnippet = i; renderSnippets(); });
        return b;
      }));
      const [title, code] = snippets[state.activeSnippet];
      const card = el('div', null, 'snippet-card surface-card');
      const head = el('div', null, 'snippet-head');
      const copy = el('button', 'Copy', 'btn ghost sm'); copy.type = 'button';
      copy.addEventListener('click', async () => { await navigator.clipboard.writeText(code); toast('Copied ' + title); });
      head.append(el('h3', title), copy); card.append(head, el('pre', code, 'code'));
      byId('ops-snippets').replaceChildren(card);
    }
    renderSnippets();

    async function loadOperations() {
      try {
        const [info, runs] = await Promise.all([api('system'), api('runs?limit=60')]);
        state.system = info; state.runs = runs;
        byId('ops-system').replaceChildren(...[
          ['Version', 'v' + info.version, info.project],
          ['Storage Engine', info.storageEngine, 'Catalog: ' + info.catalogAlias],
          ['Timezone', info.timezone, info.modelsCount + ' models / ' + info.auditsCount + ' audits'],
          ['Free Memory', numFmt.format(info.availableMemoryMB) + ' MB', info.jobsCount + ' jobs / ' + info.tenantsCount + ' tenants'],
        ].map(([k, v, sub]) => { const c = el('div', null, 'kpi surface-card'); c.append(el('div', k, 'kpi-label'), el('div', v, 'kpi-val'), el('div', sub, 'kpi-sub')); return c; }));
        const poolObj = info.pools || {};
        byId('ops-pools').replaceChildren(...Object.keys(poolObj).sort().map(name => {
          const limit = Math.max(1, Number(poolObj[name]) || 1);
          const running = state.runs.filter(r => r.pool === name && r.status === 'running').length;
          const card = el('div', null, 'pool-card surface-card');
          const top = el('div', null, 'card-top'); top.append(el('strong', name), el('span', running + ' / ' + limit + ' active', 'pill'));
          const bar = el('div', null, 'pool-bar'); const fill = el('div', null, 'pool-fill'); fill.style.width = Math.min(100, Math.round((running / limit) * 100)) + '%'; bar.append(fill);
          card.append(top, bar); return card;
        }));
        byId('ops-runtimes').replaceChildren(...(info.runtimes || []).map(rt => {
          const c = el('article', null, 'card surface-card');
          const top = el('div', null, 'card-top'); top.append(el('strong', rt.runtime + (rt.recommended ? ' (Recommended)' : '')), statusPill(rt.available ? 'available' : 'disabled'));
          c.append(top, el('div', rt.version || 'Not detected', 'muted')); return c;
        }));
      } catch (e) { message(byId('ops-status'), e.message, true); }
    }
    byId('ops-refresh').addEventListener('click', loadOperations);
    byId('ops-maintenance').addEventListener('click', async ev => {
      const b = ev.currentTarget; b.disabled = true;
      try { const res = await api('ops/maintenance', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ deleteThreshold: Number(byId('ops-del-thresh').value) || 0.25, expireDays: Number(byId('ops-expire-days').value) || 2 }) }); toast('Maintenance completed'); byId('ops-status').replaceChildren(el('pre', JSON.stringify(res, null, 2), 'code')); }
      catch (e) { toast(e.message, true); } finally { b.disabled = false; }
    });
    byId('ops-vacuum').addEventListener('click', async ev => {
      const b = ev.currentTarget; b.disabled = true;
      try { const res = await api('ops/vacuum', { method: 'POST' }); toast('Vacuum completed'); byId('ops-status').replaceChildren(el('pre', JSON.stringify(res, null, 2), 'code')); }
      catch (e) { toast(e.message, true); } finally { b.disabled = false; }
    });

    // Command Palette
    function buildCmdList(q) {
      const needle = (q || '').toLowerCase().trim(), items = [];
      const push = (group, label, meta, action) => {
        if (needle && !label.toLowerCase().includes(needle) && !group.toLowerCase().includes(needle) && !(meta || '').toLowerCase().includes(needle)) return;
        items.push({ group, label, meta, action });
      };
      for (const [id, lbl] of Object.entries(tabLabels)) push('Views', lbl, 'Switch tab', () => selectTab(byId('tab-' + id)));
      push('Admin', 'Secrets (Keychain)', 'Operations', () => { selectTab(byId('tab-operations')); setOpsSubTab('secrets'); });
      push('Admin', 'Variables', 'Operations', () => { selectTab(byId('tab-operations')); setOpsSubTab('variables'); });
      push('Admin', 'XCom Browser', 'Operations', () => { selectTab(byId('tab-operations')); setOpsSubTab('xcom'); });
      push('Actions', 'Run All Audits', 'POST /api/audits/run', () => { selectTab(byId('tab-models')); byId('models-audit').click(); });
      push('Actions', 'Toggle Theme', 'Auto / Light / Dark', () => byId('theme-toggle').click());
      for (const j of state.jobs.slice(0, 60)) push('Jobs', j.id, j.kind + ' / ' + j.pool, () => openJobDetail(j.id, null, 'grid'));
      for (const m of state.models.slice(0, 60)) push('Models', m.name, m.kind, () => { state.dagSelected = m.name; state.dagViewMode = 'focus'; selectTab(byId('tab-dag')); });
      return items.slice(0, 36);
    }
    function renderCmdResults() {
      const wrap = byId('cmd-results');
      if (!state.cmdItems.length) { message(wrap, 'No matches.'); return; }
      const nodes = []; let lastGroup = '';
      state.cmdItems.forEach((item, idx) => {
        if (item.group !== lastGroup) { lastGroup = item.group; nodes.push(el('div', item.group, 'cmd-group')); }
        const b = el('button', null, 'cmd-item' + (idx === state.cmdActive ? ' active' : '')); b.type = 'button';
        b.append(el('span', item.label, 'mono'), el('span', item.meta || '', 'subtle'));
        b.addEventListener('click', () => { closeCmd(); item.action(); });
        nodes.push(b);
      });
      wrap.replaceChildren(...nodes);
    }
    function openCmd() { byId('cmd-backdrop').hidden = false; byId('cmd-input').value = ''; state.cmdActive = 0; state.cmdItems = buildCmdList(''); renderCmdResults(); byId('cmd-input').focus(); }
    function closeCmd() { byId('cmd-backdrop').hidden = true; }
    byId('cmd-open').addEventListener('click', openCmd);
    byId('cmd-backdrop').addEventListener('click', ev => { if (ev.target === byId('cmd-backdrop')) closeCmd(); });
    byId('cmd-input').addEventListener('input', ev => { state.cmdActive = 0; state.cmdItems = buildCmdList(ev.target.value); renderCmdResults(); });
    byId('cmd-input').addEventListener('keydown', ev => {
      if (ev.key === 'ArrowDown') { ev.preventDefault(); state.cmdActive = Math.min(state.cmdItems.length - 1, state.cmdActive + 1); renderCmdResults(); }
      else if (ev.key === 'ArrowUp') { ev.preventDefault(); state.cmdActive = Math.max(0, state.cmdActive - 1); renderCmdResults(); }
      else if (ev.key === 'Enter' && state.cmdItems[state.cmdActive]) { ev.preventDefault(); const act = state.cmdItems[state.cmdActive].action; closeCmd(); act(); }
      else if (ev.key === 'Escape') closeCmd();
    });
    window.addEventListener('keydown', ev => {
      if ((ev.metaKey || ev.ctrlKey) && ev.key.toLowerCase() === 'k') { ev.preventDefault(); if (byId('cmd-backdrop').hidden) openCmd(); else closeCmd(); return; }
      if (ev.key === 'Escape') { closeCmd(); closeDrawer(); return; }
      const tag = (ev.target?.tagName || '').toLowerCase();
      if (['input', 'textarea', 'select'].includes(tag) || ev.metaKey || ev.ctrlKey || ev.altKey) return;
      if (ev.key === '[') applyRail(!shell.classList.contains('rail-collapsed'));
      else if (ev.key.toLowerCase() === 'r') loaders[state.activeTab]?.();
      else if (/^[1-7]$/.test(ev.key) && tabs[Number(ev.key) - 1]) selectTab(tabs[Number(ev.key) - 1]);
    });

    // Tabs & Loaders
    const tabs = Array.from(document.querySelectorAll('[role=tab]'));
    let memoryNamespace = '';
    let memoryRequest = 0;
    async function loadMemory() {
      const request = ++memoryRequest;
      const results = byId('memory-results');
      const namespaces = byId('memory-namespaces');
      const q = byId('memory-query').value;
      const archived = byId('memory-filter').value === 'archived';
      const params = new URLSearchParams({ q, archived: String(archived) });
      try {
        const records = await api('memory?' + params);
        if (request !== memoryRequest) return;
        const tree = new Map();
        for (const record of records) {
          let current = tree;
          for (const part of record.namespace.split('/').filter(Boolean)) {
            if (!current.has(part)) current.set(part, new Map());
            current = current.get(part);
          }
        }
        const filter = (name, path) => {
          const button = el('button', name, 'chip' + (memoryNamespace === path ? ' active' : ''));
          button.type = 'button';
          button.addEventListener('click', () => { memoryNamespace = path; loadMemory(); });
          return button;
        };
        function branch(children, prefix) {
          const container = el('div', null, 'memory-namespace');
          for (const [name, nodes] of [...children].sort(([a], [b]) => a.localeCompare(b))) {
            const path = prefix ? prefix + '/' + name : name;
            const item = el('div'); item.append(filter(name, path));
            if (nodes.size) item.append(branch(nodes, path));
            container.append(item);
          }
          return container;
        }
        namespaces.replaceChildren(filter('All namespaces', ''), branch(tree, ''));
        const visible = records.filter(record => !memoryNamespace || record.namespace === memoryNamespace
          || record.namespace.startsWith(memoryNamespace + '/'));
        const cards = el('div', null, 'memory-entries');
        for (const record of visible) {
          const card = el('article', null, 'surface-card card');
          card.append(el('h3', record.title), el('p', record.namespace, 'muted'), el('p', record.content));
          const actions = el('div', null, 'toolbar');
          if (record.evidence_ref) {
            const link = el('a', 'View evidence in SQL Explorer', 'btn ghost sm');
            link.href = '#sql';
            link.addEventListener('click', event => {
              event.preventDefault();
              const id = record.evidence_ref.replace(/^doc:/, '').replaceAll("'", "''");
              openInSQLExplorer("SELECT e.document_id, e.digest, e.kind FROM raw.docs__evidence e "
                + "JOIN raw.docs__heads h USING (tenant, domain, document_id, digest) "
                + "WHERE e.revoked IS FALSE AND h.revoked IS FALSE AND e.document_id = '" + id + "'", 'Evidence');
            });
            actions.append(link);
          }
          if (!record.archived) {
            const revise = el('button', 'Revise', 'btn sm');
            const archive = el('button', 'Archive', 'btn ghost sm');
            const save = async (archive, content) => {
              try {
                await api('memory/revise', {
                  method: 'POST', headers: { 'Content-Type': 'application/json' },
                  body: JSON.stringify({ id: record.id, revision: record.revision, archive, content }),
                });
                await loadMemory();
              } catch (error) { toast(error.message, true); }
            };
            revise.addEventListener('click', () => {
              const form = el('form');
              const editor = el('textarea');
              editor.value = record.content; editor.required = true; editor.maxLength = 16384;
              editor.setAttribute('aria-label', 'Revised memory content');
              const submit = el('button', 'Save revision', 'btn primary sm'); submit.type = 'submit';
              form.append(editor, submit);
              form.addEventListener('submit', event => { event.preventDefault(); save(false, editor.value); });
              revise.disabled = true; card.append(form); editor.focus();
            });
            archive.addEventListener('click', () => {
              if (window.confirm('Archive this memory entry?')) save(true);
            });
            actions.append(revise, archive);
          }
          card.append(actions); cards.append(card);
        }
        results.replaceChildren(cards.childNodes.length ? cards : el('p', 'No matching memory.', 'muted'));
      } catch (error) { if (request === memoryRequest) message(results, error.message, true); }
    }
    let memoryTimer;
    byId('memory-query').addEventListener('input', () => {
      clearTimeout(memoryTimer); memoryTimer = setTimeout(loadMemory, 150);
    });
    byId('memory-filter').addEventListener('change', loadMemory);

    const loaders = {
      async overview() {
        try {
          const [h, f, r, j] = await Promise.all([api('health'), api('freshness'), api('runs?limit=120'), api('jobs')]);
          state.health = h; state.freshness = f; state.runs = r; state.jobs = j;
          renderHealth(h); renderHealthStrip(); renderKPIsAndBar(); renderActivity(); renderFreshness(); renderOverviewRuns(); updateNavBadges();
        } catch (e) { message(byId('runs'), e.message, true); }
      },
      async dag() {
        try { drawGraph(await api('lineage')); fitDag(); }
        catch (e) { message(byId('lineage'), e.message, true); }
      },
      async jobs() {
        try {
          const [j, r, d, x] = await Promise.all([api('jobs'), api('runs?limit=240'), api('dags'), api('xcom?limit=100')]);
          state.jobs = j; state.runs = r; state.dags = d; state.xcom = x; renderJobView(); updateNavBadges();
        } catch (e) { message(byId('job-list'), e.message, true); }
      },
      async models() {
        try {
          const [m, f, a] = await Promise.all([api('models'), api('freshness'), api('audits')]);
          state.models = m; state.freshness = f; state.audits = a; renderModelsView(); updateNavBadges();
        } catch (e) { message(byId('model-list'), e.message, true); }
      },
      sql() { loadCatalog(); },
      memory() { loadMemory(); },
      async tenants() {
        try { const [t, s] = await Promise.all([api('tenants'), api('sources')]); renderTenants(t); renderSources(s); }
        catch (e) { message(byId('tenant-list'), e.message, true); }
      },
      operations() { loadOperations(); setOpsSubTab(state.opsSubTab); },
    };
    byId('overview-refresh').addEventListener('click', loaders.overview);
    function selectTab(tab, runLoader = true) {
      for (const button of tabs) {
        const selected = button === tab;
        button.tabIndex = selected ? 0 : -1;
        button.setAttribute('aria-selected', String(selected));
        byId(button.getAttribute('aria-controls')).hidden = !selected;
      }
      state.activeTab = tab.getAttribute('aria-controls');
      updateBreadcrumb();
      if (runLoader) loaders[state.activeTab]?.();
    }
    for (const [index, tab] of tabs.entries()) {
      tab.addEventListener('click', () => selectTab(tab));
      tab.addEventListener('keydown', ev => {
        const last = tabs.length - 1;
        const dest = { ArrowUp: index === 0 ? last : index - 1, ArrowDown: index === last ? 0 : index + 1, ArrowLeft: index === 0 ? last : index - 1, ArrowRight: index === last ? 0 : index + 1, Home: 0, End: last }[ev.key];
        if (dest === undefined) return;
        ev.preventDefault(); tabs[dest].focus(); selectTab(tabs[dest]);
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
      const pill = byId('health'); pill.className = 'pill bad'; pill.replaceChildren(el('span', null, 'dot'), el('span', 'offline'));
    });
    api('tenants').then(renderTenants).catch(() => { byId('tenant-count').textContent = 'Tenants n/a'; });
    loaders.overview();
    """#
}
