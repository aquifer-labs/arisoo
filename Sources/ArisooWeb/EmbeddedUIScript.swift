enum EmbeddedUIScript {
  static let js = #"""
    (() => {
      'use strict';

      const byId = id => document.getElementById(id);
      const numFmt = new Intl.NumberFormat('en-US', { maximumFractionDigits: 1 });
      const intFmt = new Intl.NumberFormat('en-US');

      const state = {
        health: null,
        system: null,
        dags: [],
        runs: [],
        jobs: [],
        models: [],
        semanticEntries: [],
        audits: [],
        auditResults: null,
        planLines: null,
        freshness: [],
        tenants: [],
        sources: [],
        secrets: [],
        secretNamespaces: ['arisoo'],
        variables: [],
        xcom: [],
        catalog: null,
        catalogTreeData: [],
        graph: { nodes: [], edges: [] },
        activeTab: 'overview',
        themeMode: localStorage.getItem('arisoo-theme') || 'auto',
        refreshSec: 0,
        refreshTimer: null,
        ovWin: '24h',
        matrixMode: 'status',
        matrixPool: '',
        matrixShowAll: false,
        runsFilter: 'all',
        dagMode: 'river',
        dagDir: 'both',
        dagSearch: '',
        dagSelected: null,
        dagSelectedDomain: null,
        dagZoom: 1,
        dagPan: { x: 24, y: 20 },
        explainResult: null,
        explainView: 'tree',
        explainSelectedIdx: 0,
        explainFlowFit: false,
        sqlTabs: [],
        activeSqlTab: 0,
        sqlLimit: '100',
        sqlDiffOpen: false,
        lastQueryResult: null,
        sqlSortCol: -1,
        sqlSortAsc: true,
        sqlResultFilter: '',
        queryHistory: [],
        catSub: 'objects',
        catLayer: '',
        catType: '',
        catSearch: '',
        catSelectedKey: null,
        opsSub: 'memory',
        opsRenderSeq: 0,
        memNs: '',
        memArchived: false,
        memQuery: '',
        memConfirmId: null,
        secretConfirmKey: null,
        varConfirmKey: null,
        xcomConfirmKey: null,
        jobsSearch: '',
        xcomFilter: '',
        activeSnippet: 0,
        cmdItems: [],
        cmdActive: 0,
        detailJobId: null,
        detailRunId: null,
        detailSubTab: 'logs',
        logFilter: 'all',
        logSearch: '',
      };

      const tabOrder = ['overview', 'lineage', 'explain', 'sql', 'catalog', 'memory'];
      const tabNames = {
        overview: 'Overview & Runs',
        lineage: 'Lineage',
        explain: 'EXPLAIN',
        sql: 'ArisooSQL',
        catalog: 'Catalog',
        memory: 'Memory & Ops',
      };
      const tabControls = {
        overview: 'overview',
        lineage: 'lineage-view',
        explain: 'explain-view',
        sql: 'sql',
        catalog: 'catalog-view',
        memory: 'memory',
      };

      const el = (tag, text, cls) => {
        const n = document.createElement(tag);
        if (text != null) n.textContent = String(text);
        if (cls) n.className = cls;
        return n;
      };
      const svgEl = (tag, attrs = {}) => {
        const n = document.createElementNS('http://www.w3.org/2000/svg', tag);
        for (const [k, v] of Object.entries(attrs)) n.setAttribute(k, String(v));
        return n;
      };
      const fmtNum = n => n == null || Number.isNaN(Number(n)) ? '-' : intFmt.format(Number(n));
      const fmtCompact = n => {
        if (n == null || Number.isNaN(Number(n))) return '-';
        const v = Number(n);
        if (v >= 1e6) return (v / 1e6).toFixed(1) + 'M';
        if (v >= 1e3) return (v / 1e3).toFixed(1) + 'k';
        return String(Math.round(v));
      };
      const fmtDur = ms => {
        if (ms == null || Number.isNaN(Number(ms))) return '-';
        const v = Number(ms);
        if (v < 1000) return v.toFixed(v < 10 ? 1 : 0) + ' ms';
        if (v < 60000) return (v / 1000).toFixed(1) + ' s';
        return Math.floor(v / 60000) + 'm ' + Math.round((v % 60000) / 1000) + 's';
      };
      const fmtBytes = b => {
        if (b == null || Number.isNaN(Number(b))) return '';
        const v = Number(b);
        if (v < 1024) return v + ' B';
        if (v < 1024 * 1024) return (v / 1024).toFixed(1) + ' KB';
        return (v / (1024 * 1024)).toFixed(1) + ' MB';
      };
      const relTime = iso => {
        if (!iso) return '-';
        const diff = (Date.now() - new Date(iso).getTime()) / 1000;
        if (Number.isNaN(diff)) return '-';
        if (diff < 60) return Math.max(0, Math.round(diff)) + 's ago';
        if (diff < 3600) return Math.round(diff / 60) + 'm ago';
        if (diff < 86400) return Math.round(diff / 3600) + 'h ago';
        return Math.round(diff / 86400) + 'd ago';
      };
      const shortClock = iso => {
        if (!iso) return '';
        const d = new Date(iso);
        return Number.isNaN(d.getTime()) ? '' : d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', hour12: false });
      };
      const jobNamespace = id => {
        const idx = String(id || '').indexOf('/');
        return idx > 0 ? id.slice(0, idx) : 'core';
      };
      const quoteIdentifier = value => '"' + String(value).replaceAll('"', '""') + '"';

      function statusClass(status) {
        const s = String(status || '').toLowerCase();
        if (['ok', 'healthy', 'succeeded', 'fresh', 'pass', 'available', 'active'].includes(s)) return 'ok';
        if (['failed', 'timed_out', 'error', 'unhealthy', 'degraded'].includes(s)) return 'err';
        if (['running', 'queued', 'pending'].includes(s)) return 'run';
        if (['stale', 'warning', 'warn'].includes(s)) return 'warn';
        return 'skip';
      }

      function statusBadge(status) {
        const span = el('span', null, 'st-text ' + statusClass(status));
        span.append(el('span', null, 'status-dot'), el('span', String(status || '-')));
        return span;
      }

      function toast(msg, isError = false) {
        const t = byId('toast');
        t.textContent = msg;
        t.className = 'toast' + (isError ? ' err' : '');
        t.hidden = false;
        clearTimeout(toast._t);
        toast._t = setTimeout(() => { t.hidden = true; }, 3000);
      }

      async function api(path, options) {
        const response = await fetch('/api/' + path, options);
        let data = {};
        try { data = await response.json(); } catch (_) {}
        if (!response.ok) {
          const err = new Error(data.error || ('HTTP ' + response.status));
          err.status = response.status;
          throw err;
        }
        return data;
      }

      function emptyState(target, title, detail) {
        const box = el('div', null, 'empty-state');
        box.append(el('h3', title), el('p', detail));
        target.replaceChildren(box);
      }

      function makeTable(columns, rows, opts = {}) {
        const wrap = el('div', null, 'data-table-wrap');
        if (!rows.length) {
          emptyState(wrap, opts.emptyTitle || 'No items', opts.emptyText || 'Nothing matches the current filter.');
          return wrap;
        }
        const tbl = el('table', null, 'dt');
        const hr = tbl.createTHead().insertRow();
        columns.forEach((col, ci) => {
          const label = typeof col === 'string' ? col : col.label;
          const th = el('th', label + (opts.sortCol === ci ? (opts.sortAsc ? ' ^' : ' v') : ''), opts.onSort ? 'sortable' : '');
          th.scope = 'col';
          if (typeof col === 'object' && col.title) th.title = col.title;
          if (opts.onSort) th.addEventListener('click', () => opts.onSort(ci));
          hr.append(th);
        });
        const tb = tbl.createTBody();
        rows.forEach((vals, ri) => {
          const tr = tb.insertRow();
          const classes = [];
          if (opts.onRowClick) classes.push('click');
          if (opts.selectedIdx === ri) classes.push('sel-row');
          if (classes.length) tr.className = classes.join(' ');
          if (opts.onRowClick) {
            tr.addEventListener('click', ev => {
              if (ev.target.closest('button, a, input, textarea')) return;
              opts.onRowClick(ri);
            });
          }
          for (const val of vals) {
            const td = tr.insertCell();
            if (val instanceof Node) td.append(val);
            else if (val == null) td.append(el('span', 'NULL', 'null-val'));
            else td.textContent = String(val);
          }
        });
        wrap.append(tbl);
        return wrap;
      }

      // Accessible custom listbox (replaces native dropdowns)
      function mountListbox(host, options, value, onChange, labelPrefix = '') {
        let open = false;
        const safeOpts = options.length ? options : [{ value: '', label: 'None' }];
        let curVal = value;
        let focusedIdx = Math.max(0, safeOpts.findIndex(o => o.value === curVal));
        const wrap = el('div', null, 'listbox-wrap');
        const btn = el('button', null, 'listbox-btn');
        btn.type = 'button';
        btn.setAttribute('aria-haspopup', 'listbox');
        btn.setAttribute('aria-expanded', 'false');
        const lblSpan = el('span');
        const chev = svgEl('svg', { viewBox: '0 0 16 16', fill: 'none', stroke: 'currentColor', 'stroke-width': '1.6', 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true' });
        chev.append(svgEl('path', { d: 'M4 6l4 4 4-4' }));
        btn.append(lblSpan, chev);

        const menu = el('div', null, 'listbox-menu');
        menu.setAttribute('role', 'listbox');
        menu.hidden = true;

        const syncLabel = () => {
          const cur = safeOpts.find(o => o.value === curVal) || safeOpts[0];
          lblSpan.textContent = (labelPrefix ? labelPrefix + ': ' : '') + cur.label;
        };
        const renderMenu = () => {
          menu.replaceChildren(...safeOpts.map((o, i) => {
            const b = el('button', o.label, 'listbox-opt' + (i === focusedIdx ? ' focused' : ''));
            b.type = 'button';
            b.setAttribute('role', 'option');
            b.setAttribute('aria-selected', String(o.value === curVal));
            b.addEventListener('click', ev => {
              ev.stopPropagation();
              curVal = o.value;
              close();
              syncLabel();
              onChange(curVal);
            });
            return b;
          }));
        };
        const close = () => {
          open = false;
          menu.hidden = true;
          btn.setAttribute('aria-expanded', 'false');
        };
        btn.addEventListener('click', ev => {
          ev.stopPropagation();
          open = !open;
          menu.hidden = !open;
          btn.setAttribute('aria-expanded', String(open));
          if (open) {
            focusedIdx = Math.max(0, safeOpts.findIndex(o => o.value === curVal));
            renderMenu();
          }
        });
        btn.addEventListener('keydown', ev => {
          if (ev.key === 'ArrowDown' || ev.key === 'ArrowUp') {
            ev.preventDefault();
            if (!open) { open = true; menu.hidden = false; btn.setAttribute('aria-expanded', 'true'); }
            focusedIdx = (focusedIdx + (ev.key === 'ArrowDown' ? 1 : -1) + safeOpts.length) % safeOpts.length;
            renderMenu();
          } else if (ev.key === 'Enter' && open) {
            ev.preventDefault();
            curVal = safeOpts[focusedIdx].value;
            close();
            syncLabel();
            onChange(curVal);
          } else if (ev.key === 'Escape' && open) {
            ev.preventDefault();
            close();
          }
        });
        document.addEventListener('click', ev => { if (open && !wrap.contains(ev.target)) close(); });
        syncLabel();
        wrap.append(btn, menu);
        host.replaceChildren(wrap);
        return { getValue: () => curVal };
      }

      // Theme sync (single dark token block via data-theme="dark")
      const darkMedia = window.matchMedia ? window.matchMedia('(prefers-color-scheme: dark)') : null;
      function applyTheme() {
        const effectiveDark = state.themeMode === 'dark' || (state.themeMode === 'auto' && darkMedia?.matches);
        if (effectiveDark) document.documentElement.setAttribute('data-theme', 'dark');
        else document.documentElement.removeAttribute('data-theme');
        byId('theme-toggle').textContent = state.themeMode === 'auto' ? (effectiveDark ? 'Auto (Dark)' : 'Auto (Light)') : (effectiveDark ? 'Dark' : 'Light');
        localStorage.setItem('arisoo-theme', state.themeMode);
      }
      if (darkMedia && darkMedia.addEventListener) {
        darkMedia.addEventListener('change', () => { if (state.themeMode === 'auto') applyTheme(); });
      }
      byId('theme-toggle').addEventListener('click', () => {
        const isDarkNow = document.documentElement.getAttribute('data-theme') === 'dark';
        state.themeMode = isDarkNow ? 'light' : 'dark';
        applyTheme();
      });

      const bodyFrame = byId('body-frame');
      if (localStorage.getItem('arisoo-rail') === '1') bodyFrame.classList.add('collapsed');
      byId('rail-collapse').addEventListener('click', () => {
        bodyFrame.classList.toggle('collapsed');
        localStorage.setItem('arisoo-rail', bodyFrame.classList.contains('collapsed') ? '1' : '0');
      });

      function setAutoRefresh(sec) {
        state.refreshSec = Number(sec) || 0;
        clearInterval(state.refreshTimer);
        state.refreshTimer = null;
        if (state.refreshSec > 0) {
          state.refreshTimer = setInterval(() => {
            if (document.visibilityState !== 'visible') return;
            if (!byId('cmd-bg').hidden || !byId('drawer-bg').hidden) return;
            if (state.activeTab === 'sql' || state.activeTab === 'explain') return;
            loaders[state.activeTab]?.();
          }, state.refreshSec * 1000);
        }
      }
      mountListbox(byId('refresh-listbox'), [
        { value: '0', label: 'Off' },
        { value: '10', label: '10s' },
        { value: '30', label: '30s' },
      ], '0', v => { setAutoRefresh(v); toast('Auto-refresh: ' + (v === '0' ? 'Off' : v + 's')); }, 'Refresh');

      // Tooltip
      const tip = byId('tooltip');
      function showTip(ev, text) {
        tip.textContent = text;
        tip.hidden = false;
        tip.style.left = Math.min(window.innerWidth - 320, ev.clientX + 12) + 'px';
        tip.style.top = Math.min(window.innerHeight - 48, ev.clientY + 14) + 'px';
      }
      function hideTip() { tip.hidden = true; }

      // Drawer
      function openDrawer(title, bodyNode) {
        byId('drawer-title').textContent = title;
        byId('drawer-body').replaceChildren(bodyNode);
        byId('drawer-bg').hidden = false;
      }
      function closeDrawer() { byId('drawer-bg').hidden = true; }
      byId('drawer-close').addEventListener('click', closeDrawer);
      byId('drawer-bg').addEventListener('click', ev => { if (ev.target === byId('drawer-bg')) closeDrawer(); });

      // Navigation
      const tabs = Array.from(document.querySelectorAll('[role="tab"]'));
      function updateNavBadges() {
        const latest = new Map();
        for (const r of state.runs) if (!latest.has(r.jobID)) latest.set(r.jobID, r);
        const failedCount = [...latest.values()].filter(r => r.status === 'failed' || r.status === 'timed_out').length;
        const staleCount = state.freshness.filter(f => f.isStale).length;
        const ovBadge = byId('badge-overview');
        if (failedCount > 0) {
          ovBadge.textContent = failedCount + '!';
          ovBadge.className = 'rail-count err';
        } else if (staleCount > 0) {
          ovBadge.textContent = staleCount + '!';
          ovBadge.className = 'rail-count warn';
        } else {
          ovBadge.textContent = '';
          ovBadge.className = 'rail-count';
        }
        const linBadge = byId('badge-lineage');
        linBadge.textContent = state.graph.nodes.length ? String(state.graph.nodes.length) : '';
        const catBadge = byId('badge-catalog');
        const mCount = state.models.length || state.health?.models_count || 0;
        catBadge.textContent = mCount ? String(mCount) : '';
      }

      function switchTab(id, runLoader = true) {
        if (!tabNames[id]) return;
        state.activeTab = id;
        byId('crumb').textContent = tabNames[id];
        for (const t of tabs) {
          const ctrl = t.getAttribute('aria-controls');
          const key = Object.keys(tabControls).find(k => tabControls[k] === ctrl);
          const on = key === id;
          t.setAttribute('aria-selected', String(on));
          t.tabIndex = on ? 0 : -1;
          const panel = byId(ctrl);
          if (panel) panel.hidden = !on;
        }
        if (runLoader) loaders[id]?.();
      }

      tabs.forEach((t, idx) => {
        const key = Object.keys(tabControls).find(k => tabControls[k] === t.getAttribute('aria-controls'));
        t.addEventListener('click', () => switchTab(key));
        t.addEventListener('keydown', ev => {
          if (!['ArrowDown', 'ArrowUp', 'ArrowLeft', 'ArrowRight', 'Home', 'End'].includes(ev.key)) return;
          ev.preventDefault();
          const last = tabs.length - 1;
          const dest = ev.key === 'Home' ? 0 : ev.key === 'End' ? last
            : (idx + (ev.key === 'ArrowDown' || ev.key === 'ArrowRight' ? 1 : -1) + tabs.length) % tabs.length;
          tabs[dest].focus();
          const destKey = Object.keys(tabControls).find(k => tabControls[k] === tabs[dest].getAttribute('aria-controls'));
          switchTab(destKey);
        });
      });

      function renderHealth(data) {
        const pill = byId('health');
        const status = data.status ?? (data.ok === true ? 'ok' : 'unknown');
        const cls = statusClass(status);
        pill.className = 'status-inline' + (cls === 'err' ? ' err' : cls === 'warn' ? ' warn' : '');
        const eng = data.storage_engine || 'ducklake';
        pill.replaceChildren(el('span', null, 'status-dot'), el('span', eng + ' ' + status));
      }

      // Structured Log Viewer
      function classifyLine(line) {
        if (/\b(ERROR|TRACEBACK|EXCEPTION|FATAL|FAILED|TIMEOUT|PANIC)\b/i.test(line)) return 'ERR';
        if (/\b(WARN|WARNING|RETRY|DEPRECATED)\b/i.test(line)) return 'WRN';
        return 'INF';
      }
      function formatLogText(raw) {
        if (!raw) return '';
        const trimmed = String(raw).trim();
        if ((trimmed.startsWith('{') && trimmed.endsWith('}')) || (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
          try { return JSON.stringify(JSON.parse(trimmed), null, 2); } catch (_) { return raw; }
        }
        return raw;
      }
      function buildLogViewer(run) {
        const box = el('div', null, 'log-box');
        const bar = el('div', null, 'log-bar');
        const seg = el('div', null, 'seg');
        ['all', 'err', 'stdout', 'stderr'].forEach(k => {
          const b = el('button', { all: 'All', err: 'Errors', stdout: 'Stdout', stderr: 'Stderr' }[k], state.logFilter === k ? 'active' : '');
          b.type = 'button';
          b.addEventListener('click', () => { state.logFilter = k; renderLines(); });
          seg.append(b);
        });
        const search = el('input', null, 'input');
        search.type = 'search';
        search.placeholder = 'Filter log lines...';
        search.value = state.logSearch;
        search.style.width = '160px';
        search.addEventListener('input', () => { state.logSearch = search.value; renderLines(); });
        const copyBtn = el('button', 'Copy', 'btn ghost sm');
        copyBtn.type = 'button';
        const combined = [
          run.summary ? 'SUMMARY:\n' + formatLogText(run.summary) : '',
          run.errorDetail ? 'ERROR:\n' + formatLogText(run.errorDetail) : '',
          run.stdoutTail ? 'STDOUT:\n' + formatLogText(run.stdoutTail) : '',
          run.stderrTail ? 'STDERR:\n' + formatLogText(run.stderrTail) : '',
        ].filter(Boolean).join('\n\n');
        copyBtn.addEventListener('click', async () => {
          await navigator.clipboard.writeText(combined || '(empty)');
          toast('Copied log');
        });
        const right = el('div', null, 'toolbar');
        right.append(search, copyBtn);
        bar.append(seg, right);

        const linesWrap = el('div', null, 'log-lines');
        const renderLines = () => {
          seg.querySelectorAll('button').forEach((b, i) => {
            b.classList.toggle('active', ['all', 'err', 'stdout', 'stderr'][i] === state.logFilter);
          });
          const needle = (state.logSearch || '').toLowerCase();
          const sections = [
            ['summary', formatLogText(run.summary), false],
            ['err', formatLogText(run.errorDetail), true],
            ['stdout', formatLogText(run.stdoutTail), false],
            ['stderr', formatLogText(run.stderrTail), true],
          ].filter(([k, txt]) => {
            if (!txt) return false;
            if (state.logFilter === 'stdout' && k !== 'stdout' && k !== 'summary') return false;
            if (state.logFilter === 'stderr' && k !== 'stderr' && k !== 'err') return false;
            return true;
          });
          const out = [];
          let num = 1;
          for (const [, txt, defErr] of sections) {
            for (const line of String(txt).split('\n')) {
              const lvl = defErr ? (classifyLine(line) === 'INF' ? 'ERR' : classifyLine(line)) : classifyLine(line);
              if (state.logFilter === 'err' && lvl === 'INF') continue;
              if (needle && !line.toLowerCase().includes(needle)) continue;
              const row = el('div', null, 'log-line');
              row.append(el('span', num++, 'log-ln'), el('span', lvl, 'log-lvl ' + lvl), el('span', line, 'log-txt'));
              out.push(row);
            }
          }
          if (!out.length) out.push(el('div', 'No log lines match this filter.', 'muted'));
          linesWrap.replaceChildren(...out);
        };
        renderLines();
        box.append(bar, linesWrap);
        return box;
      }

      function buildGantt(runsList) {
        const box = el('div');
        const items = runsList.filter(r => r.startedAt).slice(0, 24);
        if (!items.length) { emptyState(box, 'No timed runs', 'Trigger this job to populate timeline bars.'); return box; }
        const starts = items.map(r => new Date(r.startedAt).getTime());
        const ends = items.map((r, i) => r.finishedAt ? Math.max(starts[i] + 50, new Date(r.finishedAt).getTime()) : starts[i] + Math.max(50, Number(r.durationMs || 500)));
        const minT = Math.min(...starts);
        const span = Math.max(1000, Math.max(...ends) - minT);
        items.forEach((r, i) => {
          const row = el('div', null, 'gantt-row');
          const track = el('div', null, 'gantt-track');
          const bar = el('div', null, 'gantt-bar ' + r.status);
          const left = ((starts[i] - minT) / span) * 100;
          bar.style.left = left.toFixed(2) + '%';
          bar.style.width = Math.min(100 - left, Math.max(1.5, ((ends[i] - starts[i]) / span) * 100)).toFixed(2) + '%';
          track.append(bar);
          row.append(el('span', shortClock(r.startedAt) + ' ' + r.trigger, 'mono muted'), track, el('span', fmtDur(r.durationMs), 'num muted'));
          box.append(row);
        });
        return box;
      }

      function openRunDrawer(jobID, run) {
        const job = state.jobs.find(j => j.id === jobID);
        const box = el('div');
        box.style.display = 'flex';
        box.style.flexDirection = 'column';
        box.style.gap = '14px';

        const kv = el('div', null, 'insp-kv');
        const add = (k, v, cls) => { kv.append(el('div', k, 'insp-k'), el('div', v, 'insp-v ' + (cls || 'mono'))); };
        if (run) {
          add('Status', run.status, 'st-text ' + statusClass(run.status));
          add('Run ID', String(run.runID || '').slice(0, 12));
          add('Started', run.startedAt ? new Date(run.startedAt).toLocaleString() : '-');
          add('Duration', fmtDur(run.durationMs));
          add('Trigger', run.trigger || '-');
          add('Exit code', run.exitCode == null ? '-' : String(run.exitCode));
        }
        if (job) {
          add('Pool', job.pool || '-');
          add('Schedule', job.schedule || 'manual');
          add('Kind', job.kind || '-');
        }
        box.append(kv);

        const acts = el('div', null, 'toolbar');
        const trig = el('button', 'Trigger run', 'btn primary sm');
        trig.type = 'button';
        trig.addEventListener('click', async () => {
          trig.disabled = true;
          try {
            const res = await api('jobs/' + encodeURIComponent(jobID) + '/trigger', { method: 'POST' });
            toast(jobID + ': ' + res.status);
            closeDrawer();
            loaders[state.activeTab]?.();
          } catch (e) { toast(e.message, true); }
          finally { trig.disabled = false; }
        });
        acts.append(trig);
        if (job) {
          const sw = el('button', null, 'sw' + (job.enabled !== false ? ' on' : ''));
          sw.type = 'button';
          sw.append(el('span', null, 'sw-track'), el('span', job.enabled !== false ? 'Active' : 'Paused'));
          sw.addEventListener('click', async () => {
            try {
              const updated = await api('jobs/' + encodeURIComponent(job.id) + '/toggle', {
                method: 'POST', headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ enabled: job.enabled === false }),
              });
              job.enabled = updated.enabled;
              toast(job.id + (updated.enabled ? ' resumed' : ' paused'));
              openRunDrawer(jobID, run);
            } catch (e) { toast(e.message, true); }
          });
          acts.append(sw);
        }
        box.append(acts);

        if (run) {
          const subSeg = el('div', null, 'seg');
          const subBody = el('div');
          const jobRuns = state.runs.filter(r => r.jobID === jobID);
          const paintSub = sub => {
            state.detailSubTab = sub;
            subSeg.querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.sub === sub));
            if (sub === 'logs') subBody.replaceChildren(buildLogViewer(run));
            else if (sub === 'gantt') subBody.replaceChildren(buildGantt(jobRuns));
            else {
              const spec = job ? Object.assign({}, job, { secretEnvMap: Object.keys(job.secretEnvMap || {}) }) : { jobID };
              subBody.replaceChildren(el('pre', JSON.stringify(spec, null, 2), 'code-block'));
            }
          };
          [['logs', 'Logs'], ['gantt', 'Timeline'], ['config', 'Config']].forEach(([k, lbl]) => {
            const b = el('button', lbl, state.detailSubTab === k ? 'active' : '');
            b.type = 'button';
            b.dataset.sub = k;
            b.addEventListener('click', () => paintSub(k));
            subSeg.append(b);
          });
          box.append(subSeg, subBody);
          paintSub(state.detailSubTab);
        }
        openDrawer(jobID, box);
      }

      // 1. OVERVIEW & RUNS
      function windowRuns() {
        if (state.ovWin === 'all') return state.runs;
        const hours = { '6h': 6, '24h': 24, '7d': 168 }[state.ovWin] || 24;
        const cutoff = Date.now() - hours * 3600 * 1000;
        return state.runs.filter(r => r.startedAt && new Date(r.startedAt).getTime() >= cutoff);
      }

      function renderOverview() {
        const runs = windowRuns();
        const okCount = runs.filter(r => r.status === 'succeeded').length;
        const failRuns = runs.filter(r => r.status === 'failed' || r.status === 'timed_out');
        const failCount = failRuns.length;
        const terminal = okCount + failCount;
        const rate = terminal > 0 ? ((okCount / terminal) * 100).toFixed(1) + '%' : '-';
        const durs = runs.map(r => Number(r.durationMs)).filter(v => Number.isFinite(v) && v >= 0).sort((a, b) => a - b);
        const medianDur = durs.length ? durs[Math.floor(durs.length / 2)] : null;
        const staleList = state.freshness.filter(f => f.isStale);
        const freeMB = state.health?.available_memory_mb;

        byId('ov-rate').textContent = rate;
        const winLabel = state.ovWin === 'all' ? 'recent history' : 'the last ' + state.ovWin;
        const summaryParts = [okCount + ' of ' + terminal + ' terminal runs succeeded across ' + state.jobs.length + ' configured pipelines in ' + winLabel + '.'];
        if (staleList.length) summaryParts.push(staleList.length + ' model' + (staleList.length === 1 ? ' is' : 's are') + ' past freshness target.');
        if (failCount) summaryParts.push(failCount + ' run' + (failCount === 1 ? ' failed.' : 's failed.'));
        byId('ov-summary').textContent = summaryParts.join(' ');

        const failEl = byId('ov-failed');
        failEl.textContent = String(failCount);
        failEl.className = 'inline-stat-val num' + (failCount > 0 ? ' err' : '');
        const staleEl = byId('ov-stale');
        staleEl.textContent = staleList.length + ' / ' + state.freshness.length;
        staleEl.className = 'inline-stat-val num' + (staleList.length > 0 ? ' warn' : '');
        byId('ov-dur').textContent = fmtDur(medianDur);
        byId('ov-mem').textContent = freeMB != null ? (freeMB >= 1024 ? (freeMB / 1024).toFixed(1) + ' GB' : fmtNum(freeMB) + ' MB') : '-';

        const cta = byId('ov-primary-cta');
        cta.textContent = failCount > 0 ? 'Inspect failure' : 'Refresh';
        cta.onclick = () => {
          if (failCount > 0) openRunDrawer(failRuns[0].jobID, failRuns[0]);
          else loaders.overview();
        };

        // Compact freshness strip (stale first, max 6 inline + overflow link)
        const sortedFresh = [...state.freshness].sort((a, b) => (b.isStale ? 1 : 0) - (a.isStale ? 1 : 0) || (b.ageMinutes || 0) - (a.ageMinutes || 0));
        const shownFresh = sortedFresh.slice(0, 6);
        const nodes = shownFresh.map(f => {
          const b = el('button', null, 'fresh-link' + (f.isStale ? ' stale' : ''));
          b.type = 'button';
          const dot = el('span', null, 'status-dot');
          dot.style.color = f.isStale ? 'var(--warn-mark)' : 'var(--ok-mark)';
          const ageTxt = (f.ageMinutes == null ? '-' : Math.round(f.ageMinutes) + 'm') + (f.maxAgeMinutes != null ? ' / ' + f.maxAgeMinutes + 'm' : '');
          b.append(dot, el('span', f.model, 'mono'), el('span', ageTxt, 'num'));
          b.addEventListener('click', () => { state.catSelectedKey = f.model; state.catSub = 'objects'; switchTab('catalog'); });
          return b;
        });
        if (sortedFresh.length > shownFresh.length) {
          const more = el('button', '+' + (sortedFresh.length - shownFresh.length) + ' more', 'fresh-link');
          more.type = 'button';
          more.addEventListener('click', () => { state.catSub = 'objects'; switchTab('catalog'); });
          nodes.push(more);
        }
        if (!nodes.length) nodes.push(el('span', 'No freshness SLAs reported.', 'dim'));
        byId('fresh-strip-items').replaceChildren(...nodes);

        const pools = [...new Set(state.jobs.map(j => j.pool).filter(Boolean))].sort();
        mountListbox(byId('matrix-pool-lb'), [
          { value: '', label: 'All pools' },
          ...pools.map(p => ({ value: p, label: p })),
        ], state.matrixPool, v => { state.matrixPool = v; renderMatrix(); }, 'Pool');

        renderMatrix();
        renderRecentRuns();
      }

      function renderMatrix() {
        const host = byId('run-matrix');
        const runs = windowRuns();
        const byJob = new Map();
        for (const r of runs) {
          if (!byJob.has(r.jobID)) byJob.set(r.jobID, []);
          byJob.get(r.jobID).push(r);
        }
        let jobList = state.jobs.filter(j => !state.matrixPool || j.pool === state.matrixPool);
        jobList.sort((a, b) => {
          const ar = (byJob.get(a.id) || [])[0];
          const br = (byJob.get(b.id) || [])[0];
          const score = r => !r ? 4 : (r.status === 'failed' || r.status === 'timed_out') ? 0 : r.status === 'running' ? 1 : 2;
          return score(ar) - score(br) || (b.enabled !== false ? 1 : 0) - (a.enabled !== false ? 1 : 0) || a.id.localeCompare(b.id);
        });
        const totalJobs = jobList.length;
        if (!state.matrixShowAll && totalJobs > 16) jobList = jobList.slice(0, 16);
        if (!jobList.length) {
          emptyState(host, 'No matching pipelines', 'Adjust the pool filter or check daemon configuration.');
          return;
        }
        const SLOTS = 16;
        const tbl = el('table', null, 'matrix-table');
        const hr = tbl.createTHead().insertRow();
        hr.append(el('th', 'Pipeline'), el('th', 'Pool'), el('th', 'Schedule'));
        if (state.matrixMode === 'status') {
          for (let i = 0; i < SLOTS; i++) {
            const label = i === 0 ? 'old' : i === SLOTS - 1 ? 'now' : '';
            hr.append(el('th', label, 'slot-th'));
          }
        } else {
          const th = el('th', 'Duration trend (oldest to latest)');
          th.style.textAlign = 'center';
          hr.append(th);
        }
        hr.append(el('th', 'Action'));

        const tb = tbl.createTBody();
        const codeFor = st => st === 'succeeded' ? 'ok' : (st === 'failed' || st === 'timed_out') ? 'err' : st === 'running' ? 'run' : 'skip';
        jobList.forEach(job => {
          const hist = (byJob.get(job.id) || []).slice(0, SLOTS).reverse();
          const pad = Array(Math.max(0, SLOTS - hist.length)).fill(null).concat(hist);
          const tr = tb.insertRow();
          tr.className = 'matrix-row';

          const nameTd = tr.insertCell();
          nameTd.className = 'matrix-dag-cell';
          const nb = el('button', job.id, 'matrix-dag-btn');
          nb.type = 'button';
          nb.addEventListener('click', () => openRunDrawer(job.id, hist[hist.length - 1] || null));
          nameTd.append(nb);

          tr.append(el('td', job.pool || '-', 'muted'), el('td', job.schedule || 'manual', 'mono dim'));

          if (state.matrixMode === 'status') {
            pad.forEach(run => {
              const td = tr.insertCell();
              td.className = 'matrix-cell';
              const st = run ? codeFor(run.status) : 'skip';
              const btn = el('button', null, 'm-dot ' + st);
              btn.type = 'button';
              if (run) {
                btn.setAttribute('aria-label', job.id + ' ' + run.status + ' ' + fmtDur(run.durationMs));
                btn.addEventListener('mouseenter', e => showTip(e, job.id + ' | ' + shortClock(run.startedAt) + ' | ' + run.status + ' | ' + fmtDur(run.durationMs)));
                btn.addEventListener('mouseleave', hideTip);
                btn.addEventListener('click', () => openRunDrawer(job.id, run));
              } else {
                btn.disabled = true;
                btn.style.cursor = 'default';
              }
              td.append(btn);
            });
          } else {
            const td = tr.insertCell();
            const strip = el('div', null, 'matrix-bars');
            const maxD = Math.max(100, ...hist.map(r => Number(r.durationMs || 0)));
            pad.forEach(run => {
              const b = el('button', null, 'm-bar ' + (run ? codeFor(run.status) : 'skip'));
              b.type = 'button';
              if (run) {
                const h = Math.max(4, Math.round(4 + (Math.sqrt(Math.max(0, Number(run.durationMs || 0))) / Math.sqrt(maxD)) * 14));
                b.style.height = h + 'px';
                b.addEventListener('mouseenter', e => showTip(e, job.id + ' | ' + shortClock(run.startedAt) + ' | ' + fmtDur(run.durationMs)));
                b.addEventListener('mouseleave', hideTip);
                b.addEventListener('click', () => openRunDrawer(job.id, run));
              } else {
                b.style.height = '3px';
                b.disabled = true;
              }
              strip.append(b);
            });
            td.append(strip);
          }

          const actTd = tr.insertCell();
          const trig = el('button', 'Run', 'btn sm');
          trig.type = 'button';
          trig.disabled = job.enabled === false;
          trig.addEventListener('click', async () => {
            trig.disabled = true;
            try {
              const res = await api('jobs/' + encodeURIComponent(job.id) + '/trigger', { method: 'POST' });
              toast(job.id + ': ' + res.status);
              loaders.overview();
            } catch (e) { toast(e.message, true); }
            finally { trig.disabled = job.enabled === false; }
          });
          actTd.append(trig);
        });

        const nodes = [tbl];
        if (totalJobs > 16) {
          const foot = el('div', null, 'toolbar');
          foot.style.padding = '8px 12px';
          foot.style.background = 'var(--bg-subtle)';
          foot.style.borderTop = '1px solid var(--line)';
          const toggle = el('button', state.matrixShowAll ? 'Show top 16 pipelines' : 'Show all ' + totalJobs + ' pipelines', 'btn ghost sm');
          toggle.type = 'button';
          toggle.addEventListener('click', () => { state.matrixShowAll = !state.matrixShowAll; renderMatrix(); });
          foot.append(toggle);
          nodes.push(foot);
        }
        host.replaceChildren(...nodes);
      }

      function renderRecentRuns() {
        const list = windowRuns().filter(r => {
          if (state.runsFilter === 'all') return true;
          if (state.runsFilter === 'failed') return r.status === 'failed' || r.status === 'timed_out';
          return r.status === state.runsFilter;
        }).slice(0, 30);
        byId('recent-runs').replaceChildren(makeTable(
          ['Pipeline', 'Status', 'Pool', 'Started', 'Duration'],
          list.map(r => [
            el('span', r.jobID, 'mono'),
            statusBadge(r.status),
            el('span', r.pool || '-', 'muted'),
            el('span', relTime(r.startedAt), 'num muted'),
            el('span', fmtDur(r.durationMs), 'num'),
          ]),
          {
            emptyTitle: 'No matching runs',
            emptyText: 'No runs match the selected window and status filter.',
            onRowClick: i => openRunDrawer(list[i].jobID, list[i]),
          }
        ));
      }

      byId('matrix-mode').querySelectorAll('button').forEach(b => {
        b.addEventListener('click', () => {
          state.matrixMode = b.dataset.mode;
          byId('matrix-mode').querySelectorAll('button').forEach(x => x.classList.toggle('active', x === b));
          renderMatrix();
        });
      });
      byId('runs-filter').querySelectorAll('button').forEach(b => {
        b.addEventListener('click', () => {
          state.runsFilter = b.dataset.st;
          byId('runs-filter').querySelectorAll('button').forEach(x => x.classList.toggle('active', x === b));
          renderRecentRuns();
        });
      });
      byId('ov-window').querySelectorAll('button').forEach(b => {
        b.addEventListener('click', () => {
          state.ovWin = b.dataset.win;
          byId('ov-window').querySelectorAll('button').forEach(x => x.classList.toggle('active', x === b));
          renderOverview();
        });
      });

      // 2. HYDROLOGIC LINEAGE GRAPH
      function baseLayerRank(layer) {
        const l = String(layer || '').toLowerCase();
        if (['raw', 'source', 'external'].includes(l)) return 0;
        if (['ref', 'seed', 'dim'].includes(l)) return 1;
        if (['stg', 'staging'].includes(l)) return 2;
        if (['core', 'dds', 'fin', 'ops'].includes(l)) return 3;
        if (['mart', 'marts'].includes(l)) return 4;
        if (['serve', 'tenant', 'serving'].includes(l)) return 5;
        return 3;
      }
      const rankTitles = ['Sources', 'Reference', 'Staging', 'Core', 'Marts', 'Serving', 'Derived', 'Outputs'];

      function buildLineageModel() {
        const freshMap = new Map(state.freshness.map(f => [String(f.model || '').toLowerCase(), f]));
        const nodes = new Map();
        for (const raw of state.graph.nodes || []) {
          const id = typeof raw === 'string' ? raw : (raw.id ?? raw.name);
          if (typeof id !== 'string') continue;
          const schema = raw.schema || (id.includes('.') ? id.split('.')[0] : 'main');
          const fresh = raw.freshness || (freshMap.get(id.toLowerCase())?.isStale ? 'stale' : (freshMap.has(id.toLowerCase()) ? 'fresh' : ''));
          nodes.set(id, {
            id,
            label: String(raw.label ?? id),
            kind: raw.kind || 'model',
            schema,
            layer: raw.layer || schema,
            scope: raw.scope || 'shared',
            doc: raw.doc || '',
            sql: raw.sql || '',
            audits: raw.audits || [],
            freshness: fresh,
            rowCount: raw.rowCount ?? null,
            sizeMB: raw.sizeMB ?? null,
            dataFiles: raw.dataFiles ?? null,
            deleteFiles: raw.deleteFiles ?? 0,
            prev: [],
            next: [],
            col: 0,
          });
        }
        const edges = [];
        for (const e of state.graph.edges || []) {
          const from = nodes.get(e.from ?? e.source);
          const to = nodes.get(e.to ?? e.target);
          if (!from || !to || from.id === to.id) continue;
          from.next.push(to);
          to.prev.push(from);
          edges.push([from.id, to.id]);
        }
        return { nodes, edges };
      }

      function collectPath(nodes, startId, dir) {
        const start = nodes.get(startId);
        if (!start) return null;
        if (dir === 'hop1') {
          return new Set([startId, ...start.prev.map(p => p.id), ...start.next.map(n => n.id)]);
        }
        const keep = new Set([startId]);
        const walk = (node, forward) => {
          for (const nxt of (forward ? node.next : node.prev)) {
            if (!keep.has(nxt.id)) { keep.add(nxt.id); walk(nxt, forward); }
          }
        };
        if (dir === 'up' || dir === 'both') walk(start, false);
        if (dir === 'down' || dir === 'both') walk(start, true);
        return keep;
      }

      function assignTopologicalCols(visList) {
        const visSet = new Set(visList.map(n => n.id));
        for (const n of visList) n.col = baseLayerRank(n.layer);
        // Relax col(v) >= col(u) + 1 bounded against cycles
        const maxPasses = Math.min(12, visList.length);
        for (let pass = 0; pass < maxPasses; pass++) {
          let changed = false;
          for (const u of visList) {
            for (const v of u.next) {
              if (!visSet.has(v.id)) continue;
              if (v.col <= u.col && u.col + 1 <= 7) {
                v.col = u.col + 1;
                changed = true;
              }
            }
          }
          if (!changed) break;
        }
        // Normalize column indices compactly while preserving order
        const usedCols = [...new Set(visList.map(n => n.col))].sort((a, b) => a - b);
        const colMap = new Map(usedCols.map((c, i) => [c, i]));
        const columns = usedCols.map(c => ({ orig: c, title: rankTitles[c] || ('Layer ' + c), nodes: [] }));
        for (const n of visList) {
          const ci = colMap.get(n.col);
          n.ci = ci;
          columns[ci].nodes.push(n);
        }
        columns.forEach(c => c.nodes.sort((a, b) => String(a.schema || '').localeCompare(String(b.schema || '')) || String(a.label || '').localeCompare(String(b.label || ''))));
        // 3-pass Sugiyama barycenter ordering
        const orderIndex = () => {
          const idx = new Map();
          columns.forEach(c => c.nodes.forEach((n, i) => idx.set(n.id, i)));
          return idx;
        };
        for (let pass = 0; pass < 3; pass++) {
          let idx = orderIndex();
          for (let ci = 1; ci < columns.length; ci++) {
            columns[ci].nodes.sort((a, b) => {
              const ap = a.prev.filter(p => visSet.has(p.id));
              const bp = b.prev.filter(p => visSet.has(p.id));
              const am = ap.length ? ap.reduce((s, p) => s + (idx.get(p.id) ?? 0), 0) / ap.length : (idx.get(a.id) ?? 0);
              const bm = bp.length ? bp.reduce((s, p) => s + (idx.get(p.id) ?? 0), 0) / bp.length : (idx.get(b.id) ?? 0);
              return am - bm || a.label.localeCompare(b.label);
            });
          }
          idx = orderIndex();
          for (let ci = columns.length - 2; ci >= 0; ci--) {
            columns[ci].nodes.sort((a, b) => {
              const an = a.next.filter(x => visSet.has(x.id));
              const bn = b.next.filter(x => visSet.has(x.id));
              const am = an.length ? an.reduce((s, x) => s + (idx.get(x.id) ?? 0), 0) / an.length : (idx.get(a.id) ?? 0);
              const bm = bn.length ? bn.reduce((s, x) => s + (idx.get(x.id) ?? 0), 0) / bn.length : (idx.get(b.id) ?? 0);
              return am - bm || a.label.localeCompare(b.label);
            });
          }
        }
        return columns;
      }

      function applyDagTransform() {
        const svg = byId('lineage').querySelector('svg');
        if (!svg) return;
        svg.style.transform = `translate(${state.dagPan.x}px, ${state.dagPan.y}px) scale(${state.dagZoom})`;
        byId('dag-zoom-readout').textContent = Math.round(state.dagZoom * 100) + '%';
      }

      function fitDag() {
        const wrap = byId('lineage-canvas');
        const svg = byId('lineage').querySelector('svg');
        if (!svg) return;
        const vw = wrap.clientWidth || 960;
        const vh = wrap.clientHeight || 620;
        const sw = Number(svg.getAttribute('width')) || 1100;
        const sh = Number(svg.getAttribute('height')) || 480;
        // Fill ~88% of canvas width (polish note #2)
        const zoomW = (vw * 0.88) / sw;
        const zoomH = (vh * 0.90) / sh;
        state.dagZoom = Math.min(1.12, Math.max(0.28, Math.min(zoomW, zoomH)));
        state.dagPan = {
          x: Math.max(16, (vw - sw * state.dagZoom) / 2),
          y: Math.max(16, (vh - sh * state.dagZoom) / 2),
        };
        applyDagTransform();
      }

      function setDagViewMode(mode) {
        state.dagMode = mode;
        byId('dag-mode').querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.mode === mode));
        renderLineage();
      }

      function renderLineage() {
        const mount = byId('lineage');
        const { nodes, edges } = buildLineageModel();
        if (!nodes.size) {
          emptyState(mount, 'No lineage data', 'Run or define SQL models to populate the lineage graph.');
          byId('lineage-hint').textContent = '0 assets.';
          renderLineageInspector(nodes);
          return;
        }
        const needle = state.dagSearch.trim().toLowerCase();

        if (state.dagMode === 'domain') {
          const domMap = new Map();
          for (const n of nodes.values()) {
            if (!domMap.has(n.schema)) {
              domMap.set(n.schema, { id: n.schema, label: n.schema, schema: n.schema, layer: n.layer, count: 0, stale: 0, prev: [], next: [] });
            }
            const d = domMap.get(n.schema);
            d.count++;
            if (n.freshness === 'stale') d.stale++;
          }
          const edgeCount = new Map();
          for (const [f, t] of edges) {
            const fs = nodes.get(f).schema;
            const ts = nodes.get(t).schema;
            if (fs === ts) continue;
            const k = fs + '->' + ts;
            edgeCount.set(k, (edgeCount.get(k) || 0) + 1);
          }
          for (const k of edgeCount.keys()) {
            const [fs, ts] = k.split('->');
            const fd = domMap.get(fs), td = domMap.get(ts);
            if (!fd.next.includes(td)) fd.next.push(td);
            if (!td.prev.includes(fd)) td.prev.push(fd);
          }
          const columns = assignTopologicalCols([...domMap.values()]);
          const colW = 186, colGap = 104, rowH = 74, rowGap = 32, padX = 32, padTop = 58;
          const pos = new Map();
          let maxRows = 1;
          columns.forEach((col, ci) => {
            maxRows = Math.max(maxRows, col.nodes.length);
            col.nodes.forEach((d, ri) => {
              pos.set(d.id, { x: padX + ci * (colW + colGap), y: padTop + ri * (rowH + rowGap), d });
            });
          });
          const width = Math.max(820, padX * 2 + columns.length * colW + Math.max(0, columns.length - 1) * colGap);
          const height = Math.max(360, padTop + maxRows * (rowH + rowGap) + 34);
          const svg = svgEl('svg', { width, height, role: 'img', 'aria-label': 'Domain lineage map' });
          columns.forEach((col, ci) => {
            const x = padX + ci * (colW + colGap);
            if (ci > 0) svg.append(svgEl('line', { x1: x - colGap / 2, y1: 18, x2: x - colGap / 2, y2: height - 20, class: 'dag-col-line' }));
            const hdr = svgEl('text', { x, y: 34, class: 'dag-col-label' });
            hdr.textContent = col.title + ' ';
            const cs = svgEl('tspan', { class: 'dag-col-count' });
            cs.textContent = '(' + col.nodes.length + ')';
            hdr.append(cs);
            svg.append(hdr);
          });
          for (const [k, cnt] of edgeCount.entries()) {
            const [fs, ts] = k.split('->');
            const p1 = pos.get(fs), p2 = pos.get(ts);
            if (!p1 || !p2) continue;
            const x1 = p1.x + colW, y1 = p1.y + rowH / 2;
            const x2 = p2.x, y2 = p2.y + rowH / 2;
            const dx = Math.max(36, Math.abs(x2 - x1) * 0.5);
            const d = `M ${x1} ${y1} C ${x1 + dx} ${y1}, ${x2 - dx} ${y2}, ${x2} ${y2}`;
            svg.append(svgEl('path', { d, class: 'dag-edge', 'stroke-width': Math.min(3.5, 1.4 + cnt * 0.25) }));
            const lbl = svgEl('text', { x: (x1 + x2) / 2, y: (y1 + y2) / 2 - 6, 'text-anchor': 'middle', class: 'dag-node-meta dag-halo' });
            lbl.textContent = cnt + (cnt === 1 ? ' flow' : ' flows');
            svg.append(lbl);
          }
          for (const info of pos.values()) {
            const d = info.d;
            const g = svgEl('g', { class: 'dag-node', transform: `translate(${info.x} ${info.y})`, tabindex: 0, role: 'button' });
            g.append(svgEl('rect', { class: 'node-box', width: colW, height: rowH, rx: 6 }));
            g.append(svgEl('circle', { cx: 16, cy: 26, r: 4, fill: d.stale ? 'var(--warn-mark)' : 'var(--accent)' }));
            const t = svgEl('text', { class: 'dag-node-title', x: 28, y: 30 });
            t.textContent = d.id;
            const m = svgEl('text', { class: 'dag-node-meta', x: 16, y: 52 });
            m.textContent = d.count + ' assets' + (d.stale ? ', ' + d.stale + ' stale' : '');
            g.append(t, m);
            g.addEventListener('click', () => {
              state.dagSelectedDomain = d.id;
              state.dagSelected = null;
              setDagViewMode('river');
            });
            svg.append(g);
          }
          mount.replaceChildren(svg);
          fitDag();
          byId('lineage-hint').textContent = `Domain map: ${domMap.size} schemas across ${columns.length} topological layers. Click a domain to inspect its assets.`;
          renderLineageInspector(nodes);
          return;
        }

        const activePath = state.dagSelected ? collectPath(nodes, state.dagSelected, state.dagDir) : null;
        let visList;
        if (state.dagMode === 'focus' && activePath) {
          visList = [...nodes.values()].filter(n => activePath.has(n.id));
        } else if (state.dagSelectedDomain && state.dagMode !== 'focus') {
          const domIds = new Set([...nodes.values()].filter(n => n.schema === state.dagSelectedDomain).map(n => n.id));
          for (const n of nodes.values()) {
            if (domIds.has(n.id)) {
              n.prev.forEach(p => domIds.add(p.id));
              n.next.forEach(x => domIds.add(x.id));
            }
          }
          visList = [...nodes.values()].filter(n => domIds.has(n.id));
        } else {
          visList = [...nodes.values()];
        }
        const visIds = new Set(visList.map(n => n.id));
        const columns = assignTopologicalCols(visList);
        const colW = 196, colGap = 48, rowH = 56, rowGap = 16, padX = 24, padTop = 58;
        const pos = new Map();
        const maxRows = Math.max(1, ...columns.map(c => c.nodes.length));
        columns.forEach((col, ci) => {
          const offsetY = padTop + Math.max(0, (Math.min(maxRows, 6) - col.nodes.length) * (rowH + rowGap) * 0.35);
          col.nodes.forEach((n, ri) => {
            pos.set(n.id, { x: padX + ci * (colW + colGap), y: offsetY + ri * (rowH + rowGap), n });
          });
        });
        const width = Math.max(920, padX * 2 + columns.length * colW + Math.max(0, columns.length - 1) * colGap);
        const height = Math.max(360, padTop + maxRows * (rowH + rowGap) + 40);
        const svg = svgEl('svg', { width, height, role: 'img', 'aria-label': 'Hydrologic lineage graph' });

        columns.forEach((col, ci) => {
          const x = padX + ci * (colW + colGap);
          if (ci > 0) svg.append(svgEl('line', { x1: x - colGap / 2, y1: 18, x2: x - colGap / 2, y2: height - 20, class: 'dag-col-line' }));
          const hdr = svgEl('text', { x, y: 34, class: 'dag-col-label' });
          hdr.textContent = col.title + ' ';
          const cs = svgEl('tspan', { class: 'dag-col-count' });
          cs.textContent = '(' + col.nodes.length + ')';
          hdr.append(cs);
          svg.append(hdr);
        });

        const paintEdges = hotPass => {
          for (const [f, t] of edges) {
            if (!visIds.has(f) || !visIds.has(t)) continue;
            const p1 = pos.get(f), p2 = pos.get(t);
            const isHot = activePath && activePath.has(f) && activePath.has(t);
            if (Boolean(isHot) !== hotPass) continue;
            const x1 = p1.x + colW, y1 = p1.y + rowH / 2;
            const x2 = p2.x, y2 = p2.y + rowH / 2;
            const dx = Math.max(36, Math.abs(x2 - x1) * 0.52);
            const d = `M ${x1} ${y1} C ${x1 + dx} ${y1}, ${x2 - dx} ${y2}, ${x2} ${y2}`;
            const cls = 'dag-edge' + (isHot ? ' hot' : (activePath ? ' dim' : ''));
            svg.append(svgEl('path', { d, class: cls, 'stroke-width': isHot ? 2.2 : 1.3 }));
          }
        };
        paintEdges(false);
        paintEdges(true);

        for (const info of pos.values()) {
          const n = info.n;
          const isSel = n.id === state.dagSelected;
          const inPath = activePath && activePath.has(n.id);
          const matchSearch = !needle || n.id.toLowerCase().includes(needle);
          const isDim = (activePath && !inPath) || !matchSearch;
          const g = svgEl('g', {
            class: 'dag-node' + (isSel ? ' selected' : inPath ? ' in-path' : '') + (isDim ? ' dim' : ''),
            transform: `translate(${info.x} ${info.y})`,
            tabindex: 0,
            role: 'button',
            'aria-label': n.id,
          });
          g.append(svgEl('rect', { class: 'node-box', width: colW, height: rowH, rx: 6 }));
          const dotColor = n.freshness === 'stale' ? 'var(--warn-mark)' : n.kind === 'seed' ? 'var(--ok-mark)' : n.kind === 'view' ? 'var(--ink-3)' : 'var(--accent)';
          g.append(svgEl('circle', { cx: 14, cy: 22, r: 3.5, fill: dotColor }));
          const shortName = n.label.includes('.') ? n.label.split('.').slice(1).join('.') : n.label;
          const title = svgEl('text', { class: 'dag-node-title dag-halo', x: 24, y: 25 });
          title.textContent = shortName.length > 21 ? shortName.slice(0, 20) + '...' : shortName;
          const metaParts = [n.kind];
          if (n.rowCount != null) metaParts.push(fmtCompact(n.rowCount));
          if (n.sizeMB != null && n.sizeMB >= 0.1) metaParts.push(n.sizeMB.toFixed(1) + ' MB');
          const meta = svgEl('text', { class: 'dag-node-meta dag-halo', x: 14, y: 43 });
          meta.textContent = metaParts.join(' · ');
          g.append(title, meta);
          g.addEventListener('click', () => { state.dagSelected = n.id; renderLineage(); });
          g.addEventListener('keydown', e => {
            if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); state.dagSelected = n.id; renderLineage(); }
          });
          svg.append(g);
        }

        mount.replaceChildren(svg);
        fitDag();
        const scopeText = state.dagSelectedDomain ? ` (domain: ${state.dagSelectedDomain})` : '';
        byId('lineage-hint').textContent = `${visList.length} assets across ${columns.length} topological layers${scopeText}. Active trace: ${state.dagSelected || 'none'} (${state.dagDir}).`;
        renderLineageInspector(nodes);
      }

      function renderLineageInspector(nodes) {
        const panel = byId('dag-inspector');
        const stage = byId('lineage-stage');
        const n = state.dagSelected ? nodes.get(state.dagSelected) : null;
        if (!n) {
          panel.hidden = true;
          stage.classList.remove('has-inspector');
          return;
        }
        panel.hidden = false;
        stage.classList.add('has-inspector');

        const head = el('div', null, 'insp-head');
        head.append(el('div', n.id, 'insp-title'));
        const closeB = el('button', 'Clear', 'btn ghost sm');
        closeB.type = 'button';
        closeB.addEventListener('click', () => {
          state.dagSelected = null;
          state.dagSelectedDomain = null;
          setDagViewMode('river');
        });
        head.append(closeB);

        const kv = el('div', null, 'insp-kv');
        const addKV = (k, v, cls) => { kv.append(el('div', k, 'insp-k'), el('div', v, 'insp-v ' + (cls || ''))); };
        addKV('Layer', n.layer);
        addKV('Kind', n.kind);
        addKV('Scope', typeof n.scope === 'string' ? n.scope : 'tenant');
        if (n.freshness) addKV('Freshness', n.freshness, 'st-text ' + statusClass(n.freshness));
        if (n.rowCount != null) addKV('Rows', fmtNum(n.rowCount));
        addKV('Parquet', n.sizeMB != null && n.sizeMB > 0 ? n.sizeMB.toFixed(2) + ' MB (' + (n.dataFiles || 0) + ' files)' : 'Virtual / view');

        const parts = [head, kv];
        if (n.doc) {
          const desc = el('p', n.doc, 'muted');
          desc.style.margin = '0';
          desc.style.fontSize = 'var(--text-sub)';
          parts.push(desc);
        }

        const acts = el('div', null, 'toolbar');
        const sqlBtn = el('button', 'Open in ArisooSQL', 'btn primary sm');
        sqlBtn.type = 'button';
        sqlBtn.addEventListener('click', () => openInSQL(n.sql || ('SELECT * FROM ' + n.id + ' LIMIT 100;'), n.label));
        const expBtn = el('button', 'Explain plan', 'btn sm');
        expBtn.type = 'button';
        expBtn.addEventListener('click', () => {
          const q = 'SELECT * FROM ' + n.id + ' LIMIT 100';
          switchTab('explain', false);
          runExplainFor(q, true);
        });
        acts.append(sqlBtn, expBtn);
        parts.push(acts);

        const buildLinks = (label, list) => {
          const box = el('div');
          box.append(el('div', `${label} (${list.length})`, 'insp-k'));
          const ll = el('div', null, 'link-list');
          if (!list.length) ll.append(el('span', 'None', 'dim'));
          list.forEach(item => {
            const b = el('button', item.id, 'link-item');
            b.type = 'button';
            b.addEventListener('click', () => { state.dagSelected = item.id; setDagViewMode('focus'); });
            ll.append(b);
          });
          box.append(ll);
          return box;
        };
        parts.push(buildLinks('Upstream', n.prev), buildLinks('Downstream', n.next));
        if (n.sql) parts.push(el('div', 'Model SQL', 'insp-k'), el('pre', n.sql, 'code-block'));
        panel.replaceChildren(...parts);
      }

      const lCanvas = byId('lineage-canvas');
      let panDrag = null;
      lCanvas.addEventListener('pointerdown', e => {
        if (e.target.closest('.dag-node')) return;
        panDrag = { x: e.clientX - state.dagPan.x, y: e.clientY - state.dagPan.y };
        lCanvas.classList.add('panning');
      });
      window.addEventListener('pointermove', e => {
        if (!panDrag) return;
        state.dagPan.x = e.clientX - panDrag.x;
        state.dagPan.y = e.clientY - panDrag.y;
        applyDagTransform();
      });
      window.addEventListener('pointerup', () => { panDrag = null; lCanvas.classList.remove('panning'); });
      lCanvas.addEventListener('wheel', e => {
        if (!(e.metaKey || e.ctrlKey)) return;
        e.preventDefault();
        state.dagZoom = Math.min(2.2, Math.max(0.25, state.dagZoom * (e.deltaY < 0 ? 1.12 : 0.89)));
        applyDagTransform();
      }, { passive: false });
      byId('dag-zoom-in').addEventListener('click', () => { state.dagZoom = Math.min(2.2, state.dagZoom * 1.15); applyDagTransform(); });
      byId('dag-zoom-out').addEventListener('click', () => { state.dagZoom = Math.max(0.25, state.dagZoom / 1.15); applyDagTransform(); });
      byId('dag-fit').addEventListener('click', fitDag);
      byId('dag-search').addEventListener('input', e => { state.dagSearch = e.target.value; renderLineage(); });
      byId('dag-mode').querySelectorAll('button').forEach(b => {
        b.addEventListener('click', () => {
          if (b.dataset.mode === 'river') state.dagSelectedDomain = null;
          setDagViewMode(b.dataset.mode);
        });
      });
      byId('dag-dir').querySelectorAll('button').forEach(b => {
        b.addEventListener('click', () => {
          state.dagDir = b.dataset.dir;
          byId('dag-dir').querySelectorAll('button').forEach(x => x.classList.toggle('active', x === b));
          renderLineage();
        });
      });

      // 3. READABLE EXPLAIN VISUALIZER
      function opName(n) {
        if (!n) return 'OPERATOR';
        return String(n.operator_name || n.type || n.name || 'OPERATOR');
      }
      function opTiming(n) {
        const v = Number(n?.operator_timing ?? n?.timing ?? 0);
        return Number.isFinite(v) && v > 0 ? v : 0;
      }
      function opRows(n) {
        const raw = n?.operator_cardinality ?? n?.intermediate_rows ?? n?.rows_scanned ?? n?.extra_info?.['Estimated Cardinality'];
        if (raw == null || raw === '') return null;
        const v = Number(String(raw).replace(/[^0-9.\-]/g, ''));
        return Number.isFinite(v) ? v : null;
      }
      function opNote(n) {
        const ex = n?.extra_info || {};
        const pick = ex.Table || ex.Function || ex.Condition || ex.Predicate || ex.Groups || ex['Order By'] || ex.Projections || '';
        if (Array.isArray(pick)) return pick.slice(0, 4).join(', ');
        return String(pick);
      }
      function extractPlanRoots(plan) {
        if (!plan) return [];
        let roots = Array.isArray(plan) ? plan
          : (Array.isArray(plan.operator) ? plan.operator
            : (plan.operator && typeof plan.operator === 'object' ? [plan.operator] : [plan]));
        // Unwrap empty top-level EXECUTE / EXPLAIN_ANALYZE shells
        while (roots.length === 1 && Array.isArray(roots[0]?.children) && roots[0].children.length >= 1) {
          const nm = opName(roots[0]).toUpperCase();
          if (nm === 'RESULT_COLLECTOR' || nm === 'EXECUTE' || nm === 'EXPLAIN_ANALYZE' || nm === 'QUERY' || (!roots[0].operator_name && !roots[0].type && roots[0].name === undefined)) {
            roots = roots[0].children;
          } else {
            break;
          }
        }
        return roots;
      }
      function flattenPlan(roots) {
        const out = [];
        const visit = (node, depth, parentIdx) => {
          if (!node || typeof node !== 'object' || out.length >= 400) return;
          const idx = out.length;
          out.push({ node, depth, parentIdx });
          (node.children || []).forEach(c => visit(c, depth + 1, idx));
        };
        roots.forEach(r => visit(r, 0, -1));
        return out;
      }

      function renderExplain() {
        const res = state.explainResult;
        const summary = byId('explain-summary');
        const body = byId('explain-body');
        if (!res) {
          summary.replaceChildren();
          emptyState(body, 'No execution plan yet', 'Click Run Analyze above or run Explain from the ArisooSQL editor.');
          return;
        }
        const roots = extractPlanRoots(res.plan);
        const flat = flattenPlan(roots);
        if (!flat.length) {
          summary.replaceChildren();
          body.replaceChildren(el('pre', res.rawText || JSON.stringify(res, null, 2), 'code-block'));
          return;
        }
        if (state.explainSelectedIdx >= flat.length) state.explainSelectedIdx = 0;
        const maxTime = Math.max(...flat.map(r => opTiming(r.node)), 0.000001);
        const totalOpTime = Math.max(0.000001, flat.reduce((s, r) => s + opTiming(r.node), 0));
        const peakRows = Math.max(0, ...flat.map(r => opRows(r.node) || 0));
        const heaviest = flat.reduce((a, b) => (opTiming(b.node) > opTiming(a.node) ? b : a), flat[0]);
        const heaviestName = opName(heaviest.node);
        const hTime = opTiming(heaviest.node);
        const sharePct = hTime > 0 ? ' (' + ((hTime / totalOpTime) * 100).toFixed(0) + '%)' : '';

        summary.replaceChildren(...[
          ['Wall time', fmtDur(res.elapsedMs || 0)],
          ['Operators', String(flat.length)],
          ['Peak rows', fmtCompact(peakRows)],
          ['Heaviest op', heaviestName + sharePct],
        ].map(([k, v], i) => {
          const s = el('div', null, 'inline-stat');
          if (i === 0) { s.style.borderLeft = '0'; s.style.paddingLeft = '0'; }
          s.append(el('span', v, 'inline-stat-val num'), el('span', k, 'inline-stat-lbl'));
          return s;
        }));

        const fitBtn = byId('explain-fit');
        if (fitBtn) fitBtn.hidden = state.explainView !== 'flow';
        if (state.explainView === 'raw') {
          body.replaceChildren(el('pre', JSON.stringify(res.plan || res, null, 2), 'code-block'));
          return;
        }

        const split = el('div', null, 'explain-split');
        const main = el('div', null, 'explain-main');
        const insp = el('aside', null, 'inspector');

        const drawInsp = idx => {
          const item = flat[idx];
          const n = item.node;
          const timing = opTiming(n);
          const pct = timing > 0 ? ((timing / totalOpTime) * 100).toFixed(1) + '% of op time' : 'plan only';
          const card = opRows(n);
          const head = el('div', null, 'insp-head');
          head.append(el('div', opName(n), 'insp-title'));
          const kv = el('div', null, 'insp-kv');
          const add = (k, v) => { kv.append(el('div', k, 'insp-k'), el('div', v, 'insp-v mono')); };
          add('Time', timing > 0 ? (timing * 1000).toFixed(2) + ' ms' : '-');
          add('Share', pct);
          add('Rows', card != null ? fmtNum(card) : '-');
          add('Depth', String(item.depth));
          insp.replaceChildren(head, kv, el('div', 'Operator details', 'insp-k'), el('pre', JSON.stringify(n.extra_info || {}, null, 2), 'code-block'));
        };

        if (state.explainView === 'tree') {
          flat.forEach((item, idx) => {
            const n = item.node;
            const name = opName(n);
            const upper = name.toUpperCase();
            const kindCls = (upper.includes('SCAN') || upper.includes('DUCKDB_')) ? 'scan' : upper.includes('JOIN') ? 'join' : (upper.includes('GROUP') || upper.includes('AGG')) ? 'agg' : upper.includes('FILTER') ? 'filter' : '';
            const note = opNote(n);
            const card = opRows(n);
            const timing = opTiming(n);

            const row = el('button', null, 'exp-row' + (idx === state.explainSelectedIdx ? ' selected' : ''));
            row.type = 'button';
            const treeCell = el('div', null, 'exp-tree-cell');
            const guide = el('span', null, 'exp-guide');
            guide.style.paddingLeft = (item.depth * 20) + 'px';
            if (item.depth > 0) guide.append(el('span', null, 'exp-elbow'));
            treeCell.append(guide, el('span', name, 'exp-op-name ' + kindCls), el('span', note, 'exp-op-note'));

            const rowsCol = el('div', card != null ? fmtCompact(card) + ' rows' : '-', 'exp-rows-col');
            const timeCol = el('div', null, 'exp-time-col');
            const track = el('div', null, 'exp-bar-track');
            const fill = el('div', null, 'exp-bar-fill' + (timing > 0 && timing === maxTime ? ' hot' : ''));
            fill.style.width = (timing > 0 ? Math.max(4, Math.round((timing / maxTime) * 100)) : 2) + '%';
            track.append(fill);
            timeCol.append(track, el('span', timing > 0 ? (timing * 1000).toFixed(2) + ' ms' : '-', 'exp-time-num'));

            row.append(treeCell, rowsCol, timeCol);
            row.addEventListener('click', () => { state.explainSelectedIdx = idx; renderExplain(); });
            main.append(row);
          });
        } else {
          const wrap = el('div', null, 'explain-flow-wrap');
          const colW = 224, rowH = 52, gapY = 30, padX = 24, padY = 20, stepX = 116;
          const svgW = Math.max(780, ...flat.map(r => padX + r.depth * stepX + colW + 40));
          const svgH = padY * 2 + flat.length * (rowH + gapY);
          const svg = svgEl('svg', { width: svgW, height: svgH, class: 'explain-flow-svg', role: 'img', 'aria-label': 'Operator cost flow graph' });
          const coords = flat.map((r, i) => ({ x: padX + r.depth * stepX, y: padY + i * (rowH + gapY) }));
          flat.forEach((r, i) => {
            if (r.parentIdx < 0) return;
            const p = coords[r.parentIdx], c = coords[i];
            const card = opRows(r.node) || 0;
            const ratio = Math.log10(Math.max(10, card)) / Math.log10(Math.max(100, peakRows));
            const sw = (1.2 + ratio * 2.8).toFixed(1);
            const vx = p.x + 22;
            const d = `M ${vx} ${p.y + rowH} V ${c.y + rowH / 2} H ${c.x}`;
            const isHot = opTiming(r.node) === maxTime && maxTime > 0.000001;
            svg.append(svgEl('path', { d, fill: 'none', stroke: isHot ? 'var(--accent)' : 'var(--conduit)', 'stroke-width': sw }));
            if (card > 0) {
              const lbl = svgEl('text', { x: (vx + c.x) / 2, y: c.y + rowH / 2 - 7, 'text-anchor': 'middle', class: 'dag-node-meta dag-halo' });
              lbl.textContent = fmtCompact(card) + ' rows';
              svg.append(lbl);
            }
          });
          flat.forEach((r, i) => {
            const c = coords[i], n = r.node;
            const timing = opTiming(n);
            const card = opRows(n);
            const g = svgEl('g', { class: 'dag-node' + (i === state.explainSelectedIdx ? ' selected' : ''), transform: `translate(${c.x} ${c.y})`, tabindex: 0, role: 'button' });
            g.append(svgEl('rect', { class: 'node-box', width: colW, height: rowH, rx: 6 }));
            const title = svgEl('text', { class: 'dag-node-title', x: 12, y: 22 });
            title.textContent = opName(n);
            const meta = svgEl('text', { class: 'dag-node-meta', x: 12, y: 39 });
            meta.textContent = (timing > 0 ? (timing * 1000).toFixed(2) + ' ms · ' : '') + (card != null ? fmtCompact(card) + ' rows' : '');
            const barW = timing > 0 ? Math.max(4, Math.round((timing / maxTime) * (colW - 24))) : 4;
            g.append(svgEl('rect', { x: 12, y: 46, width: barW, height: 3, rx: 1.5, fill: (timing > 0 && timing === maxTime) ? 'var(--accent-fill)' : 'var(--ink-3)' }));
            g.append(title, meta);
            g.addEventListener('click', () => { state.explainSelectedIdx = i; renderExplain(); });
            g.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); state.explainSelectedIdx = i; renderExplain(); } });
            svg.append(g);
          });
          wrap.append(svg);
          main.append(wrap);
          if (state.explainFlowFit) {
            requestAnimationFrame(() => {
              const vw = wrap.clientWidth || 760;
              const vh = wrap.clientHeight || 520;
              const scale = Math.min(1.0, Math.max(0.28, Math.min((vw - 24) / svgW, (vh - 24) / svgH)));
              svg.style.transform = `scale(${scale.toFixed(3)})`;
            });
          }
        }

        drawInsp(state.explainSelectedIdx);
        split.append(main, insp);
        body.replaceChildren(split);
      }

      async function runExplainFor(sqlText, analyze) {
        const body = byId('explain-body');
        emptyState(body, analyze ? 'Analyzing execution plan...' : 'Computing logical plan...', sqlText.slice(0, 140));
        try {
          const res = await api('sql/explain', {
            method: 'POST', headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ sql: sqlText, analyze: Boolean(analyze) }),
          });
          state.explainResult = res;
          state.explainSelectedIdx = 0;
          renderExplain();
          toast((analyze ? 'Analyzed' : 'Planned') + ' in ' + fmtDur(res.elapsedMs || 0));
        } catch (e) {
          emptyState(body, 'Explain failed', e.message);
          toast(e.message, true);
        }
      }

      byId('explain-open-sql').addEventListener('click', () => switchTab('sql'));
      byId('explain-fit').addEventListener('click', () => {
        state.explainFlowFit = !state.explainFlowFit;
        byId('explain-fit').classList.toggle('active', state.explainFlowFit);
        renderExplain();
      });
      byId('explain-run-analyze').addEventListener('click', () => {
        const q = (state.sqlTabs[state.activeSqlTab]?.sql || '').trim() || 'SELECT table_schema, count(*) AS obj_count FROM information_schema.tables GROUP BY 1 ORDER BY 2 DESC';
        runExplainFor(q, true);
      });
      byId('explain-mode').querySelectorAll('button').forEach(b => {
        b.addEventListener('click', () => {
          state.explainView = b.dataset.view;
          byId('explain-mode').querySelectorAll('button').forEach(x => x.classList.toggle('active', x === b));
          renderExplain();
        });
      });

      // 4. ARISOOSQL IDE WORKBENCH
      function initSqlTabs() {
        try {
          const saved = JSON.parse(localStorage.getItem('arisoo-sql-tabs') || '[]');
          if (Array.isArray(saved) && saved.length) { state.sqlTabs = saved; return; }
        } catch (_) {}
        state.sqlTabs = [
          { title: 'overview.sql', sql: "SELECT table_schema, table_type, count(*) AS object_count\nFROM information_schema.tables\nGROUP BY 1, 2\nORDER BY 1, 2;" },
          { title: 'arisoosql.sql', sql: "$sample = SELECT 1 AS id, 'arisoo' AS name, 'secret' AS token;\nSELECT * WITHOUT (token) FROM $sample;" },
        ];
      }
      initSqlTabs();
      function saveSqlTabs() { localStorage.setItem('arisoo-sql-tabs', JSON.stringify(state.sqlTabs)); }
      function renderSqlTabs() {
        const wrap = byId('ide-tabs');
        const btns = state.sqlTabs.map((t, i) => {
          const b = el('button', null, 'ide-tab' + (i === state.activeSqlTab ? ' active' : ''));
          b.type = 'button';
          b.append(el('span', t.title));
          if (state.sqlTabs.length > 1) {
            const x = el('span', 'x', 'ide-tab-close');
            x.addEventListener('click', ev => {
              ev.stopPropagation();
              state.sqlTabs.splice(i, 1);
              state.activeSqlTab = Math.min(state.activeSqlTab, state.sqlTabs.length - 1);
              saveSqlTabs();
              renderSqlTabs();
            });
            b.append(x);
          }
          b.addEventListener('click', () => {
            state.sqlTabs[state.activeSqlTab].sql = byId('query').value;
            state.activeSqlTab = i;
            saveSqlTabs();
            renderSqlTabs();
          });
          return b;
        });
        const add = el('button', '+ New tab', 'btn ghost sm');
        add.type = 'button';
        add.addEventListener('click', () => {
          state.sqlTabs[state.activeSqlTab].sql = byId('query').value;
          state.sqlTabs.push({ title: 'query_' + (state.sqlTabs.length + 1) + '.sql', sql: '' });
          state.activeSqlTab = state.sqlTabs.length - 1;
          saveSqlTabs();
          renderSqlTabs();
          byId('query').focus();
        });
        wrap.replaceChildren(...btns, add);
        byId('query').value = state.sqlTabs[state.activeSqlTab]?.sql || '';
      }
      renderSqlTabs();

      function openInSQL(sql, title = 'inspect.sql') {
        state.sqlTabs[state.activeSqlTab].sql = byId('query').value;
        state.sqlTabs.push({ title: title.slice(0, 20), sql });
        state.activeSqlTab = state.sqlTabs.length - 1;
        saveSqlTabs();
        renderSqlTabs();
        switchTab('sql');
      }

      mountListbox(byId('ide-limit-lb'), [
        { value: '50', label: '50 rows' },
        { value: '100', label: '100 rows' },
        { value: '500', label: '500 rows' },
      ], state.sqlLimit, v => { state.sqlLimit = v; }, 'Limit');

      const tableDetailsCache = new Map();
      let catalogReq = 0;
      async function detailFor(schema, table) {
        const key = schema + '.' + table;
        if (!tableDetailsCache.has(key)) {
          const params = new URLSearchParams({ level: '1', schema, table });
          const p = api('catalog?' + params).then(d => d.schemas?.[0]?.tables?.[0]);
          tableDetailsCache.set(key, p);
          p.catch(() => tableDetailsCache.delete(key));
        }
        return tableDetailsCache.get(key);
      }

      async function loadCatalogTree() {
        const tree = byId('catalog-tree');
        const req = ++catalogReq;
        const needle = byId('ide-cat-search').value.trim();
        try {
          const params = new URLSearchParams({ level: '0', search: needle });
          const data = await api('catalog?' + params);
          if (req !== catalogReq) return;
          if (!needle) state.catalogTreeData = data.schemas || [];
          const schemas = data.schemas || [];
          if (!schemas.length) {
            emptyState(tree, 'No objects', 'No catalog tables match your filter.');
            return;
          }
          const frag = document.createDocumentFragment();
          schemas.forEach((schema, si) => {
            const det = el('details');
            det.open = Boolean(needle) || si < 2;
            const sum = el('summary', null, 'cat-group-summary');
            sum.append(el('span', schema.name), el('span', String(schema.tables.length), 'dim num'));
            det.append(sum);
            schema.tables.forEach(t => {
              const sub = el('details');
              const s = el('summary', null, 'cat-obj-row');
              s.style.listStyle = 'none';
              const isView = String(t.type || '').toUpperCase() === 'VIEW';
              const badge = el('span', isView ? 'V' : 'T', 'cat-badge' + (isView ? ' v' : ''));
              const nameBtn = el('button', t.name, 'cat-obj-btn');
              nameBtn.type = 'button';
              nameBtn.addEventListener('click', ev => {
                ev.preventDefault();
                byId('query').value = 'SELECT * FROM ' + [schema.name, t.name].map(quoteIdentifier).join('.') + ' LIMIT 50;';
                state.sqlTabs[state.activeSqlTab].sql = byId('query').value;
                saveSqlTabs();
              });
              s.append(badge, nameBtn);
              sub.append(s);
              const colsWrap = el('div');
              sub.append(colsWrap);
              sub.addEventListener('toggle', async () => {
                if (!sub.open || colsWrap.childNodes.length) return;
                try {
                  const detObj = await detailFor(schema.name, t.name);
                  (detObj?.columns || []).forEach(c => {
                    const cb = el('button', c.name + ': ' + c.type, 'cat-col-btn');
                    cb.type = 'button';
                    cb.addEventListener('click', () => {
                      const ed = byId('query');
                      ed.setRangeText(quoteIdentifier(c.name), ed.selectionStart, ed.selectionEnd, 'end');
                      state.sqlTabs[state.activeSqlTab].sql = ed.value;
                      saveSqlTabs();
                      ed.focus();
                    });
                    colsWrap.append(cb);
                  });
                } catch (e) { colsWrap.replaceChildren(el('span', e.message, 'err-text')); }
              });
              det.append(sub);
            });
            frag.append(det);
          });
          tree.replaceChildren(frag);
        } catch (e) {
          if (req === catalogReq) emptyState(tree, 'Catalog error', e.message);
        }
      }

      let catTimer;
      byId('ide-cat-search').addEventListener('input', () => { clearTimeout(catTimer); catTimer = setTimeout(loadCatalogTree, 150); });
      byId('ide-cat-refresh').addEventListener('click', () => { tableDetailsCache.clear(); loadCatalogTree(); });
      byId('ide-toggle-cat').addEventListener('click', () => byId('ide-shell').classList.toggle('cat-hidden'));

      let compReq = 0, compTimer;
      async function suggestCompletions() {
        const req = ++compReq;
        const ed = byId('query');
        const end = ed.selectionStart;
        const before = ed.value.slice(0, end);
        const token = (before.match(/[\w.]*$/) || [''])[0];
        const pop = byId('sql-completions');
        if (token.length < 2 && !/\b(?:FROM|JOIN)\s+$/i.test(before)) { pop.hidden = true; return; }
        const [first, second] = token.split('.');
        let choices = [];
        const schema = state.catalogTreeData.find(s => s.name.toLowerCase() === (first || '').toLowerCase());
        if (schema && second !== undefined) {
          choices = schema.tables.filter(t => t.name.toLowerCase().startsWith(second.toLowerCase()))
            .map(t => [schema.name + '.' + t.name, [schema.name, t.name].map(quoteIdentifier).join('.')]);
        } else {
          const tokL = token.toLowerCase();
          choices = state.catalogTreeData.flatMap(s =>
            s.tables.filter(t => (s.name + '.' + t.name).toLowerCase().includes(tokL))
              .map(t => [s.name + '.' + t.name, [s.name, t.name].map(quoteIdentifier).join('.')])
          );
        }
        if (req !== compReq || ed.selectionStart !== end) return;
        const top = choices.slice(0, 6);
        if (!top.length) { pop.hidden = true; return; }
        pop.replaceChildren(...top.map(([label, replacement]) => {
          const b = el('button', label, 'ide-comp-btn');
          b.type = 'button';
          b.addEventListener('click', () => {
            ed.setRangeText(replacement, end - token.length, end, 'end');
            state.sqlTabs[state.activeSqlTab].sql = ed.value;
            saveSqlTabs();
            pop.hidden = true;
            ed.focus();
          });
          return b;
        }));
        pop.hidden = false;
      }

      byId('query').addEventListener('input', () => {
        if (state.sqlTabs[state.activeSqlTab]) {
          state.sqlTabs[state.activeSqlTab].sql = byId('query').value;
          saveSqlTabs();
        }
        clearTimeout(compTimer);
        compTimer = setTimeout(suggestCompletions, 120);
      });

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
            return (typeof av === 'number' && typeof bv === 'number') ? (av - bv) * asc : String(av).localeCompare(String(bv)) * asc;
          });
        }
        target.replaceChildren(makeTable(
          r.columns.map(c => ({ label: c.name, title: c.type })),
          rows.map(row => row.map(v => typeof v === 'number' ? el('span', String(v), 'num') : v)),
          {
            emptyTitle: 'No rows returned',
            emptyText: needle ? 'No rows match the filter.' : 'Query executed with 0 rows.',
            sortCol: state.sqlSortCol,
            sortAsc: state.sqlSortAsc,
            onSort: ci => {
              if (state.sqlSortCol === ci) state.sqlSortAsc = !state.sqlSortAsc;
              else { state.sqlSortCol = ci; state.sqlSortAsc = true; }
              renderQueryResult();
            },
          }
        ));
      }

      async function runSQL(sqlText) {
        const receipt = byId('ide-receipt');
        receipt.className = 'ide-receipt';
        receipt.textContent = 'Running query...';
        byId('sql-completions').hidden = true;
        try {
          const result = await api('sql', {
            method: 'POST', headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ sql: sqlText, max_rows: Number(state.sqlLimit) || 100 }),
          });
          state.lastQueryResult = result;
          state.sqlSortCol = -1;
          byId('ide-copy-tsv').hidden = false;
          byId('ide-export-csv').hidden = false;
          byId('ide-result-filter').hidden = false;
          const eng = (state.health?.storage_engine || 'ducklake') + '/' + (state.health?.catalog_alias || 'lake');
          const sz = fmtBytes(result.estimatedBytes);
          receipt.textContent = `${result.returnedRows} rows · ${fmtDur(result.elapsedMs)} · ${eng}${sz ? ' · ' + sz : ''}${result.truncated ? ' (truncated)' : ''}`;
          if (result.compiledSql) {
            state.sqlDiffOpen = true;
            renderSqlDiff(sqlText, result.compiledSql);
          } else {
            state.sqlDiffOpen = false;
            byId('ide-diff').hidden = true;
          }
          renderQueryResult();
          state.queryHistory = [sqlText, ...state.queryHistory.filter(x => x !== sqlText)].slice(0, 6);
          byId('ide-history').hidden = !state.queryHistory.length;
          byId('ide-history-list').replaceChildren(...state.queryHistory.map(q => {
            const b = el('button', q.replace(/\s+/g, ' ').slice(0, 44), 'btn ghost sm mono');
            b.type = 'button';
            b.addEventListener('click', () => {
              byId('query').value = q;
              state.sqlTabs[state.activeSqlTab].sql = q;
              saveSqlTabs();
            });
            return b;
          }));
        } catch (e) {
          receipt.className = 'ide-receipt err';
          receipt.textContent = e.message;
          emptyState(byId('query-result'), 'Query error', e.message);
        }
      }

      function renderSqlDiff(orig, compiled) {
        const diff = byId('ide-diff');
        diff.hidden = !state.sqlDiffOpen;
        if (!state.sqlDiffOpen) return;
        const p1 = el('div');
        p1.append(el('div', 'ArisooSQL source', 'insp-k'), el('pre', orig, 'code-block'));
        const p2 = el('div');
        p2.append(el('div', 'Compiled DuckDB SQL', 'insp-k'), el('pre', compiled, 'code-block'));
        diff.replaceChildren(p1, p2);
      }

      async function compileDiff(applyFormatted) {
        const ed = byId('query');
        const sql = ed.value;
        try {
          const res = await api('sql/compile', {
            method: 'POST', headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ sql }),
          });
          // Client-side diff check (backend returns {sql, usedFeatures, references})
          const changed = String(res.sql || '').trim() !== sql.trim();
          state.sqlDiffOpen = true;
          renderSqlDiff(sql, res.sql);
          byId('ide-receipt').className = 'ide-receipt';
          byId('ide-receipt').textContent = changed ? 'Compiled DuckDB SQL diff ready.' : 'SQL already normalized.';
          if (applyFormatted && ed.value === sql && changed) {
            ed.value = res.sql;
            state.sqlTabs[state.activeSqlTab].sql = res.sql;
            saveSqlTabs();
          }
        } catch (e) { toast(e.message, true); }
      }

      function toggleComment() {
        const ed = byId('query');
        const start = ed.value.lastIndexOf('\n', ed.selectionStart - 1) + 1;
        const eIdx = ed.value.indexOf('\n', ed.selectionEnd);
        const end = eIdx < 0 ? ed.value.length : eIdx;
        const lines = ed.value.slice(start, end).split('\n');
        const uncomment = lines.every(l => /^\s*--/.test(l));
        const next = lines.map(l => uncomment ? l.replace(/^(\s*)-- ?/, '$1') : '-- ' + l).join('\n');
        ed.setRangeText(next, start, end, 'select');
        state.sqlTabs[state.activeSqlTab].sql = ed.value;
        saveSqlTabs();
      }

      byId('ide-run').addEventListener('click', () => runSQL(byId('query').value));
      byId('ide-format').addEventListener('click', () => compileDiff(false));
      byId('ide-explain-btn').addEventListener('click', () => { const q = byId('query').value; switchTab('explain', false); runExplainFor(q, false); });
      byId('ide-analyze-btn').addEventListener('click', () => { const q = byId('query').value; switchTab('explain', false); runExplainFor(q, true); });
      byId('ide-comment-btn').addEventListener('click', toggleComment);
      byId('ide-result-filter').addEventListener('input', e => { state.sqlResultFilter = e.target.value; renderQueryResult(); });
      byId('ide-copy-tsv').addEventListener('click', async () => {
        const r = state.lastQueryResult; if (!r) return;
        await navigator.clipboard.writeText([r.columns.map(c => c.name).join('\t'), ...r.rows.map(row => row.map(v => v == null ? '' : String(v)).join('\t'))].join('\n'));
        toast('Copied ' + r.rows.length + ' rows as TSV');
      });
      byId('ide-export-csv').addEventListener('click', () => {
        const r = state.lastQueryResult; if (!r) return;
        const esc = v => '"' + String(v ?? '').replace(/"/g, '""') + '"';
        const url = URL.createObjectURL(new Blob([[r.columns.map(c => esc(c.name)).join(','), ...r.rows.map(row => row.map(esc).join(','))].join('\n')], { type: 'text/csv' }));
        const a = el('a'); a.href = url; a.download = 'arisoo-query.csv'; a.click(); URL.revokeObjectURL(url);
      });
      byId('query').addEventListener('keydown', e => {
        const cmd = e.metaKey || e.ctrlKey;
        const pop = byId('sql-completions');
        if (e.key === 'Escape') { pop.hidden = true; return; }
        if (e.key === 'Tab' && !e.shiftKey && !pop.hidden) { e.preventDefault(); pop.querySelector('button')?.click(); return; }
        if (cmd && e.key === 'Enter') { e.preventDefault(); runSQL(byId('query').value); }
        else if (cmd && e.shiftKey && e.key.toLowerCase() === 'f') { e.preventDefault(); compileDiff(true); }
        else if (cmd && e.key === '/') { e.preventDefault(); toggleComment(); }
      });

      // 5. CATALOG & MODELS (L0 -> L1 -> L2)
      function flattenCatalogObjects() {
        const cat = state.catalog;
        const out = [];
        if (!cat?.schemas) return out;
        for (const s of cat.schemas) {
          for (const t of s.tables || []) {
            out.push({ schema: s.name, tbl: t, full: t.fullName || (s.name + '.' + t.name) });
          }
        }
        return out;
      }

      function renderCatalog() {
        byId('cat-sub').querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.sub === state.catSub));
        const allObjs = flattenCatalogObjects();
        const layers = [...new Set(allObjs.map(o => o.tbl.layer || o.schema).filter(Boolean))].sort();
        mountListbox(byId('cat-layer-lb'), [
          { value: '', label: 'All layers' },
          ...layers.map(l => ({ value: l, label: l })),
        ], state.catLayer, v => { state.catLayer = v; renderCatalog(); }, 'Layer');
        mountListbox(byId('cat-type-lb'), [
          { value: '', label: 'All types' },
          { value: 'TABLE', label: 'Tables' },
          { value: 'VIEW', label: 'Views' },
        ], state.catType, v => { state.catType = v; renderCatalog(); }, 'Type');

        const q = (state.catSearch || '').toLowerCase();
        const content = byId('cat-content');
        const freshMap = new Map(state.freshness.map(f => [String(f.model || '').toLowerCase(), f]));

        if (state.catSub === 'plan') {
          content.replaceChildren(el('pre', state.planLines ? (state.planLines.join('\n') || 'Everything is up to date.') : 'Click Plan All to preview pending DDL changes.', 'code-block'));
          renderCatInspector(null);
          return;
        }
        if (state.catSub === 'audits') {
          if (state.auditResults) {
            content.replaceChildren(makeTable(
              ['Audit', 'Status', 'Failing rows', 'Error'],
              state.auditResults.map(a => [el('span', a.audit, 'mono'), statusBadge(a.passed ? 'pass' : 'failed'), el('span', String(a.failingRowCount), 'num'), el('span', a.error || '-', 'muted')]),
              { emptyTitle: 'No audits', emptyText: 'No audit definitions found.' }
            ));
          } else {
            const list = state.audits.filter(a => !q || String(a.name).toLowerCase().includes(q) || String(a.modelName || '').toLowerCase().includes(q));
            content.replaceChildren(makeTable(
              ['Audit', 'Model', 'Severity', 'Note'],
              list.map(a => [el('span', a.name, 'mono'), el('span', a.modelName || '-', 'mono muted'), el('span', a.severity || 'error', 'muted'), el('span', a.doc || 'Click Run Audits to evaluate', 'dim')]),
              { emptyTitle: 'No audits', emptyText: 'No data quality audits match your search.' }
            ));
          }
          renderCatInspector(null);
          return;
        }
        if (state.catSub === 'metrics') {
          const list = state.semanticEntries.filter(m => {
            if (state.catLayer && String(m.domain || '').toLowerCase() !== state.catLayer.toLowerCase()) return false;
            return !q || [m.id, m.title, m.domain, m.tenant, m.description].some(v => String(v || '').toLowerCase().includes(q));
          });
          if (!state.catSelectedKey && list[0]) state.catSelectedKey = list[0].id;
          const selIdx = list.findIndex(m => m.id === state.catSelectedKey);
          content.replaceChildren(makeTable(
            ['Metric', 'Title', 'Domain', 'Tenant', 'Class'],
            list.map(m => [
              el('span', m.id, 'mono'),
              el('span', m.title || m.id),
              el('span', m.domain || '-', 'muted'),
              el('span', m.tenant || 'shared', 'muted'),
              el('span', m.classification || 'internal', 'muted'),
            ]),
            {
              selectedIdx: selIdx,
              emptyTitle: 'No semantic metrics',
              emptyText: 'No semantic catalog entries match the active filters.',
              onRowClick: i => { state.catSelectedKey = list[i].id; renderCatalog(); },
            }
          ));
          renderCatInspector(list[selIdx] || null, 'metric');
          return;
        }
        if (state.catSub === 'models') {
          const list = state.models.filter(m => {
            const schema = m.name.split('.')[0];
            if (state.catLayer && schema !== state.catLayer) return false;
            return !q || m.name.toLowerCase().includes(q) || (m.doc || '').toLowerCase().includes(q);
          });
          if (!state.catSelectedKey && list[0]) state.catSelectedKey = list[0].name;
          const selIdx = list.findIndex(m => m.name === state.catSelectedKey);
          content.replaceChildren(makeTable(
            ['Model', 'Kind', 'Scope', 'Freshness', 'Audits'],
            list.map(m => {
              const f = freshMap.get(m.name.toLowerCase());
              const sc = typeof m.scope === 'string' ? m.scope : (m.scope?.tenant ? 'tenant:' + m.scope.tenant : 'shared');
              return [
                el('span', m.name, 'mono'),
                el('span', m.kind, 'muted'),
                el('span', sc, 'muted'),
                f ? statusBadge(f.isStale ? 'stale' : 'fresh') : el('span', '-', 'dim'),
                el('span', String((m.audits || []).length), 'num'),
              ];
            }),
            {
              selectedIdx: selIdx,
              emptyTitle: 'No matching models',
              emptyText: 'No SQL models match the active filters.',
              onRowClick: i => { state.catSelectedKey = list[i].name; renderCatalog(); },
            }
          ));
          renderCatInspector(list[selIdx] || null, 'model');
          return;
        }

        const list = allObjs.filter(o => {
          const layer = o.tbl.layer || o.schema;
          if (state.catLayer && layer !== state.catLayer) return false;
          if (state.catType && String(o.tbl.type || '').toUpperCase() !== state.catType) return false;
          return !q || o.full.toLowerCase().includes(q) || (o.tbl.doc || '').toLowerCase().includes(q);
        });
        if (!state.catSelectedKey && list[0]) state.catSelectedKey = list[0].full;
        const selIdx = list.findIndex(o => o.full === state.catSelectedKey);
        content.replaceChildren(makeTable(
          ['Object', 'Layer', 'Type', 'Rows', 'Size', 'Freshness'],
          list.map(({ tbl, full }) => {
            const f = freshMap.get(full.toLowerCase());
            const fr = tbl.freshness || (f ? (f.isStale ? 'stale' : 'fresh') : '');
            return [
              el('span', full, 'mono'),
              el('span', tbl.layer || '-', 'muted'),
              el('span', tbl.type || '-', 'muted'),
              el('span', tbl.rowCount != null ? fmtCompact(tbl.rowCount) : '-', 'num'),
              el('span', tbl.sizeMB != null && tbl.sizeMB > 0 ? tbl.sizeMB.toFixed(1) + ' MB' : '-', 'num muted'),
              fr ? statusBadge(fr) : el('span', '-', 'dim'),
            ];
          }),
          {
            selectedIdx: selIdx,
            emptyTitle: 'No catalog objects',
            emptyText: 'No tables or views match the active filters.',
            onRowClick: i => { state.catSelectedKey = list[i].full; renderCatalog(); },
          }
        ));
        renderCatInspector(list[selIdx] || null, 'object');
      }

      async function renderCatInspector(item, kind) {
        const insp = byId('cat-inspector');
        const split = byId('cat-split');
        if (!item) {
          insp.hidden = true;
          split.classList.remove('has-inspector');
          return;
        }
        insp.hidden = false;
        split.classList.add('has-inspector');
        const full = kind === 'metric' ? item.id : (kind === 'model' ? item.name : item.full);
        const doc = kind === 'metric' ? item.description : (kind === 'model' ? item.doc : item.tbl.doc);
        const sql = kind === 'model' ? item.sqlBody : null;
        let cols = (kind === 'model' || kind === 'metric') ? [] : (item.tbl.columns || []);

        const head = el('div', null, 'insp-head');
        head.append(el('div', full, 'insp-title'));
        const desc = el('p', doc || 'No documentation.', 'muted');
        desc.style.margin = '0';
        desc.style.fontSize = 'var(--text-sub)';

        if (kind === 'metric') {
          const kv = el('div', null, 'insp-kv');
          const add = (k, v) => { kv.append(el('div', k, 'insp-k'), el('div', v, 'insp-v mono')); };
          add('Title', item.title || item.id);
          add('Domain', item.domain || '-');
          add('Tenant', item.tenant || 'shared');
          add('Class', item.classification || 'internal');
          if (item.sql_file) add('SQL file', item.sql_file);
          if (item.parameters?.length) add('Params', item.parameters.join(', '));
          insp.replaceChildren(head, kv, desc);
          return;
        }

        const acts = el('div', null, 'toolbar');
        const linBtn = el('button', 'View lineage', 'btn primary sm');
        linBtn.type = 'button';
        linBtn.addEventListener('click', () => { state.dagSelected = full; state.dagMode = 'focus'; switchTab('lineage'); });
        const qBtn = el('button', 'Query in ArisooSQL', 'btn sm');
        qBtn.type = 'button';
        qBtn.addEventListener('click', () => openInSQL('SELECT * FROM ' + full + ' LIMIT 100;', full));
        acts.append(linBtn, qBtn);
        if (kind === 'model') {
          const apBtn = el('button', 'Apply', 'btn sm');
          apBtn.type = 'button';
          apBtn.addEventListener('click', async () => {
            apBtn.disabled = true;
            try {
              const out = await api('models/apply', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ only: [full] }) });
              toast(full + ': ' + (out[0]?.status || 'ok'));
            } catch (e) { toast(e.message, true); }
            finally { apBtn.disabled = false; }
          });
          acts.append(apBtn);
        }

        const parts = [head, desc, acts];
        if (sql) parts.push(el('div', 'Model SQL', 'insp-k'), el('pre', sql, 'code-block'));
        const schemaWrap = el('div');
        parts.push(schemaWrap);
        insp.replaceChildren(...parts);

        if (kind === 'object' && !cols.length && item.schema && item.tbl?.name) {
          try {
            const det = await detailFor(item.schema, item.tbl.name);
            cols = det?.columns || [];
          } catch (_) {}
        }
        if (cols.length) {
          schemaWrap.replaceChildren(
            el('div', `Schema (${cols.length} columns)`, 'insp-k'),
            makeTable(['Column', 'Type'], cols.map(c => [el('span', c.name, 'mono'), el('span', c.type, 'mono muted')]))
          );
        }
      }

      byId('cat-sub').querySelectorAll('button').forEach(b => {
        b.addEventListener('click', () => { state.catSub = b.dataset.sub; state.catSelectedKey = null; renderCatalog(); });
      });
      byId('cat-search').addEventListener('input', e => { state.catSearch = e.target.value; renderCatalog(); });
      byId('cat-plan-btn').addEventListener('click', async e => {
        const b = e.currentTarget; b.disabled = true;
        try { const d = await api('models/plan', { method: 'POST' }); state.planLines = d.plan || []; state.catSub = 'plan'; renderCatalog(); }
        catch (err) { toast(err.message, true); } finally { b.disabled = false; }
      });
      byId('cat-audit-btn').addEventListener('click', async e => {
        const b = e.currentTarget; b.disabled = true;
        try { state.auditResults = await api('audits/run', { method: 'POST' }); state.catSub = 'audits'; renderCatalog(); toast('Evaluated ' + state.auditResults.length + ' audits'); }
        catch (err) { toast(err.message, true); } finally { b.disabled = false; }
      });
      byId('cat-apply-btn').addEventListener('click', async e => {
        const b = e.currentTarget; b.disabled = true;
        try {
          const out = await api('models/apply', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' });
          const box = byId('cat-output');
          box.hidden = false;
          box.replaceChildren(makeTable(['Model', 'Kind', 'Status', 'Elapsed'], out.map(o => [el('span', o.model, 'mono'), el('span', o.kind, 'muted'), statusBadge(o.status), el('span', fmtDur(o.elapsedMs), 'num')])));
          toast('Applied ' + out.length + ' models');
        } catch (err) { toast(err.message, true); } finally { b.disabled = false; }
      });
      byId('cat-propose-btn').addEventListener('click', () => {
        const form = el('form');
        form.style.display = 'flex'; form.style.flexDirection = 'column'; form.style.gap = '12px';
        const nLbl = el('label', 'Model name', 'field');
        const name = el('input', null, 'input'); name.type = 'text'; name.placeholder = 'mart.sample_view'; name.required = true;
        nLbl.append(name);
        const kLbl = el('div', null, 'field');
        kLbl.append(el('span', 'Kind'));
        const kHost = el('div');
        const kindLB = mountListbox(kHost, [
          { value: 'view', label: 'view' },
          { value: 'table', label: 'table' },
          { value: 'incremental', label: 'incremental' },
        ], 'view', () => {});
        kLbl.append(kHost);
        const sLbl = el('label', 'SQL (DuckDB or ArisooSQL)', 'field');
        const sql = el('textarea', null, 'input mono'); sql.rows = 6; sql.required = true;
        sLbl.append(sql);
        const out = el('div');
        const btn = el('button', 'Validate dry-run', 'btn primary sm'); btn.type = 'submit';
        form.append(nLbl, kLbl, sLbl, btn, out);
        form.addEventListener('submit', async ev => {
          ev.preventDefault();
          try {
            const r = await api('models/propose', {
              method: 'POST', headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({ name: name.value.trim(), kind: kindLB.getValue(), sql: sql.value }),
            });
            out.replaceChildren(el('pre', JSON.stringify(r, null, 2), 'code-block'));
          } catch (e) { emptyState(out, 'Validation failed', e.message); }
        });
        openDrawer('Propose SQL model', form);
      });

      // 6. MEMORY & OPERATIONS
      let memTimer;
      async function renderMemoryOps(seq = state.opsRenderSeq) {
        const out = byId('ops-content');
        const bar = byId('ops-toolbar');
        bar.hidden = false;
        const search = el('input', null, 'input');
        search.type = 'search'; search.placeholder = 'Search memory...'; search.value = state.memQuery; search.style.width = '220px';
        search.addEventListener('input', () => {
          state.memQuery = search.value;
          clearTimeout(memTimer);
          memTimer = setTimeout(() => renderMemoryOps(state.opsRenderSeq), 160);
        });
        const seg = el('div', null, 'seg');
        ['Active', 'Archived'].forEach(lbl => {
          const isArch = lbl === 'Archived';
          const b = el('button', lbl, state.memArchived === isArch ? 'active' : '');
          b.type = 'button';
          b.addEventListener('click', () => { state.memArchived = isArch; renderMemoryOps(state.opsRenderSeq); });
          seg.append(b);
        });
        bar.replaceChildren(seg, search);
        emptyState(out, 'Loading memory...', 'Fetching context entries from the configured store.');

        const params = new URLSearchParams({ q: state.memQuery, archived: String(state.memArchived) });
        let records = [];
        try {
          records = await api('memory?' + params);
        } catch (e) {
          if (seq !== state.opsRenderSeq) return;
          if (e.status === 404 || e.status === 400) {
            emptyState(out, 'Memory store not configured', 'Memory store is not configured for this control plane. Attach a MemoryStoreProvider in your daemon configuration to enable durable context entries.');
            return;
          }
          emptyState(out, 'Unable to load memory', e.message);
          return;
        }
        if (seq !== state.opsRenderSeq) return;
        const nsSet = [...new Set(records.map(r => r.namespace).filter(Boolean))].sort();
        const grid = el('div', null, 'mem-grid');
        const tree = el('nav', null, 'mem-tree');
        tree.setAttribute('aria-label', 'Memory namespaces');
        const allBtn = el('button', 'All namespaces', 'ns-btn' + (state.memNs === '' ? ' active' : ''));
        allBtn.type = 'button';
        allBtn.addEventListener('click', () => { state.memNs = ''; renderMemoryOps(); });
        tree.append(allBtn);
        nsSet.forEach(ns => {
          const b = el('button', ns, 'ns-btn' + (state.memNs === ns ? ' active' : ''));
          b.type = 'button';
          b.addEventListener('click', () => { state.memNs = ns; renderMemoryOps(); });
          tree.append(b);
        });

        const listWrap = el('div', null, 'mem-list');
        const visible = records.filter(r => !state.memNs || r.namespace === state.memNs || String(r.namespace).startsWith(state.memNs + '/'));
        if (!visible.length) {
          emptyState(listWrap, 'No matching entries', state.memArchived ? 'No archived memory entries found.' : 'No active memory entries match this filter.');
        } else {
          visible.forEach(rec => {
            const art = el('article', null, 'mem-entry');
            const head = el('div', null, 'mem-entry-head');
            head.append(el('span', rec.title, 'mem-entry-title'), el('span', rec.namespace, 'dim mono'));
            art.append(head, el('p', rec.content, 'mem-entry-body'));
            const foot = el('div', null, 'mem-entry-actions');
            if (rec.evidence_ref) {
              const ev = el('button', 'Evidence: ' + rec.evidence_ref, 'mem-link');
              ev.type = 'button';
              ev.addEventListener('click', () => {
                const id = String(rec.evidence_ref).replace(/^doc:/, '').replaceAll("'", "''");
                openInSQL("SELECT e.document_id, e.digest, e.kind FROM raw.docs__evidence e "
                  + "JOIN raw.docs__heads h USING (tenant, domain, document_id, digest) "
                  + "WHERE e.revoked IS FALSE AND h.revoked IS FALSE AND e.document_id = '" + id + "';", 'evidence.sql');
              });
              foot.append(ev);
            }
            if (!rec.archived) {
              const save = async (archive, content) => {
                try {
                  await api('memory/revise', {
                    method: 'POST', headers: { 'Content-Type': 'application/json' },
                    body: JSON.stringify({ id: rec.id, revision: rec.revision, archive, content }),
                  });
                  state.memConfirmId = null;
                  toast(archive ? 'Archived memory entry' : 'Saved revision');
                  renderMemoryOps();
                } catch (err) { toast(err.message, true); }
              };
              const revise = el('button', 'Revise', 'btn ghost sm inline-act');
              revise.type = 'button';
              revise.addEventListener('click', () => {
                const form = el('form');
                form.style.marginTop = '8px';
                form.style.display = 'flex';
                form.style.flexDirection = 'column';
                form.style.gap = '8px';
                const ed = el('textarea', null, 'input');
                ed.value = rec.content; ed.required = true; ed.rows = 3;
                const btns = el('div', null, 'toolbar');
                const sub = el('button', 'Save revision', 'btn primary sm'); sub.type = 'submit';
                const cancel = el('button', 'Cancel', 'btn sm'); cancel.type = 'button';
                cancel.addEventListener('click', () => renderMemoryOps());
                btns.append(sub, cancel);
                form.append(ed, btns);
                form.addEventListener('submit', e => { e.preventDefault(); save(false, ed.value); });
                revise.disabled = true;
                art.append(form);
                ed.focus();
              });
              const arch = el('button', 'Archive', 'btn ghost sm inline-act');
              arch.type = 'button';
              arch.addEventListener('click', () => { state.memConfirmId = rec.id; renderMemoryOps(); });
              foot.append(revise, arch);
              if (state.memConfirmId === rec.id) {
                const cb = el('div', null, 'confirm-bar');
                cb.append(el('span', 'Archive this memory entry?'));
                const yes = el('button', 'Confirm archive', 'btn danger sm'); yes.type = 'button';
                yes.addEventListener('click', () => save(true));
                const no = el('button', 'Cancel', 'btn sm'); no.type = 'button';
                no.addEventListener('click', () => { state.memConfirmId = null; renderMemoryOps(); });
                cb.append(yes, no);
                art.append(foot, cb);
                listWrap.append(art);
                return;
              }
            }
            art.append(foot);
            listWrap.append(art);
          });
        }
        grid.append(tree, listWrap);
        out.replaceChildren(grid);
      }

      async function renderJobsOps() {
        const bar = byId('ops-toolbar');
        bar.hidden = false;
        const search = el('input', null, 'input');
        search.type = 'search'; search.placeholder = 'Filter jobs...'; search.value = state.jobsSearch; search.style.width = '220px';
        search.addEventListener('input', () => { state.jobsSearch = search.value; renderJobsTable(); });
        const runAll = el('button', 'Run all enabled', 'btn primary sm');
        runAll.type = 'button';
        runAll.addEventListener('click', async () => {
          runAll.disabled = true;
          try { const res = await api('jobs/run-all', { method: 'POST' }); toast('Completed ' + res.length + ' jobs'); loaders.memory(); }
          catch (e) { toast(e.message, true); } finally { runAll.disabled = false; }
        });
        bar.replaceChildren(search, runAll);
        renderJobsTable();
      }

      function renderJobsTable() {
        const q = (state.jobsSearch || '').toLowerCase();
        const latest = new Map();
        for (const r of state.runs) if (!latest.has(r.jobID)) latest.set(r.jobID, r);
        const list = state.jobs.filter(j => !q || j.id.toLowerCase().includes(q) || String(j.pool || '').includes(q));
        byId('ops-content').replaceChildren(makeTable(
          ['Job', 'Kind', 'Pool', 'Schedule', 'Last status', 'State', 'Action'],
          list.map(j => {
            const last = latest.get(j.id);
            const sw = el('button', null, 'sw' + (j.enabled !== false ? ' on' : ''));
            sw.type = 'button';
            sw.append(el('span', null, 'sw-track'), el('span', j.enabled !== false ? 'Active' : 'Paused'));
            sw.addEventListener('click', async () => {
              sw.disabled = true;
              try {
                const updated = await api('jobs/' + encodeURIComponent(j.id) + '/toggle', {
                  method: 'POST', headers: { 'Content-Type': 'application/json' },
                  body: JSON.stringify({ enabled: j.enabled === false }),
                });
                j.enabled = updated.enabled;
                toast(j.id + (updated.enabled ? ' resumed' : ' paused'));
                renderJobsTable();
              } catch (e) { toast(e.message, true); } finally { sw.disabled = false; }
            });
            const trig = el('button', 'Trigger', 'btn sm'); trig.type = 'button'; trig.disabled = j.enabled === false;
            trig.addEventListener('click', async () => {
              trig.disabled = true;
              try { const res = await api('jobs/' + encodeURIComponent(j.id) + '/trigger', { method: 'POST' }); toast(j.id + ': ' + res.status); }
              catch (e) { toast(e.message, true); } finally { trig.disabled = j.enabled === false; }
            });
            return [
              el('span', j.id, 'mono'),
              el('span', j.kind || '-', 'muted'),
              el('span', j.pool || '-', 'muted'),
              el('span', j.schedule || 'manual', 'mono dim'),
              last ? statusBadge(last.status) : el('span', '-', 'dim'),
              sw,
              trig,
            ];
          }),
          { onRowClick: i => openRunDrawer(list[i].id, latest.get(list[i].id) || null) }
        ));
      }

      async function renderVarsOps(seq = state.opsRenderSeq) {
        const bar = byId('ops-toolbar');
        bar.hidden = false;
        const addBtn = el('button', '+ Add variable', 'btn primary sm');
        addBtn.type = 'button';
        addBtn.addEventListener('click', () => openVariableDrawer(null));
        bar.replaceChildren(addBtn);
        emptyState(byId('ops-content'), 'Loading variables...', 'Fetching runtime variables.');
        try {
          const vars = await api('variables');
          if (seq !== state.opsRenderSeq) return;
          state.variables = vars;
          const out = byId('ops-content');
          out.replaceChildren(makeTable(
            ['Key', 'Value', 'Description', 'Updated', 'Action'],
            state.variables.map(v => {
              const acts = el('div', null, 'toolbar');
              const edit = el('button', 'Edit', 'btn ghost sm'); edit.type = 'button';
              edit.addEventListener('click', () => openVariableDrawer(v));
              acts.append(edit);
              if (state.varConfirmKey === v.key) {
                const yes = el('button', 'Confirm delete', 'btn danger sm'); yes.type = 'button';
                yes.addEventListener('click', async () => {
                  try { await api('variables/delete', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ key: v.key }) }); state.varConfirmKey = null; toast('Deleted ' + v.key); renderVarsOps(); }
                  catch (e) { toast(e.message, true); }
                });
                const no = el('button', 'Cancel', 'btn sm'); no.type = 'button';
                no.addEventListener('click', () => { state.varConfirmKey = null; renderVarsOps(); });
                acts.append(yes, no);
              } else {
                const del = el('button', 'Delete', 'btn danger sm'); del.type = 'button';
                del.addEventListener('click', () => { state.varConfirmKey = v.key; renderVarsOps(); });
                acts.append(del);
              }
              return [el('span', v.key, 'mono'), el('span', v.value, 'mono'), el('span', v.description || '-', 'muted'), el('span', relTime(v.updatedAt), 'dim'), acts];
            }),
            { emptyTitle: 'No variables', emptyText: 'Add non-secret runtime variables for jobs and DAGs.' }
          ));
        } catch (e) {
          if (seq !== state.opsRenderSeq) return;
          emptyState(byId('ops-content'), 'Variables error', e.message);
        }
      }

      function openVariableDrawer(existing) {
        const form = el('form');
        form.style.display = 'flex'; form.style.flexDirection = 'column'; form.style.gap = '12px';
        const kL = el('label', 'Key', 'field'); const key = el('input', null, 'input'); key.required = true; key.value = existing?.key || ''; kL.append(key);
        const vL = el('label', 'Value', 'field'); const val = el('textarea', null, 'input mono'); val.rows = 3; val.value = existing?.value || ''; vL.append(val);
        const dL = el('label', 'Description', 'field'); const desc = el('input', null, 'input'); desc.value = existing?.description || ''; dL.append(desc);
        const sub = el('button', 'Save variable', 'btn primary sm'); sub.type = 'submit';
        form.append(kL, vL, dL, sub);
        form.addEventListener('submit', async e => {
          e.preventDefault();
          try {
            await api('variables', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ key: key.value.trim(), value: val.value, description: desc.value || null }) });
            closeDrawer(); toast('Saved ' + key.value.trim()); renderVarsOps();
          } catch (err) { toast(err.message, true); }
        });
        openDrawer(existing ? 'Edit variable' : 'Add variable', form);
      }

      async function renderSecretsOps(seq = state.opsRenderSeq) {
        const bar = byId('ops-toolbar');
        bar.hidden = false;
        const note = el('span', 'Values are stored write-only in macOS Keychain and never returned to the browser.', 'muted');
        note.style.marginRight = 'auto';
        const addBtn = el('button', '+ Add / Rotate secret', 'btn primary sm'); addBtn.type = 'button';
        addBtn.addEventListener('click', () => openSecretDrawer('', ''));
        bar.replaceChildren(note, addBtn);
        emptyState(byId('ops-content'), 'Loading secrets...', 'Reading metadata names from macOS Keychain.');
        const [secRes, nsRes] = await Promise.allSettled([api('secrets'), api('secrets/namespaces')]);
        if (seq !== state.opsRenderSeq) return;
        if (nsRes.status === 'fulfilled' && Array.isArray(nsRes.value) && nsRes.value.length) {
          state.secretNamespaces = nsRes.value;
        }
        if (secRes.status === 'rejected') {
          emptyState(byId('ops-content'), 'Secrets unavailable', secRes.reason?.message || 'Unable to read Keychain metadata.');
          return;
        }
        state.secrets = secRes.value || [];
        byId('ops-content').replaceChildren(makeTable(
          ['Secret name', 'Namespace', 'Store', 'Action'],
          state.secrets.map(s => {
            const sk = s.namespace + ':' + s.name;
            const acts = el('div', null, 'toolbar');
            const rot = el('button', 'Rotate', 'btn sm'); rot.type = 'button';
            rot.addEventListener('click', () => openSecretDrawer(s.name, s.namespace));
            acts.append(rot);
            if (state.secretConfirmKey === sk) {
              const yes = el('button', 'Confirm delete', 'btn danger sm'); yes.type = 'button';
              yes.addEventListener('click', async () => {
                try { await api('secrets/delete', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: s.name, namespace: s.namespace }) }); state.secretConfirmKey = null; toast('Deleted ' + s.name); renderSecretsOps(); }
                catch (e) { toast(e.message, true); }
              });
              const no = el('button', 'Cancel', 'btn sm'); no.type = 'button';
              no.addEventListener('click', () => { state.secretConfirmKey = null; renderSecretsOps(); });
              acts.append(yes, no);
            } else {
              const del = el('button', 'Delete', 'btn danger sm'); del.type = 'button';
              del.addEventListener('click', () => { state.secretConfirmKey = sk; renderSecretsOps(); });
              acts.append(del);
            }
            return [el('span', s.name, 'mono'), el('span', s.namespace, 'muted'), el('span', s.source || 'Keychain', 'muted'), acts];
          }),
          { emptyTitle: 'No secrets found', emptyText: 'Store credentials securely in macOS Keychain.' }
        ));
      }

      function openSecretDrawer(presetName, presetNS) {
        const list = state.secretNamespaces.length ? state.secretNamespaces : ['arisoo'];
        const chosenNS = presetNS && list.includes(presetNS) ? presetNS : list[0];
        const form = el('form');
        form.style.display = 'flex'; form.style.flexDirection = 'column'; form.style.gap = '12px';
        const nL = el('label', 'Secret name', 'field'); const name = el('input', null, 'input'); name.required = true; name.value = presetName; nL.append(name);
        const nsL = el('div', null, 'field'); nsL.append(el('span', 'Keychain namespace'));
        const nsHost = el('div');
        const nsLB = mountListbox(nsHost, list.map(n => ({ value: n, label: n })), chosenNS, () => {});
        nsL.append(nsHost);
        const vL = el('label', 'Secret value (write-only)', 'field'); const val = el('input', null, 'input'); val.type = 'password'; val.required = true; vL.append(val);
        const sub = el('button', 'Save to macOS Keychain', 'btn primary sm'); sub.type = 'submit';
        form.append(nL, nsL, vL, sub);
        form.addEventListener('submit', async e => {
          e.preventDefault();
          try {
            await api('secrets', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: name.value.trim(), value: val.value, namespace: nsLB.getValue() }) });
            closeDrawer(); toast('Saved secret ' + name.value.trim()); renderSecretsOps();
          } catch (err) { toast(err.message, true); }
        });
        openDrawer(presetName ? 'Rotate secret: ' + presetName : 'Add secret', form);
      }

      async function renderXComOps(seq = state.opsRenderSeq) {
        const bar = byId('ops-toolbar');
        bar.hidden = false;
        const filter = el('input', null, 'input'); filter.type = 'search'; filter.placeholder = 'Filter DAG or key...'; filter.value = state.xcomFilter; filter.style.width = '200px';
        filter.addEventListener('input', () => { state.xcomFilter = filter.value; paintXComTable(); });
        const pushBtn = el('button', '+ Push XCom', 'btn primary sm'); pushBtn.type = 'button';
        pushBtn.addEventListener('click', () => {
          const form = el('form'); form.style.display = 'flex'; form.style.flexDirection = 'column'; form.style.gap = '12px';
          const dL = el('label', 'DAG ID', 'field'); const d = el('input', null, 'input'); d.value = 'ops'; d.required = true; dL.append(d);
          const tL = el('label', 'Task ID', 'field'); const t = el('input', null, 'input'); t.value = 'manual'; t.required = true; tL.append(t);
          const kL = el('label', 'Key', 'field'); const k = el('input', null, 'input'); k.required = true; kL.append(k);
          const vL = el('label', 'JSON value', 'field'); const v = el('textarea', null, 'input mono'); v.rows = 3; v.value = '"ok"'; vL.append(v);
          const sub = el('button', 'Push XCom', 'btn primary sm'); sub.type = 'submit';
          form.append(dL, tL, kL, vL, sub);
          form.addEventListener('submit', async e => {
            e.preventDefault();
            try {
              const parsed = JSON.parse(v.value);
              await api('xcom', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ dagID: d.value.trim(), taskID: t.value.trim(), key: k.value.trim(), value: parsed }) });
              closeDrawer(); toast('Pushed XCom ' + k.value.trim()); renderXComOps();
            } catch (err) { toast(err.message, true); }
          });
          openDrawer('Push XCom payload', form);
        });
        bar.replaceChildren(filter, pushBtn);
        emptyState(byId('ops-content'), 'Loading XCom...', 'Fetching cross-task payloads.');
        try {
          const rows = await api('xcom?limit=200');
          if (seq !== state.opsRenderSeq) return;
          state.xcom = rows;
          paintXComTable();
        } catch (e) {
          if (seq !== state.opsRenderSeq) return;
          emptyState(byId('ops-content'), 'XCom error', e.message);
        }
      }

      function paintXComTable() {
        const q = (state.xcomFilter || '').toLowerCase();
        const rows = state.xcom.filter(x => !q || (x.dagID + ' ' + x.taskID + ' ' + x.key).toLowerCase().includes(q));
        byId('ops-content').replaceChildren(makeTable(
          ['DAG', 'Task', 'Key', 'Run', 'Value', 'Created', 'Action'],
          rows.map(x => {
            const xk = x.dagID + ':' + x.runID + ':' + x.taskID + ':' + x.key;
            const acts = el('div', null, 'toolbar');
            if (state.xcomConfirmKey === xk) {
              const yes = el('button', 'Confirm delete', 'btn danger sm'); yes.type = 'button';
              yes.addEventListener('click', async () => {
                try { await api('xcom/delete', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ dagID: x.dagID, runID: x.runID, taskID: x.taskID, key: x.key }) }); state.xcomConfirmKey = null; toast('Removed XCom ' + x.key); renderXComOps(); }
                catch (e) { toast(e.message, true); }
              });
              const no = el('button', 'Cancel', 'btn sm'); no.type = 'button';
              no.addEventListener('click', () => { state.xcomConfirmKey = null; paintXComTable(); });
              acts.append(yes, no);
            } else {
              const del = el('button', 'Delete', 'btn danger sm'); del.type = 'button';
              del.addEventListener('click', () => { state.xcomConfirmKey = xk; paintXComTable(); });
              acts.append(del);
            }
            return [el('span', x.dagID, 'muted'), el('span', x.taskID, 'mono'), el('span', x.key, 'mono'), el('span', String(x.runID).slice(0, 10), 'mono dim'), el('span', JSON.stringify(x.value), 'mono'), el('span', relTime(x.createdAt), 'dim'), acts];
          }),
          { emptyTitle: 'No XCom entries', emptyText: 'Cross-task payloads pushed by DAG tasks appear here.' }
        ));
      }

      async function renderTenantsOps(seq = state.opsRenderSeq) {
        byId('ops-toolbar').hidden = true;
        emptyState(byId('ops-content'), 'Loading tenants...', 'Fetching isolated tenant scopes and federation sources.');
        const [tRes, sRes] = await Promise.allSettled([api('tenants'), api('sources')]);
        if (seq !== state.opsRenderSeq) return;
        const t = tRes.status === 'fulfilled' ? tRes.value : [];
        const s = sRes.status === 'fulfilled' ? sRes.value : [];
        state.tenants = t;
        state.sources = s;
        if (t.length) byId('tenant-count').textContent = t.length + (t.length === 1 ? ' tenant' : ' tenants');
        const out = byId('ops-content');
        out.replaceChildren(
          el('h3', 'Tenant catalogs', 'sec-subhead'),
          makeTable(['Tenant', 'Scope', 'Status'], t.map(id => [el('span', id, 'mono'), el('span', id === 'shared' ? 'Read-only shared lake catalog' : 'Isolated catalog (lake_' + id + ')', 'muted'), statusBadge(id === 'shared' ? 'ok' : 'active')]), { emptyTitle: 'No tenants', emptyText: tRes.status === 'rejected' ? tRes.reason?.message : 'No tenants configured.' }),
          el('h3', 'External federation sources', 'sec-subhead'),
          makeTable(['Source', 'Kind', 'Access'], s.map(src => [el('span', src.name, 'mono'), el('span', src.kind, 'muted'), el('span', src.readOnly ? 'Read-only' : 'Read/write', 'muted')]), { emptyTitle: 'Primary storage only', emptyText: 'Primary engine: ' + (state.health?.storage_engine || 'ducklake') })
        );
      }

      async function renderMaintOps(seq = state.opsRenderSeq) {
        byId('ops-toolbar').hidden = true;
        emptyState(byId('ops-content'), 'Loading system status...', 'Checking worker pools and runtimes.');
        const [infoRes, runsRes] = await Promise.allSettled([api('system'), api('runs?limit=60')]);
        if (seq !== state.opsRenderSeq) return;
        if (infoRes.status === 'rejected') {
          emptyState(byId('ops-content'), 'System error', infoRes.reason?.message || 'Unable to load system info.');
          return;
        }
        const info = infoRes.value;
        const runs = runsRes.status === 'fulfilled' ? runsRes.value : [];
        state.system = info;
        state.runs = runs;
          const summary = el('div', null, 'explain-summary');
          summary.replaceChildren(...[
            ['Version', 'v' + info.version],
            ['Engine', (info.storageEngine || 'ducklake') + ' / ' + (info.catalogAlias || 'lake')],
            ['Timezone', info.timezone || 'UTC'],
            ['Free memory', fmtNum(info.availableMemoryMB) + ' MB'],
          ].map(([k, v], i) => {
            const s = el('div', null, 'inline-stat');
            if (i === 0) { s.style.borderLeft = '0'; s.style.paddingLeft = '0'; }
            s.append(el('span', v, 'inline-stat-val num'), el('span', k, 'inline-stat-lbl'));
            return s;
          }));

          const pools = info.pools || {};
          const poolTbl = makeTable(['Worker pool', 'Active', 'Capacity'], Object.keys(pools).sort().map(name => {
            const cap = Math.max(1, Number(pools[name]) || 1);
            const act = runs.filter(r => r.pool === name && r.status === 'running').length;
            const meter = el('div', null, 'meter-track');
            const fill = el('div', null, 'meter-fill');
            fill.style.width = Math.min(100, Math.round((act / cap) * 100)) + '%';
            meter.append(fill);
            return [el('span', name, 'mono'), el('span', act + ' / ' + cap, 'num muted'), meter];
          }));

          const rtTbl = makeTable(['Runtime', 'Status', 'Version'], (info.runtimes || []).map(rt => [
            el('span', rt.runtime + (rt.recommended ? ' (recommended)' : ''), 'mono'),
            statusBadge(rt.available ? 'available' : 'disabled'),
            el('span', rt.version || 'Not detected', 'muted'),
          ]));

          const receipt = el('div');
          receipt.style.marginTop = '12px';
          const actRow = el('div', null, 'toolbar');
          actRow.style.marginTop = '16px';
          const maintBtn = el('button', 'Run DuckLake maintenance', 'btn sm'); maintBtn.type = 'button';
          maintBtn.addEventListener('click', async () => {
            maintBtn.disabled = true;
            try { const res = await api('ops/maintenance', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ deleteThreshold: 0.25, expireDays: 2 }) }); toast('Maintenance completed'); receipt.replaceChildren(el('pre', JSON.stringify(res, null, 2), 'code-block')); }
            catch (e) { toast(e.message, true); } finally { maintBtn.disabled = false; }
          });
          const vacBtn = el('button', 'Vacuum catalog metadata', 'btn primary sm'); vacBtn.type = 'button';
          vacBtn.addEventListener('click', async () => {
            vacBtn.disabled = true;
            try { const res = await api('ops/vacuum', { method: 'POST' }); toast('Vacuum completed'); receipt.replaceChildren(el('pre', JSON.stringify(res, null, 2), 'code-block')); }
            catch (e) { toast(e.message, true); } finally { vacBtn.disabled = false; }
          });
          actRow.append(maintBtn, vacBtn);

          byId('ops-content').replaceChildren(summary, poolTbl, el('h3', 'Runtimes', 'sec-subhead'), rtTbl, actRow, receipt);
      }

      function renderOps() {
        const seq = ++state.opsRenderSeq;
        byId('ops-sub').querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.sub === state.opsSub));
        byId('ops-content').replaceChildren();
        if (state.opsSub === 'memory') renderMemoryOps(seq);
        else if (state.opsSub === 'jobs') renderJobsOps();
        else if (state.opsSub === 'vars') renderVarsOps(seq);
        else if (state.opsSub === 'secrets') renderSecretsOps(seq);
        else if (state.opsSub === 'xcom') renderXComOps(seq);
        else if (state.opsSub === 'tenants') renderTenantsOps(seq);
        else renderMaintOps(seq);
      }
      byId('ops-sub').querySelectorAll('button').forEach(b => {
        b.addEventListener('click', () => { state.opsSub = b.dataset.sub; renderOps(); });
      });

      // Command Palette
      function buildCmd(q) {
        const n = (q || '').toLowerCase().trim();
        const items = [];
        const add = (group, label, meta, go) => {
          if (n && !label.toLowerCase().includes(n) && !group.toLowerCase().includes(n) && !meta.toLowerCase().includes(n)) return;
          items.push({ group, label, meta, go });
        };
        Object.entries(tabNames).forEach(([id, label]) => add('Views', label, 'Switch view', () => switchTab(id)));
        add('Operations', 'Jobs & schedules', 'Memory & Ops', () => { state.opsSub = 'jobs'; switchTab('memory'); });
        add('Operations', 'Variables', 'Memory & Ops', () => { state.opsSub = 'vars'; switchTab('memory'); });
        add('Operations', 'Secrets (Keychain)', 'Memory & Ops', () => { state.opsSub = 'secrets'; switchTab('memory'); });
        add('Operations', 'XCom browser', 'Memory & Ops', () => { state.opsSub = 'xcom'; switchTab('memory'); });
        add('Operations', 'Tenants', 'Memory & Ops', () => { state.opsSub = 'tenants'; switchTab('memory'); });
        add('Operations', 'Maintenance', 'Memory & Ops', () => { state.opsSub = 'maint'; switchTab('memory'); });
        add('Actions', 'Toggle Light / Dark theme', 'Appearance', () => byId('theme-toggle').click());
        state.jobs.slice(0, 40).forEach(j => add('Pipelines', j.id, j.pool || 'job', () => openRunDrawer(j.id, state.runs.find(r => r.jobID === j.id) || null)));
        state.models.slice(0, 40).forEach(m => add('Models', m.name, m.kind || 'model', () => { state.dagSelected = m.name; state.dagMode = 'focus'; switchTab('lineage'); }));
        return items.slice(0, 28);
      }
      function renderCmd() {
        const list = byId('cmd-list');
        if (!state.cmdItems.length) { emptyState(list, 'No matches', 'Try a view, pipeline, or model name.'); return; }
        const nodes = [];
        let lastG = '';
        state.cmdItems.forEach((it, i) => {
          if (it.group !== lastG) { lastG = it.group; nodes.push(el('div', it.group, 'cmd-group')); }
          const b = el('button', null, 'cmd-opt' + (i === state.cmdActive ? ' active' : ''));
          b.type = 'button';
          b.append(el('span', it.label, 'mono'), el('span', it.meta, 'dim'));
          b.addEventListener('click', () => { byId('cmd-bg').hidden = true; it.go(); });
          nodes.push(b);
        });
        list.replaceChildren(...nodes);
      }
      function openCmd() {
        byId('cmd-bg').hidden = false;
        byId('cmd-input').value = '';
        state.cmdItems = buildCmd('');
        state.cmdActive = 0;
        renderCmd();
        byId('cmd-input').focus();
      }
      byId('cmd-open').addEventListener('click', openCmd);
      byId('cmd-bg').addEventListener('click', e => { if (e.target === byId('cmd-bg')) byId('cmd-bg').hidden = true; });
      byId('cmd-input').addEventListener('input', e => { state.cmdItems = buildCmd(e.target.value); state.cmdActive = 0; renderCmd(); });
      byId('cmd-input').addEventListener('keydown', e => {
        if (e.key === 'ArrowDown') { e.preventDefault(); state.cmdActive = Math.min(state.cmdItems.length - 1, state.cmdActive + 1); renderCmd(); }
        else if (e.key === 'ArrowUp') { e.preventDefault(); state.cmdActive = Math.max(0, state.cmdActive - 1); renderCmd(); }
        else if (e.key === 'Enter' && state.cmdItems[state.cmdActive]) { e.preventDefault(); const go = state.cmdItems[state.cmdActive].go; byId('cmd-bg').hidden = true; go(); }
        else if (e.key === 'Escape') byId('cmd-bg').hidden = true;
      });

      window.addEventListener('keydown', e => {
        if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
          e.preventDefault();
          if (byId('cmd-bg').hidden) openCmd(); else byId('cmd-bg').hidden = true;
          return;
        }
        if (e.key === 'Escape') { byId('cmd-bg').hidden = true; closeDrawer(); return; }
        const tag = (e.target?.tagName || '').toLowerCase();
        if (['input', 'textarea'].includes(tag) || e.metaKey || e.ctrlKey || e.altKey) return;
        if (e.key === '[') byId('rail-collapse').click();
        else if (e.key.toLowerCase() === 'r') loaders[state.activeTab]?.();
        else {
          const n = Number(e.key);
          if (/^[1-9]$/.test(e.key) && n >= 1 && n <= tabOrder.length) switchTab(tabOrder[n - 1]);
        }
      });

      // Loaders (Promise.allSettled so one failing API never blanks a view)
      const loaders = {
        async overview() {
          const [hRes, fRes, rRes, jRes] = await Promise.allSettled([api('health'), api('freshness'), api('runs?limit=400'), api('jobs')]);
          if (hRes.status === 'fulfilled') { state.health = hRes.value; renderHealth(hRes.value); }
          if (fRes.status === 'fulfilled') state.freshness = fRes.value;
          if (rRes.status === 'fulfilled') state.runs = rRes.value;
          if (jRes.status === 'fulfilled') state.jobs = jRes.value;
          renderOverview();
          updateNavBadges();
        },
        async lineage() {
          const [gRes, fRes] = await Promise.allSettled([api('lineage'), state.freshness.length ? Promise.resolve(state.freshness) : api('freshness')]);
          if (gRes.status === 'fulfilled') {
            state.graph = gRes.value || { nodes: [], edges: [] };
          } else {
            emptyState(byId('lineage'), 'Lineage unavailable', gRes.reason?.message || 'Unable to load lineage graph.');
            return;
          }
          if (fRes.status === 'fulfilled' && Array.isArray(fRes.value)) state.freshness = fRes.value;
          renderLineage();
          updateNavBadges();
        },
        async explain() {
          if (!state.explainResult) {
            const q = (state.sqlTabs[state.activeSqlTab]?.sql || '').trim() || 'SELECT table_schema, count(*) AS obj_count FROM information_schema.tables GROUP BY 1 ORDER BY 2 DESC';
            await runExplainFor(q, true);
          } else {
            renderExplain();
          }
        },
        sql() { loadCatalogTree(); renderSqlTabs(); },
        async catalog() {
          const [catRes, mRes, fRes, aRes, sRes] = await Promise.allSettled([api('catalog'), api('models'), api('freshness'), api('audits'), api('semantic')]);
          if (catRes.status === 'fulfilled') state.catalog = catRes.value;
          if (mRes.status === 'fulfilled') state.models = mRes.value;
          if (fRes.status === 'fulfilled') state.freshness = fRes.value;
          if (aRes.status === 'fulfilled') state.audits = aRes.value;
          if (sRes.status === 'fulfilled' && Array.isArray(sRes.value)) state.semanticEntries = sRes.value;
          renderCatalog();
          updateNavBadges();
        },
        async memory() {
          if (!state.jobs.length) {
            const [jRes, rRes] = await Promise.allSettled([api('jobs'), api('runs?limit=120')]);
            if (jRes.status === 'fulfilled') state.jobs = jRes.value;
            if (rRes.status === 'fulfilled') state.runs = rRes.value;
          }
          renderOps();
        },
      };

      // Initial boot + URL query params for deterministic captures
      const params = new URLSearchParams(location.search);
      const qTheme = params.get('theme');
      if (qTheme === 'dark' || qTheme === 'light') state.themeMode = qTheme;
      applyTheme();
      const qExplainView = params.get('explainView');
      if (qExplainView && ['tree', 'flow', 'raw'].includes(qExplainView)) {
        state.explainView = qExplainView;
        byId('explain-mode').querySelectorAll('button').forEach(x => x.classList.toggle('active', x.dataset.view === qExplainView));
      }
      const qDagMode = params.get('dagMode');
      if (qDagMode && ['river', 'domain', 'focus'].includes(qDagMode)) {
        state.dagMode = qDagMode;
        byId('dag-mode').querySelectorAll('button').forEach(x => x.classList.toggle('active', x.dataset.mode === qDagMode));
      }
      const qOpsSub = params.get('opsSub');
      if (qOpsSub) state.opsSub = qOpsSub;

      api('health').then(h => { state.health = h; renderHealth(h); }).catch(() => {
        const p = byId('health'); p.className = 'status-inline err'; p.replaceChildren(el('span', null, 'status-dot'), el('span', 'offline'));
      });
      api('tenants').then(t => {
        state.tenants = t;
        byId('tenant-count').textContent = t.length + (t.length === 1 ? ' tenant' : ' tenants');
      }).catch(() => {});

      const initialTab = params.get('tab');
      if (initialTab && tabNames[initialTab]) {
        loaders.overview();
        switchTab(initialTab);
      } else {
        loaders.overview();
      }
    })();
    """#
}
