enum EmbeddedUIScript {
  static let js = #"""
    const byId = id => document.getElementById(id);
    const numFmt = new Intl.NumberFormat(undefined, { maximumFractionDigits: 1 });
    const state = {
      health: null,
      system: null,
      runs: [],
      jobs: [],
      models: [],
      audits: [],
      auditResults: null,
      planLines: null,
      freshness: [],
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
      dagSchema: '',
      dagFocus: 'full',
      dagInspectorTab: 'details',
      dagZoom: 0.9,
      dagPan: { x: 24, y: 24 },
      dagSelected: null,
      modelSubTab: 'models',
      modelSchema: '',
      modelKind: '',
      modelFresh: '',
      sqlTabs: [],
      activeSqlTab: 0,
      lastQueryResult: null,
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

    function fmtDuration(ms) {
      if (ms == null || Number.isNaN(Number(ms))) return '—';
      const v = Number(ms);
      if (v < 1000) return numFmt.format(v) + ' ms';
      if (v < 60000) return numFmt.format(v / 1000) + ' s';
      const m = Math.floor(v / 60000);
      const s = Math.round((v % 60000) / 1000);
      return m + 'm ' + s + 's';
    }

    function relTime(iso) {
      if (!iso) return '—';
      const diff = (Date.now() - new Date(iso).getTime()) / 1000;
      if (Number.isNaN(diff)) return '—';
      if (diff < 60) return Math.max(0, Math.round(diff)) + 's ago';
      if (diff < 3600) return Math.round(diff / 60) + 'm ago';
      if (diff < 86400) return Math.round(diff / 3600) + 'h ago';
      return Math.round(diff / 86400) + 'd ago';
    }

    function shortClock(iso) {
      if (!iso) return '';
      const d = new Date(iso);
      if (Number.isNaN(d.getTime())) return '';
      return d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    }

    function jobNamespace(id) {
      const idx = String(id || '').indexOf('/');
      return idx > 0 ? id.slice(0, idx) : 'core';
    }

    function table(target, columns, rows, empty, onRowClick, opts = {}) {
      if (!rows.length) { message(target, empty); return; }
      const wrap = el('div', null, 'surface glass scroll');
      const tbl = el('table');
      const hr = tbl.createTHead().insertRow();
      columns.forEach((col, ci) => {
        const th = el('th', col);
        th.scope = 'col';
        if (opts.onSort) {
          th.className = 'sortable';
          if (opts.sortCol === ci) th.textContent = col + (opts.sortAsc ? ' ▲' : ' ▼');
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
      if (state.activeTab !== 'jobs') {
        selectTab(byId('tab-jobs'), false);
      }
      updateBreadcrumb();
      loaders.jobs();
    }

    function showRunDrawer(run) {
      if (state.jobs.some(j => j.id === run.jobID)) {
        openJobDetail(run.jobID, run.runID, 'grid');
        return;
      }
      const box = el('div');
      const meta = el('div', null, 'cards');
      const addMeta = (k, v) => {
        const c = el('div', null, 'card glass');
        c.append(el('div', k, 'kpi-label'), v instanceof Node ? v : el('strong', v == null ? '—' : String(v)));
        meta.append(c);
      };
      addMeta('Job', run.jobID);
      addMeta('Status', statusPill(run.status));
      addMeta('Pool / Trigger', run.pool + ' / ' + run.trigger);
      addMeta('Duration', fmtDuration(run.durationMs));
      addMeta('Started', run.startedAt ? new Date(run.startedAt).toLocaleString() : '—');
      addMeta('Exit Code', run.exitCode == null ? '—' : String(run.exitCode));
      box.append(meta);
      box.append(buildLogViewer(run));
      openDrawer('Run · ' + run.jobID, box);
    }

    function updateBreadcrumb() {
      const bc = byId('breadcrumb');
      const parts = ['Arisoo', tabLabels[state.activeTab] || state.activeTab];
      if (state.activeTab === 'jobs' && state.selectedJobId) parts.push(state.selectedJobId);
      bc.textContent = parts.join(' / ');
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

    // Theme & Sidebar Persistence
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

    const shell = byId('app-shell');
    function applyRail(collapsed) {
      shell.classList.toggle('rail-collapsed', collapsed);
      localStorage.setItem('arisoo-rail', collapsed ? '1' : '0');
    }
    applyRail(localStorage.getItem('arisoo-rail') === '1');
    byId('rail-toggle').addEventListener('click', () => applyRail(!shell.classList.contains('rail-collapsed')));

    // Auto-refresh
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

    // Duration sparkbars helper
    function durationSpark(runsList, maxBars, onPick) {
      const slice = runsList.slice(0, maxBars).reverse();
      const maxDur = Math.max(100, ...slice.map(r => Number(r.durationMs || 0)));
      const strip = el('div', null, 'spark');
      for (const r of slice) {
        const bar = el('i', null, r.status);
        const h = Math.max(5, Math.min(22, Math.round(5 + (Math.sqrt(Math.max(0, Number(r.durationMs || 0))) / Math.sqrt(maxDur)) * 17)));
        bar.style.height = h + 'px';
        bar.title = r.status + ' · ' + fmtDuration(r.durationMs) + ' · ' + new Date(r.startedAt).toLocaleString();
        if (onPick) {
          bar.style.cursor = 'pointer';
          bar.addEventListener('click', ev => { ev.stopPropagation(); onPick(r); });
        }
        strip.append(bar);
      }
      return strip;
    }

    // Overview (Airflow 3.0+ Home)
    function filteredWindowRuns() {
      const runs = state.runs || [];
      if (state.overviewWindow === 'all') return runs;
      const hrs = Number(state.overviewWindow);
      const cutoff = Date.now() - hrs * 3600 * 1000;
      return runs.filter(r => r.startedAt && new Date(r.startedAt).getTime() >= cutoff);
    }

    function renderHealthStrip() {
      const h = state.health || {};
      const ok = (h.status || 'ok') === 'ok';
      const activeJobs = state.jobs.length ? state.jobs.filter(j => j.enabled !== false).length : (h.jobs_count ?? '—');
      const tiles = [
        ['Control Plane', ok ? 'Healthy' : (h.status || 'Offline'), ok ? 'ok' : 'bad'],
        ['Catalog Engine', (h.storage_engine || 'ducklake') + ' · ' + (h.catalog_alias || 'lake'), 'ok'],
        ['Scheduler', activeJobs + ' active jobs', 'running'],
        ['Memory Headroom', h.available_memory_mb ? numFmt.format(h.available_memory_mb) + ' MB' : '—', (h.available_memory_mb || 9999) > 2048 ? 'ok' : 'warn'],
      ];
      byId('health-strip').replaceChildren(...tiles.map(([name, val, tone]) => {
        const t = el('div', null, 'health-tile glass');
        const meta = el('div', null, 'ht-meta');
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
      const rate = terminal ? Math.round((succeeded / terminal) * 100) + '%' : '—';
      const durs = runs.map(r => r.durationMs).filter(v => v != null);
      const avgDur = durs.length ? durs.reduce((a, b) => a + b, 0) / durs.length : null;
      const stale = state.freshness.filter(f => f.isStale).length;
      const freshCount = state.freshness.length - stale;

      const cards = [
        ['Success Rate', rate, succeeded + '/' + terminal + ' terminal runs', () => { state.runsStatusFilter = 'succeeded'; renderOverviewRuns(); }],
        ['Failed Runs', String(failed), failed ? 'Click to triage failures' : 'All clear', () => { state.runsStatusFilter = failed ? 'failed' : ''; renderOverviewRuns(); }],
        ['SQL Models', String(h.models_count ?? state.models.length), (h.jobs_count ?? state.jobs.length) + ' schedules', () => selectTab(byId('tab-models'))],
        ['Freshness SLAs', freshCount + '/' + state.freshness.length, stale ? stale + ' stale · click to view' : 'All fresh', () => { state.freshnessStaleOnly = stale > 0; syncStaleToggle(); renderFreshness(); }],
        ['Avg Duration', fmtDuration(avgDur), runs.length + ' runs in window', () => openJobDetail(state.jobs[0]?.id || '', null, 'gantt')],
      ];
      byId('kpi-grid').replaceChildren(...cards.map(([label, val, sub, onClick]) => {
        const b = el('button', null, 'kpi glass');
        b.type = 'button';
        b.append(el('span', label, 'kpi-label'), el('span', val, 'kpi-val'), el('span', sub, 'kpi-sub'));
        b.addEventListener('click', onClick);
        return b;
      }));

      // Segmented hydraulic status bar
      const segCard = byId('seg-card');
      const head = el('div', null, 'seg-head');
      head.append(el('strong', 'Execution Health Flow'), el('span', runs.length + ' attempts · avg ' + fmtDuration(avgDur), 'subtle'));
      const bar = el('div', null, 'seg-bar');
      const addSeg = (cls, count) => {
        if (!count) return;
        const s = el('span', null, cls);
        s.style.width = ((count / total) * 100).toFixed(2) + '%';
        bar.append(s);
      };
      addSeg('seg-ok', succeeded);
      addSeg('seg-run', running);
      addSeg('seg-bad', failed);
      addSeg('seg-skip', skipped);
      const legend = el('div', null, 'seg-legend');
      const addLeg = (color, label, count) => {
        const sp = el('span');
        const sw = el('i'); sw.style.background = color;
        sp.append(sw, label + ': ' + count);
        legend.append(sp);
      };
      addLeg('var(--good-solid)', 'Succeeded', succeeded);
      addLeg('var(--aqua-bright)', 'Running', running);
      addLeg('var(--bad-solid)', 'Failed', failed);
      addLeg('var(--skip-solid)', 'Skipped', skipped);
      segCard.replaceChildren(head, bar, legend);

      // Needs Attention Banner
      const banner = byId('attention-banner');
      if (failed > 0 || stale > 0) {
        banner.hidden = false;
        banner.className = failed > 0 ? 'alert-banner' : 'alert-banner warn';
        const left = el('div');
        const parts = [];
        if (failed > 0) parts.push(failed + ' failed run' + (failed === 1 ? '' : 's'));
        if (stale > 0) parts.push(stale + ' stale SLA' + (stale === 1 ? '' : 's'));
        left.append(el('div', 'Needs Attention: ' + parts.join(' · '), 'alert-title'));
        left.append(el('div', 'Jump straight into failed logs or refresh stale models.', 'subtle'));
        const right = el('div', null, 'toolbar');
        if (failed > 0) {
          const btn = el('button', 'Inspect Latest Failure', 'btn danger sm');
          btn.type = 'button';
          btn.addEventListener('click', () => {
            const bad = runs.find(r => r.status === 'failed' || r.status === 'timed_out');
            if (bad) openJobDetail(bad.jobID, bad.runID, 'logs');
          });
          right.append(btn);
        }
        if (stale > 0) {
          const btn = el('button', 'Show Stale SLAs', 'btn ghost sm');
          btn.type = 'button';
          btn.addEventListener('click', () => {
            state.freshnessStaleOnly = true;
            syncStaleToggle();
            renderFreshness();
            byId('freshness').scrollIntoView({ behavior: 'smooth', block: 'nearest' });
          });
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
      const rows = entries.map(([jobID, list]) => {
        const row = el('div', null, 'act-row');
        const nameBtn = el('button', jobID, 'act-name mono');
        nameBtn.type = 'button';
        nameBtn.addEventListener('click', () => openJobDetail(jobID, list[0]?.runID, 'grid'));
        const strip = durationSpark(list, 18, r => openJobDetail(jobID, r.runID, 'grid'));
        row.append(nameBtn, strip, statusPill(list[0].status));
        return row;
      });
      target.replaceChildren(...rows);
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
      const cards = items.slice(0, 18).map(v => {
        const c = el('article', null, 'card glass');
        const top = el('div', null, 'card-top');
        top.append(el('strong', v.model, 'mono'), statusPill(v.isStale ? 'stale' : 'fresh'));
        const age = v.ageMinutes == null ? 'No timestamp' : numFmt.format(v.ageMinutes) + ' min old';
        const limit = v.maxAgeMinutes == null ? '' : ' · SLA ' + v.maxAgeMinutes + 'm';
        c.append(top, el('div', age + limit, 'muted'));
        if (v.isStale) {
          const foot = el('div', null, 'toolbar');
          foot.style.marginTop = '.45rem';
          const applyBtn = el('button', 'Apply Model', 'btn soft sm');
          applyBtn.type = 'button';
          applyBtn.addEventListener('click', async () => {
            applyBtn.disabled = true;
            try {
              const out = await api('models/apply', {
                method: 'POST', headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ only: [v.model] })
              });
              toast(v.model + ' · ' + (out[0]?.status || 'ok'));
              loaders.overview();
            } catch (e) { toast(e.message, true); }
            finally { applyBtn.disabled = false; }
          });
          foot.append(applyBtn);
          c.append(foot);
        }
        return c;
      });
      byId('freshness').replaceChildren(...cards);
    }

    function renderOverviewRuns() {
      const chips = byId('runs-status-chips');
      const opts = [['', 'All'], ['failed', 'Failed'], ['running', 'Running'], ['succeeded', 'Succeeded']];
      chips.replaceChildren(...opts.map(([val, lbl]) => {
        const b = el('button', lbl, state.runsStatusFilter === val ? 'chip active' : 'chip neutral');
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
          el('span', run.pool, 'pill neutral'),
          relTime(run.startedAt),
          fmtDuration(run.durationMs)
        ]), 'No matching runs.', idx => showRunDrawer(list[idx]));
    }

    byId('freshness-search').addEventListener('input', renderFreshness);
    byId('freshness-stale-only').addEventListener('click', () => {
      state.freshnessStaleOnly = !state.freshnessStaleOnly;
      syncStaleToggle();
      renderFreshness();
    });
    for (const btn of byId('overview-window').querySelectorAll('button')) {
      btn.addEventListener('click', () => {
        state.overviewWindow = btn.dataset.window;
        for (const b of byId('overview-window').querySelectorAll('button')) b.classList.toggle('active', b === btn);
        renderKPIsAndBar(); renderActivity(); renderOverviewRuns();
      });
    }

    // Structured Log Viewer (Airflow 3.0+)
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
        const b = el('button', lbl, state.logFilter === k ? 'chip active' : 'chip neutral');
        b.type = 'button';
        b.addEventListener('click', () => {
          state.logFilter = k;
          renderJobView();
        });
        filters.append(b);
      }
      const search = el('input');
      search.type = 'search';
      search.placeholder = 'Filter log lines…';
      search.value = state.logSearch;
      search.addEventListener('input', () => { state.logSearch = search.value; renderLogGroups(); });

      const tools = el('div', null, 'toolbar');
      const prettyBtn = el('button', state.logPrettyJson ? 'Pretty JSON: On' : 'Pretty JSON: Off', 'btn ghost sm');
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
      copyBtn.addEventListener('click', async () => {
        await navigator.clipboard.writeText(combined || '(empty log)');
        toast('Copied run log');
      });
      const dlBtn = el('button', '.log', 'btn ghost sm');
      dlBtn.type = 'button';
      dlBtn.addEventListener('click', () => {
        const url = URL.createObjectURL(new Blob([combined || '(empty log)'], { type: 'text/plain' }));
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
          const p = el('p', 'No captured log lines match the current filter.', 'muted');
          p.style.padding = '.85rem 1rem';
          groupsWrap.replaceChildren(p);
          return;
        }
        groupsWrap.replaceChildren(...sections.map(([key, title, text, defaultErr]) => {
          const det = el('details', null, 'log-group');
          det.open = true;
          const allLines = String(text).split('\n');
          const shown = allLines.map((line, i) => ({ line, num: i + 1, lvl: defaultErr ? (classifyLine(line) === 'INF' ? 'ERR' : classifyLine(line)) : classifyLine(line) }))
            .filter(item => (!needle || item.line.toLowerCase().includes(needle)) && (state.logFilter !== 'err' || item.lvl !== 'INF'));
          const sum = el('summary');
          sum.append(el('span', title), el('span', shown.length + ' lines', 'pill neutral'));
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

    // Gantt Timeline Component
    function buildGantt(runsList, labelFn) {
      const box = el('div', null, 'gantt-wrap glass');
      const items = runsList.filter(r => r.startedAt).slice(0, 32);
      if (!items.length) { message(box, 'No timed runs available for Gantt chart.'); return box; }
      const starts = items.map(r => new Date(r.startedAt).getTime());
      const ends = items.map(r => {
        const s = new Date(r.startedAt).getTime();
        if (r.finishedAt) return Math.max(s + 50, new Date(r.finishedAt).getTime());
        return s + Math.max(50, Number(r.durationMs || 500));
      });
      const minT = Math.min(...starts);
      const maxT = Math.max(...ends, minT + 1000);
      const span = maxT - minT;
      const axis = el('div', null, 'gantt-axis');
      axis.append(
        el('span', new Date(minT).toLocaleTimeString()),
        el('span', new Date(minT + span / 2).toLocaleTimeString()),
        el('span', new Date(maxT).toLocaleTimeString())
      );
      box.append(axis);
      items.forEach((r, idx) => {
        const row = el('div', null, 'gantt-row');
        const lbl = el('div', labelFn(r), 'gantt-label mono');
        const track = el('div', null, 'gantt-track');
        const bar = el('div', null, 'gantt-bar ' + r.status);
        const leftPct = ((starts[idx] - minT) / span) * 100;
        const wPct = Math.max(1.2, ((ends[idx] - starts[idx]) / span) * 100);
        bar.style.left = leftPct.toFixed(2) + '%';
        bar.style.width = Math.min(100 - leftPct, wPct).toFixed(2) + '%';
        bar.title = r.jobID + ' · ' + r.status + ' · ' + fmtDuration(r.durationMs);
        track.append(bar);
        row.append(lbl, track, el('span', fmtDuration(r.durationMs), 'gantt-dur'));
        row.addEventListener('click', () => {
          state.selectedJobId = r.jobID;
          state.selectedRunId = r.runID;
          state.jobSubTab = 'logs';
          renderJobView();
        });
        box.append(row);
      });
      return box;
    }

    // Jobs List + Airflow 3.0+ Job Detail View
    function renderJobView() {
      const listView = byId('jobs-list-view');
      const detailView = byId('jobs-detail-view');
      if (state.selectedJobId) {
        const job = state.jobs.find(j => j.id === state.selectedJobId);
        if (job) {
          listView.hidden = true;
          detailView.hidden = false;
          renderJobDetail(job, detailView);
          updateBreadcrumb();
          return;
        }
        state.selectedJobId = null;
      }
      listView.hidden = false;
      detailView.hidden = true;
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
        const b = el('button', ns || 'All', state.jobNamespace === ns ? 'chip active' : 'chip neutral');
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
        sw.append(el('span', null, 'knob'), el('span', job.enabled !== false ? 'Active' : 'Paused'));
        sw.addEventListener('click', async ev => {
          ev.stopPropagation();
          sw.disabled = true;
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
        runBtn.type = 'button';
        runBtn.disabled = job.enabled === false;
        runBtn.addEventListener('click', async ev => {
          ev.stopPropagation();
          runBtn.disabled = true;
          try {
            const run = await api('jobs/' + encodeURIComponent(job.id) + '/trigger', { method: 'POST' });
            toast(job.id + ' · ' + run.status);
            await loaders.jobs();
          } catch (e) { toast(e.message, true); }
          finally { runBtn.disabled = false; }
        });
        const paramBtn = el('button', 'Params', 'btn ghost sm');
        paramBtn.type = 'button';
        paramBtn.addEventListener('click', ev => { ev.stopPropagation(); openParamsDrawer(job); });
        actions.append(runBtn, paramBtn);
        return actions;
      };

      if (state.jobDensity === 'card') {
        const grid = el('div', null, 'cards');
        for (const job of filtered) {
          const hist = runsByJob.get(job.id) || [];
          const c = el('article', null, 'card glass');
          c.style.cursor = 'pointer';
          c.addEventListener('click', () => openJobDetail(job.id, hist[0]?.runID, 'grid'));
          const top = el('div', null, 'card-top');
          top.append(el('strong', job.id, 'mono'), makeToggle(job));
          const meta = el('div', null, 'chip-list');
          meta.append(el('span', job.kind, 'chip'), el('span', job.pool, 'chip neutral'));
          if (job.schedule) meta.append(el('span', job.schedule, 'chip aqua'));
          const bot = el('div', null, 'card-top');
          bot.style.marginTop = '.45rem';
          bot.append(durationSpark(hist, 10, r => openJobDetail(job.id, r.runID, 'grid')), makeActions(job));
          c.append(top, meta, el('div', 'Last run: ' + relTime(hist[0]?.startedAt), 'subtle'), bot);
          grid.append(c);
        }
        byId('job-list').replaceChildren(filtered.length ? grid : el('p', 'No matching jobs.', 'muted'));
        return;
      }

      const rows = filtered.map(job => {
        const hist = runsByJob.get(job.id) || [];
        return [
          el('span', job.id, 'mono'),
          el('span', job.kind, 'pill'),
          job.schedule ? job.schedule : 'Manual',
          el('span', job.pool, 'pill neutral'),
          durationSpark(hist, 10, r => openJobDetail(job.id, r.runID, 'grid')),
          relTime(hist[0]?.startedAt),
          makeToggle(job),
          makeActions(job),
        ];
      });
      table(byId('job-list'),
        ['Job', 'Kind', 'Schedule', 'Pool', 'Duration', 'Last Run', 'State', 'Actions'],
        rows, 'No matching jobs.',
        idx => {
          const job = filtered[idx];
          const hist = runsByJob.get(job.id) || [];
          openJobDetail(job.id, hist[0]?.runID, 'grid');
        });
    }

    function openParamsDrawer(job) {
      const form = el('form');
      const input = el('textarea');
      input.rows = 6;
      input.value = JSON.stringify(job.params || {}, null, 2);
      const submit = el('button', 'Trigger with Params', 'btn primary');
      submit.type = 'submit';
      submit.style.marginTop = '.65rem';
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
          toast(job.id + ' · ' + run.status);
          openJobDetail(job.id, run.runID, 'logs');
        } catch (e) { toast(e.message, true); }
      });
      openDrawer('Trigger · ' + job.id, form);
    }

    function renderJobDetail(job, container) {
      const jobRuns = state.runs.filter(r => r.jobID === job.id);
      const selectedRun = jobRuns.find(r => r.runID === state.selectedRunId) || jobRuns[0] || null;
      if (selectedRun && state.selectedRunId !== selectedRun.runID) state.selectedRunId = selectedRun.runID;

      const head = el('div', null, 'job-detail-head glass');
      const topRow = el('div', null, 'toolbar');
      const back = el('button', '← All Jobs', 'btn ghost sm');
      back.type = 'button';
      back.addEventListener('click', () => { state.selectedJobId = null; renderJobView(); });
      const title = el('h2', job.id, 'mono');
      title.style.marginRight = 'auto';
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
      trig.type = 'button';
      trig.disabled = job.enabled === false;
      trig.addEventListener('click', async () => {
        trig.disabled = true;
        try {
          const run = await api('jobs/' + encodeURIComponent(job.id) + '/trigger', { method: 'POST' });
          toast(job.id + ' · ' + run.status);
          state.selectedRunId = run.runID;
          await loaders.jobs();
        } catch (e) { toast(e.message, true); }
        finally { trig.disabled = false; }
      });
      const paramsBtn = el('button', 'With Params', 'btn soft sm');
      paramsBtn.type = 'button';
      paramsBtn.addEventListener('click', () => openParamsDrawer(job));
      topRow.append(back, title, sw, paramsBtn, trig);

      const metaRow = el('div', null, 'toolbar');
      const chips = el('div', null, 'chip-list');
      chips.style.margin = '0';
      chips.append(el('span', job.kind, 'chip'), el('span', 'pool: ' + job.pool, 'chip neutral'));
      chips.append(el('span', job.schedule ? job.schedule + ' ' + (job.timezone || '') : 'manual', 'chip aqua'));
      chips.append(el('span', 'timeout: ' + job.timeoutSeconds + 's', 'chip neutral'));
      if (job.maxRetries) chips.append(el('span', 'retries: ' + job.maxRetries, 'chip neutral'));
      if (selectedRun) chips.append(statusPill(selectedRun.status));

      const subtabs = el('div', null, 'subtabs');
      subtabs.style.marginLeft = 'auto';
      for (const [key, lbl] of [['grid', 'Grid'], ['gantt', 'Gantt'], ['logs', 'Logs'], ['code', 'Code & Config']]) {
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
        const gridCard = el('div', null, 'grid-runs glass');
        gridCard.append(el('h3', 'Run History Grid (' + jobRuns.length + ' attempts)'));
        if (!jobRuns.length) {
          message(gridCard, 'No runs recorded for this job yet.');
        } else {
          const ordered = jobRuns.slice(0, 24).reverse();
          const maxDur = Math.max(100, ...ordered.map(r => Number(r.durationMs || 0)));
          const strip = el('div', null, 'grid-strip');
          for (const r of ordered) {
            const col = el('button', null, 'grid-col' + (selectedRun && r.runID === selectedRun.runID ? ' selected' : ''));
            col.type = 'button';
            col.title = r.status + ' · ' + fmtDuration(r.durationMs) + ' · ' + new Date(r.startedAt).toLocaleString();
            const bar = el('div', null, 'dur-bar ' + r.status);
            bar.style.height = Math.max(8, Math.round(8 + (Math.sqrt(Math.max(0, Number(r.durationMs || 0))) / Math.sqrt(maxDur)) * 68)) + 'px';
            const tile = el('div', null, 'state-tile ' + r.status);
            const ts = el('span', shortClock(r.startedAt), 'grid-ts');
            col.append(bar, tile, ts);
            col.addEventListener('click', () => { state.selectedRunId = r.runID; renderJobView(); });
            strip.append(col);
          }
          gridCard.append(strip);
        }
        split.append(gridCard);

        const insp = el('div', null, 'run-inspector glass');
        if (selectedRun) {
          const top = el('div', null, 'card-top');
          top.append(el('h3', 'Selected Run · #' + (selectedRun.attempt || 1)), statusPill(selectedRun.status));
          insp.append(top);
          const meta = el('div', null, 'cards');
          const add = (k, v) => {
            const c = el('div', null, 'card glass');
            c.append(el('div', k, 'kpi-label'), el('strong', v == null ? '—' : String(v)));
            meta.append(c);
          };
          add('Run ID', selectedRun.runID.slice(0, 12) + '…');
          add('Trigger', selectedRun.trigger);
          add('Duration', fmtDuration(selectedRun.durationMs));
          add('Exit Code', selectedRun.exitCode);
          add('Started', selectedRun.startedAt ? new Date(selectedRun.startedAt).toLocaleString() : '—');
          add('Finished', selectedRun.finishedAt ? new Date(selectedRun.finishedAt).toLocaleString() : '—');
          insp.append(meta);
          if (selectedRun.summary || selectedRun.errorDetail) {
            insp.append(el('pre', formatLogText(selectedRun.errorDetail || selectedRun.summary), 'code'));
          }
          const foot = el('div', null, 'toolbar');
          foot.style.marginTop = '.65rem';
          const logBtn = el('button', 'Open Full Structured Logs', 'btn primary sm');
          logBtn.type = 'button';
          logBtn.addEventListener('click', () => { state.jobSubTab = 'logs'; renderJobView(); });
          foot.append(logBtn);
          insp.append(foot);
        } else {
          message(insp, 'Trigger this job to inspect run metadata.');
        }
        split.append(insp);
        body.append(split);
      } else if (state.jobSubTab === 'gantt') {
        const bar = el('div', null, 'toolbar');
        bar.style.marginBottom = '.55rem';
        const seg = el('div', null, 'segmented');
        for (const [scope, lbl] of [['job', 'This Job Timeline'], ['cluster', 'Cluster Overlap']]) {
          const b = el('button', lbl, state.ganttScope === scope ? 'active' : '');
          b.type = 'button';
          b.addEventListener('click', () => { state.ganttScope = scope; renderJobView(); });
          seg.append(b);
        }
        bar.append(seg);
        body.append(bar);
        if (state.ganttScope === 'cluster') {
          body.append(buildGantt(state.runs, r => r.jobID));
        } else {
          body.append(buildGantt(jobRuns, r => shortClock(r.startedAt) + ' · ' + r.trigger));
        }
      } else if (state.jobSubTab === 'logs') {
        if (selectedRun) body.append(buildLogViewer(selectedRun));
        else message(body, 'No runs to display logs for.');
      } else {
        const cfg = el('div', null, 'ops-grid');
        const c1 = el('div', null, 'snippet-card glass');
        c1.append(el('h3', 'Job Spec (Secrets Redacted)'));
        const safe = Object.assign({}, job, { secretEnvMap: Object.keys(job.secretEnvMap || {}) });
        c1.append(el('pre', JSON.stringify(safe, null, 2), 'code'));
        const c2 = el('div', null, 'snippet-card glass');
        c2.append(el('h3', 'Equivalent Swift @DAGBuilder'));
        const sched = job.schedule ? ', schedule: "' + job.schedule + '"' : '';
        const swift = 'ArisooDAG("' + jobNamespace(job.id) + '"' + sched + ') {\n'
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
      try {
        const runs = await api('jobs/run-all', { method: 'POST' });
        toast('Completed ' + runs.length + ' jobs');
        await loaders.jobs();
      } catch (e) { toast(e.message, true); }
      finally { b.disabled = false; }
    });

    // DAG Hydraulic Water-Flow Canvas (Transitive highlighting + layer headers + tabbed inspector)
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
      state.dagPan.x = ev.clientX - dragStart.x;
      state.dagPan.y = ev.clientY - dragStart.y;
      applyDagTransform();
    });
    window.addEventListener('pointerup', () => { dragStart = null; dagViewport.classList.remove('dragging'); });
    dagViewport.addEventListener('wheel', ev => {
      if (!(ev.ctrlKey || ev.metaKey)) return;
      ev.preventDefault();
      state.dagZoom = Math.min(2.4, Math.max(0.25, state.dagZoom * (ev.deltaY < 0 ? 1.12 : 0.89)));
      applyDagTransform();
    }, { passive: false });

    function fitDag() {
      const svg = byId('lineage').querySelector('svg');
      if (!svg) return;
      const vw = dagViewport.clientWidth || 900;
      const vh = dagViewport.clientHeight || 560;
      const sw = Number(svg.getAttribute('width')) || 800;
      const sh = Number(svg.getAttribute('height')) || 400;
      state.dagZoom = Math.min(1.05, Math.max(0.28, Math.min((vw - 32) / sw, (vh - 32) / sh)));
      state.dagPan = { x: 16, y: 16 };
      applyDagTransform();
    }
    byId('dag-zoom-in').addEventListener('click', () => { state.dagZoom = Math.min(2.4, state.dagZoom * 1.18); applyDagTransform(); });
    byId('dag-zoom-out').addEventListener('click', () => { state.dagZoom = Math.max(0.25, state.dagZoom / 1.18); applyDagTransform(); });
    byId('dag-zoom-reset').addEventListener('click', fitDag);
    byId('dag-search').addEventListener('input', () => drawGraph(state.graph));
    for (const btn of byId('dag-focus-mode').querySelectorAll('button')) {
      btn.addEventListener('click', () => {
        state.dagFocus = btn.dataset.focus;
        for (const b of byId('dag-focus-mode').querySelectorAll('button')) b.classList.toggle('active', b === btn);
        drawGraph(state.graph);
      });
    }

    function collectTransitive(start, dir) {
      const seen = new Set([start.id]);
      const stack = [start];
      while (stack.length) {
        const cur = stack.pop();
        const nextList = dir === 'up' ? cur.previous : cur.next;
        for (const n of nextList) {
          if (!seen.has(n.id)) { seen.add(n.id); stack.push(n); }
        }
      }
      return seen;
    }

    function renderInspector(node) {
      const panel = byId('dag-inspector');
      const layout = byId('dag-layout');
      if (!node) {
        panel.hidden = true;
        layout.classList.remove('with-inspector');
        byId('node-detail').textContent = 'Select any node to inspect transitive water-flow lineage, SQL code, and audits.';
        return;
      }
      panel.hidden = false;
      layout.classList.add('with-inspector');
      const box = el('div');
      const head = el('div', null, 'card-top');
      head.append(el('strong', node.label, 'mono'), statusPill(node.freshness || node.kind || 'model'));
      const closeBtn = el('button', '×', 'btn ghost sm icon-only');
      closeBtn.type = 'button';
      closeBtn.addEventListener('click', () => { state.dagSelected = null; drawGraph(state.graph); });
      head.append(closeBtn);
      box.append(head);

      const tabs = el('div', null, 'subtabs');
      tabs.style.marginBottom = '.65rem';
      for (const [k, lbl] of [['details', 'Details'], ['sql', 'SQL Code'], ['audits', 'Audits (' + (node.audits?.length || 0) + ')']]) {
        const b = el('button', lbl, state.dagInspectorTab === k ? 'active' : '');
        b.type = 'button';
        b.addEventListener('click', () => { state.dagInspectorTab = k; renderInspector(node); });
        tabs.append(b);
      }
      box.append(tabs);

      if (state.dagInspectorTab === 'details') {
        const badges = el('div', null, 'chip-list');
        badges.append(el('span', node.kind || 'model', 'chip'));
        if (node.schema) badges.append(el('span', node.schema, 'chip aqua'));
        if (node.scope) badges.append(el('span', 'scope: ' + node.scope, 'chip neutral'));
        if (node.ageMinutes != null) badges.append(el('span', numFmt.format(node.ageMinutes) + 'm old', 'chip neutral'));
        box.append(badges);
        if (node.doc) box.append(el('p', node.doc, 'muted'));
        const addLinks = (title, list) => {
          box.append(el('h3', title + ' (' + list.length + ')'));
          const chips = el('div', null, 'chip-list');
          if (!list.length) chips.append(el('span', 'None', 'subtle'));
          for (const target of list) {
            const b = el('button', target.label, 'chip');
            b.type = 'button';
            b.addEventListener('click', () => { state.dagSelected = target.id; drawGraph(state.graph); });
            chips.append(b);
          }
          box.append(chips);
        };
        addLinks('Upstream', node.previous);
        addLinks('Downstream', node.next);
      } else if (state.dagInspectorTab === 'sql') {
        if (node.sql) {
          box.append(el('pre', node.sql, 'code'));
          const actions = el('div', null, 'toolbar');
          actions.style.marginTop = '.6rem';
          const copyBtn = el('button', 'Copy', 'btn ghost sm');
          copyBtn.type = 'button';
          copyBtn.addEventListener('click', async () => { await navigator.clipboard.writeText(node.sql); toast('Copied SQL'); });
          const openSQL = el('button', 'Open in SQL', 'btn soft sm');
          openSQL.type = 'button';
          openSQL.addEventListener('click', () => { openInSQLExplorer(node.sql, node.label); });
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
          actions.append(copyBtn, openSQL, applyBtn);
          box.append(actions);
        } else {
          message(box, 'External source node — no SQL definition.');
        }
      } else {
        const ac = el('div', null, 'chip-list');
        if (node.audits?.length) {
          for (const a of node.audits) ac.append(el('span', a, 'chip aqua'));
        } else {
          ac.append(el('span', 'No audits attached.', 'subtle'));
        }
        box.append(ac);
        const runBtn = el('button', 'Run All Audits', 'btn soft sm');
        runBtn.type = 'button';
        runBtn.addEventListener('click', () => {
          state.modelSubTab = 'audits';
          selectTab(byId('tab-models'));
          byId('models-audit').click();
        });
        box.append(runBtn);
      }
      panel.replaceChildren(box);
      byId('node-detail').textContent = node.label + ' · Upstream: ' + node.previous.length + ' · Downstream: ' + node.next.length;
    }

    function drawGraph(graph) {
      state.graph = graph || { nodes: [], edges: [] };
      const area = byId('lineage');
      const search = (byId('dag-search').value || '').toLowerCase();
      const nodes = new Map();
      const schemas = new Set();
      for (const value of state.graph.nodes || []) {
        const id = typeof value === 'string' ? value : (value.id ?? value.name);
        if (typeof id !== 'string') continue;
        const schema = value.schema || (id.includes('.') ? id.split('.')[0] : 'main');
        schemas.add(schema);
        nodes.set(id, {
          id, label: String(value.label ?? id), kind: value.kind || 'model',
          schema, scope: value.scope || 'shared', doc: value.doc || '',
          sql: value.sql || '', audits: value.audits || [], freshness: value.freshness || '',
          ageMinutes: value.ageMinutes, pending: 0, depth: 0, next: [], previous: [],
        });
      }
      byId('dag-schemas').replaceChildren(...[''].concat([...schemas].sort()).map(s => {
        const b = el('button', s || 'All', state.dagSchema === s ? 'btn primary sm' : 'btn ghost sm');
        b.type = 'button';
        b.addEventListener('click', () => { state.dagSchema = s; drawGraph(state.graph); });
        return b;
      }));
      if (!nodes.size) { message(area, 'No lineage to display.'); renderInspector(null); return; }

      for (const edge of state.graph.edges || []) {
        const from = nodes.get(edge.from ?? edge.source), to = nodes.get(edge.to ?? edge.target);
        if (!from || !to) continue;
        from.next.push(to); to.previous.push(from); to.pending++;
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
        node.x = 24 + node.depth * 276;
        node.y = 48 + row * 68;
      }

      const width = Math.max(660, colCounts.length * 276 + 60);
      const height = Math.max(380, Math.max(...colCounts, 1) * 68 + 84);
      const root = svgEl('svg', { width, height, role: 'group', 'aria-label': 'Hydraulic model lineage' });
      const defs = svgEl('defs');
      const grad = svgEl('linearGradient', { id: 'arisooFlow', x1: '0%', y1: '0%', x2: '100%', y2: '0%' });
      grad.append(svgEl('stop', { offset: '0%', 'stop-color': '#7c5cff' }));
      grad.append(svgEl('stop', { offset: '55%', 'stop-color': '#38bdf8' }));
      grad.append(svgEl('stop', { offset: '100%', 'stop-color': '#a78bfa' }));
      defs.append(grad);
      root.append(defs);

      for (let d = 0; d < colCounts.length; d++) {
        const lbl = d === 0 ? 'Layer 0 · Sources' : ('Layer ' + d);
        const t = svgEl('text', { class: 'dag-layer-hdr', x: 24 + d * 276, y: 24 });
        t.textContent = lbl + ' (' + (colCounts[d] || 0) + ')';
        root.append(t);
      }

      const sel = state.dagSelected ? nodes.get(state.dagSelected) : null;
      let related = null;
      if (sel) {
        if (state.dagFocus === 'upstream') related = collectTransitive(sel, 'up');
        else if (state.dagFocus === 'downstream') related = collectTransitive(sel, 'down');
        else if (state.dagFocus === 'neighborhood') {
          related = new Set([sel.id, ...sel.previous.map(p => p.id), ...sel.next.map(n => n.id)]);
        } else {
          related = new Set([...collectTransitive(sel, 'up'), ...collectTransitive(sel, 'down')]);
        }
      }
      const matchesFilter = node => (!state.dagSchema || node.schema === state.dagSchema) && (!search || node.label.toLowerCase().includes(search));

      for (const from of nodes.values()) {
        for (const to of from.next) {
          const x1 = from.x + 224, y1 = from.y + 25, x2 = to.x, y2 = to.y + 25;
          const bend = (x1 + x2) / 2;
          const d = 'M ' + x1 + ' ' + y1 + ' C ' + bend + ' ' + y1 + ' ' + bend + ' ' + y2 + ' ' + x2 + ' ' + y2;
          const hot = related && related.has(from.id) && related.has(to.id);
          const dim = (related && !hot) || (!matchesFilter(from) && !matchesFilter(to));
          root.append(svgEl('path', { d, class: 'edge-pipe' + (hot ? ' hot' : '') + (dim ? ' dim' : '') }));
          root.append(svgEl('path', { d, class: 'edge-stream' + (hot ? ' hot' : '') + (dim ? ' dim' : '') }));
        }
      }

      for (const node of nodes.values()) {
        const isSel = sel && sel.id === node.id;
        const dim = (related && !related.has(node.id)) || !matchesFilter(node);
        const g = svgEl('g', {
          class: 'g-node' + (isSel ? ' selected' : '') + (dim ? ' dim' : ''),
          tabindex: 0, role: 'button', 'aria-label': node.label,
          transform: 'translate(' + node.x + ' ' + node.y + ')'
        });
        const tTag = svgEl('title'); tTag.textContent = node.label + ' (' + node.kind + ')';
        const bg = svgEl('rect', { class: 'bg', width: 224, height: 50, rx: 12 });
        const accent = node.freshness === 'stale' ? '#e11d48'
          : node.kind === 'source' ? '#0ea5e9'
          : node.kind === 'seed' ? '#16a34a' : '#7c5cff';
        const stripe = svgEl('rect', { x: 0, y: 6, width: 4.5, height: 38, rx: 2.2, fill: accent });
        const label = svgEl('text', { class: 'title', x: 14, y: 21 });
        label.textContent = node.label.length > 26 ? node.label.slice(0, 25) + '…' : node.label;
        const meta = svgEl('text', { class: 'meta', x: 14, y: 37 });
        meta.textContent = node.kind + ' · ' + node.schema + (node.freshness ? ' · ' + node.freshness : '');
        g.append(tTag, bg, stripe, label, meta);
        if (node.audits?.length) {
          const pill = svgEl('rect', { x: 186, y: 9, width: 28, height: 15, rx: 7.5, fill: 'rgba(14,165,233,0.16)' });
          const pt = svgEl('text', { x: 200, y: 20, 'text-anchor': 'middle', fill: '#0284c7', 'font-size': 9.2, 'font-weight': 700 });
          pt.textContent = 'A' + node.audits.length;
          g.append(pill, pt);
        }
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
      renderInspector(sel);
    }

    // Models & Audits View (Airflow 3.0+ Assets)
    function renderModelsView() {
      for (const b of byId('model-subtabs').querySelectorAll('button')) {
        b.classList.toggle('active', b.dataset.subtab === state.modelSubTab);
      }
      const list = byId('model-list');
      if (state.modelSubTab === 'audits') {
        if (state.auditResults) {
          const rows = state.auditResults.map(a => [a.audit, statusPill(a.passed ? 'pass' : 'failed'), String(a.failingRowCount), a.error || '—']);
          table(list, ['Audit', 'Last Result', 'Failing Rows', 'Error'], rows, 'No audits defined.');
        } else {
          const rows = state.audits.map(a => [el('span', a.name, 'mono'), a.modelName || '—', a.doc || '—']);
          table(list, ['Audit', 'Model', 'Description'], rows, 'No audits defined. Click "Run Audits" to evaluate.');
        }
        return;
      }
      if (state.modelSubTab === 'plan') {
        if (state.planLines) {
          const c = el('div', null, 'card glass');
          c.append(el('h3', 'Execution Plan'), el('pre', state.planLines.join('\n') || 'Empty plan (everything up to date).', 'code'));
          list.replaceChildren(c);
        } else {
          message(list, 'Click "Plan All" to preview pending model changes.');
        }
        return;
      }

      const needle = (byId('model-search').value || '').toLowerCase();
      const freshMap = new Map(state.freshness.map(f => [f.model.toLowerCase(), f]));
      const schemas = [...new Set(state.models.map(m => m.name.split('.')[0]))].sort();
      const sel = byId('model-schema-filter');
      const curSchema = state.modelSchema;
      sel.replaceChildren(el('option', 'All schemas'), ...schemas.map(s => { const o = el('option', s); o.value = s; return o; }));
      sel.options[0].value = '';
      sel.value = curSchema;

      const items = state.models.filter(m => {
        if (state.modelSchema && !m.name.startsWith(state.modelSchema + '.')) return false;
        if (state.modelKind && m.kind !== state.modelKind) return false;
        const f = freshMap.get(m.name.toLowerCase());
        if (state.modelFresh === 'stale' && !(f && f.isStale)) return false;
        if (state.modelFresh === 'fresh' && !(f && !f.isStale)) return false;
        return !needle || m.name.toLowerCase().includes(needle) || (m.doc || '').toLowerCase().includes(needle);
      });
      const rows = items.map(m => {
        const f = freshMap.get(m.name.toLowerCase());
        const actions = el('div', null, 'toolbar');
        const dagBtn = el('button', 'DAG', 'btn ghost sm');
        dagBtn.type = 'button';
        dagBtn.addEventListener('click', ev => {
          ev.stopPropagation();
          state.dagSelected = m.name;
          selectTab(byId('tab-dag'));
        });
        const apply = el('button', 'Apply', 'btn soft sm');
        apply.type = 'button';
        apply.addEventListener('click', async ev => {
          ev.stopPropagation();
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
        actions.append(dagBtn, apply);
        return [
          el('span', m.name, 'mono'),
          el('span', m.kind, 'pill'),
          el('span', typeof m.scope === 'string' ? m.scope : (m.scope?.tenant ? 'tenant:' + m.scope.tenant : 'shared'), 'pill aqua'),
          f ? statusPill(f.isStale ? 'stale' : 'fresh') : el('span', '—', 'subtle'),
          String((m.audits || []).length),
          actions
        ];
      });
      table(list, ['Model', 'Kind', 'Scope', 'Freshness', 'Audits', 'Actions'], rows, 'No matching models.', idx => {
        const m = items[idx];
        const box = el('div');
        box.append(el('p', m.doc || 'No documentation.', 'muted'));
        box.append(el('pre', m.sqlBody || '(seed model)', 'code'));
        const tb = el('div', null, 'toolbar');
        tb.style.marginTop = '.65rem';
        const showDag = el('button', 'Show in DAG', 'btn ghost sm');
        showDag.type = 'button';
        showDag.addEventListener('click', () => { closeDrawer(); state.dagSelected = m.name; selectTab(byId('tab-dag')); });
        const openSql = el('button', 'Open in SQL Explorer', 'btn soft sm');
        openSql.type = 'button';
        openSql.addEventListener('click', () => { closeDrawer(); openInSQLExplorer(m.sqlBody || ('SELECT * FROM ' + m.name + ' LIMIT 50'), m.name); });
        tb.append(showDag, openSql);
        box.append(tb);
        openDrawer('Model · ' + m.name, box);
      });
    }

    for (const b of byId('model-subtabs').querySelectorAll('button')) {
      b.addEventListener('click', () => { state.modelSubTab = b.dataset.subtab; renderModelsView(); });
    }
    byId('model-search').addEventListener('input', renderModelsView);
    byId('model-schema-filter').addEventListener('change', ev => { state.modelSchema = ev.target.value; renderModelsView(); });
    byId('model-fresh-filter').addEventListener('change', ev => { state.modelFresh = ev.target.value; renderModelsView(); });
    for (const b of byId('model-kind-pills').querySelectorAll('button')) {
      b.addEventListener('click', () => {
        state.modelKind = b.dataset.kind;
        for (const x of byId('model-kind-pills').querySelectorAll('button')) x.classList.toggle('active', x === b);
        renderModelsView();
      });
    }
    byId('models-plan').addEventListener('click', async ev => {
      const b = ev.currentTarget; b.disabled = true;
      try {
        const data = await api('models/plan', { method: 'POST' });
        state.planLines = data.plan || [];
        state.modelSubTab = 'plan';
        renderModelsView();
      } catch (e) { toast(e.message, true); }
      finally { b.disabled = false; }
    });
    byId('models-audit').addEventListener('click', async ev => {
      const b = ev.currentTarget; b.disabled = true;
      try {
        state.auditResults = await api('audits/run', { method: 'POST' });
        state.modelSubTab = 'audits';
        renderModelsView();
        toast('Evaluated ' + state.auditResults.length + ' audits');
      } catch (e) { toast(e.message, true); }
      finally { b.disabled = false; }
    });
    byId('models-apply').addEventListener('click', async ev => {
      const b = ev.currentTarget; b.disabled = true;
      try {
        const out = await api('models/apply', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' });
        const rows = out.map(o => [o.model, o.kind, statusPill(o.status), fmtDuration(o.elapsedMs), o.detail || 'OK']);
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
      const out = el('div'); out.style.marginTop = '.7rem';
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

    // Multi-Tab SQL Explorer
    function initSqlTabs() {
      try {
        const saved = JSON.parse(localStorage.getItem('arisoo-sql-tabs') || '[]');
        if (Array.isArray(saved) && saved.length) { state.sqlTabs = saved; return; }
      } catch (_) {}
      state.sqlTabs = [{ title: 'Query 1', sql: "$sample = SELECT 1 AS id, 'arisoo' AS name, 'secret' AS token;\nSELECT * WITHOUT (token) FROM $sample" }];
    }
    initSqlTabs();
    function saveSqlTabs() {
      localStorage.setItem('arisoo-sql-tabs', JSON.stringify(state.sqlTabs));
    }
    function renderSqlTabs() {
      const wrap = byId('sql-tabs');
      const btns = state.sqlTabs.map((t, i) => {
        const b = el('button', null, 'sql-tab' + (i === state.activeSqlTab ? ' active' : ''));
        b.type = 'button';
        b.append(el('span', t.title));
        if (state.sqlTabs.length > 1) {
          const x = el('span', '×', 'sql-tab-close');
          x.addEventListener('click', ev => {
            ev.stopPropagation();
            state.sqlTabs.splice(i, 1);
            state.activeSqlTab = Math.min(state.activeSqlTab, state.sqlTabs.length - 1);
            saveSqlTabs(); renderSqlTabs();
          });
          b.append(x);
        }
        b.addEventListener('click', () => {
          state.sqlTabs[state.activeSqlTab].sql = byId('query').value;
          state.activeSqlTab = i;
          byId('query').value = state.sqlTabs[i].sql;
          saveSqlTabs(); renderSqlTabs();
        });
        return b;
      });
      const add = el('button', '+ Tab', 'btn ghost sm');
      add.type = 'button';
      add.addEventListener('click', () => {
        state.sqlTabs[state.activeSqlTab].sql = byId('query').value;
        state.sqlTabs.push({ title: 'Query ' + (state.sqlTabs.length + 1), sql: '' });
        state.activeSqlTab = state.sqlTabs.length - 1;
        byId('query').value = '';
        saveSqlTabs(); renderSqlTabs();
        byId('query').focus();
      });
      wrap.replaceChildren(...btns, add);
      byId('query').value = state.sqlTabs[state.activeSqlTab]?.sql || '';
    }
    renderSqlTabs();
    byId('query').addEventListener('input', () => {
      if (state.sqlTabs[state.activeSqlTab]) {
        state.sqlTabs[state.activeSqlTab].sql = byId('query').value;
        saveSqlTabs();
      }
    });

    function openInSQLExplorer(sql, title = 'Inspect') {
      state.sqlTabs[state.activeSqlTab].sql = byId('query').value;
      state.sqlTabs.push({ title: title.slice(0, 18), sql });
      state.activeSqlTab = state.sqlTabs.length - 1;
      saveSqlTabs(); renderSqlTabs();
      selectTab(byId('tab-sql'));
    }

    const presets = [
      ['YQL $named + WITHOUT', "$sample = SELECT 1 AS id, 'arisoo' AS name, 'secret' AS token;\nSELECT * WITHOUT (token) FROM $sample"],
      ['DECLARE $param', "DECLARE $limit AS INT = 5;\nSELECT version() AS duckdb_version, current_timestamp AS ts LIMIT $limit"],
      ['Tables', "SELECT table_schema, table_name, table_type FROM information_schema.tables ORDER BY 1, 2"],
    ];
    for (const [title, sql] of presets) {
      const b = el('button', title, 'chip');
      b.type = 'button';
      b.addEventListener('click', () => { byId('query').value = sql; state.sqlTabs[state.activeSqlTab].sql = sql; saveSqlTabs(); });
      byId('sql-presets').append(b);
    }

    async function loadCatalog() {
      const tree = byId('catalog-tree');
      try {
        const cat = await api('catalog');
        state.catalog = cat;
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
              const q = 'SELECT * FROM "' + schema.name + '"."' + tbl.name + '" LIMIT 50';
              byId('query').value = q; state.sqlTabs[state.activeSqlTab].sql = q; saveSqlTabs();
            });
            det.append(btn);
            for (const col of (tbl.columns || []).slice(0, 12)) {
              const c = el('div', col.name + ' : ' + col.type, 'cat-col mono');
              c.addEventListener('click', () => {
                const ta = byId('query');
                const start = ta.selectionStart ?? ta.value.length;
                const end = ta.selectionEnd ?? ta.value.length;
                ta.value = ta.value.slice(0, start) + col.name + ta.value.slice(end);
                ta.focus();
                state.sqlTabs[state.activeSqlTab].sql = ta.value; saveSqlTabs();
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

    function renderQueryResult() {
      const r = state.lastQueryResult;
      const target = byId('query-result');
      if (!r) return;
      const needle = (state.sqlResultFilter || '').toLowerCase();
      let rows = r.rows.slice();
      if (needle) rows = rows.filter(row => row.some(v => v != null && String(v).toLowerCase().includes(needle)));
      if (state.sqlSortCol >= 0) {
        const ci = state.sqlSortCol, asc = state.sqlSortAsc ? 1 : -1;
        rows.sort((a, b) => {
          const av = a[ci], bv = b[ci];
          if (av == null && bv == null) return 0;
          if (av == null) return 1;
          if (bv == null) return -1;
          if (typeof av === 'number' && typeof bv === 'number') return (av - bv) * asc;
          return String(av).localeCompare(String(bv)) * asc;
        });
      }
      table(target, r.columns.map(c => c.name + ' · ' + c.type), rows, 'No rows returned.', null, {
        sortCol: state.sqlSortCol,
        sortAsc: state.sqlSortAsc,
        onSort: ci => {
          if (state.sqlSortCol === ci) state.sqlSortAsc = !state.sqlSortAsc;
          else { state.sqlSortCol = ci; state.sqlSortAsc = true; }
          renderQueryResult();
        },
      });
    }

    function renderQueryHistory() {
      const wrap = byId('sql-history');
      if (!state.queryHistory.length) { wrap.hidden = true; return; }
      wrap.hidden = false;
      byId('sql-history-list').replaceChildren(...state.queryHistory.map(q => {
        const b = el('button', q.slice(0, 48) + (q.length > 48 ? '…' : ''), 'chip');
        b.type = 'button'; b.title = q;
        b.addEventListener('click', () => { byId('query').value = q; });
        return b;
      }));
    }

    async function runSQL(sqlText) {
      const status = byId('query-status');
      byId('query-result').replaceChildren();
      status.className = 'muted'; status.textContent = 'Running…';
      try {
        const result = await api('sql', {
          method: 'POST', headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ sql: sqlText, max_rows: Number(byId('sql-limit').value) || 100 })
        });
        state.lastQueryResult = result;
        state.sqlSortCol = -1;
        byId('sql-copy-tsv').hidden = false;
        byId('sql-download-csv').hidden = false;
        byId('sql-result-filter').hidden = false;
        if (result.compiledSql) {
          byId('compiled-preview').hidden = false;
          byId('compiled-sql').textContent = result.compiledSql;
        } else {
          byId('compiled-preview').hidden = true;
        }
        status.textContent = result.returnedRows + ' rows · ' + fmtDuration(result.elapsedMs) + (result.truncated ? ' · truncated' : '');
        renderQueryResult();
        state.queryHistory = [sqlText, ...state.queryHistory.filter(x => x !== sqlText)].slice(0, 8);
        renderQueryHistory();
      } catch (e) { status.className = 'error'; status.textContent = e.message; }
    }
    byId('sql-result-filter').addEventListener('input', ev => { state.sqlResultFilter = ev.target.value; renderQueryResult(); });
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

    // Tenants & Operations
    function renderTenants(tenants) {
      byId('tenant-count').textContent = tenants.length + (tenants.length === 1 ? ' tenant' : ' tenants');
      byId('tenant-list').replaceChildren(...tenants.map(id => {
        const c = el('article', null, 'card glass');
        const top = el('div', null, 'card-top');
        top.append(el('strong', id), statusPill(id === 'shared' ? 'ok' : 'fresh'));
        c.append(top, el('div', id === 'shared' ? 'Read-only shared lake catalog (lake)' : 'Isolated tenant catalog (lake_' + id + ')', 'muted'));
        return c;
      }));
    }

    function renderSources(sources) {
      const target = byId('source-list');
      if (!sources.length) {
        const card = el('article', null, 'card glass');
        const top = el('div', null, 'card-top');
        top.append(el('strong', 'Primary Catalog: ' + (state.health?.storage_engine || 'ducklake')), statusPill('ok'));
        card.append(top, el('div', 'External pluggable storage engine attached via DuckDB extensions.', 'muted'));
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

    const snippets = [
      ['Swift @DAGBuilder', "let dag = ArisooDAG(\"daily\", schedule: \"0 0 6 * * *\") {\n  DAGTask.swift(\"extract\") { ctx, _ in .init(ok: true, exitCode: 0) }\n  DAGTask.sql(\"transform\", models: [\"mart.daily\"]).after(\"extract\")\n  DAGTask.python(\"check\", script: \"check.py\").after(\"transform\")\n  DAGTask.rust(\"agg\", binary: \"./agg\").after(\"transform\")\n  DAGTask.java(\"export\", jarOrClass: \"Export.jar\").after(\"transform\")\n}"],
      ['ArisooSession + DataFrame', "let session = try ArisooSession.builder.engine(engine).catalog(\"lake\").build()\nlet df = session.table(\"fin.transactions\")\n  .filter(col(\"amount\") > 1000 && col(\"category\").isNotNull)\n  .groupBy(\"category\").agg(.sum(\"amount\", alias: \"total\"))\nlet batch = try await df.collectColumnar() // Arrow C Data layout"],
      ['MLX-Swift / Arrow Bridge', "let matrix = try await session.table(\"mart.features\")\n  .toFloatMatrix(columns: [\"sleep\", \"hrv\", \"rhr\"])\n// ContiguousArray<Float> ready for MLXArray / vDSP / arrow-swift"],
      ['ArisooSQL (YQL + DuckDB)', "DECLARE $days AS INT = 7;\n$recent = SELECT * FROM ref('ops.host_metrics') LIMIT 100;\nSELECT * WITHOUT (dim) FROM $recent"],
    ];
    function renderSnippets() {
      const tabBar = byId('ops-snippet-tabs');
      tabBar.replaceChildren(...snippets.map(([title], i) => {
        const b = el('button', title, i === state.activeSnippet ? 'active' : '');
        b.type = 'button';
        b.addEventListener('click', () => { state.activeSnippet = i; renderSnippets(); });
        return b;
      }));
      const [title, code] = snippets[state.activeSnippet];
      const card = el('div', null, 'snippet-card glass');
      const head = el('div', null, 'snippet-head');
      const copy = el('button', 'Copy', 'btn ghost sm');
      copy.type = 'button';
      copy.addEventListener('click', async () => { await navigator.clipboard.writeText(code); toast('Copied ' + title); });
      head.append(el('h3', title), copy);
      card.append(head, el('pre', code, 'code'));
      byId('ops-snippets').replaceChildren(card);
    }
    renderSnippets();

    async function loadOperations() {
      try {
        const [info, runs] = await Promise.all([api('system'), api('runs?limit=60')]);
        state.system = info;
        state.runs = runs;
        const items = [
          ['Version', 'v' + info.version, info.project],
          ['Storage Engine', info.storageEngine, 'Catalog: ' + info.catalogAlias],
          ['Timezone', info.timezone, 'Models: ' + info.modelsCount + ' · Audits: ' + info.auditsCount],
          ['Free Memory', numFmt.format(info.availableMemoryMB) + ' MB', 'Jobs: ' + info.jobsCount + ' · Tenants: ' + info.tenantsCount],
        ];
        byId('ops-system').replaceChildren(...items.map(([k, v, sub]) => {
          const c = el('div', null, 'kpi glass');
          c.append(el('div', k, 'kpi-label'), el('div', v, 'kpi-val'), el('div', sub, 'kpi-sub'));
          return c;
        }));
        const poolObj = info.pools || {};
        byId('ops-pools').replaceChildren(...Object.keys(poolObj).sort().map(name => {
          const limit = Math.max(1, Number(poolObj[name]) || 1);
          const running = state.runs.filter(r => r.pool === name && r.status === 'running').length;
          const card = el('div', null, 'pool-card glass');
          const top = el('div', null, 'card-top');
          top.append(el('strong', name), el('span', running + ' / ' + limit + ' active', 'pill neutral'));
          const bar = el('div', null, 'pool-bar');
          const fill = el('div', null, 'pool-fill');
          fill.style.width = Math.min(100, Math.round((running / limit) * 100)) + '%';
          bar.append(fill);
          card.append(top, bar);
          return card;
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
        const res = await api('ops/maintenance', {
          method: 'POST', headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            deleteThreshold: Number(byId('ops-del-thresh').value) || 0.25,
            expireDays: Number(byId('ops-expire-days').value) || 2,
          })
        });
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

    // Global Command Palette (Cmd+K / Ctrl+K)
    function buildCmdList(q) {
      const needle = (q || '').toLowerCase().trim();
      const items = [];
      const push = (group, label, meta, action) => {
        if (needle && !label.toLowerCase().includes(needle) && !group.toLowerCase().includes(needle) && !(meta || '').toLowerCase().includes(needle)) return;
        items.push({ group, label, meta, action });
      };
      for (const [id, lbl] of Object.entries(tabLabels)) {
        push('Views', lbl, 'Jump to view', () => selectTab(byId('tab-' + id)));
      }
      push('Actions', 'Run All Audits', 'POST /api/audits/run', () => { selectTab(byId('tab-models')); byId('models-audit').click(); });
      push('Actions', 'Plan Models', 'POST /api/models/plan', () => { selectTab(byId('tab-models')); byId('models-plan').click(); });
      push('Actions', 'Trigger All Jobs', 'POST /api/jobs/run-all', () => { selectTab(byId('tab-jobs')); byId('jobs-run-all').click(); });
      push('Actions', 'Toggle Theme', 'Auto / Light / Dark', () => byId('theme-toggle').click());
      push('Actions', 'Toggle Sidebar', 'Shortcut: [', () => applyRail(!shell.classList.contains('rail-collapsed')));
      for (const j of state.jobs.slice(0, 60)) {
        push('Jobs', j.id, j.kind + ' · ' + j.pool, () => openJobDetail(j.id, null, 'grid'));
      }
      for (const m of state.models.slice(0, 60)) {
        push('Models', m.name, m.kind, () => { state.dagSelected = m.name; selectTab(byId('tab-dag')); });
      }
      for (const s of state.catalog?.schemas || []) {
        for (const t of (s.tables || []).slice(0, 30)) {
          const full = s.name + '.' + t.name;
          push('Catalog', full, 'SQL SELECT LIMIT 50', () => openInSQLExplorer('SELECT * FROM "' + s.name + '"."' + t.name + '" LIMIT 50', t.name));
        }
      }
      return items.slice(0, 36);
    }

    function renderCmdResults() {
      const wrap = byId('cmd-results');
      if (!state.cmdItems.length) { message(wrap, 'No matching commands.'); return; }
      const nodes = [];
      let lastGroup = '';
      state.cmdItems.forEach((item, idx) => {
        if (item.group !== lastGroup) { lastGroup = item.group; nodes.push(el('div', item.group, 'cmd-group')); }
        const b = el('button', null, 'cmd-item' + (idx === state.cmdActive ? ' active' : ''));
        b.type = 'button';
        b.append(el('span', item.label, 'mono'), el('span', item.meta || '', 'subtle'));
        b.addEventListener('click', () => { closeCmd(); item.action(); });
        nodes.push(b);
      });
      wrap.replaceChildren(...nodes);
    }
    function openCmd() {
      byId('cmd-backdrop').hidden = false;
      byId('cmd-input').value = '';
      state.cmdActive = 0;
      state.cmdItems = buildCmdList('');
      renderCmdResults();
      byId('cmd-input').focus();
    }
    function closeCmd() { byId('cmd-backdrop').hidden = true; }
    byId('cmd-open').addEventListener('click', openCmd);
    byId('cmd-backdrop').addEventListener('click', ev => { if (ev.target === byId('cmd-backdrop')) closeCmd(); });
    byId('cmd-input').addEventListener('input', ev => {
      state.cmdActive = 0;
      state.cmdItems = buildCmdList(ev.target.value);
      renderCmdResults();
    });
    byId('cmd-input').addEventListener('keydown', ev => {
      if (ev.key === 'ArrowDown') { ev.preventDefault(); state.cmdActive = Math.min(state.cmdItems.length - 1, state.cmdActive + 1); renderCmdResults(); }
      else if (ev.key === 'ArrowUp') { ev.preventDefault(); state.cmdActive = Math.max(0, state.cmdActive - 1); renderCmdResults(); }
      else if (ev.key === 'Enter' && state.cmdItems[state.cmdActive]) { ev.preventDefault(); const act = state.cmdItems[state.cmdActive].action; closeCmd(); act(); }
      else if (ev.key === 'Escape') closeCmd();
    });

    // Global Keyboard Shortcuts
    window.addEventListener('keydown', ev => {
      if ((ev.metaKey || ev.ctrlKey) && ev.key.toLowerCase() === 'k') {
        ev.preventDefault();
        if (byId('cmd-backdrop').hidden) openCmd(); else closeCmd();
        return;
      }
      if (ev.key === 'Escape') { closeCmd(); closeDrawer(); return; }
      const tag = (ev.target?.tagName || '').toLowerCase();
      if (['input', 'textarea', 'select'].includes(tag) || ev.metaKey || ev.ctrlKey || ev.altKey) return;
      if (ev.key === '[') applyRail(!shell.classList.contains('rail-collapsed'));
      else if (ev.key.toLowerCase() === 'r') loaders[state.activeTab]?.();
      else if (/^[1-7]$/.test(ev.key)) {
        const idx = Number(ev.key) - 1;
        if (tabs[idx]) selectTab(tabs[idx]);
      }
    });

    // Tabs & Loaders
    const tabs = Array.from(document.querySelectorAll('[role=tab]'));
    const loaders = {
      async overview() {
        try {
          const [h, f, r, j] = await Promise.all([api('health'), api('freshness'), api('runs?limit=120'), api('jobs')]);
          state.health = h; state.freshness = f; state.runs = r; state.jobs = j;
          renderHealth(h); renderHealthStrip(); renderKPIsAndBar(); renderActivity(); renderFreshness(); renderOverviewRuns(); updateNavBadges();
        } catch (e) { message(byId('runs'), e.message, true); }
      },
      async dag() {
        try { drawGraph(await api('lineage')); }
        catch (e) { message(byId('lineage'), e.message, true); }
      },
      async jobs() {
        try {
          const [j, r] = await Promise.all([api('jobs'), api('runs?limit=240')]);
          state.jobs = j; state.runs = r; renderJobView(); updateNavBadges();
        } catch (e) { message(byId('job-list'), e.message, true); }
      },
      async models() {
        try {
          const [m, f, a] = await Promise.all([api('models'), api('freshness'), api('audits')]);
          state.models = m; state.freshness = f; state.audits = a; renderModelsView(); updateNavBadges();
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
    """#
}
