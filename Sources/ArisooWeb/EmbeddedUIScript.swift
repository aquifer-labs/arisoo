enum EmbeddedUIScript {
  static let js = #"""
    (() => {
      'use strict';

      const byId = id => document.getElementById(id);
      const intFmt = new Intl.NumberFormat('en-US');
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
        if (ms == null || Number.isNaN(Number(ms)) || Number(ms) === 0) return '-';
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
      const quoteIdent = v => '"' + String(v).replaceAll('"', '""') + '"';
      const statusTone = s => {
        const k = String(s || '').toLowerCase();
        if (['ok', 'healthy', 'succeeded', 'fresh', 'pass', 'available', 'active'].includes(k)) return 'ok';
        if (['failed', 'timed_out', 'error', 'unhealthy', 'degraded'].includes(k)) return 'err';
        if (['running', 'queued', 'pending'].includes(k)) return 'run';
        if (['stale', 'warning', 'warn'].includes(k)) return 'warn';
        return '';
      };
      const stInline = (label, tone) => {
        const sp = el('span', null, 'st-inline ' + (tone || statusTone(label)));
        sp.append(el('span', null, 'st-dot'), el('span', String(label || '-')));
        return sp;
      };
      const toast = (msg, isErr = false) => {
        const t = byId('toast');
        t.textContent = msg;
        t.className = 'toast glass-strong' + (isErr ? ' err' : '');
        t.hidden = false;
        clearTimeout(toast._t);
        toast._t = setTimeout(() => { t.hidden = true; }, 2800);
      };
      const emptyBox = (target, title, text) => {
        const box = el('div', null, 'empty-state');
        box.append(el('h3', title), el('p', text));
        target.replaceChildren(box);
      };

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

      // Custom accessible listbox (zero native dropdowns)
      function mountListbox(host, options, value, onChange, prefix = '') {
        let open = false;
        const safe = options.length ? options : [{ value: '', label: 'None' }];
        let cur = value;
        let fIdx = Math.max(0, safe.findIndex(o => o.value === cur));
        const wrap = el('div', null, 'lb-wrap');
        const btn = el('button', null, 'lb-btn');
        btn.type = 'button';
        btn.setAttribute('aria-haspopup', 'listbox');
        btn.setAttribute('aria-expanded', 'false');
        const lbl = el('span');
        const chev = svgEl('svg', { viewBox: '0 0 16 16', fill: 'none', stroke: 'currentColor', 'stroke-width': '1.6', 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true' });
        chev.append(svgEl('path', { d: 'M4 6l4 4 4-4' }));
        btn.append(lbl, chev);
        const menu = el('div', null, 'lb-menu glass-strong');
        menu.setAttribute('role', 'listbox');
        menu.hidden = true;
        const sync = () => {
          const c = safe.find(o => o.value === cur) || safe[0];
          lbl.textContent = (prefix ? prefix + ': ' : '') + c.label;
        };
        const close = () => { open = false; menu.hidden = true; btn.setAttribute('aria-expanded', 'false'); };
        const draw = () => menu.replaceChildren(...safe.map((o, i) => {
          const b = el('button', o.label, 'lb-opt' + (i === fIdx ? ' focused' : ''));
          b.type = 'button';
          b.setAttribute('role', 'option');
          b.setAttribute('aria-selected', String(o.value === cur));
          b.addEventListener('click', ev => { ev.stopPropagation(); cur = o.value; close(); sync(); onChange(cur); });
          return b;
        }));
        btn.addEventListener('click', e => {
          e.stopPropagation(); open = !open; menu.hidden = !open; btn.setAttribute('aria-expanded', String(open));
          if (open) { fIdx = Math.max(0, safe.findIndex(o => o.value === cur)); draw(); }
        });
        btn.addEventListener('keydown', e => {
          if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
            e.preventDefault();
            if (!open) { open = true; menu.hidden = false; btn.setAttribute('aria-expanded', 'true'); }
            fIdx = (fIdx + (e.key === 'ArrowDown' ? 1 : -1) + safe.length) % safe.length;
            draw();
          } else if (e.key === 'Enter' && open) {
            e.preventDefault(); cur = safe[fIdx].value; close(); sync(); onChange(cur);
          } else if (e.key === 'Escape' && open) { e.preventDefault(); close(); }
        });
        document.addEventListener('click', e => { if (open && !wrap.contains(e.target)) close(); });
        sync();
        wrap.append(btn, menu);
        host.replaceChildren(wrap);
        return { getValue: () => cur };
      }

      // App State
      const state = {
        space: 'home',
        themeMode: localStorage.getItem('arisoo-theme') || 'auto',
        health: null,
        system: null,
        jobs: [],
        runs: [],
        freshness: [],
        models: [],
        audits: [],
        auditResults: null,
        planLines: null,
        semantic: [],
        catalog: null,
        catalogTree: [],
        graph: { nodes: [], edges: [] },
        tenants: [],
        sources: [],
        secrets: [],
        secretNamespaces: ['arisoo'],
        variables: [],
        xcom: [],
        assetDomain: '',
        assetSub: 'graph',
        assetSelected: null,
        assetsRenderSeq: 0,
        dagZoom: 1,
        dagPan: { x: 24, y: 32 },
        wbTabs: [],
        wbTabIdx: 0,
        wbLimit: '100',
        wbOut: 'tree',
        wbOpIdx: 0,
        wbFlowFit: false,
        wbQueryResult: null,
        wbExplainResult: null,
        wbDiff: null,
        wbSortCol: -1,
        wbSortAsc: true,
        pipeMode: 'cells',
        pipePool: '',
        pipeSearch: '',
        pipeSelJobId: null,
        pipeSelRun: null,
        pipeInspTab: 'logs',
        memNs: '',
        memSearch: '',
        memArchived: false,
        memConfirmId: null,
        memoryRenderSeq: 0,
        setSec: 'tenants',
        opsRenderSeq: 0,
        secConfirmKey: null,
        varConfirmKey: null,
        xcomConfirmKey: null,
        cmdItems: [],
        cmdIdx: 0,
      };

      // Theme sync (single dark CSS block + prefers-color-scheme)
      const darkMedia = window.matchMedia ? window.matchMedia('(prefers-color-scheme: dark)') : null;
      function applyTheme() {
        const isDark = state.themeMode === 'dark' || (state.themeMode === 'auto' && darkMedia?.matches);
        if (isDark) document.documentElement.setAttribute('data-theme', 'dark');
        else document.documentElement.removeAttribute('data-theme');
        byId('theme-toggle').setAttribute('data-tip', isDark ? 'Light theme' : 'Dark theme');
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

      // Drawer
      function openDrawer(title, bodyNode) {
        byId('drawer-title').textContent = title;
        byId('drawer-body').replaceChildren(bodyNode);
        byId('drawer-bg').hidden = false;
      }
      function closeDrawer() { byId('drawer-bg').hidden = true; }
      byId('drawer-close').addEventListener('click', closeDrawer);
      byId('drawer-bg').addEventListener('click', e => { if (e.target === byId('drawer-bg')) closeDrawer(); });

      // Tooltip
      const tip = byId('tooltip');
      const showTip = (e, txt) => {
        tip.textContent = txt;
        tip.hidden = false;
        tip.style.left = Math.min(window.innerWidth - 300, e.clientX + 12) + 'px';
        tip.style.top = Math.min(window.innerHeight - 44, e.clientY + 14) + 'px';
      };
      const hideTip = () => { tip.hidden = true; };

      // Navigation
      const tabEls = Array.from(document.querySelectorAll('[role="tab"]'));
      function updateRailDots() {
        const stale = state.freshness.filter(f => f.isStale).length;
        const latest = new Map();
        for (const r of state.runs) if (!latest.has(r.jobID)) latest.set(r.jobID, r);
        const failed = [...latest.values()].filter(r => r.status === 'failed' || r.status === 'timed_out').length;
        const assetsTab = byId('tab-assets');
        if (stale > 0) assetsTab.setAttribute('data-dot', 'warn'); else assetsTab.removeAttribute('data-dot');
        const pipeTab = byId('tab-pipelines');
        if (failed > 0) pipeTab.setAttribute('data-dot', 'err'); else pipeTab.removeAttribute('data-dot');
      }

      function switchSpace(id, load = true) {
        if (!byId('space-' + id)) return;
        state.space = id;
        tabEls.forEach(t => {
          const target = t.getAttribute('aria-controls').replace('space-', '');
          const on = target === id;
          t.setAttribute('aria-selected', String(on));
          t.tabIndex = on ? 0 : -1;
          byId('space-' + target).hidden = !on;
        });
        if (load) loaders[id]?.();
      }
      tabEls.forEach(t => t.addEventListener('click', () => switchSpace(t.getAttribute('aria-controls').replace('space-', ''))));

      // 1. HOME
      function renderHome() {
        const okCount = state.runs.filter(r => r.status === 'succeeded').length;
        const failRuns = state.runs.filter(r => r.status === 'failed' || r.status === 'timed_out');
        const terminal = okCount + failRuns.length;
        const pct = terminal > 0 ? ((okCount / terminal) * 100) : 100;
        const circ = 2 * Math.PI * 36;
        byId('home-ring-arc').setAttribute('stroke-dasharray', `${((pct / 100) * circ).toFixed(1)} ${circ.toFixed(1)}`);
        byId('home-ring-text').textContent = terminal > 0 ? pct.toFixed(1) + '%' : '-';
        const staleList = state.freshness.filter(f => f.isStale);
        const parts = [`${okCount} of ${terminal} recent terminal runs succeeded across ${state.jobs.length} pipelines.`];
        if (staleList.length) parts.push(`${staleList.length} model${staleList.length === 1 ? ' is' : 's are'} past freshness target.`);
        if (failRuns.length) parts.push(`${failRuns.length} run${failRuns.length === 1 ? ' failed' : 's failed'}.`);
        byId('home-sub').textContent = parts.join(' ');

        byId('hs-assets').textContent = String(state.graph.nodes?.length || state.health?.models_count || '-');
        const staleEl = byId('hs-stale');
        staleEl.textContent = String(staleList.length);
        staleEl.style.color = staleList.length ? 'var(--warn)' : 'var(--ok)';
        const durs = state.runs.map(r => Number(r.durationMs)).filter(v => Number.isFinite(v) && v > 0).sort((a, b) => a - b);
        byId('hs-dur').textContent = durs.length ? fmtDur(durs[Math.floor(durs.length / 2)]) : '-';
        const freeMB = state.health?.available_memory_mb;
        byId('hs-mem').textContent = freeMB != null ? (freeMB >= 1024 ? (freeMB / 1024).toFixed(1) + ' GB' : fmtNum(freeMB) + ' MB') : '-';

        const attn = [];
        staleList.slice(0, 4).forEach(f => {
          attn.push([f.model, 'warn', `Stale SLA: ${Math.round(f.ageMinutes || 0)}m old (limit ${f.maxAgeMinutes || '-'}m)`, 'Inspect', () => {
            const schema = f.model.includes('.') ? f.model.split('.')[0] : '';
            state.assetDomain = schema;
            state.assetSelected = f.model;
            state.assetSub = 'graph';
            switchSpace('assets');
          }]);
        });
        const seenFail = new Set();
        failRuns.forEach(r => {
          if (seenFail.has(r.jobID) || attn.length >= 6) return;
          seenFail.add(r.jobID);
          attn.push([r.jobID, 'err', `Failed ${relTime(r.startedAt)}`, 'Open Log', () => {
            state.pipeSelJobId = r.jobID;
            state.pipeSelRun = r;
            switchSpace('pipelines');
          }]);
        });
        const attnHost = byId('home-attn');
        if (!attn.length) {
          attnHost.replaceChildren(el('div', 'All pipelines and freshness SLAs are healthy.', 'attn-row muted'));
        } else {
          attnHost.replaceChildren(...attn.map(([title, tone, sub, cta, go]) => {
            const card = el('div', null, 'attn-row');
            const left = el('div');
            left.append(stInline(title, tone), el('div', sub, 'muted'));
            const btn = el('button', cta, 'btn capsule sm'); btn.type = 'button'; btn.addEventListener('click', go);
            card.append(left, btn);
            return card;
          }));
        }

        const domCounts = new Map();
        const domStale = new Map();
        const staleSet = new Set(staleList.map(f => f.model.toLowerCase()));
        (state.graph.nodes || []).forEach(n => {
          const id = typeof n === 'string' ? n : n.id;
          const sc = (n.schema || (id.includes('.') ? id.split('.')[0] : 'main'));
          domCounts.set(sc, (domCounts.get(sc) || 0) + 1);
          if (n.freshness === 'stale' || staleSet.has(String(id).toLowerCase())) {
            domStale.set(sc, (domStale.get(sc) || 0) + 1);
          }
        });
        const domList = [...domCounts.entries()].sort((a, b) => b[1] - a[1]).slice(0, 8);
        byId('home-domains').replaceChildren(...domList.map(([sc, cnt]) => {
          const b = el('button', null, 'dom-card'); b.type = 'button';
          const top = el('div', null, 'dom-card-top');
          top.append(el('span', sc, 'mono'), el('span', String(cnt), 'num muted'));
          const s = domStale.get(sc) || 0;
          b.append(top, el('span', s ? `${s} stale SLA` : 'All fresh', 'dom-card-meta'));
          b.addEventListener('click', () => { state.assetDomain = sc; state.assetSelected = null; state.assetSub = 'graph'; switchSpace('assets'); });
          return b;
        }));

        const byJob = new Map();
        state.runs.forEach(r => { if (!byJob.has(r.jobID)) byJob.set(r.jobID, []); byJob.get(r.jobID).push(r); });
        const topJobs = [...state.jobs]
          .sort((a, b) => (byJob.get(b.id)?.length || 0) - (byJob.get(a.id)?.length || 0))
          .slice(0, 5);
        const tbl = el('table', null, 'dt');
        const hr = tbl.createTHead().insertRow();
        ['Pipeline', 'Pool', 'Recent runs'].forEach(h => hr.append(el('th', h)));
        const tb = tbl.createTBody();
        const codeFor = st => st === 'succeeded' ? 'ok' : (st === 'failed' || st === 'timed_out') ? 'err' : st === 'running' ? 'run' : 'skip';
        topJobs.forEach(j => {
          const hist = (byJob.get(j.id) || []).slice(0, 14).reverse();
          const tr = tb.insertRow(); tr.className = 'click';
          const strip = el('div'); strip.style.display = 'flex'; strip.style.gap = '4px';
          const pad = Array(Math.max(0, 14 - hist.length)).fill(null).concat(hist);
          pad.forEach(r => {
            const d = el('button', null, 'm-dot ' + (r ? codeFor(r.status) : 'skip'));
            d.type = 'button';
            if (r) {
              d.addEventListener('mouseenter', e => showTip(e, `${j.id} | ${shortClock(r.startedAt)} | ${r.status} | ${fmtDur(r.durationMs)}`));
              d.addEventListener('mouseleave', hideTip);
              d.addEventListener('click', e => { e.stopPropagation(); state.pipeSelJobId = j.id; state.pipeSelRun = r; switchSpace('pipelines'); });
            } else { d.disabled = true; }
            strip.append(d);
          });
          const tdS = tr.insertCell(); tdS.append(strip);
          tr.replaceChildren(el('td', j.id, 'mono'), el('td', j.pool || '-', 'muted'), tdS);
          tr.addEventListener('click', () => { state.pipeSelJobId = j.id; state.pipeSelRun = hist[hist.length - 1] || null; switchSpace('pipelines'); });
        });
        byId('home-mini-grid').replaceChildren(topJobs.length ? tbl : el('div', 'No jobs configured.', 'empty-state'));
      }
      byId('home-open-pipelines').addEventListener('click', () => switchSpace('pipelines'));
      byId('home-open-assets').addEventListener('click', () => switchSpace('assets'));

      // 2. ASSETS (Domains + River Graph + List + Semantic + Audits + Floating Glass Inspector)
      function buildGraphModel() {
        const freshMap = new Map(state.freshness.map(f => [String(f.model || '').toLowerCase(), f]));
        const nodes = new Map();
        (state.graph.nodes || []).forEach(raw => {
          const id = typeof raw === 'string' ? raw : (raw.id ?? raw.name);
          if (typeof id !== 'string') return;
          const schema = raw.schema || (id.includes('.') ? id.split('.')[0] : 'main');
          const f = freshMap.get(id.toLowerCase());
          nodes.set(id, {
            id, label: String(raw.label ?? id), kind: raw.kind || 'model', schema,
            layer: raw.layer || schema, scope: raw.scope || 'shared', doc: raw.doc || '',
            sql: raw.sql || '', audits: raw.audits || [],
            freshness: raw.freshness || (f ? (f.isStale ? 'stale' : 'fresh') : ''),
            rowCount: raw.rowCount ?? null, sizeMB: raw.sizeMB ?? null,
            dataFiles: raw.dataFiles ?? null, deleteFiles: raw.deleteFiles ?? 0,
            prev: [], next: [], col: 0,
          });
        });
        const edges = [];
        (state.graph.edges || []).forEach(e => {
          const f = nodes.get(e.from ?? e.source), t = nodes.get(e.to ?? e.target);
          if (!f || !t || f.id === t.id) return;
          f.next.push(t); t.prev.push(f); edges.push([f.id, t.id]);
        });
        return { nodes, edges };
      }

      function baseRank(layer) {
        const l = String(layer || '').toLowerCase();
        if (['raw', 'source', 'external'].includes(l)) return 0;
        if (['ref', 'seed', 'dim'].includes(l)) return 1;
        if (['stg', 'staging'].includes(l)) return 2;
        if (['core', 'dds', 'fin', 'ops'].includes(l)) return 3;
        if (['mart', 'marts'].includes(l)) return 4;
        if (['serve', 'tenant'].includes(l)) return 5;
        return 3;
      }

      function renderAssets() {
        const { nodes, edges } = buildGraphModel();
        const domCounts = new Map();
        nodes.forEach(n => domCounts.set(n.schema, (domCounts.get(n.schema) || 0) + 1));
        const sortedDoms = [...domCounts.entries()].sort((a, b) => a[0].localeCompare(b[0]));

        // Default to first rich domain (5-20 nodes) instead of 101-node wall!
        if (!state.assetDomain) {
          const preferred = sortedDoms.find(([s, c]) => s === 'fin' && c > 0)
            || sortedDoms.find(([s, c]) => s === 'marts' && c > 0)
            || sortedDoms.find(([, c]) => c >= 3 && c <= 22)
            || sortedDoms[0];
          state.assetDomain = preferred ? preferred[0] : 'all';
        }

        const q = (byId('asset-dom-search').value || '').toLowerCase();
        const domItems = [['all', 'All', nodes.size], ...sortedDoms.map(([k, c]) => [k, k, c])];
        byId('asset-dom-list').replaceChildren(...domItems.filter(([, l]) => !q || l.toLowerCase().includes(q)).map(([key, label, cnt]) => {
          const b = el('button', null, 'side-item' + (state.assetDomain === key ? ' active' : ''));
          b.type = 'button';
          const ic = svgEl('svg', { viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', 'stroke-width': '1.6', 'stroke-linecap': 'round', 'stroke-linejoin': 'round' });
          ic.append(svgEl('rect', { x: 4, y: 5, width: 16, height: 14, rx: 3 }), svgEl('path', { d: 'M8 10h8M8 14h5' }));
          b.append(ic, el('span', label, key === 'all' ? '' : 'mono'), el('span', String(cnt), 'side-count'));
          b.addEventListener('click', () => { state.assetDomain = key; renderAssets(); });
          return b;
        }));

        byId('asset-sub-nav').querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.sub === state.assetSub));
        byId('asset-run-audits').hidden = state.assetSub !== 'audits';

        // Scope nodes cleanly to active domain (plus 1-hop neighbors in River Graph!)
        let list = [...nodes.values()];
        if (state.assetDomain !== 'all') {
          const inDom = new Set(list.filter(n => n.schema === state.assetDomain).map(n => n.id));
          if (state.assetSub === 'graph') {
            const scoped = new Set(inDom);
            list.forEach(n => {
              if (inDom.has(n.id)) {
                n.prev.forEach(p => scoped.add(p.id));
                n.next.forEach(x => scoped.add(x.id));
              }
            });
            list = [...nodes.values()].filter(n => scoped.has(n.id));
          } else {
            list = list.filter(n => inDom.has(n.id));
          }
        }
        if (state.assetSelected && !nodes.has(state.assetSelected)) state.assetSelected = null;
        if (!state.assetSelected && list[0] && state.assetSub === 'graph') {
          const inside = list.find(n => n.schema === state.assetDomain) || list[0];
          state.assetSelected = inside.id;
        }

        const gWrap = byId('asset-graph-wrap');
        const tWrap = byId('asset-table-wrap');
        if (state.assetSub === 'graph') {
          gWrap.hidden = false;
          tWrap.hidden = true;
          renderRiverGraph(list, edges);
        } else {
          gWrap.hidden = true;
          tWrap.hidden = false;
          const tbl = el('table', null, 'dt');
          const hr = tbl.createTHead().insertRow();
          const tb = tbl.createTBody();
          if (state.assetSub === 'semantic') {
            ['Metric', 'Title', 'Domain', 'Tenant', 'Class'].forEach(h => hr.append(el('th', h)));
            const semList = state.semantic.filter(m => state.assetDomain === 'all' || !state.assetDomain || m.domain === state.assetDomain || m.tenant === state.assetDomain);
            const shown = semList.length ? semList : state.semantic;
            shown.forEach(m => {
              const tr = tb.insertRow(); tr.className = 'click' + (state.assetSelected === m.id ? ' sel' : '');
              tr.append(el('td', m.id, 'mono'), el('td', m.title || m.id), el('td', m.domain || '-', 'muted'), el('td', m.tenant || 'shared', 'muted'), el('td', m.classification || 'internal', 'muted'));
              tr.addEventListener('click', () => { state.assetSelected = m.id; renderSemanticInspector(m); });
            });
            tWrap.replaceChildren(shown.length ? tbl : el('div', 'No semantic entries loaded.', 'empty-state'));
            if (shown[0] && !state.semantic.some(s => s.id === state.assetSelected)) renderSemanticInspector(shown[0]);
            else renderSemanticInspector(state.semantic.find(s => s.id === state.assetSelected) || shown[0]);
            return;
          }
          if (state.assetSub === 'audits') {
            if (state.auditResults) {
              ['Audit', 'Status', 'Failing rows', 'Error'].forEach(h => hr.append(el('th', h)));
              state.auditResults.forEach(a => {
                const tr = tb.insertRow();
                const tdS = tr.insertCell(); tdS.append(stInline(a.passed ? 'pass' : 'failed'));
                tr.replaceChildren(el('td', a.audit, 'mono'), tdS, el('td', String(a.failingRowCount), 'num'), el('td', a.error || '-', 'muted'));
              });
            } else {
              ['Audit', 'Model', 'Severity', 'Note'].forEach(h => hr.append(el('th', h)));
              state.audits.forEach(a => {
                const tr = tb.insertRow();
                tr.append(el('td', a.name, 'mono'), el('td', a.modelName || '-', 'mono muted'), el('td', a.severity || 'error', 'muted'), el('td', a.doc || 'Run Audits to evaluate', 'dim'));
              });
            }
            tWrap.replaceChildren(tbl);
            renderAssetInspector(nodes);
            return;
          }
          ['Asset', 'Kind', 'Rows', 'Size', 'Freshness'].forEach(h => hr.append(el('th', h)));
          list.forEach(a => {
            const tr = tb.insertRow(); tr.className = 'click' + (a.id === state.assetSelected ? ' sel' : '');
            const tdS = tr.insertCell(); tdS.append(a.freshness ? stInline(a.freshness) : el('span', '-', 'dim'));
            tr.replaceChildren(el('td', a.id, 'mono'), el('td', a.kind, 'muted'), el('td', a.rowCount != null ? fmtCompact(a.rowCount) : '-', 'num'), el('td', a.sizeMB != null && a.sizeMB > 0 ? a.sizeMB.toFixed(1) + ' MB' : '-', 'num muted'), tdS);
            tr.addEventListener('click', () => { state.assetSelected = a.id; renderAssets(); });
          });
          tWrap.replaceChildren(list.length ? tbl : el('div', 'No assets in this domain.', 'empty-state'));
        }
        renderAssetInspector(nodes);
      }

      function applyGraphTransform() {
        const svg = byId('asset-graph-mount').querySelector('svg');
        if (!svg) return;
        svg.style.transform = `translate(${state.dagPan.x}px, ${state.dagPan.y}px) scale(${state.dagZoom})`;
        byId('g-pct').textContent = Math.round(state.dagZoom * 100) + '%';
      }
      function fitGraph() {
        const wrap = byId('asset-graph-wrap');
        const svg = byId('asset-graph-mount').querySelector('svg');
        if (!svg) return;
        const vw = wrap.clientWidth || 760, vh = wrap.clientHeight || 620;
        const sw = Number(svg.getAttribute('width')) || 720, sh = Number(svg.getAttribute('height')) || 360;
        state.dagZoom = Math.min(1.08, Math.max(0.26, Math.min((vw * 0.94) / sw, (vh * 0.90) / sh)));
        state.dagPan = { x: Math.max(12, (vw - sw * state.dagZoom) / 2), y: Math.max(16, (vh - sh * state.dagZoom) / 2 - 4) };
        applyGraphTransform();
      }

      function renderRiverGraph(list, edges) {
        const mount = byId('asset-graph-mount');
        if (!list.length) { emptyBox(mount, 'No lineage data', 'Select another domain or define SQL models.'); return; }
        const visSet = new Set(list.map(n => n.id));
        list.forEach(n => { n.col = baseRank(n.layer); });
        for (let p = 0; p < Math.min(10, list.length); p++) {
          let ch = false;
          list.forEach(u => u.next.forEach(v => {
            if (visSet.has(v.id) && v.col <= u.col && u.col + 1 <= 7) { v.col = u.col + 1; ch = true; }
          }));
          if (!ch) break;
        }
        const usedCols = [...new Set(list.map(n => n.col))].sort((a, b) => a - b);
        const colIdx = new Map(usedCols.map((c, i) => [c, i]));
        const cols = usedCols.map(c => ({ orig: c, nodes: [] }));
        list.forEach(n => { n.ci = colIdx.get(n.col); cols[n.ci].nodes.push(n); });
        cols.forEach(c => c.nodes.sort((a, b) => a.label.localeCompare(b.label)));
        const colW = 148, colGap = 28, rowH = 52, rowGap = 14, padX = 18, padY = 44;
        const pos = new Map();
        const maxRows = Math.max(1, ...cols.map(c => c.nodes.length));
        cols.forEach((c, ci) => {
          const startY = padY + Math.max(0, (Math.min(maxRows, 5) - c.nodes.length) * (rowH + rowGap) * 0.42);
          c.nodes.forEach((n, ri) => pos.set(n.id, { x: padX + ci * (colW + colGap), y: startY + ri * (rowH + rowGap), n }));
        });
        const w = padX * 2 + cols.length * colW + Math.max(0, cols.length - 1) * colGap;
        const h = Math.max(320, padY + maxRows * (rowH + rowGap) + 34);
        const svg = svgEl('svg', { width: w, height: h, role: 'img', 'aria-label': 'Hydrologic river graph' });
        const defs = svgEl('defs');
        const mk = (id, color) => {
          const m = svgEl('marker', { id, viewBox: '0 0 8 8', refX: '7', refY: '4', markerWidth: '6', markerHeight: '6', orient: 'auto-start-reverse' });
          m.append(svgEl('path', { d: 'M 1 1.5 L 6.5 4 L 1 6.5', fill: 'none', stroke: color, 'stroke-width': '1.4', 'stroke-linecap': 'round', 'stroke-linejoin': 'round' }));
          return m;
        };
        defs.append(mk('arr-idle', 'var(--conduit)'), mk('arr-hot', 'var(--conduit-hot)'));
        svg.append(defs);
        const titles = ['Raw', 'Ref', 'Staging', 'Core', 'Marts', 'Serving', 'Derived', 'Outputs'];
        cols.forEach((c, ci) => {
          const t = svgEl('text', { x: padX + ci * (colW + colGap), y: 26, class: 'col-hdr' });
          t.textContent = (titles[c.orig] || ('Layer ' + c.orig)) + ' (' + c.nodes.length + ')';
          svg.append(t);
        });

        const sel = state.assetSelected && visSet.has(state.assetSelected) ? state.assetSelected : null;
        const pathSet = new Set();
        if (sel) {
          pathSet.add(sel);
          const walk = (id, fwd) => edges.forEach(([f, t]) => {
            if (fwd && f === id && visSet.has(t) && !pathSet.has(t)) { pathSet.add(t); walk(t, true); }
            if (!fwd && t === id && visSet.has(f) && !pathSet.has(f)) { pathSet.add(f); walk(f, false); }
          });
          walk(sel, false); walk(sel, true);
        }

        [false, true].forEach(hotPass => {
          edges.forEach(([f, t]) => {
            if (!visSet.has(f) || !visSet.has(t)) return;
            const p1 = pos.get(f), p2 = pos.get(t);
            const isHot = sel && pathSet.has(f) && pathSet.has(t);
            if (Boolean(isHot) !== hotPass) return;
            const x1 = p1.x + colW, y1 = p1.y + rowH / 2, x2 = p2.x - 2, y2 = p2.y + rowH / 2;
            const span = p2.n.ci - p1.n.ci;
            let d;
            if (span > 1) {
              const dipY = Math.max(y1, y2) + rowH * 0.72;
              d = `M ${x1} ${y1} C ${x1 + 36} ${y1}, ${x1 + 32} ${dipY}, ${(x1 + x2) / 2} ${dipY} S ${x2 - 28} ${y2}, ${x2} ${y2}`;
            } else {
              const dx = Math.max(22, Math.abs(x2 - x1) * 0.55);
              d = `M ${x1} ${y1} C ${x1 + dx} ${y1}, ${x2 - dx} ${y2}, ${x2} ${y2}`;
            }
            svg.append(svgEl('path', { d, class: 'river-edge' + (isHot ? ' hot' : (sel ? ' dim' : '')), 'marker-end': isHot ? 'url(#arr-hot)' : 'url(#arr-idle)' }));
          });
        });

        pos.forEach(({ x, y, n }) => {
          const isSel = n.id === state.assetSelected;
          const isDim = sel && !pathSet.has(n.id);
          const g = svgEl('g', { class: 'river-node' + (isSel ? ' selected' : '') + (isDim ? ' dim' : ''), transform: `translate(${x} ${y})`, tabindex: 0, role: 'button' });
          g.append(svgEl('rect', { class: 'r-box', width: colW, height: rowH, rx: 12 }));
          const short = n.label.includes('.') ? n.label.split('.').slice(1).join('.') : n.label;
          const t = svgEl('text', { class: 'r-title r-halo', x: 10, y: 22 });
          t.textContent = short.length > 16 ? short.slice(0, 15) + '...' : short;
          const dotColor = n.freshness === 'stale' ? 'var(--warn-dot)' : (isSel ? 'var(--ok-dot)' : 'var(--ink-3)');
          g.append(svgEl('circle', { cx: colW - 12, cy: 38, r: 3.5, fill: dotColor }));
          const sub = n.rowCount != null ? (n.kind === 'seed' ? 'seed · ' + fmtCompact(n.rowCount) : fmtCompact(n.rowCount) + ' rows') : n.kind;
          const m = svgEl('text', { class: 'r-meta r-halo', x: 10, y: 40 }); m.textContent = sub;
          g.append(t, m);
          g.addEventListener('click', () => { state.assetSelected = n.id; renderAssets(); });
          g.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); state.assetSelected = n.id; renderAssets(); } });
          svg.append(g);
        });
        mount.replaceChildren(svg);
        byId('asset-graph-note').textContent = `${state.assetDomain}: ${list.length} assets. Click any node to trace flow.`;
        fitGraph();
      }

      function renderSemanticInspector(m) {
        const insp = byId('asset-inspector');
        if (!m) { emptyBox(insp, 'Semantic Layer', 'Select a metric to inspect its definition.'); return; }
        const kvs = el('div', null, 'kv-rows');
        [['Title', m.title || m.id], ['Domain', m.domain || '-'], ['Tenant', m.tenant || 'shared'], ['Class', m.classification || 'internal']].forEach(([k, v]) => {
          const r = el('div', null, 'kv-row'); r.append(el('span', k, 'kv-k'), el('span', v, 'kv-v mono')); kvs.append(r);
        });
        const parts = [el('div', m.id, 'insp-name'), kvs, el('p', m.description || 'No description.', 'muted')];
        if (m.sql_file) parts.push(el('div', 'SQL file: ' + m.sql_file, 'kv-k mono'));
        insp.replaceChildren(...parts);
      }

      function renderAssetInspector(nodes) {
        const insp = byId('asset-inspector');
        const a = state.assetSelected ? nodes.get(state.assetSelected) : null;
        if (!a) { emptyBox(insp, 'Asset Inspector', 'Select any node or table to inspect freshness, storage stats, SQL, and lineage.'); return; }
        const top = el('div', null, 'insp-top');
        const left = el('div'); left.style.display = 'flex'; left.style.gap = '10px'; left.style.alignItems = 'center';
        const ic = el('div', null, 'insp-icon');
        const isvg = svgEl('svg', { viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', 'stroke-width': '1.6' });
        isvg.append(svgEl('rect', { x: 4, y: 4, width: 16, height: 16, rx: 3 }), svgEl('path', { d: 'M4 10h16M10 4v16' }));
        ic.append(isvg);
        const meta = el('div');
        meta.append(el('div', a.id, 'insp-name'), a.freshness ? stInline(a.freshness) : el('span', a.kind, 'muted'));
        left.append(ic, meta);
        top.append(left);

        const kvs = el('div', null, 'kv-rows');
        [['Layer', a.layer], ['Kind', a.kind], ['Rows', a.rowCount != null ? fmtNum(a.rowCount) : '-'], ['Size', a.sizeMB != null && a.sizeMB > 0 ? a.sizeMB.toFixed(2) + ' MB' : 'Virtual view']].forEach(([k, v]) => {
          const r = el('div', null, 'kv-row'); r.append(el('span', k, 'kv-k'), el('span', v, 'kv-v')); kvs.append(r);
        });
        const hops = el('div', null, 'hop-list');
        const addHops = (label, arr) => {
          const row = el('div', null, 'hop-line'); row.append(el('span', label + ':', 'muted'));
          if (!arr.length) row.append(el('span', 'None', 'dim'));
          arr.forEach(item => {
            const b = el('button', item.id, 'hop-chip'); b.type = 'button';
            b.addEventListener('click', () => { state.assetDomain = item.schema; state.assetSelected = item.id; state.assetSub = 'graph'; renderAssets(); });
            row.append(b);
          });
          hops.append(row);
        };
        addHops('Upstream', a.prev); addHops('Downstream', a.next);

        const parts = [top, kvs, hops];
        if (a.doc) parts.push(el('p', a.doc, 'muted'));
        if (a.sql) parts.push(el('div', 'SQL Preview', 'kv-k'), el('pre', a.sql, 'sql-preview'));
        const foot = el('div', null, 'insp-foot');
        const wb = el('button', 'Open in Workbench', 'btn sm'); wb.type = 'button';
        wb.addEventListener('click', () => openInWorkbench(a.sql || `SELECT * FROM ${a.id} LIMIT 100;`, a.id));
        const mat = el('button', 'Materialize', 'btn prominent sm'); mat.type = 'button';
        mat.addEventListener('click', () => materializeAsset(a.id));
        foot.append(wb, mat);
        parts.push(foot);
        insp.replaceChildren(...parts);
      }

      async function materializeAsset(id) {
        try {
          const out = await api('models/apply', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(id ? { only: [id] } : {}) });
          toast((id || 'All models') + ': ' + (out[0]?.status || out.length + ' applied'));
          loaders.assets();
        } catch (e) { toast(e.message, true); }
      }

      byId('asset-dom-search').addEventListener('input', renderAssets);
      byId('asset-sub-nav').querySelectorAll('button').forEach(b => b.addEventListener('click', () => { state.assetSub = b.dataset.sub; renderAssets(); }));
      byId('asset-cmd-btn').addEventListener('click', () => openCmd());
      byId('asset-materialize').addEventListener('click', () => materializeAsset(state.assetSelected));
      byId('asset-plan-btn').addEventListener('click', async () => {
        try {
          const d = await api('models/plan', { method: 'POST' });
          openDrawer('Model Plan (' + (d.plan?.length || 0) + ' lines)', el('pre', (d.plan || []).join('\n') || 'Everything up to date.', 'sql-preview'));
        } catch (e) { toast(e.message, true); }
      });
      byId('asset-run-audits').addEventListener('click', async () => {
        try { state.auditResults = await api('audits/run', { method: 'POST' }); renderAssets(); toast('Evaluated ' + state.auditResults.length + ' audits'); }
        catch (e) { toast(e.message, true); }
      });
      byId('g-in').addEventListener('click', () => { state.dagZoom = Math.min(2.2, state.dagZoom * 1.16); applyGraphTransform(); });
      byId('g-out').addEventListener('click', () => { state.dagZoom = Math.max(0.24, state.dagZoom / 1.16); applyGraphTransform(); });
      byId('g-fit').addEventListener('click', fitGraph);

      let panStart = null;
      byId('asset-graph-wrap').addEventListener('pointerdown', e => {
        if (e.target.closest('.river-node') || e.target.closest('.graph-hud')) return;
        panStart = { x: e.clientX - state.dagPan.x, y: e.clientY - state.dagPan.y };
        byId('asset-graph-wrap').classList.add('panning');
      });
      window.addEventListener('pointermove', e => {
        if (!panStart) return;
        state.dagPan.x = e.clientX - panStart.x; state.dagPan.y = e.clientY - panStart.y;
        applyGraphTransform();
      });
      window.addEventListener('pointerup', () => { panStart = null; byId('asset-graph-wrap').classList.remove('panning'); });
      byId('asset-graph-wrap').addEventListener('wheel', e => {
        if (!(e.metaKey || e.ctrlKey)) return;
        e.preventDefault();
        state.dagZoom = Math.min(2.2, Math.max(0.24, state.dagZoom * (e.deltaY < 0 ? 1.12 : 0.89)));
        applyGraphTransform();
      }, { passive: false });

      // 3. WORKBENCH (DOM-safe syntax highlighting, zero template injection)
      const SQL_KW = new Set(['SELECT','FROM','JOIN','LEFT','RIGHT','INNER','OUTER','CROSS','ON','WHERE','AND','OR','NOT','IN','IS','NULL','GROUP','BY','ORDER','DESC','ASC','AS','OVER','PARTITION','LIMIT','OFFSET','WITH','UNION','ALL','DISTINCT','CASE','WHEN','THEN','ELSE','END','HAVING','DECLARE','WITHOUT','CAST','TRUE','FALSE']);
      const SQL_FN = new Set(['SUM','AVG','COUNT','MAX','MIN','COALESCE','NULLIF','LOWER','UPPER','DATE_TRUNC','EXTRACT']);
      function renderHighlighted(src, pre) {
        const frag = document.createDocumentFragment();
        const re = /(--[^\n]*)|('(?:''|[^'])*')|\b(\d+(?:\.\d+)?)\b|\b([A-Za-z_][A-Za-z0-9_]*)\b/g;
        let last = 0, m;
        while ((m = re.exec(src)) !== null) {
          if (m.index > last) frag.append(document.createTextNode(src.slice(last, m.index)));
          if (m[1]) frag.append(el('span', m[1], 'syn-com'));
          else if (m[2]) frag.append(el('span', m[2], 'syn-str'));
          else if (m[3]) frag.append(el('span', m[3], 'syn-num'));
          else if (m[4]) {
            const up = m[4].toUpperCase();
            if (SQL_KW.has(up)) frag.append(el('span', m[4], 'syn-kw'));
            else if (SQL_FN.has(up)) frag.append(el('span', m[4], 'syn-fn'));
            else frag.append(document.createTextNode(m[4]));
          }
          last = re.lastIndex;
        }
        if (last < src.length) frag.append(document.createTextNode(src.slice(last)));
        frag.append(document.createTextNode('\n'));
        pre.replaceChildren(frag);
      }
      function syncHighlight() {
        const ta = byId('wb-textarea'), pre = byId('wb-pre');
        renderHighlighted(ta.value, pre);
        pre.scrollTop = ta.scrollTop; pre.scrollLeft = ta.scrollLeft;
      }

      function initWbTabs() {
        try {
          const saved = JSON.parse(localStorage.getItem('arisoo-sql-tabs') || '[]');
          if (Array.isArray(saved) && saved.length) { state.wbTabs = saved; return; }
        } catch (_) {}
        state.wbTabs = [
          { title: 'overview.sql', sql: "SELECT table_schema, table_type, count(*) AS object_count\nFROM information_schema.tables\nGROUP BY 1, 2\nORDER BY 1, 2;" },
          { title: 'arisoosql.sql', sql: "$sample = SELECT 1 AS id, 'arisoo' AS name, 'secret' AS token;\nSELECT * WITHOUT (token) FROM $sample;" },
        ];
      }
      initWbTabs();
      const saveWbTabs = () => localStorage.setItem('arisoo-sql-tabs', JSON.stringify(state.wbTabs));
      function openInWorkbench(sql, title = 'inspect.sql') {
        state.wbTabs[state.wbTabIdx].sql = byId('wb-textarea').value || state.wbTabs[state.wbTabIdx].sql;
        state.wbTabs.push({ title: title.slice(0, 20), sql });
        state.wbTabIdx = state.wbTabs.length - 1;
        saveWbTabs();
        switchSpace('workbench');
      }

      mountListbox(byId('wb-limit-lb'), [
        { value: '50', label: '50' }, { value: '100', label: '100' }, { value: '500', label: '500' }
      ], state.wbLimit, v => { state.wbLimit = v; }, 'Limit');

      const colCache = new Map();
      let catTreeReq = 0;
      async function fetchCols(schema, table) {
        const k = schema + '.' + table;
        if (!colCache.has(k)) {
          const p = api('catalog?' + new URLSearchParams({ level: '1', schema, table })).then(d => d.schemas?.[0]?.tables?.[0]);
          colCache.set(k, p);
          p.catch(() => colCache.delete(k));
        }
        return colCache.get(k);
      }

      async function loadWbCatalog() {
        const tree = byId('wb-cat-tree');
        const req = ++catTreeReq;
        const needle = byId('wb-cat-search').value.trim();
        try {
          const data = await api('catalog?' + new URLSearchParams({ level: '0', search: needle }));
          if (req !== catTreeReq) return;
          if (!needle) state.catalogTree = data.schemas || [];
          const schemas = data.schemas || [];
          if (!schemas.length) { emptyBox(tree, 'No objects', 'No matching tables.'); return; }
          const frag = document.createDocumentFragment();
          schemas.forEach((s, si) => {
            const det = el('details'); det.open = Boolean(needle) || si < 2;
            const sum = el('summary', null, 'cat-sum'); sum.append(el('span', s.name, 'mono'), el('span', String(s.tables.length), 'dim num'));
            det.append(sum);
            s.tables.forEach(t => {
              const sub = el('details');
              const row = el('summary', null, 'cat-tbl-row'); row.style.listStyle = 'none';
              const isV = String(t.type || '').toUpperCase() === 'VIEW';
              const b = el('button', t.name, 'cat-tbl-btn'); b.type = 'button';
              b.addEventListener('click', ev => {
                ev.preventDefault();
                byId('wb-textarea').value = `SELECT * FROM ${quoteIdent(s.name)}.${quoteIdent(t.name)} LIMIT 50;`;
                state.wbTabs[state.wbTabIdx].sql = byId('wb-textarea').value;
                saveWbTabs(); syncHighlight();
              });
              row.append(el('span', isV ? 'V' : 'T', 'cat-badge' + (isV ? ' v' : '')), b);
              sub.append(row);
              const colsWrap = el('div'); sub.append(colsWrap);
              sub.addEventListener('toggle', async () => {
                if (!sub.open || colsWrap.childNodes.length) return;
                try {
                  const detObj = await fetchCols(s.name, t.name);
                  (detObj?.columns || []).forEach(c => {
                    const cb = el('button', `${c.name}: ${c.type}`, 'cat-col'); cb.type = 'button';
                    cb.addEventListener('click', () => {
                      const ta = byId('wb-textarea'); ta.setRangeText(quoteIdent(c.name), ta.selectionStart, ta.selectionEnd, 'end');
                      state.wbTabs[state.wbTabIdx].sql = ta.value; saveWbTabs(); syncHighlight(); ta.focus();
                    });
                    colsWrap.append(cb);
                  });
                } catch (_) {}
              });
              det.append(sub);
            });
            frag.append(det);
          });
          tree.replaceChildren(frag);
        } catch (e) { if (req === catTreeReq) emptyBox(tree, 'Catalog error', e.message); }
      }

      function renderWbTabs() {
        byId('wb-tabs').replaceChildren(
          ...state.wbTabs.map((t, i) => {
            const b = el('button', null, 'wb-tab' + (i === state.wbTabIdx ? ' active' : '')); b.type = 'button';
            b.append(el('span', t.title));
            if (state.wbTabs.length > 1) {
              const x = el('span', 'x', 'wb-tab-x');
              x.addEventListener('click', ev => { ev.stopPropagation(); state.wbTabs.splice(i, 1); state.wbTabIdx = Math.min(state.wbTabIdx, state.wbTabs.length - 1); saveWbTabs(); renderWbTabs(); });
              b.append(x);
            }
            b.addEventListener('click', () => { state.wbTabs[state.wbTabIdx].sql = byId('wb-textarea').value; state.wbTabIdx = i; saveWbTabs(); renderWbTabs(); });
            return b;
          }),
          (() => {
            const add = el('button', '+', 'wb-tab'); add.type = 'button';
            add.addEventListener('click', () => { state.wbTabs[state.wbTabIdx].sql = byId('wb-textarea').value; state.wbTabs.push({ title: `query_${state.wbTabs.length + 1}.sql`, sql: '' }); state.wbTabIdx = state.wbTabs.length - 1; saveWbTabs(); renderWbTabs(); byId('wb-textarea').focus(); });
            return add;
          })()
        );
        byId('wb-textarea').value = state.wbTabs[state.wbTabIdx]?.sql || '';
        syncHighlight();
      }

      // DuckDB 2.0 + 1.x EXPLAIN parser helpers
      const opName = n => String(n?.operator_name || n?.type || n?.name || 'OPERATOR');
      const opTime = n => { const v = Number(n?.operator_timing ?? n?.timing ?? 0); return Number.isFinite(v) && v > 0 ? v : 0; };
      const opRows = n => {
        const raw = n?.operator_cardinality ?? n?.intermediate_rows ?? n?.rows_scanned ?? n?.extra_info?.['Estimated Cardinality'];
        if (raw == null || raw === '') return null;
        const v = Number(String(raw).replace(/[^0-9.\-]/g, ''));
        return Number.isFinite(v) ? v : null;
      };
      const opNote = n => {
        const ex = n?.extra_info || {};
        const p = ex.Table || ex.Function || ex.Condition || ex.Predicate || ex.Groups || ex['Order By'] || ex.Projections || '';
        return Array.isArray(p) ? p.slice(0, 4).join(', ') : String(p);
      };
      function extractRoots(plan) {
        if (!plan) return [];
        let roots = Array.isArray(plan) ? plan : (Array.isArray(plan.operator) ? plan.operator : (plan.operator && typeof plan.operator === 'object' ? [plan.operator] : [plan]));
        while (roots.length === 1 && Array.isArray(roots[0]?.children) && roots[0].children.length >= 1) {
          const nm = opName(roots[0]).toUpperCase();
          if (['RESULT_COLLECTOR', 'EXECUTE', 'EXPLAIN_ANALYZE', 'QUERY'].includes(nm)) roots = roots[0].children;
          else break;
        }
        return roots;
      }
      function flattenPlan(roots) {
        const out = [];
        const walk = (n, depth, parent) => {
          if (!n || typeof n !== 'object' || out.length >= 300) return;
          const idx = out.length; out.push({ node: n, depth, parent });
          (n.children || []).forEach(c => walk(c, depth + 1, idx));
        };
        roots.forEach(r => walk(r, 0, -1));
        return out;
      }

      function renderWbLower() {
        byId('wb-lower-tabs').querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.out === state.wbOut));
        byId('wb-fit-flow').hidden = state.wbOut !== 'flow';
        byId('wb-copy-tsv').hidden = state.wbOut !== 'results' || !state.wbQueryResult;
        byId('wb-export-csv').hidden = state.wbOut !== 'results' || !state.wbQueryResult;
        const body = byId('wb-lower-body');

        if (state.wbOut === 'results') {
          const r = state.wbQueryResult;
          const main = el('div', null, 'wb-lower-main flush');
          if (!r) { emptyBox(main, 'No query results yet', 'Click Run Query or press Cmd+Enter.'); body.replaceChildren(main); return; }
          let rows = r.rows.slice();
          if (state.wbSortCol >= 0) {
            const c = state.wbSortCol, asc = state.wbSortAsc ? 1 : -1;
            rows.sort((a, b) => a[c] == null ? 1 : (b[c] == null ? -1 : (typeof a[c] === 'number' && typeof b[c] === 'number' ? (a[c] - b[c]) * asc : String(a[c]).localeCompare(String(b[c])) * asc)));
          }
          const tbl = el('table', null, 'dt');
          const hr = tbl.createTHead().insertRow();
          r.columns.forEach((col, ci) => {
            const th = el('th', col.name + (state.wbSortCol === ci ? (state.wbSortAsc ? ' ^' : ' v') : ''), 'sortable');
            th.title = col.type;
            th.addEventListener('click', () => { if (state.wbSortCol === ci) state.wbSortAsc = !state.wbSortAsc; else { state.wbSortCol = ci; state.wbSortAsc = true; } renderWbLower(); });
            hr.append(th);
          });
          const tb = tbl.createTBody();
          rows.forEach(row => {
            const tr = tb.insertRow();
            row.forEach(v => {
              const td = tr.insertCell();
              if (v == null) td.append(el('span', 'NULL', 'null-val'));
              else { td.textContent = String(v); if (typeof v === 'number') td.className = 'num'; }
            });
          });
          main.append(tbl);
          body.replaceChildren(main);
          return;
        }

        if (state.wbOut === 'diff') {
          const grid = el('div', null, 'diff-grid');
          const d = state.wbDiff;
          if (!d) { emptyBox(grid, 'No format diff yet', 'Click Format or press Cmd+Shift+F.'); body.replaceChildren(grid); return; }
          const p1 = el('div'); p1.append(el('div', 'ArisooSQL source', 'kv-k'), el('pre', d.orig, 'sql-preview'));
          const p2 = el('div'); p2.append(el('div', 'Compiled DuckDB SQL', 'kv-k'), el('pre', d.compiled, 'sql-preview'));
          grid.append(p1, p2);
          body.replaceChildren(grid);
          return;
        }

        const res = state.wbExplainResult;
        if (state.wbOut === 'raw') {
          const main = el('div', null, 'wb-lower-main');
          main.append(el('pre', res ? JSON.stringify(res.plan || res, null, 2) : 'Click Explain or Analyze to inspect plan JSON.', 'sql-preview'));
          body.replaceChildren(main);
          return;
        }

        if (!res) {
          const main = el('div', null, 'wb-lower-main');
          emptyBox(main, 'No execution plan yet', 'Click Explain or Analyze above to visualize DuckDB operators.');
          body.replaceChildren(main);
          return;
        }
        const flat = flattenPlan(extractRoots(res.plan));
        if (!flat.length) {
          const main = el('div', null, 'wb-lower-main');
          main.append(el('pre', res.rawText || JSON.stringify(res, null, 2), 'sql-preview'));
          body.replaceChildren(main);
          return;
        }
        if (state.wbOpIdx >= flat.length) state.wbOpIdx = 0;
        const maxT = Math.max(0.000001, ...flat.map(r => opTime(r.node)));
        const sumT = Math.max(0.000001, flat.reduce((s, r) => s + opTime(r.node), 0));
        const peakRows = Math.max(1, ...flat.map(r => opRows(r.node) || 0));

        const main = el('div', null, 'wb-lower-main');
        const opCard = el('aside', null, 'op-insp glass');
        const op = flat[state.wbOpIdx];
        const t = opTime(op.node);
        const rowsN = opRows(op.node);
        const kv = el('div', null, 'kv-rows');
        [['Time', t > 0 ? (t * 1000).toFixed(2) + ' ms' : '-'], ['Share', t > 0 ? ((t / sumT) * 100).toFixed(1) + '%' : 'plan only'], ['Rows', rowsN != null ? fmtNum(rowsN) : '-'], ['Depth', String(op.depth)]].forEach(([k, v]) => {
          const r = el('div', null, 'kv-row'); r.append(el('span', k, 'kv-k'), el('span', v, 'kv-v mono')); kv.append(r);
        });
        opCard.replaceChildren(el('div', 'Operator: ' + opName(op.node), 'insp-name'), kv, el('pre', JSON.stringify(op.node.extra_info || {}, null, 2), 'sql-preview'));

        if (state.wbOut === 'tree') {
          flat.forEach((item, idx) => {
            const nm = opName(item.node), up = nm.toUpperCase();
            const cls = (up.includes('SCAN') || up.includes('DUCKDB_')) ? 'scan' : up.includes('JOIN') ? 'join' : (up.includes('GROUP') || up.includes('AGG')) ? 'agg' : up.includes('FILTER') ? 'filter' : '';
            const b = el('button', null, 'exp-row' + (idx === state.wbOpIdx ? ' sel' : '')); b.type = 'button';
            const left = el('div', null, 'exp-tree-cell');
            const ind = el('span'); ind.style.paddingLeft = (item.depth * 18) + 'px'; ind.style.display = 'inline-flex';
            if (item.depth > 0) ind.append(el('span', null, 'exp-elbow'));
            left.append(ind, el('span', nm, 'exp-op ' + cls), el('span', opNote(item.node), 'exp-note'));
            const rn = opRows(item.node), tm = opTime(item.node);
            const rCol = el('div', rn != null ? fmtCompact(rn) + ' rows' : '-', 'muted num'); rCol.style.textAlign = 'right'; rCol.style.fontSize = 'var(--text-sub)';
            const tc = el('div'); tc.style.display = 'flex'; tc.style.alignItems = 'center'; tc.style.gap = '8px'; tc.style.justifyContent = 'flex-end';
            const bar = el('div', null, 'exp-bar'); const fill = el('div', null, 'exp-fill' + (tm > 0 && tm === maxT ? ' hot' : ''));
            fill.style.width = (tm > 0 ? Math.max(5, Math.round((tm / maxT) * 100)) : 3) + '%'; bar.append(fill);
            tc.append(bar, el('span', tm > 0 ? (tm * 1000).toFixed(2) + ' ms' : '-', 'num'));
            b.append(left, rCol, tc);
            b.addEventListener('click', () => { state.wbOpIdx = idx; renderWbLower(); });
            main.append(b);
          });
        } else {
          const colW = 216, rowH = 44, gapY = 18, padX = 18, padY = 14, stepX = 104;
          const svgW = Math.max(660, ...flat.map(r => padX + r.depth * stepX + colW + 30));
          const svgH = padY * 2 + flat.length * (rowH + gapY);
          const svg = svgEl('svg', { width: svgW, height: svgH, class: 'wb-flow-svg', role: 'img', 'aria-label': 'Cost flow graph' });
          const coords = flat.map((r, i) => ({ x: padX + r.depth * stepX, y: padY + i * (rowH + gapY) }));
          flat.forEach((r, i) => {
            if (r.parent < 0) return;
            const p = coords[r.parent], c = coords[i], vx = p.x + 20;
            const hot = opTime(r.node) === maxT && maxT > 0.000001;
            const rn = opRows(r.node) || 0;
            const sw = (1.2 + (Math.log10(Math.max(10, rn)) / Math.log10(Math.max(100, peakRows))) * 2.2).toFixed(1);
            svg.append(svgEl('path', { d: `M ${vx} ${p.y + rowH} V ${c.y + rowH / 2} H ${c.x}`, fill: 'none', stroke: hot ? 'var(--conduit-hot)' : 'var(--conduit)', 'stroke-width': sw }));
            if (rn > 0) {
              const lt = svgEl('text', { x: (vx + c.x) / 2, y: c.y + rowH / 2 - 5, 'text-anchor': 'middle', class: 'r-meta r-halo' });
              lt.textContent = fmtCompact(rn); svg.append(lt);
            }
          });
          flat.forEach((r, i) => {
            const c = coords[i], tm = opTime(r.node), rn = opRows(r.node);
            const g = svgEl('g', { class: 'river-node' + (i === state.wbOpIdx ? ' selected' : ''), transform: `translate(${c.x} ${c.y})`, tabindex: 0, role: 'button' });
            g.append(svgEl('rect', { class: 'r-box', width: colW, height: rowH, rx: 10 }));
            const tt = svgEl('text', { class: 'r-title', x: 10, y: 19 }); tt.textContent = opName(r.node);
            const mm = svgEl('text', { class: 'r-meta', x: 10, y: 34 }); mm.textContent = `${tm > 0 ? (tm * 1000).toFixed(2) + ' ms · ' : ''}${rn != null ? fmtCompact(rn) + ' rows' : ''}`;
            g.append(tt, mm);
            g.addEventListener('click', () => { state.wbOpIdx = i; renderWbLower(); });
            svg.append(g);
          });
          main.append(svg);
          if (state.wbFlowFit) {
            requestAnimationFrame(() => {
              const vw = main.clientWidth || 720, vh = main.clientHeight || 420;
              const scale = Math.min(1.0, Math.max(0.28, Math.min((vw - 24) / svgW, (vh - 24) / svgH)));
              svg.style.transform = `scale(${scale.toFixed(3)})`;
            });
          }
        }
        body.replaceChildren(main, opCard);
      }

      async function runWbSQL() {
        const sql = byId('wb-textarea').value;
        byId('wb-receipt').textContent = 'Running...';
        byId('sql-completions').hidden = true;
        try {
          const res = await api('sql', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ sql, max_rows: Number(state.wbLimit) || 100 }) });
          state.wbQueryResult = res; state.wbSortCol = -1; state.wbOut = 'results';
          const eng = (state.health?.storage_engine || 'ducklake') + '/' + (state.health?.catalog_alias || 'lake');
          byId('wb-receipt').textContent = `${res.returnedRows} rows · ${fmtDur(res.elapsedMs)} · ${eng}${res.estimatedBytes ? ' · ' + fmtBytes(res.estimatedBytes) : ''}`;
          renderWbLower();
        } catch (e) { byId('wb-receipt').textContent = e.message; toast(e.message, true); }
      }
      async function runWbFormat(apply) {
        const sql = byId('wb-textarea').value;
        try {
          const res = await api('sql/compile', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ sql }) });
          const changed = String(res.sql || '').trim() !== sql.trim();
          state.wbDiff = { orig: sql, compiled: res.sql };
          state.wbOut = 'diff';
          byId('wb-receipt').textContent = changed ? 'Format diff ready.' : 'Already normalized.';
          if (apply && changed) { byId('wb-textarea').value = res.sql; state.wbTabs[state.wbTabIdx].sql = res.sql; saveWbTabs(); syncHighlight(); }
          renderWbLower();
        } catch (e) { toast(e.message, true); }
      }
      async function runWbExplain(analyze, outMode = 'tree') {
        const sql = byId('wb-textarea').value.trim() || 'SELECT table_schema, count(*) AS cnt FROM information_schema.tables GROUP BY 1';
        byId('wb-receipt').textContent = analyze ? 'Analyzing...' : 'Planning...';
        try {
          const res = await api('sql/explain', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ sql, analyze: Boolean(analyze) }) });
          state.wbExplainResult = res; state.wbOpIdx = 0; state.wbOut = outMode;
          byId('wb-receipt').textContent = `${analyze ? 'Analyzed' : 'Planned'} in ${fmtDur(res.elapsedMs)}`;
          renderWbLower();
        } catch (e) { byId('wb-receipt').textContent = e.message; toast(e.message, true); }
      }

      let compTimer;
      function suggestComp() {
        const ta = byId('wb-textarea'), pop = byId('sql-completions');
        const end = ta.selectionStart, before = ta.value.slice(0, end);
        const tok = (before.match(/[\w.]*$/) || [''])[0];
        if (tok.length < 2) { pop.hidden = true; return; }
        const tokL = tok.toLowerCase();
        const hits = state.catalogTree.flatMap(s => s.tables.filter(t => (s.name + '.' + t.name).toLowerCase().includes(tokL)).map(t => [s.name + '.' + t.name, `${quoteIdent(s.name)}.${quoteIdent(t.name)}`])).slice(0, 6);
        if (!hits.length) { pop.hidden = true; return; }
        pop.replaceChildren(...hits.map(([lbl, rep]) => {
          const b = el('button', lbl); b.type = 'button';
          b.addEventListener('click', () => { ta.setRangeText(rep, end - tok.length, end, 'end'); state.wbTabs[state.wbTabIdx].sql = ta.value; saveWbTabs(); syncHighlight(); pop.hidden = true; ta.focus(); });
          return b;
        }));
        pop.hidden = false;
      }

      byId('wb-textarea').addEventListener('input', () => { state.wbTabs[state.wbTabIdx].sql = byId('wb-textarea').value; saveWbTabs(); syncHighlight(); clearTimeout(compTimer); compTimer = setTimeout(suggestComp, 120); });
      byId('wb-textarea').addEventListener('scroll', () => { byId('wb-pre').scrollTop = byId('wb-textarea').scrollTop; byId('wb-pre').scrollLeft = byId('wb-textarea').scrollLeft; });
      byId('wb-textarea').addEventListener('keydown', e => {
        const cmd = e.metaKey || e.ctrlKey;
        if (e.key === 'Escape') { byId('sql-completions').hidden = true; return; }
        if (cmd && e.key === 'Enter') { e.preventDefault(); runWbSQL(); }
        else if (cmd && e.shiftKey && e.key.toLowerCase() === 'f') { e.preventDefault(); runWbFormat(true); }
        else if (cmd && e.key === '/') {
          e.preventDefault();
          const ta = byId('wb-textarea');
          const s = ta.value.lastIndexOf('\n', ta.selectionStart - 1) + 1;
          const eIdx = ta.value.indexOf('\n', ta.selectionEnd);
          const end = eIdx < 0 ? ta.value.length : eIdx;
          const lines = ta.value.slice(s, end).split('\n');
          const un = lines.every(l => /^\s*--/.test(l));
          ta.setRangeText(lines.map(l => un ? l.replace(/^(\s*)-- ?/, '$1') : '-- ' + l).join('\n'), s, end, 'select');
          state.wbTabs[state.wbTabIdx].sql = ta.value; saveWbTabs(); syncHighlight();
        }
      });
      byId('wb-cat-search').addEventListener('input', () => { clearTimeout(compTimer); compTimer = setTimeout(loadWbCatalog, 150); });
      byId('wb-cat-reload').addEventListener('click', () => { colCache.clear(); loadWbCatalog(); });
      byId('wb-run').addEventListener('click', runWbSQL);
      byId('wb-format').addEventListener('click', () => runWbFormat(false));
      byId('wb-explain').addEventListener('click', () => runWbExplain(false, 'tree'));
      byId('wb-analyze').addEventListener('click', () => runWbExplain(true, 'tree'));
      byId('wb-fit-flow').addEventListener('click', () => { state.wbFlowFit = !state.wbFlowFit; byId('wb-fit-flow').classList.toggle('active', state.wbFlowFit); renderWbLower(); });
      byId('wb-lower-tabs').querySelectorAll('button').forEach(b => b.addEventListener('click', () => { state.wbOut = b.dataset.out; renderWbLower(); }));
      byId('wb-copy-tsv').addEventListener('click', async () => {
        const r = state.wbQueryResult; if (!r) return;
        await navigator.clipboard.writeText([r.columns.map(c => c.name).join('\t'), ...r.rows.map(row => row.map(v => v == null ? '' : String(v)).join('\t'))].join('\n'));
        toast('Copied TSV');
      });
      byId('wb-export-csv').addEventListener('click', () => {
        const r = state.wbQueryResult; if (!r) return;
        const esc = v => '"' + String(v ?? '').replace(/"/g, '""') + '"';
        const url = URL.createObjectURL(new Blob([[r.columns.map(c => esc(c.name)).join(','), ...r.rows.map(row => row.map(esc).join(','))].join('\n')], { type: 'text/csv' }));
        const a = el('a'); a.href = url; a.download = 'arisoo-query.csv'; a.click(); URL.revokeObjectURL(url);
      });

      // 4. PIPELINES
      function renderPipelines() {
        const pools = [...new Set(state.jobs.map(j => j.pool).filter(Boolean))].sort();
        mountListbox(byId('pipe-pool-lb'), [{ value: '', label: 'All' }, ...pools.map(p => ({ value: p, label: p }))], state.pipePool, v => { state.pipePool = v; renderPipelines(); }, 'Pool');
        const q = (state.pipeSearch || '').toLowerCase();
        const byJob = new Map();
        state.runs.forEach(r => { if (!byJob.has(r.jobID)) byJob.set(r.jobID, []); byJob.get(r.jobID).push(r); });
        const list = state.jobs.filter(j => (!state.pipePool || j.pool === state.pipePool) && (!q || j.id.toLowerCase().includes(q)));
        const codeFor = st => st === 'succeeded' ? 'ok' : (st === 'failed' || st === 'timed_out') ? 'err' : st === 'running' ? 'run' : 'skip';

        if (!state.pipeSelJobId && list[0]) {
          state.pipeSelJobId = list[0].id;
          state.pipeSelRun = (byJob.get(list[0].id) || [])[0] || null;
        }
        const tbl = el('table', null, 'dt');
        const hr = tbl.createTHead().insertRow();
        ['Pipeline', 'Pool', 'Schedule', state.pipeMode === 'cells' ? 'Recent runs' : 'Duration trend', 'State', 'Action'].forEach(h => hr.append(el('th', h)));
        const tb = tbl.createTBody();
        const SLOTS = 14;
        list.forEach(j => {
          const hist = (byJob.get(j.id) || []).slice(0, SLOTS).reverse();
          const pad = Array(Math.max(0, SLOTS - hist.length)).fill(null).concat(hist);
          const tr = tb.insertRow(); tr.className = 'click' + (state.pipeSelJobId === j.id ? ' sel' : '');
          const strip = el('div'); strip.style.display = 'flex'; strip.style.gap = '4px'; strip.style.alignItems = state.pipeMode === 'bars' ? 'flex-end' : 'center'; strip.style.height = '18px';
          const maxD = Math.max(100, ...hist.map(r => Number(r.durationMs || 0)));
          pad.forEach(r => {
            const st = r ? codeFor(r.status) : 'skip';
            const btn = el('button', null, (state.pipeMode === 'cells' ? 'm-dot ' : 'm-bar ') + st); btn.type = 'button';
            if (state.pipeMode === 'bars') btn.style.height = r ? Math.max(4, Math.round(4 + (Math.sqrt(Math.max(0, Number(r.durationMs || 0))) / Math.sqrt(maxD)) * 14)) + 'px' : '3px';
            if (r) {
              btn.addEventListener('mouseenter', e => showTip(e, `${j.id} | ${shortClock(r.startedAt)} | ${r.status} | ${fmtDur(r.durationMs)}`));
              btn.addEventListener('mouseleave', hideTip);
              btn.addEventListener('click', e => { e.stopPropagation(); state.pipeSelJobId = j.id; state.pipeSelRun = r; renderPipelines(); });
            } else btn.disabled = true;
            strip.append(btn);
          });
          const tdS = tr.insertCell(); tdS.append(strip);
          const sw = el('button', null, 'sw' + (j.enabled !== false ? ' on' : '')); sw.type = 'button';
          sw.append(el('span', null, 'sw-track'), el('span', j.enabled !== false ? 'On' : 'Off'));
          sw.addEventListener('click', async e => {
            e.stopPropagation(); sw.disabled = true;
            try { const up = await api('jobs/' + encodeURIComponent(j.id) + '/toggle', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ enabled: j.enabled === false }) }); j.enabled = up.enabled; renderPipelines(); toast(j.id + (up.enabled ? ' enabled' : ' paused')); }
            catch (err) { toast(err.message, true); } finally { sw.disabled = false; }
          });
          const tdSw = tr.insertCell(); tdSw.append(sw);
          const trig = el('button', 'Trigger', 'btn capsule sm'); trig.type = 'button'; trig.disabled = j.enabled === false;
          trig.addEventListener('click', async e => {
            e.stopPropagation(); trig.disabled = true;
            try { const run = await api('jobs/' + encodeURIComponent(j.id) + '/trigger', { method: 'POST' }); toast(j.id + ': ' + run.status); loaders.pipelines(); }
            catch (err) { toast(err.message, true); } finally { trig.disabled = j.enabled === false; }
          });
          const tdA = tr.insertCell(); tdA.append(trig);
          tr.replaceChildren(el('td', j.id, 'mono'), el('td', j.pool || '-', 'muted'), el('td', j.schedule || 'manual', 'mono dim'), tdS, tdSw, tdA);
          tr.addEventListener('click', () => { state.pipeSelJobId = j.id; state.pipeSelRun = hist[hist.length - 1] || null; renderPipelines(); });
        });
        byId('pipe-matrix').replaceChildren(list.length ? tbl : el('div', 'No pipelines match.', 'empty-state'));

        const insp = byId('pipe-inspector');
        const job = state.jobs.find(j => j.id === state.pipeSelJobId);
        if (!job) { emptyBox(insp, 'Run Inspector', 'Click any pipeline row or matrix cell to inspect logs.'); return; }
        const run = state.pipeSelRun || (byJob.get(job.id) || [])[0] || null;
        const parts = [el('div', job.id, 'insp-name')];
        if (run) parts.push(stInline(run.status));
        const kv = el('div', null, 'kv-rows');
        [['Pool', job.pool || '-'], ['Schedule', job.schedule || 'manual'], ['Duration', run ? fmtDur(run.durationMs) : '-'], ['Started', run?.startedAt ? new Date(run.startedAt).toLocaleString() : '-'], ['Exit code', run?.exitCode == null ? '-' : String(run.exitCode)]].forEach(([k, v]) => {
          const r = el('div', null, 'kv-row'); r.append(el('span', k, 'kv-k'), el('span', v, 'kv-v mono')); kv.append(r);
        });
        parts.push(kv);
        if (run) {
          const seg = el('div', null, 'capsule-group glass');
          const pane = el('div');
          const drawSub = sub => {
            state.pipeInspTab = sub;
            seg.querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.sub === sub));
            if (sub === 'logs') {
              const txt = [run.summary, run.errorDetail, run.stdoutTail, run.stderrTail].filter(Boolean).join('\n\n') || '(no output captured)';
              pane.replaceChildren(el('pre', txt, 'log-lines'));
            } else if (sub === 'timeline') {
              const items = (byJob.get(job.id) || []).slice(0, 12);
              const starts = items.map(r => new Date(r.startedAt).getTime());
              const minT = Math.min(...starts), span = Math.max(1000, Math.max(...items.map((r, i) => r.finishedAt ? new Date(r.finishedAt).getTime() : starts[i] + Number(r.durationMs || 500))) - minT);
              const box = el('div');
              items.forEach((r, i) => {
                const row = el('div', null, 'gantt-row');
                const trk = el('div', null, 'gantt-track');
                const bar = el('div', null, 'gantt-bar ' + r.status);
                bar.style.left = (((starts[i] - minT) / span) * 100).toFixed(1) + '%';
                bar.style.width = Math.max(2, ((Number(r.durationMs || 500)) / span) * 100).toFixed(1) + '%';
                trk.append(bar);
                row.append(el('span', shortClock(r.startedAt), 'mono muted'), trk, el('span', fmtDur(r.durationMs), 'num dim'));
                box.append(row);
              });
              pane.replaceChildren(box);
            } else {
              pane.replaceChildren(el('pre', JSON.stringify(Object.assign({}, job, { secretEnvMap: Object.keys(job.secretEnvMap || {}) }), null, 2), 'sql-preview'));
            }
          };
          [['logs', 'Logs'], ['timeline', 'Timeline'], ['config', 'Config']].forEach(([k, lbl]) => {
            const b = el('button', lbl, 'cap-btn' + (state.pipeInspTab === k ? ' active' : '')); b.type = 'button'; b.dataset.sub = k;
            b.addEventListener('click', () => drawSub(k)); seg.append(b);
          });
          parts.push(seg, pane);
          drawSub(state.pipeInspTab);
        }
        const foot = el('div', null, 'insp-foot');
        const trigNow = el('button', run?.status === 'failed' ? 'Retry Run' : 'Trigger Now', 'btn prominent sm'); trigNow.type = 'button';
        trigNow.addEventListener('click', async () => {
          trigNow.disabled = true;
          try { const r = await api('jobs/' + encodeURIComponent(job.id) + '/trigger', { method: 'POST' }); toast(job.id + ': ' + r.status); loaders.pipelines(); }
          catch (e) { toast(e.message, true); } finally { trigNow.disabled = false; }
        });
        foot.append(trigNow); parts.push(foot);
        insp.replaceChildren(...parts);
      }
      byId('pipe-mode').querySelectorAll('button').forEach(b => b.addEventListener('click', () => { state.pipeMode = b.dataset.mode; byId('pipe-mode').querySelectorAll('button').forEach(x => x.classList.toggle('active', x === b)); renderPipelines(); }));
      byId('pipe-search').addEventListener('input', e => { state.pipeSearch = e.target.value; renderPipelines(); });
      byId('pipe-run-all').addEventListener('click', async e => {
        const b = e.currentTarget; b.disabled = true;
        try { const res = await api('jobs/run-all', { method: 'POST' }); toast('Completed ' + res.length + ' jobs'); loaders.pipelines(); }
        catch (err) { toast(err.message, true); } finally { b.disabled = false; }
      });

      // 5. MEMORY (Live Qdrant/Artesian via /api/memory)
      let memTimer;
      async function renderMemory() {
        const seq = ++state.memoryRenderSeq;
        const list = byId('mem-list');
        emptyBox(list, 'Loading memory...', 'Fetching context entries.');
        const params = new URLSearchParams({ q: state.memSearch, archived: String(state.memArchived) });
        let records = [];
        try { records = await api('memory?' + params); }
        catch (e) {
          if (seq !== state.memoryRenderSeq) return;
          if (e.status === 404 || e.status === 400) emptyBox(list, 'Memory store not configured', 'Attach a MemoryStoreProvider in your daemon config to browse context entries.');
          else emptyBox(list, 'Memory unavailable', e.message);
          return;
        }
        if (seq !== state.memoryRenderSeq) return;
        const nsCounts = new Map();
        records.forEach(r => { if (r.namespace) nsCounts.set(r.namespace, (nsCounts.get(r.namespace) || 0) + 1); });
        const nsLabel = ns => {
          const parts = String(ns).split('/').filter(Boolean);
          if (parts.length <= 2 || ns.length <= 24) return ns;
          return '.../' + parts.slice(-2).join('/');
        };
        const nsItems = [['', 'All namespaces', records.length], ...[...nsCounts.entries()].sort((a, b) => a[0].localeCompare(b[0])).map(([ns, cnt]) => [ns, nsLabel(ns), cnt])];
        byId('mem-ns-list').replaceChildren(...nsItems.map(([ns, lbl, cnt]) => {
          const b = el('button', null, 'side-item' + (state.memNs === ns ? ' active' : '')); b.type = 'button';
          if (ns) b.title = ns;
          b.append(el('span', lbl, ns ? 'mono' : ''), el('span', String(cnt), 'side-count'));
          b.addEventListener('click', () => { state.memNs = ns; renderMemory(); });
          return b;
        }));
        const shown = records.filter(r => !state.memNs || r.namespace === state.memNs || String(r.namespace).startsWith(state.memNs + '/'));
        byId('mem-count').textContent = `${shown.length} entr${shown.length === 1 ? 'y' : 'ies'}`;
        if (!shown.length) { emptyBox(list, 'No matching entries', 'Try a different namespace or search term.'); return; }
        list.replaceChildren(...shown.map(m => {
          const card = el('article', null, 'mem-card');
          const head = el('div', null, 'mem-head');
          head.append(el('span', m.title, 'mem-title'), el('span', m.namespace, 'dim mono'));
          card.append(head, el('p', m.content, 'mem-body'));
          const foot = el('div'); foot.style.display = 'flex'; foot.style.gap = '14px'; foot.style.alignItems = 'center';
          if (m.evidence_ref) {
            const ev = el('button', 'Evidence: ' + m.evidence_ref, 'mem-link'); ev.type = 'button';
            ev.addEventListener('click', () => {
              const id = String(m.evidence_ref).replace(/^doc:/, '').replaceAll("'", "''");
              openInWorkbench(`SELECT document_id, digest, kind FROM raw.docs__evidence WHERE document_id = '${id}';`, 'evidence.sql');
            });
            foot.append(ev);
          }
          if (!m.archived) {
            const save = async (archive, content) => {
              try {
                await api('memory/revise', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ id: m.id, revision: m.revision, archive, content }) });
                state.memConfirmId = null; toast(archive ? 'Archived' : 'Saved revision'); renderMemory();
              } catch (err) { toast(err.message, true); }
            };
            const rev = el('button', 'Revise', 'btn ghost sm flush'); rev.type = 'button';
            rev.addEventListener('click', () => {
              const f = el('form'); f.style.marginTop = '8px'; f.style.display = 'flex'; f.style.flexDirection = 'column'; f.style.gap = '8px';
              const ed = el('textarea', null, 'input'); ed.rows = 3; ed.value = m.content; ed.required = true;
              const btns = el('div', null, 'toolbar');
              const sub = el('button', 'Save', 'btn prominent sm'); sub.type = 'submit';
              const can = el('button', 'Cancel', 'btn sm'); can.type = 'button'; can.addEventListener('click', () => renderMemory());
              btns.append(sub, can); f.append(ed, btns); f.addEventListener('submit', e => { e.preventDefault(); save(false, ed.value); });
              rev.disabled = true; card.append(f); ed.focus();
            });
            const arch = el('button', 'Archive', 'btn ghost sm flush'); arch.type = 'button';
            arch.addEventListener('click', () => { state.memConfirmId = m.id; renderMemory(); });
            foot.append(rev, arch);
            card.append(foot);
            if (state.memConfirmId === m.id) {
              const cb = el('div', null, 'confirm-bar');
              cb.append(el('span', 'Archive this entry?'));
              const yes = el('button', 'Confirm', 'btn danger sm'); yes.type = 'button'; yes.addEventListener('click', () => save(true));
              const no = el('button', 'Cancel', 'btn sm'); no.type = 'button'; no.addEventListener('click', () => { state.memConfirmId = null; renderMemory(); });
              cb.append(yes, no); card.append(cb);
            }
          } else card.append(foot);
          return card;
        }));
      }
      byId('mem-search').addEventListener('input', e => { state.memSearch = e.target.value; clearTimeout(memTimer); memTimer = setTimeout(renderMemory, 160); });
      byId('mem-filter').querySelectorAll('button').forEach(b => b.addEventListener('click', () => { state.memArchived = b.dataset.arch === 'true'; byId('mem-filter').querySelectorAll('button').forEach(x => x.classList.toggle('active', x === b)); renderMemory(); }));

      // 6. SETTINGS (monotonic opsRenderSeq guard + Promise.allSettled)
      async function renderSettings() {
        const seq = ++state.opsRenderSeq;
        byId('set-nav').querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.sec === state.setSec));
        const body = byId('set-body'), acts = byId('set-actions');
        acts.replaceChildren();
        emptyBox(body, 'Loading...', 'Fetching live configuration.');

        if (state.setSec === 'tenants') {
          byId('set-heading').textContent = 'Tenants & Sources';
          const [tR, sR] = await Promise.allSettled([api('tenants'), api('sources')]);
          if (seq !== state.opsRenderSeq) return;
          const t = tR.status === 'fulfilled' ? tR.value : [];
          const s = sR.status === 'fulfilled' ? sR.value : [];
          const tbl = el('table', null, 'dt');
          const hr = tbl.createTHead().insertRow(); ['Scope / Source', 'Catalog / Kind', 'Access', 'Status'].forEach(h => hr.append(el('th', h)));
          const tb = tbl.createTBody();
          t.forEach(id => {
            const tr = tb.insertRow(); const tdS = tr.insertCell(); tdS.append(stInline(id === 'shared' ? 'ok' : 'active'));
            tr.replaceChildren(el('td', id, 'mono'), el('td', id === 'shared' ? 'ducklake / lake' : 'ducklake / lake_' + id, 'mono muted'), el('td', id === 'shared' ? 'Read-only shared' : 'Isolated R/W', 'muted'), tdS);
          });
          s.forEach(src => {
            const tr = tb.insertRow(); const tdS = tr.insertCell(); tdS.append(stInline('ok'));
            tr.replaceChildren(el('td', src.name, 'mono'), el('td', src.kind, 'mono muted'), el('td', src.readOnly ? 'Read-only federated' : 'Read/write', 'muted'), tdS);
          });
          body.replaceChildren(tbl);
        } else if (state.setSec === 'secrets') {
          byId('set-heading').textContent = 'Secrets (Keychain)';
          const add = el('button', '+ Add Secret', 'btn capsule prominent sm'); add.type = 'button'; add.addEventListener('click', () => openSecretDrawer('', ''));
          acts.append(add);
          const [secR, nsR] = await Promise.allSettled([api('secrets'), api('secrets/namespaces')]);
          if (seq !== state.opsRenderSeq) return;
          if (nsR.status === 'fulfilled' && Array.isArray(nsR.value) && nsR.value.length) state.secretNamespaces = nsR.value;
          if (secR.status === 'rejected') { emptyBox(body, 'Secrets unavailable', secR.reason?.message || 'Unable to read Keychain metadata.'); return; }
          state.secrets = secR.value || [];
          const tbl = el('table', null, 'dt');
          const hr = tbl.createTHead().insertRow(); ['Name', 'Namespace', 'Store', 'Action'].forEach(h => hr.append(el('th', h)));
          const tb = tbl.createTBody();
          state.secrets.forEach(s => {
            const sk = s.namespace + ':' + s.name;
            const tr = tb.insertRow();
            const tdA = tr.insertCell();
            const wrap = el('div', null, 'toolbar');
            const rot = el('button', 'Rotate', 'btn capsule sm'); rot.type = 'button'; rot.addEventListener('click', () => openSecretDrawer(s.name, s.namespace)); wrap.append(rot);
            if (state.secConfirmKey === sk) {
              const yes = el('button', 'Confirm', 'btn danger sm'); yes.type = 'button';
              yes.addEventListener('click', async () => { try { await api('secrets/delete', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: s.name, namespace: s.namespace }) }); state.secConfirmKey = null; renderSettings(); toast('Deleted ' + s.name); } catch (e) { toast(e.message, true); } });
              const no = el('button', 'Cancel', 'btn sm'); no.type = 'button'; no.addEventListener('click', () => { state.secConfirmKey = null; renderSettings(); });
              wrap.append(yes, no);
            } else {
              const del = el('button', 'Delete', 'btn danger sm'); del.type = 'button'; del.addEventListener('click', () => { state.secConfirmKey = sk; renderSettings(); }); wrap.append(del);
            }
            tdA.append(wrap);
            tr.replaceChildren(el('td', s.name, 'mono'), el('td', s.namespace, 'muted'), el('td', s.source || 'Keychain', 'muted'), tdA);
          });
          body.replaceChildren(state.secrets.length ? tbl : el('div', 'No secrets found.', 'empty-state'));
        } else if (state.setSec === 'vars') {
          byId('set-heading').textContent = 'Variables';
          const add = el('button', '+ Add Variable', 'btn capsule prominent sm'); add.type = 'button'; add.addEventListener('click', () => openVarDrawer(null)); acts.append(add);
          try {
            const vars = await api('variables');
            if (seq !== state.opsRenderSeq) return;
            state.variables = vars;
            const tbl = el('table', null, 'dt');
            const hr = tbl.createTHead().insertRow(); ['Key', 'Value', 'Description', 'Action'].forEach(h => hr.append(el('th', h)));
            const tb = tbl.createTBody();
            vars.forEach(v => {
              const tr = tb.insertRow(); const tdA = tr.insertCell(); const wrap = el('div', null, 'toolbar');
              const ed = el('button', 'Edit', 'btn capsule sm'); ed.type = 'button'; ed.addEventListener('click', () => openVarDrawer(v)); wrap.append(ed);
              if (state.varConfirmKey === v.key) {
                const yes = el('button', 'Confirm', 'btn danger sm'); yes.type = 'button';
                yes.addEventListener('click', async () => { try { await api('variables/delete', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ key: v.key }) }); state.varConfirmKey = null; renderSettings(); toast('Deleted ' + v.key); } catch (e) { toast(e.message, true); } });
                const no = el('button', 'Cancel', 'btn sm'); no.type = 'button'; no.addEventListener('click', () => { state.varConfirmKey = null; renderSettings(); });
                wrap.append(yes, no);
              } else {
                const del = el('button', 'Delete', 'btn danger sm'); del.type = 'button'; del.addEventListener('click', () => { state.varConfirmKey = v.key; renderSettings(); }); wrap.append(del);
              }
              tdA.append(wrap);
              tr.replaceChildren(el('td', v.key, 'mono'), el('td', v.value, 'mono'), el('td', v.description || '-', 'muted'), tdA);
            });
            body.replaceChildren(vars.length ? tbl : el('div', 'No variables stored.', 'empty-state'));
          } catch (e) { if (seq === state.opsRenderSeq) emptyBox(body, 'Variables unavailable', e.message); }
        } else if (state.setSec === 'xcom') {
          byId('set-heading').textContent = 'XCom Browser';
          try {
            const xcom = await api('xcom?limit=200');
            if (seq !== state.opsRenderSeq) return;
            state.xcom = xcom;
            const tbl = el('table', null, 'dt');
            const hr = tbl.createTHead().insertRow(); ['DAG', 'Task', 'Key', 'Value', 'Action'].forEach(h => hr.append(el('th', h)));
            const tb = tbl.createTBody();
            xcom.forEach(x => {
              const xk = `${x.dagID}:${x.runID}:${x.taskID}:${x.key}`;
              const tr = tb.insertRow(); const tdA = tr.insertCell();
              if (state.xcomConfirmKey === xk) {
                const w = el('div', null, 'toolbar');
                const yes = el('button', 'Confirm', 'btn danger sm'); yes.type = 'button';
                yes.addEventListener('click', async () => { try { await api('xcom/delete', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ dagID: x.dagID, runID: x.runID, taskID: x.taskID, key: x.key }) }); state.xcomConfirmKey = null; renderSettings(); } catch (e) { toast(e.message, true); } });
                const no = el('button', 'Cancel', 'btn sm'); no.type = 'button'; no.addEventListener('click', () => { state.xcomConfirmKey = null; renderSettings(); });
                w.append(yes, no); tdA.append(w);
              } else {
                const del = el('button', 'Delete', 'btn danger sm'); del.type = 'button'; del.addEventListener('click', () => { state.xcomConfirmKey = xk; renderSettings(); }); tdA.append(del);
              }
              tr.replaceChildren(el('td', x.dagID, 'muted'), el('td', x.taskID, 'mono'), el('td', x.key, 'mono'), el('td', JSON.stringify(x.value), 'mono'), tdA);
            });
            body.replaceChildren(xcom.length ? tbl : el('div', 'No XCom payloads yet.', 'empty-state'));
          } catch (e) { if (seq === state.opsRenderSeq) emptyBox(body, 'XCom unavailable', e.message); }
        } else {
          byId('set-heading').textContent = 'Maintenance & Health';
          const maint = el('button', 'Run Maintenance', 'btn capsule sm'); maint.type = 'button';
          maint.addEventListener('click', async () => { maint.disabled = true; try { const r = await api('ops/maintenance', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ deleteThreshold: 0.25, expireDays: 2 }) }); toast('Maintenance done'); openDrawer('Maintenance Receipt', el('pre', JSON.stringify(r, null, 2), 'sql-preview')); } catch (e) { toast(e.message, true); } finally { maint.disabled = false; } });
          const vac = el('button', 'Catalog Vacuum', 'btn capsule prominent sm'); vac.type = 'button';
          vac.addEventListener('click', async () => { vac.disabled = true; try { const r = await api('ops/vacuum', { method: 'POST' }); toast('Vacuum done'); openDrawer('Vacuum Receipt', el('pre', JSON.stringify(r, null, 2), 'sql-preview')); } catch (e) { toast(e.message, true); } finally { vac.disabled = false; } });
          acts.append(maint, vac);
          const [iR, rR] = await Promise.allSettled([api('system'), api('runs?limit=60')]);
          if (seq !== state.opsRenderSeq) return;
          if (iR.status === 'rejected') { emptyBox(body, 'System unavailable', iR.reason?.message || 'Error'); return; }
          const info = iR.value, runs = rR.status === 'fulfilled' ? rR.value : [];
          const tbl = el('table', null, 'dt');
          const hr = tbl.createTHead().insertRow(); ['Pool', 'Active', 'Utilization'].forEach(h => hr.append(el('th', h)));
          const tb = tbl.createTBody();
          Object.keys(info.pools || {}).sort().forEach(p => {
            const cap = Math.max(1, Number(info.pools[p]) || 1);
            const act = runs.filter(r => r.pool === p && r.status === 'running').length;
            const tr = tb.insertRow(); const m = el('div', null, 'meter'); const f = el('div', null, 'meter-fill'); f.style.width = Math.min(100, Math.round((act / cap) * 100)) + '%'; m.append(f);
            const tdM = tr.insertCell(); tdM.append(m); tr.replaceChildren(el('td', p, 'mono'), el('td', `${act} / ${cap}`, 'num muted'), tdM);
          });
          body.replaceChildren(tbl);
        }
      }

      function openSecretDrawer(presetName, presetNS) {
        const list = state.secretNamespaces.length ? state.secretNamespaces : ['arisoo'];
        const chosen = presetNS && list.includes(presetNS) ? presetNS : list[0];
        const f = el('form'); f.style.display = 'flex'; f.style.flexDirection = 'column'; f.style.gap = '12px';
        const nL = el('label', 'Secret name', 'field'); const nm = el('input', null, 'input'); nm.required = true; nm.value = presetName; nL.append(nm);
        const nsL = el('div', null, 'field'); nsL.append(el('span', 'Namespace')); const nsH = el('div'); const lb = mountListbox(nsH, list.map(n => ({ value: n, label: n })), chosen, () => {}); nsL.append(nsH);
        const vL = el('label', 'Value (write-only)', 'field'); const val = el('input', null, 'input'); val.type = 'password'; val.required = true; vL.append(val);
        const sub = el('button', 'Save to Keychain', 'btn prominent sm'); sub.type = 'submit';
        f.append(nL, nsL, vL, sub);
        f.addEventListener('submit', async e => {
          e.preventDefault();
          try { await api('secrets', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: nm.value.trim(), value: val.value, namespace: lb.getValue() }) }); closeDrawer(); toast('Saved ' + nm.value.trim()); renderSettings(); }
          catch (err) { toast(err.message, true); }
        });
        openDrawer(presetName ? 'Rotate ' + presetName : 'Add Secret', f);
      }

      function openVarDrawer(existing) {
        const f = el('form'); f.style.display = 'flex'; f.style.flexDirection = 'column'; f.style.gap = '12px';
        const kL = el('label', 'Key', 'field'); const k = el('input', null, 'input'); k.required = true; k.value = existing?.key || ''; kL.append(k);
        const vL = el('label', 'Value', 'field'); const v = el('textarea', null, 'input mono'); v.rows = 3; v.value = existing?.value || ''; vL.append(v);
        const dL = el('label', 'Description', 'field'); const d = el('input', null, 'input'); d.value = existing?.description || ''; dL.append(d);
        const sub = el('button', 'Save Variable', 'btn prominent sm'); sub.type = 'submit';
        f.append(kL, vL, dL, sub);
        f.addEventListener('submit', async e => {
          e.preventDefault();
          try { await api('variables', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ key: k.value.trim(), value: v.value, description: d.value || null }) }); closeDrawer(); toast('Saved ' + k.value.trim()); renderSettings(); }
          catch (err) { toast(err.message, true); }
        });
        openDrawer(existing ? 'Edit Variable' : 'Add Variable', f);
      }

      byId('set-nav').querySelectorAll('button').forEach(b => b.addEventListener('click', () => { state.setSec = b.dataset.sec; renderSettings(); }));

      // Command Palette
      function buildCmd(q) {
        const n = (q || '').toLowerCase().trim();
        const all = [
          ['Home', 'Space', () => switchSpace('home')],
          ['Assets', 'Space', () => switchSpace('assets')],
          ['Workbench', 'Space', () => switchSpace('workbench')],
          ['Pipelines', 'Space', () => switchSpace('pipelines')],
          ['Memory', 'Space', () => switchSpace('memory')],
          ['Settings', 'Space', () => switchSpace('settings')],
          ['Toggle Light / Dark', 'Action', () => byId('theme-toggle').click()],
          ...(state.graph.nodes || []).slice(0, 50).map(x => { const id = typeof x === 'string' ? x : x.id; return [id, 'Asset', () => { state.assetDomain = x.schema || (id.includes('.') ? id.split('.')[0] : 'all'); state.assetSelected = id; state.assetSub = 'graph'; switchSpace('assets'); }]; }),
          ...state.semantic.slice(0, 30).map(m => [m.id, 'Metric', () => { state.assetSub = 'semantic'; state.assetSelected = m.id; switchSpace('assets'); }]),
          ...state.jobs.slice(0, 40).map(j => [j.id, 'Pipeline', () => { state.pipeSelJobId = j.id; switchSpace('pipelines'); }]),
        ];
        return all.filter(([l, m]) => !n || String(l).toLowerCase().includes(n) || String(m).toLowerCase().includes(n)).slice(0, 16);
      }
      function renderCmd() {
        byId('cmd-list').replaceChildren(...state.cmdItems.map(([l, m, go], i) => {
          const b = el('button', null, 'cmd-opt' + (i === state.cmdIdx ? ' active' : '')); b.type = 'button';
          b.append(el('span', l, 'mono'), el('span', m, 'dim'));
          b.addEventListener('click', () => { byId('cmd-bg').hidden = true; go(); });
          return b;
        }));
      }
      function openCmd() { byId('cmd-bg').hidden = false; byId('cmd-input').value = ''; state.cmdItems = buildCmd(''); state.cmdIdx = 0; renderCmd(); byId('cmd-input').focus(); }
      byId('cmd-open').addEventListener('click', openCmd);
      byId('cmd-bg').addEventListener('click', e => { if (e.target === byId('cmd-bg')) byId('cmd-bg').hidden = true; });
      byId('cmd-input').addEventListener('input', e => { state.cmdItems = buildCmd(e.target.value); state.cmdIdx = 0; renderCmd(); });
      byId('cmd-input').addEventListener('keydown', e => {
        if (e.key === 'ArrowDown') { e.preventDefault(); state.cmdIdx = Math.min(state.cmdItems.length - 1, state.cmdIdx + 1); renderCmd(); }
        else if (e.key === 'ArrowUp') { e.preventDefault(); state.cmdIdx = Math.max(0, state.cmdIdx - 1); renderCmd(); }
        else if (e.key === 'Enter' && state.cmdItems[state.cmdIdx]) { e.preventDefault(); const go = state.cmdItems[state.cmdIdx][2]; byId('cmd-bg').hidden = true; go(); }
        else if (e.key === 'Escape') byId('cmd-bg').hidden = true;
      });
      window.addEventListener('keydown', e => {
        if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') { e.preventDefault(); byId('cmd-bg').hidden ? openCmd() : (byId('cmd-bg').hidden = true); return; }
        if (e.key === 'Escape') { byId('cmd-bg').hidden = true; closeDrawer(); return; }
        const tag = (e.target?.tagName || '').toLowerCase();
        if (['input', 'textarea'].includes(tag) || e.metaKey || e.ctrlKey || e.altKey) return;
        const order = ['home', 'assets', 'workbench', 'pipelines', 'memory', 'settings'];
        const n = Number(e.key);
        if (/^[1-6]$/.test(e.key) && order[n - 1]) switchSpace(order[n - 1]);
      });

      // Space Loaders (Promise.allSettled + monotonic sequence guards)
      const loaders = {
        async home() {
          const [hR, fR, rR, jR, gR] = await Promise.allSettled([api('health'), api('freshness'), api('runs?limit=240'), api('jobs'), api('lineage')]);
          if (hR.status === 'fulfilled') state.health = hR.value;
          if (fR.status === 'fulfilled') state.freshness = fR.value;
          if (rR.status === 'fulfilled') state.runs = rR.value;
          if (jR.status === 'fulfilled') state.jobs = jR.value;
          if (gR.status === 'fulfilled') state.graph = gR.value || { nodes: [], edges: [] };
          renderHome(); updateRailDots();
        },
        async assets() {
          const seq = ++state.assetsRenderSeq;
          const [gR, fR, mR, aR, sR] = await Promise.allSettled([api('lineage'), api('freshness'), api('models'), api('audits'), api('semantic')]);
          if (seq !== state.assetsRenderSeq) return;
          if (gR.status === 'fulfilled') state.graph = gR.value || { nodes: [], edges: [] };
          if (fR.status === 'fulfilled') state.freshness = fR.value;
          if (mR.status === 'fulfilled') state.models = mR.value;
          if (aR.status === 'fulfilled') state.audits = aR.value;
          if (sR.status === 'fulfilled' && Array.isArray(sR.value)) state.semantic = sR.value;
          renderAssets(); updateRailDots();
        },
        async workbench() {
          loadWbCatalog();
          renderWbTabs();
          if (!state.wbExplainResult && state.wbOut === 'tree') await runWbExplain(true, 'tree');
          else renderWbLower();
        },
        async pipelines() {
          const [jR, rR] = await Promise.allSettled([api('jobs'), api('runs?limit=400')]);
          if (jR.status === 'fulfilled') state.jobs = jR.value;
          if (rR.status === 'fulfilled') state.runs = rR.value;
          renderPipelines(); updateRailDots();
        },
        memory() { renderMemory(); },
        settings() { renderSettings(); },
      };

      // Boot & URL query params for deterministic captures
      const params = new URLSearchParams(location.search);
      const qTheme = params.get('theme');
      if (qTheme === 'dark' || qTheme === 'light') state.themeMode = qTheme;
      applyTheme();
      if (params.get('assetDomain')) state.assetDomain = params.get('assetDomain');
      if (params.get('assetSub')) state.assetSub = params.get('assetSub');
      if (params.get('wbOut')) state.wbOut = params.get('wbOut');
      if (params.get('setSec')) state.setSec = params.get('setSec');
      const initial = params.get('tab') || 'home';
      switchSpace(initial);
    })();
    """#
}
