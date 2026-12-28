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
      const SQL_RESERVED = new Set([
        'ALL','ANALYSE','ANALYZE','AND','ANY','ARRAY','AS','ASC','ASYMMETRIC','BOTH','CASE','CAST',
        'CHECK','COLLATE','COLUMN','CONSTRAINT','CREATE','CROSS','DEFAULT','DEFERRABLE','DESC',
        'DISTINCT','DO','ELSE','END','EXCEPT','FALSE','FETCH','FOR','FOREIGN','FROM','FULL','GRANT',
        'GROUP','HAVING','ILIKE','IN','INITIALLY','INNER','INTERSECT','INTO','IS','JOIN','LATERAL',
        'LEADING','LEFT','LIKE','LIMIT','NATURAL','NOT','NULL','OFFSET','ON','ONLY','OR','ORDER',
        'OUTER','OVER','PIVOT','PLACING','PRIMARY','QUALIFY','REFERENCES','RETURNING','RIGHT',
        'SELECT','SESSION_USER','SOME','SYMMETRIC','TABLE','THEN','TO','TRAILING','TRUE','UNION',
        'UNIQUE','UNPIVOT','USER','USING','VARIADIC','WHEN','WHERE','WINDOW','WITH','EXCLUDE','REPLACE','WITHOUT'
      ]);
      const formatSqlIdent = v => {
        const s = String(v ?? '');
        if (/^[a-zA-Z_][a-zA-Z0-9_]*$/.test(s) && !SQL_RESERVED.has(s.toUpperCase())) return s;
        return '"' + s.replaceAll('"', '""') + '"';
      };
      const formatQualifiedIdent = (schema, table) =>
        schema ? `${formatSqlIdent(schema)}.${formatSqlIdent(table)}` : formatSqlIdent(table);
      const quoteIdent = formatSqlIdent;
      async function copyText(text, label = 'Copied') {
        const s = String(text ?? '');
        try {
          if (navigator.clipboard && navigator.clipboard.writeText) {
            await navigator.clipboard.writeText(s);
            toast(label);
            return true;
          }
        } catch (_) {}
        try {
          const ta = el('textarea');
          ta.value = s;
          ta.style.position = 'fixed';
          ta.style.left = '-9999px';
          document.body.append(ta);
          ta.select();
          document.execCommand('copy');
          ta.remove();
          toast(label);
          return true;
        } catch (_) {
          toast('Copy failed', true);
          return false;
        }
      }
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
        if (!t) return;
        const hide = () => { clearTimeout(toast._t); t.hidden = true; };
        const txt = el('span', String(msg ?? ''), 'toast-msg');
        const close = el('button', '×', 'toast-x');
        close.type = 'button';
        close.setAttribute('aria-label', 'Dismiss notification');
        close.addEventListener('click', e => { e.stopPropagation(); hide(); });
        t.onclick = hide;
        t.replaceChildren(txt, close);
        t.className = 'toast glass-strong' + (isErr ? ' err' : '');
        t.hidden = false;
        clearTimeout(toast._t);
        toast._t = setTimeout(hide, isErr ? 7000 : 3200);
      };
      const evidenceQuery = rawRef => {
        const esc = String(rawRef || '').replace(/^doc:/, '').trim().replaceAll("'", "''");
        return `SELECT doc_id, doc_title, corpus, source_uri, sha256, ingest_status, _loaded_at FROM raw.docs__evidence WHERE doc_id = '${esc}' OR sha256 = '${esc}' LIMIT 25;`;
      };
      const pickJsonReadable = obj => {
        if (!obj || typeof obj !== 'object') return '';
        const keys = ['title', 'name', 'summary', 'label', 'text', 'value', 'content', 'message', 'fact', 'note', 'description'];
        for (const k of keys) {
          const v = obj[k];
          if (typeof v === 'string' && v.trim() && !/^[a-f0-9-]{24,}$/i.test(v.trim())) return v.trim();
          if (v && typeof v === 'object') { const nested = pickJsonReadable(v); if (nested) return nested; }
        }
        const skip = new Set(['key', 'user_id', 'id', 'node_id', 'scope', 'thread', 'namespace', 'collection']);
        for (const [k, v] of Object.entries(obj)) {
          if (skip.has(k)) continue;
          if (typeof v === 'string' && v.trim().length > 3 && !/^[a-f0-9-]{24,}$/i.test(v.trim())) return v.trim();
          if (v && typeof v === 'object') { const nested = pickJsonReadable(v); if (nested) return nested; }
        }
        return '';
      };
      const cleanDisplayTitle = (raw, fallback = 'Untitled') => {
        let s = String(raw || '').trim();
        while (s.startsWith('#')) s = s.slice(1).trim();
        s = s.replace(/^\[\d{4}-\d{2}-\d{2}[^\]]*\]\s*(?:Summary:\s*)?/i, '').trim();
        s = s.replace(/^(?:ps\s+(?:aux|-ef)\b|kworker\/\S+|root\s+\d+\s+[\d.]+\s+[\d.]+\s+)/i, '').trim();
        if (s.startsWith('---') && s.endsWith('---') && s.length > 6) s = s.slice(3, -3).trim();
        if (/^[\[{]/.test(s) && /"\w+"\s*:/.test(s)) {
          try {
            const parsed = JSON.parse(s);
            const extracted = pickJsonReadable(parsed);
            s = extracted || '';
          } catch (_) {
            const m = s.match(/"(?:title|name|summary|label|text|value|content)"\s*:\s*"([^"\\]{2,})"/i);
            s = m ? m[1].trim() : '';
          }
        }
        if (/^\{"?key"?\s*:/.test(s) || /^[a-f0-9]{20,}$/i.test(s)) s = '';
        if (!s.replace(/[-—=*\s{}[\]":,]/g, '')) return fallback;
        return s.length > 96 ? s.slice(0, 95) + '…' : s;
      };
      const cleanDisplayText = (raw, maxLen = 200) => {
        let s = String(raw || '').trim();
        if (!s) return '';
        if (/^[\[{]/.test(s) && /"\w+"\s*:/.test(s)) {
          try {
            s = pickJsonReadable(JSON.parse(s)) || '';
          } catch (_) {
            const m = s.match(/"(?:title|name|summary|label|text|value|content|fact|message)"\s*:\s*"([^"\\]{2,})"/i);
            s = m ? m[1].trim() : '';
          }
        }
        if (/^\{"?key"?\s*:/.test(s) || /^\{[^}]*"user_id"\s*:/.test(s)) s = '';
        s = s.replace(/\{"key":\{[^}]*\}[^}]*\}/g, '').trim();
        return s.length > maxLen ? s.slice(0, maxLen - 1) + '…' : s;
      };
      const runElapsedLabel = r => {
        if (!r) return 'no runs';
        const ts = r.status === 'running' ? (r.startedAt || r.finishedAt) : (r.finishedAt || r.startedAt);
        if (!ts) return r.status || '-';
        if (r.status === 'running') {
          const secs = Math.max(0, Math.floor((Date.now() - new Date(ts).getTime()) / 1000));
          return 'running ' + fmtDur(secs * 1000);
        }
        return relTime(ts);
      };
      const emptyBox = (target, title, text, retryFn) => {
        if (!target) return;
        const box = el('div', null, 'empty-state');
        box.append(el('h3', title), el('p', text));
        if (typeof retryFn === 'function') {
          const btn = el('button', 'Retry', 'btn capsule prominent sm');
          btn.type = 'button';
          btn.addEventListener('click', retryFn);
          box.append(btn);
        }
        target.replaceChildren(box);
      };

      const desktopMQ = window.matchMedia ? window.matchMedia('(min-width: 1024px)') : { matches: true };
      const tabletPlusMQ = window.matchMedia ? window.matchMedia('(min-width: 768px)') : { matches: true };
      const isCompact = () => !desktopMQ.matches;
      const isMobile = () => !tabletPlusMQ.matches;
      const isStandalone = () => Boolean((window.matchMedia && window.matchMedia('(display-mode: standalone)').matches) || window.navigator.standalone);
      const isIOS = () => /iPad|iPhone|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);

      const SPACE_TITLES = {
        home: 'Home',
        assets: 'Assets',
        workbench: 'Workbench',
        pipelines: 'Pipelines',
        memory: 'Memory',
        settings: 'Settings',
        'plugin-openbot': 'OpenBot',
        'plugin-host': 'Host & Ports',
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

      // Custom accessible listbox (zero native dropdowns, single global click listener)
      let activeListbox = null;
      document.addEventListener('click', e => {
        if (activeListbox && !activeListbox.wrap.contains(e.target)) activeListbox.close();
      });
      function mountListbox(host, options, value, onChange, prefix = '', opts = {}) {
        let open = false;
        const safe = options.length ? options : [{ value: '', label: 'None' }];
        let cur = value;
        let query = '';
        const searchable = Boolean(opts.searchable);
        const allowCustom = Boolean(opts.allowCustom);
        const filtered = () => {
          const q = query.trim().toLowerCase();
          const list = q ? safe.filter(o => String(o.label || '').toLowerCase().includes(q) || String(o.value || '').toLowerCase().includes(q)) : safe.slice();
          if (allowCustom && q && !list.some(o => String(o.value).toLowerCase() === q)) {
            list.push({ value: query.trim(), label: `Use "${query.trim()}"`, _custom: true });
          }
          return list;
        };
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
        const menu = el('div', null, 'lb-menu');
        menu.setAttribute('role', 'listbox');
        menu.hidden = true;
        const listHost = searchable ? el('div', null, 'lb-menu-scroll') : menu;
        const searchIn = searchable ? el('input', null, 'lb-search-input') : null;
        if (searchIn) {
          searchIn.type = 'search';
          searchIn.placeholder = opts.searchPlaceholder || 'Search…';
          searchIn.setAttribute('aria-label', opts.searchPlaceholder || 'Search options');
          const sw = el('div', null, 'lb-search-wrap');
          sw.append(searchIn);
          menu.append(sw, listHost);
          searchIn.addEventListener('click', ev => ev.stopPropagation());
          searchIn.addEventListener('input', () => { query = searchIn.value; fIdx = 0; draw(); });
          searchIn.addEventListener('keydown', e => {
            const list = filtered();
            if (e.key === 'ArrowDown') { e.preventDefault(); if (list.length) { fIdx = (fIdx + 1) % list.length; draw(); } }
            else if (e.key === 'ArrowUp') { e.preventDefault(); if (list.length) { fIdx = (fIdx - 1 + list.length) % list.length; draw(); } }
            else if (e.key === 'Enter' && list[fIdx]) { e.preventDefault(); cur = list[fIdx].value; close(); sync(); onChange(cur); }
            else if (e.key === 'Escape') { e.preventDefault(); close(); btn.focus(); }
          });
        }
        const sync = () => {
          const c = safe.find(o => o.value === cur);
          const text = c ? c.label : (cur || safe[0]?.label || 'None');
          lbl.textContent = (prefix ? prefix + ': ' : '') + text;
        };
        const close = () => {
          open = false; menu.hidden = true; btn.setAttribute('aria-expanded', 'false');
          menu.classList.remove('align-right'); menu.style.transform = '';
          query = ''; if (searchIn) searchIn.value = '';
          if (activeListbox && activeListbox.wrap === wrap) activeListbox = null;
        };
        const placeMenu = () => {
          menu.classList.remove('align-right');
          menu.style.transform = '';
          const vw = window.innerWidth || document.documentElement.clientWidth || 390;
          const r = menu.getBoundingClientRect();
          if (r.right > vw - 12) {
            menu.classList.add('align-right');
            const r2 = menu.getBoundingClientRect();
            if (r2.left < 12) {
              menu.classList.remove('align-right');
              const shift = Math.max(12 - r.left, (vw - 12) - r.right);
              menu.style.transform = `translateX(${Math.round(shift)}px)`;
            }
          } else if (r.left < 12) {
            menu.style.transform = `translateX(${Math.round(12 - r.left)}px)`;
          }
        };
        const entry = { wrap, close };
        const draw = () => {
          const list = filtered();
          if (!list.length) {
            listHost.replaceChildren(el('div', 'No matches', 'lb-empty'));
            return;
          }
          listHost.replaceChildren(...list.map((o, i) => {
            const b = el('button', o.label, 'lb-opt' + (i === fIdx ? ' focused' : ''));
            b.type = 'button';
            b.setAttribute('role', 'option');
            b.setAttribute('aria-selected', String(o.value === cur));
            b.addEventListener('click', ev => { ev.stopPropagation(); cur = o.value; close(); sync(); onChange(cur); });
            return b;
          }));
        };
        btn.addEventListener('click', e => {
          e.stopPropagation();
          if (open) { close(); return; }
          if (activeListbox) activeListbox.close();
          open = true; menu.hidden = false; btn.setAttribute('aria-expanded', 'true');
          activeListbox = entry;
          fIdx = Math.max(0, filtered().findIndex(o => o.value === cur)); draw(); placeMenu();
          if (searchIn) setTimeout(() => searchIn.focus(), 10);
        });
        btn.addEventListener('keydown', e => {
          const list = filtered();
          if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
            e.preventDefault();
            if (!open) {
              if (activeListbox) activeListbox.close();
              open = true; menu.hidden = false; btn.setAttribute('aria-expanded', 'true');
              activeListbox = entry;
            }
            if (list.length) fIdx = (fIdx + (e.key === 'ArrowDown' ? 1 : -1) + list.length) % list.length;
            draw(); placeMenu();
          } else if (e.key === 'Enter' && open && list[fIdx]) {
            e.preventDefault(); cur = list[fIdx].value; close(); sync(); onChange(cur);
          } else if (e.key === 'Escape' && open) { e.preventDefault(); close(); }
        });
        sync();
        wrap.append(btn, menu);
        host.replaceChildren(wrap);
        return { getValue: () => cur, setValue: v => { cur = v; sync(); } };
      }

      // Shared touch pinch-zoom & single-pointer pan helper
      function attachPinchPan(wrap, getState, apply, limits, opts = {}) {
        if (!wrap) return;
        const pointers = new Map();
        let dragStart = null;
        let pinchStart = null;
        let lastTap = { t: 0, x: 0, y: 0 };
        const isIgnoredTarget = t => Boolean(
          t.closest?.('button, a, input, select, textarea, [role="button"], .mem-graph-topbar, .mem-graph-nav, .mg-insights-strip, .graph-hud, .mem-edge-filters, .mem-node, .river-node')
        );
        const distance = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);
        const midpoint = (a, b) => ({ x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 });
        const clampZoom = z => Math.min(limits.max, Math.max(limits.min, z));

        wrap.addEventListener('pointerdown', e => {
          if (isIgnoredTarget(e.target)) return;
          if (e.pointerType === 'mouse' && e.button !== 0) return;
          try { wrap.setPointerCapture(e.pointerId); } catch (_) {}
          pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });

          if (pointers.size === 1) {
            const s = getState();
            dragStart = { x: e.clientX - s.pan.x, y: e.clientY - s.pan.y };
            pinchStart = null;
            wrap.classList.add('panning');
          } else if (pointers.size === 2) {
            const [p1, p2] = [...pointers.values()];
            const rect = wrap.getBoundingClientRect();
            const mid = midpoint(p1, p2);
            const s = getState();
            pinchStart = {
              dist: Math.max(10, distance(p1, p2)),
              zoom: s.zoom,
              worldX: (mid.x - rect.left - s.pan.x) / s.zoom,
              worldY: (mid.y - rect.top - s.pan.y) / s.zoom,
            };
            dragStart = null;
          }
        });

        wrap.addEventListener('pointermove', e => {
          if (!pointers.has(e.pointerId)) return;
          pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
          if (pointers.size === 2 && pinchStart) {
            const [p1, p2] = [...pointers.values()];
            const rect = wrap.getBoundingClientRect();
            const mid = midpoint(p1, p2);
            const nextZoom = clampZoom(pinchStart.zoom * (distance(p1, p2) / pinchStart.dist));
            apply(nextZoom, {
              x: (mid.x - rect.left) - pinchStart.worldX * nextZoom,
              y: (mid.y - rect.top) - pinchStart.worldY * nextZoom,
            });
          } else if (pointers.size === 1 && dragStart) {
            const s = getState();
            apply(s.zoom, { x: e.clientX - dragStart.x, y: e.clientY - dragStart.y });
          }
        });

        const endPointer = e => {
          if (!pointers.has(e.pointerId)) return;
          pointers.delete(e.pointerId);
          if (e.pointerType === 'touch' && pointers.size === 0 && dragStart && opts.onFit) {
            const now = Date.now();
            if (now - lastTap.t < 300 && Math.hypot(e.clientX - lastTap.x, e.clientY - lastTap.y) < 24) {
              opts.onFit();
              lastTap = { t: 0, x: 0, y: 0 };
            } else {
              lastTap = { t: now, x: e.clientX, y: e.clientY };
            }
          }
          if (pointers.size === 1) {
            const [rem] = [...pointers.values()];
            const s = getState();
            dragStart = { x: rem.x - s.pan.x, y: rem.y - s.pan.y };
            pinchStart = null;
          } else if (pointers.size === 0) {
            dragStart = null;
            pinchStart = null;
            wrap.classList.remove('panning');
          }
        };
        wrap.addEventListener('pointerup', endPointer);
        wrap.addEventListener('pointercancel', endPointer);

        wrap.addEventListener('dblclick', e => {
          if (isIgnoredTarget(e.target) || !opts.onFit) return;
          opts.onFit();
        });

        wrap.addEventListener('wheel', e => {
          if (!(e.metaKey || e.ctrlKey)) return;
          e.preventDefault();
          const rect = wrap.getBoundingClientRect();
          const s = getState();
          const factor = e.deltaY < 0 ? 1.12 : 0.89;
          const nextZoom = clampZoom(s.zoom * factor);
          const worldX = (e.clientX - rect.left - s.pan.x) / s.zoom;
          const worldY = (e.clientY - rect.top - s.pan.y) / s.zoom;
          apply(nextZoom, {
            x: (e.clientX - rect.left) - worldX * nextZoom,
            y: (e.clientY - rect.top) - worldY * nextZoom,
          });
        }, { passive: false });
      }

      // App State
      const state = {
        space: 'home',
        navHistory: [],
        themeMode: localStorage.getItem('arisoo-theme') || 'auto',
        swReg: null,
        swStatus: ('serviceWorker' in navigator) ? 'Installing' : 'Unavailable',
        swWaiting: null,
        installPrompt: null,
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
        wbCatalog: '',
        wbCatalogs: [],
        wbLimit: '100',
        wbOut: 'tree',
        wbOpIdx: 0,
        wbFlowFit: false,
        wbQueryResult: null,
        wbQueryError: null,
        wbQueryErrorStatus: null,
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
        pipeRunAllConfirm: false,
        pipeLiveLog: null,
        pipeLivePollId: null,
        pipeElapsedId: null,
        pipePendingJobs: new Set(),
        pipeDetailJobId: null,
        pipeDetailData: null,
        pipeDetailLoading: false,
        pipeDetailPollId: null,
        lvOpen: false,
        lvRestoreFocus: null,
        lvRun: null,
        lvJobId: '',
        lvStream: 'all',
        lvSearch: '',
        lvWrap: true,
        lvAutoScroll: true,
        lvMatchIdx: 0,
        lvMatchCount: 0,
        lvPollId: null,
        lvElapsedId: null,
        memView: 'graph',
        memProviders: [],
        memProviderId: '',
        memActiveCaps: null,
        memState: 'active',
        memCol: '',
        memNs: '',
        memTag: '',
        memKind: '',
        memSort: 'recent',
        memSearch: '',
        memOffset: 0,
        memLimit: 40,
        memTotal: 0,
        memHasMore: false,
        memUnlocked: true,
        memUnlockedViaToken: false,
        memDefaultOpen: false,
        memLockedCols: [],
        memSupportsLinkAndRetract: true,
        memFacets: null,
        memItems: [],
        memSelectedId: null,
        memSelectedDetail: null,
        memConfirmId: null,
        memGraph: { nodes: [], edges: [], totalMemories: 0 },
        memGraphFocus: null,
        memEgoHops: 1,
        memReaderHistory: [],
        showDiagHarnesses: false,
        wikiHistory: [],
        memGraphSource: 'memory',
        memGraphMode: 'type',
        memGraphLoading: false,
        memRAGMode: 'hybrid',
        memCommOpen: false,
        memCommunities: null,
        obsSidebarSrc: 'memory',
        memGraphZoom: 1,
        memGraphPan: { x: 0, y: 0 },
        wikiEnabled: true,
        wikiUnlocked: true,
        wikiPages: [],
        wikiSearch: '',
        wikiSelectedPath: '',
        wikiPageData: null,
        wikiGraph: null,
        wikiLint: null,
        wikiLintOpen: false,
        graphifySummary: null,
        plugins: [],
        pluginsLoaded: false,
        obInstances: [],
        obSelectedInstance: 'all',
        obView: 'routines',
        obSearch: '',
        obActiveOnly: false,
        obStatusFilter: 'all',
        obAgentFilter: '',
        obAgents: [],
        obRoutines: [],
        obThreads: [],
        obSelectedThreadDetail: null,
        obSelectedRunDetail: null,
        obThreadLoading: false,
        obRunDetailLoading: false,
        obOverview: null,
        obRuns: [],
        obRunsFilter: { routineID: '', agentID: '' },
        obExpandedRunId: null,
        obMcp: null,
        obUsage: null,
        obUsageDays: 30,
        obAgentInstructions: null,
        obPending: null,
        obDelivery: null,
        obSelectedId: null,
        obLoading: false,
        obError: null,
        obRenderSeq: 0,
        connectors: [],
        connExpanded: new Map(),
        connAgents: new Map(),
        connRoutines: new Map(),
        memFacetsCache: new Map(),
        memSseLastRefresh: 0,
        memSseTimer: null,
        memSseConnectTimer: null,
        memGraphAutoClustered: false,
        memEdgeTypes: { relation: true, supersedes: true, evidence: true, shared_tag: false, clusters: false },
        memTelemetry: null,
        memTimelineFilter: 'all',
        memTimelineClock: 'created_at',
        wiMode: 'list',
        wiProvider: '',
        wiStatus: '',
        wiQuery: '',
        wiData: null,
        wiDAG: null,
        wiSelected: null,
        wiIncludeMemories: false,
        wiCursor: null,
        memSse: null,
        memSseStatus: 'idle',
        memSseFingerprint: '',
        memLang: 'en',
        memTransCache: new Map(),
        memTransLoading: new Set(),
        memTransOffline: new Set(),
        obCatalogCache: new Map(),
        obMcpTestResults: new Map(),
        obThreadShowActs: false,
        obThreadFullscreen: false,
        obPendingData: null,
        obPendingPollId: null,
        obPendingAgentKey: '',
        obPromptSelections: new Map(),
        obOptimisticMsgs: [],
        pipeLogAutoFollow: true,
        okfSelectedTier: '',
        okfTierNodes: [],
        okfTierLoading: false,
        telEventFilter: 'all',
        wiStateFilter: 'active',
        wiNamespace: '',
        wiDragKey: null,
        memTransMeta: new Map(),
        memSelectedEvent: null,
        routeSyncing: false,
        memPhysicsPaused: false,
        memGraphModified: false,
        memCanvasState: null,
        memoryRenderSeq: 0,
        compIdx: -1,
        compHits: [],
        setSec: 'tenants',
        opsRenderSeq: 0,
        secConfirmKey: null,
        secNamespace: '',
        secSearch: '',
        secRevealed: new Map(),
        secTickId: null,
        unlockHint: null,
        mcpProfiles: [],
        varConfirmKey: null,
        xcomConfirmKey: null,
        cmdItems: [],
        cmdIdx: 0,
      };

      // Theme sync (System / Light / Dark + theme-color meta tags)
      const darkMedia = window.matchMedia ? window.matchMedia('(prefers-color-scheme: dark)') : null;
      function syncThemeColorMeta(isDark) {
        const lightHex = '#F6F6F8';
        const darkHex = '#0F1014';
        const metas = Array.from(document.querySelectorAll('meta[name="theme-color"]'));
        if (state.themeMode === 'auto') {
          let foundLight = false, foundDark = false;
          metas.forEach(m => {
            if (m.id === 'theme-color-override') { m.remove(); return; }
            const media = m.getAttribute('media') || '';
            if (media.includes('light')) { m.setAttribute('content', lightHex); foundLight = true; }
            if (media.includes('dark')) { m.setAttribute('content', darkHex); foundDark = true; }
          });
          if (!foundLight && !foundDark && metas[0]) metas[0].setAttribute('content', isDark ? darkHex : lightHex);
        } else {
          const hex = isDark ? darkHex : lightHex;
          let override = byId('theme-color-override');
          if (!override) {
            override = document.createElement('meta');
            override.id = 'theme-color-override';
            override.setAttribute('name', 'theme-color');
            document.head.append(override);
          }
          override.setAttribute('content', hex);
          metas.forEach(m => { if (m.id !== 'theme-color-override') m.setAttribute('content', hex); });
        }
      }
      function applyTheme() {
        const isDark = state.themeMode === 'dark' || (state.themeMode === 'auto' && darkMedia?.matches);
        if (state.themeMode === 'dark') document.documentElement.setAttribute('data-theme', 'dark');
        else if (state.themeMode === 'light') document.documentElement.setAttribute('data-theme', 'light');
        else if (darkMedia?.matches) document.documentElement.setAttribute('data-theme', 'dark');
        else document.documentElement.removeAttribute('data-theme');
        byId('theme-toggle')?.setAttribute('data-tip', isDark ? 'Light theme' : 'Dark theme');
        document.documentElement.style.colorScheme = isDark ? 'dark' : 'light';
        syncThemeColorMeta(Boolean(isDark));
        localStorage.setItem('arisoo-theme', state.themeMode);
      }
      function setThemeMode(mode) {
        state.themeMode = ['auto', 'light', 'dark'].includes(mode) ? mode : 'auto';
        applyTheme();
        if (state.space === 'settings' && state.setSec === 'appearance') renderSettings();
        if (state.space === 'memory' && state.memView === 'graph' && typeof drawMemCanvas === 'function') drawMemCanvas();
      }
      if (darkMedia && darkMedia.addEventListener) {
        darkMedia.addEventListener('change', () => { if (state.themeMode === 'auto') applyTheme(); });
      }
      byId('theme-toggle')?.addEventListener('click', () => {
        const isDarkNow = document.documentElement.getAttribute('data-theme') === 'dark';
        setThemeMode(isDarkNow ? 'light' : 'dark');
      });

      // Reusable Slide-Up Sheet Controller (drag-to-dismiss, focus trap, Escape, live DOM slot borrowing)
      let sheetState = null;
      const focusableSelector = 'button:not([disabled]), [href], input:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])';

      function closeSheet(immediate = false) {
        const bg = byId('sheet-bg');
        const panel = byId('sheet-panel');
        if (!bg || !panel || !sheetState) return;
        const cur = sheetState;
        sheetState = null;
        bg.classList.remove('open');
        panel.classList.remove('dragging');
        panel.style.transform = '';
        if (cur.ariaExpandedEl) cur.ariaExpandedEl.setAttribute('aria-expanded', 'false');

        const finish = () => {
          bg.hidden = true;
          panel.classList.remove('expanded');
          if (cur.borrowedNode && cur.returnMarker && cur.returnMarker.parentNode) {
            cur.borrowedNode.classList.remove('in-sheet');
            if (cur.wasHidden) cur.borrowedNode.hidden = true;
            cur.returnMarker.parentNode.insertBefore(cur.borrowedNode, cur.returnMarker);
            cur.returnMarker.remove();
          }
          byId('sheet-body')?.replaceChildren();
          if (cur.onClose) cur.onClose();
          if (cur.restoreFocus && typeof cur.restoreFocus.focus === 'function') {
            try { cur.restoreFocus.focus(); } catch (_) {}
          }
        };
        if (immediate) finish();
        else {
          clearTimeout(closeSheet._t);
          closeSheet._t = setTimeout(finish, 220);
        }
      }

      function openSheet(title, contentNode, opts = {}) {
        const bg = byId('sheet-bg');
        const panel = byId('sheet-panel');
        const body = byId('sheet-body');
        if (!bg || !panel || !body) return;
        clearTimeout(closeSheet._t);
        if (sheetState) closeSheet(true);

        let returnMarker = null;
        let borrowedNode = null;
        let wasHidden = false;
        if (opts.borrow && contentNode && contentNode.parentNode) {
          borrowedNode = contentNode;
          wasHidden = contentNode.hidden;
          returnMarker = document.createComment('sheet-slot');
          contentNode.parentNode.insertBefore(returnMarker, contentNode);
          contentNode.classList.add('in-sheet');
          contentNode.hidden = false;
        }
        sheetState = {
          borrowedNode,
          returnMarker,
          wasHidden,
          onClose: opts.onClose || null,
          restoreFocus: opts.restoreFocus || document.activeElement,
          ariaExpandedEl: opts.ariaExpandedEl || null,
          kind: opts.kind || 'generic',
        };
        if (opts.ariaExpandedEl) opts.ariaExpandedEl.setAttribute('aria-expanded', 'true');
        byId('sheet-title').textContent = title || 'Details';
        body.replaceChildren(contentNode);
        bg.hidden = false;
        panel.style.transform = '';
        requestAnimationFrame(() => {
          bg.classList.add('open');
          const closeBtn = byId('sheet-close');
          const firstFocus = body.querySelector('input:not([disabled]), textarea:not([disabled])');
          if (opts.focusInput && firstFocus) firstFocus.focus();
          else if (closeBtn) closeBtn.focus();
        });
      }

      byId('sheet-close')?.addEventListener('click', () => closeSheet());
      byId('sheet-bg')?.addEventListener('click', e => {
        if (e.target === byId('sheet-bg')) closeSheet();
      });

      // Drag-to-dismiss AND drag-to-expand gesture on BOTH #sheet-handle-wrap AND .sheet-head (pointer + touch fallback for iOS Safari)
      (() => {
        const panel = byId('sheet-panel');
        const handleWrap = byId('sheet-handle-wrap') || byId('sheet-handle');
        const head = panel?.querySelector('.sheet-head');
        const targets = [handleWrap, head].filter(Boolean);
        if (!panel || !targets.length) return;
        let drag = null;
        let activeSource = null;

        const isInteractive = t => Boolean(t?.closest?.('button, a, input, select, textarea'));
        const begin = (clientY, isTouch) => {
          if (!sheetState) return false;
          drag = {
            startY: clientY,
            lastY: clientY,
            startT: performance.now(),
            dy: 0,
            wasExpanded: panel.classList.contains('expanded'),
            isTouch,
          };
          panel.classList.add('dragging');
          return true;
        };
        const move = clientY => {
          if (!drag) return;
          drag.lastY = clientY;
          const rawDy = clientY - drag.startY;
          drag.dy = rawDy;
          if (rawDy >= 0) {
            panel.style.transform = `translateY(${rawDy}px)`;
          } else {
            // Subtle rubber-band pull upward
            const resist = -Math.min(80, Math.abs(rawDy) * 0.45);
            panel.style.transform = `translateY(${resist}px)`;
          }
        };
        const finish = () => {
          if (!drag) return;
          const d = drag;
          drag = null;
          activeSource = null;
          const elapsed = Math.max(1, performance.now() - d.startT);
          const vy = d.dy / elapsed;
          panel.classList.remove('dragging');
          if (d.dy > 90 || vy > 0.5) {
            if (d.wasExpanded && d.dy < 220 && vy < 0.85) {
              panel.classList.remove('expanded');
              panel.style.transform = '';
            } else {
              panel.classList.remove('expanded');
              closeSheet();
            }
          } else if (d.dy < -40 || vy < -0.45) {
            panel.classList.add('expanded');
            panel.style.transform = '';
          } else {
            panel.style.transform = '';
          }
        };

        targets.forEach(node => {
          node.addEventListener('pointerdown', e => {
            if (e.pointerType === 'touch') return; // handled by touch events for iOS Safari reliability
            if (e.pointerType === 'mouse' && e.button !== 0) return;
            if (node === head && isInteractive(e.target)) return;
            if (!begin(e.clientY, false)) return;
            activeSource = 'pointer';
            try { node.setPointerCapture(e.pointerId); } catch (_) {}
          });
          node.addEventListener('pointermove', e => {
            if (activeSource !== 'pointer' || !drag) return;
            move(e.clientY);
          });
          node.addEventListener('pointerup', () => { if (activeSource === 'pointer') finish(); });
          node.addEventListener('pointercancel', () => { if (activeSource === 'pointer') finish(); });

          node.addEventListener('touchstart', e => {
            if (e.touches.length !== 1) return;
            if (node === head && isInteractive(e.target)) return;
            if (!begin(e.touches[0].clientY, true)) return;
            activeSource = 'touch';
          }, { passive: true });
          node.addEventListener('touchmove', e => {
            if (activeSource !== 'touch' || !drag || e.touches.length !== 1) return;
            e.preventDefault();
            move(e.touches[0].clientY);
          }, { passive: false });
          node.addEventListener('touchend', () => { if (activeSource === 'touch') finish(); });
          node.addEventListener('touchcancel', () => { if (activeSource === 'touch') finish(); });
        });
      })();

      // Focus trap inside #log-viewer-bg & #sheet-panel
      document.addEventListener('keydown', e => {
        if (e.key !== 'Tab') return;
        const container = state.lvOpen ? byId('log-viewer-bg')?.querySelector('.log-viewer-pane') : (sheetState ? byId('sheet-panel') : null);
        if (!container) return;
        const focusables = [...container.querySelectorAll(focusableSelector)].filter(n => n.offsetParent !== null);
        if (!focusables.length) return;
        const first = focusables[0];
        const last = focusables[focusables.length - 1];
        if (e.shiftKey && document.activeElement === first) { e.preventDefault(); last.focus(); }
        else if (!e.shiftKey && document.activeElement === last) { e.preventDefault(); first.focus(); }
      });

      // Keep sheets resilient across breakpoint transitions
      if (desktopMQ.addEventListener) {
        desktopMQ.addEventListener('change', () => {
          if (desktopMQ.matches && sheetState) closeSheet(true);
        });
      }
      if (tabletPlusMQ.addEventListener) {
        tabletPlusMQ.addEventListener('change', () => {
          if (tabletPlusMQ.matches && sheetState?.kind === 'more') closeSheet(true);
          if (tabletPlusMQ.matches && sheetState?.kind === 'set-nav') closeSheet(true);
          // Re-render table/card views when crossing 768px
          if (state.space === 'home') renderHome();
          else if (state.space === 'pipelines') renderPipelines();
          else if (state.space === 'settings') renderSettings();
        });
      }

      // Drawer (secondary forms & receipts)
      function openDrawer(title, bodyNode) {
        byId('drawer-title').textContent = title;
        byId('drawer-body').replaceChildren(bodyNode);
        byId('drawer-bg').hidden = false;
      }
      function closeDrawer() { byId('drawer-bg').hidden = true; }
      byId('drawer-close')?.addEventListener('click', closeDrawer);
      byId('drawer-bg')?.addEventListener('click', e => { if (e.target === byId('drawer-bg')) closeDrawer(); });

      // Tooltip
      const tip = byId('tooltip');
      const showTip = (e, txt) => {
        if (!tip || isMobile()) return;
        tip.textContent = txt;
        tip.hidden = false;
        tip.style.left = Math.min(window.innerWidth - 300, e.clientX + 12) + 'px';
        tip.style.top = Math.min(window.innerHeight - 44, e.clientY + 14) + 'px';
      };
      const hideTip = () => { if (tip) tip.hidden = true; };

      // Navigation & Bottom Tab Bar Sync
      const tabEls = Array.from(document.querySelectorAll('[role="tab"]'));
      const bottomBtns = Array.from(document.querySelectorAll('.btab-btn'));
      function activeConfiguredRuns() {
        const jobIDs = new Set(state.jobs.map(j => j.id));
        return jobIDs.size ? state.runs.filter(r => jobIDs.has(r.jobID)) : state.runs;
      }

      function latestRunsByJob(runs) {
        const latest = new Map();
        for (const r of runs) {
          const prev = latest.get(r.jobID);
          if (!prev || String(r.startedAt || '') > String(prev.startedAt || '')) {
            latest.set(r.jobID, r);
          }
        }
        return latest;
      }

      function updateRailDots() {
        const stale = state.freshness.filter(f => f.isStale).length;
        const latest = latestRunsByJob(activeConfiguredRuns());
        const failed = [...latest.values()].filter(r => r.status === 'failed' || r.status === 'timed_out').length;
        const assetsTab = byId('tab-assets');
        if (stale > 0) assetsTab?.setAttribute('data-dot', 'warn'); else assetsTab?.removeAttribute('data-dot');
        const pipeTab = byId('tab-pipelines');
        if (failed > 0) pipeTab?.setAttribute('data-dot', 'err'); else pipeTab?.removeAttribute('data-dot');

        const bAssetsDot = byId('btab-assets-dot');
        if (bAssetsDot) {
          bAssetsDot.hidden = stale <= 0;
          bAssetsDot.className = stale > 0 ? 'btab-dot warn' : 'btab-dot';
        }
        const bPipeDot = byId('btab-pipe-dot');
        if (bPipeDot) {
          bPipeDot.hidden = failed <= 0;
          bPipeDot.className = failed > 0 ? 'btab-dot err' : 'btab-dot';
        }
      }

      function renderSkeletonCards(target, count = 3) {
        if (!target) return;
        const cards = [];
        for (let i = 0; i < count; i++) {
          const c = el('div', null, 'skel-card');
          c.setAttribute('aria-busy', 'true');
          c.append(el('div', null, 'skel-line lg'));
          if (i === 0) {
            const g = el('div', null, 'skel-grid');
            for (let j = 0; j < 4; j++) g.append(el('div', null, 'skel-box'));
            c.append(g);
          } else {
            c.append(el('div', null, 'skel-line md'), el('div', null, 'skel-line sm'));
          }
          cards.push(c);
        }
        target.replaceChildren(...cards);
      }

      function syncBackBtn() {
        const btn = byId('mobile-back-btn');
        if (!btn) return;
        const top = state.navHistory.length ? state.navHistory[state.navHistory.length - 1] : null;
        btn.hidden = !top;
        if (top) {
          const raw = String(top.label || 'Back').trim();
          const label = raw.length > 14 ? 'Back' : raw;
          btn.textContent = '← ' + label;
          btn.title = 'Back to ' + raw;
        }
      }
      function pushNav(label, restoreFn) {
        state.navHistory.push({ label: String(label || 'Back'), restore: restoreFn });
        if (state.navHistory.length > 24) state.navHistory.shift();
        syncBackBtn();
      }
      function popNav() {
        const top = state.navHistory.pop();
        syncBackBtn();
        if (top && typeof top.restore === 'function') top.restore();
      }
      byId('mobile-back-btn')?.addEventListener('click', popNav);

      function syncMobileNav(id) {
        const titleEl = byId('mobile-page-title');
        if (titleEl) titleEl.textContent = SPACE_TITLES[id] || 'Arisoo';
        syncBackBtn();
        bottomBtns.forEach(b => {
          const sp = b.dataset.space;
          const on = sp === id || (sp === 'more' && (id === 'memory' || id === 'settings' || id.startsWith('plugin-')));
          b.classList.toggle('active', on);
          if (on) b.setAttribute('aria-current', 'page');
          else b.removeAttribute('aria-current');
        });
      }

      // URL Hash Routing (Airflow 3.4.1 pattern: survives Cmd+R reload & back/forward)
      function buildHashRoute() {
        const enc = s => encodeURIComponent(String(s || ''));
        switch (state.space) {
          case 'home': return '#/home';
          case 'assets': return state.assetSelected ? `#/assets/${enc(state.assetSelected)}` : '#/assets';
          case 'workbench': return '#/workbench';
          case 'pipelines': return state.pipeDetailJobId ? `#/pipelines/${enc(state.pipeDetailJobId)}` : '#/pipelines';
          case 'memory': return `#/memory/${enc(state.memView || 'graph')}`;
          case 'plugin-openbot': {
            const tab = state.obView || 'routines';
            const sel = state.obSelectedId ? `/${enc(state.obSelectedId)}` : '';
            return `#/openbot/${enc(tab)}${sel}`;
          }
          case 'plugin-host': {
            return `#/host/${enc(state.hostView || 'services')}`;
          }
          case 'settings': return `#/settings/${enc(state.setSec || 'tenants')}`;
          default: return '#/home';
        }
      }
      function syncHashRoute(replace = false) {
        if (state.routeSyncing) return;
        const target = buildHashRoute();
        if (window.location.hash === target) return;
        try {
          if (replace && history.replaceState) history.replaceState(null, '', target);
          else window.location.hash = target;
        } catch (_) {}
      }
      function parseHashRoute(rawHash) {
        const h = String(rawHash || '').replace(/^#\/?/, '').trim();
        if (!h) return null;
        const segs = h.split('/').filter(Boolean).map(s => {
          try { return decodeURIComponent(s); } catch (_) { return s; }
        });
        const root = segs[0];
        if (root === 'home') return { space: 'home' };
        if (root === 'assets') return { space: 'assets', entity: segs.slice(1).join('/') || null };
        if (root === 'workbench') return { space: 'workbench' };
        if (root === 'pipelines') return { space: 'pipelines', entity: segs.slice(1).join('/') || null };
        if (root === 'memory') return { space: 'memory', tab: segs[1] || 'graph' };
        if (root === 'openbot') return { space: 'plugin-openbot', tab: segs[1] || 'routines', entity: segs.slice(2).join('/') || null };
        if (root === 'host') return { space: 'plugin-host', tab: segs[1] || 'services' };
        if (root === 'settings') return { space: 'settings', tab: segs[1] || 'tenants' };
        return null;
      }
      function applyHashRoute(rawHash, isInitial = false) {
        const parsed = parseHashRoute(rawHash);
        if (!parsed) return false;
        state.routeSyncing = true;
        try {
          if (parsed.space === 'assets') {
            if (parsed.entity) {
              state.assetSelected = parsed.entity;
              if (parsed.entity.includes('.')) state.assetDomain = parsed.entity.split('.')[0];
            }
            switchSpace('assets');
          } else if (parsed.space === 'pipelines') {
            if (parsed.entity) {
              state.pipeDetailJobId = parsed.entity;
              state.pipeSelJobId = parsed.entity;
              switchSpace('pipelines');
              openPipelineDetail(parsed.entity, true);
            } else {
              if (state.pipeDetailJobId) closePipelineDetail(true);
              switchSpace('pipelines');
            }
          } else if (parsed.space === 'memory') {
            const validTabs = ['graph', 'wiki', 'telemetry', 'dreams', 'timeline', 'okf', 'work-items', 'list'];
            state.memView = validTabs.includes(parsed.tab) ? parsed.tab : 'graph';
            switchSpace('memory');
          } else if (parsed.space === 'plugin-openbot') {
            const validOb = ['overview', 'routines', 'threads', 'agents', 'mcp', 'usage'];
            state.obView = validOb.includes(parsed.tab) ? parsed.tab : 'routines';
            state.obSelectedId = parsed.entity || null;
            switchSpace('plugin-openbot');
            if (parsed.entity && parsed.entity.startsWith('thread:')) {
              const parts = parsed.entity.split(':');
              if (parts.length >= 3) openOpenBotThread(parts[1], parts.slice(2).join(':'), 'Threads');
            }
          } else if (parsed.space === 'plugin-host') {
            const validHost = ['services', 'ports', 'cron', 'drift'];
            state.hostView = validHost.includes(parsed.tab) ? parsed.tab : 'services';
            switchSpace('plugin-host');
          } else if (parsed.space === 'settings') {
            state.setSec = parsed.tab || 'tenants';
            switchSpace('settings');
          } else {
            switchSpace(parsed.space);
          }
        } finally {
          state.routeSyncing = false;
        }
        if (isInitial) syncHashRoute(true);
        return true;
      }

      function switchSpace(id, load = true) {
        if (!byId('space-' + id)) return;
        if (id !== state.space) {
          state.navHistory = [];
          syncBackBtn();
        }
        if (id !== 'pipelines') stopPipeLiveTimers();
        if (id !== 'plugin-openbot') {
          if (typeof obStopPendingPoll === 'function') obStopPendingPoll();
          if (typeof obStopDeliveryPoll === 'function') obStopDeliveryPoll();
          if (typeof setObThreadFullscreen === 'function' && state.obThreadFullscreen) setObThreadFullscreen(false);
        }
        if (id !== 'memory') {
          if (typeof stopMemStream === 'function') stopMemStream();
          if (typeof stopMemSim === 'function') stopMemSim();
          const memInsp = byId('mem-inspector');
          if (memInsp && state.memView !== 'graph' && state.memView !== 'list') memInsp.replaceChildren();
        }
        if (id !== 'assets') {
          const assetInsp = byId('asset-inspector');
          if (assetInsp) assetInsp.replaceChildren();
        }
        if (id !== 'settings' && state.secTickId) { clearInterval(state.secTickId); state.secTickId = null; }
        if (sheetState) closeSheet(true);
        state.space = id;
        tabEls.forEach(t => {
          const target = t.getAttribute('aria-controls').replace('space-', '');
          const on = target === id;
          t.setAttribute('aria-selected', String(on));
          t.tabIndex = on ? 0 : -1;
          const sec = byId('space-' + target);
          if (sec) sec.hidden = !on;
        });
        document.querySelectorAll('.space').forEach(sec => {
          if (sec.id === 'space-' + id) sec.hidden = false;
          else sec.hidden = true;
        });
        document.querySelectorAll('.rail-plugin-btn').forEach(btn => {
          const pid = btn.dataset.pluginId;
          const on = (pid === 'openbot' && id === 'plugin-openbot')
            || (pid === 'host' && id === 'plugin-host');
          btn.classList.toggle('active', on);
          btn.setAttribute('aria-pressed', String(on));
        });
        syncMobileNav(id);
        syncHashRoute(false);
        if (load) loaders[id]?.();
      }
      tabEls.forEach(t => t.addEventListener('click', () => switchSpace(t.getAttribute('aria-controls').replace('space-', ''))));
      document.querySelectorAll('.brand-home-btn').forEach(btn => {
        btn.addEventListener('click', () => {
          if (state.space === 'pipelines' && state.pipeDetailJobId) closePipelineDetail();
          switchSpace('home');
        });
      });

      function openMoreSheet() {
        const container = byId('more-sheet') || el('div', null, 'more-sheet');
        const list = el('div', null, 'more-menu-list');
        const pinnedPluginItems = (state.plugins || []).filter(p => p.pinned).map(p => [
          p.name,
          p.readOnly ? 'Plugin · Read-only' : 'Plugin',
          p.id === 'openbot' && state.space === 'plugin-openbot',
          () => openPluginWorkspace(p.id),
          'plugin-' + p.id,
        ]);
        const items = [
          ['Memory', state.memUnlocked ? 'Browse & search' : 'Locked private store', state.space === 'memory', () => switchSpace('memory'), 'memory'],
          ...pinnedPluginItems,
          ['Settings', 'Tenants, plugins, secrets & app', state.space === 'settings', () => switchSpace('settings'), 'settings'],
          ['Quick Jump', 'Search assets & jobs', false, () => { closeSheet(true); openCmd(); }, null],
          ['Switch Theme', document.documentElement.getAttribute('data-theme') === 'dark' ? 'Use Light' : 'Use Dark', false, () => { byId('theme-toggle')?.click(); closeSheet(); }, null],
        ];
        if (state.installPrompt && !isStandalone()) {
          items.push(['Install App', 'Add to home screen', false, async () => {
            closeSheet();
            await triggerInstallPrompt();
          }, null]);
        }
        list.replaceChildren(...items.map(([title, sub, active, go, spaceKey]) => {
          const b = el('button', null, 'more-menu-item' + (active ? ' active' : ''));
          b.type = 'button';
          b.setAttribute('role', 'menuitem');
          if (spaceKey) b.dataset.space = spaceKey;
          const left = el('div');
          left.append(el('div', title));
          b.append(left, el('span', sub, 'muted'));
          b.addEventListener('click', go);
          return b;
        }));
        container.replaceChildren(list);
        openSheet('More', container, {
          borrow: Boolean(byId('more-sheet')),
          ariaExpandedEl: byId('btab-more'),
          kind: 'more',
          restoreFocus: byId('btab-more'),
        });
      }

      bottomBtns.forEach(b => b.addEventListener('click', () => {
        const sp = b.dataset.space;
        if (sp === 'more') openMoreSheet();
        else switchSpace(sp);
      }));
      byId('mobile-cmd-btn')?.addEventListener('click', openCmd);

      // Contextual sheet toggle buttons
      byId('asset-domains-btn')?.addEventListener('click', () => {
        const pane = document.querySelector('#space-assets > .side-sheet');
        if (pane) openSheet('Domains', pane, { borrow: true, restoreFocus: byId('asset-domains-btn'), kind: 'asset-dom' });
      });
      byId('asset-inspector-btn')?.addEventListener('click', () => {
        const pane = byId('asset-inspector');
        if (pane) openSheet('Asset Inspector', pane, { borrow: true, restoreFocus: byId('asset-inspector-btn'), kind: 'asset-insp' });
      });
      byId('wb-schemas-btn')?.addEventListener('click', () => {
        const pane = byId('wb-schema-sheet');
        if (pane) openSheet('Schemas', pane, { borrow: true, restoreFocus: byId('wb-schemas-btn'), kind: 'wb-schemas' });
      });
      byId('pipe-inspector-btn')?.addEventListener('click', () => {
        const pane = byId('pipe-inspector');
        if (pane) openSheet('Run Inspector', pane, { borrow: true, restoreFocus: byId('pipe-inspector-btn'), kind: 'pipe-insp' });
      });
      byId('mem-filters-btn')?.addEventListener('click', () => {
        const pane = document.querySelector('#space-memory > .side-sheet');
        if (pane) openSheet('Memory Filters', pane, { borrow: true, restoreFocus: byId('mem-filters-btn'), kind: 'mem-filters' });
      });
      byId('mem-reader-btn')?.addEventListener('click', () => {
        const pane = byId('mem-inspector');
        if (pane) openSheet('Memory Reader', pane, { borrow: true, restoreFocus: byId('mem-reader-btn'), kind: 'mem-reader' });
      });
      byId('set-nav-btn')?.addEventListener('click', () => {
        const pane = document.querySelector('#space-settings > .side-sheet');
        if (pane) openSheet('Settings Sections', pane, { borrow: true, restoreFocus: byId('set-nav-btn'), kind: 'set-nav' });
      });

      // Helper for compact mobile run strips
      const codeForRun = st => {
        const k = String(st || '').toLowerCase();
        if (k === 'succeeded') return 'ok';
        if (k === 'failed' || k === 'timed_out' || k === 'error') return 'err';
        if (k === 'running' || k === 'queued' || k === 'pending') return 'run';
        return 'skip';
      };
      function buildCompactStrip(hist, mode = 'cells', slots = 10) {
        const slice = hist.slice(-slots);
        const pad = Array(Math.max(0, slots - slice.length)).fill(null).concat(slice);
        const strip = el('div', null, 'pipe-strip' + (mode === 'bars' ? ' bars' : ''));
        strip.setAttribute('aria-hidden', 'true');
        const maxD = Math.max(100, ...slice.map(r => Number(r.durationMs || 0)));
        pad.forEach(r => {
          const st = r ? codeForRun(r.status) : 'skip';
          if (mode === 'bars') {
            const bar = el('span', null, 'pipe-strip-bar ' + st);
            bar.style.height = r ? Math.max(4, Math.round(4 + (Math.sqrt(Math.max(0, Number(r.durationMs || 0))) / Math.sqrt(maxD)) * 14)) + 'px' : '3px';
            strip.append(bar);
          } else {
            strip.append(el('span', null, 'pipe-strip-dot ' + st));
          }
        });
        return strip;
      }

      // 1. HOME
      function renderHome() {
        const activeRuns = activeConfiguredRuns();
        const latest = latestRunsByJob(activeRuns);
        const okCount = activeRuns.filter(r => r.status === 'succeeded').length;
        const failRuns = activeRuns.filter(r => r.status === 'failed' || r.status === 'timed_out');
        const latestFailed = [...latest.values()].filter(r => r.status === 'failed' || r.status === 'timed_out');
        const terminal = okCount + failRuns.length;
        const pct = terminal > 0 ? ((okCount / terminal) * 100) : 100;
        const circ = 2 * Math.PI * 36;
        byId('home-ring-arc').setAttribute('stroke-dasharray', `${((pct / 100) * circ).toFixed(1)} ${circ.toFixed(1)}`);
        byId('home-ring-text').textContent = terminal > 0 ? pct.toFixed(1) + '%' : '-';
        const staleList = state.freshness.filter(f => f.isStale);
        const parts = [`${okCount} of ${terminal} recent terminal runs succeeded across ${state.jobs.length} pipelines.`];
        if (staleList.length) parts.push(`${staleList.length} model${staleList.length === 1 ? ' is' : 's are'} past freshness target.`);
        if (latestFailed.length) parts.push(`${latestFailed.length} job${latestFailed.length === 1 ? ' is' : 's are'} currently failing.`);
        else if (failRuns.length) parts.push(`${failRuns.length} prior run${failRuns.length === 1 ? '' : 's'} recovered.`);
        byId('home-sub').textContent = parts.join(' ');

        byId('hs-assets').textContent = String(state.graph.nodes?.length || state.health?.models_count || '-');
        const staleEl = byId('hs-stale');
        staleEl.textContent = String(staleList.length);
        staleEl.style.color = staleList.length ? 'var(--warn)' : 'var(--ok)';
        const durs = activeRuns.map(r => Number(r.durationMs)).filter(v => Number.isFinite(v) && v > 0).sort((a, b) => a - b);
        byId('hs-dur').textContent = durs.length ? fmtDur(durs[Math.floor(durs.length / 2)]) : '-';
        const freeMB = state.health?.available_memory_mb;
        byId('hs-mem').textContent = freeMB != null ? (freeMB >= 1024 ? (freeMB / 1024).toFixed(1) + ' GB' : fmtNum(freeMB) + ' MB') : '-';

        const catBanner = byId('home-catalog-banner');
        if (catBanner) {
          if (state.health?.catalog_state === 'degraded') {
            const defCnt = Number(state.health.deferred_count || 0);
            const reason = state.health.degraded_reason ? ` (${state.health.degraded_reason})` : '';
            const suffix = defCnt > 0 ? ` · ${defCnt} job${defCnt === 1 ? '' : 's'} deferred` : '';
            catBanner.replaceChildren(
              el('strong', 'Catalog unavailable — waiting for auto-recovery. '),
              el('span', `Scheduled jobs are safely deferred${suffix}${reason}.`, 'muted')
            );
            catBanner.hidden = false;
          } else {
            catBanner.hidden = true;
          }
        }

        const attn = [];
        staleList.slice(0, 4).forEach(f => {
          attn.push({
            title: f.model,
            tone: 'warn',
            sub: `Stale SLA: ${Math.round(f.ageMinutes || 0)}m old (limit ${f.maxAgeMinutes || '-'}m)`,
            cta: 'Inspect',
            go: () => {
              const schema = f.model.includes('.') ? f.model.split('.')[0] : '';
              state.assetDomain = schema;
              state.assetSelected = f.model;
              state.assetSub = 'graph';
              switchSpace('assets');
            },
            sla: f,
          });
        });
        latestFailed.forEach(r => {
          if (attn.length >= 6) return;
          attn.push({
            title: r.jobID,
            tone: 'err',
            sub: `Failed ${relTime(r.startedAt)}`,
            cta: 'Open Log',
            go: () => {
              state.pipeSelJobId = r.jobID;
              state.pipeSelRun = r;
              switchSpace('pipelines');
            },
            sla: null,
          });
        });
        const attnHost = byId('home-attn');
        if (!attn.length) {
          attnHost.replaceChildren(el('div', 'All pipelines and freshness SLAs are healthy.', 'attn-row muted'));
        } else {
          attnHost.replaceChildren(...attn.map(item => {
            const card = el('div', null, 'attn-row');
            const left = el('div');
            left.append(stInline(item.title, item.tone), el('div', item.sub, 'muted'));
            const acts = el('div', null, 'attn-actions');
            if (item.sla) {
              const slaBtn = el('button', 'Edit SLA', 'btn capsule sm'); slaBtn.type = 'button';
              slaBtn.addEventListener('click', () => openSLADrawer(item.sla.model, item.sla));
              acts.append(slaBtn);
            }
            const btn = el('button', item.cta, 'btn capsule sm'); btn.type = 'button'; btn.addEventListener('click', item.go);
            acts.append(btn);
            card.append(left, acts);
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
        activeRuns.forEach(r => { if (!byJob.has(r.jobID)) byJob.set(r.jobID, []); byJob.get(r.jobID).push(r); });
        const jobLatestTs = j => {
          const hist = byJob.get(j.id) || [];
          let best = 0;
          hist.forEach(r => {
            const t = new Date(r.finishedAt || r.startedAt || 0).getTime();
            if (Number.isFinite(t) && t > best) best = t;
          });
          return best;
        };
        const jobIsRunning = j => (byJob.get(j.id) || []).some(r => r.status === 'running');
        const topJobs = [...state.jobs]
          .sort((a, b) => {
            const ra = jobIsRunning(a) ? 1 : 0, rb = jobIsRunning(b) ? 1 : 0;
            if (ra !== rb) return rb - ra;
            const ta = jobLatestTs(a), tb = jobLatestTs(b);
            if (ta !== tb) return tb - ta;
            return String(a.id).localeCompare(String(b.id));
          })
          .slice(0, 6);
        const miniHost = byId('home-mini-grid');
        if (!topJobs.length) {
          miniHost.classList.remove('card-mode');
          miniHost.replaceChildren(el('div', 'No jobs configured.', 'empty-state'));
          return;
        }
        const renderLatestCell = (latestR) => {
          if (!latestR) return el('span', 'idle', 'dim');
          const wrap = el('span'); wrap.style.display = 'inline-flex'; wrap.style.alignItems = 'center'; wrap.style.gap = '6px';
          wrap.append(stInline(latestR.status));
          return wrap;
        };
        if (isMobile()) {
          miniHost.classList.add('card-mode');
          const list = el('div', null, 'pipe-cards');
          topJobs.forEach(j => {
            const hist = (byJob.get(j.id) || []).slice(0, 14).reverse();
            const latestR = hist[hist.length - 1];
            const card = el('button', null, 'pipe-card click'); card.type = 'button';
            const top = el('div', null, 'pipe-card-top');
            top.append(el('span', j.id, 'pipe-card-title'), renderLatestCell(latestR));
            const meta = el('div', null, 'pipe-card-meta');
            const rel = el('span', runElapsedLabel(latestR), 'home-run-rel' + (latestR?.status === 'running' ? ' running' : ''));
            meta.append(el('span', j.pool || 'default', 'muted'), rel, buildCompactStrip(hist, 'cells', 14));
            card.append(top, meta);
            card.addEventListener('click', () => { state.pipeSelJobId = j.id; state.pipeSelRun = latestR || null; switchSpace('pipelines'); });
            list.append(card);
          });
          miniHost.replaceChildren(list);
          return;
        }
        miniHost.classList.remove('card-mode');
        const tbl = el('table', null, 'dt');
        const hr = tbl.createTHead().insertRow();
        ['Pipeline', 'Status', 'Last active', 'Pool', 'Recent runs (14)'].forEach(h => hr.append(el('th', h)));
        const tb = tbl.createTBody();
        topJobs.forEach(j => {
          const hist = (byJob.get(j.id) || []).slice(0, 14).reverse();
          const latestR = hist[hist.length - 1];
          const tr = tb.insertRow(); tr.className = 'click';
          const strip = el('div'); strip.style.display = 'flex'; strip.style.gap = '4px';
          const pad = Array(Math.max(0, 14 - hist.length)).fill(null).concat(hist);
          pad.forEach(r => {
            const d = el('button', null, 'm-dot ' + (r ? codeForRun(r.status) : 'skip'));
            d.type = 'button';
            if (r) {
              d.setAttribute('aria-label', `${j.id} ${r.status}`);
              d.addEventListener('mouseenter', e => showTip(e, `${j.id} | ${shortClock(r.startedAt)} | ${r.status} | ${fmtDur(r.durationMs)}`));
              d.addEventListener('mouseleave', hideTip);
              d.addEventListener('click', e => { e.stopPropagation(); state.pipeSelJobId = j.id; state.pipeSelRun = r; switchSpace('pipelines'); });
            } else { d.disabled = true; d.setAttribute('aria-label', 'No run'); }
            strip.append(d);
          });
          const tdStatus = el('td'); tdStatus.append(renderLatestCell(latestR));
          const tdRel = el('td', runElapsedLabel(latestR), 'home-run-rel' + (latestR?.status === 'running' ? ' running' : ''));
          const tdS = tr.insertCell(); tdS.append(strip);
          tr.replaceChildren(el('td', j.id, 'mono'), tdStatus, tdRel, el('td', j.pool || '-', 'muted'), tdS);
          tr.addEventListener('click', () => { state.pipeSelJobId = j.id; state.pipeSelRun = latestR || null; switchSpace('pipelines'); });
        });
        miniHost.replaceChildren(tbl);
      }
      byId('home-open-pipelines')?.addEventListener('click', () => switchSpace('pipelines'));
      byId('home-open-assets')?.addEventListener('click', () => switchSpace('assets'));

      // 2. ASSETS (Domains + River Graph + List + Semantic + Audits + Inspector)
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
          const ic = svgEl('svg', { viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', 'stroke-width': '1.6', 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true' });
          ic.append(svgEl('rect', { x: 4, y: 5, width: 16, height: 14, rx: 3 }), svgEl('path', { d: 'M8 10h8M8 14h5' }));
          b.append(ic, el('span', label, key === 'all' ? '' : 'mono'), el('span', String(cnt), 'side-count'));
          b.addEventListener('click', () => {
            state.assetDomain = key;
            if (isCompact() && sheetState?.kind === 'asset-dom') closeSheet();
            renderAssets();
          });
          return b;
        }));

        byId('asset-sub-nav').querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.sub === state.assetSub));
        byId('asset-run-audits').hidden = state.assetSub !== 'audits';
        const matBtn = byId('asset-materialize');
        const showMat = state.assetSub === 'graph' || state.assetSub === 'list';
        matBtn.hidden = !showMat;
        if (showMat) {
          const shortSel = state.assetSelected && state.assetSelected.includes('.') ? state.assetSelected.split('.').slice(1).join('.') : state.assetSelected;
          matBtn.textContent = shortSel ? 'Materialize ' + (shortSel.length > 16 ? shortSel.slice(0, 15) + '…' : shortSel) : (state.assetDomain && state.assetDomain !== 'all' ? 'Materialize ' + state.assetDomain : 'Materialize All');
        }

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
              tr.addEventListener('click', () => {
                state.assetSelected = m.id;
                tb.querySelectorAll('tr').forEach(row => row.classList.toggle('sel', row === tr));
                renderSemanticInspector(m);
                if (isCompact()) openSheet('Metric Inspector', byId('asset-inspector'), { borrow: true, restoreFocus: tr, kind: 'asset-insp' });
              });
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
            tr.addEventListener('click', () => {
              state.assetSelected = a.id;
              renderAssets();
              if (isCompact()) openSheet('Asset Inspector', byId('asset-inspector'), { borrow: true, restoreFocus: tr, kind: 'asset-insp' });
            });
          });
          tWrap.replaceChildren(list.length ? tbl : el('div', 'No assets in this domain.', 'empty-state'));
        }
        renderAssetInspector(nodes);
      }

      function updateAssetMatBtn() {
        const matBtn = byId('asset-materialize');
        if (!matBtn) return;
        const showMat = state.assetSub === 'graph' || state.assetSub === 'list';
        matBtn.hidden = !showMat;
        if (showMat) {
          const shortSel = state.assetSelected && state.assetSelected.includes('.') ? state.assetSelected.split('.').slice(1).join('.') : state.assetSelected;
          matBtn.textContent = shortSel ? 'Materialize ' + (shortSel.length > 16 ? shortSel.slice(0, 15) + '…' : shortSel) : (state.assetDomain && state.assetDomain !== 'all' ? 'Materialize ' + state.assetDomain : 'Materialize All');
        }
      }
      function applyGraphTransform() {
        const vp = byId('river-viewport');
        if (!vp) return;
        vp.setAttribute('transform', `translate(${state.dagPan.x.toFixed(2)}, ${state.dagPan.y.toFixed(2)}) scale(${state.dagZoom.toFixed(4)})`);
        byId('g-pct').textContent = Math.round(state.dagZoom * 100) + '%';
      }
      function fitGraph(fullFit = false) {
        const wrap = byId('asset-graph-wrap');
        const svg = byId('asset-graph-mount').querySelector('svg');
        if (!svg) return;
        const vw = wrap.clientWidth || 760, vh = wrap.clientHeight || 620;
        const sw = Number(svg.getAttribute('data-content-w')) || Number(svg.getAttribute('width')) || 720;
        const sh = Number(svg.getAttribute('data-content-h')) || Number(svg.getAttribute('height')) || 360;
        const fitZoom = Math.min(1.08, Math.max(0.16, Math.min((vw * 0.94) / sw, (vh * 0.88) / sh)));
        if (!fullFit && isMobile() && fitZoom < 0.52) {
          state.dagZoom = 0.58;
          const selEl = svg.querySelector('.river-node.selected');
          let focusX = sw * 0.45, focusY = sh * 0.18;
          if (selEl) {
            const tr = (selEl.getAttribute('transform') || '').match(/translate\(\s*([-\d.]+)[,\s]+([-\d.]+)/);
            if (tr) { focusX = Number(tr[1]) + 74; focusY = Number(tr[2]) + 26; }
          }
          state.dagPan = {
            x: Math.min(16, Math.max(vw - sw * state.dagZoom - 16, vw / 2 - focusX * state.dagZoom)),
            y: Math.min(16, Math.max(vh - sh * state.dagZoom - 56, vh / 2 - focusY * state.dagZoom)),
          };
          applyGraphTransform();
          return;
        }
        state.dagZoom = fitZoom;
        const scaledW = sw * state.dagZoom;
        const scaledH = sh * state.dagZoom;
        state.dagPan = {
          x: scaledW >= vw ? Math.max(0, (vw - scaledW) / 2) : (vw - scaledW) / 2,
          y: Math.max(8, (vh - scaledH) / 2 - 4),
        };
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
        const svg = svgEl('svg', {
          width: '100%',
          height: '100%',
          'data-content-w': w,
          'data-content-h': h,
          role: 'img',
          'aria-label': 'Hydrologic river graph',
        });
        const defs = svgEl('defs');
        const mk = (id, color) => {
          const m = svgEl('marker', { id, viewBox: '0 0 8 8', refX: '7', refY: '4', markerWidth: '6', markerHeight: '6', orient: 'auto-start-reverse' });
          m.append(svgEl('path', { d: 'M 1 1.5 L 6.5 4 L 1 6.5', fill: 'none', stroke: color, 'stroke-width': '1.4', 'stroke-linecap': 'round', 'stroke-linejoin': 'round' }));
          return m;
        };
        defs.append(mk('arr-idle', 'var(--conduit)'), mk('arr-hot', 'var(--conduit-hot)'));
        svg.append(defs);
        const vp = svgEl('g', { id: 'river-viewport' });
        const titles = ['Raw', 'Ref', 'Staging', 'Core', 'Marts', 'Serving', 'Derived', 'Outputs'];
        cols.forEach((c, ci) => {
          const t = svgEl('text', { x: padX + ci * (colW + colGap), y: 26, class: 'col-hdr' });
          t.textContent = (titles[c.orig] || ('Layer ' + c.orig)) + ' (' + c.nodes.length + ')';
          vp.append(t);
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
            vp.append(svgEl('path', { d, class: 'river-edge' + (isHot ? ' hot' : (sel ? ' dim' : '')), 'marker-end': isHot ? 'url(#arr-hot)' : 'url(#arr-idle)' }));
          });
        });

        pos.forEach(({ x, y, n }) => {
          const isSel = n.id === state.assetSelected;
          const isDim = sel && !pathSet.has(n.id);
          const g = svgEl('g', { class: 'river-node' + (isSel ? ' selected' : '') + (isDim ? ' dim' : ''), transform: `translate(${x} ${y})`, tabindex: 0, role: 'button' });
          g.append(svgEl('rect', { class: 'r-box', width: colW, height: rowH, rx: 10 }));
          const short = n.label.includes('.') ? n.label.split('.').slice(1).join('.') : n.label;
          const t = svgEl('text', { class: 'r-title', x: 10, y: 22 });
          t.textContent = short.length > 16 ? short.slice(0, 15) + '…' : short;
          const dotColor = n.freshness === 'stale' ? 'var(--warn-dot)' : (isSel ? 'var(--ok-dot)' : 'var(--ink-3)');
          g.append(svgEl('circle', { cx: colW - 12, cy: 38, r: 3.5, fill: dotColor }));
          const sub = n.rowCount != null ? (n.kind === 'seed' ? 'seed · ' + fmtCompact(n.rowCount) : fmtCompact(n.rowCount) + ' rows') : n.kind;
          const m = svgEl('text', { class: 'r-meta', x: 10, y: 40 }); m.textContent = sub;
          g.append(t, m);
          const selectNode = () => {
            state.assetSelected = n.id;
            updateAssetMatBtn();
            renderAssets();
            if (isCompact()) openSheet('Asset Inspector', byId('asset-inspector'), { borrow: true, restoreFocus: g, kind: 'asset-insp' });
          };
          g.addEventListener('click', selectNode);
          g.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); selectNode(); } });
          vp.append(g);
        });
        svg.append(vp);
        mount.replaceChildren(svg);
        byId('asset-graph-note').textContent = `${state.assetDomain}: ${list.length} assets. Tap any node to trace flow.`;
        fitGraph();
      }

      function renderSemanticInspector(m) {
        const insp = byId('asset-inspector');
        if (!m) { emptyBox(insp, 'Semantic Layer', 'Select a metric to inspect its definition.'); return; }
        const kvs = el('div', null, 'kv-rows');
        [['Title', m.title || m.id], ['Domain', m.domain || '-'], ['Target', m.target_model || '-'], ['Tenant', m.tenant || 'shared'], ['Class', m.classification || 'internal']].forEach(([k, v]) => {
          const r = el('div', null, 'kv-row'); r.append(el('span', k, 'kv-k'), el('span', v, 'kv-v mono')); kvs.append(r);
        });
        const parts = [el('div', m.id, 'insp-name'), kvs, el('p', m.description || 'No description.', 'muted')];
        if (m.sql_file) parts.push(el('div', 'SQL file: ' + m.sql_file, 'kv-k mono'));
        const foot = el('div', null, 'insp-foot');
        const openWb = el('button', 'Open SQL in Workbench', 'btn prominent sm'); openWb.type = 'button';
        const previewSQL = m.preview_sql || (m.target_model
          ? `SELECT * FROM ${m.target_model.includes('.') ? formatQualifiedIdent(m.target_model.split('.')[0], m.target_model.split('.').slice(1).join('.')) : formatSqlIdent(m.target_model)} LIMIT 100;`
          : `-- Metric: ${m.id}\n-- Source: ${m.sql_file || 'semantic definition'}\nSELECT * FROM ${formatQualifiedIdent(m.domain || 'marts', m.id.replace(/[^a-zA-Z0-9_]/g, '_'))} LIMIT 100;`);
        openWb.addEventListener('click', () => openInWorkbench(previewSQL, m.id + '.sql', m.target_catalog || ''));
        foot.append(openWb);
        parts.push(foot);
        insp.replaceChildren(...parts);
      }

      function renderAssetInspector(nodes) {
        const insp = byId('asset-inspector');
        const a = state.assetSelected ? nodes.get(state.assetSelected) : null;
        if (!a) { emptyBox(insp, 'Asset Inspector', 'Select any node or table to inspect freshness, storage stats, SQL, and lineage.'); return; }
        const top = el('div', null, 'insp-top');
        const left = el('div'); left.style.display = 'flex'; left.style.gap = '10px'; left.style.alignItems = 'center'; left.style.minWidth = '0';
        const ic = el('div', null, 'insp-icon');
        const isvg = svgEl('svg', { viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', 'stroke-width': '1.6', 'aria-hidden': 'true' });
        isvg.append(svgEl('rect', { x: 4, y: 4, width: 16, height: 16, rx: 3 }), svgEl('path', { d: 'M4 10h16M10 4v16' }));
        ic.append(isvg);
        const meta = el('div'); meta.style.minWidth = '0';
        meta.append(el('div', a.id, 'insp-name'), a.freshness ? stInline(a.freshness) : el('span', a.kind, 'muted'));
        left.append(ic, meta);
        top.append(left);

        const kvs = el('div', null, 'kv-rows');
        const freshEntry = state.freshness.find(f => String(f.model || '').toLowerCase() === a.id.toLowerCase());
        const slaText = freshEntry
          ? (freshEntry.slaDisabled ? 'Disabled' : `${freshEntry.maxAgeMinutes || '-'}m (${freshEntry.isStale ? 'stale' : 'fresh'})`)
          : 'Not set';
        [['Layer', a.layer], ['Kind', a.kind], ['Rows', a.rowCount != null ? fmtNum(a.rowCount) : '-'], ['Size', a.sizeMB != null && a.sizeMB > 0 ? a.sizeMB.toFixed(2) + ' MB' : 'Virtual view'], ['Freshness SLA', slaText]].forEach(([k, v]) => {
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
        const slaBtn = el('button', 'Edit SLA', 'btn sm'); slaBtn.type = 'button';
        slaBtn.addEventListener('click', () => openSLADrawer(a.id, freshEntry || null));
        const wb = el('button', 'Open in Workbench', 'btn sm'); wb.type = 'button';
        wb.addEventListener('click', async () => {
          wb.disabled = true;
          try {
            const targetCat = await resolveAssetCatalog(a);
            const rawRef = a.id.includes('.')
              ? formatQualifiedIdent(a.id.split('.')[0], a.id.split('.').slice(1).join('.'))
              : formatSqlIdent(a.id);
            const defaultCat = state.health?.catalog_alias || 'lake';
            const qualifiedRef = (targetCat && targetCat !== defaultCat && !rawRef.toLowerCase().startsWith(targetCat.toLowerCase() + '.'))
              ? `${formatSqlIdent(targetCat)}.${rawRef}`
              : rawRef;
            openInWorkbench(a.sql || `SELECT * FROM ${qualifiedRef} LIMIT 100;`, a.id, targetCat);
          } finally {
            wb.disabled = false;
          }
        });
        const mat = el('button', 'Materialize', 'btn prominent sm'); mat.type = 'button';
        mat.addEventListener('click', () => materializeAsset(a.id));
        foot.append(slaBtn, wb, mat);
        parts.push(foot);
        insp.replaceChildren(...parts);
      }

      async function openSLADrawer(modelName, current = null) {
        const f = el('form'); f.style.display = 'flex'; f.style.flexDirection = 'column'; f.style.gap = '12px';
        f.append(el('div', modelName, 'insp-name'));
        let enabledVal = current ? !current.slaDisabled : true;
        const togRow = el('div', null, 'kv-row');
        togRow.append(el('span', 'Freshness SLA enabled', 'kv-k'));
        const togBtn = el('button', null, 'sw' + (enabledVal ? ' on' : '')); togBtn.type = 'button';
        togBtn.setAttribute('aria-pressed', String(enabledVal));
        const syncTog = () => {
          togBtn.className = 'sw' + (enabledVal ? ' on' : '');
          togBtn.setAttribute('aria-pressed', String(enabledVal));
          togBtn.replaceChildren(el('span', null, 'sw-track'), el('span', enabledVal ? 'Enabled' : 'Disabled'));
        };
        syncTog();
        togBtn.addEventListener('click', () => { enabledVal = !enabledVal; syncTog(); ageInput.disabled = !enabledVal; });
        togRow.append(togBtn);

        const ageL = el('label', 'Max age (minutes)', 'field');
        const ageInput = el('input', null, 'input num');
        ageInput.type = 'number';
        ageInput.min = '1';
        ageInput.step = '1';
        ageInput.required = true;
        ageInput.value = String((current?.maxAgeMinutes && current.maxAgeMinutes > 0) ? current.maxAgeMinutes : 120);
        ageInput.disabled = !enabledVal;
        ageL.append(ageInput);

        const noteL = el('label', 'Note (optional)', 'field');
        const noteInput = el('input', null, 'input');
        noteInput.placeholder = 'e.g. Monthly budget sheet';
        noteInput.value = current?.note || '';
        noteL.append(noteInput);

        const errBox = el('div', '', 'mem-unlock-err'); errBox.hidden = true;
        const sub = el('button', 'Save SLA', 'btn prominent sm'); sub.type = 'submit';
        f.append(togRow, ageL, noteL, errBox, sub);

        f.addEventListener('submit', async e => {
          e.preventDefault();
          sub.disabled = true; errBox.hidden = true;
          try {
            const payload = {
              source: modelName,
              disabled: !enabledVal,
              max_age_minutes: enabledVal ? Math.max(1, Number(ageInput.value) || 120) : null,
              note: noteInput.value.trim() || null,
            };
            await api('freshness/slas', {
              method: 'POST',
              headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify(payload),
            });
            closeDrawer();
            toast('Saved SLA for ' + modelName);
            const [fR, gR] = await Promise.allSettled([api('freshness'), api('lineage')]);
            if (fR.status === 'fulfilled') state.freshness = fR.value;
            if (gR.status === 'fulfilled') state.graph = gR.value || { nodes: [], edges: [] };
            updateRailDots();
            if (state.space === 'home') renderHome();
            else if (state.space === 'assets') renderAssets();
            else if (state.space === 'pipelines') renderPipelines();
          } catch (err) {
            errBox.textContent = err.message || 'Failed to save SLA';
            errBox.hidden = false;
          } finally { sub.disabled = false; }
        });
        openDrawer('Edit Freshness SLA', f);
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
      byId('asset-propose-btn').addEventListener('click', openProposeModelDrawer);
      byId('asset-cmd-btn').addEventListener('click', () => openCmd());
      function openProposeModelDrawer() {
        const f = el('form'); f.style.display = 'flex'; f.style.flexDirection = 'column'; f.style.gap = '12px';
        const nL = el('label', 'Model name (schema.table)', 'field'); const nm = el('input', null, 'input mono'); nm.required = true; nm.placeholder = 'marts.example_summary'; nL.append(nm);
        const kL = el('div', null, 'field'); kL.append(el('span', 'Kind')); const kH = el('div'); const klb = mountListbox(kH, [{ value: 'view', label: 'view' }, { value: 'full', label: 'full' }, { value: 'incremental', label: 'incremental' }], 'view', () => {}); kL.append(kH);
        const dL = el('label', 'Description', 'field'); const doc = el('input', null, 'input'); dL.append(doc);
        const sL = el('label', 'SQL query', 'field'); const sq = el('textarea', null, 'input mono'); sq.rows = 6; sq.required = true; sq.placeholder = 'SELECT 1 AS ok'; sL.append(sq);
        const sub = el('button', 'Propose Model', 'btn prominent sm'); sub.type = 'submit';
        f.append(nL, kL, dL, sL, sub);
        f.addEventListener('submit', async e => {
          e.preventDefault(); sub.disabled = true;
          try {
            const rep = await api('models/propose', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: nm.value.trim(), kind: klb.getValue(), sql: sq.value, doc: doc.value.trim() || null }) });
            closeDrawer();
            openDrawer('Model Proposal: ' + nm.value.trim(), el('pre', JSON.stringify(rep, null, 2), 'sql-preview'));
            toast('Proposed ' + nm.value.trim());
          } catch (err) { toast(err.message, true); } finally { sub.disabled = false; }
        });
        openDrawer('Propose SQL Model', f);
      }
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
      byId('g-in').addEventListener('click', () => { state.dagZoom = Math.min(2.4, state.dagZoom * 1.16); applyGraphTransform(); });
      byId('g-out').addEventListener('click', () => { state.dagZoom = Math.max(0.16, state.dagZoom / 1.16); applyGraphTransform(); });
      byId('g-fit').addEventListener('click', () => fitGraph(true));

      attachPinchPan(
        byId('asset-graph-wrap'),
        () => ({ zoom: state.dagZoom, pan: state.dagPan }),
        (z, p) => { state.dagZoom = z; state.dagPan = p; applyGraphTransform(); },
        { min: 0.16, max: 2.4 },
        { onFit: fitGraph }
      );

      // 3. WORKBENCH (DOM-safe syntax highlighting, OpenIDEA-style autocomplete, unquoted idents, catalog selector)
      const SQL_KW = new Set([
        'SELECT','FROM','JOIN','LEFT','RIGHT','FULL','INNER','OUTER','CROSS','NATURAL','USING','ON',
        'WHERE','AND','OR','NOT','IN','EXISTS','BETWEEN','LIKE','ILIKE','IS','NULL','GROUP','BY',
        'ORDER','DESC','ASC','NULLS','FIRST','LAST','AS','OVER','PARTITION','ROWS','RANGE','GROUPS',
        'LIMIT','OFFSET','FETCH','WITH','RECURSIVE','UNION','INTERSECT','EXCEPT','ALL','DISTINCT',
        'CASE','WHEN','THEN','ELSE','END','HAVING','QUALIFY','WINDOW','FILTER','LATERAL','VALUES',
        'EXCLUDE','REPLACE','WITHOUT','DECLARE','CAST','TRY_CAST','TRUE','FALSE','PIVOT','UNPIVOT',
        'SUMMARIZE','DESCRIBE','SHOW','EXPLAIN','ANALYZE','TABLE','VIEW','CREATE','DROP','ALTER',
        'INSERT','INTO','UPDATE','SET','DELETE','PRAGMA','ATTACH','DETACH','COPY','TO','FORMAT'
      ]);
      const SQL_FN = new Set([
        'SUM','AVG','COUNT','MAX','MIN','COALESCE','NULLIF','IFNULL','GREATEST','LEAST',
        'LOWER','UPPER','TRIM','LTRIM','RTRIM','LENGTH','SUBSTRING','CONCAT','CONCAT_WS','SPLIT_PART',
        'REPLACE','REGEXP_MATCHES','REGEXP_EXTRACT','REGEXP_REPLACE','STARTS_WITH','ENDS_WITH','CONTAINS',
        'DATE_TRUNC','DATE_DIFF','DATE_PART','DATE_ADD','EXTRACT','STRFTIME','STRPTIME','CURRENT_DATE',
        'CURRENT_TIMESTAMP','NOW','EPOCH','EPOCH_MS','TO_TIMESTAMP','AGE','LAST_DAY',
        'ROW_NUMBER','RANK','DENSE_RANK','NTILE','PERCENT_RANK','CUME_DIST','LAG','LEAD','FIRST_VALUE','LAST_VALUE',
        'STRING_AGG','LIST_AGG','ARRAY_AGG','LIST','UNNEST','STRUCT_PACK','MAP','JSON_EXTRACT','JSON_EXTRACT_STRING',
        'ROUND','FLOOR','CEIL','ABS','MOD','POWER','SQRT','LOG','LN','MEDIAN','QUANTILE_CONT','STDDEV','VARIANCE',
        'HASH','MD5','SHA256','UUID','TYPEOF','PRINTF'
      ]);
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
      function normalizeCatalogAlias(raw) {
        const s = String(raw || '').trim();
        if (!s || s === 'lake_tenant' || s === 'tenant' || s === 'shared') return '';
        if (s.startsWith('lake_')) return s;
        return s === (state.health?.catalog_alias || 'lake') ? s : 'lake_' + s;
      }
      async function resolveAssetCatalog(a) {
        if (!a) return '';
        const explicit = String(a.catalog || '').trim();
        if (explicit && explicit !== 'lake_tenant' && explicit !== 'tenant') return explicit;
        const tenantHint = String(a.tenant || a.tenant_id || a.tenantId || '').trim();
        const normHint = normalizeCatalogAlias(tenantHint);
        if (normHint) return normHint;
        const scopeHint = String(a.scope || '').trim();
        if (scopeHint && scopeHint !== 'shared' && scopeHint !== 'tenant') {
          const ns = normalizeCatalogAlias(scopeHint);
          if (ns) return ns;
        }
        // Probe live catalog metadata when scope is 'tenant' or catalog is missing (e.g. raw.clue__cycles -> lake_happyfox)
        const parts = String(a.id || '').split('.');
        if (parts.length >= 2) {
          const sch = parts[0], tbl = parts.slice(1).join('.');
          const candidates = [];
          const primary = state.health?.catalog_alias || 'lake';
          (state.wbCatalogs || []).forEach(c => { if (c && c !== 'lake_tenant' && !candidates.includes(c)) candidates.push(c); });
          (state.tenants || []).forEach(t => {
            if (t && t !== 'shared' && t !== 'tenant') {
              const c = t.startsWith('lake_') ? t : 'lake_' + t;
              if (!candidates.includes(c)) candidates.push(c);
            }
          });
          if (!candidates.length) {
            try {
              const catData = await api('catalog?level=0');
              (catData?.catalogs || []).forEach(c => {
                const name = typeof c === 'string' ? c : (c.alias || c.name || '');
                if (name && name !== 'lake_tenant' && !candidates.includes(name)) candidates.push(name);
              });
            } catch (_) {}
          }
          // Check tenant catalogs first, then primary
          const ordered = [...candidates.filter(c => c !== primary), ...(candidates.includes(primary) ? [primary] : [])];
          for (const cat of ordered) {
            try {
              const d = await api('catalog?' + new URLSearchParams({ level: '0', catalog: cat, search: tbl }));
              const schemas = d?.schemas || [];
              const hit = schemas.find(s => String(s.name || s.schema || '').toLowerCase() === sch.toLowerCase()
                && (s.tables || []).some(t => String(t.name || t.table || t).toLowerCase() === tbl.toLowerCase()));
              if (hit) return cat;
            } catch (_) {}
          }
        }
        return state.health?.catalog_alias || 'lake';
      }
      function openInWorkbench(sql, title = 'inspect.sql', catalog = '') {
        const ta = byId('wb-textarea');
        if (state.wbTabs[state.wbTabIdx] && ta && ta.value) state.wbTabs[state.wbTabIdx].sql = ta.value;
        const cleanCat = (catalog && catalog !== 'lake_tenant' && catalog !== 'tenant') ? catalog : '';
        if (cleanCat) {
          if (!state.wbCatalogs.includes(cleanCat)) state.wbCatalogs = [...state.wbCatalogs, cleanCat];
          state.wbCatalog = cleanCat;
          colCache.clear();
        }
        state.wbTabs.push({ title: title.slice(0, 24), sql });
        state.wbTabIdx = state.wbTabs.length - 1;
        saveWbTabs();
        switchSpace('workbench');
      }

      mountListbox(byId('wb-limit-lb'), [
        { value: '50', label: '50' }, { value: '100', label: '100' }, { value: '500', label: '500' }
      ], state.wbLimit, v => { state.wbLimit = v; }, 'Limit');

      const colCache = new Map();
      let catTreeReq = 0;
      function catalogQueryParams(extra = {}) {
        const qs = new URLSearchParams(extra);
        if (state.wbCatalog) qs.set('catalog', state.wbCatalog);
        return qs;
      }
      function renderWbCatalogPicker() {
        const host = byId('wb-catalog-lb');
        if (!host) return;
        const primary = state.health?.catalog_alias || 'lake';
        const isLocked = !state.memUnlocked && state.memLockedCols.length > 0;
        const derived = [primary];
        if (!isLocked) {
          (state.tenants || []).forEach(t => {
            if (t && t !== 'shared' && t !== 'tenant') {
              const c = t.startsWith('lake_') ? t : 'lake_' + t;
              if (!derived.includes(c)) derived.push(c);
            }
          });
        }
        const list = isLocked
          ? [primary]
          : (state.wbCatalogs.length ? state.wbCatalogs.filter(c => c !== 'lake_tenant') : derived);
        if (!state.wbCatalog || !list.includes(state.wbCatalog)) {
          state.wbCatalog = list[0] || primary;
          colCache.clear();
        }
        mountListbox(
          host,
          list.map(c => ({ value: c, label: c })),
          state.wbCatalog,
          v => { state.wbCatalog = v; colCache.clear(); loadWbCatalog(); },
          'Catalog'
        );
      }
      async function fetchCols(schema, table) {
        const k = (state.wbCatalog || 'default') + ':' + schema + '.' + table;
        if (!colCache.has(k)) {
          const p = api('catalog?' + catalogQueryParams({ level: '1', schema, table })).then(d => d.schemas?.[0]?.tables?.[0]);
          colCache.set(k, p);
          p.catch(() => colCache.delete(k));
        }
        return colCache.get(k);
      }

      async function loadWbCatalog() {
        const tree = byId('wb-cat-tree');
        const req = ++catTreeReq;
        const needle = byId('wb-cat-search').value.trim();
        renderWbCatalogPicker();
        try {
          const data = await api('catalog?' + catalogQueryParams({ level: '0', search: needle }));
          if (req !== catTreeReq) return;
          if (Array.isArray(data.catalogs) && data.catalogs.length) {
            state.wbCatalogs = data.catalogs.map(c => typeof c === 'string' ? c : (c.alias || c.name || String(c))).filter(Boolean);
            renderWbCatalogPicker();
          }
          if (!needle) state.catalogTree = data.schemas || [];
          const schemas = data.schemas || [];
          if (!schemas.length) { emptyBox(tree, 'No objects', 'No matching tables.'); return; }
          const frag = document.createDocumentFragment();
          schemas.forEach((s, si) => {
            const det = el('details'); det.open = Boolean(needle) || si < 2;
            const sum = el('summary', null, 'cat-sum'); sum.append(el('span', s.name, 'mono'), el('span', String(s.tables.length), 'dim num'));
            det.append(sum);
            s.tables.forEach(t => {
              const wrap = el('div');
              const row = el('div', null, 'cat-tbl-row');
              const isV = String(t.type || '').toUpperCase() === 'VIEW';
              const toggle = el('button', null, 'cat-toggle-btn');
              toggle.type = 'button';
              toggle.setAttribute('aria-expanded', 'false');
              toggle.setAttribute('aria-label', 'Toggle columns for ' + t.name);
              const chev = svgEl('svg', { viewBox: '0 0 12 12', fill: 'none', stroke: 'currentColor', 'stroke-width': '1.6', 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true' });
              chev.append(svgEl('path', { d: 'M4 2.5L8 6l-4 3.5' }));
              toggle.append(chev);
              const b = el('button', t.name, 'cat-tbl-btn'); b.type = 'button';
              b.addEventListener('click', ev => {
                ev.preventDefault();
                byId('wb-textarea').value = `SELECT *\nFROM ${formatQualifiedIdent(s.name, t.name)}\nLIMIT 50;`;
                state.wbTabs[state.wbTabIdx].sql = byId('wb-textarea').value;
                saveWbTabs(); syncHighlight(); syncWbStmtBadge();
                if (isCompact() && sheetState?.kind === 'wb-schemas') closeSheet();
              });
              row.append(toggle, el('span', isV ? 'V' : 'T', 'cat-badge' + (isV ? ' v' : '')), b);
              const colsWrap = el('div'); colsWrap.hidden = true;
              toggle.addEventListener('click', async () => {
                const open = toggle.getAttribute('aria-expanded') !== 'true';
                toggle.setAttribute('aria-expanded', String(open));
                colsWrap.hidden = !open;
                if (!open || colsWrap.childNodes.length) return;
                try {
                  const detObj = await fetchCols(s.name, t.name);
                  (detObj?.columns || []).forEach(c => {
                    const cb = el('button', `${c.name}: ${c.type}`, 'cat-col'); cb.type = 'button';
                    cb.addEventListener('click', () => {
                      const ta = byId('wb-textarea'); ta.setRangeText(formatSqlIdent(c.name), ta.selectionStart, ta.selectionEnd, 'end');
                      state.wbTabs[state.wbTabIdx].sql = ta.value; saveWbTabs(); syncHighlight(); syncWbStmtBadge();
                      if (isCompact() && sheetState?.kind === 'wb-schemas') closeSheet();
                      else ta.focus();
                    });
                    colsWrap.append(cb);
                  });
                } catch (_) {}
              });
              wrap.append(row, colsWrap);
              det.append(wrap);
            });
            frag.append(det);
          });
          tree.replaceChildren(frag);
        } catch (e) {
          if (req !== catTreeReq) return;
          if (e?.status === 403 || /locked/i.test(e?.message || '')) {
            const primary = state.health?.catalog_alias || 'lake';
            const box = el('div', null, 'empty-state');
            box.append(el('strong', 'Catalog locked'), el('p', e.message || 'Unlock to inspect tenant catalogs.', 'muted'));
            const actions = el('div', null, 'toolbar');
            actions.style.justifyContent = 'center';
            const ub = el('button', 'Unlock', 'btn capsule prominent sm'); ub.type = 'button';
            ub.addEventListener('click', () => openUnlockDrawer({
              reason: 'Unlock this session to inspect tenant catalogs.',
              onUnlocked: () => { state.memUnlocked = true; state.memLockedCols = []; colCache.clear(); loadWbCatalog(); },
            }));
            actions.append(ub);
            if (state.wbCatalog && state.wbCatalog !== primary) {
              const sw = el('button', `Switch to ${primary}`, 'btn capsule sm'); sw.type = 'button';
              sw.addEventListener('click', () => { state.wbCatalog = primary; colCache.clear(); loadWbCatalog(); });
              actions.append(sw);
            }
            box.append(actions);
            tree.replaceChildren(box);
          } else {
            emptyBox(tree, 'Catalog error', e.message);
          }
        }
      }

      function renderWbTabs() {
        byId('wb-tabs').replaceChildren(
          ...state.wbTabs.map((t, i) => {
            const b = el('button', null, 'wb-tab' + (i === state.wbTabIdx ? ' active' : '')); b.type = 'button';
            b.append(el('span', t.title));
            if (state.wbTabs.length > 1) {
              const x = el('span', '×', 'wb-tab-x');
              x.setAttribute('aria-label', 'Close ' + t.title);
              x.addEventListener('click', ev => { ev.stopPropagation(); state.wbTabs.splice(i, 1); state.wbTabIdx = Math.min(state.wbTabIdx, state.wbTabs.length - 1); saveWbTabs(); renderWbTabs(); });
              b.append(x);
            }
            b.addEventListener('click', () => { state.wbTabs[state.wbTabIdx].sql = byId('wb-textarea').value; state.wbTabIdx = i; saveWbTabs(); renderWbTabs(); });
            return b;
          }),
          (() => {
            const add = el('button', '+', 'wb-tab'); add.type = 'button'; add.setAttribute('aria-label', 'New query tab');
            add.addEventListener('click', () => { state.wbTabs[state.wbTabIdx].sql = byId('wb-textarea').value; state.wbTabs.push({ title: `query_${state.wbTabs.length + 1}.sql`, sql: '' }); state.wbTabIdx = state.wbTabs.length - 1; saveWbTabs(); renderWbTabs(); byId('wb-textarea').focus(); });
            return add;
          })()
        );
        byId('wb-textarea').value = state.wbTabs[state.wbTabIdx]?.sql || '';
        syncHighlight();
        syncWbStmtBadge();
      }

      // EXPLAIN parser helpers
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
      function buildOperatorCard(op, sumT) {
        const card = el('div'); card.style.display = 'flex'; card.style.flexDirection = 'column'; card.style.gap = '10px';
        const t = opTime(op.node);
        const rowsN = opRows(op.node);
        const kv = el('div', null, 'kv-rows');
        [['Time', t > 0 ? (t * 1000).toFixed(2) + ' ms' : '-'], ['Share', t > 0 ? ((t / sumT) * 100).toFixed(1) + '%' : 'plan only'], ['Rows', rowsN != null ? fmtNum(rowsN) : '-'], ['Depth', String(op.depth)]].forEach(([k, v]) => {
          const r = el('div', null, 'kv-row'); r.append(el('span', k, 'kv-k'), el('span', v, 'kv-v mono')); kv.append(r);
        });
        card.append(el('div', 'Operator: ' + opName(op.node), 'insp-name'), kv, el('pre', JSON.stringify(op.node.extra_info || {}, null, 2), 'sql-preview'));
        return card;
      }

      function renderWbLower() {
        byId('wb-lower-tabs').querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.out === state.wbOut));
        byId('wb-fit-flow').hidden = state.wbOut !== 'flow';
        byId('wb-copy-tsv').hidden = state.wbOut !== 'results' || !state.wbQueryResult;
        byId('wb-export-csv').hidden = state.wbOut !== 'results' || !state.wbQueryResult;
        const body = byId('wb-lower-body');

        if (state.wbOut === 'results') {
          const main = el('div', null, 'wb-lower-main flush');
          if (state.wbQueryError) {
            const card = el('div', null, 'wb-error-card');
            const head = el('div', null, 'wb-error-head');
            const isLockedErr = state.wbQueryErrorStatus === 403 || /locked/i.test(state.wbQueryError);
            head.append(el('span', isLockedErr ? 'Catalog Locked' : 'Query Error'));
            const headActs = el('div', null, 'toolbar');
            if (isLockedErr) {
              const ub = el('button', 'Unlock', 'btn capsule prominent sm'); ub.type = 'button';
              ub.addEventListener('click', () => openUnlockDrawer({
                reason: 'Unlock this session to query tenant catalogs.',
                onUnlocked: () => {
                  state.memUnlocked = true;
                  state.memLockedCols = [];
                  colCache.clear();
                  loadWbCatalog();
                  runWbSQL();
                },
              }));
              headActs.append(ub);
            }
            const copyBtn = el('button', 'Copy Error', 'btn capsule sm'); copyBtn.type = 'button';
            copyBtn.addEventListener('click', () => copyText(state.wbQueryError, 'Copied error'));
            headActs.append(copyBtn);
            head.append(headActs);
            card.append(head, el('pre', state.wbQueryError, 'wb-error-msg'));
            main.append(card);
            body.replaceChildren(main);
            return;
          }
          const r = state.wbQueryResult;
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
          const wrap = el('div', null, 'wb-lower-main');
          const d = state.wbDiff;
          if (!d) { emptyBox(wrap, 'No format diff yet', 'Click Format or press Cmd+Shift+F.'); body.replaceChildren(wrap); return; }
          const bar = el('div', null, 'toolbar'); bar.style.marginBottom = '10px';
          const changed = String(d.compiled || '').trim() !== String(d.orig || '').trim();
          const applyBtn = el('button', changed ? 'Apply to Editor' : 'Already Normalized', 'btn prominent sm'); applyBtn.type = 'button'; applyBtn.disabled = !changed;
          applyBtn.addEventListener('click', () => {
            byId('wb-textarea').value = d.compiled;
            state.wbTabs[state.wbTabIdx].sql = d.compiled;
            saveWbTabs(); syncHighlight();
            state.wbDiff = { orig: d.compiled, compiled: d.compiled };
            toast('Applied compiled SQL to editor');
            renderWbLower();
          });
          bar.append(applyBtn);
          const grid = el('div', null, 'diff-grid');
          const p1 = el('div'); p1.append(el('div', 'ArisooSQL source', 'kv-k'), el('pre', d.orig, 'sql-preview'));
          const p2 = el('div'); p2.append(el('div', 'Compiled DuckDB SQL', 'kv-k'), el('pre', d.compiled, 'sql-preview'));
          grid.append(p1, p2);
          wrap.append(bar, grid);
          body.replaceChildren(wrap);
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
        const opCard = el('aside', null, 'op-insp');
        opCard.replaceChildren(buildOperatorCard(flat[state.wbOpIdx], sumT));

        if (state.wbOut === 'tree') {
          const compact = isMobile();
          flat.forEach((item, idx) => {
            const nm = opName(item.node), up = nm.toUpperCase();
            const cls = (up.includes('SCAN') || up.includes('DUCKDB_')) ? 'scan' : up.includes('JOIN') ? 'join' : (up.includes('GROUP') || up.includes('AGG')) ? 'agg' : up.includes('FILTER') ? 'filter' : '';
            const b = el('button', null, 'exp-row' + (idx === state.wbOpIdx ? ' sel' : '')); b.type = 'button';
            const left = el('div', null, 'exp-tree-cell');
            const ind = el('span'); ind.style.paddingLeft = (item.depth * (compact ? 10 : 18)) + 'px'; ind.style.display = 'inline-flex';
            if (item.depth > 0) ind.append(el('span', null, 'exp-elbow'));
            left.append(ind, el('span', nm, 'exp-op ' + cls), el('span', opNote(item.node), 'exp-note'));
            const rn = opRows(item.node), tm = opTime(item.node);
            const rCol = el('div', rn != null ? fmtCompact(rn) + ' rows' : '-', 'muted num'); rCol.style.textAlign = compact ? 'left' : 'right'; rCol.style.fontSize = 'var(--text-sub)';
            const tc = el('div'); tc.style.display = 'flex'; tc.style.alignItems = 'center'; tc.style.gap = '8px'; tc.style.justifyContent = 'flex-end';
            const bar = el('div', null, 'exp-bar'); const fill = el('div', null, 'exp-fill' + (tm > 0 && tm === maxT ? ' hot' : ''));
            fill.style.width = (tm > 0 ? Math.max(5, Math.round((tm / maxT) * 100)) : 3) + '%'; bar.append(fill);
            tc.append(bar, el('span', tm > 0 ? (tm * 1000).toFixed(2) + ' ms' : '-', 'num'));
            if (compact) {
              const metrics = el('div', null, 'exp-metrics');
              metrics.append(rCol, tc);
              b.append(left, metrics);
            } else {
              b.append(left, rCol, tc);
            }
            b.addEventListener('click', () => {
              state.wbOpIdx = idx;
              renderWbLower();
              if (isCompact()) openSheet('Operator Details', buildOperatorCard(item, sumT), { restoreFocus: b, kind: 'wb-op' });
            });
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
              const lt = svgEl('text', { x: (vx + c.x) / 2, y: c.y + rowH / 2 - 5, 'text-anchor': 'middle', class: 'r-meta' });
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
            g.addEventListener('click', () => {
              state.wbOpIdx = i;
              renderWbLower();
              if (isCompact()) openSheet('Operator Details', buildOperatorCard(r, sumT), { restoreFocus: g, kind: 'wb-op' });
            });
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

      // Quote/comment-aware SQL statement splitter (handles '...', "...", --, nested /* */, $$...$$)
      function splitSqlStatements(sql) {
        const src = String(sql || '');
        const len = src.length;
        const stmts = [];
        let start = 0;
        let i = 0;
        let hasCode = false;

        const pushStmt = endIdx => {
          const raw = src.slice(start, endIdx);
          if (hasCode && raw.trim()) {
            let ts = start;
            while (ts < endIdx && /\s/.test(src[ts])) ts++;
            let te = endIdx;
            while (te > ts && /\s/.test(src[te - 1])) te--;
            stmts.push({ start, end: endIdx, trimStart: ts, trimEnd: te, text: src.slice(ts, te) });
          }
          start = endIdx + 1;
          hasCode = false;
        };

        while (i < len) {
          const ch = src[i];
          const nx = src[i + 1];
          // Line comment
          if (ch === '-' && nx === '-') {
            i += 2;
            while (i < len && src[i] !== '\n') i++;
            continue;
          }
          // Block comment (supports nesting)
          if (ch === '/' && nx === '*') {
            let depth = 1;
            i += 2;
            while (i < len && depth > 0) {
              if (src[i] === '/' && src[i + 1] === '*') { depth++; i += 2; }
              else if (src[i] === '*' && src[i + 1] === '/') { depth--; i += 2; }
              else i++;
            }
            continue;
          }
          // Single-quoted string with '' escape
          if (ch === "'") {
            hasCode = true;
            i++;
            while (i < len) {
              if (src[i] === "'") {
                if (src[i + 1] === "'") { i += 2; continue; }
                i++; break;
              }
              i++;
            }
            continue;
          }
          // Double-quoted identifier with "" escape
          if (ch === '"') {
            hasCode = true;
            i++;
            while (i < len) {
              if (src[i] === '"') {
                if (src[i + 1] === '"') { i += 2; continue; }
                i++; break;
              }
              i++;
            }
            continue;
          }
          // Dollar-quoted string ($tag$...$tag$)
          if (ch === '$') {
            const m = src.slice(i).match(/^\$([A-Za-z_][A-Za-z0-9_]*)?\$/);
            if (m) {
              const delim = m[0];
              hasCode = true;
              i += delim.length;
              const closeIdx = src.indexOf(delim, i);
              i = closeIdx >= 0 ? closeIdx + delim.length : len;
              continue;
            }
          }
          if (ch === ';') {
            pushStmt(i);
            i++;
            continue;
          }
          if (!/\s/.test(ch)) hasCode = true;
          i++;
        }
        pushStmt(len);
        return stmts;
      }

      function resolveWbStatement(ta) {
        const src = ta ? ta.value : '';
        const stmts = splitSqlStatements(src);
        const selStart = ta ? (ta.selectionStart || 0) : 0;
        const selEnd = ta ? (ta.selectionEnd || 0) : 0;
        if (selStart !== selEnd) {
          const picked = src.slice(selStart, selEnd).trim();
          if (picked) {
            return { sql: picked, isSelection: true, index: 0, total: stmts.length };
          }
        }
        if (!stmts.length) return { sql: src.trim(), isSelection: false, index: 0, total: 0 };
        let idx = stmts.findIndex(s => selStart >= s.start && selStart <= s.end);
        if (idx < 0) {
          for (let k = stmts.length - 1; k >= 0; k--) {
            if (selStart >= stmts[k].start) { idx = k; break; }
          }
        }
        if (idx < 0) idx = 0;
        return { sql: stmts[idx].text, isSelection: false, index: idx + 1, total: stmts.length };
      }

      function syncWbStmtBadge() {
        const badge = byId('wb-stmt-badge');
        const ta = byId('wb-textarea');
        if (!badge || !ta) return;
        const resolved = resolveWbStatement(ta);
        if (resolved.isSelection) {
          badge.textContent = 'Sel';
          badge.title = 'Running selected SQL text';
          badge.hidden = false;
        } else if (resolved.total > 1) {
          badge.textContent = `Stmt ${resolved.index}/${resolved.total}`;
          badge.title = `Executing statement ${resolved.index} of ${resolved.total} at cursor`;
          badge.hidden = false;
        } else {
          badge.hidden = true;
        }
      }

      async function runWbSQL() {
        const ta = byId('wb-textarea');
        const resolved = resolveWbStatement(ta);
        const sql = resolved.sql;
        if (!sql) { toast('No SQL statement to execute', true); return; }
        byId('wb-receipt').textContent = resolved.isSelection
          ? 'Running selection…'
          : (resolved.total > 1 ? `Running Stmt ${resolved.index}/${resolved.total}…` : 'Running…');
        byId('sql-completions').hidden = true;
        state.wbQueryError = null;
        try {
          const payload = { sql, max_rows: Number(state.wbLimit) || 100 };
          if (state.wbCatalog) payload.catalog = state.wbCatalog;
          const res = await api('sql', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(payload) });
          state.wbQueryResult = res; state.wbSortCol = -1; state.wbOut = 'results';
          const eng = (state.health?.storage_engine || 'ducklake') + '/' + (state.wbCatalog || state.health?.catalog_alias || 'lake');
          const prefix = resolved.isSelection ? 'Sel · ' : (resolved.total > 1 ? `Stmt ${resolved.index}/${resolved.total} · ` : '');
          byId('wb-receipt').textContent = `${prefix}${res.returnedRows} rows · ${fmtDur(res.elapsedMs)} · ${eng}${res.estimatedBytes ? ' · ' + fmtBytes(res.estimatedBytes) : ''}`;
          renderWbLower();
        } catch (e) {
          state.wbQueryResult = null;
          state.wbQueryError = e.message || 'Database error';
          state.wbQueryErrorStatus = e?.status || null;
          state.wbOut = 'results';
          byId('wb-receipt').textContent = 'Error';
          renderWbLower();
        }
      }
      async function runWbFormat(apply) {
        const sql = byId('wb-textarea').value;
        try {
          const res = await api('sql/compile', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ sql }) });
          const changed = String(res.sql || '').trim() !== sql.trim();
          state.wbDiff = { orig: sql, compiled: res.sql };
          state.wbOut = 'diff';
          byId('wb-receipt').textContent = changed ? 'Format diff ready.' : 'Already normalized.';
          if (apply && changed) { byId('wb-textarea').value = res.sql; state.wbTabs[state.wbTabIdx].sql = res.sql; saveWbTabs(); syncHighlight(); syncWbStmtBadge(); }
          renderWbLower();
        } catch (e) { toast(e.message, true); }
      }
      async function runWbExplain(analyze, outMode = 'tree') {
        const ta = byId('wb-textarea');
        const resolved = resolveWbStatement(ta);
        const sql = resolved.sql || 'SELECT table_schema, count(*) AS cnt FROM information_schema.tables GROUP BY 1';
        byId('wb-receipt').textContent = analyze ? 'Analyzing…' : 'Planning…';
        try {
          const payload = { sql, analyze: Boolean(analyze) };
          if (state.wbCatalog) payload.catalog = state.wbCatalog;
          const res = await api('sql/explain', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(payload) });
          state.wbExplainResult = res; state.wbOpIdx = 0; state.wbOut = outMode;
          const prefix = resolved.isSelection ? 'Sel · ' : (resolved.total > 1 ? `Stmt ${resolved.index}/${resolved.total} · ` : '');
          byId('wb-receipt').textContent = `${prefix}${analyze ? 'Analyzed' : 'Planned'} in ${fmtDur(res.elapsedMs)}`;
          renderWbLower();
        } catch (e) {
          state.wbQueryError = e.message || 'Explain error';
          state.wbQueryErrorStatus = e?.status || null;
          state.wbOut = 'results';
          byId('wb-receipt').textContent = 'Error';
          renderWbLower();
        }
      }

      // OpenIDEA-style context-aware, caret-positioned SQL autocomplete
      const SQL_KW_LIST = [...SQL_KW].sort();
      const SQL_FN_LIST = [...SQL_FN].sort();
      let compTimer;
      let compColReq = 0;

      function getCaretCoords(ta, pos) {
        const mirror = byId('wb-caret-mirror');
        if (!mirror) return { left: 16, top: 36 };
        const text = ta.value.slice(0, pos);
        const marker = el('span', '|');
        mirror.replaceChildren(document.createTextNode(text), marker, document.createTextNode(' '));
        const left = marker.offsetLeft - ta.scrollLeft;
        const top = marker.offsetTop - ta.scrollTop + 22;
        return { left, top };
      }

      function positionCompPop() {
        const pop = byId('sql-completions'), ta = byId('wb-textarea'), wrap = byId('wb-code-wrap');
        if (!pop || !ta || !wrap || pop.hidden) return;
        const coords = getCaretCoords(ta, ta.selectionStart);
        const maxLeft = Math.max(8, wrap.clientWidth - Math.min(340, wrap.clientWidth - 16) - 8);
        const left = Math.max(8, Math.min(maxLeft, coords.left));
        let top = coords.top;
        if (top + 220 > wrap.clientHeight && coords.top - 230 > 8) {
          top = Math.max(8, coords.top - 230);
        } else {
          top = Math.max(8, Math.min(wrap.clientHeight - 60, top));
        }
        pop.style.left = left + 'px';
        pop.style.top = top + 'px';
      }

      function parseTableRefs(sql) {
        const refs = [];
        const re = /\b(?:FROM|JOIN)\s+("?(?:[A-Za-z_][\w$]*)"?\.)?("?(?:[A-Za-z_][\w$]*)"?)(?:\s+(?:AS\s+)?([A-Za-z_][\w$]*))?/gi;
        let m;
        while ((m = re.exec(sql)) !== null) {
          const schema = m[1] ? m[1].slice(0, -1).replaceAll('"', '') : '';
          const table = m[2].replaceAll('"', '');
          const aliasRaw = m[3] ? m[3].toUpperCase() : '';
          const alias = (m[3] && !SQL_RESERVED.has(aliasRaw)) ? m[3] : '';
          refs.push({ schema, table, alias });
        }
        return refs;
      }

      function applyCompletion(item) {
        const ta = byId('wb-textarea'), pop = byId('sql-completions');
        if (!ta || !item) return;
        ta.setRangeText(item.insert, item.end - item.tokLen, item.end, 'end');
        if (item.cursorOffset) {
          const p = ta.selectionStart + item.cursorOffset;
          ta.setSelectionRange(p, p);
        }
        state.wbTabs[state.wbTabIdx].sql = ta.value;
        saveWbTabs();
        syncHighlight();
        pop.hidden = true;
        state.compHits = [];
        state.compIdx = -1;
        ta.focus();
      }

      function renderCompPop() {
        const pop = byId('sql-completions');
        if (!state.compHits.length) { pop.hidden = true; return; }
        pop.replaceChildren(...state.compHits.map((it, i) => {
          const b = el('button', null, 'wb-comp-item' + (i === state.compIdx ? ' active' : ''));
          b.type = 'button';
          b.setAttribute('role', 'option');
          b.setAttribute('aria-selected', String(i === state.compIdx));
          const kind = el('span', it.kind.toUpperCase(), 'comp-kind ' + it.kind);
          const lbl = el('span', it.label, 'comp-lbl');
          b.append(kind, lbl);
          if (it.meta) b.append(el('span', it.meta, 'comp-meta'));
          b.addEventListener('mousedown', ev => { ev.preventDefault(); applyCompletion(it); });
          return b;
        }));
        pop.hidden = false;
        positionCompPop();
        const activeBtn = pop.children[state.compIdx];
        if (activeBtn && activeBtn.scrollIntoView) activeBtn.scrollIntoView({ block: 'nearest' });
      }

      async function suggestComp(force = false) {
        const ta = byId('wb-textarea'), pop = byId('sql-completions');
        const req = ++compColReq;
        const end = ta.selectionStart;
        const sql = ta.value;
        const before = sql.slice(0, end);
        const tokMatch = before.match(/([A-Za-z0-9_."$]*)$/);
        const rawTok = tokMatch ? tokMatch[1] : '';
        if (!force && rawTok.length < 1) { pop.hidden = true; state.compHits = []; state.compIdx = -1; return; }

        const hits = [];
        const pushUnique = (seen, item) => {
          const key = item.kind + ':' + item.label.toLowerCase();
          if (seen.has(key)) return;
          seen.add(key);
          hits.push(item);
        };
        const seen = new Set();

        const dotIdx = rawTok.lastIndexOf('.');
        if (dotIdx >= 0) {
          const prefix = rawTok.slice(0, dotIdx).replaceAll('"', '');
          const prefixL = prefix.toLowerCase();
          const after = rawTok.slice(dotIdx + 1).replaceAll('"', '');
          const afterL = after.toLowerCase();
          const tokLen = after.length;

          // Case 1: schema. -> tables in schema
          const schemaObj = state.catalogTree.find(s => s.name.toLowerCase() === prefixL);
          if (schemaObj) {
            schemaObj.tables
              .filter(t => !afterL || t.name.toLowerCase().includes(afterL))
              .sort((a, b) => Number(b.name.toLowerCase().startsWith(afterL)) - Number(a.name.toLowerCase().startsWith(afterL)) || a.name.localeCompare(b.name))
              .slice(0, 18)
              .forEach(t => pushUnique(seen, {
                kind: 'tbl',
                label: t.name,
                meta: schemaObj.name,
                insert: formatSqlIdent(t.name),
                tokLen,
                end,
              }));
          }

          // Case 2: table. or alias. -> columns
          const refs = parseTableRefs(sql);
          const matchedRef = refs.find(r => r.alias.toLowerCase() === prefixL || r.table.toLowerCase() === prefixL);
          let colSchema = matchedRef?.schema || '';
          let colTable = matchedRef?.table || '';
          if (!colTable) {
            for (const s of state.catalogTree) {
              const found = s.tables.find(t => t.name.toLowerCase() === prefixL);
              if (found) { colSchema = s.name; colTable = found.name; break; }
            }
          }
          if (colTable) {
            if (!colSchema) {
              for (const s of state.catalogTree) {
                if (s.tables.some(t => t.name.toLowerCase() === colTable.toLowerCase())) { colSchema = s.name; break; }
              }
            }
            if (colSchema) {
              try {
                const det = await fetchCols(colSchema, colTable);
                if (req !== compColReq) return;
                (det?.columns || [])
                  .filter(c => !afterL || c.name.toLowerCase().includes(afterL))
                  .slice(0, 20)
                  .forEach(c => pushUnique(seen, {
                    kind: 'col',
                    label: c.name,
                    meta: c.type,
                    insert: formatSqlIdent(c.name),
                    tokLen,
                    end,
                  }));
              } catch (_) {}
            }
          }

          state.compHits = hits.slice(0, 20);
          state.compIdx = state.compHits.length ? 0 : -1;
          renderCompPop();
          return;
        }

        const q = rawTok.toLowerCase();
        const tokLen = rawTok.length;
        const clauseBefore = before.slice(0, end - tokLen).trimEnd().toUpperCase();
        const prevWord = (clauseBefore.match(/([A-Z_]+)$/) || [''])[1];
        const wantsTable = ['FROM', 'JOIN', 'INTO', 'UPDATE', 'DESCRIBE', 'TABLE', 'SUMMARIZE'].includes(prevWord);
        const wantsCol = ['SELECT', 'WHERE', 'ON', 'AND', 'OR', 'HAVING', 'SET', 'BY', 'DISTINCT'].includes(prevWord)
          || /\b(SELECT|WHERE|GROUP\s+BY|ORDER\s+BY|HAVING)\b[^;]*$/i.test(before.slice(0, end - tokLen));

        const score = (name) => {
          const l = name.toLowerCase();
          if (!q) return 2;
          if (l.startsWith(q)) return 3;
          if (l.includes(q)) return 1;
          return 0;
        };

        const addTablesAndSchemas = () => {
          state.catalogTree.forEach(s => {
            if (score(s.name) > 0) {
              pushUnique(seen, { kind: 'schema', label: s.name, meta: `${s.tables.length}`, insert: formatSqlIdent(s.name) + '.', tokLen, end });
            }
          });
          state.catalogTree.forEach(s => {
            s.tables.forEach(t => {
              const fq = s.name + '.' + t.name;
              if (score(t.name) > 0 || (q && fq.toLowerCase().includes(q))) {
                pushUnique(seen, { kind: 'tbl', label: fq, meta: String(t.type || '').toUpperCase() === 'VIEW' ? 'VIEW' : 'TBL', insert: formatQualifiedIdent(s.name, t.name), tokLen, end });
              }
            });
          });
        };

        const addColumnsFromRefs = async () => {
          const refs = parseTableRefs(sql).slice(0, 3);
          for (const ref of refs) {
            let sc = ref.schema;
            if (!sc) {
              const found = state.catalogTree.find(s => s.tables.some(t => t.name.toLowerCase() === ref.table.toLowerCase()));
              if (found) sc = found.name;
            }
            if (!sc) continue;
            try {
              const det = await fetchCols(sc, ref.table);
              if (req !== compColReq) return;
              (det?.columns || []).forEach(c => {
                if (score(c.name) > 0) {
                  pushUnique(seen, { kind: 'col', label: c.name, meta: ref.alias || ref.table, insert: formatSqlIdent(c.name), tokLen, end });
                }
              });
            } catch (_) {}
          }
        };

        const addKeywordsAndFns = () => {
          SQL_KW_LIST.filter(k => score(k) > 0).sort((a, b) => score(b) - score(a) || a.localeCompare(b)).slice(0, 14)
            .forEach(k => pushUnique(seen, { kind: 'kw', label: k, meta: '', insert: k, tokLen, end }));
          SQL_FN_LIST.filter(fn => score(fn) > 0).sort((a, b) => score(b) - score(a) || a.localeCompare(b)).slice(0, 10)
            .forEach(fn => pushUnique(seen, { kind: 'fn', label: fn.toLowerCase() + '()', meta: 'fn', insert: fn.toLowerCase() + '()', cursorOffset: -1, tokLen, end }));
        };

        if (wantsTable) {
          addTablesAndSchemas();
          addKeywordsAndFns();
        } else if (wantsCol) {
          await addColumnsFromRefs();
          if (req !== compColReq) return;
          addKeywordsAndFns();
          addTablesAndSchemas();
        } else {
          addKeywordsAndFns();
          addTablesAndSchemas();
        }

        // Rank prefix matches first
        hits.sort((a, b) => {
          const sa = score(a.label), sb = score(b.label);
          if (sb !== sa) return sb - sa;
          return 0;
        });

        state.compHits = hits.slice(0, 18);
        state.compIdx = state.compHits.length ? 0 : -1;
        renderCompPop();
      }

      byId('wb-textarea').addEventListener('input', () => { state.wbTabs[state.wbTabIdx].sql = byId('wb-textarea').value; saveWbTabs(); syncHighlight(); syncWbStmtBadge(); clearTimeout(compTimer); compTimer = setTimeout(() => suggestComp(false), 60); });
      byId('wb-textarea').addEventListener('click', syncWbStmtBadge);
      byId('wb-textarea').addEventListener('keyup', syncWbStmtBadge);
      document.addEventListener('selectionchange', () => {
        if (document.activeElement === byId('wb-textarea')) syncWbStmtBadge();
      });
      byId('wb-textarea').addEventListener('scroll', () => { byId('wb-pre').scrollTop = byId('wb-textarea').scrollTop; byId('wb-pre').scrollLeft = byId('wb-textarea').scrollLeft; positionCompPop(); });
      byId('wb-textarea').addEventListener('blur', () => { setTimeout(() => { byId('sql-completions').hidden = true; }, 120); });
      byId('wb-textarea').addEventListener('keydown', e => {
        const cmd = e.metaKey || e.ctrlKey;
        const pop = byId('sql-completions');
        if ((e.ctrlKey && e.code === 'Space') || (cmd && e.shiftKey && e.code === 'Space')) {
          e.preventDefault();
          suggestComp(true);
          return;
        }
        if (!pop.hidden && state.compHits.length) {
          if (e.key === 'ArrowDown') { e.preventDefault(); state.compIdx = (state.compIdx + 1) % state.compHits.length; renderCompPop(); return; }
          if (e.key === 'ArrowUp') { e.preventDefault(); state.compIdx = (state.compIdx - 1 + state.compHits.length) % state.compHits.length; renderCompPop(); return; }
          if ((e.key === 'Tab' || (e.key === 'Enter' && !cmd)) && state.compIdx >= 0) {
            e.preventDefault();
            applyCompletion(state.compHits[state.compIdx]);
            return;
          }
        }
        if (e.key === 'Escape') { pop.hidden = true; state.compHits = []; state.compIdx = -1; return; }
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
      byId('wb-lower-tabs').querySelectorAll('button').forEach(b => b.addEventListener('click', () => {
        const out = b.dataset.out;
        if ((out === 'tree' || out === 'flow' || out === 'raw') && !state.wbExplainResult) {
          runWbExplain(false, out);
          return;
        }
        state.wbOut = out; renderWbLower();
      }));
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

      // 4. PIPELINES (Live trigger pulsing cell + 750ms log streaming + elapsed timer + clickable run cells)
      const isRunActive = r => Boolean(r && ['running', 'queued', 'pending'].includes(String(r.status || '').toLowerCase()));
      function stopPipeLiveRunTimer() {
        if (state.pipeLivePollId) { clearInterval(state.pipeLivePollId); state.pipeLivePollId = null; }
        if (state.pipeElapsedId && !state.pipeDetailPollId) { clearInterval(state.pipeElapsedId); state.pipeElapsedId = null; }
      }
      function stopPipeLiveTimers() {
        if (state.pipeLivePollId) { clearInterval(state.pipeLivePollId); state.pipeLivePollId = null; }
        if (state.pipeElapsedId) { clearInterval(state.pipeElapsedId); state.pipeElapsedId = null; }
        if (state.pipeDetailPollId) { clearInterval(state.pipeDetailPollId); state.pipeDetailPollId = null; }
      }
      function updateLiveElapsedUI() {
        const node = document.getElementById('pipe-live-elapsed');
        const run = state.pipeSelRun;
        if (node && run && isRunActive(run)) {
          const started = new Date(run.startedAt).getTime();
          if (Number.isFinite(started)) node.textContent = fmtDur(Math.max(0, Date.now() - started));
        }
        document.querySelectorAll('[data-live-started]').forEach(elNode => {
          const started = new Date(elNode.getAttribute('data-live-started')).getTime();
          if (Number.isFinite(started)) elNode.textContent = fmtDur(Math.max(0, Date.now() - started));
        });
      }
      function startPipelineDetailPolling(jobId) {
        if (state.pipeDetailPollId) { clearInterval(state.pipeDetailPollId); state.pipeDetailPollId = null; }
        if (!state.pipeElapsedId) state.pipeElapsedId = setInterval(updateLiveElapsedUI, 250);
        const pollDetail = async () => {
          if (state.space !== 'pipelines' || state.pipeDetailJobId !== jobId) {
            if (state.pipeDetailPollId) { clearInterval(state.pipeDetailPollId); state.pipeDetailPollId = null; }
            return;
          }
          try {
            let detail;
            try {
              detail = await api('jobs/' + encodeURIComponent(jobId) + '/detail');
            } catch (_) {
              detail = await api('jobs/' + encodeURIComponent(jobId));
            }
            if (state.pipeDetailJobId !== jobId) return;
            const dRuns = Array.isArray(detail?.runs) ? detail.runs : [];
            if (detail) {
              state.pipeDetailData = detail;
              dRuns.forEach(r => {
                if (r?.runID) state.runs = [r, ...state.runs.filter(x => x.runID !== r.runID)];
              });
            }
            const hasActive = dRuns.some(r => isRunActive(r));
            renderPipelineDetail();
            updateLiveElapsedUI();
            if (!hasActive) {
              state.pipePendingJobs.delete(jobId);
              if (state.pipeDetailPollId) { clearInterval(state.pipeDetailPollId); state.pipeDetailPollId = null; }
              if (state.pipeElapsedId && !state.pipeLivePollId) { clearInterval(state.pipeElapsedId); state.pipeElapsedId = null; }
              const [rR, fR, jR] = await Promise.allSettled([api('runs?limit=400'), api('freshness'), api('jobs')]);
              if (rR.status === 'fulfilled') state.runs = rR.value;
              if (fR.status === 'fulfilled') state.freshness = fR.value;
              if (jR.status === 'fulfilled') state.jobs = jR.value;
              if (state.pipeDetailJobId === jobId) renderPipelineDetail();
              renderPipelines();
              if (typeof renderHome === 'function') renderHome();
              updateRailDots();
            }
          } catch (_) {}
        };
        state.pipeDetailPollId = setInterval(pollDetail, 1000);
        setTimeout(pollDetail, 450);
      }
      function startLiveRunPolling(jobId, runObj) {
        stopPipeLiveRunTimer();
        if (!runObj || !runObj.runID) return;
        const runId = runObj.runID;
        if (!state.pipeElapsedId) state.pipeElapsedId = setInterval(updateLiveElapsedUI, 250);
        const pollOnce = async () => {
          if (state.space !== 'pipelines' && !(sheetState && sheetState.kind === 'pipe-insp')) {
            stopPipeLiveRunTimer();
            return;
          }
          try {
            const logData = await api('runs/' + encodeURIComponent(runId) + '/logs');
            if (!state.pipeSelRun || state.pipeSelRun.runID !== runId) {
              stopPipeLiveRunTimer();
              return;
            }
            const nextStatus = String(logData.status || state.pipeSelRun.status || '').toLowerCase();
            state.pipeLiveLog = logData;
            state.pipeSelRun = Object.assign({}, state.pipeSelRun, {
              status: nextStatus || state.pipeSelRun.status,
              durationMs: logData.elapsed_ms ?? logData.durationMs ?? state.pipeSelRun.durationMs,
              exitCode: logData.exit_code ?? logData.exitCode ?? state.pipeSelRun.exitCode,
              stdoutTail: logData.stdout ?? logData.stdoutTail ?? state.pipeSelRun.stdoutTail,
              stderrTail: logData.stderr ?? logData.stderrTail ?? state.pipeSelRun.stderrTail,
              summary: logData.summary ?? state.pipeSelRun.summary,
              errorDetail: logData.error_detail ?? logData.errorDetail ?? state.pipeSelRun.errorDetail,
              finishedAt: logData.finishedAt ?? state.pipeSelRun.finishedAt,
            });
            const pre = document.getElementById('pipe-live-log-pre');
            if (pre) {
              const nearBottom = pre.scrollHeight - pre.scrollTop - pre.clientHeight < 48;
              renderLogStreamInto(pre, state.pipeSelRun);
              if (state.pipeLogAutoFollow && nearBottom) pre.scrollTop = pre.scrollHeight;
            }
            const pdPre = document.getElementById('pd-live-log-pre');
            if (pdPre && state.pipeDetailJobId === jobId) {
              const nearBottom = pdPre.scrollHeight - pdPre.scrollTop - pdPre.clientHeight < 48;
              renderLogStreamInto(pdPre, state.pipeSelRun);
              if (state.pipeLogAutoFollow && nearBottom) pdPre.scrollTop = pdPre.scrollHeight;
            }
            updateLiveElapsedUI();
            if (!isRunActive({ status: nextStatus })) {
              stopPipeLiveRunTimer();
              state.pipePendingJobs.delete(jobId);
              const [rR, fR, jR] = await Promise.allSettled([api('runs?limit=400'), api('freshness'), api('jobs')]);
              if (rR.status === 'fulfilled') state.runs = rR.value;
              if (fR.status === 'fulfilled') state.freshness = fR.value;
              if (jR.status === 'fulfilled') state.jobs = jR.value;
              if (state.pipeDetailJobId === jobId) {
                try {
                  const detail = await api('jobs/' + encodeURIComponent(jobId) + '/detail');
                  if (detail) state.pipeDetailData = detail;
                } catch (_) {}
                renderPipelineDetail();
              }
              renderPipelines();
              if (typeof renderHome === 'function') renderHome();
              updateRailDots();
            }
          } catch (_) {
            // Transient poll errors ignored while run executes; fallback refresh runs if needed
          }
        };
        pollOnce();
        state.pipeLivePollId = setInterval(pollOnce, 750);
      }
      function renderLogStreamInto(container, run) {
        const parts = [];
        if (run?.summary) parts.push(['out', run.summary]);
        if (run?.stdoutTail) parts.push(['out', run.stdoutTail]);
        if (run?.errorDetail) parts.push(['err', run.errorDetail]);
        if (run?.stderrTail) parts.push(['err', run.stderrTail]);
        if (!parts.length) {
          container.replaceChildren(document.createTextNode(isRunActive(run) ? 'Waiting for output…' : '(no output captured)'));
          return;
        }
        const frag = document.createDocumentFragment();
        parts.forEach(([kind, txt], i) => {
          if (i > 0) frag.append(document.createTextNode('\n\n'));
          const span = el('span', txt, kind === 'err' ? 'log-err' : '');
          frag.append(span);
        });
        container.replaceChildren(frag);
      }
      async function triggerPipelineJob(job, openerEl = null) {
        const tempId = 'pending-' + Date.now();
        const optimisticRun = {
          runID: tempId,
          jobID: job.id,
          pool: job.pool,
          status: 'running',
          trigger: 'manual',
          startedAt: new Date().toISOString(),
          durationMs: 0,
          stdoutTail: 'Starting pipeline run…',
        };
        const prependDetailRun = r => {
          if (state.pipeDetailJobId === job.id) {
            if (!state.pipeDetailData) state.pipeDetailData = { job, runs: [r] };
            else {
              const cur = Array.isArray(state.pipeDetailData.runs) ? state.pipeDetailData.runs : [];
              state.pipeDetailData.runs = [r, ...cur.filter(x => x.runID !== tempId && x.runID !== r.runID)];
            }
          }
        };
        state.pipePendingJobs.add(job.id);
        state.pipeSelJobId = job.id;
        state.pipeSelRun = optimisticRun;
        state.pipeInspTab = 'logs';
        state.runs = [optimisticRun, ...state.runs];
        prependDetailRun(optimisticRun);
        renderPipelines();
        if (state.pipeDetailJobId === job.id) renderPipelineDetail();
        if (isCompact() && !state.pipeDetailJobId) {
          openSheet('Run Inspector', byId('pipe-inspector'), { borrow: true, restoreFocus: openerEl, kind: 'pipe-insp' });
        }
        stopPipeLiveRunTimer();
        if (!state.pipeElapsedId) state.pipeElapsedId = setInterval(updateLiveElapsedUI, 250);
        try {
          const raw = await api('jobs/' + encodeURIComponent(job.id) + '/trigger', { method: 'POST' });
          const run = raw?.run || raw;
          state.runs = state.runs.filter(r => r.runID !== tempId);
          if (run && run.runID) {
            state.runs = [run, ...state.runs.filter(r => r.runID !== run.runID)];
            state.pipeSelRun = run;
            prependDetailRun(run);
          }
          if (isRunActive(run)) {
            startLiveRunPolling(job.id, run);
            if (state.pipeDetailJobId === job.id) {
              renderPipelineDetail();
              startPipelineDetailPolling(job.id);
            }
            renderPipelines();
          } else {
            state.pipePendingJobs.delete(job.id);
            stopPipeLiveRunTimer();
            toast(job.id + ': ' + (run?.status || 'done'));
            if (state.pipeDetailJobId === job.id) await openPipelineDetail(job.id, true);
            else loaders.pipelines();
            if (typeof renderHome === 'function') renderHome();
          }
        } catch (err) {
          state.pipePendingJobs.delete(job.id);
          stopPipeLiveRunTimer();
          state.runs = state.runs.filter(r => r.runID !== tempId);
          if (state.pipeDetailJobId === job.id && state.pipeDetailData && Array.isArray(state.pipeDetailData.runs)) {
            state.pipeDetailData.runs = state.pipeDetailData.runs.filter(r => r.runID !== tempId);
          }
          state.pipeSelRun = {
            runID: tempId,
            jobID: job.id,
            status: 'failed',
            startedAt: optimisticRun.startedAt,
            errorDetail: err.message,
          };
          toast(err.message, true);
          renderPipelines();
          if (state.pipeDetailJobId === job.id) renderPipelineDetail();
        }
      }

      // Full-Width Searchable Run Log Viewer
      function stopLvTimers() {
        if (state.lvPollId) { clearInterval(state.lvPollId); state.lvPollId = null; }
        if (state.lvElapsedId) { clearInterval(state.lvElapsedId); state.lvElapsedId = null; }
      }
      function updateLvElapsedUI() {
        const node = byId('lv-elapsed');
        if (!node || !state.lvRun || !isRunActive(state.lvRun)) return;
        const started = new Date(state.lvRun.startedAt).getTime();
        if (Number.isFinite(started)) node.textContent = fmtDur(Math.max(0, Date.now() - started));
      }
      function buildLogLines(run) {
        const lines = [];
        const pushBlock = (stream, text) => {
          if (!text) return;
          String(text).split('\n').forEach(l => lines.push({ stream, text: l }));
        };
        if (run?.summary) pushBlock('stdout', run.summary);
        if (run?.stdoutTail) pushBlock('stdout', run.stdoutTail);
        if (run?.errorDetail) pushBlock('stderr', run.errorDetail);
        if (run?.stderrTail) pushBlock('stderr', run.stderrTail);
        return lines;
      }
      function appendHighlightedText(parent, text, needleLower, matchCounter) {
        if (!needleLower) { parent.append(document.createTextNode(text)); return; }
        const lower = text.toLowerCase();
        const nLen = needleLower.length;
        let idx = 0, pos;
        while ((pos = lower.indexOf(needleLower, idx)) !== -1) {
          if (pos > idx) parent.append(document.createTextNode(text.slice(idx, pos)));
          const hit = el('mark', text.slice(pos, pos + nLen), 'log-hit');
          hit.dataset.matchIdx = String(matchCounter.count++);
          parent.append(hit);
          idx = pos + nLen;
        }
        if (idx < text.length) parent.append(document.createTextNode(text.slice(idx)));
      }
      function syncLvActiveMatch(scrollToHit = false) {
        const body = byId('lv-body');
        if (!body) return;
        const hits = body.querySelectorAll('mark.log-hit');
        state.lvMatchCount = hits.length;
        const countEl = byId('lv-match-count');
        const prevBtn = byId('lv-prev');
        const nextBtn = byId('lv-next');
        if (!state.lvSearch.trim()) {
          if (countEl) countEl.textContent = '';
          if (prevBtn) prevBtn.disabled = true;
          if (nextBtn) nextBtn.disabled = true;
          return;
        }
        if (!hits.length) {
          if (countEl) countEl.textContent = '0 matches';
          if (prevBtn) prevBtn.disabled = true;
          if (nextBtn) nextBtn.disabled = true;
          return;
        }
        if (state.lvMatchIdx >= hits.length) state.lvMatchIdx = 0;
        if (state.lvMatchIdx < 0) state.lvMatchIdx = hits.length - 1;
        hits.forEach((h, i) => h.classList.toggle('active', i === state.lvMatchIdx));
        if (countEl) countEl.textContent = `${state.lvMatchIdx + 1}/${hits.length}`;
        if (prevBtn) prevBtn.disabled = hits.length <= 1;
        if (nextBtn) nextBtn.disabled = hits.length <= 1;
        if (scrollToHit) hits[state.lvMatchIdx]?.scrollIntoView({ block: 'center', behavior: 'smooth' });
      }
      function renderRunLogViewer(opts = {}) {
        const body = byId('lv-body');
        if (!body || !state.lvOpen) return;
        const run = state.lvRun;
        byId('lv-title').textContent = state.lvJobId || run?.jobID || 'Run Logs';
        byId('lv-run-id').textContent = run?.runID ? String(run.runID).slice(0, 12) : '';
        const stSlot = byId('lv-status-slot');
        if (stSlot) stSlot.replaceChildren(stInline(run?.status || 'unknown'));
        const liveMeta = byId('lv-live-meta');
        if (liveMeta) liveMeta.hidden = !isRunActive(run);
        updateLvElapsedUI();

        byId('lv-streams')?.querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.stream === state.lvStream));
        byId('lv-wrap')?.setAttribute('aria-pressed', String(state.lvWrap));
        byId('lv-autoscroll')?.setAttribute('aria-pressed', String(state.lvAutoScroll));
        body.classList.toggle('nowrap', !state.lvWrap);

        const allLines = buildLogLines(run);
        const filtered = state.lvStream === 'all' ? allLines : allLines.filter(l => l.stream === state.lvStream);
        if (!filtered.length) {
          emptyBox(body, isRunActive(run) ? 'Waiting for log output…' : 'No log lines captured', state.lvStream === 'all' ? 'This run has not produced stdout or stderr output yet.' : `No ${state.lvStream} lines for this run.`);
          syncLvActiveMatch(false);
          return;
        }
        const needle = state.lvSearch.trim().toLowerCase();
        const matchCounter = { count: 0 };
        const frag = document.createDocumentFragment();
        const wasNearBottom = body.scrollHeight - body.scrollTop - body.clientHeight < 60;
        filtered.forEach((entry, i) => {
          const row = el('div', null, 'log-line ' + entry.stream);
          const ln = el('span', String(i + 1), 'log-ln');
          const txt = el('span', null, 'log-txt');
          appendHighlightedText(txt, entry.text, needle, matchCounter);
          row.append(ln, txt);
          frag.append(row);
        });
        body.replaceChildren(frag);
        syncLvActiveMatch(Boolean(opts.scrollToMatch));
        if (!needle && state.lvAutoScroll && (opts.forceBottom || wasNearBottom || isRunActive(run))) {
          body.scrollTop = body.scrollHeight;
        }
      }
      function openRunLogViewer(jobId, runObj) {
        if (!runObj) return;
        stopLvTimers();
        state.lvRestoreFocus = document.activeElement;
        state.lvOpen = true;
        state.lvJobId = jobId || runObj.jobID || '';
        state.lvRun = Object.assign({}, runObj);
        state.lvMatchIdx = 0;
        const bg = byId('log-viewer-bg');
        if (bg) bg.hidden = false;
        const searchEl = byId('lv-search');
        if (searchEl) searchEl.value = state.lvSearch;
        renderRunLogViewer({ forceBottom: true });
        requestAnimationFrame(() => byId('lv-close')?.focus());

        const runId = runObj.runID;
        const fetchLogs = async () => {
          if (!state.lvOpen || !runId || String(runId).startsWith('pending-')) return;
          try {
            const logData = await api('runs/' + encodeURIComponent(runId) + '/logs');
            if (!state.lvOpen || state.lvRun?.runID !== runId) return;
            const nextStatus = String(logData.status || state.lvRun.status || '').toLowerCase();
            state.lvRun = Object.assign({}, state.lvRun, {
              status: nextStatus || state.lvRun.status,
              durationMs: logData.elapsed_ms ?? logData.durationMs ?? state.lvRun.durationMs,
              exitCode: logData.exit_code ?? logData.exitCode ?? state.lvRun.exitCode,
              stdoutTail: logData.stdout ?? logData.stdoutTail ?? state.lvRun.stdoutTail,
              stderrTail: logData.stderr ?? logData.stderrTail ?? state.lvRun.stderrTail,
              summary: logData.summary ?? state.lvRun.summary,
              errorDetail: logData.error_detail ?? logData.errorDetail ?? state.lvRun.errorDetail,
              finishedAt: logData.finishedAt ?? state.lvRun.finishedAt,
            });
            renderRunLogViewer();
            if (!isRunActive({ status: nextStatus })) stopLvTimers();
          } catch (_) {}
        };
        if (runId && !String(runId).startsWith('pending-')) {
          fetchLogs();
          if (isRunActive(runObj)) {
            state.lvElapsedId = setInterval(updateLvElapsedUI, 250);
            state.lvPollId = setInterval(fetchLogs, 750);
          }
        }
      }
      function closeRunLogViewer() {
        stopLvTimers();
        state.lvOpen = false;
        const bg = byId('log-viewer-bg');
        if (bg) bg.hidden = true;
        if (state.lvRestoreFocus && typeof state.lvRestoreFocus.focus === 'function') {
          try { state.lvRestoreFocus.focus(); } catch (_) {}
        }
        state.lvRestoreFocus = null;
      }
      byId('lv-close')?.addEventListener('click', closeRunLogViewer);
      byId('log-viewer-bg')?.addEventListener('click', e => { if (e.target === byId('log-viewer-bg')) closeRunLogViewer(); });
      byId('lv-streams')?.querySelectorAll('button').forEach(b => b.addEventListener('click', () => {
        state.lvStream = b.dataset.stream;
        state.lvMatchIdx = 0;
        renderRunLogViewer();
      }));
      byId('lv-search')?.addEventListener('input', e => {
        state.lvSearch = e.target.value;
        state.lvMatchIdx = 0;
        renderRunLogViewer({ scrollToMatch: true });
      });
      byId('lv-prev')?.addEventListener('click', () => {
        if (state.lvMatchCount > 0) { state.lvMatchIdx = (state.lvMatchIdx - 1 + state.lvMatchCount) % state.lvMatchCount; syncLvActiveMatch(true); }
      });
      byId('lv-next')?.addEventListener('click', () => {
        if (state.lvMatchCount > 0) { state.lvMatchIdx = (state.lvMatchIdx + 1) % state.lvMatchCount; syncLvActiveMatch(true); }
      });
      byId('lv-wrap')?.addEventListener('click', () => { state.lvWrap = !state.lvWrap; renderRunLogViewer(); });
      byId('lv-autoscroll')?.addEventListener('click', () => { state.lvAutoScroll = !state.lvAutoScroll; renderRunLogViewer({ forceBottom: state.lvAutoScroll }); });
      byId('lv-copy')?.addEventListener('click', () => {
        const lines = buildLogLines(state.lvRun);
        const shown = state.lvStream === 'all' ? lines : lines.filter(l => l.stream === state.lvStream);
        copyText(shown.map(l => l.text).join('\n'), 'Copied logs');
      });
      byId('lv-download')?.addEventListener('click', () => {
        const lines = buildLogLines(state.lvRun);
        const shown = state.lvStream === 'all' ? lines : lines.filter(l => l.stream === state.lvStream);
        const safeJob = String(state.lvJobId || 'arisoo-run').replace(/[^a-zA-Z0-9._-]+/g, '_');
        const safeRun = String(state.lvRun?.runID || 'log').slice(0, 12);
        const url = URL.createObjectURL(new Blob([shown.map(l => `[${l.stream}] ${l.text}`).join('\n')], { type: 'text/plain;charset=utf-8' }));
        const a = el('a'); a.href = url; a.download = `${safeJob}-${safeRun}.log`; a.click(); URL.revokeObjectURL(url);
      });

      // Full-Page Pipeline Detail View
      function closePipelineDetail(skipHash = false) {
        if (state.pipeDetailPollId) { clearInterval(state.pipeDetailPollId); state.pipeDetailPollId = null; }
        state.pipeDetailJobId = null;
        state.pipeDetailData = null;
        state.pipeDetailLoading = false;
        const listView = byId('pipe-list-view');
        const detailView = byId('pipe-detail-view');
        if (detailView) detailView.hidden = true;
        if (listView) listView.hidden = false;
        if (!skipHash) syncHashRoute(false);
        renderPipelines();
      }
      async function openPipelineDetail(jobId, skipHash = false) {
        if (!jobId) return;
        if (sheetState?.kind === 'pipe-insp') closeSheet(true);
        if (!skipHash) pushNav('Pipelines', () => closePipelineDetail());
        state.pipeDetailJobId = jobId;
        state.pipeSelJobId = jobId;
        state.pipeDetailLoading = true;
        const listView = byId('pipe-list-view');
        const detailView = byId('pipe-detail-view');
        if (listView) listView.hidden = true;
        if (detailView) detailView.hidden = false;
        if (!skipHash) syncHashRoute(false);
        renderPipelineDetail();
        try {
          let detail;
          try {
            detail = await api('jobs/' + encodeURIComponent(jobId) + '/detail');
          } catch (_) {
            try {
              detail = await api('jobs/' + encodeURIComponent(jobId));
            } catch (err) {
              detail = await api('jobs?id=' + encodeURIComponent(jobId));
              if (Array.isArray(detail)) {
                const found = detail.find(x => x.id === jobId) || null;
                detail = found ? { job: found, runs: state.runs.filter(r => r.jobID === jobId).slice(0, 50) } : null;
              }
            }
          }
          if (state.pipeDetailJobId === jobId) {
            state.pipeDetailData = detail;
            state.pipeDetailLoading = false;
            renderPipelineDetail();
            if (Array.isArray(detail?.runs) && detail.runs.some(r => isRunActive(r))) {
              startPipelineDetailPolling(jobId);
            }
          }
        } catch (_) {
          if (state.pipeDetailJobId === jobId) {
            state.pipeDetailLoading = false;
            renderPipelineDetail();
          }
        }
      }
      function computeRunStatsLocal(runs) {
        const total = runs.length;
        const succeeded = runs.filter(r => r.status === 'succeeded').length;
        const failed = runs.filter(r => r.status === 'failed').length;
        const timedOut = runs.filter(r => r.status === 'timed_out').length;
        const running = runs.filter(r => isRunActive(r)).length;
        const durs = runs.map(r => Number(r.durationMs || 0)).filter(v => v > 0).sort((a, b) => a - b);
        const pct = p => durs.length ? durs[Math.min(durs.length - 1, Math.floor((durs.length - 1) * p))] : 0;
        return {
          total,
          succeeded,
          failed,
          timed_out: timedOut,
          running,
          success_rate: total ? (succeeded / total) * 100 : null,
          avg_duration_ms: durs.length ? durs.reduce((s, v) => s + v, 0) / durs.length : 0,
          p50_duration_ms: pct(0.5),
          p95_duration_ms: pct(0.95),
          last_error: runs.find(r => r.errorDetail)?.errorDetail || null,
        };
      }
      function renderPipelineDetail() {
        const host = byId('pipe-detail-view');
        if (!host || !state.pipeDetailJobId) return;
        const d = state.pipeDetailData;
        const localJob = state.jobs.find(j => j.id === state.pipeDetailJobId);
        const job = d?.job || (d?.id ? d : null) || localJob || { id: state.pipeDetailJobId, pool: '-', schedule: 'manual', enabled: true };
        const runs = Array.isArray(d?.runs) && d.runs.length
          ? d.runs
          : activeConfiguredRuns().filter(r => r.jobID === job.id).slice(0, 50);
        const mkElapsedBadge = r => {
          const b = el('span', fmtDur(Math.max(0, Date.now() - (new Date(r.startedAt).getTime() || Date.now()))), 'pipe-live-elapsed-badge');
          if (r.startedAt) b.setAttribute('data-live-started', r.startedAt);
          return b;
        };
        const stats = d?.stats || computeRunStatsLocal(runs);
        const sla = d?.sla || state.freshness.find(f => String(f.model || '').toLowerCase() === String(job.id).replace('/', '.').toLowerCase()) || null;
        const latestRun = runs[0] || null;

        const backBtn = el('button', null, 'btn capsule sm pd-back-btn');
        backBtn.type = 'button';
        const backSvg = svgEl('svg', { viewBox: '0 0 16 16', fill: 'none', stroke: 'currentColor', 'stroke-width': '1.7', 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true' });
        backSvg.append(svgEl('path', { d: 'M10 3L5 8l5 5' }), svgEl('path', { d: 'M5 8h8' }));
        backBtn.append(backSvg, el('span', 'Back to Pipelines'));
        backBtn.addEventListener('click', closePipelineDetail);

        // Header
        const head = el('div', null, 'pd-head');
        const headMain = el('div', null, 'pd-head-main');
        const titleRow = el('div', null, 'pd-title-row');
        titleRow.append(el('h1', job.id, 'pd-title'));
        if (latestRun) titleRow.append(stInline(latestRun.status));
        else titleRow.append(stInline(job.enabled === false ? 'paused' : 'idle', ''));
        const chips = el('div', null, 'pd-meta-chips');
        chips.append(el('span', 'Pool: ' + (job.pool || 'default'), 'pd-chip'));
        chips.append(el('span', job.schedule || 'manual', 'pd-chip mono'));
        if (job.kind) chips.append(el('span', job.kind, 'pd-chip'));
        if (sla) {
          const isStale = Boolean(sla.isStale ?? sla.is_stale);
          const isDis = Boolean(sla.slaDisabled ?? sla.sla_disabled);
          const maxAge = sla.maxAgeMinutes ?? sla.max_age_minutes ?? '-';
          const slaTxt = isDis ? 'SLA: Disabled' : `SLA: ${maxAge}m (${isStale ? 'stale' : 'fresh'})`;
          const slaBtn = el('button', slaTxt, 'pd-chip btn-chip ' + (isStale ? 'warn' : (isDis ? '' : 'ok')));
          slaBtn.type = 'button';
          slaBtn.addEventListener('click', () => openSLADrawer(sla.model || sla.source || job.id.replace('/', '.'), sla));
          chips.append(slaBtn);
        }
        headMain.append(titleRow, chips);
        if (job.description) headMain.append(el('p', job.description, 'pd-desc'));

        const actions = el('div', null, 'pd-actions');
        const sw = el('button', null, 'sw' + (job.enabled !== false ? ' on' : ''));
        sw.type = 'button';
        sw.setAttribute('aria-label', (job.enabled !== false ? 'Pause ' : 'Enable ') + job.id);
        sw.append(el('span', null, 'sw-track'), el('span', job.enabled !== false ? 'Enabled' : 'Paused'));
        sw.addEventListener('click', async () => {
          sw.disabled = true;
          try {
            const up = await api('jobs/' + encodeURIComponent(job.id) + '/toggle', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ enabled: job.enabled === false }) });
            job.enabled = up.enabled;
            const localJob = state.jobs.find(x => x.id === job.id);
            if (localJob) localJob.enabled = up.enabled;
            renderPipelineDetail();
            toast(job.id + (up.enabled ? ' enabled' : ' paused'));
          } catch (err) { toast(err.message, true); } finally { sw.disabled = false; }
        });
        const trigBtn = el('button', state.pipePendingJobs.has(job.id) ? 'Running…' : 'Trigger Now', 'btn capsule prominent sm');
        trigBtn.type = 'button';
        trigBtn.disabled = job.enabled === false || state.pipePendingJobs.has(job.id);
        trigBtn.addEventListener('click', async () => {
          await triggerPipelineJob(job, trigBtn);
          if (state.pipeDetailJobId === job.id) renderPipelineDetail();
        });
        actions.append(sw, trigBtn);
        head.append(headMain, actions);

        // KPI Cards
        const kpis = el('div', null, 'pd-kpis');
        const mkKpi = (k, v, s) => {
          const c = el('div', null, 'pd-kpi');
          c.append(el('span', k, 'pd-kpi-k'), el('span', v, 'pd-kpi-v num'), el('span', s, 'pd-kpi-s'));
          return c;
        };
        const rawRate = stats.success_rate;
        const ratePct = rawRate == null ? '-' : (rawRate <= 1 && rawRate > 0 ? (rawRate * 100).toFixed(1) : Number(rawRate).toFixed(1)) + '%';
        const failCount = Number(stats.failed || 0) + Number(stats.timed_out || 0);
        kpis.append(
          mkKpi('Success Rate', ratePct, `${stats.succeeded ?? 0} of ${stats.total ?? runs.length} runs`),
          mkKpi('Avg Duration', fmtDur(stats.avg_duration_ms), `P50 ${fmtDur(stats.p50_duration_ms)} · P95 ${fmtDur(stats.p95_duration_ms)}`),
          mkKpi('Total Runs', fmtNum(stats.total ?? runs.length), failCount ? `${failCount} failed / timed out` : 'Zero failures in window'),
          mkKpi('Last Run', latestRun ? relTime(latestRun.startedAt) : '-', latestRun ? latestRun.status : 'No runs recorded')
        );

        // Visual History Strip
        const stripCard = el('div', null, 'pd-strip-card');
        const stripHead = el('div', null, 'pd-strip-head');
        stripHead.append(el('h3', 'Recent Run History'), el('span', `${Math.min(40, runs.length)} most recent`, 'muted num'));
        const strip = el('div', null, 'pd-strip');
        if (runs.length) {
          runs.slice(0, 40).reverse().forEach(r => {
            const cell = el('button', null, 'pd-strip-cell ' + codeForRun(r.status));
            cell.type = 'button';
            cell.setAttribute('aria-label', `Run ${r.runID} ${r.status}`);
            cell.addEventListener('mouseenter', e => showTip(e, `${shortClock(r.startedAt)} · ${r.status} · ${fmtDur(r.durationMs)}`));
            cell.addEventListener('mouseleave', hideTip);
            cell.addEventListener('click', () => openRunLogViewer(job.id, r));
            strip.append(cell);
          });
        } else {
          strip.append(el('span', state.pipeDetailLoading ? 'Loading runs…' : 'No run history yet.', 'muted'));
        }
        stripCard.append(stripHead, strip);

        // Full Runs Table (responsive cards on mobile)
        const runsCard = el('div', null, 'pd-card pd-runs-card');
        const runsHead = el('div', null, 'pd-runs-head');
        runsHead.append(el('h3', 'Runs'), el('span', 'Click any run to open full-width logs', 'muted'));
        runsCard.append(runsHead);
        const activeDetailRun = runs.find(r => isRunActive(r)) || null;
        if (activeDetailRun) {
          const liveBar = el('div', null, 'pd-live-bar');
          const liveLeft = el('div', null, 'pd-live-left');
          liveLeft.append(el('span', null, 'live-dot run'), el('span', `Running ${String(activeDetailRun.runID || '').slice(0, 10)}`), mkElapsedBadge(activeDetailRun));
          const liveRight = el('div'); liveRight.style.display = 'flex'; liveRight.style.gap = '6px'; liveRight.style.alignItems = 'center';
          const followBtn = el('button', state.pipeLogAutoFollow ? 'Auto-follow logs: On' : 'Auto-follow logs: Off', 'btn capsule sm' + (state.pipeLogAutoFollow ? ' prominent' : ''));
          followBtn.type = 'button';
          followBtn.setAttribute('aria-pressed', String(state.pipeLogAutoFollow));
          followBtn.addEventListener('click', () => { state.pipeLogAutoFollow = !state.pipeLogAutoFollow; renderPipelineDetail(); });
          const openLogBtn = el('button', 'Open Full Logs', 'btn capsule sm');
          openLogBtn.type = 'button';
          openLogBtn.addEventListener('click', () => openRunLogViewer(job.id, activeDetailRun));
          liveRight.append(followBtn, openLogBtn);
          liveBar.append(liveLeft, liveRight);
          const pdPre = el('pre', null, 'sql-preview');
          pdPre.id = 'pd-live-log-pre';
          pdPre.style.maxHeight = '200px';
          pdPre.style.overflowY = 'auto';
          renderLogStreamInto(pdPre, (state.pipeSelRun && state.pipeSelRun.runID === activeDetailRun.runID) ? state.pipeSelRun : activeDetailRun);
          runsCard.append(liveBar, pdPre);
        }
        if (!runs.length) {
          const empty = el('div', state.pipeDetailLoading ? 'Loading runs…' : 'No runs found for this pipeline.', 'empty-state');
          runsCard.append(empty);
        } else if (isMobile()) {
          const rc = el('div', null, 'pd-run-cards');
          runs.forEach(r => {
            const card = el('div', null, 'pipe-card click');
            const top = el('div', null, 'pipe-card-top');
            top.append(stInline(r.status), isRunActive(r) ? mkElapsedBadge(r) : el('span', fmtDur(r.durationMs), 'mono num muted'));
            const meta = el('div', null, 'pipe-card-meta');
            meta.append(el('span', `${String(r.runID || '').slice(0, 10)} · ${relTime(r.startedAt)}`, 'mono'), el('span', r.trigger || 'manual', 'dim'));
            card.append(top, meta);
            card.addEventListener('click', () => openRunLogViewer(job.id, r));
            rc.append(card);
          });
          runsCard.append(rc);
        } else {
          const sc = el('div', null, 'pd-runs-scroll');
          const tbl = el('table', null, 'dt');
          const hr = tbl.createTHead().insertRow();
          ['Run ID', 'Status', 'Started', 'Duration', 'Exit', 'Trigger', 'Logs'].forEach(h => hr.append(el('th', h)));
          const tb = tbl.createTBody();
          runs.forEach(r => {
            const tr = tb.insertRow(); tr.className = 'click';
            const tdSt = tr.insertCell(); tdSt.append(stInline(r.status));
            const tdDur = tr.insertCell();
            if (isRunActive(r)) tdDur.append(mkElapsedBadge(r));
            else { tdDur.className = 'num'; tdDur.textContent = fmtDur(r.durationMs); }
            const tdBtn = tr.insertCell();
            const lb = el('button', 'Logs', 'btn capsule sm'); lb.type = 'button';
            lb.addEventListener('click', e => { e.stopPropagation(); openRunLogViewer(job.id, r); });
            tdBtn.append(lb);
            tr.replaceChildren(
              el('td', String(r.runID || '').slice(0, 12), 'mono'),
              tdSt,
              el('td', r.startedAt ? new Date(r.startedAt).toLocaleString() : '-', 'muted num'),
              tdDur,
              el('td', r.exitCode == null ? '-' : String(r.exitCode), 'mono dim'),
              el('td', r.trigger || '-', 'muted'),
              tdBtn
            );
            tr.addEventListener('click', () => openRunLogViewer(job.id, r));
          });
          sc.append(tbl);
          runsCard.append(sc);
        }

        // Relations & Config Grid
        const grid = el('div', null, 'pd-grid');
        const relCard = el('div', null, 'pd-card');
        relCard.append(el('h3', 'Dependencies & Related Assets'));
        const up = d?.upstream || job.dependsOn || [];
        const down = d?.downstream || [];
        const assets = d?.related_assets || d?.assets || [];
        const addChipGroup = (label, items, onClick) => {
          const line = el('div', null, 'hop-line');
          line.append(el('span', label + ':', 'kv-k'));
          if (!items.length) line.append(el('span', 'None', 'dim'));
          items.forEach(id => {
            const b = el('button', String(id), 'hop-chip'); b.type = 'button';
            b.addEventListener('click', () => onClick(String(id)));
            line.append(b);
          });
          relCard.append(line);
        };
        addChipGroup('Upstream', up, id => openPipelineDetail(id));
        addChipGroup('Downstream', down, id => openPipelineDetail(id));
        const assetChipLine = el('div', null, 'hop-line');
        assetChipLine.append(el('span', 'Assets:', 'kv-k'));
        if (!assets.length) assetChipLine.append(el('span', 'None', 'dim'));
        assets.forEach(item => {
          const assetId = typeof item === 'string' ? item : String(item?.name || item?.source || '');
          if (!assetId) return;
          const staleSuffix = (typeof item === 'object' && item?.is_stale) ? ' (stale)' : '';
          const b = el('button', assetId + staleSuffix, 'hop-chip'); b.type = 'button';
          b.addEventListener('click', () => {
            state.assetDomain = assetId.includes('.') ? assetId.split('.')[0] : 'all';
            state.assetSelected = assetId;
            state.assetSub = 'graph';
            switchSpace('assets');
          });
          assetChipLine.append(b);
        });
        relCard.append(assetChipLine);

        const cfgCard = el('div', null, 'pd-card');
        cfgCard.append(el('h3', 'Configuration'));
        const kvs = el('div', null, 'kv-rows');
        const cmdText = job.command
          ? (Array.isArray(job.args) && job.args.length ? `${job.command} ${job.args.join(' ')}` : job.command)
          : (job.command_summary || job.summary || '-');
        const cfgRows = [
          ['Kind', job.kind || '-'],
          ['Pool', job.pool || 'default'],
          ['Schedule', job.schedule || 'manual'],
          ['Timezone', job.timezone || 'local'],
          ['Timeout', job.timeoutSeconds ? job.timeoutSeconds + 's' : (job.timeout_seconds ? job.timeout_seconds + 's' : '-')],
          ['Retries', job.max_retries != null ? `${job.max_retries} (backoff ${job.retry_backoff_seconds ?? 0}s)` : '-'],
          ['Command', cmdText],
        ];
        if (job.tenant) cfgRows.splice(1, 0, ['Tenant', job.tenant]);
        const secKeys = Array.isArray(job.secret_keys) ? job.secret_keys : Object.keys(job.secretEnvMap || {});
        if (secKeys.length) cfgRows.push(['Secrets', secKeys.join(', ')]);
        cfgRows.forEach(([k, v]) => {
          const r = el('div', null, 'kv-row');
          const vv = el('span', v, 'kv-v mono'); vv.title = v;
          r.append(el('span', k, 'kv-k'), vv);
          kvs.append(r);
        });
        cfgCard.append(kvs);
        grid.append(relCard, cfgCard);

        host.replaceChildren(backBtn, head, kpis, stripCard, runsCard, grid);
      }

      function renderPipeInspector(byJob) {
        const insp = byId('pipe-inspector');
        const job = state.jobs.find(j => j.id === state.pipeSelJobId);
        if (!job) { emptyBox(insp, 'Run Inspector', 'Click any pipeline row or run cell to inspect logs.'); return; }
        const run = (state.pipeSelRun && state.pipeSelRun.jobID === job.id) ? state.pipeSelRun : ((byJob.get(job.id) || [])[0] || null);
        const parts = [el('div', job.id, 'insp-name')];
        if (run) {
          const stRow = el('div'); stRow.style.display = 'flex'; stRow.style.alignItems = 'center'; stRow.style.justifyContent = 'space-between'; stRow.style.gap = '8px';
          stRow.append(stInline(run.status));
          if (isRunActive(run)) {
            const live = el('span', null, 'run-live-meta');
            const elapsed = el('span', fmtDur(Math.max(0, Date.now() - new Date(run.startedAt).getTime())), 'mono');
            elapsed.id = 'pipe-live-elapsed';
            live.append(el('span', 'Live'), elapsed);
            stRow.append(live);
          }
          parts.push(stRow);
        }
        const kv = el('div', null, 'kv-rows');
        [['Pool', job.pool || '-'], ['Schedule', job.schedule || 'manual'], ['Duration', run ? (isRunActive(run) ? 'running…' : fmtDur(run.durationMs)) : '-'], ['Started', run?.startedAt ? new Date(run.startedAt).toLocaleString() : '-'], ['Exit code', run?.exitCode == null ? '-' : String(run.exitCode)]].forEach(([k, v]) => {
          const r = el('div', null, 'kv-row'); r.append(el('span', k, 'kv-k'), el('span', v, 'kv-v mono')); kv.append(r);
        });
        parts.push(kv);
        if (run) {
          const seg = el('div', null, 'capsule-group glass seg');
          const pane = el('div');
          const drawSub = sub => {
            state.pipeInspTab = sub;
            seg.querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.sub === sub));
            if (sub === 'logs') {
              const pre = el('pre', '', 'log-lines');
              pre.id = 'pipe-live-log-pre';
              renderLogStreamInto(pre, run);
              pane.replaceChildren(pre);
            } else if (sub === 'timeline') {
              const items = (byJob.get(job.id) || []).slice(0, 12);
              if (!items.length) { pane.replaceChildren(el('div', 'No timeline runs yet.', 'muted')); return; }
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
        const detailBtn = el('button', 'Details', 'btn sm'); detailBtn.type = 'button';
        detailBtn.addEventListener('click', () => openPipelineDetail(job.id));
        foot.append(detailBtn);
        if (run) {
          const expLogs = el('button', 'Expand Logs', 'btn sm'); expLogs.type = 'button';
          expLogs.addEventListener('click', () => openRunLogViewer(job.id, run));
          foot.append(expLogs);
        }
        const matchingFresh = state.freshness.find(f => String(f.model || '').toLowerCase() === job.id.replace('/', '.').toLowerCase());
        if (matchingFresh) {
          const slaBtn = el('button', 'Edit SLA', 'btn sm'); slaBtn.type = 'button';
          slaBtn.addEventListener('click', () => openSLADrawer(matchingFresh.model, matchingFresh));
          foot.append(slaBtn);
        }
        const trigNow = el('button', state.pipePendingJobs.has(job.id) ? 'Running…' : (run?.status === 'failed' ? 'Retry Run' : 'Trigger Now'), 'btn prominent sm');
        trigNow.type = 'button';
        trigNow.disabled = job.enabled === false || state.pipePendingJobs.has(job.id);
        trigNow.addEventListener('click', () => triggerPipelineJob(job, trigNow));
        foot.append(trigNow); parts.push(foot);
        insp.replaceChildren(...parts);
      }

      function renderPipelines() {
        const pools = [...new Set(state.jobs.map(j => j.pool).filter(Boolean))].sort();
        mountListbox(byId('pipe-pool-lb'), [{ value: '', label: 'All' }, ...pools.map(p => ({ value: p, label: p }))], state.pipePool, v => { state.pipePool = v; renderPipelines(); }, 'Pool');
        const q = (state.pipeSearch || '').toLowerCase();
        const byJob = new Map();
        activeConfiguredRuns().forEach(r => { if (!byJob.has(r.jobID)) byJob.set(r.jobID, []); byJob.get(r.jobID).push(r); });
        const list = state.jobs.filter(j => (!state.pipePool || j.pool === state.pipePool) && (!q || j.id.toLowerCase().includes(q)));

        if (!state.pipeSelJobId && list[0]) {
          state.pipeSelJobId = list[0].id;
          state.pipeSelRun = (byJob.get(list[0].id) || [])[0] || null;
        }
        const host = byId('pipe-matrix');
        if (!list.length) {
          host.classList.remove('card-mode');
          host.replaceChildren(el('div', 'No pipelines match.', 'empty-state'));
          renderPipeInspector(byJob);
          return;
        }

        const makeToggle = j => {
          const sw = el('button', null, 'sw' + (j.enabled !== false ? ' on' : '')); sw.type = 'button';
          sw.setAttribute('aria-label', (j.enabled !== false ? 'Pause ' : 'Enable ') + j.id);
          sw.append(el('span', null, 'sw-track'), el('span', j.enabled !== false ? 'On' : 'Off'));
          sw.addEventListener('click', async e => {
            e.stopPropagation(); sw.disabled = true;
            try {
              const up = await api('jobs/' + encodeURIComponent(j.id) + '/toggle', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ enabled: j.enabled === false }) });
              j.enabled = up.enabled; renderPipelines(); toast(j.id + (up.enabled ? ' enabled' : ' paused'));
            } catch (err) { toast(err.message, true); } finally { sw.disabled = false; }
          });
          return sw;
        };

        if (isMobile()) {
          host.classList.add('card-mode');
          const cards = el('div', null, 'pipe-cards');
          list.forEach(j => {
            const hist = (byJob.get(j.id) || []).slice(0, 10).reverse();
            const card = el('div', null, 'pipe-card click' + (state.pipeSelJobId === j.id ? ' sel' : ''));
            card.setAttribute('role', 'button');
            card.tabIndex = 0;
            const top = el('div', null, 'pipe-card-top');
            top.append(el('span', j.id, 'pipe-card-title'), makeToggle(j));
            const meta = el('div', null, 'pipe-card-meta');
            const info = el('span', `${j.pool || 'default'} · ${j.schedule || 'manual'}`, 'mono');
            meta.append(info, buildCompactStrip(hist, state.pipeMode, 10));
            card.append(top, meta);
            const openRow = () => {
              state.pipeSelJobId = j.id;
              state.pipeSelRun = hist.length ? hist[hist.length - 1] : null;
              openPipelineDetail(j.id);
            };
            card.addEventListener('click', openRow);
            card.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); openRow(); } });
            cards.append(card);
          });
          host.replaceChildren(cards);
          renderPipeInspector(byJob);
          return;
        }

        host.classList.remove('card-mode');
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
            const st = r ? codeForRun(r.status) : 'skip';
            const btn = el('button', null, (state.pipeMode === 'cells' ? 'm-dot ' : 'm-bar ') + st); btn.type = 'button';
            if (state.pipeMode === 'bars') btn.style.height = r ? Math.max(4, Math.round(4 + (Math.sqrt(Math.max(0, Number(r.durationMs || 0))) / Math.sqrt(maxD)) * 14)) + 'px' : '3px';
            if (r) {
              btn.setAttribute('aria-label', `${j.id} ${r.status}`);
              btn.addEventListener('mouseenter', e => showTip(e, `${j.id} | ${shortClock(r.startedAt)} | ${r.status} | ${fmtDur(r.durationMs)}`));
              btn.addEventListener('mouseleave', hideTip);
              btn.addEventListener('click', e => {
                e.stopPropagation(); state.pipeSelJobId = j.id; state.pipeSelRun = r; renderPipelines();
                if (isCompact()) openSheet('Run Inspector', byId('pipe-inspector'), { borrow: true, restoreFocus: btn, kind: 'pipe-insp' });
              });
            } else { btn.disabled = true; btn.setAttribute('aria-label', 'No run'); }
            strip.append(btn);
          });
          const tdS = tr.insertCell(); tdS.append(strip);
          const tdSw = tr.insertCell(); tdSw.append(makeToggle(j));
          const trig = el('button', state.pipePendingJobs.has(j.id) ? 'Running…' : 'Trigger', 'btn capsule sm');
          trig.type = 'button';
          trig.disabled = j.enabled === false || state.pipePendingJobs.has(j.id);
          trig.addEventListener('click', e => {
            e.stopPropagation();
            triggerPipelineJob(j, trig);
          });
          const tdA = tr.insertCell(); tdA.append(trig);
          const tdName = tr.insertCell();
          const nameBtn = el('button', j.id, 'pipe-name-btn'); nameBtn.type = 'button';
          nameBtn.addEventListener('click', e => { e.stopPropagation(); state.pipeSelJobId = j.id; state.pipeSelRun = hist.length ? hist[hist.length - 1] : null; openPipelineDetail(j.id); });
          tdName.append(nameBtn);
          tr.replaceChildren(tdName, el('td', j.pool || '-', 'muted'), el('td', j.schedule || 'manual', 'mono dim'), tdS, tdSw, tdA);
          tr.addEventListener('click', () => {
            state.pipeSelJobId = j.id; state.pipeSelRun = hist.length ? hist[hist.length - 1] : null;
            openPipelineDetail(j.id);
          });
        });
        host.replaceChildren(tbl);
        renderPipeInspector(byJob);
      }

      byId('pipe-mode').querySelectorAll('button').forEach(b => b.addEventListener('click', () => { state.pipeMode = b.dataset.mode; byId('pipe-mode').querySelectorAll('button').forEach(x => x.classList.toggle('active', x === b)); renderPipelines(); }));
      byId('pipe-search').addEventListener('input', e => { state.pipeSearch = e.target.value; renderPipelines(); });
      byId('pipe-run-all').addEventListener('click', () => {
        const box = el('div'); box.style.display = 'flex'; box.style.flexDirection = 'column'; box.style.gap = '12px';
        box.append(el('p', `Trigger all ${state.jobs.filter(j => j.enabled !== false).length} enabled pipelines right now?`, 'muted'));
        const row = el('div', null, 'toolbar');
        const go = el('button', 'Confirm Run All', 'btn prominent sm'); go.type = 'button';
        go.addEventListener('click', async () => {
          go.disabled = true;
          try { const res = await api('jobs/run-all', { method: 'POST' }); closeDrawer(); toast('Completed ' + res.length + ' jobs'); loaders.pipelines(); }
          catch (err) { toast(err.message, true); go.disabled = false; }
        });
        const no = el('button', 'Cancel', 'btn sm'); no.type = 'button'; no.addEventListener('click', closeDrawer);
        row.append(go, no); box.append(row);
        openDrawer('Run All Pipelines', box);
      });

      // 5. MEMORY OBSERVATORY (EventSource Live Sync + Retina Canvas2D Force Graph + Flow & Lifecycle + Timeline + List)
      let memTimer;
      // ARI-11: Unified namespace formatter matching Swift MemoryNamespaceFormatter.display()
      const cleanDisplayNs = (ns, collection) => {
        const raw = String(ns || '').trim();
        if (!raw) return 'general';
        const parts = raw.split('/');
        if (parts.length >= 4 && parts[0] === 'homelab' && parts[1] === 'shared' && parts[2] === 'personal') {
          return ['homelab', ...parts.slice(3)].join('/');
        }
        if (parts.length >= 4 && parts[0] === 'homelab' && parts[parts.length - 2] === 'personal' && parts[parts.length - 1] === 'general') {
          return parts.slice(0, -2).join('/');
        }
        if (parts.length >= 4 && parts[0] === 'bots' && parts[2] === 'personal') {
          return [parts[0], parts[1], ...parts.slice(3)].join('/');
        }
        if (parts.length >= 4 && parts[0] === 'personal' && parts[2] === 'personal') {
          return [parts[0], parts[1], ...parts.slice(3)].join('/');
        }
        if (parts.length >= 5 && parts[0] === 'personal' && parts[2] === 'work') {
          return raw;
        }
        return raw;
      };
      const memNsLabel = (ns, collection, displayNs) => {
        const s = displayNs ? String(displayNs) : cleanDisplayNs(ns, collection);
        if (s.length <= 26) return s;
        const parts = s.split('/').filter(Boolean);
        if (parts.length <= 2) return s.slice(0, 25) + '…';
        return '…/' + parts.slice(-2).join('/');
      };

      function parseFrontmatter(markdown) {
        const raw = String(markdown || '');
        const m = raw.match(/^---\r?\n([\s\S]*?)\r?\n---\r?\n?([\s\S]*)$/);
        if (!m) return { meta: {}, body: raw };
        const meta = {};
        let curKey = '';
        m[1].split(/\r?\n/).forEach(line => {
          const kv = line.match(/^([A-Za-z0-9_-]+):\s*(.*)$/);
          if (kv) {
            curKey = kv[1];
            const val = kv[2].trim();
            if (val.startsWith('[') && val.endsWith(']')) {
              meta[curKey] = val.slice(1, -1).split(',').map(x => x.trim().replace(/^["']|["']$/g, '')).filter(Boolean);
            } else if (val) {
              meta[curKey] = val.replace(/^["']|["']$/g, '');
            } else {
              meta[curKey] = [];
            }
          } else if (curKey && /^\s*-\s+/.test(line)) {
            if (!Array.isArray(meta[curKey])) meta[curKey] = meta[curKey] ? [meta[curKey]] : [];
            meta[curKey].push(line.replace(/^\s*-\s+/, '').trim().replace(/^["']|["']$/g, ''));
          }
        });
        return { meta, body: m[2] };
      }

      function resolveWikiTarget(rawTarget) {
        const clean = String(rawTarget || '').split('#')[0].trim().replace(/^\.\/+/, '');
        if (!clean) return null;
        const lower = clean.toLowerCase();
        const lowerNoMd = lower.replace(/\.md$/, '');
        const pages = state.wikiPages || [];
        return pages.find(p => p.toLowerCase() === lower)
          || pages.find(p => p.toLowerCase().replace(/\.md$/, '') === lowerNoMd)
          || pages.find(p => p.toLowerCase().split('/').pop().replace(/\.md$/, '') === lowerNoMd)
          || null;
      }

      function extractWikilinks(text) {
        const out = [];
        const seen = new Set();
        const re = /\[\[([^\]|]+)(?:\|[^\]]+)?\]\]/g;
        let m;
        while ((m = re.exec(String(text || ''))) !== null) {
          const t = m[1].trim();
          if (t && !seen.has(t)) { seen.add(t); out.push(t); }
        }
        return out;
      }

      // Multimodal Document/Media Resolver helpers (DOM-safe)
      const DOC_REF_RE = /\b(cas:sha256:[0-9a-f]{12,64}|icloud:[^\s"'<>(),;]+|doc:[A-Za-z0-9._\-\/:]+|Docs\/[^\s"'<>(),;]+|[A-Za-z0-9][A-Za-z0-9._\-]*\.(?:jpg|jpeg|png|heic|webp|pdf))\b/gi;
      function isDocMediaRef(str) {
        const s = String(str || '').trim();
        if (!s) return false;
        return /^(cas:sha256:|icloud:|doc:|Docs\/)/i.test(s) || /\.(?:jpg|jpeg|png|heic|webp|pdf)(?:$|\?|#)/i.test(s);
      }
      function makeDocChip(ref) {
        const clean = String(ref || '').trim();
        const b = el('button', clean, 'doc-chip');
        b.type = 'button';
        b.title = `Preview ${clean}`;
        b.addEventListener('click', ev => { ev.stopPropagation(); openDocPreviewDrawer(clean); });
        return b;
      }
      function appendWithDocChips(parent, text) {
        const src = String(text || '');
        let last = 0, m;
        DOC_REF_RE.lastIndex = 0;
        while ((m = DOC_REF_RE.exec(src)) !== null) {
          if (m.index > last) parent.append(document.createTextNode(src.slice(last, m.index)));
          parent.append(makeDocChip(m[1]));
          last = m.index + m[0].length;
        }
        if (last < src.length) parent.append(document.createTextNode(src.slice(last)));
      }
      async function openDocPreviewDrawer(ref) {
        const wrap = el('div', null, 'doc-preview-wrap');
        wrap.append(el('div', ref, 'mono dim'));
        wrap.append(el('div', 'Resolving document reference…', 'muted'));
        openDrawer('Document Preview', wrap);
        try {
          const info = await api('docs/resolve?ref=' + encodeURIComponent(ref));
          const nodes = [];
          if (!info || !info.found) {
            const box = el('div', null, 'wi-dag-empty');
            box.append(el('strong', 'Not indexed yet'), el('span', info?.reason || `No local file matched "${ref}" in media-cas, iCloud Docs, or lake.raw.docs__documents.`));
            nodes.push(box);
          } else {
            const name = info.name || ref;
            const mime = String(info.mime || '');
            const openUrl = info.openUrl || `/api/docs/open?ref=${encodeURIComponent(ref)}`;
            const thumbUrl = info.thumbUrl || `/api/docs/open?ref=${encodeURIComponent(ref)}&thumb=1`;
            const isImg = /^image\//i.test(mime) || /\.(jpg|jpeg|png|heic|webp)$/i.test(name);
            const isPdf = /pdf/i.test(mime) || /\.pdf$/i.test(name);
            if (isImg || isPdf) {
              const frame = el('div', null, 'doc-preview-frame');
              const img = document.createElement('img');
              img.className = 'doc-preview-img';
              img.alt = name;
              img.src = thumbUrl;
              img.addEventListener('error', () => {
                frame.replaceChildren(el('div', 'Thumbnail preview unavailable — use Open Full or Download.', 'muted'));
              });
              frame.append(img);
              nodes.push(frame);
            }
            const kvs = el('div', null, 'kv-rows');
            [
              ['Name', name],
              ['Source', info.source || '-'],
              ['MIME', mime || '-'],
              ['Size', info.sizeBytes != null ? `${fmtNum(info.sizeBytes)} B` : '-'],
              ['SHA-256', info.sha256 ? String(info.sha256).slice(0, 16) + '…' : '-'],
            ].forEach(([k, v]) => {
              const r = el('div', null, 'kv-row');
              r.append(el('span', k, 'kv-k'), el('span', v, 'kv-v mono'));
              kvs.append(r);
            });
            nodes.push(kvs);
            const actions = el('div', null, 'doc-preview-actions');
            const openA = el('a', 'Open Full', 'btn capsule prominent sm');
            openA.href = openUrl; openA.target = '_blank'; openA.rel = 'noopener noreferrer';
            const dlA = el('a', 'Download', 'btn capsule sm');
            dlA.href = openUrl; dlA.setAttribute('download', name.split('/').pop() || 'document');
            actions.append(openA, dlA);
            nodes.push(actions);
          }
          wrap.replaceChildren(...nodes);
        } catch (err) {
          const box = el('div', null, 'wi-dag-empty');
          box.append(el('strong', 'Preview unavailable'), el('span', err?.message || 'Could not resolve document reference.'));
          wrap.replaceChildren(box);
        }
      }

      function appendInlineMd(parent, text, opts = {}) {
        const re = /(!\[[^\]]*\]\([^)]*\)|\[\[[^\]]+\]\]|\*\*[^*]+\*\*|`[^`]+`|\*[^*]+\*|\[[^\]]+\]\(https?:\/\/[^\s)]+\)|https?:\/\/[^\s<>()]+[^\s<>().,;:!?'"])/g;
        let last = 0, m;
        while ((m = re.exec(text)) !== null) {
          if (m.index > last) appendWithDocChips(parent, text.slice(last, m.index));
          const tok = m[0];
          if (tok.startsWith('![')) {
            const im = tok.match(/^!\[([^\]]*)\]\([^)]*\)$/);
            const alt = (im && im[1].trim()) ? im[1].trim() : 'image';
            parent.append(el('span', `[image: ${alt}]`, 'wiki-img-placeholder'));
          } else if (tok.startsWith('[[')) {
            const inner = tok.slice(2, -2);
            const [rawTarget, rawAlias] = inner.split('|');
            const target = (rawTarget || '').trim();
            const label = (rawAlias || target).trim();
            const resolved = resolveWikiTarget(target);
            const btn = el('button', label, 'wikilink-btn' + (resolved ? '' : ' unresolved'));
            btn.type = 'button';
            btn.title = resolved ? `Open ${resolved}` : `Unresolved link: ${target}`;
            btn.addEventListener('click', () => {
              if (opts.onWikilink) opts.onWikilink(target, resolved);
              else if (resolved) openWikiPage(resolved);
              else toast(`Unresolved wikilink: ${target}`, true);
            });
            parent.append(btn);
          } else if (tok.startsWith('**')) parent.append(el('strong', tok.slice(2, -2)));
          else if (tok.startsWith('`')) {
            const codeTxt = tok.slice(1, -1);
            if (isDocMediaRef(codeTxt)) parent.append(makeDocChip(codeTxt));
            else parent.append(el('code', codeTxt));
          }
          else if (tok.startsWith('*')) parent.append(el('em', tok.slice(1, -1)));
          else if (/^https?:\/\//.test(tok)) {
            const a = el('a', tok); a.href = tok; a.target = '_blank'; a.rel = 'noopener noreferrer';
            parent.append(a);
          } else {
            const lm = tok.match(/^\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)$/);
            if (lm) {
              const a = el('a', lm[1]); a.href = lm[2]; a.target = '_blank'; a.rel = 'noopener noreferrer';
              parent.append(a);
            } else appendWithDocChips(parent, tok);
          }
          last = m.index + tok.length;
        }
        if (last < text.length) appendWithDocChips(parent, text.slice(last));
      }

      function renderMarkdownSafe(text, opts = {}) {
        const root = el('div', null, 'mem-md');
        const lines = String(text || '').split(/\r?\n/);
        const parseRow = l => l.trim().replace(/^\|/, '').replace(/\|$/, '').split('|').map(c => c.trim());
        let i = 0;
        while (i < lines.length) {
          const line = lines[i];
          if (/^```/.test(line.trim())) {
            const buf = []; i++;
            while (i < lines.length && !/^```/.test(lines[i].trim())) { buf.push(lines[i]); i++; }
            i++;
            const pre = el('pre'); pre.append(el('code', buf.join('\n'))); root.append(pre);
            continue;
          }
          if (/^(\s*---\s*|\s*\*\*\*\s*)$/.test(line)) {
            root.append(el('hr')); i++; continue;
          }
          // GFM table detection
          if (line.includes('|') && i + 1 < lines.length && /^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)+\|?\s*$/.test(lines[i + 1])) {
            const wrap = el('div', null, 'wiki-table-wrap');
            const tbl = el('table', null, 'wiki-md-table');
            const thRow = tbl.createTHead().insertRow();
            parseRow(line).forEach(cell => {
              const th = el('th'); appendInlineMd(th, cell, opts); thRow.append(th);
            });
            i += 2;
            const tbody = tbl.createTBody();
            while (i < lines.length && lines[i].trim().includes('|') && lines[i].trim()) {
              const tr = tbody.insertRow();
              parseRow(lines[i]).forEach(cell => {
                const td = el('td'); appendInlineMd(td, cell, opts); tr.append(td);
              });
              i++;
            }
            wrap.append(tbl); root.append(wrap);
            continue;
          }
          const hm = line.match(/^(#{1,4})\s+(.*)$/);
          if (hm) { const h = el('h' + hm[1].length); appendInlineMd(h, hm[2], opts); root.append(h); i++; continue; }
          if (/^>\s?/.test(line)) { const bq = el('blockquote'); appendInlineMd(bq, line.replace(/^>\s?/, ''), opts); root.append(bq); i++; continue; }
          if (/^[-*]\s+/.test(line)) {
            const ul = el('ul');
            while (i < lines.length && /^[-*]\s+/.test(lines[i])) {
              const li = el('li'); appendInlineMd(li, lines[i].replace(/^[-*]\s+/, ''), opts); ul.append(li); i++;
            }
            root.append(ul); continue;
          }
          if (/^\d+\.\s+/.test(line)) {
            const ol = el('ol');
            while (i < lines.length && /^\d+\.\s+/.test(lines[i])) {
              const li = el('li'); appendInlineMd(li, lines[i].replace(/^\d+\.\s+/, ''), opts); ol.append(li); i++;
            }
            root.append(ol); continue;
          }
          if (!line.trim()) { i++; continue; }
          const p = el('p'); appendInlineMd(p, line, opts); root.append(p); i++;
        }
        return root;
      }

      // Autonomous real-time SSE stream for Memory Observatory
      function setMemLiveBadge(mode, label) {
        const badge = byId('mem-live-badge');
        const txt = byId('mem-live-text');
        const dot = badge?.querySelector('.live-dot');
        if (!badge || !txt || !dot) return;
        badge.classList.remove('live', 'warn');
        dot.classList.remove('ok', 'warn', 'run');
        if (mode === 'live') { badge.classList.add('live'); dot.classList.add('ok'); }
        else if (mode === 'reconnecting') { badge.classList.add('warn'); dot.classList.add('warn'); }
        else if (mode === 'connecting') { dot.classList.add('run'); }
        txt.textContent = label;
      }
      function stopMemStream() {
        if (state.memSseConnectTimer) { clearTimeout(state.memSseConnectTimer); state.memSseConnectTimer = null; }
        if (state.memSse) {
          try { state.memSse.close(); } catch (_) {}
          state.memSse = null;
        }
        state.memSseStatus = 'idle';
      }
      function ensureMemStream() {
        if (state.space !== 'memory') return;
        if (!state.memUnlocked && state.memLockedCols.length && !state.memUnlockedViaToken && !state.memItems.length) {
          stopMemStream();
          setMemLiveBadge('idle', 'Locked');
          return;
        }
        if (typeof EventSource === 'undefined') { setMemLiveBadge('idle', 'Polling'); return; }
        if (state.memSse && state.memSse.readyState !== 2) return;
        stopMemStream();
        setMemLiveBadge('connecting', 'Connecting');
        state.memSseConnectTimer = setTimeout(() => {
          state.memSseConnectTimer = null;
          if (state.space === 'memory' && state.memSseStatus !== 'live') {
            state.memSseStatus = 'polling';
            setMemLiveBadge('idle', 'Polling');
          }
        }, 8000);
        try {
          const es = new EventSource('/api/memory/stream');
          state.memSse = es;
          const markLive = () => {
            if (state.memSseConnectTimer) { clearTimeout(state.memSseConnectTimer); state.memSseConnectTimer = null; }
            state.memSseStatus = 'live';
            setMemLiveBadge('live', 'Live');
          };
          es.addEventListener('open', markLive);
          es.addEventListener('memory_update', ev => {
            markLive();
            let data = null;
            try { data = JSON.parse(ev.data || '{}'); } catch (_) {}
            const fp = data?.fingerprint || '';
            if (fp && fp === state.memSseFingerprint) return;
            const hadFp = Boolean(state.memSseFingerprint);
            if (fp) state.memSseFingerprint = fp;
            if (!hadFp || state.space !== 'memory') return;
            // Skip soft refreshes while user is dragging canvas, typing in search, or using a drawer
            const userBusy = () => Boolean(
              memSim.dragId ||
              document.activeElement === byId('mem-search') ||
              (byId('drawer-bg') && !byId('drawer-bg').hidden)
            );
            const runSoft = () => {
              state.memSseTimer = null;
              if (state.space !== 'memory' || userBusy()) return;
              state.memSseLastRefresh = Date.now();
              state.memFacetsCache.clear();
              renderMemory({ softRefresh: true });
            };
            const elapsed = Date.now() - (state.memSseLastRefresh || 0);
            if (userBusy()) {
              if (!state.memSseTimer) state.memSseTimer = setTimeout(runSoft, 10000);
              return;
            }
            if (elapsed < 10000) {
              if (!state.memSseTimer) state.memSseTimer = setTimeout(runSoft, Math.max(1000, 10000 - elapsed));
              return;
            }
            runSoft();
          });
          es.addEventListener('error', () => {
            if (state.memSseConnectTimer) { clearTimeout(state.memSseConnectTimer); state.memSseConnectTimer = null; }
            if (state.space !== 'memory') { stopMemStream(); return; }
            state.memSseStatus = 'polling';
            setMemLiveBadge('warn', 'Polling');
          });
        } catch (_) {
          setMemLiveBadge('reconnecting', 'Offline');
        }
      }
      window.addEventListener('beforeunload', stopMemStream);

      // Retina Canvas2D Force-Directed Physics Graph for Memory & LLM Wiki Observatory
      const GRAPH_FONT_STACK = "-apple-system, BlinkMacSystemFont, 'Apple SD Gothic Neo', 'Noto Sans KR', 'Segoe UI', Roboto, 'Helvetica Neue', system-ui, sans-serif";
      const memSim = {
        nodes: [],
        nodeMap: new Map(),
        edges: [],
        clusters: new Map(),
        insights: null,
        labelWidthCache: new Map(),
        lastShownLabels: new Set(),
        kbIndex: -1,
        alpha: 0,
        raf: 0,
        hoverId: null,
        dragId: null,
        dragMoved: false,
        pointerBound: false,
        width: 720,
        height: 480,
        dpr: 1,
        clusterPalette: ['#1D56B8', '#5B5BD6', '#0D9488', '#D97706', '#9333EA', '#0284C7', '#CD2E3A', '#475569'],
      };

      function readGraphTheme() {
        const cs = getComputedStyle(document.documentElement);
        const g = (k, fb) => cs.getPropertyValue(k).trim() || fb;
        const isDark = document.documentElement.getAttribute('data-theme') === 'dark';
        return {
          isDark,
          canvasBg: g('--surface-sunken', isDark ? '#121318' : '#EEEFF3'),
          surface: g('--surface', isDark ? '#17181F' : '#FFFFFF'),
          elevated: g('--surface-elevated', isDark ? '#1E2029' : '#FFFFFF'),
          labelBg: isDark ? 'rgba(18,19,24,0.84)' : 'rgba(255,255,255,0.88)',
          labelBorder: isDark ? 'rgba(255,255,255,0.14)' : 'rgba(17,24,39,0.12)',
          ink: g('--ink', isDark ? '#F3F4F7' : '#141418'),
          ink2: g('--ink-2', isDark ? '#C5C9D6' : '#3C404B'),
          ink3: g('--ink-3', isDark ? '#8E93A4' : '#5C606E'),
          line: g('--line-strong', isDark ? 'rgba(255,255,255,0.16)' : 'rgba(17,17,24,0.16)'),
          accent: g('--accent', isDark ? '#7FB3FF' : '#1D56B8'),
          accentFill: g('--accent-fill', '#1D56B8'),
          edge: g('--mem-edge', isDark ? 'rgba(180,184,197,0.34)' : 'rgba(75,78,90,0.30)'),
          ok: g('--ok-dot', isDark ? '#22C55E' : '#16A34A'),
          warn: g('--warn-dot', isDark ? '#F59E0B' : '#D97706'),
          err: g('--err-dot', isDark ? '#F43F5E' : '#CD2E3A'),
          run: g('--run-dot', isDark ? '#38BDF8' : '#0284C7'),
          typeColors: {
            memory: '#5B5BD6',
            entity: '#1D56B8',
            concept: '#0D9488',
            source: '#D97706',
            overview: '#0284C7',
            semantic: '#9333EA',
            note: '#16A34A',
            evidence: '#16A34A',
            evidence_chunk: '#16A34A',
          },
        };
      }

      function stopMemSim() {
        if (memSim.raf) { cancelAnimationFrame(memSim.raf); memSim.raf = 0; }
      }
      function wakeMemSim(alpha = 0.55) {
        if (state.memPhysicsPaused) { drawMemCanvas(); return; }
        memSim.alpha = Math.max(memSim.alpha, alpha);
        if (!memSim.raf && state.space === 'memory' && state.memView === 'graph') {
          memSim.raf = requestAnimationFrame(stepMemSim);
        }
      }

      let memCanvasRO = null;
      function ensureMemCanvasObserver() {
        const mount = byId('mem-graph-mount');
        if (!mount || memCanvasRO || typeof ResizeObserver === 'undefined') return;
        memCanvasRO = new ResizeObserver(() => {
          if (state.space !== 'memory' || state.memView !== 'graph') return;
          const prevW = memSim.width, prevH = memSim.height;
          syncMemCanvasSize();
          if (Math.abs(memSim.width - prevW) > 1 || Math.abs(memSim.height - prevH) > 1) {
            drawMemCanvas();
          }
        });
        memCanvasRO.observe(mount);
      }

      function syncMemCanvasSize() {
        const canvas = byId('mem-graph-canvas');
        const mount = byId('mem-graph-mount') || byId('mem-graph-wrap');
        if (!canvas || !mount) return null;
        ensureMemCanvasObserver();
        const rect = mount.getBoundingClientRect();
        const w = Math.max(100, Math.round(rect.width || mount.clientWidth || 720));
        const h = Math.max(100, Math.round(rect.height || mount.clientHeight || 360));
        const dpr = Math.min(2.0, window.devicePixelRatio || 1);
        const pw = Math.round(w * dpr);
        const ph = Math.round(h * dpr);
        if (canvas.width !== pw || canvas.height !== ph) {
          canvas.width = pw;
          canvas.height = ph;
        }
        canvas.style.width = w + 'px';
        canvas.style.height = h + 'px';
        memSim.width = w;
        memSim.height = h;
        memSim.dpr = dpr;
        return canvas;
      }

      function renderGraphLegend() {
        const leg = byId('mem-graph-legend');
        if (!leg) return;
        const items = [];
        const addDot = (cls, label) => {
          const sp = el('span', null, 'mg-leg');
          const d = el('i', null, 'lg-dot ' + cls);
          sp.append(d, document.createTextNode(label));
          items.push(sp);
        };
        const addLine = (cls, label) => {
          const sp = el('span', null, 'mg-leg');
          const d = el('i', null, 'lg-line ' + cls);
          sp.append(d, document.createTextNode(label));
          items.push(sp);
        };
        if (state.memGraphMode === 'insights') {
          addDot('hub', 'Hub');
          addDot('gap', 'Gap / Orphan');
          addLine('cross', 'Cross-cluster');
        } else if (state.memGraphMode === 'community') {
          addDot('community', 'Community');
          addDot('evidence', 'Evidence');
          addLine('supersedes', 'Supersedes');
        } else if (state.memGraphSource === 'wiki') {
          const types = [['entity', '#1D56B8', 'Entity'], ['concept', '#0D9488', 'Concept'], ['source', '#D97706', 'Source'], ['overview', '#0284C7', 'Overview'], ['note', '#16A34A', 'Note']];
          types.forEach(([_, c, lbl]) => {
            const sp = el('span', null, 'mg-leg');
            const d = el('i', null, 'lg-dot'); d.style.background = c;
            sp.append(d, document.createTextNode(lbl));
            items.push(sp);
          });
        } else {
          addDot('active', 'Active');
          addDot('dream', 'Dream');
          addDot('archived', 'Archived');
          addDot('retracted', 'Retracted');
          addLine('supersedes', 'Supersedes');
          addDot('evidence', 'Evidence');
        }
        leg.replaceChildren(...items);
      }

      function renderInsightsStrip() {
        const strip = byId('mg-insights-strip');
        if (!strip) return;
        if (state.memGraphMode !== 'insights' || !memSim.insights) { strip.hidden = true; return; }
        const ins = memSim.insights;
        const parts = [];
        if (ins.hubs?.length) {
          parts.push(el('span', `Hubs (${ins.hubs.length}): `));
          ins.hubs.slice(0, 3).forEach(h => {
            const b = el('button', h.title || h.label || h.id, 'mg-insight-btn'); b.type = 'button';
            b.addEventListener('click', () => {
              state.memSelectedId = h.id;
              if (state.memGraphSource === 'wiki' && h.path) loadWikiInspector(h.path);
              drawMemCanvas(); syncMemGraphControls();
            });
            parts.push(b);
          });
        }
        if (ins.surprisingCrossClusterLinks?.length) {
          parts.push(el('span', ` · Cross-cluster: ${ins.surprisingCrossClusterLinks.length}`));
        }
        if (ins.knowledgeGaps?.length) {
          parts.push(el('span', ` · Gaps: ${ins.knowledgeGaps.length}`));
        }
        if (ins.unresolvedTargets?.length) {
          parts.push(el('span', ` · Unresolved: ${ins.unresolvedTargets.length}`));
        }
        if (!parts.length) { strip.hidden = true; return; }
        strip.replaceChildren(...parts);
        strip.hidden = false;
      }

      function syncMemGraphControls() {
        byId('mg-source-toggle')?.querySelectorAll('button[data-gsrc]').forEach(b => {
          b.classList.toggle('active', b.dataset.gsrc === state.memGraphSource);
        });
        byId('mg-mode-toggle')?.querySelectorAll('button[data-gmode]').forEach(b => {
          b.classList.toggle('active', b.dataset.gmode === state.memGraphMode);
        });
        byId('mg-rag-mode')?.querySelectorAll('button[data-rag]').forEach(b => {
          b.classList.toggle('active', b.dataset.rag === state.memRAGMode);
        });
        const commBtn = byId('mg-comm-btn');
        if (commBtn) commBtn.setAttribute('aria-pressed', String(Boolean(state.memCommOpen)));
        const ef = byId('mem-edge-filters');
        if (ef) ef.hidden = state.memGraphSource === 'wiki';
        const focusBtn = byId('mg-focus-btn');
        if (focusBtn) {
          focusBtn.hidden = !(state.memSelectedId || state.memGraphFocus);
          focusBtn.classList.toggle('active', Boolean(state.memGraphFocus));
          focusBtn.textContent = state.memGraphFocus ? 'Unfocus' : `Focus ${state.memEgoHops}-hop`;
        }
        const egoSeg = byId('mg-ego-hops');
        if (egoSeg) {
          egoSeg.hidden = state.memGraphSource === 'wiki' || !(state.memGraphFocus || state.memSelectedId);
          egoSeg.querySelectorAll('button[data-hops]').forEach(b => {
            b.classList.toggle('active', Number(b.dataset.hops) === Number(state.memEgoHops || 1));
          });
        }
        const backBtn = byId('mg-back-all');
        const hasFilter = Boolean(state.memGraphFocus || state.memCol || state.memNs || state.memTag || state.memKind || state.memSearch);
        if (backBtn) backBtn.hidden = !hasFilter;
        const resetBtn = byId('mg-reset');
        if (resetBtn) {
          const isDirty = hasFilter || state.memGraphModified;
          resetBtn.classList.toggle('prominent', Boolean(state.memGraphFocus));
          resetBtn.hidden = false;
          resetBtn.setAttribute('aria-disabled', String(!isDirty && Math.abs(state.memGraphZoom - 1) < 0.02));
        }
        const physBtn = byId('mg-physics-toggle');
        if (physBtn) {
          physBtn.textContent = state.memPhysicsPaused ? 'Play' : 'Pause';
          physBtn.setAttribute('aria-label', state.memPhysicsPaused ? 'Resume physics' : 'Pause physics');
        }
        const pct = byId('mg-pct');
        if (pct) pct.textContent = Math.round(state.memGraphZoom * 100) + '%';
        renderGraphLegend();
        renderInsightsStrip();
      }

      function applyMemGraphTransform() {
        syncMemGraphControls();
        drawMemCanvas();
      }

      function fitMemGraph() {
        syncMemCanvasSize();
        const nodes = memSim.nodes;
        if (!nodes.length) {
          state.memGraphZoom = 1;
          state.memGraphPan = { x: memSim.width / 2, y: memSim.height / 2 };
          state.memGraphModified = false;
          applyMemGraphTransform();
          return;
        }
        // Percentile-trimmed bounds when large so a single far outlier never crushes framing
        let minX, maxX, minY, maxY;
        if (nodes.length >= 16) {
          const xs = nodes.map(n => n.x).sort((a, b) => a - b);
          const ys = nodes.map(n => n.y).sort((a, b) => a - b);
          const lo = Math.floor(nodes.length * 0.05);
          const hi = Math.min(nodes.length - 1, Math.ceil(nodes.length * 0.95));
          minX = xs[lo] - 42; maxX = xs[hi] + 42;
          minY = ys[lo] - 32; maxY = ys[hi] + 42;
        } else {
          minX = Infinity; maxX = -Infinity; minY = Infinity; maxY = -Infinity;
          nodes.forEach(n => {
            minX = Math.min(minX, n.x - n.r - 36);
            maxX = Math.max(maxX, n.x + n.r + 36);
            minY = Math.min(minY, n.y - n.r - 24);
            maxY = Math.max(maxY, n.y + n.r + 34);
          });
        }
        const gw = Math.max(120, maxX - minX);
        const gh = Math.max(120, maxY - minY);
        const padTop = isMobile() ? 86 : 56;
        const padBottom = isMobile() ? 78 : 66;
        const padSide = 28;
        const availW = Math.max(100, memSim.width - padSide * 2);
        const availH = Math.max(100, memSim.height - padTop - padBottom);
        const z = Math.min(1.65, Math.max(0.42, Math.min(availW / gw, availH / gh)));
        state.memGraphZoom = z;
        const cx = (minX + maxX) / 2;
        const cy = (minY + maxY) / 2;
        state.memGraphPan = {
          x: memSim.width / 2 - cx * z,
          y: padTop + availH / 2 - cy * z,
        };
        state.memGraphModified = false;
        applyMemGraphTransform();
      }

      function memScreenToWorld(sx, sy) {
        return {
          x: (sx - state.memGraphPan.x) / state.memGraphZoom,
          y: (sy - state.memGraphPan.y) / state.memGraphZoom,
        };
      }

      function hitTestMemNode(sx, sy) {
        const z = state.memGraphZoom;
        const pan = state.memGraphPan;
        const pad = isMobile() ? 14 : 8;
        for (let i = memSim.nodes.length - 1; i >= 0; i--) {
          const n = memSim.nodes[i];
          const nx = n.x * z + pan.x;
          const ny = n.y * z + pan.y;
          const sr = Math.max(4.5, Math.min(22, n.r * Math.pow(Math.max(0.25, z), 0.55)));
          if (Math.hypot(sx - nx, sy - ny) <= sr + pad) return n;
        }
        return null;
      }

      function computeClientInsights(nodes, edges) {
        const sortedByDeg = [...nodes].sort((a, b) => (b.deg || 0) - (a.deg || 0));
        const hubs = sortedByDeg.filter(n => (n.deg || 0) >= 2).slice(0, 6);
        const cross = [];
        edges.forEach(e => {
          if (e.from.clusterKey && e.to.clusterKey && e.from.clusterKey !== e.to.clusterKey) {
            cross.push({ source: e.from.id, target: e.to.id, sourceCluster: e.from.clusterKey, targetCluster: e.to.clusterKey, edgeType: e.kind });
          }
        });
        const gaps = nodes.filter(n => (n.deg || 0) === 0).map(n => n.label || n.id);
        return { hubs, surprisingCrossClusterLinks: cross.slice(0, 24), knowledgeGaps: gaps.slice(0, 24), unresolvedTargets: [] };
      }

      function buildWikiSimulationData(preservePositions = false) {
        const wg = state.wikiGraph || { nodes: [], edges: [], insights: null };
        const rawNodes = wg.nodes || [];
        const rawEdges = wg.edges || [];
        const keptIds = new Set(rawNodes.map(n => n.id));
        const commCounts = new Map();
        const commLabels = new Map();
        rawNodes.forEach(n => {
          const ck = String(n.communityID ?? 0);
          commCounts.set(ck, (commCounts.get(ck) || 0) + 1);
          if (!commLabels.has(ck) && n.communityLabel) commLabels.set(ck, n.communityLabel);
        });
        const commKeys = [...commCounts.keys()].sort((a, b) => (commCounts.get(b) || 0) - (commCounts.get(a) || 0));
        const clusters = new Map();
        const spread = Math.max(170, Math.sqrt(Math.max(1, rawNodes.length)) * 34);
        commKeys.forEach((ck, i) => {
          const ang = commKeys.length === 1 ? 0 : (i / commKeys.length) * Math.PI * 2 - Math.PI / 2;
          const dist = commKeys.length === 1 ? 0 : (i === 0 ? spread * 0.16 : spread * (0.62 + 0.18 * (i % 2)));
          clusters.set(ck, {
            key: commLabels.get(ck) || `Community ${ck}`,
            ax: Math.cos(ang) * dist,
            ay: Math.sin(ang) * dist,
            color: memSim.clusterPalette[i % memSim.clusterPalette.length],
            count: commCounts.get(ck) || 0,
          });
        });
        const prevMap = preservePositions ? memSim.nodeMap : new Map();
        const nextMap = new Map();
        const nextNodes = rawNodes.map((raw, idx) => {
          const ck = String(raw.communityID ?? 0);
          const cl = clusters.get(ck);
          const prev = prevMap.get(raw.id);
          const deg = Number(raw.degree || 0);
          const r = Math.min(17, Math.max(6.5, 6 + Math.min(8, Math.sqrt(deg) * 2.4)));
          const ja = (idx * 2.399963) % (Math.PI * 2);
          const jr = 20 + ((idx * 23) % 68);
          const node = {
            id: raw.id,
            raw,
            path: raw.path || '',
            label: String(raw.title || raw.path || raw.id),
            kind: raw.type || 'entity',
            collection: 'wiki',
            ns: raw.communityLabel || `Cluster ${ck}`,
            state: 'active',
            isDream: false,
            accessCount: deg,
            snippet: (raw.tags || []).map(t => '#' + t).join(' '),
            clusterKey: ck,
            communityLabel: raw.communityLabel || `Cluster ${ck}`,
            color: cl?.color || '#1D56B8',
            r,
            x: prev ? prev.x : (cl ? cl.ax + Math.cos(ja) * jr : Math.cos(ja) * 90),
            y: prev ? prev.y : (cl ? cl.ay + Math.sin(ja) * jr : Math.sin(ja) * 90),
            vx: prev ? prev.vx : 0,
            vy: prev ? prev.vy : 0,
            fx: prev?.fx ?? null,
            fy: prev?.fy ?? null,
            deg,
          };
          nextMap.set(node.id, node);
          return node;
        });
        const nextEdges = rawEdges
          .filter(e => keptIds.has(e.source) && keptIds.has(e.target) && e.source !== e.target)
          .map(e => ({
            from: nextMap.get(e.source),
            to: nextMap.get(e.target),
            kind: e.type || 'wikilink',
            label: e.type || '',
            curve: 0.08,
          }))
          .filter(e => e.from && e.to);
        memSim.nodes = nextNodes;
        memSim.nodeMap = nextMap;
        memSim.edges = nextEdges;
        memSim.clusters = clusters;
        memSim.insights = wg.insights || computeClientInsights(nextNodes, nextEdges);
        memSim.labelWidthCache.clear();
        return { totalAll: rawNodes.length, shownMems: nextNodes.length };
      }

      function buildMemSimulationData(preservePositions = false) {
        const g = state.memGraph || { nodes: [], edges: [] };
        const activeEdges = (g.edges || []).filter(e => e.kind !== 'cluster' && state.memEdgeTypes[e.kind] !== false);
        let allMems = (g.nodes || []).filter(n => n.kind === 'memory');
        if (!allMems.length && state.memItems.length) {
          allMems = state.memItems.slice(0, 120).map(m => ({
            id: m.id,
            kind: 'memory',
            label: m.title || m.id.slice(0, 8),
            collection: m.collection || 'default',
            display_namespace: m.display_namespace || cleanDisplayNs(m.namespace, m.collection),
            namespace: m.namespace,
            state: m.archived ? 'archived' : (m.state || 'active'),
            is_dream: Boolean(m.is_dream),
            access_count: m.access_count || 0,
            snippet: String(m.content || '').slice(0, 180),
            created_at: m.created_at,
            updated_at: m.updated_at,
            supersedes_id: m.supersedes_id,
            tags: m.tags || [],
          }));
        }

        // Ego-focus (1–2 hops) filter
        let mems = allMems;
        if (state.memGraphFocus) {
          const hop1 = new Set([state.memGraphFocus]);
          activeEdges.forEach(e => {
            if (e.from === state.memGraphFocus) hop1.add(e.to);
            if (e.to === state.memGraphFocus) hop1.add(e.from);
          });
          const focused = allMems.filter(m => hop1.has(m.id));
          if (focused.length) mems = focused;
        } else {
          mems = allMems.slice(0, 220);
        }

        const keptIds = new Set(mems.map(m => m.id));
        const extras = (g.nodes || [])
          .filter(n => n.kind !== 'memory' && n.kind !== 'cluster')
          .filter(ex => activeEdges.some(e => (e.from === ex.id && keptIds.has(e.to)) || (e.to === ex.id && keptIds.has(e.from))))
          .slice(0, 60);
        extras.forEach(ex => keptIds.add(ex.id));

        const rawNodes = [...mems, ...extras];
        const visEdges = activeEdges.filter(e => keptIds.has(e.from) && keptIds.has(e.to));
        // Add synthetic supersedes edges if node payload specifies supersedes_id
        if (state.memEdgeTypes.supersedes !== false) {
          const edgeKeys = new Set(visEdges.map(e => `${e.from}|${e.to}|${e.kind}`));
          rawNodes.forEach(n => {
            if (n.supersedes_id && keptIds.has(n.supersedes_id)) {
              const k = `${n.id}|${n.supersedes_id}|supersedes`;
              if (!edgeKeys.has(k)) {
                edgeKeys.add(k);
                visEdges.push({ from: n.id, to: n.supersedes_id, kind: 'supersedes', label: 'supersedes' });
              }
            }
          });
        }

        // Degree count
        const deg = new Map();
        visEdges.forEach(e => {
          deg.set(e.from, (deg.get(e.from) || 0) + 1);
          deg.set(e.to, (deg.get(e.to) || 0) + 1);
        });

        // Cluster anchors (deduplicate collection prefix when namespace already includes it)
        const formatClusterKey = n => {
          if (n.kind !== 'memory') return (n.kind === 'evidence' || n.kind === 'evidence_chunk' ? 'evidence' : 'entities');
          const col = String(n.collection || '').trim();
          const ns = String(n.display_namespace || cleanDisplayNs(n.namespace, col)).trim();
          if (!col) return ns || 'general';
          if (!ns || ns.toLowerCase() === col.toLowerCase()) return col;
          if (ns.toLowerCase().startsWith(col.toLowerCase() + '/')) return ns;
          return `${col}/${ns}`;
        };
        const clusterKeys = [];
        const clusterCounts = new Map();
        rawNodes.forEach(n => {
          const cKey = formatClusterKey(n);
          if (!clusterCounts.has(cKey)) { clusterCounts.set(cKey, 0); clusterKeys.push(cKey); }
          clusterCounts.set(cKey, clusterCounts.get(cKey) + 1);
        });
        clusterKeys.sort((a, b) => (clusterCounts.get(b) || 0) - (clusterCounts.get(a) || 0));

        const clusters = new Map();
        const spread = Math.max(120, Math.sqrt(Math.max(1, rawNodes.length)) * 22);
        clusterKeys.forEach((ck, i) => {
          const ang = clusterKeys.length === 1 ? 0 : (i / clusterKeys.length) * Math.PI * 2 - Math.PI / 2;
          const dist = clusterKeys.length === 1 ? 0 : (i === 0 ? spread * 0.14 : spread * (0.52 + 0.2 * (i % 2)));
          clusters.set(ck, {
            key: ck,
            ax: Math.cos(ang) * dist,
            ay: Math.sin(ang) * dist,
            color: memSim.clusterPalette[i % memSim.clusterPalette.length],
            count: clusterCounts.get(ck) || 0,
          });
        });

        const prevMap = preservePositions ? memSim.nodeMap : new Map();
        const nextNodes = [];
        const nextMap = new Map();
        rawNodes.forEach((raw, idx) => {
          const cKey = formatClusterKey(raw);
          const cl = clusters.get(cKey);
          const prev = prevMap.get(raw.id);
          const isDream = Boolean(raw.is_dream || String(raw.tier || '').toLowerCase() === 'dream' || String(raw.state || '').toLowerCase() === 'dream');
          const nState = String(raw.state || (raw.archived ? 'archived' : 'active')).toLowerCase();
          const access = Number(raw.access_count || 0);
          const d = deg.get(raw.id) || 0;
          const r = raw.kind === 'memory'
            ? Math.min(18, Math.max(7, 6.5 + Math.log1p(access) * 1.6 + Math.min(6, d * 0.65)))
            : (raw.kind === 'evidence' || raw.kind === 'evidence_chunk' ? 6.5 : 7);

          const jitterAng = (idx * 2.399963) % (Math.PI * 2);
          const jitterR = 14 + ((idx * 17) % 54);
          const node = {
            id: raw.id,
            raw,
            label: String(raw.label || raw.title || raw.id.slice(0, 10)),
            kind: raw.kind || 'memory',
            collection: raw.collection || '',
            ns: raw.display_namespace || cleanDisplayNs(raw.namespace, raw.collection),
            state: nState,
            isDream,
            tier: raw.tier || '',
            okfType: raw.okf_type || '',
            trustTier: raw.trust_tier || '',
            staleAfter: raw.stale_after || '',
            expiresAt: raw.expires_at || '',
            hasContradiction: Boolean(raw.has_contradiction),
            accessCount: access,
            snippet: raw.snippet || '',
            clusterKey: cKey,
            color: cl?.color || '#5B5BD6',
            r,
            x: prev ? prev.x : (state.memGraphFocus === raw.id ? 0 : (cl ? cl.ax + Math.cos(jitterAng) * jitterR : Math.cos(jitterAng) * 80)),
            y: prev ? prev.y : (state.memGraphFocus === raw.id ? 0 : (cl ? cl.ay + Math.sin(jitterAng) * jitterR : Math.sin(jitterAng) * 80)),
            vx: prev ? prev.vx : 0,
            vy: prev ? prev.vy : 0,
            fx: prev?.fx ?? (state.memGraphFocus === raw.id ? 0 : null),
            fy: prev?.fy ?? (state.memGraphFocus === raw.id ? 0 : null),
            deg: d,
          };
          nextNodes.push(node);
          nextMap.set(node.id, node);
        });

        // Pair multiplicity for subtle Bezier curve separation
        const pairCounts = new Map();
        const pairSeen = new Map();
        visEdges.forEach(e => {
          const pk = e.from < e.to ? `${e.from}|${e.to}` : `${e.to}|${e.from}`;
          pairCounts.set(pk, (pairCounts.get(pk) || 0) + 1);
        });
        const nextEdges = visEdges.map(e => {
          const pk = e.from < e.to ? `${e.from}|${e.to}` : `${e.to}|${e.from}`;
          const total = pairCounts.get(pk) || 1;
          const idx = pairSeen.get(pk) || 0;
          pairSeen.set(pk, idx + 1);
          const curveOffset = total === 1 ? 0.08 : ((idx - (total - 1) / 2) * 0.24);
          return {
            from: nextMap.get(e.from),
            to: nextMap.get(e.to),
            kind: e.kind || 'relation',
            label: e.label || '',
            curve: curveOffset,
          };
        }).filter(e => e.from && e.to && e.from !== e.to);

        memSim.nodes = nextNodes;
        memSim.nodeMap = nextMap;
        memSim.edges = nextEdges;
        memSim.clusters = clusters;
        memSim.insights = computeClientInsights(nextNodes, nextEdges);
        memSim.labelWidthCache.clear();
        return { totalAll: allMems.length, shownMems: mems.length };
      }

      function stepMemSim() {
        memSim.raf = 0;
        if (state.space !== 'memory' || state.memView !== 'graph') return;
        const nodes = memSim.nodes;
        const edges = memSim.edges;
        const nLen = nodes.length;
        const alpha = memSim.alpha;
        let totalKE = 0;

        if (!state.memPhysicsPaused && alpha > 0.004 && nLen > 0) {
          // Generous pairwise repulsion + breathing room so nodes never clump
          const repK = nLen > 120 ? 2200 : 3200;
          for (let i = 0; i < nLen; i++) {
            const a = nodes[i];
            for (let j = i + 1; j < nLen; j++) {
              const b = nodes[j];
              let dx = b.x - a.x;
              let dy = b.y - a.y;
              let distSq = dx * dx + dy * dy;
              if (distSq < 1) { dx = (i % 2 ? 1 : -1) * 0.5; dy = 0.5; distSq = 0.5; }
              if (distSq > 176400) continue; // cutoff at 420px
              const dist = Math.sqrt(distSq);
              let force = (repK / distSq) * alpha;
              const minSep = a.r + b.r + 30;
              if (dist < minSep) force += ((minSep - dist) * 0.36);
              const fx = (dx / dist) * force;
              const fy = (dy / dist) * force;
              a.vx -= fx; a.vy -= fy;
              b.vx += fx; b.vy += fy;
            }
          }

          // Spring attraction along edges
          for (let i = 0; i < edges.length; i++) {
            const e = edges[i];
            const a = e.from, b = e.to;
            const dx = b.x - a.x;
            const dy = b.y - a.y;
            const dist = Math.max(1, Math.hypot(dx, dy));
            const targetLen = e.kind === 'supersedes' ? 88 : (e.kind === 'shared_tag' ? 164 : 118);
            const k = e.kind === 'shared_tag' ? 0.012 : (e.kind === 'supersedes' ? 0.05 : 0.032);
            const force = (dist - targetLen) * k * alpha;
            const fx = (dx / dist) * force;
            const fy = (dy / dist) * force;
            a.vx += fx; a.vy += fy;
            b.vx -= fx; b.vy -= fy;
          }

          // Gentle cluster gravity & energy accounting
          for (let i = 0; i < nLen; i++) {
            const n = nodes[i];
            if (n.fx != null && n.fy != null) {
              n.x = n.fx; n.y = n.fy; n.vx = 0; n.vy = 0; continue;
            }
            const cl = memSim.clusters.get(n.clusterKey);
            if (cl) {
              n.vx += (cl.ax - n.x) * 0.019 * alpha;
              n.vy += (cl.ay - n.y) * 0.019 * alpha;
            }
            n.vx += -n.x * 0.008 * alpha;
            n.vy += -n.y * 0.008 * alpha;
            n.vx *= 0.80;
            n.vy *= 0.80;
            const speed = Math.hypot(n.vx, n.vy);
            if (speed > 18) { n.vx = (n.vx / speed) * 18; n.vy = (n.vy / speed) * 18; }
            totalKE += n.vx * n.vx + n.vy * n.vy;
            n.x += n.vx;
            n.y += n.vy;
            const maxR = Math.max(520, Math.sqrt(Math.max(1, nLen)) * 54);
            const rDist = Math.hypot(n.x, n.y);
            if (rDist > maxR) {
              n.x = (n.x / rDist) * maxR;
              n.y = (n.y / rDist) * maxR;
            }
          }

          memSim.alpha *= 0.962;
        }

        drawMemCanvas();
        if (!state.memPhysicsPaused && memSim.alpha > 0.004 && totalKE > 0.08) {
          memSim.raf = requestAnimationFrame(stepMemSim);
        }
      }

      // Measure & cache label width in CSS screen pixels
      function measureGraphLabel(ctx, text, font) {
        const key = font + '|' + text;
        const cached = memSim.labelWidthCache.get(key);
        if (cached != null) return cached;
        ctx.font = font;
        const w = ctx.measureText(text).width;
        if (memSim.labelWidthCache.size > 1200) memSim.labelWidthCache.clear();
        memSim.labelWidthCache.set(key, w);
        return w;
      }

      function drawMemCanvas() {
        const canvas = syncMemCanvasSize();
        if (!canvas) return;
        const ctx = canvas.getContext('2d');
        if (!ctx) return;
        const T = readGraphTheme();
        const { width, height, dpr } = memSim;
        // Apply DPR EXACTLY ONCE — NEVER apply world zoom scale to text rendering!
        ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
        ctx.clearRect(0, 0, width, height);
        ctx.fillStyle = T.canvasBg;
        ctx.fillRect(0, 0, width, height);

        const nodes = memSim.nodes;
        if (!nodes.length) {
          ctx.fillStyle = T.ink3;
          ctx.font = `500 13px ${GRAPH_FONT_STACK}`;
          ctx.textAlign = 'center';
          ctx.textBaseline = 'middle';
          const msg = state.memGraphLoading
            ? (state.memGraphSource === 'wiki' ? 'Loading wiki graph…' : 'Loading memory graph…')
            : (state.memGraphSource === 'wiki'
              ? (state.wikiUnlocked ? 'No wiki pages built yet. Switch to Wiki and click Rebuild Wiki.' : 'Wiki is locked. Unlock to inspect the knowledge graph.')
              : 'No memory nodes match the current filters.');
          ctx.fillText(msg, width / 2, height / 2);
          return;
        }

        const z = state.memGraphZoom;
        const pan = state.memGraphPan;
        const toSX = wx => wx * z + pan.x;
        const toSY = wy => wy * z + pan.y;
        const nodeSR = n => Math.max(4.5, Math.min(22, n.r * Math.pow(Math.max(0.25, z), 0.55)));
        const mode = state.memGraphMode;
        const ins = memSim.insights;
        const hubIds = new Set((ins?.hubs || []).map(h => h.id));
        const gapSet = new Set((ins?.knowledgeGaps || []).map(g => String(g).toLowerCase()));
        const crossEdgeSet = new Set((ins?.surprisingCrossClusterLinks || []).map(l => `${l.source}|${l.target}`));

        const rawFocusId = memSim.hoverId || state.memSelectedId;
        const focusId = rawFocusId && nodes.some(n => n.id === rawFocusId) ? rawFocusId : null;
        const searchNeedle = (state.memSearch || '').trim().toLowerCase();
        const neigh = new Set();
        if (focusId) {
          neigh.add(focusId);
          memSim.edges.forEach(e => {
            if (e.from.id === focusId) neigh.add(e.to.id);
            if (e.to.id === focusId) neigh.add(e.from.id);
          });
        }

        // 1. Subtle community/cluster backdrops (OFF by default per ARI-06)
        if (state.memEdgeTypes.clusters && !state.memGraphFocus && memSim.clusters.size > 1 && mode !== 'type') {
          memSim.clusters.forEach((cl, key) => {
            const members = nodes.filter(n => n.clusterKey === key);
            if (members.length < 2) return;
            let cx = 0, cy = 0;
            members.forEach(m => { cx += toSX(m.x); cy += toSY(m.y); });
            cx /= members.length; cy /= members.length;
            let maxD = 32;
            members.forEach(m => { maxD = Math.max(maxD, Math.hypot(toSX(m.x) - cx, toSY(m.y) - cy) + nodeSR(m) + 18); });
            ctx.save();
            ctx.beginPath();
            ctx.arc(cx, cy, maxD, 0, Math.PI * 2);
            ctx.fillStyle = cl.color;
            ctx.globalAlpha = T.isDark ? 0.06 : 0.045;
            ctx.fill();
            ctx.globalAlpha = T.isDark ? 0.22 : 0.16;
            ctx.strokeStyle = cl.color;
            ctx.lineWidth = 1;
            ctx.stroke();
            const rawLbl = cl.key || key;
            const shortKey = rawLbl.length > 28 ? rawLbl.slice(0, 27) + '…' : rawLbl;
            ctx.globalAlpha = 0.78;
            ctx.fillStyle = T.ink3;
            ctx.font = `600 10.5px ${GRAPH_FONT_STACK}`;
            ctx.textAlign = 'center';
            ctx.textBaseline = 'bottom';
            ctx.fillText(shortKey, cx, cy - maxD - 4);
            ctx.restore();
          });
        }

        // 2. Curved directed edges in screen space (8-predicate palette per ARI-06)
        const PRED_COLOR = {
          supersedes: T.isDark ? '#38BDF8' : '#0369A1',
          contradicts: T.isDark ? '#FCA5A5' : '#991B1B',
          corroborates: T.isDark ? '#86EFAC' : '#166534',
          extends: T.isDark ? '#93C5FD' : '#1D4ED8',
          complements: T.isDark ? '#C4B5FD' : '#5B21B6',
          derived_from: T.isDark ? '#9CB0C0' : '#475569',
          evidenced_by: T.isDark ? '#2DD4BF' : '#0F766E',
          part_of: T.isDark ? '#FCD34D' : '#92400E',
        };
        memSim.edges.forEach(e => {
          const ax = toSX(e.from.x), ay = toSY(e.from.y);
          const bx = toSX(e.to.x), by = toSY(e.to.y);
          const br = nodeSR(e.to);
          const isHot = focusId && (e.from.id === focusId || e.to.id === focusId);
          const isDim = focusId && !isHot;
          const pred = String(e.label || e.kind || '').toLowerCase();
          const predColor = PRED_COLOR[pred] || null;
          const isCross = mode === 'insights' && (crossEdgeSet.has(`${e.from.id}|${e.to.id}`) || crossEdgeSet.has(`${e.to.id}|${e.from.id}`) || (e.from.clusterKey !== e.to.clusterKey));
          const dx = bx - ax, dy = by - ay;
          const dist = Math.max(1, Math.hypot(dx, dy));
          const nx = -dy / dist, ny = dx / dist;
          const mx = (ax + bx) / 2 + nx * dist * (e.curve || 0.08);
          const my = (ay + by) / 2 + ny * dist * (e.curve || 0.08);
          const tdx = bx - mx, tdy = by - my;
          const tLen = Math.max(1, Math.hypot(tdx, tdy));
          const ex = bx - (tdx / tLen) * (br + 3);
          const ey = by - (tdy / tLen) * (br + 3);

          ctx.save();
          ctx.beginPath();
          if (isCross || pred === 'contradicts') ctx.setLineDash([6, 4]);
          else if (e.kind === 'supersedes' || pred === 'derived_from') ctx.setLineDash([5, 4]);
          else if (pred === 'evidenced_by') ctx.setLineDash([2, 3]);
          else if (e.kind === 'shared_tag') ctx.setLineDash([2, 4]);
          ctx.moveTo(ax, ay);
          ctx.quadraticCurveTo(mx, my, ex, ey);
          if (isCross) {
            ctx.strokeStyle = '#CD2E3A';
            ctx.lineWidth = isHot ? 2.4 : 1.7;
            ctx.globalAlpha = isDim ? 0.14 : 0.88;
          } else if (isHot) {
            ctx.strokeStyle = predColor || (e.kind === 'supersedes' ? T.warn : (e.kind === 'evidence' ? T.ok : T.accent));
            ctx.lineWidth = pred === 'contradicts' ? 2.4 : 2;
            ctx.globalAlpha = 0.95;
          } else {
            ctx.strokeStyle = predColor || (e.kind === 'supersedes' ? T.warn : (e.kind === 'evidence' ? T.ok : T.edge));
            ctx.lineWidth = e.kind === 'shared_tag' ? 0.9 : (pred === 'contradicts' ? 1.8 : 1.25);
            ctx.globalAlpha = isDim ? 0.10 : (mode === 'insights' ? 0.28 : (e.kind === 'shared_tag' ? 0.36 : 0.62));
          }
          ctx.stroke();
          ctx.setLineDash([]);

          if (e.kind !== 'shared_tag' && dist > 26 && (!isDim || isHot)) {
            const ang = Math.atan2(ey - my, ex - mx);
            const al = isHot ? 6.5 : 5;
            ctx.beginPath();
            ctx.moveTo(ex, ey);
            ctx.lineTo(ex - Math.cos(ang - 0.46) * al, ey - Math.sin(ang - 0.46) * al);
            ctx.lineTo(ex - Math.cos(ang + 0.46) * al, ey - Math.sin(ang + 0.46) * al);
            ctx.closePath();
            ctx.fillStyle = ctx.strokeStyle;
            ctx.fill();
            // Inline directional edge label on hover/select
            if (isHot && e.label && dist > 56) {
              ctx.font = `600 10px ${GRAPH_FONT_STACK}`;
              ctx.textAlign = 'center';
              ctx.textBaseline = 'middle';
              ctx.fillStyle = T.surface;
              const tw = ctx.measureText(e.label).width + 6;
              ctx.fillRect(mx - tw / 2, my - 7, tw, 14);
              ctx.fillStyle = predColor || T.ink;
              ctx.fillText(e.label, mx, my);
            }
          }
          ctx.restore();
        });

        // 3. Nodes in screen space (zero text drawn in this loop)
        const nodeColor = n => {
          if (mode === 'type') return T.typeColors[n.kind] || n.color || T.accentFill;
          return n.color || T.accentFill;
        };
        const screenNodes = nodes.map(n => ({ n, sx: toSX(n.x), sy: toSY(n.y), sr: nodeSR(n) }));
        screenNodes.forEach(({ n, sx, sy, sr }) => {
          if (sx < -40 || sx > width + 40 || sy < -40 || sy > height + 40) return;
          const isSel = n.id === state.memSelectedId;
          const isHover = n.id === memSim.hoverId;
          const isNeigh = focusId && neigh.has(n.id);
          const isHub = hubIds.has(n.id);
          const isGap = (n.deg || 0) === 0 || gapSet.has(n.label.toLowerCase()) || gapSet.has(String(n.id).toLowerCase());
          const hitSearch = Boolean(searchNeedle && (n.label.toLowerCase().includes(searchNeedle) || n.ns.toLowerCase().includes(searchNeedle)));
          const isDim = Boolean((focusId && !isNeigh) || (searchNeedle && !hitSearch));

          ctx.save();
          ctx.globalAlpha = isDim ? 0.15 : 1;
          ctx.translate(sx, sy);
          const fill = nodeColor(n);

          if (isSel || isHover || hitSearch || (mode === 'insights' && isHub)) {
            ctx.beginPath();
            ctx.arc(0, 0, sr + 4.5, 0, Math.PI * 2);
            ctx.strokeStyle = isSel ? T.accent : (hitSearch ? T.warn : (isHover ? T.ink2 : '#1D56B8'));
            ctx.lineWidth = isSel ? 2.2 : (isHub ? 2 : 1.6);
            ctx.stroke();
          }

          if (n.kind === 'evidence' || n.kind === 'evidence_chunk') {
            const s = sr * 1.55;
            ctx.beginPath();
            ctx.roundRect(-s / 2, -s / 2, s, s, 3);
            ctx.fillStyle = T.ok;
            ctx.fill();
            ctx.strokeStyle = isSel || isHover ? T.ink : T.surface;
            ctx.lineWidth = isSel || isHover ? 2 : 1.2;
            ctx.stroke();
          } else if (n.kind === 'source' || n.kind === 'semantic') {
            const s = sr * 1.25;
            ctx.beginPath();
            ctx.moveTo(0, -s); ctx.lineTo(s, 0); ctx.lineTo(0, s); ctx.lineTo(-s, 0);
            ctx.closePath();
            ctx.fillStyle = fill;
            ctx.fill();
            ctx.strokeStyle = isSel || isHover ? T.ink : T.surface;
            ctx.lineWidth = isSel || isHover ? 2 : 1.4;
            ctx.stroke();
          } else {
            // ARI-06: Tier shapes (T0 dashed circle, T1 hollow ring + TTL arc, T2 solid + decay ring, T3 hexagonal shield + trust ring, T4 ghost dot 0.75)
            const tierLow = String(n.tier || '').toLowerCase();
            const isT4 = n.state === 'archived' || n.state === 'retracted' || tierLow === 't4' || tierLow.includes('archive');
            const isT3 = tierLow === 't3' || tierLow === 'l3-project' || String(n.okfType || '').length > 0;
            const isT0 = tierLow === 't0' || tierLow === 'working';
            const isT1 = tierLow === 't1' || tierLow === 'l1-atom' || tierLow === 'short_term';

            if (isT4) {
              ctx.globalAlpha = isDim ? 0.12 : 0.75;
              ctx.beginPath();
              ctx.arc(0, 0, Math.max(4, sr * 0.85), 0, Math.PI * 2);
              ctx.fillStyle = T.isDark ? '#94A3B8' : '#475569';
              ctx.fill();
              if (n.state === 'retracted') {
                ctx.strokeStyle = T.err;
                ctx.lineWidth = 1.6;
                ctx.beginPath();
                ctx.moveTo(-sr * 0.6, sr * 0.6); ctx.lineTo(sr * 0.6, -sr * 0.6);
                ctx.stroke();
              }
            } else if (isT3) {
              // Hexagonal shield + outer trust ring (exempt from decay)
              const drawHex = r => {
                ctx.beginPath();
                for (let k = 0; k < 6; k++) {
                  const a = (Math.PI / 3) * k - Math.PI / 6;
                  const px = Math.cos(a) * r, py = Math.sin(a) * r;
                  if (k === 0) ctx.moveTo(px, py); else ctx.lineTo(px, py);
                }
                ctx.closePath();
              };
              drawHex(sr + 3);
              ctx.strokeStyle = String(n.trustTier || '').toLowerCase().includes('human')
                ? (T.isDark ? '#86EFAC' : '#166534')
                : (T.isDark ? '#93C5FD' : '#1D4ED8');
              ctx.lineWidth = 1.8;
              ctx.stroke();
              drawHex(sr);
              ctx.fillStyle = T.isDark ? '#172554' : '#DBEAFE';
              ctx.fill();
              ctx.strokeStyle = T.isDark ? '#93C5FD' : '#1D4ED8';
              ctx.lineWidth = 1.5;
              ctx.stroke();
            } else if (isT0) {
              ctx.beginPath();
              ctx.arc(0, 0, sr, 0, Math.PI * 2);
              ctx.fillStyle = T.isDark ? '#1E293B' : '#EEF2F6';
              ctx.fill();
              ctx.setLineDash([3, 2.5]);
              ctx.strokeStyle = T.isDark ? '#CBD5E1' : '#334155';
              ctx.lineWidth = 1.6;
              ctx.stroke();
              ctx.setLineDash([]);
            } else if (isT1) {
              // Hollow ring + TTL countdown arc
              ctx.beginPath();
              ctx.arc(0, 0, sr, 0, Math.PI * 2);
              ctx.fillStyle = T.surface;
              ctx.fill();
              ctx.strokeStyle = T.isDark ? '#7DD3FC' : '#0369A1';
              ctx.lineWidth = 2;
              ctx.stroke();
              ctx.beginPath();
              ctx.arc(0, 0, sr + 2.5, -Math.PI / 2, Math.PI * 0.85);
              ctx.strokeStyle = T.isDark ? '#38BDF8' : '#0284C7';
              ctx.lineWidth = 1.4;
              ctx.stroke();
            } else if (mode === 'insights' && isGap) {
              ctx.beginPath();
              ctx.arc(0, 0, sr, 0, Math.PI * 2);
              ctx.fillStyle = T.surface;
              ctx.fill();
              ctx.setLineDash([3, 2.5]);
              ctx.strokeStyle = T.warn;
              ctx.lineWidth = 1.8;
              ctx.stroke();
              ctx.setLineDash([]);
            } else {
              // T2 solid filled circle + bounded decay ring
              ctx.beginPath();
              ctx.arc(0, 0, sr, 0, Math.PI * 2);
              ctx.fillStyle = isSel ? T.accentFill : (n.isDream ? (T.isDark ? '#2DD4BF' : '#0F766E') : fill);
              ctx.fill();
              ctx.strokeStyle = T.surface;
              ctx.lineWidth = 1.4;
              ctx.stroke();
              if (n.accessCount > 0 || tierLow === 't2' || tierLow === 'l2-scenario') {
                ctx.beginPath();
                ctx.arc(0, 0, sr + 2.4, -Math.PI / 2, Math.PI * 1.15);
                ctx.strokeStyle = T.isDark ? '#5EEAD4' : '#0F766E';
                ctx.lineWidth = 1.3;
                ctx.stroke();
              }
            }
          }
          ctx.restore();
        });

        // 4. Crisp screen-space labels with greedy spatial-grid bounding-box collision culling + hysteresis
        // Priority: selected (always shown!) -> hovered -> direct neighbors -> search -> hubs -> remaining
        const cellW = 72, cellH = 24;
        const grid = new Map();
        const padX = 5, padY = 2;
        const collideAndInsert = (box, force) => {
          const x0 = Math.floor(box.x / cellW);
          const x1 = Math.floor((box.x + box.w) / cellW);
          const y0 = Math.floor(box.y / cellH);
          const y1 = Math.floor((box.y + box.h) / cellH);
          if (!force) {
            for (let gx = x0; gx <= x1; gx++) {
              for (let gy = y0; gy <= y1; gy++) {
                const list = grid.get(gx + ',' + gy);
                if (!list) continue;
                for (let k = 0; k < list.length; k++) {
                  const o = list[k];
                  if (box.x < o.x + o.w && box.x + box.w > o.x && box.y < o.y + o.h && box.y + box.h > o.y) {
                    return false;
                  }
                }
              }
            }
          }
          for (let gx = x0; gx <= x1; gx++) {
            for (let gy = y0; gy <= y1; gy++) {
              const key = gx + ',' + gy;
              let list = grid.get(key);
              if (!list) { list = []; grid.set(key, list); }
              list.push(box);
            }
          }
          return true;
        };

        const candidates = screenNodes
          .filter(({ sx, sy }) => sx >= -60 && sx <= width + 60 && sy >= -20 && sy <= height + 20)
          .map(({ n, sx, sy, sr }) => {
            const isSel = n.id === state.memSelectedId;
            const isHover = n.id === memSim.hoverId;
            const isNeigh = Boolean(focusId && neigh.has(n.id));
            const isHub = hubIds.has(n.id);
            const hitSearch = Boolean(searchNeedle && (n.label.toLowerCase().includes(searchNeedle) || n.ns.toLowerCase().includes(searchNeedle)));
            const wasShown = memSim.lastShownLabels.has(n.id);
            let tier = 5;
            if (isSel) tier = 0;
            else if (isHover) tier = 1;
            else if (isNeigh) tier = 2;
            else if (hitSearch) tier = 3;
            else if (isHub || (n.deg || 0) >= 3) tier = 4;
            const isDim = Boolean((focusId && !isNeigh) || (searchNeedle && !hitSearch));
            const rank = (wasShown ? 2.5 : 0) + (n.deg || 0) * 1.4 + Math.log1p(n.accessCount || 0) * 0.6;
            return { n, sx, sy, sr, isSel, isHover, isNeigh, isHub, isDim, tier, rank };
          })
          .sort((a, b) => (a.tier - b.tier) || (b.rank - a.rank));

        const nextShown = new Set();
        const placed = [];
        const maxRegularLabels = width < 520 ? 18 : 54;
        let regularDrawn = 0;

        candidates.forEach(c => {
          if (c.isDim && c.tier > 3) return;
          if (!c.isSel && !c.isHover && c.tier >= 5 && regularDrawn >= maxRegularLabels) return;
          const bold = c.isSel || c.isHover || (mode === 'insights' && c.isHub);
          const font = `${bold ? 650 : 500} ${bold ? 11.5 : 11}px ${GRAPH_FONT_STACK}`;
          const maxChars = c.isSel || c.isHover ? 34 : 22;
          const txt = c.n.label.length > maxChars ? c.n.label.slice(0, maxChars - 1) + '…' : c.n.label;
          const tw = measureGraphLabel(ctx, txt, font);
          const bh = (bold ? 15 : 14) + padY * 2;
          const bw = tw + padX * 2;
          const pad = 8;
          let bx = c.sx - bw / 2;
          if (bx < pad) bx = pad;
          if (bx + bw > width - pad) bx = Math.max(pad, width - pad - bw);
          let by = c.sy + c.sr + 4;
          if (by + bh > height - pad) by = Math.max(pad, c.sy - c.sr - 4 - bh);
          const box = { x: bx - 3, y: by - 2, w: bw + 6, h: bh + 4 };
          // Selected node label is GUARANTEED visible (never culled)
          if (collideAndInsert(box, c.isSel)) {
            placed.push({ c, txt, font, bx, by, bw, bh, bold });
            nextShown.add(c.n.id);
            if (c.tier >= 4) regularDrawn++;
          }
        });
        memSim.lastShownLabels = nextShown;

        // Draw labels back-to-front so selected/hovered pill always sits on top
        for (let i = placed.length - 1; i >= 0; i--) {
          const { c, txt, font, bx, by, bw, bh, bold } = placed[i];
          ctx.save();
          ctx.globalAlpha = c.isDim ? 0.25 : 1;
          ctx.beginPath();
          ctx.roundRect(bx, by, bw, bh, 5);
          ctx.fillStyle = T.labelBg;
          ctx.fill();
          if (c.isSel || c.isHover) {
            ctx.strokeStyle = c.isSel ? T.accent : T.labelBorder;
            ctx.lineWidth = c.isSel ? 1.25 : 1;
            ctx.stroke();
          }
          ctx.font = font;
          ctx.textAlign = 'center';
          ctx.textBaseline = 'middle';
          ctx.fillStyle = bold ? T.ink : T.ink2;
          ctx.fillText(txt, bx + bw / 2, by + bh / 2 + 0.5);
          ctx.restore();
        }
      }

      function showCanvasTip(node, sx, sy) {
        const tipEl = byId('mem-canvas-tip');
        const wrap = byId('mem-graph-wrap');
        if (!tipEl || !wrap || isMobile() || !node) { if (tipEl) tipEl.hidden = true; return; }
        const parts = [el('div', node.label, 'ct-title')];
        const metaBits = [node.collection, node.ns, node.isDream ? 'dream' : node.state].filter(Boolean);
        if (node.accessCount) metaBits.push(`${node.accessCount} accesses`);
        parts.push(el('div', metaBits.join(' · '), 'ct-meta'));
        if (node.snippet) parts.push(el('div', node.snippet, 'ct-snip'));
        tipEl.replaceChildren(...parts);
        tipEl.hidden = false;
        const maxX = Math.max(8, wrap.clientWidth - 292);
        const maxY = Math.max(8, wrap.clientHeight - 130);
        tipEl.style.left = Math.min(maxX, Math.max(8, sx + 14)) + 'px';
        tipEl.style.top = Math.min(maxY, Math.max(8, sy + 14)) + 'px';
      }

      function bindMemCanvasEvents() {
        const canvas = byId('mem-graph-canvas');
        const wrap = byId('mem-graph-wrap');
        if (!canvas || !wrap || memSim.pointerBound) return;
        memSim.pointerBound = true;

        const pointers = new Map();
        let panStart = null;
        let pinchStart = null;
        let dragOffset = null;
        let lastTap = { t: 0, id: null };

        const getXY = e => {
          const rect = canvas.getBoundingClientRect();
          return { x: e.clientX - rect.left, y: e.clientY - rect.top };
        };

        canvas.addEventListener('pointerdown', e => {
          if (e.pointerType === 'mouse' && e.button !== 0) return;
          try { canvas.setPointerCapture(e.pointerId); } catch (_) {}
          const pt = getXY(e);
          pointers.set(e.pointerId, pt);

          if (pointers.size === 2) {
            const [p1, p2] = [...pointers.values()];
            const mid = { x: (p1.x + p2.x) / 2, y: (p1.y + p2.y) / 2 };
            pinchStart = {
              dist: Math.max(10, Math.hypot(p1.x - p2.x, p1.y - p2.y)),
              zoom: state.memGraphZoom,
              world: memScreenToWorld(mid.x, mid.y),
            };
            memSim.dragId = null;
            panStart = null;
            return;
          }

          const hit = hitTestMemNode(pt.x, pt.y);
          if (hit) {
            const w = memScreenToWorld(pt.x, pt.y);
            memSim.dragId = hit.id;
            memSim.dragMoved = false;
            dragOffset = { dx: hit.x - w.x, dy: hit.y - w.y };
            hit.fx = hit.x; hit.fy = hit.y;
            wakeMemSim(0.32);
          } else {
            panStart = { x: e.clientX - state.memGraphPan.x, y: e.clientY - state.memGraphPan.y };
            wrap.classList.add('panning');
          }
        });

        canvas.addEventListener('pointermove', e => {
          const pt = getXY(e);
          if (pointers.has(e.pointerId)) pointers.set(e.pointerId, pt);

          if (pointers.size === 2 && pinchStart) {
            const [p1, p2] = [...pointers.values()];
            const mid = { x: (p1.x + p2.x) / 2, y: (p1.y + p2.y) / 2 };
            const nz = Math.min(3.2, Math.max(0.22, pinchStart.zoom * (Math.hypot(p1.x - p2.x, p1.y - p2.y) / pinchStart.dist)));
            state.memGraphZoom = nz;
            state.memGraphPan = {
              x: mid.x - pinchStart.world.x * nz,
              y: mid.y - pinchStart.world.y * nz,
            };
            state.memGraphModified = true;
            applyMemGraphTransform();
            return;
          }

          if (memSim.dragId) {
            const n = memSim.nodeMap.get(memSim.dragId);
            if (n) {
              const w = memScreenToWorld(pt.x, pt.y);
              if (Math.hypot(w.x + dragOffset.dx - n.x, w.y + dragOffset.dy - n.y) > 2) memSim.dragMoved = true;
              n.fx = w.x + dragOffset.dx;
              n.fy = w.y + dragOffset.dy;
              n.x = n.fx; n.y = n.fy;
              state.memGraphModified = true;
              wakeMemSim(0.28);
            }
            return;
          }

          if (panStart) {
            state.memGraphPan = { x: e.clientX - panStart.x, y: e.clientY - panStart.y };
            state.memGraphModified = true;
            applyMemGraphTransform();
            return;
          }

          const hit = hitTestMemNode(pt.x, pt.y);
          const nextHover = hit ? hit.id : null;
          if (nextHover !== memSim.hoverId) {
            memSim.hoverId = nextHover;
            canvas.style.cursor = hit ? 'pointer' : 'grab';
            drawMemCanvas();
          }
          showCanvasTip(hit, pt.x, pt.y);
        });

        const endPointer = e => {
          const pt = getXY(e);
          pointers.delete(e.pointerId);
          if (memSim.dragId) {
            const n = memSim.nodeMap.get(memSim.dragId);
            const wasMoved = memSim.dragMoved;
            memSim.dragId = null;
            dragOffset = null;
            if (n && !wasMoved) {
              // Tap / click node
              const now = Date.now();
              if (lastTap.id === n.id && now - lastTap.t < 320) {
                // Double tap -> ego-focus
                lastTap = { t: 0, id: null };
                if (n.kind === 'memory') {
                  state.memGraphFocus = state.memGraphFocus === n.id ? null : n.id;
                  state.memSelectedId = n.id;
                  renderMemory();
                }
              } else {
                lastTap = { t: now, id: n.id };
                if (state.memGraphSource === 'wiki' && n.path) {
                  state.memSelectedId = n.id;
                  loadWikiInspector(n.path);
                  drawMemCanvas(); syncMemGraphControls();
                  if (isCompact()) openSheet('Wiki Reader', byId('mem-inspector'), { borrow: true, restoreFocus: canvas, kind: 'mem-reader' });
                } else if (n.kind === 'memory') {
                  state.memSelectedId = n.id;
                  loadMemoryDetail(n.id, n.collection);
                  drawMemCanvas();
                  syncMemGraphControls();
                  if (isCompact()) openSheet('Memory Reader', byId('mem-inspector'), { borrow: true, restoreFocus: canvas, kind: 'mem-reader' });
                } else if (n.kind === 'evidence' || n.kind === 'evidence_chunk') {
                  openInWorkbench(evidenceQuery(n.label), 'evidence.sql');
                }
              }
            } else if (n && wasMoved) {
              // Release pin smoothly so physics keeps things organic
              n.fx = null; n.fy = null;
            }
          }
          if (pointers.size === 0) {
            panStart = null;
            pinchStart = null;
            wrap.classList.remove('panning');
          }
        };
        canvas.addEventListener('pointerup', endPointer);
        canvas.addEventListener('pointercancel', endPointer);
        canvas.addEventListener('pointerleave', () => {
          memSim.hoverId = null;
          const tipEl = byId('mem-canvas-tip');
          if (tipEl) tipEl.hidden = true;
          drawMemCanvas();
        });
        canvas.addEventListener('keydown', e => {
          const list = memSim.nodes;
          if (!list.length) return;
          if (e.key === 'ArrowRight' || e.key === 'ArrowDown' || (e.key === 'Tab' && !e.shiftKey)) {
            if (e.key === 'Tab' && memSim.kbIndex >= list.length - 1) return;
            e.preventDefault();
            memSim.kbIndex = (memSim.kbIndex + 1) % list.length;
            const n = list[memSim.kbIndex];
            state.memSelectedId = n.id;
            if (state.memGraphSource === 'wiki' && n.path) loadWikiInspector(n.path);
            else if (n.kind === 'memory') loadMemoryDetail(n.id, n.collection);
            drawMemCanvas(); syncMemGraphControls();
          } else if (e.key === 'ArrowLeft' || e.key === 'ArrowUp' || (e.key === 'Tab' && e.shiftKey)) {
            if (e.key === 'Tab' && memSim.kbIndex <= 0) return;
            e.preventDefault();
            memSim.kbIndex = (memSim.kbIndex - 1 + list.length) % list.length;
            const n = list[memSim.kbIndex];
            state.memSelectedId = n.id;
            if (state.memGraphSource === 'wiki' && n.path) loadWikiInspector(n.path);
            else if (n.kind === 'memory') loadMemoryDetail(n.id, n.collection);
            drawMemCanvas(); syncMemGraphControls();
          } else if (e.key === 'Enter' && state.memSelectedId) {
            e.preventDefault();
            const n = memSim.nodeMap.get(state.memSelectedId);
            if (!n) return;
            if (state.memGraphSource === 'wiki' && n.path) openWikiPage(n.path);
            else { state.memGraphFocus = state.memGraphFocus === n.id ? null : n.id; renderMemory(); }
          } else if (e.key === 'Escape') {
            state.memSelectedId = null;
            state.memGraphFocus = null;
            memSim.kbIndex = -1;
            drawMemCanvas(); syncMemGraphControls();
          } else if (e.key === '+' || e.key === '=') {
            e.preventDefault(); byId('mg-in')?.click();
          } else if (e.key === '-') {
            e.preventDefault(); byId('mg-out')?.click();
          } else if (e.key === '0') {
            e.preventDefault(); fitMemGraph();
          }
        });
        canvas.addEventListener('wheel', e => {
          e.preventDefault();
          const pt = getXY(e);
          const before = memScreenToWorld(pt.x, pt.y);
          const factor = e.deltaY < 0 ? 1.12 : 0.89;
          const nz = Math.min(3.2, Math.max(0.22, state.memGraphZoom * factor));
          state.memGraphZoom = nz;
          state.memGraphPan = { x: pt.x - before.x * nz, y: pt.y - before.y * nz };
          state.memGraphModified = true;
          applyMemGraphTransform();
        }, { passive: false });
      }

      function renderMemoryGraph(opts = {}) {
        bindMemCanvasEvents();
        const { totalAll, shownMems } = state.memGraphSource === 'wiki'
          ? buildWikiSimulationData(Boolean(opts.preservePositions))
          : buildMemSimulationData(Boolean(opts.preservePositions));
        syncMemGraphControls();
        const srcLabel = state.memGraphSource === 'wiki' ? 'Wiki' : 'Memory';
        byId('mem-graph-note').textContent = `${srcLabel} · ${memSim.nodes.length} nodes · ${memSim.edges.length} edges${totalAll > shownMems ? ` (of ${totalAll})` : ''} · Tab/Arrows to navigate`;
        if (!opts.preservePositions) {
          // Warm up initial layout quickly for 42 ticks with generous spacing
          memSim.alpha = 0.9;
          const prevPaused = state.memPhysicsPaused;
          state.memPhysicsPaused = false;
          for (let k = 0; k < 42; k++) {
            const nodes = memSim.nodes, edges = memSim.edges;
            const nLen = nodes.length;
            const alpha = memSim.alpha;
            const repK = nLen > 120 ? 2200 : 3200;
            for (let i = 0; i < nLen; i++) {
              const a = nodes[i];
              for (let j = i + 1; j < nLen; j++) {
                const b = nodes[j];
                let dx = b.x - a.x, dy = b.y - a.y;
                let ds = dx * dx + dy * dy;
                if (ds < 1) { dx = 0.5; dy = 0.5; ds = 0.5; }
                if (ds > 176400) continue;
                const d = Math.sqrt(ds);
                let f = (repK / ds) * alpha;
                const ms = a.r + b.r + 30;
                if (d < ms) f += (ms - d) * 0.34;
                a.vx -= (dx / d) * f; a.vy -= (dy / d) * f;
                b.vx += (dx / d) * f; b.vy += (dy / d) * f;
              }
            }
            edges.forEach(e => {
              const dx = e.to.x - e.from.x, dy = e.to.y - e.from.y;
              const d = Math.max(1, Math.hypot(dx, dy));
              const f = (d - 118) * 0.032 * alpha;
              e.from.vx += (dx / d) * f; e.from.vy += (dy / d) * f;
              e.to.vx -= (dx / d) * f; e.to.vy -= (dy / d) * f;
            });
            nodes.forEach(n => {
              if (n.fx != null && n.fy != null) { n.x = n.fx; n.y = n.fy; return; }
              const cl = memSim.clusters.get(n.clusterKey);
              if (cl) { n.vx += (cl.ax - n.x) * 0.02 * alpha; n.vy += (cl.ay - n.y) * 0.02 * alpha; }
              n.vx *= 0.8; n.vy *= 0.8;
              n.x += n.vx; n.y += n.vy;
            });
            memSim.alpha *= 0.96;
          }
          state.memPhysicsPaused = prevPaused;
          fitMemGraph();
          wakeMemSim(0.42);
        } else {
          drawMemCanvas();
          wakeMemSim(0.22);
        }
      }

      // Memory Flow & Lifecycle View (/api/memory/telemetry)
      function renderObsBars(title, entries, maxItems = 10) {
        const card = el('div', null, 'obs-card');
        card.append(el('h3', title));
        const list = (entries || []).filter(x => x && x.value != null).slice(0, maxItems);
        if (!list.length) {
          card.append(el('div', 'No data reported yet.', 'muted'));
          return card;
        }
        const maxV = Math.max(1, ...list.map(x => Number(x.count || 0)));
        const wrap = el('div', null, 'obs-bar-list');
        list.forEach(x => {
          const row = el('div', null, 'obs-bar-row');
          const lbl = el('span', String(x.value), 'obs-bar-lbl'); lbl.title = String(x.value);
          const trk = el('div', null, 'obs-bar-track');
          const fill = el('div', null, 'obs-bar-fill');
          fill.style.width = Math.max(3, Math.round((Number(x.count || 0) / maxV) * 100)) + '%';
          trk.append(fill);
          row.append(lbl, trk, el('span', fmtCompact(x.count), 'obs-bar-val'));
          wrap.append(row);
        });
        card.append(wrap);
        return card;
      }

      function normalizeFacetArray(raw) {
        if (!raw) return [];
        if (Array.isArray(raw)) {
          return raw.map(x => ({ value: x.value ?? x.key ?? x.name ?? '-', count: Number(x.count ?? x.hits ?? 0) }));
        }
        if (typeof raw === 'object') {
          return Object.entries(raw).map(([k, v]) => ({ value: k, count: Number(v || 0) })).sort((a, b) => b.count - a.count);
        }
        return [];
      }

      function obsSubtitleBanner(title, desc, actions = []) {
        const b = el('div', null, 'obs-subtitle-banner');
        const txt = el('div');
        txt.append(el('strong', title + ' '), el('span', desc));
        b.append(txt);
        if (actions.length) {
          const act = el('div', null, 'obs-subtitle-actions');
          actions.forEach(a => act.append(a));
          b.append(act);
        }
        return b;
      }

      function bindMemInspectorEmpty(view) {
        const insp = byId('mem-inspector');
        if (!insp) return;
        const copy = {
          telemetry: ['Lifecycle Inspector', 'Click any lifecycle or eviction event row to inspect its transition, namespace, and target record.'],
          dreams: ['Consolidation Inspector', 'Review upkeep & dream consolidation snapshots or run a safe dry-run to preview candidates.'],
          timeline: ['Timeline Inspector', 'Click any memory entry or lifecycle event to inspect details, bitemporal clock, and links.'],
          okf: ['OKF Inspector', 'Select a T0–T4 tier card to browse live records, then click any record to inspect its provenance.'],
          'work-items': ['Work Item Inspector', 'Select any task in the list, Kanban board, or DAG to edit status, inspect linked memories, or export.'],
          wiki: ['Wiki Inspector', 'Select a wiki page to inspect frontmatter, backlinks, and graph neighbors.'],
        };
        const [title, msg] = copy[view] || ['Knowledge Inspector', 'Select any record or node to inspect.'];
        emptyBox(insp, title, msg);
      }

      function renderEventInspector(ev) {
        const insp = byId('mem-inspector');
        if (!insp || !ev) return;
        const parts = [];
        const title = `${ev.action || 'lifecycle'}${ev.reason ? ' · ' + ev.reason : ''}`;
        parts.push(el('div', title, 'insp-name'));
        const badgeRow = el('div'); badgeRow.style.display = 'flex'; badgeRow.style.gap = '6px'; badgeRow.style.flexWrap = 'wrap';
        badgeRow.append(el('span', ev.action || 'event', 'mem-pill'));
        if (ev.collection) badgeRow.append(el('span', ev.collection, 'mem-pill'));
        if (ev.redacted) badgeRow.append(el('span', 'Redacted', 'obs-status-chip stale'));
        parts.push(badgeRow);
        const kvs = el('div', null, 'kv-rows');
        const targetId = ev.record_id || ev.node_id || ev.target_id || '';
        [
          ['Timestamp', ev.ts ? new Date(ev.ts).toLocaleString() : '-'],
          ['Namespace', ev.namespace || ev.scope || '-'],
          ['Collection', ev.collection || '-'],
          ['Transition', ev.transition || [ev.from_state || ev.from_tier, ev.to_state || ev.to_tier].filter(Boolean).join(' → ') || ev.action || '-'],
          ['Reason', ev.reason || '-'],
          ['Strength', ev.retrieval_strength != null ? Number(ev.retrieval_strength).toFixed(2) : '-'],
          ['Target ID', targetId || (ev.redacted ? '(redacted)' : '-')],
        ].forEach(([k, v]) => {
          const r = el('div', null, 'kv-row');
          const vv = el('span', v, 'kv-v mono'); vv.title = v;
          r.append(el('span', k, 'kv-k'), vv);
          kvs.append(r);
        });
        parts.push(kvs);
        if (ev.detail || ev.summary || ev.message) {
          parts.push(el('p', String(ev.detail || ev.summary || ev.message), 'muted'));
        }
        if (targetId && !ev.redacted) {
          const foot = el('div', null, 'insp-foot');
          const inspBtn = el('button', 'Inspect Record', 'btn prominent sm'); inspBtn.type = 'button';
          inspBtn.addEventListener('click', () => {
            state.memSelectedId = targetId;
            loadMemoryDetail(targetId, ev.collection || undefined);
          });
          const graphBtn = el('button', 'Open in Graph', 'btn sm'); graphBtn.type = 'button';
          graphBtn.addEventListener('click', () => {
            if (sheetState?.kind === 'mem-reader') closeSheet(true);
            state.memView = 'graph';
            state.memGraphFocus = targetId;
            state.memSelectedId = targetId;
            renderMemory();
          });
          foot.append(inspBtn, graphBtn);
          parts.push(foot);
        }
        insp.replaceChildren(...parts);
        if (isCompact()) openSheet('Event Inspector', insp, { borrow: true, kind: 'mem-reader' });
      }

      function memWithProvider(path) {
        if (!state.memProviderId) return path;
        const sep = path.includes('?') ? '&' : '?';
        return `${path}${sep}provider=${encodeURIComponent(state.memProviderId)}`;
      }

      function applyMemoryProviderCaps() {
        const caps = state.memActiveCaps || { graph: true, work_items: true, dreams: true, okf_tiers: true, timeline: true, write: true };
        const viewCap = {
          graph: caps.graph !== false,
          'work-items': caps.work_items !== false,
          dreams: caps.dreams !== false,
          okf: caps.okf_tiers !== false,
          timeline: caps.timeline !== false,
          telemetry: (caps.dreams !== false) || (caps.timeline !== false),
        };
        const modeEl = byId('mem-view-mode');
        if (modeEl) {
          modeEl.querySelectorAll('button[data-view]').forEach(btn => {
            const v = btn.dataset.view;
            if (Object.prototype.hasOwnProperty.call(viewCap, v)) {
              btn.hidden = !viewCap[v];
            }
          });
        }
        const newBtn = byId('mem-new-btn');
        if (newBtn) newBtn.hidden = caps.write === false;
        if (Object.prototype.hasOwnProperty.call(viewCap, state.memView) && !viewCap[state.memView]) {
          state.memView = 'list';
        }
      }

      function renderMemoryProviderSwitcher() {
        const host = byId('mem-provider-switcher');
        if (!host) return;
        const list = Array.isArray(state.memProviders) ? state.memProviders : [];
        if (!list.length) { host.hidden = true; return; }
        host.hidden = false;
        host.replaceChildren(...list.map(p => {
          const isAct = (state.memProviderId || list[0]?.id) === p.id;
          const btn = el('button', null, 'mem-provider-pill' + (isAct ? ' active' : ''));
          btn.type = 'button';
          btn.title = p.detail || p.kind || p.id;
          btn.setAttribute('aria-pressed', String(isAct));
          btn.append(el('span', p.display_name || p.id));
          if (p.recommended) btn.append(el('span', 'Recommended', 'mem-provider-rec'));
          btn.addEventListener('click', () => {
            if (state.memProviderId === p.id) return;
            state.memProviderId = p.id;
            state.memActiveCaps = p.capabilities || null;
            state.memCol = '';
            state.memNs = '';
            state.memTag = '';
            state.memOffset = 0;
            state.memFacetsCache.clear();
            state.memTelemetry = null;
            applyMemoryProviderCaps();
            renderMemoryProviderSwitcher();
            renderMemory();
          });
          return btn;
        }));
      }

      async function ensureMemoryProviders() {
        if (state.memProviders.length) {
          applyMemoryProviderCaps();
          renderMemoryProviderSwitcher();
          return;
        }
        try {
          const res = await api('memory/providers');
          const list = Array.isArray(res?.providers) ? res.providers : [];
          state.memProviders = list;
          if (!state.memProviderId) {
            state.memProviderId = res?.active || list.find(x => x.is_default)?.id || list[0]?.id || '';
          }
          const active = list.find(x => x.id === state.memProviderId) || list[0] || null;
          state.memActiveCaps = active?.capabilities || null;
          applyMemoryProviderCaps();
          renderMemoryProviderSwitcher();
        } catch (_) {
          applyMemoryProviderCaps();
        }
      }

      function renderSchedulerStatusCard(sched) {
        if (!sched) return null;
        const card = el('div', null, 'obs-card sched-status-card');
        const head = el('div', null, 'pd-strip-head');
        head.append(el('h3', 'Artesian Native OS Scheduler'));
        const badgeText = !sched.available
          ? 'Unavailable'
          : (sched.active ? `Active (${sched.backend || 'os'})` : `Inactive (${sched.backend || 'os'})`);
        const badgeCls = sched.available && sched.active ? 'human' : 'stale';
        head.append(el('span', badgeText, 'obs-status-chip ' + badgeCls));
        card.append(head);
        if (!sched.available) {
          card.append(el('div', sched.error || 'artesian upkeep schedule status --json not reported by current CLI.', 'muted'));
          return card;
        }
        const row = el('div', null, 'sched-meta-row');
        if (sched.label) row.append(el('span', `Unit: ${sched.label}`, 'mono'));
        if (sched.interval) row.append(el('span', `Interval: ${sched.interval}`));
        if (sched.next_run) row.append(el('span', `Next: ${relTime(sched.next_run)} (${sched.next_run})`, 'num'));
        if (sched.last_run) row.append(el('span', `Last: ${relTime(sched.last_run)} · ${sched.last_status || 'ok'}`, 'num'));
        if (!row.children.length) row.append(el('span', 'No schedule receipt details reported.', 'muted'));
        card.append(row);
        return card;
      }

      function renderMemoryTelemetry(err) {
        const host = byId('mem-telemetry-wrap');
        if (!host) return;
        const banner = obsSubtitleBanner(
          'Flow & Lifecycle:',
          'Track T0–T4 retention tiers, cross-harness recall metrics, and clickable eviction or promotion events.'
        );
        if (err) {
          emptyBox(host, 'Telemetry failed to load', err.message || 'Could not reach /api/memory/telemetry.', () => renderMemory());
          host.prepend(banner);
          return;
        }
        const t = state.memTelemetry;
        if (!t) {
          emptyBox(host, 'Telemetry unavailable', 'Memory telemetry endpoint (/api/memory/telemetry) has not responded yet.', () => renderMemory());
          host.prepend(banner);
          return;
        }
        const stateFacets = normalizeFacetArray(t.facets?.state || t.states);
        const byState = new Map(stateFacets.map(x => [String(x.value).toLowerCase(), x.count]));
        const activeCount = t.summary?.active ?? byState.get('active') ?? 0;
        const dreamCount = t.summary?.dream_sampled ?? t.summary?.dream ?? 0;
        const archivedCount = t.summary?.archived ?? byState.get('archived') ?? 0;
        const retractedCount = t.summary?.retracted ?? byState.get('retracted') ?? 0;
        const tiersSampled = t.summary?.tiers_sampled || {};
        const totalStage = Math.max(1, activeCount + dreamCount + archivedCount + retractedCount);

        // ARI-07: 5-Tier Lifecycle Funnel (T0 -> T4) + sampled tiers breakdown
        const flowCard = el('div', null, 'obs-card');
        const flowHead = el('div', null, 'pd-strip-head');
        flowHead.append(el('h3', '5-Tier Lifecycle Funnel (T0 → T4)'));
        if (t.summary?.sample_size) flowHead.append(el('span', `Sampled ${fmtNum(t.summary.sample_size)} points`, 'muted num'));
        flowCard.append(flowHead);
        const tierGrid = el('div', null, 'obs-tier-grid');
        const t0c = Number(tiersSampled['t0'] || tiersSampled['working'] || 0);
        const t1c = Number(tiersSampled['l1-atom'] || tiersSampled['t1'] || tiersSampled['short_term'] || 0);
        const t2c = Number(tiersSampled['l2-scenario'] || tiersSampled['t2'] || tiersSampled['long_term'] || 0);
        const t3c = Number(tiersSampled['l3-project'] || tiersSampled['t3'] || tiersSampled['okf'] || 0);
        const t4c = archivedCount + retractedCount;
        [['T0 Working', t0c, 't0'], ['T1 Short-Term', t1c, 't1'], ['T2 Long-Term', t2c, 't2'], ['T3 OKF Canonical', t3c, 't3'], ['T4 Cold Archive', t4c, 't4']].forEach(([lbl, val, cls]) => {
          const st = el('div', null, 'obs-stage');
          st.append(el('span', lbl, 'obs-tier-pill ' + cls), el('span', fmtNum(val), 'obs-stage-v num'));
          tierGrid.append(st);
        });
        flowCard.append(tierGrid);

        // Watchlists computed from loaded memory entries
        const nowMs = Date.now();
        const sevenDaysMs = 7 * 86400000;
        const expiring = state.memItems.filter(m => m.expires_at && (new Date(m.expires_at).getTime() - nowMs) < sevenDaysMs && new Date(m.expires_at).getTime() > 0).length;
        const staleOKF = state.memItems.filter(m => m.stale_after && new Date(m.stale_after).getTime() <= nowMs).length;
        const contradictions = state.memItems.filter(m => m.has_contradiction || (m.relations || []).some(r => String(r.predicate || '').toLowerCase() === 'contradicts')).length;
        const lowDecay = state.memItems.filter(m => !m.archived && (m.access_count ?? 0) === 0).length;
        const watchRow = el('div', null, 'obs-watchlist-row');
        [
          ['Expiring <7d', expiring, 'stale'],
          ['Stale OKF', staleOKF, 'unverified'],
          ['Contradictions (7d SLA)', contradictions, 'contradicts'],
          ['Low-Decay (0 accesses)', lowDecay, 'machine'],
        ].forEach(([lbl, cnt, cls]) => {
          const c = el('div', null, 'pd-kpi');
          c.append(el('span', lbl, 'obs-status-chip ' + cls), el('span', fmtNum(cnt), 'pd-kpi-v num'));
          watchRow.append(c);
        });
        flowCard.append(watchRow);

        const flowGrid = el('div', null, 'obs-stage-flow');
        [
          ['Active', activeCount, 'active'],
          ['Dream Sampled', dreamCount, 'dream'],
          ['Archived', archivedCount, 'archived'],
          ['Retracted', retractedCount, 'retracted'],
        ].forEach(([lbl, val, cls]) => {
          const st = el('div', null, 'obs-stage');
          const bar = el('div', null, 'obs-stage-bar');
          const fill = el('div', null, 'obs-stage-fill ' + cls);
          fill.style.width = Math.max(val > 0 ? 4 : 0, Math.round((val / totalStage) * 100)) + '%';
          bar.append(fill);
          st.append(el('span', lbl, 'obs-stage-k'), el('span', fmtNum(val), 'obs-stage-v'), bar);
          flowGrid.append(st);
        });
        flowCard.append(flowGrid);

        // ARI-05: telemetry_v2 Cross-Harness Dashboard Card
        const tv2 = t.telemetry_v2 || null;
        const tv2Card = el('div', null, 'obs-card');
        const tv2Head = el('div', null, 'pd-strip-head');
        tv2Head.append(el('h3', 'Cross-Harness Trigger Telemetry (telemetry_v2)'));
        const tv2Right = el('div', null, 'tv2-head-right');
        if (t.stats_dir) tv2Right.append(el('span', t.stats_dir, 'muted mono'));
        tv2Head.append(tv2Right);
        tv2Card.append(tv2Head);
        if (!tv2 || tv2.available === false) {
          tv2Card.append(el('div', 'No telemetry_v2.json found in stats directory.', 'muted'));
        } else {
          const r2uDisplay = tv2.recall_to_use_ratio == null
            ? 'N/A'
            : (Number(tv2.recall_to_use_ratio) * 100).toFixed(1) + '%';
          const kpis2 = el('div', null, 'pd-kpis');
          const mk2 = (k, v, s) => {
            const c = el('div', null, 'pd-kpi');
            c.append(el('span', k, 'pd-kpi-k'), el('span', v, 'pd-kpi-v num'), el('span', s, 'pd-kpi-s'));
            return c;
          };
          kpis2.append(
            mk2('Recall-to-Use', r2uDisplay, `${fmtCompact(tv2.mark_used_calls || 0)} used / ${fmtCompact(tv2.read_calls_with_hits || 0)} hits`),
            mk2('Candidate Backlog', tv2.candidate_queue_backlog == null ? 'N/A' : fmtNum(tv2.candidate_queue_backlog), 'Queued candidates'),
            mk2('Writes / Skips', `${fmtCompact(tv2.write_calls || 0)} / ${fmtCompact(tv2.skip_calls || 0)}`, `${fmtCompact(tv2.reject_calls || 0)} rejected`),
            mk2('Corpus Baseline', fmtCompact(tv2.tokens_corpus_baseline || 0), 'Tokens baseline')
          );
          tv2Card.append(kpis2);
          const diagFallbackRe = /^(check|probe|qa|qa-.*|telemt-ops|verifier-e2e|fleet-auditor|verify-.*|smoke-.*|test-.*|e2e-.*)$/i;
          const isDiagHarness = (name, h) => h?.diagnostic === true || (h?.diagnostic == null && diagFallbackRe.test(String(name || '')));
          const allHarnesses = tv2.by_harness && typeof tv2.by_harness === 'object' ? Object.entries(tv2.by_harness) : [];
          const diagCount = allHarnesses.filter(([name, h]) => isDiagHarness(name, h)).length;
          if (diagCount > 0) {
            const diagBtn = el('button', state.showDiagHarnesses ? `Hide diagnostic (${diagCount})` : `Show diagnostic (${diagCount})`, 'btn capsule sm' + (state.showDiagHarnesses ? ' active' : ''));
            diagBtn.type = 'button';
            diagBtn.addEventListener('click', () => { state.showDiagHarnesses = !state.showDiagHarnesses; renderMemoryTelemetry(); });
            tv2Right.append(diagBtn);
          }
          const harnesses = state.showDiagHarnesses ? allHarnesses : allHarnesses.filter(([name, h]) => !isDiagHarness(name, h));
          if (harnesses.length) {
            const sc = el('div', null, 'table-scroll hug');
            const tbl = el('table', null, 'dt');
            const hr = tbl.createTHead().insertRow();
            ['Harness', 'Triggered', 'Rate', 'Reads', 'Writes', 'Mark Used', 'Capability'].forEach(h => hr.append(el('th', h)));
            const tb = tbl.createTBody();
            harnesses.sort((a, b) => a[0].localeCompare(b[0])).forEach(([name, h]) => {
              const tr = tb.insertRow();
              const rateStr = h.trigger_rate == null ? 'N/A' : (Number(h.trigger_rate) * 100).toFixed(1) + '%';
              tr.append(
                el('td', name, 'mono'),
                el('td', `${h.sessions_triggered ?? 0} / ${h.sessions_total ?? 0}`, 'num'),
                el('td', rateStr, 'num'),
                el('td', fmtCompact(h.read_calls ?? 0), 'num'),
                el('td', fmtCompact(h.write_calls ?? 0), 'num'),
                el('td', fmtCompact(h.mark_used_calls ?? 0), 'num'),
                el('td', h.capability_status || '-', 'muted')
              );
            });
            sc.append(tbl);
            tv2Card.append(sc);
          } else if (allHarnesses.length && diagCount > 0) {
            tv2Card.append(el('div', `All ${diagCount} harness entries are diagnostic probes. Tap "Show diagnostic" to view.`, 'muted'));
          }
          const hooks = tv2.hook_latencies && typeof tv2.hook_latencies === 'object' ? Object.entries(tv2.hook_latencies) : [];
          if (hooks.length) {
            const hLbl = el('div', 'Hook Latencies (p50 / p95 ms)', 'mem-facet-lbl');
            const sc = el('div', null, 'table-scroll hug');
            const tbl = el('table', null, 'dt');
            const hr = tbl.createTHead().insertRow();
            ['Hook', 'p50 (ms)', 'p95 (ms)', 'Count'].forEach(h => hr.append(el('th', h)));
            const tb = tbl.createTBody();
            hooks.sort((a, b) => a[0].localeCompare(b[0])).forEach(([hook, l]) => {
              const tr = tb.insertRow();
              tr.append(
                el('td', hook, 'mono'),
                el('td', l.p50_ms == null ? 'N/A' : Number(l.p50_ms).toFixed(1), 'num'),
                el('td', l.p95_ms == null ? 'N/A' : Number(l.p95_ms).toFixed(1), 'num'),
                el('td', fmtCompact(l.count ?? 0), 'num muted')
              );
            });
            sc.append(tbl);
            tv2Card.append(hLbl, sc);
          }
        }

        // Artesian Token Savings Card (incl. by_op, by_session, judge_cost_total, by_judge)
        const art = t.token_savings || t.artesian || t.tokenSavings || null;
        const artCard = el('div', null, 'obs-card');
        artCard.append(el('h3', 'Artesian Token Savings'));
        if (!art || art.available === false) {
          artCard.append(el('div', 'No token_savings.json telemetry found.', 'muted'));
        } else {
          const kpis = el('div', null, 'pd-kpis');
          const mk = (k, v, s) => {
            const c = el('div', null, 'pd-kpi');
            c.append(el('span', k, 'pd-kpi-k'), el('span', v, 'pd-kpi-v num'), el('span', s, 'pd-kpi-s'));
            return c;
          };
          const calls = Number(art.calls || 0);
          const saved = Number(art.saved_total || 0);
          const returned = Number(art.returned_total || 0);
          const baseline = Number(art.baseline_total || (saved + returned));
          const pct = art.savings_ratio != null
            ? (Number(art.savings_ratio) * 100).toFixed(1) + '%'
            : (baseline > 0 ? ((saved / baseline) * 100).toFixed(1) + '%' : '-');
          const judgeCostStr = art.judge_cost_total == null ? 'N/A' : '$' + Number(art.judge_cost_total).toFixed(4);
          kpis.append(
            mk('Calls', fmtCompact(calls), art.last_ts ? 'Last ' + relTime(art.last_ts) : 'All recorded ops'),
            mk('Tokens Saved', fmtCompact(saved), `${pct} reduction`),
            mk('Returned Tokens', fmtCompact(returned), 'Compact payloads'),
            mk('Judge Cost Total', judgeCostStr, `${Object.keys(art.by_judge || {}).length} judge(s)`)
          );
          artCard.append(kpis);
          const byOp = art.by_op && typeof art.by_op === 'object' ? Object.entries(art.by_op) : [];
          if (byOp.length) {
            const sc = el('div', null, 'table-scroll hug');
            const tbl = el('table', null, 'dt');
            const hr = tbl.createTHead().insertRow();
            ['Operation', 'Calls', 'Saved', 'Returned'].forEach(h => hr.append(el('th', h)));
            const tb = tbl.createTBody();
            byOp.slice(0, 12).forEach(([op, v]) => {
              const tr = tb.insertRow();
              const obj = typeof v === 'object' && v ? v : { calls: v };
              tr.append(
                el('td', op, 'mono'),
                el('td', fmtCompact(obj.calls ?? 0), 'num'),
                el('td', fmtCompact(obj.saved ?? obj.saved_total ?? 0), 'num'),
                el('td', fmtCompact(obj.returned ?? obj.returned_total ?? 0), 'num muted')
              );
            });
            sc.append(tbl);
            artCard.append(sc);
          }
          const bySession = art.by_session && typeof art.by_session === 'object' ? Object.entries(art.by_session) : [];
          if (bySession.length) {
            artCard.append(el('div', 'By Session', 'mem-facet-lbl'));
            const sc = el('div', null, 'table-scroll hug');
            const tbl = el('table', null, 'dt');
            const hr = tbl.createTHead().insertRow();
            ['Session', 'Calls', 'Saved', 'Returned'].forEach(h => hr.append(el('th', h)));
            const tb = tbl.createTBody();
            bySession.slice(0, 12).forEach(([sid, v]) => {
              const tr = tb.insertRow();
              tr.append(
                el('td', String(sid).slice(0, 18), 'mono'),
                el('td', fmtCompact(v.calls ?? 0), 'num'),
                el('td', fmtCompact(v.saved_total ?? 0), 'num'),
                el('td', fmtCompact(v.returned_total ?? 0), 'num muted')
              );
            });
            sc.append(tbl);
            artCard.append(sc);
          }
          const byJudge = art.by_judge && typeof art.by_judge === 'object' ? Object.entries(art.by_judge) : [];
          if (byJudge.length) {
            artCard.append(el('div', 'By Judge', 'mem-facet-lbl'));
            const sc = el('div', null, 'table-scroll hug');
            const tbl = el('table', null, 'dt');
            const hr = tbl.createTHead().insertRow();
            ['Judge', 'Calls', 'Cost', 'Tokens'].forEach(h => hr.append(el('th', h)));
            const tb = tbl.createTBody();
            byJudge.slice(0, 10).forEach(([jName, jv]) => {
              const tr = tb.insertRow();
              tr.append(
                el('td', jName, 'mono'),
                el('td', fmtCompact(jv.calls ?? 0), 'num'),
                el('td', '$' + Number(jv.cost_total ?? 0).toFixed(4), 'num'),
                el('td', fmtCompact(jv.tokens_total ?? 0), 'num muted')
              );
            });
            sc.append(tbl);
            artCard.append(sc);
          }
        }

        // Breakdown Grid (includes tiers_sampled explicitly!)
        const grid = el('div', null, 'obs-grid');
        grid.append(
          renderObsBars('Sampled Tiers', normalizeFacetArray(tiersSampled)),
          renderObsBars('Collections', normalizeFacetArray(t.collection_counts || t.collections)),
          renderObsBars('Entity Kinds', normalizeFacetArray(t.facets?.entity_kind || t.entity_kinds)),
          renderObsBars('Record Kinds', normalizeFacetArray(t.facets?.record_kind || t.record_kinds))
        );

        // Recent sanitized lifecycle / eviction events
        const evCard = el('div', null, 'obs-card');
        const le = t.lifecycle_events || {};
        const evHead = el('div', null, 'pd-strip-head');
        evHead.append(el('h3', 'Recent Lifecycle & Eviction Events'));
        if (le.redacted) evHead.append(el('span', 'Redacted (locked session)', 'pd-chip'));
        else if (le.total != null) evHead.append(el('span', `${fmtNum(le.total)} total`, 'muted num'));
        evCard.append(evHead);
        const events = le.recent || [];
        const evTypes = ['all', ...Array.from(new Set(events.map(e => String(e.action || '').toLowerCase()).filter(Boolean)))];
        if (evTypes.length > 1) {
          const chips = el('div', null, 'wi-chip-row');
          evTypes.forEach(et => {
            const b = el('button', et === 'all' ? 'All Events' : et, 'wi-chip' + (state.telEventFilter === et ? ' active' : ''));
            b.type = 'button';
            b.addEventListener('click', () => { state.telEventFilter = et; renderMemoryTelemetry(); });
            chips.append(b);
          });
          evCard.append(chips);
        }
        const filteredEvents = state.telEventFilter === 'all'
          ? events
          : events.filter(e => String(e.action || '').toLowerCase() === state.telEventFilter);
        if (!filteredEvents.length) {
          evCard.append(el('div', 'No matching eviction or lifecycle events.', 'muted'));
        } else {
          const sc = el('div', null, 'table-scroll hug');
          const tbl = el('table', null, 'dt');
          const hr = tbl.createTHead().insertRow();
          ['Time', 'Action', 'Reason', 'Target', 'Strength'].forEach(h => hr.append(el('th', h)));
          const tb = tbl.createTBody();
          filteredEvents.slice(0, 40).forEach(ev => {
            const tr = tb.insertRow();
            const isSel = state.memSelectedEvent && state.memSelectedEvent === ev;
            tr.className = 'ev-row-click' + (isSel ? ' sel' : '');
            tr.tabIndex = 0;
            const target = ev.record_id || ev.node_id ? String(ev.record_id || ev.node_id).slice(0, 12) : (ev.redacted ? '(redacted)' : '-');
            const strength = ev.retrieval_strength != null ? Number(ev.retrieval_strength).toFixed(2) : '-';
            tr.append(
              el('td', ev.ts ? relTime(ev.ts) : '-', 'muted num'),
              el('td', ev.action || '-', 'mono'),
              el('td', ev.reason || '-', 'muted'),
              el('td', target, 'mono muted'),
              el('td', strength, 'num dim')
            );
            const openEv = () => {
              state.memSelectedEvent = ev;
              renderEventInspector(ev);
              renderMemoryTelemetry();
            };
            tr.addEventListener('click', openEv);
            tr.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); openEv(); } });
          });
          sc.append(tbl);
          evCard.append(sc);
        }

        const schedCard = renderSchedulerStatusCard(t.scheduler);
        const sections = [banner];
        if (schedCard) sections.push(schedCard);
        sections.push(flowCard, tv2Card, artCard, grid, evCard);
        host.replaceChildren(...sections);
      }

      // ARI-08 View 3: Dreaming & Consolidation Queue (live dry-run triggers + consolidation cards)
      async function runDreamOrUpkeep(kind, btn) {
        if (!btn) return;
        const orig = btn.textContent;
        btn.disabled = true;
        btn.textContent = kind === 'dream' ? 'Running Dream Dry-Run…' : 'Running Upkeep Dry-Run…';
        try {
          const payload = { dryRun: true };
          if (state.memCol) payload.collection = state.memCol;
          const res = await api(`memory/${kind}`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(payload),
          });
          const summary = res?.summary || res?.message || (res?.candidates != null ? `${res.candidates} candidates sampled` : 'Completed dry-run');
          toast(`${kind === 'dream' ? 'Dream' : 'Upkeep'} dry-run: ${summary}`);
          await renderMemory({ softRefresh: true });
        } catch (err) {
          toast(err?.message || `${kind} dry-run failed`, true);
        } finally {
          btn.disabled = false;
          btn.textContent = orig;
        }
      }
      function renderMemoryDreams(err) {
        const host = byId('mem-dreams-wrap');
        if (!host) return;
        const upkeepBtn = el('button', 'Run Upkeep (Dry-Run)', 'btn capsule sm'); upkeepBtn.type = 'button';
        upkeepBtn.addEventListener('click', () => runDreamOrUpkeep('upkeep', upkeepBtn));
        const dreamBtn = el('button', 'Run Dream (Dry-Run)', 'btn capsule prominent sm'); dreamBtn.type = 'button';
        dreamBtn.addEventListener('click', () => runDreamOrUpkeep('dream', dreamBtn));
        const banner = obsSubtitleBanner(
          'Dreams & Consolidation:',
          'Preview periodic upkeep & dream consolidation passes safely with dry-run mode before promoting memory bundles.',
          [upkeepBtn, dreamBtn]
        );
        if (err) {
          emptyBox(host, 'Dream queue failed to load', err.message || 'Could not reach /api/memory/telemetry.', () => renderMemory());
          host.prepend(banner);
          return;
        }
        const t = state.memTelemetry;
        if (!t) {
          renderSkeletonCards(host, 3);
          host.prepend(banner);
          return;
        }
        const mkCliBtn = (label, cmd) => {
          const b = el('button', label, 'btn capsule sm'); b.type = 'button';
          b.title = 'Copies Artesian CLI command to clipboard.';
          b.addEventListener('click', () => copyText(cmd, `Copied: ${label}`));
          return b;
        };
        const parts = [banner];
        const schedCard = renderSchedulerStatusCard(t.scheduler);
        if (schedCard) parts.push(schedCard);
        // Live consolidation summary cards
        const consRuns = Array.isArray(t.consolidation_runs) ? t.consolidation_runs : (Array.isArray(t.upkeep_states) ? t.upkeep_states : []);
        if (consRuns.length) {
          const cGrid = el('div', null, 'obs-grid');
          consRuns.slice(0, 8).forEach(u => {
            const card = el('div', null, 'obs-card');
            const ch = el('div', null, 'pd-strip-head');
            ch.append(
              el('strong', u.collection || u.file || 'Consolidation Run'),
              el('span', u.last_run || u.ts ? relTime(u.last_run || u.ts) : '-', 'muted num')
            );
            const metrics = el('div', null, 'dreams-card-metrics');
            [
              ['Sampled', u.sampled ?? u.scanned ?? 0, 'machine'],
              ['Promoted', u.promoted ?? u.candidates ?? 0, 'human'],
              ['Archived', u.archived ?? 0, 'stale'],
              ['Errors', u.errors ?? 0, (u.errors || 0) > 0 ? 'contradicts' : 'human'],
            ].forEach(([lbl, v, cls]) => {
              const k = el('div', null, 'dreams-kpi');
              k.append(el('span', lbl, 'obs-status-chip ' + cls), el('span', fmtNum(v), 'pd-kpi-v num'));
              metrics.append(k);
            });
            card.append(ch, metrics);
            if (u.insights || u.summary) card.append(el('div', String(u.insights || u.summary), 'muted'));
            cGrid.append(card);
          });
          parts.push(cGrid);
        }
        const upCard = el('div', null, 'obs-card');
        const upHead = el('div', null, 'pd-strip-head');
        upHead.append(el('h3', 'Upkeep State Snapshots (upkeep-state*.json)'), mkCliBtn('Copy Status CLI', 'artesian memory stats'));
        upCard.append(upHead);
        const ups = t.upkeep_states || [];
        if (!ups.length) {
          const emptyRow = el('div', null, 'obs-stage');
          emptyRow.append(
            el('div', 'No upkeep snapshots found yet.', 'muted'),
            el('div', 'Run Artesian upkeep to scan candidates and generate consolidation stats.', 'dim')
          );
          const acts = el('div', null, 'insp-foot');
          acts.append(mkCliBtn('Copy Upkeep CLI', 'artesian memory consolidate --dry-run'));
          emptyRow.append(acts);
          upCard.append(emptyRow);
        } else {
          const sc = el('div', null, 'table-scroll hug');
          const tbl = el('table', null, 'dt');
          const hr = tbl.createTHead().insertRow();
          ['File', 'Status', 'Last Run', 'Scanned', 'Candidates', 'Archived', 'Errors'].forEach(h => hr.append(el('th', h)));
          const tb = tbl.createTBody();
          ups.forEach(u => {
            const tr = tb.insertRow();
            tr.append(
              el('td', u.file, 'mono'),
              el('td', u.status || '-'),
              el('td', u.last_run ? relTime(u.last_run) : '-', 'muted num'),
              el('td', fmtNum(u.scanned || 0), 'num'),
              el('td', fmtNum(u.candidates || 0), 'num'),
              el('td', fmtNum(u.archived || 0), 'num'),
              el('td', fmtNum(u.errors || 0), 'num')
            );
          });
          sc.append(tbl);
          upCard.append(sc);
        }
        parts.push(upCard);

        const qCard = el('div', null, 'obs-card');
        const qHead = el('div', null, 'pd-strip-head');
        qHead.append(el('h3', 'Qualify Queue (qualify.jsonl)'));
        const q = t.qualify || {};
        if (q.redacted) qHead.append(el('span', 'Redacted (locked)', 'pd-chip'));
        else qHead.append(el('span', `${fmtNum(q.total || 0)} entries · Read-only`, 'muted num'));
        qCard.append(qHead);
        const qRecent = q.recent || [];
        if (!qRecent.length) {
          const emptyQ = el('div', null, 'obs-stage');
          emptyQ.append(el('div', 'No qualify.jsonl entries queued.', 'muted'));
          const acts = el('div', null, 'insp-foot');
          acts.append(mkCliBtn('Copy Qualify CLI', 'artesian memory find --limit 10'));
          emptyQ.append(acts);
          qCard.append(emptyQ);
        } else {
          qRecent.slice(0, 20).forEach(item => {
            const box = el('div', null, 'obs-stage');
            const top = el('div', null, 'pd-strip-head');
            top.append(
              el('span', `${item.decision || 'pending'}${item.score != null ? ` · score ${Number(item.score).toFixed(2)}` : ''}`, 'obs-status-chip ' + (item.decision === 'accept' || item.decision === 'promote' ? 'human' : (item.decision === 'reject' ? 'contradicts' : 'unverified'))),
              el('span', item.ts ? relTime(item.ts) : '', 'muted num')
            );
            box.append(top, el('div', item.reason || '-', 'muted'));
            if (item.candidate_snippet || item.baseline_snippet) {
              const dg = el('div', null, 'obs-diff-grid');
              const left = el('div', null, 'obs-diff-pane'); left.append(el('strong', 'Baseline: '), el('span', item.baseline_snippet || '(none)'));
              const right = el('div', null, 'obs-diff-pane'); right.append(el('strong', 'Candidate: '), el('span', item.candidate_snippet || '(none)'));
              dg.append(left, right);
              box.append(dg);
            }
            const acts = el('div', null, 'insp-foot');
            const nid = item.node_id || '<node_id>';
            const mkCopy = (label, cmd) => {
              const b = el('button', label, 'btn capsule sm'); b.type = 'button';
              b.title = 'Arisoo is strictly read-only against Qdrant. Copies Artesian CLI command.';
              b.addEventListener('click', () => copyText(cmd, `Copied: ${label}`));
              return b;
            };
            acts.append(
              mkCopy('Copy Approve CLI', `artesian memory approve ${nid}`),
              mkCopy('Copy Pin Immutable', `artesian memory pin ${nid} --immutable`),
              mkCopy('Copy Defer CLI', `artesian memory defer ${nid} --exclude-from-dream`)
            );
            box.append(acts);
            qCard.append(box);
          });
        }
        parts.push(qCard);

        const dCard = el('div', null, 'obs-card');
        dCard.append(el('h3', 'Dream Bundles (DREAMS.md)'));
        const dr = t.dreams || {};
        if (!dr.available || !(dr.entries || []).length) {
          dCard.append(el('div', 'No DREAMS.md proposals found.', 'muted'));
        } else {
          dr.entries.forEach(entry => {
            const box = el('div', null, 'obs-stage');
            const head = el('div', null, 'pd-strip-head');
            head.append(el('strong', entry.heading));
            if (entry.proposal_kind) head.append(el('span', entry.proposal_kind, 'obs-status-chip machine'));
            box.append(head);
            if (entry.summary) box.append(el('div', entry.summary, 'muted'));
            dCard.append(box);
          });
        }
        parts.push(dCard);
        host.replaceChildren(...parts);
      }

      // ARI-10 View 5: OKF v0.3 Conformance & 4-Graph Bridge (interactive T0-T4 tier browser)
      async function selectOKFTier(tierKey) {
        state.okfSelectedTier = state.okfSelectedTier === tierKey ? '' : tierKey;
        if (!state.okfSelectedTier) {
          state.okfTierNodes = [];
          renderMemoryOKF();
          return;
        }
        state.okfTierLoading = true;
        renderMemoryOKF();
        try {
          const qs = new URLSearchParams({ tier: state.okfSelectedTier, limit: '50' });
          if (state.memCol) qs.set('collection', state.memCol);
          let res;
          try {
            res = await api(memWithProvider('memory/nodes?' + qs));
          } catch (_) {
            res = await api(memWithProvider('memory?' + qs));
          }
          const rows = Array.isArray(res) ? res : (res?.nodes || res?.items || []);
          state.okfTierNodes = rows;
        } catch (err) {
          state.okfTierNodes = [];
          toast(err?.message || 'Could not load tier records', true);
        } finally {
          state.okfTierLoading = false;
          renderMemoryOKF();
        }
      }
      function renderMemoryOKF() {
        const host = byId('mem-okf-wrap');
        if (!host) return;
        const banner = obsSubtitleBanner(
          'OKF v0.3 Conformance:',
          'Audit provenance tiers (T0–T4) and click any tier card to browse live records directly.'
        );
        const items = state.memItems || [];
        let human = 0, machine = 0, unverified = 0, missingEv = 0, stale = 0;
        const nowMs = Date.now();
        const tierCounts = { t0: 0, t1: 0, t2: 0, t3: 0, t4: 0 };
        items.forEach(m => {
          const tt = String(m.trust_tier || '').toLowerCase();
          const ot = String(m.okf_tier || '').toLowerCase();
          const tier = String(m.tier || '').toLowerCase();
          if (ot.startsWith('t0') || tier === 't0' || tier === 'working') tierCounts.t0++;
          else if (ot.startsWith('t1') || tier === 't1' || tier === 'l1-atom' || tier === 'short_term') tierCounts.t1++;
          else if (ot.startsWith('t2') || tier === 't2' || tier === 'l2-scenario' || tier === 'long_term') tierCounts.t2++;
          else if (ot.startsWith('t3') || tier === 't3' || tier === 'l3-project' || tier === 'okf' || ot.includes('canonical')) tierCounts.t3++;
          else if (ot.startsWith('t4') || tier === 't4' || m.archived) tierCounts.t4++;
          const hasHuman = tt.includes('human') || (m.verified || []).some(v => String(v).startsWith('human:'));
          if (hasHuman) human++;
          else if (tt.includes('machine') || (m.verified || []).length) machine++;
          else unverified++;
          if (String(m.record_kind || '').toLowerCase() === 'record' && !m.evidence_ref && !(m.sources || []).length) {
            missingEv++;
          }
          if (m.stale_after && new Date(m.stale_after).getTime() <= nowMs) stale++;
        });
        const sampledTiers = state.memTelemetry?.summary?.tiers_sampled || {};
        const dispT = (key, fallback) => Number(sampledTiers[key] || fallback || 0);

        const confCard = el('div', null, 'obs-card');
        const head = el('div', null, 'pd-strip-head');
        head.append(el('h3', 'OKF v0.3 Conformance & Tier Browser'), el('span', 'Pinned OKF v0.3 · lockfile checked', 'obs-status-chip machine'));
        confCard.append(head);

        const tierGrid = el('div', null, 'obs-tier-grid');
        [
          ['T0 Working', 't0', dispT('t0', tierCounts.t0)],
          ['T1 Short-Term', 't1', dispT('l1-atom', dispT('t1', tierCounts.t1))],
          ['T2 Long-Term', 't2', dispT('l2-scenario', dispT('t2', tierCounts.t2))],
          ['T3 OKF Canonical', 't3', dispT('l3-project', dispT('t3', tierCounts.t3))],
          ['T4 Cold Archive', 't4', dispT('t4', tierCounts.t4)],
        ].forEach(([lbl, key, cnt]) => {
          const btn = el('button', null, 'obs-tier-btn');
          btn.type = 'button';
          btn.setAttribute('aria-pressed', String(state.okfSelectedTier === key));
          btn.append(el('span', lbl, 'obs-tier-pill ' + key), el('span', fmtNum(cnt), 'obs-stage-v num'));
          btn.addEventListener('click', () => selectOKFTier(key));
          tierGrid.append(btn);
        });
        confCard.append(tierGrid);

        if (state.okfSelectedTier) {
          const tierListCard = el('div', null, 'obs-card');
          const lh = el('div', null, 'pd-strip-head');
          const clrBtn = el('button', 'Clear', 'btn ghost sm'); clrBtn.type = 'button';
          clrBtn.addEventListener('click', () => { state.okfSelectedTier = ''; state.okfTierNodes = []; renderMemoryOKF(); });
          lh.append(el('h3', `Tier ${state.okfSelectedTier.toUpperCase()} Records (${fmtNum(state.okfTierNodes.length)})`), clrBtn);
          tierListCard.append(lh);
          if (state.okfTierLoading) {
            renderSkeletonCards(tierListCard, 3);
          } else if (!state.okfTierNodes.length) {
            tierListCard.append(el('div', `No records returned for tier ${state.okfSelectedTier.toUpperCase()}.`, 'muted'));
          } else {
            const listCol = el('div', null, 'wi-list-wrap');
            listCol.style.maxHeight = '360px';
            state.okfTierNodes.forEach(n => {
              const row = el('button', null, 'okf-node-row'); row.type = 'button';
              const main = el('div', null, 'okf-node-main');
              main.append(
                el('div', cleanDisplayTitle(n.title || n.label, n.id || 'Record'), 'okf-node-title'),
                el('div', [n.collection, n.namespace || n.scope, n.record_kind || n.kind, n.updated_at ? relTime(n.updated_at) : ''].filter(Boolean).join(' · '), 'okf-node-meta')
              );
              row.append(main, el('span', n.tier || state.okfSelectedTier.toUpperCase(), 'obs-tier-pill ' + state.okfSelectedTier));
              row.addEventListener('click', () => {
                state.memSelectedId = n.id;
                loadMemoryDetail(n.id, n.collection);
                if (isCompact()) openSheet('Memory Reader', byId('mem-inspector'), { borrow: true, restoreFocus: row, kind: 'mem-reader' });
              });
              listCol.append(row);
            });
            tierListCard.append(listCol);
          }
          confCard.append(tierListCard);
        }

        const kpis = el('div', null, 'obs-watchlist-row');
        [
          ['Human Reviewed', human, 'human'],
          ['Machine Confirmed', machine, 'machine'],
          ['Unverified', unverified, 'unverified'],
          ['Missing evidence_ref', missingEv, missingEv > 0 ? 'contradicts' : 'human'],
        ].forEach(([lbl, val, cls]) => {
          const c = el('div', null, 'pd-kpi');
          c.append(el('span', lbl, 'obs-status-chip ' + cls), el('span', fmtNum(val), 'pd-kpi-v num'));
          kpis.append(c);
        });
        confCard.append(kpis);
        if (stale > 0) confCard.append(el('div', `${stale} record(s) past stale_after review date.`, 'obs-status-chip stale'));

        const bridgeCard = el('div', null, 'obs-card');
        bridgeCard.append(el('h3', '4-Graph Bridge'));
        const bg = el('div', null, 'obs-bridge-grid');
        const mkBridge = (title, desc, btnLabel, onClick) => {
          const c = el('div', null, 'obs-stage');
          c.append(el('strong', title), el('div', desc, 'muted'));
          const b = el('button', btnLabel, 'btn capsule sm'); b.type = 'button';
          b.addEventListener('click', onClick);
          c.append(b);
          return c;
        };
        bg.append(
          mkBridge('Memory Graph', 'Clean epistemic T0–T4 graph with 8 curated predicates.', 'Open Graph', () => { state.memView = 'graph'; state.memGraphSource = 'memory'; renderMemory(); }),
          mkBridge('WikiVault', 'Karpathy LLM Wiki & 3-pane markdown reader.', 'Open Wiki', () => { state.memView = 'wiki'; renderMemory(); }),
          mkBridge('SQL Lineage', 'DuckLake table/model dependency DAG.', 'Open Lineage', () => { switchSpace('assets'); }),
          mkBridge('Graphify', state.graphifySummary?.available ? `${fmtNum(state.graphifySummary.nodes || 0)} nodes available.` : 'Read-only Graphify bridge.', 'Open Wiki Graph', () => { state.memView = 'graph'; state.memGraphSource = 'wiki'; renderMemory(); })
        );
        bridgeCard.append(bg);
        host.replaceChildren(banner, confCard, bridgeCard);
      }

      // TASK-05: Read-Only Work-Item Explorer & Task-to-Memory Traceability UI
      function wiKeySig(key) {
        if (!key) return '';
        return `${key.collection || ''}|${key.resolved_scope || ''}|${key.canonical_task_ref || ''}`;
      }

      function clearWorkItemState() {
        state.wiData = null;
        state.wiDAG = null;
        state.wiSelected = null;
        state.wiCursor = null;
        const host = byId('mem-work-items-wrap');
        if (host) host.replaceChildren();
      }

      function isWiSelectedAuthorized(data) {
        const selSig = wiKeySig(state.wiSelected?.key);
        if (!selSig) return false;
        const all = [...(data?.items || []), ...(data?.legacy_items || [])];
        return all.some(item => wiKeySig(item?.key) === selSig);
      }

      function dedupeWorkItems(list) {
        const seen = new Set();
        const out = [];
        for (const item of (list || [])) {
          const sig = wiKeySig(item?.key);
          if (!sig || seen.has(sig)) continue;
          seen.add(sig);
          out.push(item);
        }
        return out;
      }

      function hasControlCharsRawOrEncoded(raw) {
        const s = String(raw);
        if (/[\x00-\x1f\x7f]/.test(s)) return true;
        if (/%(?:0[0-9a-f]|1[0-9a-f]|7f)/i.test(s)) return true;
        if (/%25(?:0[0-9a-f]|1[0-9a-f]|7f)/i.test(s)) return true;
        try {
          const dec = decodeURIComponent(s);
          if (/[\x00-\x1f\x7f]/.test(dec)) return true;
        } catch (_) { return true; }
        return false;
      }

      function isSafeExternalURLClient(raw) {
        if (!raw) return false;
        const s = String(raw);
        if (hasControlCharsRawOrEncoded(s)) return false;
        if (/\\/.test(s) || /%5c/i.test(s) || /%2e%2e/i.test(s)) return false;
        try {
          const u = new URL(s);
          if (u.username || u.password) return false;
          if (u.protocol === 'https:') return true;
          if (u.protocol === 'obsidian:' && u.hostname.toLowerCase() === 'open') {
            if (u.port) return false;
            if (u.pathname && u.pathname !== '/') return false;
            for (const [k, v] of u.searchParams.entries()) {
              const lk = k.toLowerCase();
              if (!['vault', 'file', 'heading'].includes(lk)) return false;
              if (hasControlCharsRawOrEncoded(v) || /\\/.test(v)) return false;
              if (lk === 'vault' && (v.includes('/') || v.includes('..'))) return false;
              if (lk === 'file' && (v.startsWith('/') || v.split('/').some(seg => seg === '..'))) return false;
            }
            return true;
          }
          return false;
        } catch (_) { return false; }
      }

      function renderValidatedLink(url, validFlag, fallbackText) {
        if (validFlag && url && isSafeExternalURLClient(url)) {
          const a = document.createElement('a');
          a.href = url;
          a.target = '_blank';
          a.rel = 'noopener noreferrer';
          a.className = 'wi-ext-link';
          a.textContent = url;
          return a;
        }
        return el('span', fallbackText || url || 'No external link', 'wi-ext-inert');
      }

      function detectCyrillicLang(text) {
        const s = String(text || '');
        const cyr = (s.match(/[\u0400-\u04FF]/g) || []).length;
        const lat = (s.match(/[A-Za-z]/g) || []).length;
        return cyr > 0 && cyr >= lat * 0.25 ? 'ru' : 'en';
      }
      function formatWiNsBadge(item, compact = false) {
        const scope = String(item?.key?.resolved_scope || item?.namespace || 'default').trim();
        const prov = String(item?.provider || '').trim();
        let shortNs = scope
          .replace(/^personal\/principalwater\/work\//, '')
          .replace(/^personal\/happyfox\/work\//, 'happyfox/')
          .replace(/^personal\//, '');
        if (compact) {
          const segs = shortNs.split('/').filter(Boolean);
          shortNs = segs.length > 2 ? `${segs[segs.length - 2]}/${segs[segs.length - 1]}` : shortNs;
        }
        return prov ? `${shortNs} · ${prov}` : shortNs;
      }
      async function patchWorkItemStatus(item, nextStatus) {
        if (!item?.key) return;
        const prevStatus = String(item.status || 'todo').toLowerCase();
        if (prevStatus === nextStatus) return;
        // Optimistic update
        item.status = nextStatus;
        if (state.wiData?.items) {
          state.wiData.items.forEach(it => {
            if (it?.key?.canonical_task_ref === item.key.canonical_task_ref && it?.key?.collection === item.key.collection) it.status = nextStatus;
          });
        }
        if (state.wiSelected?.key?.canonical_task_ref === item.key.canonical_task_ref) {
          state.wiSelected.status = nextStatus;
        }
        renderWorkItems();
        renderWorkItemInspector();
        try {
          const encodedKey = encodeURIComponent(item.key.canonical_task_ref);
          await api(`memory/work-items/${encodedKey}`, {
            method: 'PATCH',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              status: nextStatus,
              collection: item.key.collection,
              project: item.key.resolved_scope,
              canonical_task_ref: item.key.canonical_task_ref,
            }),
          });
          toast(`${item.key.canonical_task_ref} → ${nextStatus}`);
        } catch (err) {
          // Rollback on failure
          item.status = prevStatus;
          if (state.wiData?.items) {
            state.wiData.items.forEach(it => {
              if (it?.key?.canonical_task_ref === item.key.canonical_task_ref && it?.key?.collection === item.key.collection) it.status = prevStatus;
            });
          }
          if (state.wiSelected?.key?.canonical_task_ref === item.key.canonical_task_ref) {
            state.wiSelected.status = prevStatus;
          }
          toast(err?.message || 'Failed to update status — reverted', true);
          renderWorkItems();
          renderWorkItemInspector();
        }
      }
      function renderWorkItemInspector() {
        const insp = byId('mem-inspector');
        if (!insp) return;
        const det = state.wiSelected;
        if (!det || !det.key) {
          bindMemInspectorEmpty('work-items');
          return;
        }
        const parts = [];
        parts.push(el('div', det.title || det.key.canonical_task_ref, 'insp-name'));
        const topBadges = el('div'); topBadges.style.display = 'flex'; topBadges.style.gap = '6px'; topBadges.style.flexWrap = 'wrap'; topBadges.style.alignItems = 'center';
        topBadges.append(
          el('span', det.key.canonical_task_ref, 'wi-ref'),
          el('span', formatWiNsBadge(det), 'wi-card-ns-badge')
        );
        parts.push(topBadges);

        const kvs = el('div', null, 'kv-rows');
        const stRow = el('div', null, 'kv-row');
        const stSel = document.createElement('select');
        stSel.className = 'wi-status-select';
        stSel.setAttribute('aria-label', 'Work item status');
        [['todo', 'Todo'], ['doing', 'Doing'], ['blocked', 'Blocked'], ['done', 'Done']].forEach(([v, lbl]) => {
          const opt = document.createElement('option');
          opt.value = v; opt.textContent = lbl;
          if (String(det.status || 'todo').toLowerCase() === v) opt.selected = true;
          stSel.append(opt);
        });
        stSel.addEventListener('change', () => patchWorkItemStatus(det, stSel.value));
        stRow.append(el('span', 'Status', 'kv-k'), stSel);
        kvs.append(stRow);
        [
          ['Task Key', det.key.canonical_task_ref],
          ['Namespace', det.key.resolved_scope || 'default'],
          ['Collection', det.key.collection || '-'],
          ['Provider', det.provider || '-'],
        ].forEach(([k, v]) => {
          const r = el('div', null, 'kv-row');
          const vv = el('span', v, 'kv-v mono'); vv.title = v;
          r.append(el('span', k, 'kv-k'), vv);
          kvs.append(r);
        });
        parts.push(kvs);

        if (det.source_locator) {
          const cp = el('button', `Copy path: ${det.source_locator}`, 'btn capsule sm'); cp.type = 'button';
          cp.addEventListener('click', () => copyText(det.source_locator, 'Copied local task path'));
          parts.push(cp);
        } else if (det.external_url) {
          parts.push(renderValidatedLink(det.external_url, det.external_url_valid, det.key.canonical_task_ref));
        }

        // Action Buttons: Open in Memory Graph + Export Markdown/Obsidian/Bear
        const foot = el('div', null, 'insp-foot');
        const graphBtn = el('button', 'Open in Memory Graph', 'btn prominent sm'); graphBtn.type = 'button';
        graphBtn.addEventListener('click', () => {
          if (sheetState?.kind === 'mem-reader') closeSheet(true);
          const firstMem = (det.timeline || []).find(ev => ev.id || ev.node_id || ev.memory_id);
          state.memView = 'graph';
          state.memSearch = firstMem ? '' : det.key.canonical_task_ref;
          state.memGraphFocus = firstMem ? (firstMem.id || firstMem.node_id || firstMem.memory_id) : null;
          state.memSelectedId = state.memGraphFocus;
          if (byId('mem-search')) byId('mem-search').value = state.memSearch;
          renderMemory();
        });
        const exportBtn = el('button', 'Export Markdown / Obsidian / Bear', 'btn sm'); exportBtn.type = 'button';
        exportBtn.addEventListener('click', async () => {
          exportBtn.disabled = true;
          try {
            const res = await api('memory/work-items/export', {
              method: 'POST',
              headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({
                task_ref: det.key.canonical_task_ref,
                collection: det.key.collection,
                project: det.key.resolved_scope,
                format: 'markdown',
              }),
            });
            const md = res?.markdown || res?.content || '';
            if (md) {
              await copyText(md, 'Exported Markdown copied');
            } else {
              toast(res?.message || 'Exported work item');
            }
            if (res?.obsidian_url && isSafeExternalURLClient(res.obsidian_url)) {
              const obLink = document.createElement('a');
              obLink.href = res.obsidian_url;
              obLink.className = 'btn capsule sm';
              obLink.textContent = 'Open in Obsidian';
              foot.append(obLink);
            }
          } catch (err) {
            // Clean client-side Markdown fallback if backend export endpoint isn't live yet
            const lines = [
              `# ${det.key.canonical_task_ref} — ${det.title || ''}`,
              `- Status: ${det.status || 'todo'}`,
              `- Namespace: ${det.key.resolved_scope || 'default'}`,
              `- Collection: ${det.key.collection || '-'}`,
              `- Provider: ${det.provider || '-'}`,
              '',
              '## Linked Memory Points',
              ...(det.timeline || []).map(ev => `- **${ev.title || ev.link_kind}**: ${String(ev.content || '').slice(0, 220)}`),
            ];
            await copyText(lines.join('\n'), 'Copied Markdown export');
            if (err?.status && err.status !== 404) toast(err.message, true);
          } finally {
            exportBtn.disabled = false;
          }
        });
        foot.append(graphBtn, exportBtn);
        parts.push(foot);

        if ((det.incoming_edges || []).length || (det.outgoing_edges || []).length) {
          parts.push(el('div', 'Dependencies', 'mem-facet-lbl'));
          const erow = el('div', null, 'hop-list');
          (det.incoming_edges || []).forEach(e => erow.append(el('span', `← ${e.predicate}: ${e.to_ref}`, 'hop-chip')));
          (det.outgoing_edges || []).forEach(e => erow.append(el('span', `→ ${e.predicate}: ${e.to_ref}`, 'hop-chip')));
          parts.push(erow);
        }

        const linked = det.timeline || [];
        parts.push(el('div', `Linked Memory Points (${linked.length})`, 'mem-facet-lbl'));
        if (!linked.length) {
          parts.push(el('div', 'No linked memory points recorded yet.', 'dim'));
        } else {
          const lCol = el('div'); lCol.style.display = 'flex'; lCol.style.flexDirection = 'column'; lCol.style.gap = '6px';
          linked.forEach(ev => {
            const memId = ev.id || ev.node_id || ev.memory_id || ev.point_id || '';
            const row = el('button', null, 'wi-linked-mem-btn'); row.type = 'button';
            row.append(
              el('div', ev.title || ev.link_kind || 'Memory point', 'wi-linked-mem-title'),
              el('div', [ev.link_kind, ev.timestamp ? relTime(ev.timestamp) : '', memId ? String(memId).slice(0, 10) : ''].filter(Boolean).join(' · '), 'wi-linked-mem-meta'),
              el('div', String(ev.content || '').slice(0, 140), 'muted')
            );
            if (memId) {
              row.addEventListener('click', () => {
                state.memSelectedId = memId;
                loadMemoryDetail(memId, det.key.collection);
              });
            } else {
              row.disabled = true;
            }
            lCol.append(row);
          });
          parts.push(lCol);
        }
        insp.replaceChildren(...parts);
      }

      async function loadWorkItems(appendCursor) {
        const qs = new URLSearchParams({ limit: '100' });
        if (state.memCol) qs.set('collection', state.memCol);
        const effNs = state.wiNamespace || state.memNs;
        if (effNs) qs.set('project', effNs);
        if (state.wiProvider) qs.set('provider', state.wiProvider);
        if (state.wiStatus) qs.set('status', state.wiStatus);
        if (state.wiStateFilter && state.wiStateFilter !== 'all') qs.set('state', state.wiStateFilter);
        if (state.wiQuery) qs.set('q', state.wiQuery);
        if (appendCursor) qs.set('cursor', appendCursor);
        let data;
        try {
          data = await api('memory/work-items?' + qs);
        } catch (err) {
          if (err?.status === 401 || err?.status === 403 || err?.locked === true) {
            clearWorkItemState();
          }
          throw err;
        }
        if (data?.unlocked === false || data?.locked === true) {
          state.wiSelected = null;
          state.wiDAG = null;
        }
        if (appendCursor && state.wiData) {
          state.wiData = {
            ...data,
            items: dedupeWorkItems([...(state.wiData.items || []), ...(data.items || [])]),
            legacy_items: dedupeWorkItems([...(state.wiData.legacy_items || []), ...(data.legacy_items || [])]),
          };
        } else {
          state.wiData = data;
        }
        state.wiCursor = data?.next_cursor || null;
        if (state.wiSelected && !isWiSelectedAuthorized(state.wiData)) {
          state.wiSelected = null;
          state.wiDAG = null;
        }
      }

      async function loadWorkItemDAG(focusRef) {
        const qs = new URLSearchParams({
          max_depth: '4',
          include_memories: state.wiIncludeMemories ? '1' : '0',
        });
        if (state.memCol) qs.set('collection', state.memCol);
        if (state.memNs) qs.set('project', state.memNs);
        if (focusRef) qs.set('focus_ref', focusRef);
        try {
          state.wiDAG = await api('memory/work-items/dag?' + qs);
        } catch (err) {
          if (err?.status === 401 || err?.status === 403 || err?.locked === true) {
            clearWorkItemState();
          }
          throw err;
        }
      }

      async function loadWorkItemDetail(key) {
        const qs = new URLSearchParams({
          task_ref: key.canonical_task_ref,
          collection: key.collection,
          project: key.resolved_scope,
        });
        try {
          state.wiSelected = await api('memory/work-items/detail?' + qs);
        } catch (err) {
          if (err?.status === 401 || err?.status === 403 || err?.locked === true) {
            clearWorkItemState();
          }
          throw err;
        }
        renderWorkItemInspector();
        if (isCompact()) openSheet('Work Item', byId('mem-inspector'), { borrow: true, kind: 'mem-reader' });
        renderWorkItems();
      }

      function mergeWorkItemsByCanonical(rawItems) {
        const byKey = new Map();
        (rawItems || []).forEach(item => {
          const col = item?.key?.collection || 'default';
          const ref = item?.key?.canonical_task_ref || item?.title || '';
          const mk = `${col}::${ref}`;
          const existingProjs = Array.isArray(item?.projects) && item.projects.length
            ? item.projects.map(p => ({ project: p.project || p.scope || 'default', assocCount: Number(p.assocCount ?? p.associated_count ?? 0), partOfCount: Number(p.partOfCount ?? p.part_of_count ?? 0) }))
            : [{ project: item?.key?.resolved_scope || 'default', assocCount: Number(item?.associated_count || 0), partOfCount: Number(item?.part_of_count || 0) }];
          if (!byKey.has(mk)) {
            byKey.set(mk, { ...item, projects: existingProjs });
            return;
          }
          const prev = byKey.get(mk);
          prev.associated_count = Number(prev.associated_count || 0) + Number(item.associated_count || 0);
          prev.part_of_count = Number(prev.part_of_count || 0) + Number(item.part_of_count || 0);
          if (item.edge_count != null) prev.edge_count = Number(prev.edge_count || 0) + Number(item.edge_count || 0);
          const pm = new Map(prev.projects.map(p => [p.project, p]));
          existingProjs.forEach(p => {
            if (pm.has(p.project)) {
              const cur = pm.get(p.project);
              cur.assocCount += p.assocCount;
              cur.partOfCount += p.partOfCount;
            } else {
              prev.projects.push(p);
              pm.set(p.project, p);
            }
          });
        });
        return [...byKey.values()];
      }
      function shortProjectLabel(proj) {
        const raw = String(proj || 'default').trim();
        if (!raw) return 'default';
        const parts = raw.split('/').filter(Boolean);
        return parts.length ? parts[parts.length - 1] : raw;
      }
      function renderWiProjectPills(item) {
        const row = el('div', null, 'wi-projects');
        const projs = Array.isArray(item?.projects) ? item.projects : [];
        if (!projs.length) {
          const full = item?.key?.resolved_scope || 'default';
          const pill = el('span', shortProjectLabel(full), 'wi-proj-pill');
          pill.title = full;
          row.append(pill);
          return row;
        }
        projs.forEach(p => {
          const cnt = Number(p.assocCount || 0) + Number(p.partOfCount || 0);
          const full = p.project || 'default';
          const lbl = shortProjectLabel(full);
          const pill = el('span', cnt > 0 ? `${lbl} · ${cnt}` : lbl, 'wi-proj-pill');
          pill.title = cnt > 0 ? `${full} · ${cnt}` : full;
          row.append(pill);
        });
        return row;
      }

      function renderWorkItems() {
        const host = byId('mem-work-items-wrap');
        if (!host) return;
        host.classList.add('wi-active-pane');
        const banner = obsSubtitleBanner(
          'Work Items:',
          'Track canonical tasks across projects, drag cards between columns, inspect linked memories, or export Markdown.'
        );
        const layout = el('div', null, 'wi-layout' + (state.wiMode === 'board' ? ' wi-board-mode' : ''));
        const filterBar = el('div', null, 'wi-filter-bar');
        const toolbar = el('div', null, 'wi-filter-row');
        const seg = el('div', null, 'capsule-group glass seg');
        [['board', 'Kanban'], ['list', 'List'], ['dag', 'Dependency DAG'], ['timeline', 'Traceability']].forEach(([m, lbl]) => {
          const b = el('button', lbl, 'cap-btn' + (state.wiMode === m ? ' active' : ''));
          b.type = 'button';
          b.addEventListener('click', async () => {
            state.wiMode = m;
            renderWorkItems();
            if (m === 'dag') {
              try {
                await loadWorkItemDAG(state.wiSelected?.key?.canonical_task_ref);
              } catch (_) {}
              if (state.wiMode === 'dag') renderWorkItems();
            }
          });
          seg.append(b);
        });
        const stateSeg = el('div', null, 'capsule-group glass seg');
        [['active', 'Active'], ['archived', 'Archived'], ['all', 'All']].forEach(([stVal, lbl]) => {
          const b = el('button', lbl, 'cap-btn' + (state.wiStateFilter === stVal ? ' active' : ''));
          b.type = 'button';
          b.addEventListener('click', async () => {
            state.wiStateFilter = stVal;
            await loadWorkItems();
            renderWorkItems();
          });
          stateSeg.append(b);
        });
        const nsHost = el('div');
        const nsOptions = [
          { value: '', label: 'All Namespaces' },
          { value: 'homelab', label: 'homelab' },
          { value: 'personal/principalwater/work/oktech', label: 'oktech' },
          { value: 'personal/happyfox/work/azur', label: 'happyfox/azur' },
          { value: 'personal/principalwater', label: 'principalwater' },
          { value: 'personal/happyfox', label: 'happyfox' },
          { value: 'bots', label: 'bots' },
        ];
        mountListbox(nsHost, nsOptions, state.wiNamespace, async v => {
          state.wiNamespace = v;
          await loadWorkItems();
          renderWorkItems();
        }, 'Project');
        const qIn = el('input', null, 'input');
        qIn.type = 'search';
        qIn.placeholder = 'Search task key or title…';
        qIn.value = state.wiQuery;
        qIn.style.maxWidth = '220px';
        qIn.addEventListener('input', () => {
          clearTimeout(state._wiSearchTimer);
          state._wiSearchTimer = setTimeout(async () => {
            state.wiQuery = qIn.value.trim();
            await loadWorkItems();
            renderWorkItems();
          }, 200);
        });
        toolbar.append(seg, stateSeg, nsHost, qIn);

        const provRow = el('div', null, 'wi-chip-row');
        [['', 'All Providers'], ['jira', 'jira'], ['gh', 'gh'], ['ops', 'ops'], ['local', 'local'], ['notion', 'notion']].forEach(([pv, lbl]) => {
          const cb = el('button', lbl, 'wi-chip' + (state.wiProvider === pv ? ' active' : ''));
          cb.type = 'button';
          cb.addEventListener('click', async () => {
            state.wiProvider = pv;
            await loadWorkItems();
            renderWorkItems();
          });
          provRow.append(cb);
        });
        filterBar.append(toolbar, provRow);

        const parts = [banner, filterBar];
        const data = state.wiData;
        if (!data) {
          emptyBox(layout, 'Loading work items…', 'Scanning scoped work_item records.');
          host.replaceChildren(banner, filterBar, layout);
          return;
        }
        if (data.incomplete) {
          const partialBanner = el('div', null, 'wi-banner-partial');
          partialBanner.append(el('span', 'Partial results — load more to continue'));
          if (data.next_cursor) {
            const moreBtn = el('button', 'Load more', 'btn capsule prominent sm');
            moreBtn.type = 'button';
            moreBtn.addEventListener('click', async () => {
              moreBtn.disabled = true;
              try {
                await loadWorkItems(data.next_cursor);
                renderWorkItems();
              } catch (err) {
                moreBtn.disabled = false;
                toast(err?.message || 'Failed to load more work items', true);
              }
            });
            partialBanner.append(moreBtn);
          }
          layout.append(partialBanner);
        }

        const rawItems = mergeWorkItemsByCanonical(data.items || []);
        const items = rawItems.filter(it => {
          if (state.wiStateFilter === 'archived') return Boolean(it.archived || String(it.state || '').toLowerCase() === 'archived');
          if (state.wiStateFilter === 'active') return !(it.archived || String(it.state || '').toLowerCase() === 'archived');
          return true;
        });
        if (state.wiMode === 'dag') {
          const dag = state.wiDAG || { nodes: [], edges: [], has_cycles: false, cycles: [] };
          const nodes = dag.nodes || [];
          const edges = dag.edges || [];
          const dagCard = el('div', null, 'wi-dag-wrap');
          const dHead = el('div', null, 'wi-dag-head');
          const dLeft = el('div');
          dLeft.append(el('strong', 'Dependency DAG — '), el('span', 'Cross-task depends_on / blocks relations'));
          const dRight = el('div'); dRight.style.display = 'flex'; dRight.style.gap = '8px'; dRight.style.alignItems = 'center';
          const memToggle = el('label'); memToggle.style.display = 'inline-flex'; memToggle.style.gap = '6px'; memToggle.style.alignItems = 'center'; memToggle.style.fontSize = '12.5px';
          const cb = el('input'); cb.type = 'checkbox'; cb.checked = state.wiIncludeMemories;
          cb.addEventListener('change', async () => { state.wiIncludeMemories = cb.checked; await loadWorkItemDAG(state.wiSelected?.key?.canonical_task_ref); renderWorkItems(); });
          memToggle.append(cb, el('span', 'Overlay Memory Nodes'));
          dRight.append(memToggle);
          if (dag.has_cycles) dRight.append(el('span', `Cycle warning (${(dag.cycles || []).length})`, 'obs-status-chip contradicts'));
          dHead.append(dLeft, dRight);
          dagCard.append(dHead);

          if (!edges.length) {
            const det = document.createElement('details');
            det.className = 'wi-legacy-details';
            det.style.marginTop = '8px';
            const sum = document.createElement('summary');
            sum.textContent = `No cross-task edges in current filter (${nodes.length || items.length} standalone tasks) — expand to browse`;
            det.append(sum);
            const grid = el('div', null, 'obs-grid');
            grid.style.marginTop = '8px';
            (nodes.length ? nodes : items.slice(0, 12)).forEach(n => {
              const key = n.key;
              const c = el('button', null, 'wi-card'); c.type = 'button';
              c.append(el('div', key?.canonical_task_ref || n.label || n.title, 'wi-ref'), el('div', n.label || n.title || '-'));
              if (key) c.addEventListener('click', () => loadWorkItemDetail(key));
              grid.append(c);
            });
            det.append(grid);
            dagCard.append(det);
            layout.append(dagCard);
          } else {
            const stack = el('div', null, 'wi-dag-stack');
            nodes.forEach(n => {
              const c = el('div', null, 'wi-card' + (n.in_cycle ? ' cycle' : ''));
              c.append(el('div', n.key?.canonical_task_ref || n.label, 'wi-ref'), el('div', n.label), el('div', `blocked_by: ${n.blocked_by_count} · blocks: ${n.blocks_count}${n.in_cycle ? ' · CYCLE' : ''}`, 'wi-meta'));
              if (n.kind === 'work_item') {
                c.style.cursor = 'pointer';
                c.addEventListener('click', () => loadWorkItemDetail(n.key));
              }
              stack.append(c);
            });
            dagCard.append(stack);

            const svgWrap = el('div', null, 'wi-dag-svg-desktop');
            const w = 780, h = Math.max(240, Math.ceil(nodes.length / 4) * 96 + 40);
            const ns = 'http://www.w3.org/2000/svg';
            const svg = document.createElementNS(ns, 'svg');
            svg.setAttribute('viewBox', `0 0 ${w} ${h}`);
            svg.style.width = '100%'; svg.style.height = h + 'px';
            const pos = new Map();
            nodes.forEach((n, i) => {
              const col = i % 4, row = Math.floor(i / 4);
              pos.set(n.id, { x: 24 + col * 188, y: 24 + row * 88 });
            });
            edges.forEach(e => {
              const a = pos.get(e.from), b = pos.get(e.to);
              if (!a || !b) return;
              const line = document.createElementNS(ns, 'line');
              line.setAttribute('x1', a.x + 84); line.setAttribute('y1', a.y + 26);
              line.setAttribute('x2', b.x + 84); line.setAttribute('y2', b.y + 26);
              const stroke = e.predicate === 'blocks' ? '#991B1B' : (e.predicate === 'implemented_by' ? '#0F766E' : '#475569');
              line.setAttribute('stroke', stroke);
              line.setAttribute('stroke-width', e.predicate === 'blocks' ? '2.2' : '1.4');
              if (e.predicate === 'relates_to') line.setAttribute('stroke-dasharray', '5,4');
              else if (e.predicate === 'duplicates') line.setAttribute('stroke-dasharray', '2,3');
              svg.append(line);
            });
            nodes.forEach(n => {
              const p = pos.get(n.id);
              const g = document.createElementNS(ns, 'g');
              const rect = document.createElementNS(ns, 'rect');
              rect.setAttribute('x', p.x); rect.setAttribute('y', p.y);
              rect.setAttribute('width', '168'); rect.setAttribute('height', '52'); rect.setAttribute('rx', '8');
              rect.setAttribute('fill', n.kind === 'memory' ? 'var(--at-tier-t2-bg)' : 'var(--surface)');
              rect.setAttribute('stroke', n.in_cycle ? '#DC2626' : (n.is_blocker_root ? '#0284C7' : 'var(--line-strong)'));
              if (n.in_cycle) rect.setAttribute('stroke-dasharray', '4,3');
              rect.setAttribute('stroke-width', n.in_cycle ? '2' : '1.2');
              const txt = document.createElementNS(ns, 'text');
              txt.setAttribute('x', p.x + 10); txt.setAttribute('y', p.y + 20);
              txt.setAttribute('font-size', '11'); txt.setAttribute('font-weight', '600');
              txt.setAttribute('fill', 'var(--at-cerulean-text)');
              txt.textContent = String(n.key?.canonical_task_ref || n.label).slice(0, 22);
              const sub = document.createElementNS(ns, 'text');
              sub.setAttribute('x', p.x + 10); sub.setAttribute('y', p.y + 38);
              sub.setAttribute('font-size', '10.5'); sub.setAttribute('fill', 'var(--ink-2)');
              sub.textContent = n.kind === 'memory' ? 'part_of memory' : `${n.status || 'todo'} · bb:${n.blocked_by_count}`;
              g.append(rect, txt, sub);
              if (n.kind === 'work_item') {
                g.style.cursor = 'pointer';
                g.addEventListener('click', () => loadWorkItemDetail(n.key));
              }
              svg.append(g);
            });
            svgWrap.append(svg);
            dagCard.append(svgWrap);
            layout.append(dagCard);
          }
        } else if (state.wiMode === 'timeline') {
          if (!state.wiSelected || !isWiSelectedAuthorized(data)) {
            const card = el('div', null, 'obs-card');
            card.append(el('div', 'Select an authorized work item from Kanban or List to view its traceability timeline.', 'muted'));
            layout.append(card);
          } else {
            const det = state.wiSelected;
            const card = el('div', null, 'obs-card');
            card.append(el('h3', `${det.key.canonical_task_ref} · ${det.title || det.key.resolved_scope}`));
            const linkRow = el('div', null, 'wi-meta');
            linkRow.append(el('span', formatWiNsBadge(det), 'wi-card-ns-badge'), el('span', det.key.collection, 'mem-pill'));
            card.append(linkRow);
            (det.timeline || []).forEach(ev => {
              const row = el('div', null, 'obs-stage');
              row.append(
                el('strong', `${ev.title} (${ev.link_kind})`),
                el('div', `${ev.session_id || 'no-session'} · ${ev.agent_id || 'unknown-agent'} · ${ev.timestamp || ''}`, 'wi-meta'),
                el('div', String(ev.content || '').slice(0, 260), 'muted')
              );
              if (ev.evidence_ref || (ev.sources || []).length) {
                const evWrap = el('div', null, 'wi-evidence');
                const evText = String(ev.evidence_ref || ev.sources.join(', '));
                const evChip = el('span', null, 'obs-status-chip machine');
                evChip.append(document.createTextNode('Evidence: '));
                appendWithDocChips(evChip, evText);
                evWrap.append(evChip);
                row.append(evWrap);
              }
              card.append(row);
            });
            layout.append(card);
          }
        } else if (state.wiMode === 'board') {
          const board = el('div', null, 'wi-board');
          const statuses = [['todo', 'Todo'], ['doing', 'Doing'], ['blocked', 'Blocked'], ['done', 'Done']];
          statuses.forEach(([colStatus, colLabel]) => {
            const col = el('div', null, 'wi-col');
            col.dataset.status = colStatus;
            const colItems = items.filter(x => {
              const s = String(x.status || 'todo').toLowerCase();
              if (colStatus === 'doing' && (s === 'in_progress' || s === 'active')) return true;
              if (colStatus === 'todo' && !['doing', 'in_progress', 'active', 'blocked', 'done', 'closed', 'completed'].includes(s)) return true;
              if (colStatus === 'done' && (s === 'closed' || s === 'completed')) return true;
              return s === colStatus;
            });
            const ch = el('div', null, 'wi-col-head');
            ch.append(el('span', colLabel), el('span', fmtNum(colItems.length), 'num'));
            col.append(ch);

            // Drag-and-drop handlers
            col.addEventListener('dragover', e => { e.preventDefault(); col.classList.add('drag-over'); });
            col.addEventListener('dragleave', e => { if (!col.contains(e.relatedTarget)) col.classList.remove('drag-over'); });
            col.addEventListener('drop', async e => {
              e.preventDefault();
              col.classList.remove('drag-over');
              const dragSig = e.dataTransfer?.getData('text/plain') || state.wiDragKey;
              state.wiDragKey = null;
              if (!dragSig) return;
              const dragged = items.find(x => wiKeySig(x.key) === dragSig);
              if (dragged) await patchWorkItemStatus(dragged, colStatus);
            });

            const cardsWrap = el('div', null, 'wi-col-cards');
            colItems.forEach(item => {
              const isSel = state.wiSelected?.key && wiKeySig(state.wiSelected.key) === wiKeySig(item.key);
              const card = el('div', null, 'wi-card' + (isSel ? ' sel' : ''));
              card.draggable = true;
              card.tabIndex = 0;
              card.addEventListener('dragstart', e => {
                state.wiDragKey = wiKeySig(item.key);
                card.classList.add('dragging');
                e.dataTransfer?.setData('text/plain', state.wiDragKey);
              });
              card.addEventListener('dragend', () => { card.classList.remove('dragging'); state.wiDragKey = null; });
              const top = el('div', null, 'wi-card-stack-top');
              const refSpan = el('span', item.key.canonical_task_ref, 'wi-ref');
              refSpan.title = item.key.canonical_task_ref;
              const nsBadge = el('span', formatWiNsBadge(item, true), 'wi-card-ns-badge');
              nsBadge.title = formatWiNsBadge(item, false);
              top.append(refSpan, nsBadge);
              const qSel = document.createElement('select');
              qSel.className = 'wi-status-select';
              qSel.setAttribute('aria-label', `Move ${item.key.canonical_task_ref}`);
              statuses.forEach(([sv, sl]) => {
                const opt = document.createElement('option'); opt.value = sv; opt.textContent = sl;
                if (sv === colStatus) opt.selected = true;
                qSel.append(opt);
              });
              qSel.addEventListener('click', e => e.stopPropagation());
              qSel.addEventListener('change', e => { e.stopPropagation(); patchWorkItemStatus(item, qSel.value); });
              const footRow = el('div', null, 'wi-meta');
              footRow.style.justifyContent = 'space-between';
              footRow.append(el('span', `p:${item.part_of_count} · a:${item.associated_count}`, 'num'), qSel);
              const titleEl = el('div', item.title || item.key.canonical_task_ref, 'wi-card-title-clamp');
              titleEl.title = item.title || item.key.canonical_task_ref;
              card.append(top, titleEl, footRow);
              card.addEventListener('click', () => loadWorkItemDetail(item.key));
              card.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); loadWorkItemDetail(item.key); } });
              cardsWrap.append(card);
            });
            col.append(cardsWrap);
            board.append(col);
          });
          layout.append(board);
        } else {
          const listWrap = el('div', null, 'wi-list-wrap');
          if (!items.length) {
            const listCard = el('div', null, 'obs-card');
            listCard.append(el('div', 'No canonical work items found matching current filters.', 'muted'));
            listWrap.append(listCard);
          } else if (isMobile()) {
            const mc = el('div', null, 'wi-mobile-cards');
            items.forEach(item => {
              const card = el('button', null, 'wi-card'); card.type = 'button';
              const top = el('div', null, 'wi-card-top');
              const refEl = el('span', item.key.canonical_task_ref, 'wi-ref');
              refEl.title = item.key.canonical_task_ref;
              top.append(refEl, el('span', item.status || 'todo', 'mem-pill'));
              card.append(top);
              if (item.title && item.title !== item.key.canonical_task_ref) {
                card.append(el('div', item.title, 'muted'));
              }
              card.append(el('span', formatWiNsBadge(item), 'wi-card-ns-badge'));
              const meta = el('div', `p:${item.part_of_count} · a:${item.associated_count}`, 'wi-meta num');
              card.append(meta);
              card.addEventListener('click', () => loadWorkItemDetail(item.key));
              mc.append(card);
            });
            listWrap.append(mc);
          } else {
            const listCard = el('div', null, 'obs-card');
            listCard.style.padding = '0';
            listCard.style.overflow = 'hidden';
            const sc = el('div', null, 'table-scroll hug');
            const tbl = el('table', null, 'dt wi-table');
            const hr = tbl.createTHead().insertRow();
            [['Task', 'wi-col-task'], ['Namespace', 'wi-col-ns'], ['Status', 'wi-col-st'], ['Mem', 'wi-col-mem']].forEach(([h, cls]) => hr.append(el('th', h, cls)));
            const tb = tbl.createTBody();
            items.forEach(item => {
              const isSel = state.wiSelected?.key && wiKeySig(state.wiSelected.key) === wiKeySig(item.key);
              const tr = tb.insertRow();
              tr.className = 'ev-row-click' + (isSel ? ' sel' : '');
              const refTd = el('td', null, 'wi-col-task');
              const refBtn = el('button', item.key.canonical_task_ref, 'wi-ref'); refBtn.type = 'button';
              refBtn.style.background = 'transparent'; refBtn.style.border = '0'; refBtn.style.padding = '0';
              refBtn.style.maxWidth = '100%'; refBtn.style.overflow = 'hidden'; refBtn.style.textOverflow = 'ellipsis'; refBtn.style.whiteSpace = 'nowrap'; refBtn.style.display = 'block';
              refBtn.title = item.key.canonical_task_ref;
              refBtn.addEventListener('click', e => { e.stopPropagation(); loadWorkItemDetail(item.key); });
              refTd.append(refBtn);
              if (item.title && item.title !== item.key.canonical_task_ref) {
                const subT = el('div', item.title, 'wi-task-cell-title');
                subT.title = item.title;
                refTd.append(subT);
              }
              const scopeTd = el('td', null, 'wi-col-ns');
              const nsPill = el('span', formatWiNsBadge(item, true), 'wi-card-ns-badge');
              nsPill.title = formatWiNsBadge(item, false);
              scopeTd.append(nsPill);
              const stTd = el('td', null, 'wi-col-st');
              stTd.append(el('span', item.status || 'todo', 'mem-pill'));
              const memTd = el('td', `p:${item.part_of_count} a:${item.associated_count}`, 'num muted wi-col-mem');
              tr.append(refTd, scopeTd, stTd, memTd);
              tr.addEventListener('click', () => loadWorkItemDetail(item.key));
            });
            sc.append(tbl);
            listCard.append(sc);
            listWrap.append(listCard);
          }
          layout.append(listWrap);
        }

        const legacy = data.legacy_items || [];
        if (legacy.length) {
          const det = document.createElement('details');
          det.className = 'wi-legacy-details';
          const sum = document.createElement('summary');
          sum.textContent = `Legacy / Unprefixed (${legacy.length})`;
          det.append(sum);
          legacy.forEach(li => {
            const row = el('div', `${li.key.collection} / ${li.key.resolved_scope} — ${li.key.canonical_task_ref} (${li.associated_count} memories)`, 'wi-meta');
            row.style.marginTop = '6px';
            det.append(row);
          });
          layout.append(det);
        }

        host.replaceChildren(...parts, layout);
        renderWorkItemInspector();
      }

      // ARI-09 View 4: Multi-Hop Supersession & Bitemporal Timeline
      function renderMemoryTimeline() {
        const host = byId('mem-timeline-wrap');
        if (!host) return;
        const filters = el('div', null, 'tl-filters');
        [['all', 'All Activity'], ['memory', 'Memories'], ['dream', 'Dreams Only'], ['event', 'Lifecycle Events']].forEach(([k, lbl]) => {
          const b = el('button', lbl, 'mem-pill' + (state.memTimelineFilter === k ? ' active' : ''));
          b.type = 'button';
          b.addEventListener('click', () => { state.memTimelineFilter = k; renderMemoryTimeline(); });
          filters.append(b);
        });
        const clockBtn = el('button', state.memTimelineClock === 'event' ? 'Clock: event_start/end' : 'Clock: created_at', 'btn capsule sm');
        clockBtn.type = 'button';
        clockBtn.addEventListener('click', () => {
          state.memTimelineClock = state.memTimelineClock === 'event' ? 'created_at' : 'event';
          renderMemoryTimeline();
        });
        filters.append(clockBtn);

        const entries = [];
        if (state.memTimelineFilter !== 'event') {
          state.memItems.forEach(m => {
            const isDream = Boolean(m.is_dream || String(m.tier || '').toLowerCase() === 'dream' || String(m.state || '').toLowerCase() === 'dream');
            if (state.memTimelineFilter === 'dream' && !isDream) return;
            const tsVal = state.memTimelineClock === 'event'
              ? (m.event_start || m.event_end || m.created_at || '')
              : (m.created_at || m.updated_at || '');
            entries.push({
              kind: isDream ? 'dream' : (m.archived ? 'archived' : 'memory'),
              ts: tsVal,
              title: cleanDisplayTitle(m.title, m.collection || m.id.slice(0, 10)),
              desc: cleanDisplayText(m.content, 200),
              col: m.collection || '',
              ns: m.display_namespace || cleanDisplayNs(m.namespace, m.collection),
              item: m,
            });
          });
        }
        if (state.memTimelineFilter === 'all' || state.memTimelineFilter === 'event') {
          const evs = state.memTelemetry?.lifecycle_events?.recent || [];
          evs.forEach(ev => {
            entries.push({
              kind: 'event',
              ts: ev.ts || '',
              title: `${ev.action || 'lifecycle'}${ev.reason ? ' · ' + ev.reason : ''}`,
              desc: ev.record_id || ev.node_id ? `Target ${String(ev.record_id || ev.node_id).slice(0, 12)}` : (ev.redacted ? 'Redacted lifecycle event' : ''),
              col: ev.collection || '',
              ns: ev.namespace || '',
              item: null,
              event: ev,
            });
          });
        }

        const banner = obsSubtitleBanner(
          'Timeline:',
          'Chronological stream of memories, dreams, and lifecycle events. Switch clocks and click any row to inspect.'
        );
        entries.sort((a, b) => String(b.ts || '').localeCompare(String(a.ts || '')));
        const chainItems = (state.memItems || []).filter(m => m.supersedes_id || m.superseded_by || m.revision_of || m.derived_from);
        const parts = [banner, filters];
        if (chainItems.length) {
          const chCard = el('div', null, 'obs-card');
          chCard.append(el('h3', `Multi-Hop Supersession & Lineage Chains (${chainItems.length})`));
          chainItems.slice(0, 12).forEach(m => {
            const cn = el('div', null, 'obs-chain-node' + (m.archived ? ' t4' : ''));
            const links = [
              m.supersedes_id ? `supersedes → ${m.supersedes_id}` : '',
              m.superseded_by ? `superseded_by → ${m.superseded_by}` : '',
              m.revision_of ? `revision_of → ${m.revision_of}` : '',
              m.derived_from ? `derived_from → ${m.derived_from}` : '',
            ].filter(Boolean).join(' · ');
            cn.append(el('strong', cleanDisplayTitle(m.title, m.id.slice(0, 10))), el('span', links, 'mono muted'));
            chCard.append(cn);
          });
          parts.push(chCard);
        }
        if (!entries.length) {
          const empty = el('div', null, 'empty-state');
          empty.append(el('h3', 'No timeline entries'), el('p', 'Try another filter or adjust your collection/state selection.'));
          parts.push(empty);
          host.replaceChildren(...parts);
          return;
        }

        const groups = new Map();
        const todayStr = new Date().toDateString();
        const yestStr = new Date(Date.now() - 86400000).toDateString();
        entries.forEach(en => {
          let label = 'Earlier';
          if (en.ts) {
            const d = new Date(en.ts);
            if (!Number.isNaN(d.getTime())) {
              const ds = d.toDateString();
              label = ds === todayStr ? 'Today' : (ds === yestStr ? 'Yesterday' : d.toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' }));
            }
          }
          if (!groups.has(label)) groups.set(label, []);
          groups.get(label).push(en);
        });
        groups.forEach((list, dayLabel) => {
          const grp = el('div', null, 'tl-group');
          grp.append(el('div', dayLabel, 'tl-day'));
          list.forEach(en => {
            const isClickable = Boolean(en.item || en.event);
            const row = el(isClickable ? 'button' : 'div', null, 'tl-item' + (isClickable ? ' click' : ''));
            if (isClickable) row.type = 'button';
            const content = el('div', null, 'tl-content');
            content.append(el('div', en.title, 'tl-title'));
            if (en.desc) content.append(el('div', en.desc, 'tl-desc'));
            const meta = el('div', null, 'tl-meta');
            if (en.col) meta.append(el('span', en.col, 'mem-pill'));
            if (en.ns) meta.append(el('span', en.ns, 'mono'));
            if (en.kind === 'dream') meta.append(el('span', 'dream'));
            if (en.kind === 'event') meta.append(el('span', 'lifecycle'));
            content.append(meta);
            row.append(el('span', shortClock(en.ts) || '-', 'tl-time'), el('span', null, 'tl-rail-dot ' + en.kind), content);
            if (en.item) {
              row.addEventListener('click', () => {
                state.memSelectedId = en.item.id;
                loadMemoryDetail(en.item.id, en.item.collection);
                if (isCompact()) openSheet('Memory Reader', byId('mem-inspector'), { borrow: true, restoreFocus: row, kind: 'mem-reader' });
              });
            } else if (en.event) {
              row.addEventListener('click', () => {
                state.memSelectedEvent = en.event;
                renderEventInspector(en.event);
              });
            }
            grp.append(row);
          });
          parts.push(grp);
        });
        host.replaceChildren(...parts);
      }

      function syncMemFilterBadge() {
        const count = [state.memCol, state.memNs, state.memTag, state.memKind, state.memSearch].filter(Boolean).length;
        const btn = byId('mem-filters-btn');
        if (btn) btn.textContent = count > 0 ? `Filters (${count})` : 'Filters';
      }

      function renderMemoryFacets() {
        const f = state.memFacets;
        const hasFilter = Boolean(state.memCol || state.memNs || state.memTag || state.memKind || state.memSearch);
        byId('mem-clear-filters').hidden = !hasFilter;
        byId('mem-search-clear').hidden = !state.memSearch;
        syncMemFilterBadge();

        const colWrap = byId('mem-col-pills');
        const cols = f?.collections || [];
        const colButtons = [];
        const allC = el('button', 'All', 'mem-pill' + (!state.memCol ? ' active' : '')); allC.type = 'button';
        allC.addEventListener('click', () => { state.memCol = ''; state.memOffset = 0; renderMemory(); });
        colButtons.push(allC);
        cols.forEach(b => {
          const btn = el('button', `${b.value} (${b.count})`, 'mem-pill' + (state.memCol === b.value ? ' active' : '')); btn.type = 'button';
          btn.addEventListener('click', () => { state.memCol = state.memCol === b.value ? '' : b.value; state.memOffset = 0; renderMemory(); });
          colButtons.push(btn);
        });
        if (!state.memUnlocked && state.memLockedCols.length) {
          const ub = el('button', `Unlock (${state.memLockedCols.length})`, 'mem-pill lock'); ub.type = 'button';
          ub.addEventListener('click', openUnlockDrawer);
          colButtons.push(ub);
        }
        colWrap.replaceChildren(...colButtons);

        const kindWrap = byId('mem-kind-pills');
        const kinds = ['state', 'history', 'record'];
        kindWrap.replaceChildren(...[['', 'All'], ...kinds.map(k => [k, k])].map(([k, lbl]) => {
          const btn = el('button', lbl, 'mem-pill' + (state.memKind === k ? ' active' : '')); btn.type = 'button';
          btn.addEventListener('click', () => { state.memKind = k; state.memOffset = 0; renderMemory(); });
          return btn;
        }));

        // Hierarchical namespace tree grouped cleanly per collection
        const nsWrap = byId('mem-ns-list');
        const nsList = f?.namespaces || [];
        const total = f?.total ?? state.memTotal;
        const nodes = [];
        const allBtn = el('button', null, 'side-item' + (!state.memNs ? ' active' : '')); allBtn.type = 'button';
        allBtn.append(el('span', 'All namespaces'), el('span', String(total), 'side-count'));
        allBtn.addEventListener('click', () => { state.memNs = ''; state.memOffset = 0; renderMemory(); });
        nodes.push(allBtn);

        const byCol = new Map();
        nsList.forEach(x => {
          const col = x.collection || state.memCol || (String(x.value || '').split('/').filter(Boolean)[0]) || 'default';
          if (!byCol.has(col)) byCol.set(col, []);
          byCol.get(col).push(x);
        });
        if (byCol.size <= 1) {
          nsList.forEach(x => {
            const label = memNsLabel(x.value, x.collection || state.memCol, x.display_value || x.displayNamespace);
            const b = el('button', null, 'side-item' + (state.memNs === x.value ? ' active' : '')); b.type = 'button';
            b.title = x.value;
            b.append(el('span', label, 'mono'), el('span', String(x.count), 'side-count'));
            b.addEventListener('click', () => { state.memNs = x.value; state.memOffset = 0; renderMemory(); });
            nodes.push(b);
          });
        } else {
          [...byCol.entries()].sort((a, b) => a[0].localeCompare(b[0])).forEach(([col, entries]) => {
            const det = el('details', null, 'mem-ns-group');
            det.open = !state.memCol || state.memCol === col || entries.some(e => e.value === state.memNs);
            const sumCount = entries.reduce((s, e) => s + Number(e.count || 0), 0);
            const sum = el('summary', null, 'mem-ns-summary');
            sum.append(el('span', col), el('span', String(sumCount), 'side-count'));
            const children = el('div', null, 'mem-ns-children');
            entries.forEach(x => {
              const label = memNsLabel(x.value, col, x.display_value || x.displayNamespace);
              const b = el('button', null, 'side-item' + (state.memNs === x.value ? ' active' : '')); b.type = 'button';
              b.title = x.value;
              b.append(el('span', label, 'mono'), el('span', String(x.count), 'side-count'));
              b.addEventListener('click', () => {
                if (state.memCol && state.memCol !== col) state.memCol = col;
                state.memNs = x.value;
                state.memOffset = 0;
                renderMemory();
              });
              children.append(b);
            });
            det.append(sum, children);
            nodes.push(det);
          });
        }
        nsWrap.replaceChildren(...nodes);

        const tagWrap = byId('mem-tag-chips');
        const tags = (f?.tags || []).slice(0, 28);
        tagWrap.replaceChildren(...(tags.length ? tags.map(t => {
          const btn = el('button', '#' + t.value, 'mem-pill' + (state.memTag === t.value ? ' active' : '')); btn.type = 'button';
          btn.title = `${t.count} memories`;
          btn.addEventListener('click', () => { state.memTag = state.memTag === t.value ? '' : t.value; state.memOffset = 0; renderMemory(); });
          return btn;
        }) : [el('span', 'No tags', 'dim')]));
      }

      async function loadMemoryDetail(id, collection) {
        const insp = byId('mem-inspector');
        if (!id) { emptyBox(insp, 'Memory Reader', 'Select any memory card or graph node to read, edit, link, or archive.'); return; }
        const fallback = state.memItems.find(x => x.id === id);
        if (fallback) renderMemoryInspector({ entry: fallback, neighbors: [] });
        try {
          const qs = new URLSearchParams({ id });
          if (collection) qs.set('collection', collection);
          const detail = await api('memory/item?' + qs);
          if (state.memSelectedId === id) {
            state.memSelectedDetail = detail;
            renderMemoryInspector(detail);
          }
        } catch (_) {}
      }

      function renderMemoryInspector(detail) {
        const insp = byId('mem-inspector');
        const m = detail?.entry;
        if (!m) { emptyBox(insp, 'Memory Reader', 'Select any memory card or graph node to inspect.'); return; }
        const parts = [];
        if (state.memReaderHistory.length) {
          const prev = state.memReaderHistory[state.memReaderHistory.length - 1];
          const backBar = el('div', null, 'ob-back-bar');
          const bBtn = el('button', `← Back${prev.title ? ' to ' + prev.title.slice(0, 24) : ''}`, 'btn ghost sm nav-back-btn');
          bBtn.type = 'button';
          bBtn.addEventListener('click', () => {
            const p = state.memReaderHistory.pop();
            if (p) { state.memSelectedId = p.id; loadMemoryDetail(p.id, p.collection); }
          });
          backBar.append(bBtn);
          parts.push(backBar);
        }
        const metaObj = m.metadata || {};
        const origTitle = cleanDisplayTitle(m.title, m.collection || 'Memory');
        const origContent = String(m.content || '');
        const targetLang = state.memLang === 'ru' ? 'ru' : 'en';
        const cacheKey = `${m.id}:${targetLang}`;
        const localDetectedLang = detectCyrillicLang(`${origTitle} ${origContent}`);
        const transMeta = state.memTransMeta.get(cacheKey);
        const detectedLang = String(transMeta?.detectedLang || localDetectedLang).toLowerCase() === 'ru' ? 'ru' : 'en';
        const hasNativeRu = Boolean(metaObj.title_ru || metaObj.content_ru);
        const hasNativeEn = Boolean(metaObj.title_en || metaObj.content_en);
        const cachedTrans = state.memTransCache.get(cacheKey);
        const isTargetSameAsOriginal = targetLang === detectedLang;
        const isTransLoading = state.memTransLoading.has(cacheKey);
        const isTransOffline = state.memTransOffline.has(cacheKey);

        let dispTitle = origTitle;
        let dispContent = origContent;
        let isShowingTranslated = false;
        if (targetLang === 'ru' && !isTargetSameAsOriginal) {
          if (hasNativeRu) { dispTitle = metaObj.title_ru || origTitle; dispContent = metaObj.content_ru || origContent; isShowingTranslated = true; }
          else if (cachedTrans) { dispTitle = cachedTrans.title || origTitle; dispContent = cachedTrans.content || origContent; isShowingTranslated = true; }
        } else if (targetLang === 'en' && !isTargetSameAsOriginal) {
          if (hasNativeEn) { dispTitle = metaObj.title_en || origTitle; dispContent = metaObj.content_en || origContent; isShowingTranslated = true; }
          else if (cachedTrans) { dispTitle = cachedTrans.title || origTitle; dispContent = cachedTrans.content || origContent; isShowingTranslated = true; }
        }

        const titleRow = el('div', null, 'mem-reader-title-row');
        titleRow.append(el('div', dispTitle, 'insp-name'));
        const langTog = el('div', null, 'mem-lang-toggle');
        langTog.setAttribute('role', 'group');
        langTog.setAttribute('aria-label', 'Language');
        ['en', 'ru'].forEach(code => {
          const lb = el('button', code.toUpperCase(), 'mem-lang-btn' + (state.memLang === code ? ' active' : ''));
          lb.type = 'button';
          lb.disabled = isTransLoading && state.memLang === code;
          lb.addEventListener('click', async () => {
            state.memLang = code;
            const reqKey = `${m.id}:${code}`;
            const alreadyNative = (code === 'ru' && hasNativeRu) || (code === 'en' && hasNativeEn);
            const needCall = code !== localDetectedLang && !alreadyNative && !state.memTransCache.has(reqKey) && !state.memTransLoading.has(reqKey);
            if (needCall) {
              state.memTransLoading.add(reqKey);
              state.memTransOffline.delete(reqKey);
              renderMemoryInspector(detail);
              try {
                const res = await api('memory/translate', {
                  method: 'POST',
                  headers: { 'Content-Type': 'application/json' },
                  body: JSON.stringify({ nodeId: m.id, lang: code, title: cleanDisplayTitle(m.title, ''), content: origContent }),
                });
                state.memTransLoading.delete(reqKey);
                if (res) {
                  state.memTransMeta.set(reqKey, {
                    detectedLang: res.detectedLang || localDetectedLang,
                    provider: res.provider || null,
                    reason: res.reason || null,
                  });
                }
                if (res && res.available !== false && (res.title || res.content)) {
                  state.memTransCache.set(reqKey, { title: res.title, content: res.content });
                } else {
                  state.memTransOffline.add(reqKey);
                }
              } catch (_) {
                state.memTransLoading.delete(reqKey);
                state.memTransOffline.add(reqKey);
              }
            }
            if (state.memSelectedId === m.id) renderMemoryInspector(detail);
          });
          langTog.append(lb);
        });
        titleRow.append(langTog);
        parts.push(titleRow);

        const langRow = el('div'); langRow.style.display = 'flex'; langRow.style.gap = '6px'; langRow.style.flexWrap = 'wrap'; langRow.style.alignItems = 'center';
        const pillText = isShowingTranslated
          ? `Translated ${targetLang.toUpperCase()}`
          : `Original ${detectedLang.toUpperCase()}`;
        langRow.append(el('span', pillText, 'mem-lang-pill' + (isShowingTranslated ? ' translated' : '')));
        if (isTransLoading) {
          langRow.append(el('span', 'Translating locally…', 'mem-lang-note'));
        } else if (!isTargetSameAsOriginal && !isShowingTranslated && isTransOffline) {
          const reason = transMeta?.reason ? ` (${transMeta.reason})` : '';
          langRow.append(el('span', `Local translator unavailable${reason} — showing original ${detectedLang.toUpperCase()}.`, 'mem-lang-note'));
        } else if (isShowingTranslated && transMeta?.provider) {
          langRow.append(el('span', transMeta.provider, 'mem-lang-note'));
        }
        parts.push(langRow);

        const statusRow = el('div'); statusRow.style.display = 'flex'; statusRow.style.gap = '6px'; statusRow.style.flexWrap = 'wrap'; statusRow.style.alignItems = 'center';
        statusRow.append(stInline(m.archived ? 'archived' : 'active'));
        if (m.collection) statusRow.append(el('span', m.collection, 'mem-pill'));
        if (m.record_kind) statusRow.append(el('span', m.record_kind, 'mem-pill'));
        parts.push(statusRow);

        const kvs = el('div', null, 'kv-rows');
        [['Namespace', m.namespace], ['Tier', m.tier || '-'], ['Created', m.created_at ? String(m.created_at).slice(0, 19).replace('T', ' ') : '-'], ['Accesses', m.access_count != null ? String(m.access_count) : '-']].forEach(([k, v]) => {
          const r = el('div', null, 'kv-row'); const vv = el('span', v, 'kv-v mono'); vv.title = v; r.append(el('span', k, 'kv-k'), vv); kvs.append(r);
        });
        parts.push(kvs);

        if (m.tags?.length) {
          const tw = el('div', null, 'mem-pills');
          m.tags.forEach(t => {
            const tb = el('button', '#' + t, 'mem-pill'); tb.type = 'button';
            tb.addEventListener('click', () => { state.memTag = t; state.memOffset = 0; renderMemory(); });
            tw.append(tb);
          });
          parts.push(tw);
        }

        parts.push(renderMarkdownSafe(dispContent));

        if (m.evidence_ref) {
          if (isDocMediaRef(m.evidence_ref)) {
            const evBtn = makeDocChip(m.evidence_ref);
            evBtn.textContent = 'Evidence: ' + m.evidence_ref;
            parts.push(evBtn);
          } else {
            const ev = el('button', 'Evidence: ' + m.evidence_ref, 'mem-ev-chip'); ev.type = 'button';
            ev.addEventListener('click', () => {
              openInWorkbench(evidenceQuery(m.evidence_ref), 'evidence.sql');
            });
            parts.push(ev);
          }
        }
        if (m.media_ref && m.media_ref !== m.evidence_ref) {
          if (isDocMediaRef(m.media_ref)) {
            const medBtn = makeDocChip(m.media_ref);
            medBtn.textContent = 'Media: ' + m.media_ref;
            parts.push(medBtn);
          }
        }

        const neigh = detail?.neighbors || [];
        if (neigh.length) {
          const nh = el('div', 'Connected', 'mem-facet-lbl');
          const nlist = el('div', null, 'hop-list');
          neigh.forEach(n => {
            const arrow = n.direction === 'in' ? '← ' : '→ ';
            const chip = el('button', `${arrow}${n.relation}: ${String(n.label).slice(0, 32)}`, 'hop-chip'); chip.type = 'button';
            chip.addEventListener('click', () => {
              if (n.kind === 'memory') {
                state.memReaderHistory.push({ id: m.id, collection: m.collection, title: cleanDisplayTitle(m.title, '') });
                pushNav('Memory', () => {
                  const p = state.memReaderHistory.pop();
                  if (p) { state.memSelectedId = p.id; loadMemoryDetail(p.id, p.collection); }
                });
                state.memSelectedId = n.id;
                loadMemoryDetail(n.id, m.collection);
              }
              else if (n.kind === 'evidence') {
                openInWorkbench(evidenceQuery(n.id), 'evidence.sql');
              }
            });
            nlist.append(chip);
          });
          parts.push(nh, nlist);
        }

        const foot = el('div', null, 'insp-foot');
        const editBtn = el('button', 'Edit', 'btn sm'); editBtn.type = 'button'; editBtn.addEventListener('click', () => openMemoryEditDrawer(m));
        const linkBtn = el('button', 'Link', 'btn sm'); linkBtn.type = 'button';
        if (state.memSupportsLinkAndRetract === false) {
          linkBtn.disabled = true;
          linkBtn.hidden = true;
          linkBtn.title = 'Link mutations require Artesian journal-backed CAS.';
        } else {
          linkBtn.addEventListener('click', () => openMemoryLinkDrawer(m));
        }
        const graphBtn = el('button', 'Show in Graph', 'btn sm'); graphBtn.type = 'button';
        graphBtn.addEventListener('click', () => {
          if (sheetState?.kind === 'mem-reader') closeSheet(true);
          state.memView = 'graph'; state.memGraphFocus = m.id; state.memSelectedId = m.id; renderMemory();
        });
        const archBtn = el('button', m.archived ? 'Restore' : 'Archive', m.archived ? 'btn prominent sm' : 'btn danger sm'); archBtn.type = 'button';
        if (state.memSupportsLinkAndRetract === false) {
          archBtn.disabled = true;
          archBtn.hidden = true;
          archBtn.title = 'Retract/archive mutations require Artesian journal-backed CAS.';
        } else {
          archBtn.addEventListener('click', () => { state.memConfirmId = m.id; renderMemoryInspector(detail); });
        }
        foot.append(editBtn, linkBtn, graphBtn, archBtn);
        parts.push(foot);

        if (state.memConfirmId === m.id) {
          const cb = el('div', null, 'confirm-bar');
          cb.append(el('span', m.archived ? 'Restore this memory?' : 'Archive this memory?'));
          const yes = el('button', 'Confirm', m.archived ? 'btn prominent sm' : 'btn danger sm'); yes.type = 'button';
          yes.addEventListener('click', async () => {
            try {
              await api('memory/revise', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ id: m.id, revision: m.revision, collection: m.collection, archive: !m.archived }) });
              state.memConfirmId = null; toast(m.archived ? 'Restored' : 'Archived'); renderMemory();
            } catch (e) { toast(e.message, true); }
          });
          const no = el('button', 'Cancel', 'btn sm'); no.type = 'button'; no.addEventListener('click', () => { state.memConfirmId = null; renderMemoryInspector(detail); });
          cb.append(yes, no); parts.push(cb);
        }
        insp.replaceChildren(...parts);
      }

      function openMemoryCreateDrawer() {
        const f = el('form'); f.style.display = 'flex'; f.style.flexDirection = 'column'; f.style.gap = '11px';
        const cols = (state.memFacets?.collections || []).map(c => c.value);
        const colL = el('div', null, 'field'); colL.append(el('span', 'Collection'));
        const colH = el('div'); const colLB = mountListbox(colH, (cols.length ? cols : ['default']).map(c => ({ value: c, label: c })), state.memCol || cols[0] || 'default', () => {});
        colL.append(colH);
        const nsL = el('label', 'Namespace', 'field'); const ns = el('input', null, 'input mono'); ns.required = true; ns.value = state.memNs || ''; ns.placeholder = 'scope/team/topic'; nsL.append(ns);
        const tiL = el('label', 'Title (optional)', 'field'); const ti = el('input', null, 'input'); tiL.append(ti);
        const cL = el('label', 'Content (Markdown)', 'field'); const cnt = el('textarea', null, 'input mono'); cnt.rows = 6; cnt.required = true; cL.append(cnt);
        const tgL = el('label', 'Tags (comma-separated)', 'field'); const tg = el('input', null, 'input'); tg.placeholder = 'ops, architecture'; tgL.append(tg);
        const rkL = el('div', null, 'field'); rkL.append(el('span', 'Kind')); const rkH = el('div'); const rkLB = mountListbox(rkH, ['record', 'state', 'history'].map(k => ({ value: k, label: k })), 'record', () => {}); rkL.append(rkH);
        const evL = el('label', 'Evidence Ref (optional)', 'field'); const ev = el('input', null, 'input mono'); ev.placeholder = 'doc:…'; evL.append(ev);
        const sub = el('button', 'Create Memory', 'btn prominent sm'); sub.type = 'submit';
        f.append(colL, nsL, tiL, cL, tgL, rkL, evL, sub);
        f.addEventListener('submit', async e => {
          e.preventDefault(); sub.disabled = true;
          try {
            const created = await api('memory/store', {
              method: 'POST', headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({
                collection: cols.length ? colLB.getValue() : null,
                namespace: ns.value.trim(),
                title: ti.value.trim() || null,
                content: cnt.value,
                tags: tg.value.split(',').map(x => x.trim()).filter(Boolean),
                record_kind: rkLB.getValue(),
                evidence_ref: ev.value.trim() || null,
              })
            });
            closeDrawer(); state.memSelectedId = created.id; state.memFacetsCache.clear(); toast('Memory created'); renderMemory();
          } catch (err) { toast(err.message, true); } finally { sub.disabled = false; }
        });
        openDrawer('New Memory', f);
      }

      function openMemoryEditDrawer(m) {
        const f = el('form'); f.style.display = 'flex'; f.style.flexDirection = 'column'; f.style.gap = '11px';
        const tiL = el('label', 'Title', 'field'); const ti = el('input', null, 'input'); ti.value = m.title || ''; tiL.append(ti);
        const nsL = el('label', 'Namespace', 'field'); const ns = el('input', null, 'input mono'); ns.value = m.namespace || ''; nsL.append(ns);
        const cL = el('label', 'Content (Markdown)', 'field'); const cnt = el('textarea', null, 'input mono'); cnt.rows = 7; cnt.required = true; cnt.value = m.content || ''; cL.append(cnt);
        const tgL = el('label', 'Tags (comma-separated)', 'field'); const tg = el('input', null, 'input'); tg.value = (m.tags || []).join(', '); tgL.append(tg);
        const evL = el('label', 'Evidence Ref', 'field'); const ev = el('input', null, 'input mono'); ev.value = m.evidence_ref || ''; evL.append(ev);
        const sub = el('button', 'Save Changes', 'btn prominent sm'); sub.type = 'submit';
        f.append(tiL, nsL, cL, tgL, evL, sub);
        f.addEventListener('submit', async e => {
          e.preventDefault(); sub.disabled = true;
          try {
            await api('memory/revise', {
              method: 'POST', headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({
                id: m.id, revision: m.revision, collection: m.collection,
                title: ti.value.trim() || null, namespace: ns.value.trim() || null,
                content: cnt.value, tags: tg.value.split(',').map(x => x.trim()).filter(Boolean),
                evidence_ref: ev.value.trim()
              })
            });
            closeDrawer(); toast('Saved memory revision'); state.memFacetsCache.clear(); renderMemory();
          } catch (err) { toast(err.message, true); } finally { sub.disabled = false; }
        });
        openDrawer('Edit Memory', f);
      }

      function openMemoryLinkDrawer(m) {
        const f = el('form'); f.style.display = 'flex'; f.style.flexDirection = 'column'; f.style.gap = '11px';
        const pL = el('div', null, 'field'); pL.append(el('span', 'Predicate'));
        const pH = el('div'); const pLB = mountListbox(pH, ['related_to', 'depends_on', 'supersedes', 'evidence_for', 'part_of'].map(p => ({ value: p, label: p })), 'related_to', () => {}); pL.append(pH);
        const oL = el('label', 'Target label or entity', 'field'); const obj = el('input', null, 'input'); obj.required = true; oL.append(obj);
        const tL = el('label', 'Target memory UUID (optional)', 'field'); const tid = el('input', null, 'input mono'); tL.append(tid);
        const sub = el('button', 'Add Link', 'btn prominent sm'); sub.type = 'submit';
        f.append(pL, oL, tL, sub);
        f.addEventListener('submit', async e => {
          e.preventDefault(); sub.disabled = true;
          try {
            await api('memory/link', {
              method: 'POST', headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({ id: m.id, collection: m.collection, predicate: pLB.getValue(), object: obj.value.trim(), target_id: tid.value.trim() || null })
            });
            closeDrawer(); toast('Link added'); loadMemoryDetail(m.id, m.collection);
            if (state.memView === 'graph') renderMemory();
          } catch (err) { toast(err.message, true); } finally { sub.disabled = false; }
        });
        openDrawer('Link Memory', f);
      }

      function purgeRuntimeCache() {
        try {
          navigator.serviceWorker?.controller?.postMessage({ type: 'PURGE_RUNTIME' });
        } catch (_) {}
      }

      async function lockMemory() {
        try {
          stopMemStream();
          await api('memory/lock', { method: 'POST' });
          state.memUnlockedViaToken = false;
          state.memUnlocked = false;
          state.memFacetsCache.clear();
          clearWorkItemState();
          purgeRuntimeCache();
          toast('Private collections locked');
          renderMemory();
        } catch (err) { toast(err.message, true); }
      }

      function openUnlockDrawer(opts = {}) {
        const f = el('form'); f.style.display = 'flex'; f.style.flexDirection = 'column'; f.style.gap = '12px';
        f.append(el('p', opts.reason || 'Enter your unlock token to view private memory collections and reveal Keychain secrets in this browser session.', 'muted'));
        const hint = el('div', null, 'mem-unlock-hint');
        const kcItem = state.unlockHint?.keychain_item || 'homelab/arisoo/arisoo_web_memory_token';
        const cliHint = state.unlockHint?.cli_hint || 'arisoo secrets get arisoo_web_memory_token';
        hint.append(el('div', `Keychain entry: ${kcItem} (also available in Settings → Secrets on localhost).`));
        const cmdRow = el('div', null, 'mem-unlock-cmd');
        const cmdText = el('code', cliHint);
        const copyCmd = el('button', 'Copy', 'btn capsule sm'); copyCmd.type = 'button';
        copyCmd.addEventListener('click', () => copyText(cliHint, 'Copied command'));
        cmdRow.append(cmdText, copyCmd);
        hint.append(cmdRow);
        f.append(hint);

        const tL = el('label', 'Unlock token', 'field');
        const tok = el('input', null, 'input mono');
        tok.type = 'password';
        tok.required = true;
        tok.placeholder = 'Paste unlock token…';
        tok.setAttribute('autocomplete', 'current-password');
        tL.append(tok);
        const remRow = el('label');
        remRow.style.display = 'flex'; remRow.style.alignItems = 'center'; remRow.style.gap = '8px'; remRow.style.fontSize = 'var(--text-sub)';
        const remCb = el('input'); remCb.type = 'checkbox'; remCb.checked = true;
        remRow.append(remCb, el('span', 'Keep unlocked in this browser (1 year)'));
        const errBox = el('div', '', 'mem-unlock-err'); errBox.hidden = true;
        const sub = el('button', 'Unlock', 'btn prominent sm'); sub.type = 'submit';
        f.append(tL, remRow, errBox, sub);
        f.addEventListener('submit', async e => {
          e.preventDefault(); sub.disabled = true; errBox.hidden = true;
          try {
            await api('memory/unlock', {
              method: 'POST',
              headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({ token: tok.value.trim(), remember: remCb.checked }),
            });
            state.memUnlockedViaToken = true;
            state.memUnlocked = true;
            state.memLockedCols = [];
            state.memFacetsCache.clear();
            closeDrawer(); toast('Session unlocked');
            if (typeof opts.onUnlocked === 'function') opts.onUnlocked();
            else renderMemory();
          } catch (err) {
            errBox.textContent = err.message || 'Invalid unlock token';
            errBox.hidden = false;
            tok.focus();
          } finally { sub.disabled = false; }
        });
        openDrawer('Unlock Private Memory', f);
        setTimeout(() => tok.focus(), 50);
      }

      // LLM WIKI OBSERVATORY (WikiVault tree, safe Markdown + [[wikilinks]], Lint Diagnostics, Graphify badge)
      function syncObsSidebar() {
        const src = state.obsSidebarSrc === 'wiki' ? 'wiki' : 'memory';
        byId('obs-source-mode')?.querySelectorAll('button[data-src]').forEach(b => {
          b.classList.toggle('active', b.dataset.src === src);
        });
        const memBody = byId('mem-sidebar-body');
        const wikiBody = byId('wiki-sidebar-body');
        if (memBody) memBody.hidden = src !== 'memory';
        if (wikiBody) wikiBody.hidden = src !== 'wiki';
        const clr = byId('mem-clear-filters');
        if (clr && src === 'wiki') clr.hidden = true;
      }

      async function loadGraphifySummary() {
        const badge = byId('graphify-badge');
        if (!badge) return;
        try {
          const g = await api('graphify/summary');
          state.graphifySummary = g;
          if (g && g.available) {
            const parts = [el('span', 'Graphify (RO)')];
            parts.push(el('span', `${fmtCompact(g.nodeCount)}n · ${fmtCompact(g.edgeCount)}e`, 'num'));
            badge.replaceChildren(...parts);
            badge.title = `Read-only code graph${g.builtAtCommit ? ' @ ' + g.builtAtCommit.slice(0, 7) : ''}${g.communityCount != null ? ' · ' + g.communityCount + ' communities' : ''}`;
            badge.hidden = false;
          } else {
            badge.hidden = true;
          }
        } catch (_) {
          badge.hidden = true;
        }
      }

      function renderWikiTree() {
        const host = byId('wiki-tree-list');
        if (!host) return;
        if (!state.wikiUnlocked) {
          emptyBox(host, 'Wiki locked', 'Unlock this private session to browse vault pages.');
          return;
        }
        const needle = (state.wikiSearch || '').trim().toLowerCase();
        const pages = (state.wikiPages || []).filter(p => !needle || p.toLowerCase().includes(needle));
        if (!pages.length) {
          emptyBox(host, state.wikiPages.length ? 'No matching pages' : 'Vault empty', state.wikiPages.length ? 'Try a different filter.' : 'Click Rebuild Wiki to compile pages.');
          return;
        }
        const groups = new Map([['root', []], ['overview', []], ['entities', []], ['concepts', []], ['sources', []], ['notes', []]]);
        pages.forEach(p => {
          const seg = p.includes('/') ? p.split('/')[0] : 'root';
          if (!groups.has(seg)) groups.set(seg, []);
          groups.get(seg).push(p);
        });
        const nodes = [];
        groups.forEach((list, grp) => {
          if (!list.length) return;
          const det = el('details', null, 'wiki-group');
          det.open = true;
          const sum = el('summary', null, 'wiki-group-sum');
          sum.append(el('span', grp === 'root' ? 'Vault Root' : grp), el('span', String(list.length), 'side-count'));
          const body = el('div', null, 'mem-ns-children');
          list.sort().forEach(p => {
            const label = grp === 'root' ? p : p.slice(grp.length + 1);
            const btn = el('button', null, 'side-item' + (state.wikiSelectedPath === p ? ' active' : ''));
            btn.type = 'button';
            btn.title = p;
            btn.append(el('span', label.replace(/\.md$/, ''), 'mono'));
            btn.addEventListener('click', () => openWikiPage(p));
            body.append(btn);
          });
          det.append(sum, body);
          nodes.push(det);
        });
        host.replaceChildren(...nodes);
      }

      async function loadWikiTree() {
        try {
          const data = await api('wiki/tree');
          state.wikiEnabled = data.enabled !== false;
          state.wikiUnlocked = data.unlocked !== false;
          state.wikiPages = Array.isArray(data.pages) ? data.pages : [];
          renderWikiTree();
          return data;
        } catch (err) {
          if (err.status === 403) {
            state.wikiUnlocked = false;
            state.wikiPages = [];
            renderWikiTree();
          }
          return null;
        }
      }

      async function loadWikiGraph() {
        try {
          const data = await api('wiki/graph');
          state.wikiUnlocked = data.unlocked !== false;
          state.wikiGraph = data;
          return data;
        } catch (err) {
          if (err.status === 403) {
            state.wikiUnlocked = false;
            state.wikiGraph = { nodes: [], edges: [], communityCount: 0, insights: null };
          }
          return null;
        }
      }

      function renderWikiLintPanel() {
        const panel = byId('wiki-lint-panel');
        if (!panel) return;
        if (!state.wikiLintOpen || !state.wikiLint) { panel.hidden = true; return; }
        const r = state.wikiLint;
        const head = el('div', null, 'wiki-lint-head');
        const titleRow = el('div'); titleRow.style.display = 'flex'; titleRow.style.alignItems = 'center'; titleRow.style.gap = '8px';
        titleRow.append(el('h3', 'Lint Diagnostics'), stInline(r.isHealthy ? 'healthy' : 'warn', r.isHealthy ? 'ok' : 'warn'), el('span', `${fmtNum(r.totalPages || 0)} pages`, 'muted num'));
        const closeBtn = el('button', 'Hide', 'btn capsule sm'); closeBtn.type = 'button';
        closeBtn.addEventListener('click', () => { state.wikiLintOpen = false; renderWikiLintPanel(); });
        head.append(titleRow, closeBtn);

        const buckets = [
          ['Broken Links', r.brokenLinks || []],
          ['Orphan Pages', r.orphanPages || []],
          ['Duplicate Titles', r.duplicateTitles || []],
          ['Missing Frontmatter', r.missingFrontmatter || []],
          ['Stale Claims', r.staleClaims || []],
          ['Contradictions', r.contradictions || []],
        ];
        const grid = el('div', null, 'wiki-lint-grid');
        buckets.forEach(([label, issues]) => {
          const b = el('div', null, 'wiki-lint-bucket');
          const h = el('h4'); h.append(el('span', label), el('span', String(issues.length), 'num ' + (issues.length ? 'warn' : 'muted')));
          b.append(h);
          if (!issues.length) {
            b.append(el('span', 'Clean', 'dim'));
          } else {
            issues.slice(0, 8).forEach(iss => {
              const row = el('div', null, 'wiki-lint-issue');
              const pgBtn = el('button', iss.page || 'page', 'mem-link mono'); pgBtn.type = 'button';
              pgBtn.addEventListener('click', () => openWikiPage(iss.page));
              row.append(pgBtn, el('span', iss.detail || ''));
              b.append(row);
            });
            if (issues.length > 8) b.append(el('span', `+${issues.length - 8} more`, 'dim'));
          }
          grid.append(b);
        });
        panel.replaceChildren(head, grid);
        panel.hidden = false;
      }

      async function loadWikiLint(openPanel = true) {
        try {
          const data = await api('wiki/lint');
          state.wikiLint = data;
          if (openPanel) state.wikiLintOpen = true;
          renderWikiLintPanel();
        } catch (err) {
          if (err.status === 403) openUnlockDrawer({ reason: 'Unlock this session to lint the wiki vault.', onUnlocked: () => loadWikiLint(true) });
          else toast(err.message || 'Lint failed', true);
        }
      }

      async function rebuildWiki() {
        const btn = byId('wiki-rebuild-btn');
        if (btn) btn.disabled = true;
        try {
          const r = await api('wiki/rebuild', { method: 'POST' });
          toast(`Rebuilt ${fmtNum(r.pagesWritten)} wiki pages (${fmtNum(r.humanNotesPreserved)} notes preserved)`);
          await Promise.allSettled([loadWikiTree(), loadWikiGraph(), loadGraphifySummary()]);
          if (state.memView === 'wiki') {
            const next = state.wikiSelectedPath && state.wikiPages.includes(state.wikiSelectedPath) ? state.wikiSelectedPath : (state.wikiPages.find(p => p === 'index.md') || state.wikiPages[0]);
            if (next) openWikiPage(next);
          } else if (state.memView === 'graph' && state.memGraphSource === 'wiki') {
            renderMemoryGraph();
          }
        } catch (err) {
          if (err.status === 403) openUnlockDrawer({ reason: 'Unlock this session to rebuild the LLM Wiki vault.', onUnlocked: rebuildWiki });
          else toast(err.message || 'Rebuild failed', true);
        } finally {
          if (btn) btn.disabled = false;
        }
      }

      function renderWikiInspector(pagePath, md, pageData = null) {
        const insp = byId('mem-inspector');
        if (!insp) return;
        const { meta, body } = parseFrontmatter(md || '');
        const title = pageData?.title || meta.title || pagePath.split('/').pop().replace(/\.md$/, '');
        const parts = [];
        if (state.wikiHistory.length) {
          const prevPath = state.wikiHistory[state.wikiHistory.length - 1];
          const bBar = el('div', null, 'ob-back-bar');
          const bBtn = el('button', `← Back to ${prevPath.split('/').pop().replace(/\.md$/, '')}`, 'btn ghost sm nav-back-btn');
          bBtn.type = 'button';
          bBtn.addEventListener('click', () => {
            const p = state.wikiHistory.pop();
            if (p) openWikiPage(p, true);
          });
          bBar.append(bBtn);
          parts.push(bBar);
        }
        parts.push(el('div', title, 'insp-name'), el('div', pagePath, 'wiki-page-path'));
        const pills = el('div', null, 'mem-pills');
        const pType = pageData?.type || meta.type;
        if (pType) pills.append(el('span', String(pType), 'mem-pill'));
        if (meta.status) pills.append(stInline(String(meta.status)));
        if (pills.childNodes.length) parts.push(pills);

        const tags = Array.isArray(meta.tags) ? meta.tags : (meta.tags ? [String(meta.tags)] : []);
        if (tags.length) {
          const tw = el('div', null, 'mem-pills');
          tags.forEach(t => tw.append(el('span', '#' + t, 'mem-pill')));
          parts.push(tw);
        }

        const outLinks = (Array.isArray(pageData?.wikilinks) && pageData.wikilinks.length) ? pageData.wikilinks : extractWikilinks(body);
        if (outLinks.length) {
          parts.push(el('div', `Links (${outLinks.length})`, 'mem-facet-lbl'));
          const lw = el('div', null, 'hop-list');
          outLinks.slice(0, 18).forEach(t => {
            const resolved = resolveWikiTarget(t) || (String(t).endsWith('.md') ? t : null);
            const chip = el('button', String(t).replace(/\.md$/, ''), 'hop-chip' + (resolved ? '' : ' unresolved')); chip.type = 'button';
            chip.title = resolved ? `Open ${resolved}` : `Unresolved link: ${t}`;
            chip.addEventListener('click', () => {
              if (resolved) openWikiPage(resolved);
              else toast(`Unresolved wikilink: ${t}`, true);
            });
            lw.append(chip);
          });
          parts.push(lw);
        }

        const srvBacklinks = Array.isArray(pageData?.backlinks) ? pageData.backlinks : null;
        if (srvBacklinks && srvBacklinks.length) {
          parts.push(el('div', `Backlinks (${srvBacklinks.length})`, 'mem-facet-lbl'));
          const bw = el('div', null, 'hop-list');
          srvBacklinks.slice(0, 20).forEach(bp => {
            const chip = el('button', bp.split('/').pop().replace(/\.md$/, ''), 'hop-chip'); chip.type = 'button';
            chip.title = bp;
            chip.addEventListener('click', () => openWikiPage(bp));
            bw.append(chip);
          });
          parts.push(bw);
        } else {
          const wg = state.wikiGraph;
          if (wg?.nodes?.length && wg?.edges?.length) {
            const thisNode = wg.nodes.find(n => n.path === pagePath);
            if (thisNode) {
              const backIds = wg.edges.filter(e => e.target === thisNode.id).map(e => e.source);
              const backs = [...new Set(backIds)].map(id => wg.nodes.find(n => n.id === id)).filter(Boolean);
              if (backs.length) {
                parts.push(el('div', `Backlinks (${backs.length})`, 'mem-facet-lbl'));
                const bw = el('div', null, 'hop-list');
                backs.slice(0, 16).forEach(bn => {
                  const chip = el('button', bn.title || bn.path, 'hop-chip'); chip.type = 'button';
                  chip.addEventListener('click', () => openWikiPage(bn.path));
                  bw.append(chip);
                });
                parts.push(bw);
              }
            }
          }
        }

        const relMems = Array.isArray(pageData?.relatedMemoryIDs) ? pageData.relatedMemoryIDs : [];
        if (relMems.length) {
          parts.push(el('div', `Related Memories (${relMems.length})`, 'mem-facet-lbl'));
          const mw = el('div', null, 'hop-list');
          relMems.slice(0, 12).forEach(mid => {
            const chip = el('button', String(mid).slice(0, 12), 'mem-ev-chip'); chip.type = 'button';
            chip.title = `Open memory ${mid}`;
            chip.addEventListener('click', () => {
              state.memView = 'graph';
              state.memGraphSource = 'memory';
              state.memGraphFocus = mid;
              state.memSelectedId = mid;
              pushNav('Wiki', () => openWikiPage(pagePath, true));
              renderMemory();
            });
            mw.append(chip);
          });
          parts.push(mw);
        }

        const foot = el('div', null, 'insp-foot');
        const graphBtn = el('button', 'Show in Graph', 'btn sm'); graphBtn.type = 'button';
        graphBtn.addEventListener('click', () => {
          if (sheetState?.kind === 'mem-reader') closeSheet(true);
          state.memView = 'graph';
          state.memGraphSource = 'wiki';
          const n = state.wikiGraph?.nodes?.find(x => x.path === pagePath);
          if (n) state.memSelectedId = n.id;
          renderMemory();
        });
        const openBtn = el('button', 'Open Page', 'btn sm'); openBtn.type = 'button';
        openBtn.addEventListener('click', () => {
          if (sheetState?.kind === 'mem-reader') closeSheet(true);
          openWikiPage(pagePath);
        });
        const cpBtn = el('button', 'Copy Path', 'btn sm'); cpBtn.type = 'button';
        cpBtn.addEventListener('click', () => copyText(pagePath, 'Copied path'));
        foot.append(openBtn, graphBtn, cpBtn);
        parts.push(foot);
        insp.replaceChildren(...parts);
      }

      async function loadWikiInspector(pagePath) {
        try {
          const d = await api('wiki/page?path=' + encodeURIComponent(pagePath));
          renderWikiInspector(d.path || pagePath, d.markdown || '', d);
        } catch (err) {
          const insp = byId('mem-inspector');
          if (insp) emptyBox(insp, 'Page unavailable', err.message || 'Could not load page.');
        }
      }

      function renderWikiPageCard(pagePath, markdown) {
        const card = byId('wiki-page-card');
        if (!card) return;
        const { meta, body } = parseFrontmatter(markdown || '');
        const title = meta.title || pagePath.split('/').pop().replace(/\.md$/, '');
        const head = el('div', null, 'wiki-page-head');
        const left = el('div');
        left.append(el('h2', title, 'wiki-page-title'), el('div', pagePath, 'wiki-page-path'));
        const right = el('div'); right.style.display = 'flex'; right.style.gap = '6px'; right.style.flexWrap = 'wrap';
        const graphBtn = el('button', 'Show in Graph', 'btn capsule sm'); graphBtn.type = 'button';
        graphBtn.addEventListener('click', () => {
          state.memView = 'graph';
          state.memGraphSource = 'wiki';
          const n = state.wikiGraph?.nodes?.find(x => x.path === pagePath);
          if (n) state.memSelectedId = n.id;
          renderMemory();
        });
        const lintBtn = el('button', 'Lint', 'btn capsule sm'); lintBtn.type = 'button';
        lintBtn.addEventListener('click', () => loadWikiLint(true));
        const cpBtn = el('button', 'Copy', 'btn capsule sm'); cpBtn.type = 'button';
        cpBtn.addEventListener('click', () => copyText(markdown || '', 'Copied Markdown'));
        right.append(graphBtn, lintBtn, cpBtn);
        head.append(left, right);

        const wikiBanner = obsSubtitleBanner(
          'Wiki:',
          'Browse compiled Markdown pages, inspect frontmatter and backlinks, and jump straight to the Wiki Graph.'
        );
        const parts = [wikiBanner, head];
        const metaEntries = Object.entries(meta).filter(([k]) => k !== 'title');
        if (metaEntries.length) {
          const mCard = el('div', null, 'wiki-meta-card');
          metaEntries.forEach(([k, v]) => {
            const it = el('div', null, 'wiki-meta-item');
            it.append(el('span', k, 'wiki-meta-k'), el('span', Array.isArray(v) ? v.join(', ') : String(v), 'wiki-meta-v'));
            mCard.append(it);
          });
          parts.push(mCard);
        }
        parts.push(renderMarkdownSafe(body, {
          onWikilink: (target, resolved) => {
            if (resolved) openWikiPage(resolved);
            else toast(`Unresolved wikilink: ${target}`, true);
          },
        }));
        card.replaceChildren(...parts);
      }

      async function openWikiPage(pagePath, isBack = false) {
        if (!pagePath) return;
        if (!isBack && state.wikiSelectedPath && state.wikiSelectedPath !== pagePath) {
          state.wikiHistory.push(state.wikiSelectedPath);
          if (state.wikiHistory.length > 20) state.wikiHistory.shift();
          pushNav('Wiki', () => {
            const p = state.wikiHistory.pop();
            if (p) openWikiPage(p, true);
          });
        }
        state.wikiSelectedPath = pagePath;
        state.obsSidebarSrc = 'wiki';
        syncObsSidebar();
        renderWikiTree();
        if (state.memView !== 'wiki') {
          state.memView = 'wiki';
          byId('mem-view-mode')?.querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.view === 'wiki'));
          byId('mem-list-wrap').hidden = true;
          byId('mem-graph-wrap').hidden = true;
          const ww = byId('wiki-view-wrap'); if (ww) ww.hidden = false;
          const tw = byId('mem-telemetry-wrap'); if (tw) tw.hidden = true;
          const tlw = byId('mem-timeline-wrap'); if (tlw) tlw.hidden = true;
          stopMemSim();
        }
        const card = byId('wiki-page-card');
        if (card) emptyBox(card, 'Loading page…', pagePath);
        try {
          const data = await api('wiki/page?path=' + encodeURIComponent(pagePath));
          state.wikiPageData = data;
          renderWikiPageCard(data.path || pagePath, data.markdown || '');
          renderWikiInspector(data.path || pagePath, data.markdown || '', data);
        } catch (err) {
          if (err.status === 403) {
            if (card) emptyBox(card, 'Wiki locked', 'Unlock this session to read vault pages.');
            openUnlockDrawer({ reason: 'Unlock this session to read wiki pages.', onUnlocked: () => openWikiPage(pagePath) });
          } else if (card) {
            emptyBox(card, 'Page not found', err.message || pagePath);
          }
        }
      }

      async function renderMemory(opts = {}) {
        const seq = ++state.memoryRenderSeq;
        const soft = Boolean(opts.softRefresh);
        await ensureMemoryProviders();
        if (seq !== state.memoryRenderSeq) return;
        mountListbox(byId('mem-sort-lb'), [
          { value: 'recent', label: 'Recent' },
          { value: 'used', label: 'Most Used' },
          { value: 'namespace', label: 'Namespace' },
        ], state.memSort, v => { state.memSort = v; state.memOffset = 0; renderMemory(); }, 'Sort');

        byId('mem-view-mode').querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.view === state.memView));
        byId('mem-filter').querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.state === state.memState));
        byId('mem-list-wrap').hidden = state.memView !== 'list';
        byId('mem-graph-wrap').hidden = state.memView !== 'graph';
        const wikiWrap = byId('wiki-view-wrap');
        if (wikiWrap) wikiWrap.hidden = state.memView !== 'wiki';
        const telWrap = byId('mem-telemetry-wrap');
        if (telWrap) telWrap.hidden = state.memView !== 'telemetry';
        const dreamsWrap = byId('mem-dreams-wrap');
        if (dreamsWrap) dreamsWrap.hidden = state.memView !== 'dreams';
        const tlWrap = byId('mem-timeline-wrap');
        if (tlWrap) tlWrap.hidden = state.memView !== 'timeline';
        const okfWrap = byId('mem-okf-wrap');
        if (okfWrap) okfWrap.hidden = state.memView !== 'okf';
        const wiWrap = byId('mem-work-items-wrap');
        if (wiWrap) wiWrap.hidden = state.memView !== 'work-items';
        if (state.memView !== 'graph') stopMemSim();
        // Right Inspector Hygiene: clear/rebind inspector on every subtab switch so stale content never lingers
        if (sheetState?.kind === 'mem-reader') closeSheet(true);
        if (!soft && ['telemetry', 'dreams', 'timeline', 'okf', 'work-items', 'wiki'].includes(state.memView)) {
          bindMemInspectorEmpty(state.memView);
        }
        syncObsSidebar();
        if (state.space === 'memory') syncHashRoute(true);

        if (state.memView === 'work-items') {
          try {
            await loadWorkItems();
            if (state.wiMode === 'dag') await loadWorkItemDAG(state.wiSelected?.key?.canonical_task_ref);
          } catch (err) {
            if (err?.status === 401 || err?.status === 403 || err?.locked === true) clearWorkItemState();
            if (wiWrap) emptyBox(wiWrap, 'Work items unavailable', err?.message || 'Error');
            return;
          }
          if (seq !== state.memoryRenderSeq) return;
          renderWorkItems();
          return;
        }

        if (state.memView === 'wiki') {
          state.obsSidebarSrc = 'wiki';
          syncObsSidebar();
          await Promise.allSettled([loadWikiTree(), loadWikiGraph(), loadGraphifySummary()]);
          if (seq !== state.memoryRenderSeq) return;
          if (!state.wikiUnlocked) {
            const card = byId('wiki-page-card');
            if (card) emptyBox(card, 'Wiki locked', 'Unlock this private session to inspect the local LLM Wiki vault.');
            const lockBar = byId('mem-lock-bar');
            const ub = el('button', 'Unlock', 'btn capsule prominent sm'); ub.type = 'button'; ub.addEventListener('click', openUnlockDrawer);
            lockBar.replaceChildren(el('span', 'Private session is locked. Unlock to view Wiki pages and lint diagnostics.'), ub);
            lockBar.hidden = false;
            return;
          }
          renderWikiLintPanel();
          const target = (state.wikiSelectedPath && state.wikiPages.includes(state.wikiSelectedPath))
            ? state.wikiSelectedPath
            : (state.wikiPages.find(p => p === 'index.md') || state.wikiPages[0]);
          if (target) await openWikiPage(target);
          else {
            const card = byId('wiki-page-card');
            if (card) emptyBox(card, 'No wiki pages yet', 'Click Rebuild Wiki in the sidebar to compile your DuckLake & semantic vault.');
          }
          return;
        }

        if (state.memView === 'graph' && state.memGraphSource === 'wiki') {
          const hasExisting = memSim.nodes.length > 0;
          state.memGraphLoading = !soft && !hasExisting;
          if (!soft && !hasExisting) { memSim.nodes = []; memSim.edges = []; drawMemCanvas(); }
          await Promise.allSettled([loadWikiTree(), loadWikiGraph(), loadGraphifySummary()]);
          if (seq !== state.memoryRenderSeq) return;
          state.memGraphLoading = false;
          byId('mem-count').textContent = `${fmtNum(state.wikiGraph?.nodes?.length || 0)} wiki nodes`;
          renderMemoryGraph({ preservePositions: soft || hasExisting });
          const selNode = state.wikiGraph?.nodes?.find(n => n.id === state.memSelectedId) || state.wikiGraph?.nodes?.[0];
          if (!soft && selNode?.path) loadWikiInspector(selNode.path);
          return;
        }

        const list = byId('mem-list');
        const memCountEl = byId('mem-count');
        if (memCountEl && /wiki nodes/i.test(memCountEl.textContent || '')) memCountEl.textContent = '';
        const activeMemHost = () => {
          if (state.memView === 'telemetry') return telWrap;
          if (state.memView === 'dreams') return dreamsWrap;
          if (state.memView === 'timeline') return tlWrap;
          if (state.memView === 'okf') return okfWrap;
          return list;
        };
        const showMemError = (title, msg) => {
          state.memGraphLoading = false;
          if (state.memView === 'graph') {
            const note = byId('mem-graph-note');
            if (note) note.textContent = `${title}: ${msg}`;
            memSim.nodes = []; memSim.edges = [];
            drawMemCanvas();
            return;
          }
          emptyBox(activeMemHost(), title, msg, () => renderMemory());
        };
        if (!soft && state.memView === 'list') renderSkeletonCards(list, 4);
        if (!soft && state.memView === 'telemetry' && telWrap && !state.memTelemetry) renderSkeletonCards(telWrap, 4);
        if (!soft && state.memView === 'dreams' && dreamsWrap && !state.memTelemetry) renderSkeletonCards(dreamsWrap, 3);
        if (!soft && state.memView === 'timeline' && tlWrap && !state.memItems.length) renderSkeletonCards(tlWrap, 4);
        if (!soft && state.memView === 'graph') {
          state.memGraphLoading = true;
          memSim.nodes = []; memSim.edges = [];
          drawMemCanvas();
        }

        const fQs = new URLSearchParams();
        if (state.memCol) fQs.set('collection', state.memCol);
        const qQs = new URLSearchParams({
          q: state.memSearch, state: state.memState, sort: state.memSort,
          limit: String(state.memLimit), offset: String(state.memOffset),
        });
        if (state.memCol) qQs.set('collection', state.memCol);
        if (state.memNs) qQs.set('namespace', state.memNs);
        if (state.memTag) qQs.set('tag', state.memTag);
        if (state.memKind) qQs.set('record_kind', state.memKind);

        try {
          // Decoupled non-blocking sidebar facets hydration (never blocks graph/list/reader!)
          const facetKey = state.memCol || '__all__';
          const cachedFacet = !soft ? state.memFacetsCache.get(facetKey) : null;
          const facetFresh = Boolean(cachedFacet && (Date.now() - cachedFacet.ts) < 15000);
          if (facetFresh) {
            state.memFacets = cachedFacet.data;
            renderMemoryFacets();
          } else {
            api(memWithProvider('memory/facets?' + fQs)).then(d => {
              state.memFacetsCache.set(facetKey, { ts: Date.now(), data: d });
              if (seq === state.memoryRenderSeq) {
                state.memFacets = d;
                renderMemoryFacets();
              }
            }).catch(() => {});
          }

          const calls = [api(memWithProvider('memory?' + qQs)), api(memWithProvider('memory/status'))];
          const needTelemetry = state.memView === 'telemetry' || state.memView === 'timeline' || state.memView === 'dreams';
          const telIdx = needTelemetry ? calls.length : -1;
          if (needTelemetry) calls.push(api(memWithProvider('memory/telemetry')));

          const needGraph = state.memView === 'graph';
          let graphIdx = -1;
          if (needGraph) {
            const gQs = new URLSearchParams({
              q: state.memSearch,
              limit: '220',
              shared_tags: state.memEdgeTypes.shared_tag ? '1' : '0',
              clusters: state.memEdgeTypes.clusters ? '1' : '0',
            });
            if (state.memCol) gQs.set('collection', state.memCol);
            if (state.memNs) gQs.set('namespace', state.memNs);
            if (state.memGraphFocus) {
              gQs.set('focus', state.memGraphFocus);
              gQs.set('ego_hops', String(state.memEgoHops || 1));
            }
            graphIdx = calls.length;
            calls.push(api(memWithProvider('memory/graph?' + gQs)));
          }

          const results = await Promise.allSettled(calls);
          const pRes = results[0], sRes = results[1];
          const tRes = telIdx >= 0 ? results[telIdx] : null;
          const gRes = graphIdx >= 0 ? results[graphIdx] : null;
          if (seq !== state.memoryRenderSeq) return;
          if (sRes && sRes.status === 'fulfilled' && sRes.value) {
            state.memSupportsLinkAndRetract = sRes.value.supportsLinkAndRetract !== false;
            state.memDefaultOpen = sRes.value.defaultOpen === true;
            if (sRes.value.unlock_hint) state.unlockHint = sRes.value.unlock_hint;
          }
          if (pRes.status === 'rejected') {
            const e = pRes.reason;
            if (e?.status === 404 || e?.status === 400) showMemError('Memory store not configured', 'Attach a MemoryStoreProvider in your daemon config to browse context entries.');
            else showMemError('Memory unavailable', e?.message || 'Error');
            return;
          }
          const raw = pRes.value;
          const items = Array.isArray(raw) ? raw : (raw.items || []);
          state.memItems = items;
          state.memTotal = Array.isArray(raw) ? items.length : (raw.total ?? items.length);
          state.memHasMore = Array.isArray(raw) ? false : Boolean(raw.hasMore);
          state.memUnlocked = Array.isArray(raw) ? true : (raw.unlocked !== false);
          state.memLockedCols = Array.isArray(raw) ? [] : (raw.lockedCollections || []);
          const tErr = tRes && tRes.status === 'rejected' ? tRes.reason : null;
          if (tRes && tRes.status === 'fulfilled') state.memTelemetry = tRes.value;
          renderMemoryFacets();
          ensureMemStream();

          const lockBar = byId('mem-lock-bar');
          if (!state.memUnlocked && state.memLockedCols.length) {
            const ub = el('button', 'Unlock', 'btn capsule prominent sm'); ub.type = 'button'; ub.addEventListener('click', openUnlockDrawer);
            lockBar.replaceChildren(el('span', `Locked private collections: ${state.memLockedCols.join(', ')}`), ub);
            lockBar.hidden = false;
          } else if (state.memUnlocked && (state.memUnlockedViaToken || state.memDefaultOpen)) {
            const lb = el('button', 'Lock', 'btn capsule sm'); lb.type = 'button'; lb.addEventListener('click', lockMemory);
            lockBar.replaceChildren(el('span', state.memDefaultOpen ? 'Private collections open by default on this host.' : 'Private collections unlocked for this session.'), lb);
            lockBar.hidden = false;
          } else {
            lockBar.hidden = true;
          }

          if (memCountEl) memCountEl.textContent = `${fmtNum(state.memTotal)} entr${state.memTotal === 1 ? 'y' : 'ies'}`;

          if (state.memView === 'telemetry') {
            renderMemoryTelemetry(tErr);
            return;
          }
          if (state.memView === 'dreams') {
            renderMemoryDreams(tErr);
            return;
          }
          if (state.memView === 'okf') {
            renderMemoryOKF();
            return;
          }
          if (state.memView === 'timeline') {
            renderMemoryTimeline();
            return;
          }
          if (state.memView === 'graph') {
            state.memGraphLoading = false;
            if (gRes && gRes.status === 'fulfilled') {
              state.memGraph = gRes.value;
            } else if (gRes && gRes.status === 'rejected') {
              throw gRes.reason;
            }
            byId('mem-edge-filters').querySelectorAll('button[data-edge]').forEach(btn => {
              btn.classList.toggle('active', state.memEdgeTypes[btn.dataset.edge] !== false);
            });
            renderMemoryGraph({ preservePositions: soft });
            if (!soft) loadMemoryDetail(state.memSelectedId || items[0]?.id, items[0]?.collection);
            return;
          }

          if (!items.length) { emptyBox(list, 'No matching entries', 'Try clearing filters or adding a new memory.'); byId('mem-pager').hidden = true; loadMemoryDetail(null); return; }
          list.replaceChildren(...items.map(m => {
            const card = el('article', null, 'mem-card' + (state.memSelectedId === m.id ? ' sel' : ''));
            const head = el('div', null, 'mem-head');
            head.append(el('span', cleanDisplayTitle(m.title, m.collection || 'Memory'), 'mem-title'), el('span', memNsLabel(m.namespace, m.collection, m.display_namespace), 'dim mono'));
            card.append(head, el('p', m.content, 'mem-snippet'));
            const meta = el('div', null, 'mem-meta-row');
            if (m.collection) meta.append(el('span', m.collection, 'mem-pill'));
            if (m.record_kind) meta.append(el('span', m.record_kind));
            (m.tags || []).slice(0, 3).forEach(t => meta.append(el('span', '#' + t, 'mono')));
            if (m.evidence_ref) meta.append(el('span', 'evidence'));
            if (m.archived) meta.append(stInline('archived'));
            card.append(meta);
            const actions = el('div', null, 'mem-card-actions');
            const editBtn = el('button', 'Edit', 'btn capsule sm'); editBtn.type = 'button';
            editBtn.addEventListener('click', e => { e.stopPropagation(); openMemoryEditDrawer(m); });
            const graphBtn = el('button', 'Show in Graph', 'btn capsule sm'); graphBtn.type = 'button';
            graphBtn.addEventListener('click', e => { e.stopPropagation(); state.memView = 'graph'; state.memGraphFocus = m.id; state.memSelectedId = m.id; renderMemory(); });
            actions.append(editBtn, graphBtn);
            if (state.memSupportsLinkAndRetract !== false) {
              const archBtn = el('button', m.archived ? 'Restore' : 'Archive', 'btn capsule sm'); archBtn.type = 'button';
              archBtn.addEventListener('click', async e => {
                e.stopPropagation();
                try {
                  await api('memory/revise', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ id: m.id, revision: m.revision, collection: m.collection, archive: !m.archived }) });
                  toast(m.archived ? 'Restored' : 'Archived'); renderMemory();
                } catch (err) { toast(err.message, true); }
              });
              actions.append(archBtn);
            }
            card.append(actions);
            card.addEventListener('click', () => {
              state.memSelectedId = m.id;
              list.querySelectorAll('.mem-card').forEach(c => c.classList.toggle('sel', c === card));
              loadMemoryDetail(m.id, m.collection);
              if (isCompact()) openSheet('Memory Reader', byId('mem-inspector'), { borrow: true, restoreFocus: card, kind: 'mem-reader' });
            });
            return card;
          }));

          const pager = byId('mem-pager');
          const showPager = state.memOffset > 0 || state.memHasMore;
          pager.hidden = !showPager;
          if (showPager) {
            const start = state.memOffset + 1;
            const end = state.memOffset + items.length;
            byId('mem-page-info').textContent = `${start}-${end} of ${fmtNum(state.memTotal)}`;
            byId('mem-prev').disabled = state.memOffset === 0;
            byId('mem-next').disabled = !state.memHasMore;
          }
          if (!state.memSelectedId || !items.some(x => x.id === state.memSelectedId)) {
            state.memSelectedId = items[0].id;
            list.querySelector('.mem-card')?.classList.add('sel');
          }
          loadMemoryDetail(state.memSelectedId, items.find(x => x.id === state.memSelectedId)?.collection);
        } catch (err) {
          if (seq === state.memoryRenderSeq) showMemError('Memory unavailable', err?.message || 'Error');
        }
      }

      byId('mem-search').addEventListener('input', e => {
        state.memSearch = e.target.value; state.memOffset = 0;
        byId('mem-search-clear').hidden = !state.memSearch;
        syncMemFilterBadge();
        clearTimeout(memTimer); memTimer = setTimeout(renderMemory, 180);
      });
      byId('mem-search-clear').addEventListener('click', () => { state.memSearch = ''; byId('mem-search').value = ''; state.memOffset = 0; renderMemory(); });
      byId('mem-clear-filters').addEventListener('click', () => {
        state.memCol = ''; state.memNs = ''; state.memTag = ''; state.memKind = ''; state.memSearch = ''; state.memGraphFocus = null; state.memOffset = 0;
        byId('mem-search').value = ''; renderMemory();
      });
      byId('mem-view-mode').querySelectorAll('button').forEach(b => b.addEventListener('click', () => {
        state.memView = b.dataset.view;
        state.memGraphFocus = null;
        if (b.dataset.view === 'wiki') state.obsSidebarSrc = 'wiki';
        else if (['list', 'telemetry', 'timeline', 'dreams', 'okf', 'work-items'].includes(b.dataset.view)) state.obsSidebarSrc = 'memory';
        renderMemory();
      }));
      byId('obs-source-mode')?.querySelectorAll('button[data-src]').forEach(b => b.addEventListener('click', () => {
        state.obsSidebarSrc = b.dataset.src;
        syncObsSidebar();
        if (state.obsSidebarSrc === 'wiki') { loadWikiTree(); loadGraphifySummary(); }
      }));
      byId('mg-source-toggle')?.querySelectorAll('button[data-gsrc]').forEach(b => b.addEventListener('click', () => {
        state.memGraphSource = b.dataset.gsrc;
        state.obsSidebarSrc = b.dataset.gsrc === 'wiki' ? 'wiki' : 'memory';
        state.memGraphFocus = null;
        state.memSelectedId = null;
        state.memGraphLoading = true;
        memSim.lastShownLabels.clear();
        memSim.labelWidthCache.clear();
        memSim.nodes = [];
        memSim.edges = [];
        syncMemGraphControls();
        drawMemCanvas();
        renderMemory();
      }));
      async function renderCommunitiesOverlay() {
        const ov = byId('mem-communities-overlay');
        if (!ov) return;
        ov.hidden = !state.memCommOpen;
        if (!state.memCommOpen) return;
        const head = el('div', null, 'mem-comm-head');
        const closeBtn = el('button', 'Close', 'btn capsule sm'); closeBtn.type = 'button';
        closeBtn.addEventListener('click', () => { state.memCommOpen = false; syncMemGraphControls(); ov.hidden = true; });
        head.append(el('h3', 'GraphRAG Communities', 'side-title'), closeBtn);
        if (!state.memCommunities) {
          ov.replaceChildren(head, el('div', 'Loading community reports…', 'muted'));
          try {
            const qs = state.memCol ? '?collection=' + encodeURIComponent(state.memCol) : '';
            const res = await api('memory/communities' + qs);
            state.memCommunities = Array.isArray(res?.communities) ? res.communities : [];
          } catch (_) {
            state.memCommunities = [];
          }
        }
        const serverComms = state.memCommunities || [];
        let cards = [];
        let noteText = '';
        if (serverComms.length) {
          noteText = `${serverComms.length} persisted CommunityReport clusters`;
          cards = serverComms.map(c => {
            const card = el('div', null, 'mem-comm-card');
            const meta = el('div', null, 'mem-comm-meta');
            meta.append(el('span', `L${c.level ?? 0} · ${c.collection}`), el('span', `${c.memberCount ?? 0} members`));
            card.append(meta, el('div', cleanDisplayTitle(c.title, c.communityID), 'mem-comm-title'));
            if (c.summary) card.append(el('div', c.summary, 'mem-comm-summary'));
            if (c.topEntities?.length) {
              const tags = el('div', null, 'mem-pills');
              c.topEntities.slice(0, 4).forEach(t => tags.append(el('span', t, 'mem-pill')));
              card.append(tags);
            }
            return card;
          });
        } else {
          const clusters = new Map();
          (state.memGraph?.nodes || []).forEach(n => {
            const key = n.cluster || n.namespace || n.collection || 'general';
            if (!clusters.has(key)) clusters.set(key, []);
            clusters.get(key).push(n);
          });
          noteText = 'No CommunityReport points yet (run --build-communities). Showing live graph clusters.';
          cards = [...clusters.entries()].sort((a, b) => b[1].length - a[1].length).slice(0, 16).map(([key, nodes]) => {
            const card = el('button', null, 'mem-comm-card'); card.type = 'button';
            const meta = el('div', null, 'mem-comm-meta');
            meta.append(el('span', 'live cluster'), el('span', `${nodes.length} nodes`));
            card.append(meta, el('div', cleanDisplayTitle(key, 'Cluster'), 'mem-comm-title'));
            card.append(el('div', nodes.slice(0, 3).map(n => cleanDisplayTitle(n.label || n.title || n.id)).join(' · '), 'mem-comm-summary'));
            card.addEventListener('click', () => {
              state.memCommOpen = false;
              state.memGraphMode = 'community';
              ov.hidden = true;
              syncMemGraphControls();
              drawMemCanvas();
            });
            return card;
          });
        }
        const grid = el('div', null, 'mem-comm-grid');
        grid.replaceChildren(...(cards.length ? cards : [el('div', 'No communities available yet.', 'muted')]));
        ov.replaceChildren(head, el('div', noteText, 'muted'), grid);
      }
      byId('mg-mode-toggle')?.querySelectorAll('button[data-gmode]').forEach(b => b.addEventListener('click', () => {
        state.memGraphMode = b.dataset.gmode;
        syncMemGraphControls();
        drawMemCanvas();
      }));
      byId('mg-rag-mode')?.querySelectorAll('button[data-rag]').forEach(b => b.addEventListener('click', () => {
        state.memRAGMode = b.dataset.rag;
        if (state.memRAGMode === 'global') {
          state.memGraphMode = 'community';
          state.memCommOpen = true;
          renderCommunitiesOverlay();
        } else {
          state.memCommOpen = false;
          const ov = byId('mem-communities-overlay'); if (ov) ov.hidden = true;
          if (state.memRAGMode === 'drift') state.memGraphMode = 'community';
          else if (state.memRAGMode === 'local') state.memGraphMode = 'type';
          drawMemCanvas();
        }
        syncMemGraphControls();
      }));
      byId('mg-comm-btn')?.addEventListener('click', () => {
        state.memCommOpen = !state.memCommOpen;
        syncMemGraphControls();
        renderCommunitiesOverlay();
      });
      byId('mg-more-btn')?.addEventListener('click', () => {
        const panel = byId('mg-secondary-controls');
        if (!panel) return;
        const open = panel.classList.toggle('open');
        byId('mg-more-btn')?.setAttribute('aria-expanded', String(open));
      });
      byId('wiki-search')?.addEventListener('input', e => { state.wikiSearch = e.target.value; renderWikiTree(); });
      byId('wiki-lint-btn')?.addEventListener('click', () => {
        if (state.memView !== 'wiki') { state.memView = 'wiki'; renderMemory().then(() => loadWikiLint(true)); }
        else loadWikiLint(true);
      });
      byId('wiki-rebuild-btn')?.addEventListener('click', rebuildWiki);
      byId('mem-filter').querySelectorAll('button').forEach(b => b.addEventListener('click', () => { state.memState = b.dataset.state; state.memOffset = 0; renderMemory(); }));
      byId('mem-new-btn').addEventListener('click', openMemoryCreateDrawer);
      byId('mem-prev').addEventListener('click', () => { state.memOffset = Math.max(0, state.memOffset - state.memLimit); renderMemory(); });
      byId('mem-next').addEventListener('click', () => { if (state.memHasMore) { state.memOffset += state.memLimit; renderMemory(); } });
      byId('mem-edge-filters').querySelectorAll('button[data-edge]').forEach(b => b.addEventListener('click', () => {
        const k = b.dataset.edge;
        state.memEdgeTypes[k] = !state.memEdgeTypes[k];
        b.classList.toggle('active', state.memEdgeTypes[k]);
        if (k === 'shared_tag') renderMemory(); else renderMemoryGraph();
      }));
      byId('mg-focus-btn')?.addEventListener('click', () => {
        if (state.memGraphFocus) state.memGraphFocus = null;
        else if (state.memSelectedId) state.memGraphFocus = state.memSelectedId;
        renderMemory();
      });
      byId('mg-ego-hops')?.querySelectorAll('button[data-hops]').forEach(b => b.addEventListener('click', () => {
        state.memEgoHops = Number(b.dataset.hops) === 2 ? 2 : 1;
        if (!state.memGraphFocus && state.memSelectedId) state.memGraphFocus = state.memSelectedId;
        syncMemGraphControls();
        renderMemory();
      }));
      byId('mg-back-all')?.addEventListener('click', () => {
        state.memGraphFocus = null;
        state.memCol = '';
        state.memNs = '';
        state.memTag = '';
        state.memKind = '';
        state.memSearch = '';
        state.memOffset = 0;
        state.memGraphZoom = 1;
        state.memGraphPan = { x: 0, y: 0 };
        state.memPhysicsPaused = false;
        state.memGraphModified = false;
        if (byId('mem-search')) byId('mem-search').value = '';
        if (byId('mem-search-clear')) byId('mem-search-clear').hidden = true;
        syncMemGraphControls();
        fitMemGraph();
        renderMemory();
      });
      byId('mg-reset')?.addEventListener('click', () => {
        state.memGraphFocus = null;
        state.memSelectedId = null;
        state.memCol = '';
        state.memNs = '';
        state.memTag = '';
        state.memKind = '';
        state.memSearch = '';
        state.memOffset = 0;
        state.memGraphZoom = 1;
        state.memGraphPan = { x: 0, y: 0 };
        state.memPhysicsPaused = false;
        if (byId('mem-search')) byId('mem-search').value = '';
        if (byId('mem-search-clear')) byId('mem-search-clear').hidden = true;
        memSim.nodes.forEach(n => { n.fx = null; n.fy = null; });
        state.memGraphModified = false;
        syncMemGraphControls();
        fitMemGraph();
        renderMemory();
      });
      byId('mg-physics-toggle')?.addEventListener('click', () => {
        state.memPhysicsPaused = !state.memPhysicsPaused;
        syncMemGraphControls();
        if (!state.memPhysicsPaused) wakeMemSim(0.45);
        else stopMemSim();
      });
      byId('mg-in').addEventListener('click', () => {
        const cx = memSim.width / 2, cy = memSim.height / 2;
        const w = memScreenToWorld(cx, cy);
        state.memGraphZoom = Math.min(3.2, state.memGraphZoom * 1.18);
        state.memGraphPan = { x: cx - w.x * state.memGraphZoom, y: cy - w.y * state.memGraphZoom };
        state.memGraphModified = true;
        applyMemGraphTransform();
      });
      byId('mg-out').addEventListener('click', () => {
        const cx = memSim.width / 2, cy = memSim.height / 2;
        const w = memScreenToWorld(cx, cy);
        state.memGraphZoom = Math.max(0.22, state.memGraphZoom / 1.18);
        state.memGraphPan = { x: cx - w.x * state.memGraphZoom, y: cy - w.y * state.memGraphZoom };
        state.memGraphModified = true;
        applyMemGraphTransform();
      });
      byId('mg-fit').addEventListener('click', fitMemGraph);

      // Settings mobile horizontal scrollable pill bar
      const SET_SECTIONS = [
        ['tenants', 'Tenants'],
        ['access', 'Access & MCP'],
        ['private-session', 'Private Session'],
        ['connectors', 'Plugins'],
        ['secrets', 'Secrets'],
        ['vars', 'Variables'],
        ['xcom', 'XCom'],
        ['maint', 'Health'],
        ['appearance', 'App'],
      ];
      function renderSettingsPills() {
        const host = byId('set-nav-pills');
        if (!host) return;
        host.replaceChildren(...SET_SECTIONS.map(([sec, lbl]) => {
          const b = el('button', lbl, 'cap-btn' + (state.setSec === sec ? ' active' : ''));
          b.type = 'button';
          b.setAttribute('role', 'tab');
          b.setAttribute('aria-selected', String(state.setSec === sec));
          b.addEventListener('click', () => { state.setSec = sec; renderSettings(); });
          return b;
        }));
      }

      // Secrets reveal countdown timer
      function ensureSecretRevealTimer() {
        if (state.secTickId) return;
        state.secTickId = setInterval(() => {
          const now = Date.now();
          let changed = false;
          for (const [k, rec] of state.secRevealed.entries()) {
            if (rec.expiresAt <= now) { state.secRevealed.delete(k); changed = true; }
          }
          if (!state.secRevealed.size) { clearInterval(state.secTickId); state.secTickId = null; }
          if (state.space === 'settings' && state.setSec === 'secrets' && (changed || state.secRevealed.size)) {
            renderSecretsListOnly();
          }
        }, 1000);
      }
      async function revealSecretValue(s, copyAfter = false) {
        const sk = s.namespace + ':' + s.name;
        const existing = state.secRevealed.get(sk);
        if (existing && !copyAfter) {
          state.secRevealed.delete(sk);
          renderSecretsListOnly();
          return;
        }
        if (existing && copyAfter) {
          copyText(existing.value, 'Copied ' + s.name);
          return;
        }
        try {
          const res = await api('secrets/reveal', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ name: s.name, namespace: s.namespace }),
          });
          const val = res.value ?? '';
          if (copyAfter) {
            await copyText(val, 'Copied ' + s.name);
          } else {
            state.secRevealed.set(sk, { value: val, expiresAt: Date.now() + 30000 });
            ensureSecretRevealTimer();
            renderSecretsListOnly();
          }
        } catch (err) {
          if (err.status === 403) {
            openUnlockDrawer({
              reason: 'Unlock this session to reveal Keychain secrets.',
              onUnlocked: () => revealSecretValue(s, copyAfter),
            });
          } else {
            toast(err.message || 'Reveal failed', true);
          }
        }
      }
      function renderSecretsListOnly() {
        const body = byId('set-body');
        if (!body || state.setSec !== 'secrets') return;
        const needle = (state.secSearch || '').trim().toLowerCase();
        const filtered = (state.secrets || []).filter(s => {
          if (state.secNamespace && s.namespace !== state.secNamespace) return false;
          if (!needle) return true;
          return (s.name + ' ' + s.namespace + ' ' + (s.source || '')).toLowerCase().includes(needle);
        });
        const buildValCell = s => {
          const sk = s.namespace + ':' + s.name;
          const rev = state.secRevealed.get(sk);
          const wrap = el('div', null, 'secret-val-wrap');
          if (rev) {
            const leftSec = Math.max(0, Math.ceil((rev.expiresAt - Date.now()) / 1000));
            const plain = el('span', rev.value, 'secret-plain');
            plain.title = rev.value;
            wrap.append(plain, el('span', leftSec + 's', 'secret-cd'));
          } else {
            wrap.append(el('span', '••••••••••••', 'secret-mask'));
          }
          const eye = el('button', rev ? 'Hide' : 'Reveal', 'btn ghost sm'); eye.type = 'button';
          eye.setAttribute('aria-label', (rev ? 'Hide ' : 'Reveal ') + s.name);
          eye.addEventListener('click', () => revealSecretValue(s, false));
          const cp = el('button', 'Copy', 'btn ghost sm'); cp.type = 'button';
          cp.setAttribute('aria-label', 'Copy ' + s.name);
          cp.addEventListener('click', () => revealSecretValue(s, true));
          wrap.append(eye, cp);
          return wrap;
        };
        const buildSecActions = s => {
          const sk = s.namespace + ':' + s.name;
          const wrap = el('div', null, 'toolbar');
          const ed = el('button', 'Edit', 'btn capsule sm'); ed.type = 'button';
          ed.addEventListener('click', () => openSecretDrawer(s.name, s.namespace, true));
          wrap.append(ed);
          if (state.secConfirmKey === sk) {
            const yes = el('button', 'Confirm', 'btn danger sm'); yes.type = 'button';
            yes.addEventListener('click', async () => {
              try {
                await api('secrets/delete', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: s.name, namespace: s.namespace }) });
                state.secRevealed.delete(sk);
                state.secConfirmKey = null;
                renderSettings();
                toast('Deleted ' + s.name);
              } catch (e) { toast(e.message, true); }
            });
            const no = el('button', 'Cancel', 'btn sm'); no.type = 'button'; no.addEventListener('click', () => { state.secConfirmKey = null; renderSecretsListOnly(); });
            wrap.append(yes, no);
          } else {
            const del = el('button', 'Delete', 'btn danger sm'); del.type = 'button'; del.addEventListener('click', () => { state.secConfirmKey = sk; renderSecretsListOnly(); }); wrap.append(del);
          }
          return wrap;
        };

        const filterBar = el('div', null, 'toolbar');
        filterBar.style.padding = '12px 14px';
        filterBar.style.borderBottom = '1px solid var(--line)';
        const nsHost = el('div');
        const allNs = [...new Set([...(state.secretNamespaces || []), ...(state.secrets || []).map(x => x.namespace)])].filter(Boolean).sort();
        mountListbox(nsHost, [{ value: '', label: 'All namespaces' }, ...allNs.map(n => ({ value: n, label: n }))], state.secNamespace, v => { state.secNamespace = v; renderSecretsListOnly(); }, 'NS');
        const sIn = el('input', null, 'side-search');
        sIn.type = 'search';
        sIn.placeholder = 'Filter secrets…';
        sIn.style.width = '220px';
        sIn.value = state.secSearch;
        sIn.addEventListener('input', e => {
          state.secSearch = e.target.value;
          const pos = e.target.selectionStart;
          renderSecretsListOnly();
          const again = body.querySelector('input[type="search"]');
          if (again) { again.focus(); try { again.setSelectionRange(pos, pos); } catch (_) {} }
        });
        filterBar.append(nsHost, sIn);

        if (isMobile()) {
          body.classList.add('card-mode');
          const cards = el('div', null, 'kv-cards');
          filtered.forEach(s => {
            const c = el('div', null, 'kv-card');
            c.append(el('div', s.name, 'kv-card-title'));
            const m = el('div', null, 'kv-card-meta');
            m.append(el('span', `${s.namespace} · ${s.source || 'Keychain'}`), buildValCell(s));
            const ac = buildSecActions(s); ac.className = 'kv-card-actions';
            c.append(m, ac); cards.append(c);
          });
          body.replaceChildren(filterBar, filtered.length ? cards : el('div', 'No matching secrets.', 'empty-state'));
          return;
        }
        body.classList.remove('card-mode');
        const tbl = el('table', null, 'dt');
        const hr = tbl.createTHead().insertRow(); ['Name', 'Namespace', 'Value', 'Action'].forEach(h => hr.append(el('th', h)));
        const tb = tbl.createTBody();
        filtered.forEach(s => {
          const tr = tb.insertRow();
          const tdV = tr.insertCell(); tdV.append(buildValCell(s));
          const tdA = tr.insertCell(); tdA.append(buildSecActions(s));
          tr.replaceChildren(el('td', s.name, 'mono'), el('td', s.namespace, 'muted'), tdV, tdA);
        });
        body.replaceChildren(filterBar, filtered.length ? tbl : el('div', 'No matching secrets.', 'empty-state'));
      }

      // 6. SETTINGS (monotonic opsRenderSeq guard + Promise.allSettled + mobile pills & cards + Access/MCP + Secrets + Appearance & App)
      async function renderSettings() {
        const seq = ++state.opsRenderSeq;
        byId('set-nav').querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.sec === state.setSec));
        renderSettingsPills();
        if (state.space === 'settings') syncHashRoute(true);
        const body = byId('set-body'), acts = byId('set-actions');
        acts.replaceChildren();
        body.classList.remove('card-mode');

        if (state.setSec === 'appearance') {
          byId('set-heading').textContent = 'Appearance & App';
          const stack = el('div', null, 'pwa-stack');

          const themeCard = el('section', null, 'pwa-card');
          themeCard.append(el('h3', 'Theme'), el('p', 'Choose how Arisoo adapts to your device appearance.', 'muted'));
          const seg = el('div', null, 'seg-theme');
          seg.setAttribute('role', 'group');
          seg.setAttribute('aria-label', 'Color theme');
          [['auto', 'System'], ['light', 'Light'], ['dark', 'Dark']].forEach(([m, lbl]) => {
            const b = el('button', lbl, 'cap-btn' + (state.themeMode === m ? ' active' : ''));
            b.type = 'button';
            b.setAttribute('aria-pressed', String(state.themeMode === m));
            b.addEventListener('click', () => setThemeMode(m));
            seg.append(b);
          });
          themeCard.append(seg);

          const pwaCard = el('section', null, 'pwa-card');
          pwaCard.append(el('h3', 'App & Offline Cache'));
          const rows = el('div');
          const modeLabel = isStandalone() ? 'Standalone App' : 'Browser Tab';
          [['Display mode', modeLabel], ['Service Worker', state.swStatus], ['Connection', navigator.onLine ? 'Online' : 'Offline']].forEach(([k, v]) => {
            const r = el('div', null, 'pwa-row');
            r.append(el('span', k, 'muted'), el('span', v, 'mono'));
            rows.append(r);
          });
          pwaCard.append(rows);

          const pwaActions = el('div', null, 'pwa-actions');
          if (state.installPrompt && !isStandalone()) {
            const inst = el('button', 'Install App', 'btn capsule prominent sm'); inst.type = 'button';
            inst.addEventListener('click', triggerInstallPrompt);
            pwaActions.append(inst);
          } else if (!isStandalone() && isIOS()) {
            pwaCard.append(el('p', 'On iOS Safari, tap Share then Add to Home Screen.', 'muted'));
          }
          const chk = el('button', 'Check for Updates', 'btn capsule sm'); chk.type = 'button';
          chk.addEventListener('click', async () => {
            if (!state.swReg) { toast('Service Worker unavailable', true); return; }
            chk.disabled = true;
            try { await state.swReg.update(); toast('Checked for updates'); }
            catch (e) { toast(e.message, true); }
            finally { chk.disabled = false; }
          });
          const clr = el('button', 'Clear Offline Cache', 'btn capsule sm'); clr.type = 'button';
          clr.addEventListener('click', () => { purgeRuntimeCache(); toast('Offline API cache cleared'); });
          pwaActions.append(chk, clr);
          pwaCard.append(pwaActions);

          stack.append(themeCard, pwaCard);
          body.classList.add('card-mode');
          body.replaceChildren(stack);
          return;
        }

        emptyBox(body, 'Loading…', 'Fetching live configuration.');

        if (state.setSec === 'tenants') {
          byId('set-heading').textContent = 'Tenants & Sources';
          const [tR, sR] = await Promise.allSettled([api('tenants'), api('sources')]);
          if (seq !== state.opsRenderSeq) return;
          const t = tR.status === 'fulfilled' ? tR.value : [];
          const s = sR.status === 'fulfilled' ? sR.value : [];
          if (isMobile()) {
            body.classList.add('card-mode');
            const cards = el('div', null, 'kv-cards');
            t.forEach(id => {
              const c = el('div', null, 'kv-card');
              const h = el('div', null, 'kv-card-head');
              h.append(el('span', id, 'kv-card-title'), stInline(id === 'shared' ? 'ok' : 'active'));
              const m = el('div', null, 'kv-card-meta');
              m.append(el('span', id === 'shared' ? 'ducklake / lake' : 'ducklake / lake_' + id, 'mono'), el('span', id === 'shared' ? 'Read-only shared' : 'Isolated R/W'));
              c.append(h, m); cards.append(c);
            });
            s.forEach(src => {
              const c = el('div', null, 'kv-card');
              const h = el('div', null, 'kv-card-head');
              h.append(el('span', src.name, 'kv-card-title'), stInline('ok'));
              const m = el('div', null, 'kv-card-meta');
              m.append(el('span', src.kind, 'mono'), el('span', src.readOnly ? 'Read-only federated' : 'Read/write'));
              c.append(h, m); cards.append(c);
            });
            body.replaceChildren(cards.childNodes.length ? cards : el('div', 'No tenants or sources configured.', 'empty-state'));
            return;
          }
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
        } else if (state.setSec === 'access') {
          byId('set-heading').textContent = 'Access & MCP';
          try {
            const profiles = await api('mcp/profiles');
            if (seq !== state.opsRenderSeq) return;
            state.mcpProfiles = Array.isArray(profiles) ? profiles : (profiles.profiles || []);
          } catch (e) {
            if (seq === state.opsRenderSeq) emptyBox(body, 'MCP profiles unavailable', e.message || 'Configure [mcp.profiles.*] in arisoo.toml.');
            return;
          }
          if (!state.mcpProfiles.length) {
            emptyBox(body, 'No MCP profiles configured', 'Add [mcp.profiles.<name>] blocks in arisoo.toml to grant scoped agent access.');
            return;
          }
          const grid = el('div', null, 'mcp-grid');
          state.mcpProfiles.forEach(p => {
            const card = el('div', null, 'mcp-card');
            const head = el('div', null, 'mcp-head');
            head.append(el('span', p.name || 'profile', 'kv-card-title'));
            const modeStr = String(p.mode || 'readonly');
            const isAuthor = modeStr.toLowerCase().includes('author') || modeStr.toLowerCase().includes('write');
            head.append(el('span', modeStr, 'mcp-badge' + (isAuthor ? ' author' : '')));
            card.append(head);
            if (p.description) card.append(el('div', p.description, 'muted'));
            const kv = el('div', null, 'kv-rows');
            [
              ['Tenant', p.tenant || 'shared'],
              ['Shared write', p.allow_shared_write ? 'Allowed' : 'No'],
              ['Catalogs', (p.allowed_catalogs || []).join(', ') || 'Default'],
            ].forEach(([k, v]) => {
              const r = el('div', null, 'kv-row');
              r.append(el('span', k, 'kv-k'), el('span', v, 'kv-v mono'));
              kv.append(r);
            });
            card.append(kv);
            const chipRow = (label, arr) => {
              if (!arr || !arr.length) return;
              const wrap = el('div'); wrap.style.display = 'flex'; wrap.style.flexDirection = 'column'; wrap.style.gap = '4px';
              wrap.append(el('span', label, 'kv-k'));
              const chips = el('div', null, 'mcp-chips');
              arr.slice(0, 12).forEach(v => chips.append(el('span', v, 'mcp-chip')));
              if (arr.length > 12) chips.append(el('span', `+${arr.length - 12}`, 'mcp-chip'));
              wrap.append(chips);
              card.append(wrap);
            };
            chipRow('Allowed schemas', p.allowed_schemas);
            chipRow('Denied schemas', p.denied_schemas);
            chipRow('Allowed tables', p.allowed_tables);
            chipRow('Denied tables', p.denied_tables);
            chipRow('Tools', (p.resolved_tools && p.resolved_tools.length) ? p.resolved_tools : p.allowed_tools);

            const cmdText = `arisoo plugin install --profile ${p.name || 'default'}`;
            const cmdRow = el('div', null, 'mcp-cmd');
            cmdRow.append(el('code', cmdText));
            const cp = el('button', 'Copy', 'btn capsule sm'); cp.type = 'button';
            cp.addEventListener('click', () => copyText(cmdText, 'Copied install command'));
            cmdRow.append(cp);
            card.append(cmdRow);
            grid.append(card);
          });
          body.classList.add('card-mode');
          body.replaceChildren(grid);
        } else if (state.setSec === 'private-session') {
          byId('set-heading').textContent = 'Private Session';
          const [psR, stR] = await Promise.allSettled([
            api('settings/private-session'),
            api('memory/status'),
          ]);
          if (seq !== state.opsRenderSeq) return;
          const memSt = stR.status === 'fulfilled' ? stR.value : {};
          const ps = psR.status === 'fulfilled' ? psR.value : null;
          const privCols = (ps?.private_collections || memSt.privateCollections || []).slice();
          const keptCols = new Set(ps?.kept_open_collections || memSt.keptOpenCollections || []);
          const lockedCols = ps ? (ps.locked_collections || []) : (memSt.lockedCollections || []);
          const keepEnabled = Boolean(ps ? ps.keep_open_enabled : memSt.keepOpenEnabled);
          const isUnlocked = ps ? true : Boolean(memSt.unlocked);
          const statusLabel = isUnlocked
            ? (ps?.unlock_method ? `Unlocked (${ps.unlock_method})` : 'Unlocked')
            : (keptCols.size ? `Partially Unlocked (${keptCols.size} kept open)` : 'Locked');

          const stack = el('div', null, 'pwa-stack');
          const statusCard = el('section', null, 'pwa-card');
          statusCard.append(el('h3', 'Session Status'));
          const kv = el('div', null, 'kv-rows');
          [
            ['State', statusLabel],
            ['Private collections', privCols.join(', ') || 'None configured'],
            ['Currently locked', lockedCols.join(', ') || 'None'],
            ['Kept open', Array.from(keptCols).join(', ') || 'None'],
          ].forEach(([k, v]) => {
            const r = el('div', null, 'pwa-row');
            r.append(el('span', k, 'muted'), el('span', v, 'mono'));
            kv.append(r);
          });
          statusCard.append(kv);

          const quickActs = el('div', null, 'pwa-actions');
          const unlockNowBtn = el('button', 'Unlock now', 'btn capsule prominent sm'); unlockNowBtn.type = 'button';
          unlockNowBtn.addEventListener('click', () => openUnlockDrawer({
            reason: 'Enter your unlock token to unlock private collections in this browser.',
            onUnlocked: renderSettings,
          }));
          const lockNowBtn = el('button', 'Lock now', 'btn capsule danger sm'); lockNowBtn.type = 'button';
          lockNowBtn.addEventListener('click', async () => {
            try {
              stopMemStream();
              await api('memory/lock', { method: 'POST' });
              state.memUnlocked = false;
              state.memUnlockedViaToken = false;
              purgeRuntimeCache();
              toast('Private session locked');
              renderSettings();
            } catch (e) { toast(e.message, true); }
          });
          quickActs.append(unlockNowBtn, lockNowBtn);
          statusCard.append(quickActs);

          const formCard = el('section', null, 'pwa-card');
          formCard.append(
            el('h3', 'Keep Open Policy'),
            el('p', 'Selected private collections stay open across restarts until you click Lock now.', 'muted')
          );
          const f = el('form'); f.style.display = 'flex'; f.style.flexDirection = 'column'; f.style.gap = '10px';
          const toggleRow = el('label');
          toggleRow.style.display = 'flex'; toggleRow.style.alignItems = 'center'; toggleRow.style.gap = '8px';
          const keepCb = el('input'); keepCb.type = 'checkbox'; keepCb.checked = keepEnabled;
          toggleRow.append(keepCb, el('span', 'Keep unlocked collections open until manually locked'));
          f.append(toggleRow);

          const colChecks = [];
          if (privCols.length) {
            const box = el('div'); box.style.display = 'flex'; box.style.flexDirection = 'column'; box.style.gap = '6px';
            box.append(el('span', 'Collections to keep open', 'kv-k'));
            privCols.forEach(c => {
              const row = el('label');
              row.style.display = 'flex'; row.style.alignItems = 'center'; row.style.gap = '8px';
              const cb = el('input'); cb.type = 'checkbox'; cb.value = c; cb.checked = keptCols.has(c);
              row.append(cb, el('span', c, 'mono'));
              box.append(row);
              colChecks.push(cb);
            });
            f.append(box);
          }

          let tokInput = null;
          if (!ps) {
            const tL = el('label', 'Unlock token (required while locked)', 'field');
            tokInput = el('input', null, 'input mono');
            tokInput.type = 'password';
            tokInput.placeholder = 'Paste unlock token…';
            tokInput.setAttribute('autocomplete', 'current-password');
            tL.append(tokInput);
            f.append(tL);
          }
          const errBox = el('div', '', 'mem-unlock-err'); errBox.hidden = true;
          const saveBtn = el('button', 'Save Private Session Settings', 'btn prominent sm'); saveBtn.type = 'submit';
          f.append(errBox, saveBtn);
          f.addEventListener('submit', async e => {
            e.preventDefault(); saveBtn.disabled = true; errBox.hidden = true;
            try {
              const selected = colChecks.filter(c => c.checked).map(c => c.value);
              const payload = {
                keep_open_enabled: keepCb.checked,
                kept_open_collections: selected,
                remember: true,
              };
              if (tokInput && tokInput.value.trim()) payload.token = tokInput.value.trim();
              await api('settings/private-session', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify(payload),
              });
              toast('Private session settings saved');
              renderSettings();
            } catch (err) {
              errBox.textContent = err.message || 'Failed to save settings';
              errBox.hidden = false;
            } finally { saveBtn.disabled = false; }
          });
          formCard.append(f);

          stack.append(statusCard, formCard);
          body.classList.add('card-mode');
          body.replaceChildren(stack);
        } else if (state.setSec === 'connectors') {
          byId('set-heading').textContent = 'Plugins & Connectors';
          const renderPluginsAndConnectors = () => {
            const stack = el('div');
            stack.style.display = 'flex';
            stack.style.flexDirection = 'column';
            stack.style.gap = '6px';

            // Section 1: Official Plugins
            stack.append(el('h3', 'Official Plugins', 'plugin-section-title'));
            const pGrid = el('div', null, 'plugin-grid');
            const pluginList = state.plugins.length ? state.plugins : [
              { id: 'openbot', name: 'OpenBot', description: 'Official read-only workspace for OpenBot agents, routines, schedules, and prompts.', category: 'agents', icon: 'bot', pinned: true, defaultPinned: true, available: false, readOnly: true, mode: 'unconfigured', badgeCount: 0, instanceCount: 0, capabilities: ['agents', 'routines', 'prompts', 'schedules'] },
            ];
            pluginList.forEach(p => {
              const card = el('div', null, 'plugin-card');
              const head = el('div', null, 'plugin-card-head');
              const ident = el('div', null, 'plugin-card-ident');
              const tile = el('div', null, 'plugin-icon-tile');
              tile.append(createPluginIconSVG(p.icon));
              const titles = el('div');
              const tRow = el('div'); tRow.style.display = 'flex'; tRow.style.alignItems = 'center'; tRow.style.gap = '6px'; tRow.style.flexWrap = 'wrap';
              tRow.append(el('span', p.name, 'plugin-card-title'));
              if (p.defaultPinned) tRow.append(el('span', 'Official', 'plugin-tag official'));
              if (p.readOnly !== false) tRow.append(el('span', 'Read-only', 'plugin-tag'));
              titles.append(tRow, el('div', `${p.category || 'plugin'} · ${p.mode || 'unavailable'}${p.instanceCount ? ` · ${p.instanceCount} instance${p.instanceCount === 1 ? '' : 's'}` : ''}`, 'dim mono'));
              ident.append(tile, titles);
              head.append(ident, stInline(p.available ? 'ready' : (p.mode === 'locked' ? 'locked' : 'standby'), p.available ? 'ok' : 'warn'));
              card.append(head, el('p', p.description || '', 'plugin-card-desc'));

              const foot = el('div', null, 'plugin-card-foot');
              const pinBtn = el('button', null, 'plugin-pin-btn');
              pinBtn.type = 'button';
              pinBtn.setAttribute('role', 'switch');
              pinBtn.setAttribute('aria-checked', String(Boolean(p.pinned)));
              const sw = el('span', null, 'ui-switch'); sw.append(el('span', null, 'ui-switch-thumb'));
              pinBtn.append(sw, el('span', 'Pin to Rail'));
              pinBtn.addEventListener('click', async () => {
                pinBtn.disabled = true;
                try {
                  await togglePluginPin(p.id, !p.pinned);
                  renderPluginsAndConnectors();
                } catch (err) {
                  toast(err.message || 'Failed to update pin', true);
                } finally { pinBtn.disabled = false; }
              });

              const openBtn = el('button', 'Open Workspace →', 'btn capsule prominent sm');
              openBtn.type = 'button';
              openBtn.addEventListener('click', () => openPluginWorkspace(p.id));
              foot.append(pinBtn, openBtn);
              card.append(foot);
              pGrid.append(card);
            });
            stack.append(pGrid);

            // Section 2: Compact Configured Connector Instances (no cramped inline routine boxes)
            stack.append(el('h3', 'Configured Connectors', 'plugin-section-title'));
            if (!state.connectors.length) {
              const emptyWrap = el('div'); emptyWrap.style.padding = '8px 14px 16px';
              emptyBox(emptyWrap, 'No connectors configured', 'Add [connectors.<id>] entries in arisoo.toml (e.g. openbot) to connect agent runtimes.');
              stack.append(emptyWrap);
            } else {
              const grid = el('div', null, 'conn-grid');
              state.connectors.forEach(c => {
                const card = el('div', null, 'conn-card');
                const head = el('div', null, 'conn-head');
                const titleGrp = el('div'); titleGrp.style.display = 'flex'; titleGrp.style.alignItems = 'center'; titleGrp.style.gap = '8px';
                titleGrp.append(el('span', c.displayName || c.id, 'kv-card-title'), stInline(c.available ? 'available' : 'unavailable', c.available ? 'ok' : 'warn'));
                const isAllowlisted = !c.readOnly && c.allowMutations && (c.allowedAgentIDs || []).length > 0;
                const policy = el('span', isAllowlisted ? 'Admin allowlisted' : 'Read-only', 'conn-policy' + (isAllowlisted ? ' admin' : ''));
                head.append(titleGrp, policy);
                card.append(head);

                const kv = el('div', null, 'kv-rows');
                const rows = [
                  ['ID', c.id],
                  ['Kind', c.kind || '-'],
                  ['Mode', c.mode || '-'],
                  ['Checked', c.checkedAt ? relTime(c.checkedAt) : '-'],
                ];
                if (c.allowedAgentIDs?.length) rows.push(['Allowed agents', c.allowedAgentIDs.join(', ')]);
                rows.forEach(([k, v]) => {
                  const r = el('div', null, 'kv-row');
                  r.append(el('span', k, 'kv-k'), el('span', v, 'kv-v mono'));
                  kv.append(r);
                });
                card.append(kv);
                if (c.detail) card.append(el('div', c.detail, 'muted'));

                if ((c.kind || '').toLowerCase() === 'openbot' || String(c.id || '').toLowerCase().startsWith('openbot')) {
                  const btnRow = el('div', null, 'toolbar');
                  const openInst = el('button', 'Open in OpenBot →', 'btn capsule sm');
                  openInst.type = 'button';
                  openInst.addEventListener('click', () => {
                    state.obSelectedInstance = c.id;
                    openPluginWorkspace('openbot');
                  });
                  btnRow.append(openInst);
                  card.append(btnRow);
                }
                grid.append(card);
              });
              stack.append(grid);
            }

            body.classList.add('card-mode');
            body.replaceChildren(stack);
          };
          const [pRes, cRes] = await Promise.allSettled([api('plugins'), api('connectors')]);
          if (seq !== state.opsRenderSeq) return;
          if (pRes.status === 'fulfilled' && Array.isArray(pRes.value)) {
            state.plugins = pRes.value;
            state.pluginsLoaded = true;
            renderRailPlugins();
          }
          if (cRes.status === 'fulfilled') {
            state.connectors = Array.isArray(cRes.value) ? cRes.value : (cRes.value?.connectors || []);
            renderPluginsAndConnectors();
          } else if (cRes.reason?.status === 403) {
            state.connectors = [];
            renderPluginsAndConnectors();
            const lockNote = el('div', null, 'mem-lock-bar');
            lockNote.style.margin = '0 14px 14px';
            const ub = el('button', 'Unlock Session', 'btn capsule prominent sm'); ub.type = 'button';
            ub.addEventListener('click', () => openUnlockDrawer({ reason: 'Unlock this session to inspect configured connectors and pin plugins.', onUnlocked: renderSettings }));
            lockNote.append(el('span', 'Private access is required to inspect connector instances and edit pinned plugins.'), ub);
            body.prepend(lockNote);
          } else {
            emptyBox(body, 'Plugins & connectors unavailable', cRes.reason?.message || 'Error');
          }
        } else if (state.setSec === 'secrets') {
          byId('set-heading').textContent = 'Secrets (Keychain)';
          const add = el('button', '+ Add Secret', 'btn capsule prominent sm'); add.type = 'button'; add.addEventListener('click', () => openSecretDrawer('', '', false));
          acts.append(add);
          const [secR, nsR] = await Promise.allSettled([api('secrets'), api('secrets/namespaces')]);
          if (seq !== state.opsRenderSeq) return;
          if (nsR.status === 'fulfilled' && nsR.value) {
            const nsPayload = nsR.value;
            const nsList = Array.isArray(nsPayload) ? nsPayload : (nsPayload.namespaces || []);
            if (Array.isArray(nsList) && nsList.length) state.secretNamespaces = nsList;
            if (!Array.isArray(nsPayload) && nsPayload.unlock_hint) state.unlockHint = nsPayload.unlock_hint;
          }
          if (secR.status === 'rejected') { emptyBox(body, 'Secrets unavailable', secR.reason?.message || 'Unable to read Keychain metadata.'); return; }
          state.secrets = secR.value || [];
          renderSecretsListOnly();
        } else if (state.setSec === 'vars') {
          byId('set-heading').textContent = 'Variables';
          const add = el('button', '+ Add Variable', 'btn capsule prominent sm'); add.type = 'button'; add.addEventListener('click', () => openVarDrawer(null)); acts.append(add);
          try {
            const vars = await api('variables');
            if (seq !== state.opsRenderSeq) return;
            state.variables = vars;
            const buildVarActions = v => {
              const wrap = el('div', null, 'toolbar');
              const ed = el('button', 'Edit', 'btn capsule sm'); ed.type = 'button'; ed.addEventListener('click', () => openVarDrawer(v)); wrap.append(ed);
              if (state.varConfirmKey === v.key) {
                const yes = el('button', 'Confirm', 'btn danger sm'); yes.type = 'button';
                yes.addEventListener('click', async () => { try { await api('variables/delete', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ key: v.key }) }); state.varConfirmKey = null; renderSettings(); toast('Deleted ' + v.key); } catch (e) { toast(e.message, true); } });
                const no = el('button', 'Cancel', 'btn sm'); no.type = 'button'; no.addEventListener('click', () => { state.varConfirmKey = null; renderSettings(); });
                wrap.append(yes, no);
              } else {
                const del = el('button', 'Delete', 'btn danger sm'); del.type = 'button'; del.addEventListener('click', () => { state.varConfirmKey = v.key; renderSettings(); }); wrap.append(del);
              }
              return wrap;
            };
            if (isMobile()) {
              body.classList.add('card-mode');
              const cards = el('div', null, 'kv-cards');
              vars.forEach(v => {
                const c = el('div', null, 'kv-card');
                c.append(el('div', v.key, 'kv-card-title'));
                const m = el('div', null, 'kv-card-meta');
                m.append(el('span', v.value, 'mono'));
                if (v.description) m.append(el('span', v.description));
                const ac = buildVarActions(v); ac.className = 'kv-card-actions';
                c.append(m, ac); cards.append(c);
              });
              body.replaceChildren(vars.length ? cards : el('div', 'No variables stored.', 'empty-state'));
              return;
            }
            const tbl = el('table', null, 'dt');
            const hr = tbl.createTHead().insertRow(); ['Key', 'Value', 'Description', 'Action'].forEach(h => hr.append(el('th', h)));
            const tb = tbl.createTBody();
            vars.forEach(v => {
              const tr = tb.insertRow(); const tdA = tr.insertCell(); tdA.append(buildVarActions(v));
              tr.replaceChildren(el('td', v.key, 'mono'), el('td', v.value, 'mono'), el('td', v.description || '-', 'muted'), tdA);
            });
            body.replaceChildren(vars.length ? tbl : el('div', 'No variables stored.', 'empty-state'));
          } catch (e) { if (seq === state.opsRenderSeq) emptyBox(body, 'Variables unavailable', e.message); }
        } else if (state.setSec === 'xcom') {
          byId('set-heading').textContent = 'XCom Browser';
          const pushBtn = el('button', '+ Push XCom', 'btn capsule prominent sm'); pushBtn.type = 'button'; pushBtn.addEventListener('click', openXComDrawer); acts.append(pushBtn);
          try {
            const xcom = await api('xcom?limit=200');
            if (seq !== state.opsRenderSeq) return;
            state.xcom = xcom;
            const buildXComActions = x => {
              const xk = `${x.dagID}:${x.runID}:${x.taskID}:${x.key}`;
              const w = el('div', null, 'toolbar');
              if (state.xcomConfirmKey === xk) {
                const yes = el('button', 'Confirm', 'btn danger sm'); yes.type = 'button';
                yes.addEventListener('click', async () => { try { await api('xcom/delete', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ dagID: x.dagID, runID: x.runID, taskID: x.taskID, key: x.key }) }); state.xcomConfirmKey = null; renderSettings(); } catch (e) { toast(e.message, true); } });
                const no = el('button', 'Cancel', 'btn sm'); no.type = 'button'; no.addEventListener('click', () => { state.xcomConfirmKey = null; renderSettings(); });
                w.append(yes, no);
              } else {
                const del = el('button', 'Delete', 'btn danger sm'); del.type = 'button'; del.addEventListener('click', () => { state.xcomConfirmKey = xk; renderSettings(); }); w.append(del);
              }
              return w;
            };
            if (isMobile()) {
              body.classList.add('card-mode');
              const cards = el('div', null, 'kv-cards');
              xcom.forEach(x => {
                const c = el('div', null, 'kv-card');
                c.append(el('div', x.key, 'kv-card-title'));
                const m = el('div', null, 'kv-card-meta');
                m.append(el('span', `${x.dagID} · ${x.taskID}`, 'mono'), el('span', JSON.stringify(x.value), 'mono'));
                const ac = buildXComActions(x); ac.className = 'kv-card-actions';
                c.append(m, ac); cards.append(c);
              });
              body.replaceChildren(xcom.length ? cards : el('div', 'No XCom payloads yet.', 'empty-state'));
              return;
            }
            const tbl = el('table', null, 'dt');
            const hr = tbl.createTHead().insertRow(); ['DAG', 'Task', 'Key', 'Value', 'Action'].forEach(h => hr.append(el('th', h)));
            const tb = tbl.createTBody();
            xcom.forEach(x => {
              const tr = tb.insertRow(); const tdA = tr.insertCell(); tdA.append(buildXComActions(x));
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
          const [iR, hR, rR] = await Promise.allSettled([api('system'), api('health'), api('runs?limit=60')]);
          if (seq !== state.opsRenderSeq) return;
          if (iR.status === 'rejected' && hR.status === 'rejected') {
            emptyBox(body, 'System unavailable', iR.reason?.message || 'Error');
            return;
          }
          const info = iR.status === 'fulfilled' ? iR.value : {};
          const health = hR.status === 'fulfilled' ? hR.value : {};
          if (hR.status === 'fulfilled') state.health = health;
          const runs = rR.status === 'fulfilled' ? rR.value : [];
          const freeMB = info.availableMemoryMB ?? health.available_memory_mb ?? info.available_memory_mb;
          const modelsVal = info.modelsCount ?? health.models_count ?? info.models_count ?? state.models.length ?? '-';
          const jobsVal = info.jobsCount ?? health.jobs_count ?? info.jobs_count ?? state.jobs.length ?? '-';
          const grid = el('div', null, 'stat-grid');
          [
            ['Version', info.version || health.version || '-'],
            ['Models', String(modelsVal)],
            ['Jobs', String(jobsVal)],
            ['Memory Free', freeMB != null ? (Number(freeMB) >= 1024 ? (Number(freeMB) / 1024).toFixed(1) + ' GB' : fmtNum(freeMB) + ' MB') : '-'],
          ].forEach(([lbl, val]) => {
            const c = el('div', null, 'stat-card');
            c.append(el('div', val, 'stat-val'), el('div', lbl, 'stat-lbl'));
            grid.append(c);
          });
          const poolNames = Object.keys(info.pools || {}).sort();
          if (isMobile()) {
            body.classList.add('card-mode');
            const cards = el('div', null, 'kv-cards');
            poolNames.forEach(p => {
              const cap = Math.max(1, Number(info.pools[p]) || 1);
              const act = runs.filter(r => r.pool === p && r.status === 'running').length;
              const c = el('div', null, 'kv-card');
              const h = el('div', null, 'kv-card-head');
              h.append(el('span', p, 'kv-card-title'), el('span', `${act} / ${cap}`, 'num muted'));
              const m = el('div', null, 'meter'); m.style.width = '100%';
              const f = el('div', null, 'meter-fill'); f.style.width = Math.min(100, Math.round((act / cap) * 100)) + '%'; m.append(f);
              c.append(h, m); cards.append(c);
            });
            body.replaceChildren(grid, cards);
            return;
          }
          const tbl = el('table', null, 'dt');
          const hr = tbl.createTHead().insertRow(); ['Pool', 'Active', 'Utilization'].forEach(h => hr.append(el('th', h)));
          const tb = tbl.createTBody();
          poolNames.forEach(p => {
            const cap = Math.max(1, Number(info.pools[p]) || 1);
            const act = runs.filter(r => r.pool === p && r.status === 'running').length;
            const tr = tb.insertRow(); const m = el('div', null, 'meter'); const f = el('div', null, 'meter-fill'); f.style.width = Math.min(100, Math.round((act / cap) * 100)) + '%'; m.append(f);
            const tdM = tr.insertCell(); tdM.append(m); tr.replaceChildren(el('td', p, 'mono'), el('td', `${act} / ${cap}`, 'num muted'), tdM);
          });
          body.replaceChildren(grid, tbl);
        }
      }

      function openXComDrawer() {
        const f = el('form'); f.style.display = 'flex'; f.style.flexDirection = 'column'; f.style.gap = '12px';
        const dL = el('label', 'DAG ID', 'field'); const d = el('input', null, 'input mono'); d.required = true; dL.append(d);
        const rL = el('label', 'Run ID', 'field'); const r = el('input', null, 'input mono'); r.value = 'manual'; rL.append(r);
        const tL = el('label', 'Task ID', 'field'); const t = el('input', null, 'input mono'); t.required = true; tL.append(t);
        const kL = el('label', 'Key', 'field'); const k = el('input', null, 'input mono'); k.required = true; kL.append(k);
        const vL = el('label', 'Value (JSON or text)', 'field'); const v = el('textarea', null, 'input mono'); v.rows = 3; v.required = true; vL.append(v);
        const sub = el('button', 'Push XCom', 'btn prominent sm'); sub.type = 'submit';
        f.append(dL, rL, tL, kL, vL, sub);
        f.addEventListener('submit', async e => {
          e.preventDefault();
          let parsed = v.value;
          try { parsed = JSON.parse(v.value); } catch (_) {}
          try {
            await api('xcom', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ dagID: d.value.trim(), runID: r.value.trim() || 'manual', taskID: t.value.trim(), key: k.value.trim(), value: parsed }) });
            closeDrawer(); toast('Pushed XCom ' + k.value.trim()); renderSettings();
          } catch (err) { toast(err.message, true); }
        });
        openDrawer('Push XCom Payload', f);
      }

      function openSecretDrawer(presetName, presetNS, isEdit = false) {
        const list = state.secretNamespaces.length ? state.secretNamespaces : ['arisoo'];
        const chosen = presetNS && list.includes(presetNS) ? presetNS : (state.secNamespace || list[0]);
        const f = el('form'); f.style.display = 'flex'; f.style.flexDirection = 'column'; f.style.gap = '12px';
        const nL = el('label', 'Secret name', 'field'); const nm = el('input', null, 'input mono'); nm.required = true; nm.value = presetName; nm.readOnly = Boolean(isEdit && presetName); nL.append(nm);
        const nsL = el('div', null, 'field'); nsL.append(el('span', 'Namespace')); const nsH = el('div'); const lb = mountListbox(nsH, list.map(n => ({ value: n, label: n })), chosen, () => {}); nsL.append(nsH);
        const vL = el('label', isEdit ? 'New value' : 'Value', 'field'); const val = el('input', null, 'input mono'); val.type = 'password'; val.required = true; val.placeholder = isEdit ? 'Enter updated secret value…' : 'Enter secret value…'; vL.append(val);
        const errBox = el('div', '', 'mem-unlock-err'); errBox.hidden = true;
        const sub = el('button', 'Save to Keychain', 'btn prominent sm'); sub.type = 'submit';
        f.append(nL, nsL, vL, errBox, sub);
        f.addEventListener('submit', async e => {
          e.preventDefault(); sub.disabled = true; errBox.hidden = true;
          try {
            const ns = lb.getValue();
            await api('secrets', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: nm.value.trim(), value: val.value, namespace: ns }) });
            state.secRevealed.delete(ns + ':' + nm.value.trim());
            closeDrawer(); toast('Saved ' + nm.value.trim()); renderSettings();
          } catch (err) {
            errBox.textContent = err.message || 'Failed to save secret';
            errBox.hidden = false;
          } finally { sub.disabled = false; }
        });
        openDrawer(presetName ? (isEdit ? 'Edit ' : 'Rotate ') + presetName : 'Add Secret', f);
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

      byId('set-nav').querySelectorAll('button').forEach(b => b.addEventListener('click', () => {
        state.setSec = b.dataset.sec;
        if (isMobile() && sheetState?.kind === 'set-nav') closeSheet();
        renderSettings();
      }));

      // Official Plugin System & Full-Bleed OpenBot Plugin Workspace
      function createPluginIconSVG(icon) {
        const s = svgEl('svg', { viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', 'stroke-width': '1.7', 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true' });
        if (icon === 'server') {
          s.append(
            svgEl('rect', { x: '3', y: '4', width: '18', height: '6', rx: '2' }),
            svgEl('rect', { x: '3', y: '14', width: '18', height: '6', rx: '2' }),
            svgEl('circle', { cx: '7', cy: '7', r: '0.8' }),
            svgEl('circle', { cx: '7', cy: '17', r: '0.8' })
          );
        } else if (icon === 'graph') {
          s.append(
            svgEl('circle', { cx: '6', cy: '12', r: '2.4' }),
            svgEl('circle', { cx: '18', cy: '6', r: '2.4' }),
            svgEl('circle', { cx: '18', cy: '18', r: '2.4' }),
            svgEl('path', { d: 'M8.2 10.9l7.5-3.8M8.2 13.1l7.5 3.8' })
          );
        } else {
          s.append(
            svgEl('rect', { x: '4', y: '8', width: '16', height: '11', rx: '3' }),
            svgEl('path', { d: 'M12 4v4M9 13h.01M15 13h.01M9.5 16h5M2 13h2M20 13h2' })
          );
        }
        return s;
      }

      async function loadPlugins() {
        try {
          const list = await api('plugins');
          if (Array.isArray(list)) {
            state.plugins = list;
            state.pluginsLoaded = true;
            renderRailPlugins();
          }
        } catch (_) {}
      }

      function renderRailPlugins() {
        const host = byId('rail-plugins');
        const sep = byId('rail-plugins-sep');
        if (!host || !sep) return;
        const pinned = (state.plugins || []).filter(p => p.pinned);
        sep.hidden = pinned.length === 0;
        host.replaceChildren(...pinned.map(p => {
          const isPluginActive = (p.id === 'openbot' && state.space === 'plugin-openbot')
            || (p.id === 'host' && state.space === 'plugin-host');
          const btn = el('button', null, 'rail-btn rail-plugin-btn' + (isPluginActive ? ' active' : ''));
          btn.type = 'button';
          btn.dataset.pluginId = p.id;
          btn.title = p.name;
          btn.setAttribute('data-tip', p.name);
          btn.setAttribute('aria-label', p.name + ' plugin');
          btn.setAttribute('aria-pressed', String(isPluginActive));
          btn.append(createPluginIconSVG(p.icon));
          const dot = el('span', null, 'rail-plugin-status ' + (p.available ? 'ok' : (p.mode === 'locked' ? 'warn' : '')));
          dot.setAttribute('aria-hidden', 'true');
          btn.append(dot);
          btn.addEventListener('click', () => openPluginWorkspace(p.id));
          return btn;
        }));
      }

      async function togglePluginPin(id, pinned) {
        const res = await api('plugins/pin', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ id, pinned: Boolean(pinned) }),
        });
        state.plugins = state.plugins.map(p => p.id === id ? { ...p, pinned: Boolean(res.pinned) } : p);
        renderRailPlugins();
        toast(`${id} ${res.pinned ? 'pinned to rail' : 'unpinned'}`);
        return res;
      }

      function openPluginWorkspace(pluginId) {
        if (pluginId === 'graphify') {
          state.memView = 'graph';
          state.memGraphSource = 'wiki';
          switchSpace('memory');
          return;
        }
        if (pluginId === 'host') {
          switchSpace('plugin-host');
          return;
        }
        switchSpace('plugin-openbot');
      }

      function obFormatSchedule(rt) {
        const tzShort = tz => {
          const s = String(tz || '').trim();
          if (!s) return '';
          if (s.includes('Moscow')) return 'MSK';
          if (s.toUpperCase() === 'UTC') return 'UTC';
          if (s.length <= 5) return s.toUpperCase();
          return s.split('/').pop().replace(/_/g, ' ');
        };
        const tz = tzShort(rt?.timezone);
        const days = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
        const raw = rt?.schedule || rt?.triggers?.[0]?.scheduleJSON || '';
        if (!raw) return rt?.triggers?.length ? `${rt.triggers.length} trigger${rt.triggers.length === 1 ? '' : 's'}` : 'Manual';
        const fmtTime = (obj, fallbackTz) => {
          const t = obj.time || (obj.hour != null ? `${String(obj.hour).padStart(2, '0')}:${String(obj.minute ?? 0).padStart(2, '0')}` : '');
          const z = tzShort(obj.timezone) || fallbackTz;
          return t ? ` · ${t}${z ? ' ' + z : ''}` : '';
        };
        if (typeof raw === 'string') {
          const trimmed = raw.trim();
          if (trimmed.startsWith('{')) {
            try {
              const obj = JSON.parse(trimmed);
              const kind = String(obj.kind || '').toLowerCase();
              if (kind === 'weekly') {
                const wd = obj.weekday;
                const dayLbl = typeof wd === 'number' ? (days[wd % 7] || `D${wd}`) : (Array.isArray(obj.weekdays) ? obj.weekdays.map(d => typeof d === 'number' ? days[d % 7] : String(d).slice(0, 3)).join(', ') : (wd ? String(wd).slice(0, 3) : 'Week'));
                return `Every ${dayLbl}${fmtTime(obj, tz)}`;
              }
              if (kind === 'daily') return `Daily${fmtTime(obj, tz)}`;
              if (kind === 'monthly') return `Monthly${obj.day ? ' · Day ' + obj.day : ''}${fmtTime(obj, tz)}`;
              if (kind === 'once') return `Once${obj.at ? ' · ' + String(obj.at).slice(0, 16).replace('T', ' ') : ''}`;
              if (kind === 'manual') return 'Manual';
              if (kind === 'webhook') return 'Webhook';
              if (obj.cron) return `cron ${obj.cron}`;
              if (obj.interval) return `Every ${obj.interval}`;
              if (obj.at) return `Once · ${String(obj.at).slice(0, 16).replace('T', ' ')}`;
              if (kind) return kind.charAt(0).toUpperCase() + kind.slice(1);
            } catch (_) {}
          }
          return trimmed.length > 48 ? trimmed.slice(0, 47) + '…' : trimmed;
        }
        return String(raw);
      }

      const obRunTone = s => {
        const k = String(s || '').toLowerCase();
        if (['succeeded', 'ok', 'completed', 'active', 'enabled'].includes(k)) return 'ok';
        if (['failed', 'error', 'interrupted', 'needs-attention'].includes(k)) return 'err';
        if (['running', 'queued'].includes(k)) return 'run';
        if (['cancelled', 'warning', 'stale', 'paused'].includes(k)) return 'warn';
        return '';
      };
      const obSparkline = (statuses = []) => {
        const list = (Array.isArray(statuses) ? statuses : []).slice(-14);
        const pad = Math.max(0, 14 - list.length);
        const wrap = el('span', null, 'ob-spark');
        wrap.title = list.length ? `Last ${list.length} run(s): ${list.join(', ')}` : 'No run history';
        for (let i = 0; i < pad; i++) wrap.append(el('span', null, 'ob-spark-bar'));
        list.forEach(st => {
          const b = el('span', null, 'ob-spark-bar ' + obRunTone(st));
          b.title = String(st);
          wrap.append(b);
        });
        return wrap;
      };
      const obFmtUsd = v => {
        const n = Number(v || 0);
        if (!Number.isFinite(n) || n === 0) return '$0.00';
        return n < 0.01 ? ('$' + n.toFixed(4)) : ('$' + n.toFixed(2));
      };
      const obGetInst = id => state.obInstances.find(i => i.id === id) || null;
      const obInstanceWritable = (inst, agentId) => {
        if (!inst) return false;
        const mutOK = inst.mutationsEnabled === true || (inst.mutationsEnabled == null && inst.mode === 'http_api' && inst.allowMutations === true);
        if (!mutOK) return false;
        const allow = Array.isArray(inst.allowedAgentIDs) ? inst.allowedAgentIDs : [];
        if (agentId && allow.length && !allow.includes('*') && !allow.includes(agentId)) return false;
        return true;
      };
      const obControlState = (inst, ov) => {
        const cs = ov?.controlState || inst?.controlState;
        if (cs === 'live_control' || cs === 'mutations_disabled' || cs === 'local_scripts_off') return cs;
        if (obInstanceWritable(inst)) return 'live_control';
        const httpLive = ov?.httpAPIConnected === true || inst?.httpAPIConnected === true || inst?.mode === 'http_api';
        return httpLive ? 'mutations_disabled' : 'local_scripts_off';
      };
      const obControlLabel = cs => (cs === 'live_control' ? 'Live Controls Ready' : (cs === 'mutations_disabled' ? 'Read-Only Policy' : 'Local Scripts Off'));
      const obControlTone = cs => (cs === 'live_control' ? 'ok' : (cs === 'mutations_disabled' ? 'warn' : ''));
      const obSelectedInsts = () => (state.obSelectedInstance === 'all' ? state.obInstances : state.obInstances.filter(i => i.id === state.obSelectedInstance));
      const obStopDeliveryPoll = () => {
        if (state.obDeliveryPollId) { clearInterval(state.obDeliveryPollId); state.obDeliveryPollId = null; }
      };
      const obStopPendingPoll = () => {
        if (state.obPendingPollId) { clearTimeout(state.obPendingPollId); state.obPendingPollId = null; }
      };
      const setObThreadFullscreen = on => {
        const next = Boolean(on);
        state.obThreadFullscreen = next;
        const overlay = byId('ob-fs-overlay');
        if (!overlay) return;
        if (!next) {
          overlay.hidden = true;
          overlay.replaceChildren();
          document.body.style.overflow = '';
        }
        renderOpenBotReader();
      };
      const reconcileObMessages = (serverMsgs, threadId) => {
        const srv = Array.isArray(serverMsgs) ? serverMsgs.slice() : [];
        const srvClientIds = new Set(srv.map(m => String(m.clientMessageId || m.client_message_id || '')).filter(Boolean));
        const srvTexts = srv.map(m => ({
          author: String(m.author || '').toLowerCase(),
          text: String(m.text || '').trim(),
          ts: m.createdAt ? new Date(m.createdAt).getTime() : 0,
        }));
        const pendingOpts = (state.obOptimisticMsgs || []).filter(o => {
          if (o.threadId !== threadId) return false;
          if (o.clientMessageId && srvClientIds.has(o.clientMessageId)) return false;
          // Also reconcile by identical user text arriving after optimistic creation
          const matchedText = srvTexts.some(s => (s.author === 'user' || s.author === 'human') && s.text === String(o.text || '').trim() && s.ts >= (o.createdMs - 5000));
          return !matchedText;
        });
        state.obOptimisticMsgs = [
          ...(state.obOptimisticMsgs || []).filter(o => o.threadId !== threadId),
          ...pendingOpts,
        ];
        const merged = [
          ...srv,
          ...pendingOpts.map(o => ({
            author: o.author || 'user',
            text: o.text,
            status: o.status || 'queued',
            clientMessageId: o.clientMessageId,
            createdAt: o.createdAt,
            _optimistic: true,
          })),
        ];
        merged.sort((a, b) => {
          const ta = a.createdAt ? new Date(a.createdAt).getTime() : 0;
          const tb = b.createdAt ? new Date(b.createdAt).getTime() : 0;
          if (ta && tb && ta !== tb) return ta - tb;
          if (a._optimistic && !b._optimistic) return 1;
          if (!a._optimistic && b._optimistic) return -1;
          return 0;
        });
        return merged;
      };
      const obHasPendingItems = p => {
        if (!p) return false;
        return Boolean((p.prompts && p.prompts.length) || (p.approvals && p.approvals.length) || (p.browserTakeovers && p.browserTakeovers.length));
      };
      const obRefreshPendingAndThread = async (instId, agentId, threadId) => {
        if (!instId || !agentId) return;
        const expectedSel = `thread:${instId}:${threadId}`;
        if (state.obSelectedId !== expectedSel) return;
        try {
          const [pRes, tRes] = await Promise.allSettled([
            api(`connectors/${encodeURIComponent(instId)}/agents/${encodeURIComponent(agentId)}/pending`),
            api(`connectors/${encodeURIComponent(instId)}/threads/${encodeURIComponent(threadId)}?limit=80`),
          ]);
          if (state.obSelectedId !== expectedSel) return;
          let changed = false;
          if (pRes.status === 'fulfilled' && pRes.value) {
            const prevSig = JSON.stringify(state.obPendingData || {});
            const nextSig = JSON.stringify(pRes.value);
            state.obPendingData = pRes.value;
            state.obPendingAgentKey = `${instId}:${agentId}`;
            if (prevSig !== nextSig) changed = true;
          }
          if (tRes.status === 'fulfilled' && tRes.value) {
            const prevMsgLen = (state.obSelectedThreadDetail?.messages || []).length;
            const prevActLen = (state.obSelectedThreadDetail?.activities || []).length;
            const nextMsgLen = (tRes.value.messages || []).length;
            const nextActLen = (tRes.value.activities || []).length;
            const prevLast = (state.obSelectedThreadDetail?.messages || []).slice(-1)[0]?.text || '';
            const nextLast = (tRes.value.messages || []).slice(-1)[0]?.text || '';
            const prevStatus = state.obSelectedThreadDetail?.thread?.status || '';
            const nextStatus = tRes.value.thread?.status || '';
            state.obSelectedThreadDetail = { ...tRes.value, _instanceId: instId };
            if (prevMsgLen !== nextMsgLen || prevActLen !== nextActLen || prevLast !== nextLast || prevStatus !== nextStatus) changed = true;
          }
          if (changed) {
            // Preserve composer draft when re-rendering
            const activeTa = document.querySelector('#ob-fs-overlay .ob-composer-pinned textarea, #ob-reader .ob-composer-pinned textarea');
            const draft = activeTa ? activeTa.value : '';
            const wasFocused = activeTa && document.activeElement === activeTa;
            renderOpenBotReader();
            if (draft || wasFocused) {
              const nextTa = document.querySelector('#ob-fs-overlay .ob-composer-pinned textarea, #ob-reader .ob-composer-pinned textarea');
              if (nextTa) {
                nextTa.value = draft;
                if (wasFocused) nextTa.focus();
              }
            }
          }
        } catch (_) {}
      };
      const obStartPendingPoll = (instId, agentId, threadId) => {
        obStopPendingPoll();
        if (!instId || !agentId || !threadId) return;
        const scheduleNext = async () => {
          if (state.space !== 'plugin-openbot' && !state.obThreadFullscreen) return;
          if (state.obSelectedId !== `thread:${instId}:${threadId}`) return;
          await obRefreshPendingAndThread(instId, agentId, threadId);
          if (state.obSelectedId !== `thread:${instId}:${threadId}`) return;
          const isWaiting = obHasPendingItems(state.obPendingData);
          const hasOpt = (state.obOptimisticMsgs || []).some(o => o.threadId === threadId);
          const thStatus = String(state.obSelectedThreadDetail?.thread?.status || '').toLowerCase();
          const isRunning = Boolean(state.obDeliveryPollId) || isWaiting || hasOpt || ['running', 'queued', 'pending', 'thinking', 'streaming'].includes(thStatus);
          const delay = isRunning ? 1500 : 6000;
          state.obPendingPollId = setTimeout(scheduleNext, delay);
        };
        state.obPendingPollId = setTimeout(scheduleNext, 600);
      };

      function obGoToAgent(agentId, instId, backLabel) {
        if (!agentId) return;
        const prevView = state.obView;
        const prevSel = state.obSelectedId;
        const prevThread = state.obSelectedThreadDetail;
        const prevRun = state.obSelectedRunDetail;
        pushNav(backLabel || 'Back', () => {
          state.obView = prevView;
          state.obSelectedId = prevSel;
          state.obSelectedThreadDetail = prevThread;
          state.obSelectedRunDetail = prevRun;
          renderOpenBotWorkspace();
        });
        state.obView = 'agents';
        state.obSelectedThreadDetail = null;
        state.obSelectedRunDetail = null;
        state.obSelectedId = `${instId || state.obInstances[0]?.id || ''}:${agentId}`;
        if (sheetState?.kind === 'ob-reader') closeSheet(true);
        renderOpenBotWorkspace();
        if (isCompact()) openSheet(obAgentName(agentId, instId), byId('ob-reader'), { borrow: true, kind: 'ob-reader' });
      }

      async function openOpenBotThread(instId, threadId, backLabel) {
        if (!instId || !threadId) return;
        const prevView = state.obView;
        const prevSel = state.obSelectedId;
        const prevThread = state.obSelectedThreadDetail;
        const prevRun = state.obSelectedRunDetail;
        pushNav(backLabel || 'Threads', () => {
          state.obSelectedThreadDetail = prevThread;
          state.obSelectedRunDetail = prevRun;
          state.obView = prevView;
          state.obSelectedId = prevSel;
          renderOpenBotReader();
        });
        state.obSelectedRunDetail = null;
        state.obThreadLoading = true;
        state.obSelectedId = `thread:${instId}:${threadId}`;
        renderOpenBotReader();
        if (isCompact()) openSheet('Thread', byId('ob-reader'), { borrow: true, kind: 'ob-reader' });
        try {
          const detail = await api(`connectors/${encodeURIComponent(instId)}/threads/${encodeURIComponent(threadId)}?limit=80`);
          if (state.obSelectedId === `thread:${instId}:${threadId}`) {
            state.obSelectedThreadDetail = { ...detail, _instanceId: instId };
            state.obThreadLoading = false;
            state.obPendingData = null;
            renderOpenBotReader();
            const aid = detail?.thread?.agentID;
            if (aid) obStartPendingPoll(instId, aid, threadId);
          }
        } catch (err) {
          if (state.obSelectedId === `thread:${instId}:${threadId}`) {
            state.obThreadLoading = false;
            state.obSelectedThreadDetail = { _error: err?.message || 'Could not load thread', _instanceId: instId, thread: { id: threadId, threadID: threadId } };
            renderOpenBotReader();
          }
        }
      }

      async function openOpenBotRun(instId, runId, backLabel) {
        if (!instId || !runId) return;
        const prevSel = state.obSelectedId;
        const prevRun = state.obSelectedRunDetail;
        const prevThread = state.obSelectedThreadDetail;
        pushNav(backLabel || 'Routines', () => {
          state.obSelectedRunDetail = prevRun;
          state.obSelectedThreadDetail = prevThread;
          state.obSelectedId = prevSel;
          renderOpenBotReader();
        });
        state.obSelectedThreadDetail = null;
        state.obRunDetailLoading = true;
        state.obSelectedId = `run:${instId}:${runId}`;
        renderOpenBotReader();
        if (isCompact()) openSheet('Run Detail', byId('ob-reader'), { borrow: true, kind: 'ob-reader' });
        try {
          const detail = await api(`connectors/${encodeURIComponent(instId)}/runs/${encodeURIComponent(runId)}`);
          if (state.obSelectedId === `run:${instId}:${runId}`) {
            state.obSelectedRunDetail = { ...detail, _instanceId: instId };
            state.obRunDetailLoading = false;
            renderOpenBotReader();
          }
        } catch (err) {
          if (state.obSelectedId === `run:${instId}:${runId}`) {
            state.obRunDetailLoading = false;
            state.obSelectedRunDetail = { _error: err?.message || 'Could not load run', _instanceId: instId, run: { id: runId } };
            renderOpenBotReader();
          }
        }
      }

      function openCreateTeammateDrawer(parentAg) {
        const f = el('form', null, 'ob-form');
        const nIn = el('input', null, 'input'); nIn.required = true; nIn.placeholder = 'Research Helper';
        const dIn = el('input', null, 'input'); dIn.required = true; dIn.placeholder = 'Short role description';
        const mIn = el('textarea', null, 'input'); mIn.required = true; mIn.placeholder = 'Initial task / message for the teammate…';
        const modIn = el('input', null, 'input'); modIn.placeholder = 'Optional model override';
        const f1 = el('label', 'Name', 'field'); f1.append(nIn);
        const f2 = el('label', 'Description', 'field'); f2.append(dIn);
        const f3 = el('label', 'Initial Task / Message', 'field'); f3.append(mIn);
        const f4 = el('label', 'Model (optional)', 'field'); f4.append(modIn);
        const save = el('button', 'Create Teammate', 'btn prominent sm'); save.type = 'submit';
        f.append(f1, f2, f3, f4, save);
        f.addEventListener('submit', async e => {
          e.preventDefault(); save.disabled = true;
          const res = await obMutate(parentAg._instanceId, `agents/${encodeURIComponent(parentAg.id)}/agents`, {
            name: nIn.value.trim(),
            description: dIn.value.trim(),
            initialMessage: mIn.value.trim(),
            model: modIn.value.trim() || undefined,
          }, 'Teammate created');
          save.disabled = false;
          if (res) { closeDrawer(); loadOpenBotWorkspace(); }
        });
        openDrawer(`New Teammate · ${parentAg.name || parentAg.id}`, f);
      }

      async function loadOpenBotUsageOnly() {
        const days = Number(state.obUsageDays || 30);
        const insts = obSelectedInsts().filter(i => i.available);
        if (!(state.obUsages instanceof Map)) state.obUsages = new Map();
        await Promise.allSettled(insts.map(async inst => {
          const res = await api(`connectors/${encodeURIComponent(inst.id)}/usage?days=${days}`);
          state.obUsages.set(inst.id, res);
        }));
        renderOpenBotWorkspace();
      }

      async function loadOpenBotWorkspace() {
        const seq = ++state.obRenderSeq;
        state.obLoading = true;
        state.obError = null;
        obStopDeliveryPoll();
        renderOpenBotWorkspace();
        try {
          const cRes = await api('connectors');
          if (seq !== state.obRenderSeq) return;
          const allConns = Array.isArray(cRes) ? cRes : (cRes?.connectors || []);
          state.connectors = allConns;
          const obList = allConns.filter(c => (c.kind || '').toLowerCase() === 'openbot' || String(c.id || '').toLowerCase().startsWith('openbot'));
          state.obInstances = obList;
          if (state.obSelectedInstance !== 'all' && !obList.some(c => c.id === state.obSelectedInstance)) {
            state.obSelectedInstance = 'all';
          }
          const agentsOut = [];
          const routinesOut = [];
          const runsOut = [];
          const threadsOut = [];
          const overviews = new Map();
          const mcps = new Map();
          const usages = new Map();
          const days = Number(state.obUsageDays || 30);

          await Promise.allSettled(obList.map(async inst => {
            if (!inst.available) return;
            const base = 'connectors/' + encodeURIComponent(inst.id);
            const [oR, aR, rR, runR, thR, mR, uR] = await Promise.allSettled([
              api(base + '/overview'),
              api(base + '/agents'),
              api(base + '/routines'),
              api(base + '/runs?limit=100'),
              api(base + '/threads?limit=50'),
              api(base + '/mcp'),
              api(base + '/usage?days=' + days),
            ]);
            const instName = inst.displayName || inst.id;
            if (oR.status === 'fulfilled') overviews.set(inst.id, oR.value);
            if (aR.status === 'fulfilled') (aR.value?.agents || []).forEach(a => agentsOut.push({ ...a, _instanceId: inst.id, _instanceName: instName, _mode: inst.mode }));
            if (rR.status === 'fulfilled') (rR.value?.routines || []).forEach(r => routinesOut.push({ ...r, _instanceId: inst.id, _instanceName: instName, _mode: inst.mode }));
            if (runR.status === 'fulfilled') (runR.value?.runs || []).forEach(rn => runsOut.push({ ...rn, _instanceId: inst.id, _instanceName: instName }));
            if (thR.status === 'fulfilled') (thR.value?.threads || []).forEach(th => threadsOut.push({ ...th, _instanceId: inst.id, _instanceName: instName }));
            else if (oR.status === 'fulfilled') (oR.value?.threads || []).forEach(th => threadsOut.push({ ...th, _instanceId: inst.id, _instanceName: instName }));
            if (mR.status === 'fulfilled') mcps.set(inst.id, mR.value);
            if (uR.status === 'fulfilled') usages.set(inst.id, uR.value);
          }));
          if (seq !== state.obRenderSeq) return;
          state.obAgents = agentsOut;
          state.obRoutines = routinesOut;
          state.obRuns = runsOut.sort((a, b) => String(b.createdAt || '').localeCompare(String(a.createdAt || '')));
          state.obThreads = threadsOut.sort((a, b) => String(b.updatedAt || '').localeCompare(String(a.updatedAt || '')));
          state.obOverviews = overviews;
          state.obMcps = mcps;
          state.obUsages = usages;
          state.obLoading = false;
          renderOpenBotWorkspace();
        } catch (err) {
          if (seq !== state.obRenderSeq) return;
          state.obLoading = false;
          state.obError = err;
          renderOpenBotWorkspace();
        }
      }

      function obAgentName(agentId, instanceId) {
        const match = state.obAgents.find(a => a.id === agentId && (!instanceId || a._instanceId === instanceId));
        return match?.name || agentId || 'Unassigned';
      }

      function obFilteredRoutines() {
        const q = (state.obSearch || '').trim().toLowerCase();
        return state.obRoutines.filter(r => {
          if (state.obSelectedInstance !== 'all' && r._instanceId !== state.obSelectedInstance) return false;
          if (state.obAgentFilter && r.agentID !== state.obAgentFilter) return false;
          if (state.obStatusFilter === 'active' || state.obActiveOnly) { if (!r.active) return false; }
          else if (state.obStatusFilter === 'paused') { if (r.active) return false; }
          else if (state.obStatusFilter === 'failed') {
            const st = String(r.lastRunStatus || '').toLowerCase();
            if (!['failed', 'error', 'interrupted', 'needs-attention'].includes(st) && !r.lastRunError) return false;
          }
          if (!q) return true;
          const ag = obAgentName(r.agentID, r._instanceId);
          return [r.name, r.id, r.instruction, ag, r.agentID, r._instanceName, obFormatSchedule(r), r.timezone, r.lastRunStatus]
            .some(v => String(v || '').toLowerCase().includes(q));
        });
      }

      function obFilteredAgents() {
        const q = (state.obSearch || '').trim().toLowerCase();
        return state.obAgents.filter(a => {
          if (state.obSelectedInstance !== 'all' && a._instanceId !== state.obSelectedInstance) return false;
          if (state.obActiveOnly) {
            const hasActive = (a.activeRoutineCount || 0) > 0 || state.obRoutines.some(r => r._instanceId === a._instanceId && r.agentID === a.id && r.active);
            if (!hasActive && String(a.status || '').toLowerCase() !== 'active') return false;
          }
          if (!q) return true;
          return [a.name, a.id, a.model, a.provider, a.reasoningEffort, a.workspace, a.title, a.description, a._instanceName]
            .some(v => String(v || '').toLowerCase().includes(q));
        });
      }

      function obAllMcpServers() {
        const q = (state.obSearch || '').trim().toLowerCase();
        const out = [];
        obSelectedInsts().forEach(inst => {
          const data = state.obMcps?.get?.(inst.id);
          (data?.servers || []).forEach(s => {
            if (state.obActiveOnly && !s.enabled) return;
            if (q && ![s.name, s.id, s.command, s.url, s.transport, s.staleBinaryWarning, inst.displayName].some(v => String(v || '').toLowerCase().includes(q))) return;
            out.push({ ...s, _instanceId: inst.id, _instanceName: inst.displayName || inst.id, _revision: data?.revision });
          });
        });
        return out;
      }

      function renderOpenBotInstances() {
        const host = byId('ob-instances');
        if (!host) return;
        const rows = [];
        const allBtn = el('button', null, 'ob-inst-btn' + (state.obSelectedInstance === 'all' ? ' active' : ''));
        allBtn.type = 'button';
        const allTop = el('div', null, 'ob-inst-top');
        allTop.append(el('span', 'All Instances'), el('span', String(state.obInstances.length), 'dim num'));
        allBtn.append(allTop, el('span', `${state.obRoutines.length} routines · ${state.obAgents.length} agents`, 'dim mono'));
        allBtn.addEventListener('click', () => { state.obSelectedInstance = 'all'; state.obSelectedId = null; if (isMobile() && sheetState?.kind === 'ob-inst') closeSheet(); renderOpenBotWorkspace(); });
        rows.push(allBtn);

        state.obInstances.forEach(inst => {
          const btn = el('button', null, 'ob-inst-btn' + (state.obSelectedInstance === inst.id ? ' active' : ''));
          btn.type = 'button';
          const top = el('div', null, 'ob-inst-top');
          const nameGrp = el('span'); nameGrp.style.display = 'inline-flex'; nameGrp.style.alignItems = 'center'; nameGrp.style.gap = '6px'; nameGrp.style.minWidth = '0';
          nameGrp.append(el('span', null, 'ob-dot ' + (inst.available ? 'ok' : 'warn')), el('span', inst.displayName || inst.id));
          top.append(nameGrp);
          const meta = el('div'); meta.style.display = 'flex'; meta.style.alignItems = 'center'; meta.style.gap = '6px'; meta.style.flexWrap = 'wrap';
          meta.append(el('span', inst.mode === 'http_api' ? 'HTTP API' : (inst.mode || 'unavailable'), 'ob-mode-pill'));
          const rCnt = state.obRoutines.filter(r => r._instanceId === inst.id).length;
          if (inst.available) meta.append(el('span', `${rCnt} rt`, 'dim num'));
          btn.append(top, meta);
          btn.addEventListener('click', () => { state.obSelectedInstance = inst.id; state.obSelectedId = null; if (isMobile() && sheetState?.kind === 'ob-inst') closeSheet(); renderOpenBotWorkspace(); });
          rows.push(btn);
        });
        host.replaceChildren(...rows);
      }

      function obMetaGrid(pairs) {
        const kv = el('div', null, 'ob-meta-grid');
        pairs.forEach(([k, v]) => {
          const cell = el('div', null, 'ob-meta-cell');
          cell.append(el('span', k, 'ob-meta-k'), v instanceof Node ? v : el('span', v, 'ob-meta-v'));
          kv.append(cell);
        });
        return kv;
      }

      function obBarSection(title, rows, labelFn, valFn, pctBase) {
        const panel = el('div', null, 'ob-panel');
        panel.append(el('h4', title, 'ob-panel-title'));
        if (!rows.length) {
          panel.append(el('div', 'No recorded usage in this window.', 'dim'));
          return panel;
        }
        const list = el('div', null, 'ob-bar-list');
        const max = Math.max(pctBase || 0, ...rows.map(r => Number(r.costUsd || r.inputTokens || 0)), 0.0001);
        rows.forEach(r => {
          const line = el('div', null, 'ob-bar-row');
          const lbl = el('span', labelFn(r), 'ob-bar-lbl');
          lbl.title = labelFn(r);
          const track = el('div', null, 'ob-bar-track');
          const fill = el('div', null, 'ob-bar-fill');
          const metric = Number(r.costUsd || r.inputTokens || 0);
          fill.style.width = `${Math.max(metric > 0 ? 3 : 0, Math.min(100, Math.round((metric / max) * 100)))}%`;
          track.append(fill);
          line.append(lbl, track, el('span', valFn(r), 'ob-bar-val'));
          list.append(line);
        });
        panel.append(list);
        return panel;
      }

      async function obMutate(instId, path, body, okMsg) {
        try {
          const res = await api(`connectors/${encodeURIComponent(instId)}/${path}`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(body || {}),
          });
          if (okMsg) toast(okMsg);
          return res;
        } catch (err) {
          toast(err?.message || 'Action failed', true);
          return null;
        }
      }

      function openRoutineDrawer(existing, instId) {
        const targetInst = instId || (state.obSelectedInstance !== 'all' ? state.obSelectedInstance : state.obInstances.find(i => obInstanceWritable(i))?.id);
        if (!targetInst) { toast('No writable OpenBot HTTP API instance available.', true); return; }
        const agents = state.obAgents.filter(a => a._instanceId === targetInst);
        const f = el('form', null, 'ob-form');
        let agentIdVal = existing?.agentID || agents[0]?.id || '';
        const agField = el('div', null, 'field');
        agField.append(el('span', 'Agent', 'kv-k'));
        const agHost = el('div');
        if (existing) {
          agHost.append(el('div', `${obAgentName(agentIdVal, targetInst)} (${agentIdVal})`, 'mono muted'));
        } else {
          mountListbox(agHost, agents.map(a => ({ value: a.id, label: a.name || a.id })), agentIdVal, v => { agentIdVal = v; });
        }
        agField.append(agHost);

        const nameIn = el('input', null, 'input'); nameIn.required = true; nameIn.placeholder = 'Morning brief'; nameIn.value = existing?.name || '';
        const nameF = el('label', 'Name', 'field'); nameF.append(nameIn);
        const tzIn = el('input', null, 'input'); tzIn.placeholder = 'UTC or Europe/Moscow'; tzIn.value = existing?.timezone || 'UTC';
        const tzF = el('label', 'Timezone', 'field'); tzF.append(tzIn);
        const schedIn = el('textarea', null, 'input');
        schedIn.value = existing?.schedule
          ? (typeof existing.schedule === 'string' ? existing.schedule : JSON.stringify(existing.schedule, null, 2))
          : JSON.stringify({ kind: 'daily', hour: 9, minute: 0 }, null, 2);
        const schedF = el('label', 'Schedule (JSON)', 'field'); schedF.append(schedIn);
        const instIn = el('textarea', null, 'input'); instIn.required = true; instIn.value = existing?.instruction || '';
        const instF = el('label', 'Instruction / Prompt', 'field'); instF.append(instIn);

        let activeVal = existing ? Boolean(existing.active) : true;
        const actBtn = el('button', activeVal ? 'Active: Yes' : 'Active: Paused', 'btn capsule sm'); actBtn.type = 'button';
        actBtn.addEventListener('click', () => { activeVal = !activeVal; actBtn.textContent = activeVal ? 'Active: Yes' : 'Active: Paused'; });
        const save = el('button', existing ? 'Save Routine' : 'Create Routine', 'btn prominent sm'); save.type = 'submit';
        const row = el('div', null, 'ob-act-bar'); row.append(actBtn, save);
        f.append(agField, nameF, tzF, schedF, instF, row);

        f.addEventListener('submit', async e => {
          e.preventDefault();
          let schedObj;
          try { schedObj = JSON.parse(schedIn.value.trim()); } catch (_) { toast('Schedule must be valid JSON.', true); return; }
          save.disabled = true;
          const path = existing ? `routines/${encodeURIComponent(existing.id)}` : 'routines';
          const res = await obMutate(targetInst, path, {
            agentID: agentIdVal,
            name: nameIn.value.trim(),
            instruction: instIn.value,
            schedule: schedObj,
            timezone: tzIn.value.trim() || 'UTC',
            active: activeVal,
          }, existing ? 'Routine updated' : 'Routine created');
          save.disabled = false;
          if (res) { closeDrawer(); loadOpenBotWorkspace(); }
        });
        openDrawer(existing ? 'Edit Routine' : 'New Routine', f);
      }

      function openAgentEditDrawer(ag, mode) {
        const f = el('form', null, 'ob-form');
        const save = el('button', 'Save Changes', 'btn prominent sm'); save.type = 'submit';
        if (mode === 'settings') {
          let selProvider = ag.provider || '';
          let selModel = ag.model || '';
          let selEffort = ag.reasoningEffort || '';
          const pHost = el('div');
          const mHost = el('div');
          const eHost = el('div');
          const statusNote = el('div', 'Loading provider/model catalog…', 'dim mono');
          const f1 = el('div', null, 'field'); f1.append(el('span', 'Provider', 'kv-k'), pHost);
          const f2 = el('div', null, 'field'); f2.append(el('span', 'Model', 'kv-k'), mHost);
          const f3 = el('div', null, 'field'); f3.append(el('span', 'Reasoning Effort', 'kv-k'), eHost);
          f.append(statusNote, f1, f2, f3, save);

          let catalog = state.obCatalogCache.get(ag._instanceId) || null;
          const renderCascading = () => {
            const providers = Array.isArray(catalog?.providers) ? catalog.providers : [];
            const pOpts = providers.map(p => ({ value: p.id, label: p.label || p.id }));
            if (selProvider && !pOpts.some(o => o.value === selProvider)) pOpts.unshift({ value: selProvider, label: selProvider });
            const matchedProv = providers.find(p => p.id === selProvider);
            const rawModels = matchedProv ? (matchedProv.models || []) : providers.flatMap(p => (p.models || []).map(md => ({ ...md, _prov: p.id })));
            const mOpts = rawModels.map(md => ({ value: md.id, label: md.label || md.id }));
            if (selModel && !mOpts.some(o => o.value === selModel)) mOpts.unshift({ value: selModel, label: selModel });
            const efforts = Array.isArray(catalog?.efforts) && catalog.efforts.length ? catalog.efforts : ['low', 'medium', 'high', 'xhigh'];
            const eOpts = [{ value: '', label: 'Default' }, ...efforts.map(ef => ({ value: ef, label: ef }))];

            mountListbox(pHost, pOpts.length ? pOpts : [{ value: '', label: 'Custom provider…' }], selProvider, v => {
              selProvider = v;
              const nextP = providers.find(p => p.id === v);
              if (nextP?.models?.length && !nextP.models.some(md => md.id === selModel)) {
                selModel = nextP.models[0].id;
              }
              renderCascading();
            }, '', { searchable: true, allowCustom: true, searchPlaceholder: 'Search or enter provider…' });

            mountListbox(mHost, mOpts.length ? mOpts : [{ value: '', label: 'Custom model…' }], selModel, v => {
              selModel = v;
            }, '', { searchable: true, allowCustom: true, searchPlaceholder: 'Search or enter model…' });

            mountListbox(eHost, eOpts, selEffort, v => {
              selEffort = v;
            }, '', { searchable: true, allowCustom: true, searchPlaceholder: 'Select effort…' });
          };
          renderCascading();
          if (catalog) {
            statusNote.textContent = `Catalog: ${(catalog.providers || []).length} providers`;
          } else {
            api(`connectors/${encodeURIComponent(ag._instanceId)}/catalog`).then(res => {
              if (res && Array.isArray(res.providers)) {
                catalog = res;
                state.obCatalogCache.set(ag._instanceId, res);
                statusNote.textContent = `Catalog: ${res.providers.length} providers`;
                renderCascading();
              } else {
                statusNote.textContent = 'Custom entry mode (catalog unavailable)';
              }
            }).catch(() => {
              statusNote.textContent = 'Custom entry mode (catalog offline)';
            });
          }

          f.addEventListener('submit', async e => {
            e.preventDefault(); save.disabled = true;
            const res = await obMutate(ag._instanceId, `agents/${encodeURIComponent(ag.id)}/settings`, {
              model: selModel.trim() || undefined,
              provider: selProvider.trim() || undefined,
              reasoningEffort: selEffort.trim() || undefined,
            }, 'Agent settings updated');
            save.disabled = false;
            if (res) {
              ag.model = selModel.trim() || ag.model;
              ag.provider = selProvider.trim() || ag.provider;
              ag.reasoningEffort = selEffort.trim() || '';
              closeDrawer();
              renderOpenBotWorkspace();
            }
          });
          openDrawer(`Settings · ${ag.name || ag.id}`, f);
          return;
        }
        const nIn = el('input', null, 'input'); nIn.value = ag.name || '';
        const tIn = el('input', null, 'input'); tIn.value = ag.title || '';
        const dIn = el('textarea', null, 'input'); dIn.value = ag.description || '';
        const f1 = el('label', 'Name', 'field'); f1.append(nIn);
        const f2 = el('label', 'Title', 'field'); f2.append(tIn);
        const f3 = el('label', 'Description', 'field'); f3.append(dIn);
        f.append(f1, f2, f3, save);
        f.addEventListener('submit', async e => {
          e.preventDefault(); save.disabled = true;
          const res = await obMutate(ag._instanceId, `agents/${encodeURIComponent(ag.id)}/profile`, {
            name: nIn.value.trim() || undefined,
            title: tIn.value.trim(),
            description: dIn.value.trim(),
          }, 'Agent profile updated');
          save.disabled = false;
          if (res) { closeDrawer(); loadOpenBotWorkspace(); }
        });
        openDrawer(`Profile · ${ag.name || ag.id}`, f);
      }

      async function obLoadAgentExtras(ag, instWrap, pendWrap) {
        const key = `${ag._instanceId}:${ag.id}`;
        if (instWrap) {
          instWrap.replaceChildren(el('div', 'Loading instructions…', 'dim'));
          try {
            const d = await api(`connectors/${encodeURIComponent(ag._instanceId)}/agents/${encodeURIComponent(ag.id)}/instructions`);
            if (state.obSelectedId !== key) return;
            const writable = obInstanceWritable(obGetInst(ag._instanceId), ag.id);
            const hdr = el('div', d.fileName ? `Instructions (${d.fileName})` : 'Instructions', 'ob-section-lbl');
            if (writable) {
              const ta = el('textarea', null, 'input'); ta.value = d.text || ''; ta.style.minHeight = '140px'; ta.style.fontFamily = 'var(--font-mono)'; ta.style.fontSize = '12.5px';
              const sb = el('button', 'Save Instructions', 'btn capsule sm'); sb.type = 'button';
              sb.addEventListener('click', async () => {
                sb.disabled = true;
                await obMutate(ag._instanceId, `agents/${encodeURIComponent(ag.id)}/instructions`, { text: ta.value }, 'Instructions saved');
                sb.disabled = false;
              });
              instWrap.replaceChildren(hdr, ta, sb);
            } else {
              instWrap.replaceChildren(hdr, el('pre', d.text || '(Empty)', 'ob-prompt'));
            }
          } catch (err) {
            if (state.obSelectedId !== key) return;
            instWrap.replaceChildren(el('div', 'Instructions', 'ob-section-lbl'), el('div', err?.message || 'Unavailable via current transport.', 'dim'));
          }
        }
        if (pendWrap) {
          try {
            const p = await api(`connectors/${encodeURIComponent(ag._instanceId)}/agents/${encodeURIComponent(ag.id)}/pending`);
            if (state.obSelectedId !== key) return;
            const total = (p.approvals?.length || 0) + (p.prompts?.length || 0) + (p.browserTakeovers?.length || 0);
            pendWrap.replaceChildren(el('div', `Pending (${total})`, 'ob-section-lbl'), el('div', total ? `${p.approvals?.length || 0} approvals · ${p.prompts?.length || 0} prompts · ${p.browserTakeovers?.length || 0} takeovers` : 'No pending approvals or prompts.', 'muted'));
          } catch (_) {
            pendWrap.replaceChildren();
          }
        }
      }

      function renderOpenBotReader() {
        const host = byId('ob-reader');
        if (!host) return;
        host.classList.remove('ob-thread-mode');
        if (state.obError) {
          if (state.obError.status === 403) {
            const box = el('div', null, 'empty-state');
            const ub = el('button', 'Unlock Session', 'btn capsule prominent sm'); ub.type = 'button';
            ub.addEventListener('click', () => openUnlockDrawer({ reason: 'Unlock this session to view OpenBot workspace.', onUnlocked: loadOpenBotWorkspace }));
            box.append(el('h3', 'OpenBot locked'), el('p', 'Private access is required to read OpenBot connector data.'), ub);
            host.replaceChildren(box);
          } else {
            emptyBox(host, 'Unavailable', state.obError.message || 'Could not load OpenBot data.', loadOpenBotWorkspace);
          }
          return;
        }

        if (state.obThreadLoading) {
          renderSkeletonCards(host, 3);
          return;
        }
        if (!(state.obSelectedId && String(state.obSelectedId).startsWith('thread:'))) {
          obStopPendingPoll();
          if (state.obThreadFullscreen) {
            state.obThreadFullscreen = false;
            const fsOv = byId('ob-fs-overlay');
            if (fsOv) { fsOv.hidden = true; fsOv.replaceChildren(); }
            document.body.style.overflow = '';
          }
        }
        if (state.obSelectedId && String(state.obSelectedId).startsWith('thread:') && state.obSelectedThreadDetail) {
          host.classList.add('ob-thread-mode');
          const td = state.obSelectedThreadDetail;
          const th = td.thread || {};
          const instId = td._instanceId;
          const inst = obGetInst(instId);
          const threadId = th.threadID || th.id || '';
          const writable = obInstanceWritable(inst, th.agentID);
          const agObj = state.obAgents.find(a => a._instanceId === instId && a.id === th.agentID);
          const pending = (state.obPendingAgentKey === `${instId}:${th.agentID}` && state.obPendingData) ? state.obPendingData : null;
          const pendingPrompts = Array.isArray(pending?.prompts) ? pending.prompts : [];
          const pendingApprovals = Array.isArray(pending?.approvals) ? pending.approvals : [];
          const isWaitingAnswer = pendingPrompts.length > 0 || pendingApprovals.length > 0;
          const isFs = Boolean(state.obThreadFullscreen);
          const shell = el('div', null, 'ob-thread-shell' + (isFs ? ' is-fullscreen' : ''));

          // Sticky Top Header
          const head = el('div', null, 'ob-thread-head');
          const topRow = el('div', null, 'ob-thread-head-row');
          const leftGrp = el('div'); leftGrp.style.display = 'flex'; leftGrp.style.alignItems = 'center'; leftGrp.style.gap = '8px'; leftGrp.style.minWidth = '0'; leftGrp.style.flexWrap = 'wrap';
          const bBtn = el('button', '←', 'btn ghost sm nav-back-btn'); bBtn.type = 'button';
          bBtn.setAttribute('aria-label', 'Back');
          bBtn.addEventListener('click', () => {
            if (state.obThreadFullscreen) setObThreadFullscreen(false);
            else popNav();
          });
          leftGrp.append(bBtn, el('h3', th.title || th.id || 'Thread', 'ob-thread-title'));
          if (isWaitingAnswer) {
            const wc = el('span', null, 'ob-waiting-chip');
            wc.append(el('span', null, 'ob-waiting-dot'), el('span', 'Waiting for your answer'));
            leftGrp.append(wc);
          }
          const rightGrp = el('div'); rightGrp.style.display = 'flex'; rightGrp.style.alignItems = 'center'; rightGrp.style.gap = '6px'; rightGrp.style.flexShrink = '0'; rightGrp.style.flexWrap = 'wrap';
          if (th.agentID) {
            const agLink = el('button', obAgentName(th.agentID, instId), 'btn capsule sm'); agLink.type = 'button';
            agLink.addEventListener('click', () => {
              if (state.obThreadFullscreen) setObThreadFullscreen(false);
              obGoToAgent(th.agentID, instId, 'Thread');
            });
            rightGrp.append(agLink);
          }
          const modelLabel = th.model || agObj?.model || agObj?.defaultModel || '';
          if (modelLabel) rightGrp.append(el('span', String(modelLabel).split('/').pop(), 'ob-model-pill'));
          if (writable && th.agentID) {
            const newChatBtn = el('button', 'New Chat', 'btn capsule sm'); newChatBtn.type = 'button';
            newChatBtn.addEventListener('click', async () => {
              newChatBtn.disabled = true;
              await obMutate(instId, `agents/${encodeURIComponent(th.agentID)}/context/clear`, {}, 'Started new chat');
              state.obOptimisticMsgs = (state.obOptimisticMsgs || []).filter(o => o.threadId !== threadId);
              state.obPendingData = null;
              newChatBtn.disabled = false;
              obRefreshPendingAndThread(instId, th.agentID, threadId);
            });
            rightGrp.append(newChatBtn);
          }
          const fsBtn = el('button', isFs ? 'Exit Fullscreen' : 'Expand', 'btn capsule sm' + (isFs ? ' prominent' : ''));
          fsBtn.type = 'button';
          fsBtn.setAttribute('aria-pressed', String(isFs));
          fsBtn.addEventListener('click', () => setObThreadFullscreen(!isFs));
          rightGrp.append(fsBtn);
          topRow.append(leftGrp, rightGrp);
          head.append(topRow);
          const subLine = [th.agentID ? obAgentName(th.agentID, instId) : null, threadId || ''].filter(Boolean).join(' · ');
          if (subLine) head.append(el('div', subLine, 'ob-thread-sub'));
          const ctx = td.contextUsage || th.contextUsage;
          if (ctx && ctx.windowTokens > 0) {
            const pct = Math.min(100, Math.round(((ctx.usedTokens || 0) / ctx.windowTokens) * 100));
            const track = el('div', null, 'ob-ctx-track');
            const fill = el('div', null, 'ob-ctx-fill' + (pct >= 80 ? ' warn' : ''));
            fill.style.width = `${Math.max(2, pct)}%`;
            track.append(fill);
            head.append(track);
          }
          shell.append(head);

          if (td._error) {
            const errScroll = el('div', null, 'ob-chat-scroll');
            errScroll.append(el('div', td._error, 'ob-run-err'));
            shell.append(errScroll);
            const fsOv = byId('ob-fs-overlay');
            if (isFs && fsOv) { fsOv.hidden = false; fsOv.replaceChildren(shell); host.replaceChildren(); }
            else { host.replaceChildren(shell); }
            return;
          }

          // Scrollable Messages Stream (reconciled by clientMessageId, auto-scrolled to newest at bottom)
          const scroll = el('div', null, 'ob-chat-scroll');
          const msgs = reconcileObMessages(td.messages, threadId);
          const acts = Array.isArray(td.activities) ? td.activities : [];

          if (acts.length) {
            const actBar = el('div'); actBar.style.display = 'flex'; actBar.style.justifyContent = 'space-between'; actBar.style.alignItems = 'center';
            const actTog = el('button', `${state.obThreadShowActs ? 'Hide' : 'Show'} Tool Activities (${acts.length})`, 'btn ghost sm');
            actTog.type = 'button';
            actTog.addEventListener('click', () => { state.obThreadShowActs = !state.obThreadShowActs; renderOpenBotReader(); });
            actBar.append(actTog, el('span', 'Chronological', 'dim mono'));
            scroll.append(actBar);
            if (state.obThreadShowActs) {
              const actCard = el('div', null, 'ob-activity');
              acts.slice().reverse().slice(0, 40).forEach(a => {
                actCard.append(el('div', `${a.activityType || 'activity'}: ${a.summary || ''}`, 'muted mono'));
              });
              scroll.append(actCard);
            }
          }

          if (!msgs.length && !pendingPrompts.length && !pendingApprovals.length) {
            scroll.append(el('div', 'No messages recorded in this thread yet.', 'dim'));
          }
          msgs.forEach(m => {
            const role = String(m.author || 'assistant').toLowerCase();
            const isUser = role === 'user' || role === 'human';
            const card = el('div', null, 'ob-msg ' + (isUser ? 'user' : 'assistant'));
            const meta = el('div', null, 'ob-msg-meta');
            const stText = [m.deliveryStatus || m.status, m.createdAt ? relTime(m.createdAt) : ''].filter(Boolean).join(' · ');
            meta.append(el('span', m.author || role, 'ob-msg-author'), el('span', stText));
            card.append(meta, renderMarkdownSafe(m.text || ''));
            const turnActs = m.turnID ? acts.filter(a => a.turnID === m.turnID).slice().reverse() : [];
            if (turnActs.length) {
              const det = el('details', null, 'ob-activity');
              det.append(el('summary', `${turnActs.length} tool activit${turnActs.length === 1 ? 'y' : 'ies'}`));
              turnActs.forEach(a => det.append(el('div', `${a.activityType || 'activity'}: ${a.summary || ''}`, 'muted mono')));
              card.append(det);
            }
            scroll.append(card);
          });

          // Focus helper for "Reply in chat"
          let composerInputRef = null;

          // Native Orca-style Approval Cards (Allow / Deny)
          pendingApprovals.forEach(ap => {
            const rid = ap.id || ap.requestId || ap.request_id || '';
            const card = el('div', null, 'ob-approval-card');
            const eyebrow = el('div', null, 'ob-card-eyebrow');
            eyebrow.append(el('span', ap.title || 'Approval required'), el('span', ap.tool || ap.kind || 'action', 'mono'));
            card.append(eyebrow);
            if (ap.description || ap.command || ap.summary) {
              card.append(el('div', String(ap.description || ap.command || ap.summary), 'ob-prompt-q-text'));
            }
            if (ap.command || ap.input) {
              const pre = el('pre', typeof ap.input === 'string' ? ap.input : (ap.command || JSON.stringify(ap.input, null, 2)), 'sql-preview');
              pre.style.maxHeight = '140px';
              pre.style.overflowY = 'auto';
              card.append(pre);
            }
            const actRow = el('div', null, 'ob-card-actions');
            const denyBtn = el('button', 'Deny', 'btn danger sm'); denyBtn.type = 'button';
            const allowBtn = el('button', 'Allow', 'btn prominent sm'); allowBtn.type = 'button';
            const sendDecision = async (decision, btn) => {
              allowBtn.disabled = true; denyBtn.disabled = true;
              const ok = await obMutate(instId, `agents/${encodeURIComponent(th.agentID)}/approvals/${encodeURIComponent(rid)}`, { decision }, decision === 'allow' ? 'Approved' : 'Denied');
              if (ok !== null) {
                state.obPendingData = {
                  ...(state.obPendingData || {}),
                  approvals: pendingApprovals.filter(x => (x.id || x.requestId || x.request_id) !== rid),
                };
                renderOpenBotReader();
                obRefreshPendingAndThread(instId, th.agentID, threadId);
              } else {
                allowBtn.disabled = false; denyBtn.disabled = false;
              }
            };
            denyBtn.addEventListener('click', () => sendDecision('deny', denyBtn));
            allowBtn.addEventListener('click', () => sendDecision('allow', allowBtn));
            actRow.append(denyBtn, allowBtn);
            card.append(actRow);
            scroll.append(card);
          });

          // Native Orca-style Interactive Question / Prompt Cards
          pendingPrompts.forEach(pr => {
            const rid = pr.id || pr.requestId || pr.request_id || '';
            const qsList = Array.isArray(pr.questions) && pr.questions.length
              ? pr.questions
              : [{ id: pr.questionId || pr.id || 'q0', header: pr.header, question: pr.question || pr.prompt || pr.body || pr.title || '', options: pr.options || [], multiSelect: Boolean(pr.multiSelect || pr.multiple) }];
            const card = el('div', null, 'ob-prompt-card');
            const firstHeader = qsList[0]?.header || pr.header || 'The agent needs more information';
            const eyebrow = el('div', null, 'ob-card-eyebrow');
            eyebrow.append(el('span', firstHeader));
            card.append(eyebrow);

            qsList.forEach((q, qi) => {
              const qid = q.id || q.questionId || q.key || `q${qi}`;
              const selKey = `${rid}:${qid}`;
              if (!state.obPromptSelections.has(selKey)) state.obPromptSelections.set(selKey, new Set());
              const selSet = state.obPromptSelections.get(selKey);
              const isMulti = Boolean(q.multiSelect || q.multiple);
              const qBlock = el('div', null, 'ob-prompt-q-block');
              if (qi > 0 && q.header) qBlock.append(el('div', q.header, 'kv-k'));
              const qBody = q.question || q.prompt || q.body || q.text || '';
              if (qBody) qBlock.append(el('div', qBody, 'ob-prompt-q-text'));
              const opts = Array.isArray(q.options) ? q.options : [];
              if (opts.length) {
                const optRow = el('div', null, 'ob-prompt-options');
                opts.forEach(o => {
                  const val = typeof o === 'string' ? o : (o.value ?? o.label ?? o.id ?? '');
                  const label = typeof o === 'string' ? o : (o.label ?? o.value ?? '');
                  const desc = typeof o === 'object' && o ? (o.description || '') : '';
                  const pill = el('button', null, 'ob-opt-pill' + (selSet.has(val) ? ' sel' : ''));
                  pill.type = 'button';
                  pill.setAttribute('aria-pressed', String(selSet.has(val)));
                  pill.append(el('span', label));
                  if (desc) pill.append(el('span', desc, 'ob-opt-desc'));
                  pill.addEventListener('click', () => {
                    if (isMulti) {
                      if (selSet.has(val)) selSet.delete(val);
                      else selSet.add(val);
                    } else {
                      selSet.clear();
                      selSet.add(val);
                    }
                    renderOpenBotReader();
                  });
                  optRow.append(pill);
                });
                qBlock.append(optRow);
              }
              card.append(qBlock);
            });

            const actRow = el('div', null, 'ob-card-actions');
            const replyBtn = el('button', 'Reply in chat', 'btn ghost sm ob-act-spacer'); replyBtn.type = 'button';
            replyBtn.addEventListener('click', () => { if (composerInputRef) composerInputRef.focus(); });
            const skipBtn = el('button', 'Skip', 'btn capsule sm'); skipBtn.type = 'button';
            const doneBtn = el('button', 'Done', 'btn prominent sm'); doneBtn.type = 'button';
            const submitPrompt = async (payload, okMsg) => {
              skipBtn.disabled = true; doneBtn.disabled = true;
              const ok = await obMutate(instId, `agents/${encodeURIComponent(th.agentID)}/prompts/${encodeURIComponent(rid)}`, payload, okMsg);
              if (ok !== null) {
                qsList.forEach((q, qi) => state.obPromptSelections.delete(`${rid}:${q.id || q.questionId || q.key || `q${qi}`}`));
                state.obPendingData = {
                  ...(state.obPendingData || {}),
                  prompts: pendingPrompts.filter(x => (x.id || x.requestId || x.request_id) !== rid),
                };
                renderOpenBotReader();
                obRefreshPendingAndThread(instId, th.agentID, threadId);
              } else {
                skipBtn.disabled = false; doneBtn.disabled = false;
              }
            };
            skipBtn.addEventListener('click', () => submitPrompt({ answers: {}, skipped: true }, 'Prompt skipped'));
            doneBtn.addEventListener('click', () => {
              const answers = {};
              qsList.forEach((q, qi) => {
                const qid = q.id || q.questionId || q.key || `q${qi}`;
                const sel = Array.from(state.obPromptSelections.get(`${rid}:${qid}`) || []);
                answers[qid] = sel;
              });
              submitPrompt({ answers }, 'Answer submitted');
            });
            actRow.append(replyBtn, skipBtn, doneBtn);
            card.append(actRow);
            scroll.append(card);
          });

          if (td.fileHistory?.paths?.length) {
            const fw = el('div', null, 'ob-badges');
            td.fileHistory.paths.slice(0, 18).forEach(fp => {
              const fName = String(fp).split('/').pop() || fp;
              fw.append(isDocMediaRef(fName) ? makeDocChip(fName) : el('span', fName, 'ob-badge'));
            });
            scroll.append(fw);
          }

          // Floating ↓ Latest Pill
          const jumpBtn = el('button', '↓ Latest', 'btn capsule sm ob-jump-latest');
          jumpBtn.type = 'button';
          jumpBtn.hidden = true;
          jumpBtn.addEventListener('click', () => {
            scroll.scrollTo({ top: scroll.scrollHeight, behavior: 'smooth' });
          });
          scroll.addEventListener('scroll', () => {
            const dist = scroll.scrollHeight - scroll.scrollTop - scroll.clientHeight;
            jumpBtn.hidden = dist < 120;
          }, { passive: true });
          shell.append(scroll, jumpBtn);

          // Bottom-Pinned Reply Composer + Queued Follow-Up Banner
          if (writable && th.agentID) {
            const comp = el('div', null, 'ob-composer-pinned');
            const queuedOpts = (state.obOptimisticMsgs || []).filter(o => o.threadId === threadId && o.status === 'queued');
            if (queuedOpts.length) {
              const qLast = queuedOpts[queuedOpts.length - 1];
              const qBanner = el('div', null, 'ob-queued-banner');
              const preview = String(qLast.text || '').replace(/\s+/g, ' ').slice(0, 80);
              qBanner.append(el('span', '⏱', 'ob-qb-tag'), el('span', preview, 'ob-qb-text'), el('span', queuedOpts.length > 1 ? `Queued (${queuedOpts.length})` : 'Queued', 'ob-qb-tag'));
              comp.append(qBanner);
            }
            const delivEl = el('div');
            const row = el('div', null, 'ob-composer-row');
            const ta = el('textarea', null, 'input');
            ta.rows = 1;
            ta.placeholder = `Reply to ${obAgentName(th.agentID, instId)}… (Enter to send, Shift+Enter newline)`;
            composerInputRef = ta;
            const sendBtn = el('button', 'Send', 'btn capsule prominent sm'); sendBtn.type = 'button';
            const doSend = async () => {
              const text = ta.value.trim(); if (!text) return;
              const clientMessageId = `cli-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
              ta.value = '';
              sendBtn.disabled = true;
              const optEntry = {
                clientMessageId,
                threadId,
                author: 'user',
                text,
                status: 'queued',
                createdAt: new Date().toISOString(),
                createdMs: Date.now(),
              };
              state.obOptimisticMsgs = [...(state.obOptimisticMsgs || []), optEntry];
              renderOpenBotReader();
              const res = await obMutate(instId, `agents/${encodeURIComponent(th.agentID)}/messages`, { text, threadId, clientMessageId }, 'Message sent');
              sendBtn.disabled = false;
              if (!res) {
                state.obOptimisticMsgs = (state.obOptimisticMsgs || []).filter(o => o.clientMessageId !== clientMessageId);
                renderOpenBotReader();
                return;
              }
              const did = res?.deliveryId || res?.deliveries?.[0]?.id;
              if (res.status) optEntry.status = String(res.status).toLowerCase();
              if (did) optEntry.deliveryId = did;
              renderOpenBotReader();
              obStartPendingPoll(instId, th.agentID, threadId);
              if (did) {
                obStopDeliveryPoll();
                const dCard = el('div', null, 'ob-delivery-inline');
                const drawD = d => {
                  dCard.classList.toggle('err', Boolean(d.error));
                  dCard.textContent = d.error ? `Error: ${d.error}` : (d.answer || d.replyText || `Delivery ${d.status || 'queued'}…`);
                };
                drawD({ status: res.status || 'queued' });
                delivEl.replaceChildren(dCard);
                state.obDeliveryPollId = setInterval(async () => {
                  try {
                    const d = await api(`connectors/${encodeURIComponent(instId)}/agents/${encodeURIComponent(th.agentID)}/deliveries/${encodeURIComponent(did)}`);
                    drawD(d);
                    const st = String(d.status || '').toLowerCase();
                    if (['completed', 'succeeded', 'delivered', 'failed', 'error', 'cancelled'].includes(st)) {
                      obStopDeliveryPoll();
                      await obRefreshPendingAndThread(instId, th.agentID, threadId);
                    }
                  } catch (_) { obStopDeliveryPoll(); }
                }, 1200);
              }
            };
            sendBtn.addEventListener('click', doSend);
            ta.addEventListener('keydown', e => {
              if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); doSend(); }
            });
            row.append(ta, sendBtn);
            comp.append(delivEl, row);
            shell.append(comp);
          }

          const fsOv = byId('ob-fs-overlay');
          if (isFs && fsOv) {
            fsOv.hidden = false;
            document.body.style.overflow = 'hidden';
            fsOv.replaceChildren(shell);
            host.replaceChildren();
          } else {
            if (fsOv && !fsOv.hidden) { fsOv.hidden = true; fsOv.replaceChildren(); document.body.style.overflow = ''; }
            host.replaceChildren(shell);
          }
          requestAnimationFrame(() => { scroll.scrollTop = scroll.scrollHeight; });
          return;
        }

        if (state.obRunDetailLoading) {
          renderSkeletonCards(host, 2);
          return;
        }
        if (state.obSelectedId && String(state.obSelectedId).startsWith('run:') && state.obSelectedRunDetail) {
          const rd = state.obSelectedRunDetail;
          const rn = rd.run || {};
          const instId = rd._instanceId;
          const wrap = el('div', null, 'ob-reader-inner');
          const bBar = el('div', null, 'ob-back-bar');
          const bBtn = el('button', '← Back', 'btn ghost sm nav-back-btn'); bBtn.type = 'button';
          bBtn.addEventListener('click', popNav);
          bBar.append(bBtn);
          wrap.append(bBar);

          const head = el('div', null, 'ob-reader-head');
          const tCol = el('div');
          tCol.append(el('h3', 'Run Output & Flow Steps', 'ob-reader-title'), el('div', rn.id || '', 'dim mono'));
          head.append(tCol, stInline(rn.status || 'unknown', obRunTone(rn.status)));
          wrap.append(head);

          if (rd._error) {
            wrap.append(el('div', rd._error, 'ob-run-err'));
            host.replaceChildren(wrap);
            return;
          }
          wrap.append(obMetaGrid([
            ['Kind', rn.runKind || 'scheduled'],
            ['Source', rn.runSource || '-'],
            ['Started', rn.createdAt ? relTime(rn.createdAt) : '-'],
            ['Missed', rn.missedCount != null ? String(rn.missedCount) : '0'],
          ]));
          if (rd.threadID) {
            const jBtn = el('button', 'Open Linked Thread →', 'btn capsule prominent sm'); jBtn.type = 'button';
            jBtn.addEventListener('click', () => openOpenBotThread(instId, rd.threadID, 'Run'));
            wrap.append(jBtn);
          }
          if (rn.error) wrap.append(el('pre', rn.error, 'ob-run-err'));
          const steps = Array.isArray(rd.flowSteps) ? rd.flowSteps : [];
          wrap.append(el('div', `Flow Steps (${steps.length})`, 'ob-section-lbl'));
          if (!steps.length) wrap.append(el('div', 'No flow steps recorded for this run.', 'dim'));
          steps.forEach(st => {
            const card = el('div', null, 'ob-step-card');
            const sh = el('div', null, 'ob-row-head');
            const agBtn = el('button', st.agentName || obAgentName(st.agentID, instId), 'ob-agent-link'); agBtn.type = 'button';
            agBtn.addEventListener('click', () => obGoToAgent(st.agentID, instId, 'Run'));
            sh.append(agBtn, stInline(st.status || 'unknown', obRunTone(st.status)));
            card.append(sh);
            if (st.input) card.append(el('div', 'Input', 'ob-meta-k'), el('pre', st.input, 'ob-prompt'));
            if (st.output) card.append(el('div', 'Output', 'ob-meta-k'), renderMarkdownSafe(st.output));
            if (st.error) card.append(el('pre', st.error, 'ob-run-err'));
            wrap.append(card);
          });
          host.replaceChildren(wrap);
          return;
        }

        if (state.obView === 'overview' || state.obView === 'usage') {
          const insts = obSelectedInsts();
          const wrap = el('div', null, 'ob-reader-inner');
          wrap.append(el('h3', state.obView === 'usage' ? 'Cost & Telemetry Notes' : 'Transport & Security', 'ob-reader-title'));
          wrap.append(el('p', 'Arisoo uses OpenBot’s official Local HTTP Automation API (POST) when unlocked and enabled, falling back to strictly read-only WAL-aware SQLite inspection. Env/header secret values and webhook tokens are never read or returned.', 'muted'));
          insts.forEach(inst => {
            const ov = state.obOverviews?.get?.(inst.id);
            const cs = obControlState(inst, ov);
            const httpLive = ov?.httpAPIConnected === true || inst.httpAPIConnected === true || inst.mode === 'http_api';
            wrap.append(obMetaGrid([
              ['Instance', inst.displayName || inst.id],
              ['Transport', httpLive ? 'HTTP API Live' : (inst.mode || 'SQLite RO')],
              ['Control State', el('span', obControlLabel(cs), 'ob-badge ' + obControlTone(cs))],
              ['Mutations', obInstanceWritable(inst) ? 'Enabled' : 'Disabled'],
              ['Agents', ov?.counts?.agents != null ? String(ov.counts.agents) : '-'],
              ['Routines', ov?.counts?.routines != null ? `${ov.counts.activeRoutines ?? 0}/${ov.counts.routines}` : '-'],
            ]));
          });
          host.replaceChildren(wrap);
          return;
        }

        if (state.obView === 'threads') {
          emptyBox(host, 'Select a thread', 'Tap any thread to read messages, tool activities, context usage, and reply.');
          return;
        }

        if (state.obView === 'mcp') {
          const servers = obAllMcpServers();
          const srv = servers.find(s => `${s._instanceId}:${s.id}` === state.obSelectedId) || servers[0];
          if (!srv) { emptyBox(host, 'No MCP server selected', 'Pick an MCP server to inspect transport, redacted key names, and ACLs.'); return; }
          state.obSelectedId = `${srv._instanceId}:${srv.id}`;
          const mcpData = state.obMcps?.get?.(srv._instanceId) || {};
          const caps = mcpData.capabilities || {};
          const inst = obGetInst(srv._instanceId);
          const canEditACL = caps.canEditACL !== false && obInstanceWritable(inst);
          const canTest = caps.canTestServer !== false;

          const wrap = el('div', null, 'ob-reader-inner');
          const head = el('div', null, 'ob-reader-head');
          const tCol = el('div'); tCol.append(el('h3', srv.name || srv.id, 'ob-reader-title'), el('div', srv.id, 'dim mono'));
          const hActions = el('div', null, 'ob-act-bar');
          hActions.append(el('span', srv.enabled ? 'enabled' : 'disabled', 'ob-badge ' + (srv.enabled ? 'ok' : '')));
          const testBtn = el('button', 'Test Connection', 'btn capsule sm'); testBtn.type = 'button';
          testBtn.disabled = !canTest;
          const srvKey = `${srv._instanceId}:${srv.id}`;
          const testHost = el('div');
          const renderTestRes = tr => {
            if (!tr) { testHost.replaceChildren(); return; }
            if (tr.loading) { testHost.replaceChildren(el('div', 'Probing MCP server…', 'ob-test-result')); return; }
            const box = el('div', null, 'ob-test-result ' + (tr.ok ? 'ok' : 'err'));
            box.textContent = tr.ok
              ? `OK · ${tr.latencyMs ?? '?'}ms · ${tr.toolCount ?? '?'} tools${tr.serverName ? ' · ' + tr.serverName : ''}${tr.serverVersion ? ' v' + tr.serverVersion : ''}`
              : `Failed: ${tr.error || 'unknown error'}`;
            testHost.replaceChildren(box);
          };
          renderTestRes(state.obMcpTestResults.get(srvKey));
          testBtn.addEventListener('click', async () => {
            testBtn.disabled = true;
            state.obMcpTestResults.set(srvKey, { loading: true });
            renderTestRes({ loading: true });
            try {
              const res = await api(`connectors/${encodeURIComponent(srv._instanceId)}/mcp-servers/${encodeURIComponent(srv.id)}/test`, {
                method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}',
              });
              state.obMcpTestResults.set(srvKey, res);
              renderTestRes(res);
            } catch (err) {
              const fail = { ok: false, error: err?.message || 'Test failed' };
              state.obMcpTestResults.set(srvKey, fail);
              renderTestRes(fail);
            } finally { testBtn.disabled = false; }
          });
          hActions.append(testBtn);
          head.append(tCol, hActions);
          wrap.append(head, testHost);

          if (srv.staleBinaryWarning) {
            const warn = el('div', null, 'ob-banner');
            warn.append(el('strong', 'Stale binary warning: '), el('span', srv.staleBinaryWarning));
            wrap.append(warn);
          }
          const cmdVal = el('span', srv.command || '-', 'ob-meta-v mono-scroll');
          cmdVal.title = srv.command || '';
          const urlVal = el('span', srv.url || '-', 'ob-meta-v mono-scroll');
          urlVal.title = srv.url || '';
          const mcpGrid = obMetaGrid([
            ['Transport', srv.transport || '-'],
            ['Instance', srv._instanceName],
            ['Everyone', srv.everyone || 'none'],
            ['Allowed Agents', String(srv.allowedAgentIDs?.length || 0)],
          ]);
          const cmdCell = el('div', null, 'ob-meta-cell full');
          cmdCell.append(el('span', 'Command', 'ob-meta-k'), cmdVal);
          mcpGrid.append(cmdCell);
          if (srv.url) {
            const urlCell = el('div', null, 'ob-meta-cell full');
            urlCell.append(el('span', 'URL', 'ob-meta-k'), urlVal);
            mcpGrid.append(urlCell);
          }
          wrap.append(mcpGrid);
          if (srv.args?.length) {
            wrap.append(el('div', 'Arguments', 'ob-section-lbl'), el('pre', srv.args.join(' '), 'ob-prompt'));
          }
          const envKeys = srv.envKeys || [];
          const hdrKeys = srv.headerKeys || [];
          wrap.append(el('div', 'Redacted Keys (names only)', 'ob-section-lbl'));
          const keyRow = el('div', null, 'ob-badges');
          if (!envKeys.length && !hdrKeys.length) keyRow.append(el('span', 'None', 'dim'));
          envKeys.forEach(k => keyRow.append(el('span', `env:${k}`, 'ob-badge')));
          hdrKeys.forEach(k => keyRow.append(el('span', `hdr:${k}`, 'ob-badge')));
          wrap.append(keyRow);

          // Interactive Access Control (ACL) Panel
          const aclPanel = el('div', null, 'ob-acl-controls');
          aclPanel.append(el('div', 'Access Control (ACL)', 'ob-section-lbl'));
          let curEveryone = ['none', 'use', 'manage'].includes(srv.everyone) ? srv.everyone : 'none';
          const curAgents = new Set(srv.allowedAgentIDs || []);
          const evSeg = el('div', null, 'capsule-group seg');
          const evLbl = el('div', 'Everyone level', 'ob-meta-k');
          ['none', 'use', 'manage'].forEach(lvl => {
            const b = el('button', lvl, 'cap-btn' + (curEveryone === lvl ? ' active' : ''));
            b.type = 'button'; b.disabled = !canEditACL;
            b.addEventListener('click', () => {
              curEveryone = lvl;
              evSeg.querySelectorAll('button').forEach(x => x.classList.toggle('active', x.textContent === lvl));
            });
            evSeg.append(b);
          });
          const instAgents = state.obAgents.filter(a => a._instanceId === srv._instanceId);
          const agLbl = el('div', 'Per-agent allowlist', 'ob-meta-k');
          const chipsWrap = el('div', null, 'ob-acl-chips');
          if (!instAgents.length) chipsWrap.append(el('span', 'No agents loaded for this instance.', 'dim'));
          instAgents.forEach(ag => {
            const ch = el('button', ag.name || ag.id, 'ob-acl-chip' + (curAgents.has(ag.id) ? ' on' : ''));
            ch.type = 'button'; ch.disabled = !canEditACL;
            ch.addEventListener('click', () => {
              if (curAgents.has(ag.id)) curAgents.delete(ag.id);
              else curAgents.add(ag.id);
              ch.classList.toggle('on', curAgents.has(ag.id));
            });
            chipsWrap.append(ch);
          });
          aclPanel.append(evLbl, evSeg, agLbl, chipsWrap);
          if (canEditACL) {
            const saveAcl = el('button', 'Save ACL', 'btn capsule prominent sm'); saveAcl.type = 'button';
            saveAcl.style.alignSelf = 'flex-start';
            saveAcl.addEventListener('click', async () => {
              saveAcl.disabled = true;
              const res = await obMutate(srv._instanceId, `mcp-servers/${encodeURIComponent(srv.id)}/access`, {
                everyone: curEveryone,
                agents: [...curAgents],
              }, 'MCP ACL saved');
              saveAcl.disabled = false;
              if (res) {
                srv.everyone = curEveryone;
                srv.allowedAgentIDs = [...curAgents];
                const rawSrv = (mcpData.servers || []).find(x => x.id === srv.id);
                if (rawSrv) { rawSrv.everyone = curEveryone; rawSrv.allowedAgentIDs = [...curAgents]; }
                renderOpenBotWorkspace();
              }
            });
            aclPanel.append(saveAcl);
          } else {
            aclPanel.append(el('div', caps.note || 'Read-only policy — enable allow_mutations to edit ACLs.', 'dim'));
          }
          wrap.append(aclPanel);
          host.replaceChildren(wrap);
          return;
        }

        if (state.obView === 'agents') {
          const list = obFilteredAgents();
          const ag = list.find(a => `${a._instanceId}:${a.id}` === state.obSelectedId) || list[0];
          if (!ag) { emptyBox(host, 'No agent selected', 'Pick an agent from the list to inspect model, instructions, and controls.'); return; }
          state.obSelectedId = `${ag._instanceId}:${ag.id}`;
          const inst = obGetInst(ag._instanceId);
          const writable = obInstanceWritable(inst, ag.id);
          const wrap = el('div', null, 'ob-reader-inner');
          const head = el('div', null, 'ob-reader-head');
          const tCol = el('div'); tCol.append(el('h3', ag.name || ag.id, 'ob-reader-title'), el('div', ag.id, 'dim mono'));
          const actRow = el('div', null, 'ob-act-bar');
          const fltBtn = el('button', 'Routines', 'btn capsule prominent sm'); fltBtn.type = 'button';
          fltBtn.addEventListener('click', () => { state.obAgentFilter = ag.id; state.obView = 'routines'; if (sheetState?.kind === 'ob-reader') closeSheet(true); renderOpenBotWorkspace(); });
          const copyId = el('button', 'Copy ID', 'btn capsule sm'); copyId.type = 'button';
          copyId.addEventListener('click', () => copyText(ag.id, 'Copied agent ID'));
          actRow.append(fltBtn, copyId);
          if (writable) {
            const setBtn = el('button', 'Settings', 'btn capsule sm'); setBtn.type = 'button';
            setBtn.addEventListener('click', () => openAgentEditDrawer(ag, 'settings'));
            const profBtn = el('button', 'Profile', 'btn capsule sm'); profBtn.type = 'button';
            profBtn.addEventListener('click', () => openAgentEditDrawer(ag, 'profile'));
            const mateBtn = el('button', '+ Teammate', 'btn capsule sm'); mateBtn.type = 'button';
            mateBtn.addEventListener('click', () => openCreateTeammateDrawer(ag));
            actRow.append(setBtn, profBtn, mateBtn);
          }
          head.append(tCol, actRow);
          wrap.append(head);

          const badges = el('div', null, 'ob-badges');
          if (ag.reasoningEffort) badges.append(el('span', `effort:${ag.reasoningEffort}`, 'ob-badge accent'));
          if (ag.memoryEnabled) badges.append(el('span', 'memory', 'ob-badge ok'));
          if (ag.computerUse) badges.append(el('span', 'computerUse', 'ob-badge warn'));
          if (ag.accessMode) badges.append(el('span', ag.accessMode, 'ob-badge'));
          if (ag.notifications) badges.append(el('span', 'notifications', 'ob-badge'));
          if (badges.childNodes.length) wrap.append(badges);

          const assigned = state.obRoutines.filter(r => r._instanceId === ag._instanceId && r.agentID === ag.id);
          wrap.append(obMetaGrid([
            ['Model', ag.model || '-'],
            ['Provider', ag.provider || '-'],
            ['Workspace', ag.workspace || '-'],
            ['MCP Servers', ag.mcpCount != null ? String(ag.mcpCount) : '-'],
            ['Active Routines', String(ag.activeRoutineCount ?? assigned.filter(r => r.active).length)],
            ['Total Runs', String(ag.totalRunCount ?? 0)],
            ['Last Active', ag.lastActiveAt || ag.updatedAt ? relTime(ag.lastActiveAt || ag.updatedAt) : '-'],
            ['Transport', writable ? 'HTTP API Live' : (ag._mode || 'read-only')],
          ]));
          if (ag.backupModels?.length) {
            wrap.append(el('div', 'Backup Models', 'ob-section-lbl'));
            const bm = el('div', null, 'ob-badges');
            ag.backupModels.forEach(b => bm.append(el('span', `${b.provider ? b.provider + '/' : ''}${b.model || ''}${b.reasoningEffort ? ' (' + b.reasoningEffort + ')' : ''}`, 'ob-badge')));
            wrap.append(bm);
          }
          if (ag.title || ag.description) {
            wrap.append(el('div', 'Profile', 'ob-section-lbl'), el('div', ag.description || ag.title, 'ob-prompt'));
          }

          if (writable) {
            const taskBox = el('div', null, 'ob-panel');
            taskBox.append(el('h4', 'Run Ad-Hoc Task', 'ob-panel-title'));
            const ta = el('textarea', null, 'input'); ta.placeholder = 'Send a direct prompt to this agent…'; ta.style.minHeight = '76px';
            const delivEl = el('div');
            const bar = el('div', null, 'ob-act-bar');
            const sendBtn = el('button', 'Send Task', 'btn capsule prominent sm'); sendBtn.type = 'button';
            let clearArmed = false;
            const clrBtn = el('button', 'Clear Context', 'btn capsule sm'); clrBtn.type = 'button';
            clrBtn.addEventListener('click', async () => {
              if (!clearArmed) { clearArmed = true; clrBtn.textContent = 'Confirm Clear'; clrBtn.classList.add('danger'); return; }
              clearArmed = false; clrBtn.textContent = 'Clear Context'; clrBtn.classList.remove('danger');
              await obMutate(ag._instanceId, `agents/${encodeURIComponent(ag.id)}/context/clear`, {}, 'Agent context cleared');
            });
            sendBtn.addEventListener('click', async () => {
              const text = ta.value.trim(); if (!text) return;
              sendBtn.disabled = true;
              const res = await obMutate(ag._instanceId, `agents/${encodeURIComponent(ag.id)}/messages`, { text }, 'Task queued');
              sendBtn.disabled = false;
              if (!res?.deliveryId) return;
              ta.value = '';
              obStopDeliveryPoll();
              const dCard = el('div', null, 'ob-delivery');
              const renderDeliv = d => {
                dCard.replaceChildren(
                  el('strong', `Delivery ${d.status || 'queued'}`),
                  el('div', d.answer || d.error || 'Waiting for agent response…', d.error ? 'err-text mono' : 'muted')
                );
              };
              renderDeliv({ status: res.status || 'queued' });
              delivEl.replaceChildren(dCard);
              state.obDeliveryPollId = setInterval(async () => {
                try {
                  const d = await api(`connectors/${encodeURIComponent(ag._instanceId)}/agents/${encodeURIComponent(ag.id)}/deliveries/${encodeURIComponent(res.deliveryId)}`);
                  renderDeliv(d);
                  if (['completed', 'succeeded', 'delivered', 'failed', 'error', 'cancelled'].includes(String(d.status || '').toLowerCase())) {
                    obStopDeliveryPoll();
                  }
                } catch (_) { obStopDeliveryPoll(); }
              }, 1500);
            });
            bar.append(sendBtn, clrBtn);
            taskBox.append(ta, bar, delivEl);
            wrap.append(taskBox);
          }

          const pendWrap = el('div');
          const instWrap = el('div');
          wrap.append(pendWrap, instWrap);
          const agThreads = state.obThreads.filter(th => th._instanceId === ag._instanceId && th.agentID === ag.id).slice(0, 10);
          if (agThreads.length) {
            wrap.append(el('div', `Recent Threads (${agThreads.length})`, 'ob-section-lbl'));
            agThreads.forEach(th => {
              const tid = th.threadID || th.id;
              const c = el('button', null, 'ob-click-card'); c.type = 'button';
              const top = el('div', null, 'ob-row-head');
              top.append(el('span', th.title || tid, 'ob-row-title'), el('span', th.outcome || 'open', 'ob-badge ' + obRunTone(th.outcome)));
              c.append(top, el('div', `${th.origin || '-'} · ${th.messageCount ?? 0} msgs · ${relTime(th.updatedAt)}`, 'conn-item-meta'));
              c.addEventListener('click', () => openOpenBotThread(ag._instanceId, tid, ag.name || 'Agent'));
              wrap.append(c);
            });
          }
          wrap.append(el('div', `Assigned Routines (${assigned.length})`, 'ob-section-lbl'));
          if (!assigned.length) wrap.append(el('div', 'No routines assigned to this agent.', 'dim'));
          else assigned.forEach(rt => {
            const row = el('button', null, 'ob-row'); row.type = 'button';
            const rh = el('div', null, 'ob-row-head');
            rh.append(el('span', rt.name || rt.id, 'ob-row-title'), obSparkline(rt.recentStatuses));
            row.append(rh, el('div', `${rt.active ? 'active' : 'paused'} · ${obFormatSchedule(rt)}`, 'ob-row-meta'));
            row.addEventListener('click', () => { state.obView = 'routines'; state.obSelectedId = `${rt._instanceId}:${rt.id}`; renderOpenBotWorkspace(); });
            wrap.append(row);
          });
          host.replaceChildren(wrap);
          if (inst?.mode === 'http_api') obLoadAgentExtras(ag, instWrap, pendWrap);
          return;
        }

        // Routines & Runs reader
        const list = obFilteredRoutines();
        const rt = list.find(r => `${r._instanceId}:${r.id}` === state.obSelectedId) || list[0];
        if (!rt) { emptyBox(host, 'No routine selected', 'Select a routine to inspect its prompt, sparkline, and run history.'); return; }
        state.obSelectedId = `${rt._instanceId}:${rt.id}`;
        const inst = obGetInst(rt._instanceId);
        const writable = obInstanceWritable(inst, rt.agentID);
        const wrap = el('div', null, 'ob-reader-inner');
        const head = el('div', null, 'ob-reader-head');
        const tCol = el('div'); tCol.append(el('h3', rt.name || rt.id, 'ob-reader-title'), el('div', rt.id, 'dim mono'));
        const actBar = el('div', null, 'ob-act-bar');
        const copyBtn = el('button', 'Copy Prompt', 'btn capsule prominent sm'); copyBtn.type = 'button';
        copyBtn.addEventListener('click', async () => {
          const ok = await copyText(rt.instruction || '', 'Prompt copied');
          if (ok) {
            copyBtn.textContent = 'Copied!';
            copyBtn.classList.add('ob-copied');
            clearTimeout(copyBtn._ct);
            copyBtn._ct = setTimeout(() => { copyBtn.textContent = 'Copy Prompt'; copyBtn.classList.remove('ob-copied'); }, 1600);
          }
        });
        actBar.append(copyBtn);
        if (writable) {
          const runBtn = el('button', 'Run Now', 'btn capsule prominent sm'); runBtn.type = 'button';
          runBtn.addEventListener('click', async () => {
            runBtn.disabled = true;
            const res = await obMutate(rt._instanceId, `routines/${encodeURIComponent(rt.id)}/trigger`, { agentID: rt.agentID }, 'Routine triggered');
            runBtn.disabled = false;
            if (res) loadOpenBotWorkspace();
          });
          const togBtn = el('button', rt.active ? 'Pause' : 'Resume', 'btn capsule sm'); togBtn.type = 'button';
          togBtn.addEventListener('click', async () => {
            togBtn.disabled = true;
            const res = await obMutate(rt._instanceId, `routines/${encodeURIComponent(rt.id)}`, { agentID: rt.agentID, active: !rt.active }, rt.active ? 'Routine paused' : 'Routine resumed');
            togBtn.disabled = false;
            if (res) loadOpenBotWorkspace();
          });
          const editBtn = el('button', 'Edit', 'btn capsule sm'); editBtn.type = 'button';
          editBtn.addEventListener('click', () => openRoutineDrawer(rt, rt._instanceId));
          let delArmed = false;
          const delBtn = el('button', 'Delete', 'btn capsule sm'); delBtn.type = 'button';
          delBtn.addEventListener('click', async () => {
            if (!delArmed) { delArmed = true; delBtn.textContent = 'Confirm Delete'; delBtn.classList.add('danger'); return; }
            delBtn.disabled = true;
            const res = await obMutate(rt._instanceId, `routines/${encodeURIComponent(rt.id)}/delete`, { agentID: rt.agentID }, 'Routine deleted');
            if (res) {
              const listHost = byId('ob-list');
              const savedScroll = listHost ? listHost.scrollTop : 0;
              if (sheetState?.kind === 'ob-reader') closeSheet(true);
              const before = obFilteredRoutines();
              const idx = before.findIndex(x => x._instanceId === rt._instanceId && x.id === rt.id);
              state.obRoutines = state.obRoutines.filter(x => !(x._instanceId === rt._instanceId && x.id === rt.id));
              const after = obFilteredRoutines();
              const nextRt = after[Math.min(Math.max(0, idx), after.length - 1)] || null;
              state.obSelectedId = nextRt ? `${nextRt._instanceId}:${nextRt.id}` : null;
              renderOpenBotWorkspace();
              if (listHost) listHost.scrollTop = savedScroll;
            }
            else delBtn.disabled = false;
          });
          actBar.append(runBtn, togBtn, editBtn, delBtn);
        }
        head.append(tCol, actBar);
        wrap.append(head);

        const agBtn = el('button', obAgentName(rt.agentID, rt._instanceId), 'ob-agent-link'); agBtn.type = 'button';
        agBtn.title = 'Open Agent profile';
        agBtn.addEventListener('click', () => obGoToAgent(rt.agentID, rt._instanceId, 'Routines'));
        wrap.append(obMetaGrid([
          ['Agent', agBtn],
          ['Instance', rt._instanceName],
          ['Schedule', obFormatSchedule(rt)],
          ['Timezone', rt.timezone || 'UTC'],
          ['Missed Policy', rt.missedPolicy || '-'],
          ['Limit Policy', rt.limitPolicy || '-'],
          ['Last Status', rt.lastRunStatus || '-'],
          ['Last Run', rt.lastRunAt ? relTime(rt.lastRunAt) : '-'],
        ]));
        const spRow = el('div', null, 'ob-panel');
        const spHead = el('div', null, 'ob-panel-head');
        spHead.append(el('span', 'Last 14 Runs', 'ob-section-lbl'), obSparkline(rt.recentStatuses));
        spRow.append(spHead);
        if (rt.lastRunError) spRow.append(el('pre', rt.lastRunError, 'ob-run-err'));
        wrap.append(spRow);

        wrap.append(el('div', 'Prompt / Instruction', 'ob-section-lbl'), el('pre', rt.instruction || '(No prompt instruction recorded)', 'ob-prompt'));

        if (rt.webhooks?.length) {
          wrap.append(el('div', `Webhooks (Redacted · ${rt.webhooks.length})`, 'ob-section-lbl'));
          rt.webhooks.forEach(wh => {
            const c = el('div', null, 'conn-item');
            c.append(el('div', wh.eventType || wh.routeID || 'webhook', 'conn-item-head'), el('div', wh.url || wh.routeID || '-', 'conn-item-meta'));
            wrap.append(c);
          });
        }

        const rtRuns = state.obRuns
          .filter(rn => rn._instanceId === rt._instanceId && rn.routineID === rt.id)
          .slice()
          .sort((a, b) => String(b.createdAt || '').localeCompare(String(a.createdAt || '')));
        wrap.append(el('div', `Run History (${rtRuns.length})`, 'ob-section-lbl'));
        if (!rtRuns.length) {
          wrap.append(el('div', 'No recorded runs for this routine yet.', 'dim'));
        } else {
          rtRuns.slice(0, 25).forEach(rn => {
            const card = el('button', null, 'ob-click-card'); card.type = 'button';
            const top = el('div', null, 'ob-row-head');
            top.append(stInline(rn.status || 'unknown', obRunTone(rn.status)), el('span', rn.createdAt ? relTime(rn.createdAt) : '-', 'dim num'));
            const meta = [rn.runKind || 'scheduled', rn.runSource].filter(Boolean).join(' · ');
            card.append(top, el('div', meta + (rn.missedCount ? ` · missed ${rn.missedCount}` : '') + ' · Tap to inspect steps →', 'conn-item-meta'));
            if (rn.error) card.append(el('div', String(rn.error).slice(0, 140), 'ob-row-snip err-text'));
            card.addEventListener('click', () => openOpenBotRun(rt._instanceId, rn.id, rt.name || 'Routine'));
            wrap.append(card);
          });
        }
        host.replaceChildren(wrap);
      }

      function renderOpenBotWorkspace() {
        if (state.space === 'plugin-openbot') syncHashRoute(true);
        ['ob-view-tabs', 'ob-mobile-views'].forEach(tid => {
          byId(tid)?.querySelectorAll('button[data-obview]').forEach(b => {
            b.classList.toggle('active', b.dataset.obview === state.obView);
          });
        });
        const selInsts = obSelectedInsts();
        const anyWritable = selInsts.some(i => obInstanceWritable(i));
        const anyHttp = selInsts.some(i => i.httpAPIConnected === true || i.mode === 'http_api');
        const modeBadge = byId('ob-mode-badge');
        if (modeBadge) {
          modeBadge.textContent = anyWritable ? 'Live Controls Ready' : (anyHttp ? 'Read-Only Policy' : 'SQLite Read-Only');
          modeBadge.classList.toggle('live', anyWritable);
        }
        const newRtBtn = byId('ob-new-routine-btn');
        if (newRtBtn) newRtBtn.hidden = !(state.obView === 'routines' && anyWritable);

        const statusPills = byId('ob-status-pills');
        if (statusPills) {
          statusPills.hidden = state.obView !== 'routines';
          statusPills.querySelectorAll('button[data-obstatus]').forEach(b => {
            b.classList.toggle('active', b.dataset.obstatus === state.obStatusFilter);
          });
        }
        const usageDays = byId('ob-usage-days');
        if (usageDays) {
          usageDays.hidden = state.obView !== 'usage';
          usageDays.querySelectorAll('button[data-obdays]').forEach(b => {
            b.classList.toggle('active', Number(b.dataset.obdays) === Number(state.obUsageDays || 30));
          });
        }
        const agChip = byId('ob-agent-chip');
        if (agChip) {
          agChip.hidden = !state.obAgentFilter || state.obView !== 'routines';
          if (!agChip.hidden) agChip.textContent = `Filter: ${obAgentName(state.obAgentFilter)} ×`;
        }
        const mobLB = byId('ob-mobile-inst-lb');
        if (mobLB) {
          const opts = [{ value: 'all', label: `All Instances (${state.obInstances.length})` }];
          state.obInstances.forEach(inst => {
            opts.push({ value: inst.id, label: `${inst.displayName || inst.id}${inst.available ? '' : ' (offline)'}` });
          });
          mountListbox(mobLB, opts, state.obSelectedInstance, v => {
            state.obSelectedInstance = v || 'all';
            state.obSelectedId = null;
            renderOpenBotWorkspace();
          }, 'Instance');
        }
        const aoBtn = byId('ob-active-only');
        if (aoBtn) aoBtn.setAttribute('aria-checked', String(state.obActiveOnly || state.obStatusFilter === 'active'));
        const headings = { overview: 'Overview', routines: 'Routines & Runs', threads: 'Threads', agents: 'Agents', mcp: 'MCP & ACLs', usage: 'Usage & Costs' };
        const headEl = byId('ob-heading');
        if (headEl) headEl.textContent = headings[state.obView] || 'Routines & Runs';
        renderOpenBotInstances();

        const listEl = byId('ob-list');
        const countEl = byId('ob-count');
        if (!listEl) return;
        if (state.obLoading) {
          emptyBox(listEl, 'Loading OpenBot…', 'Reading overview, routines, runs, agents, MCP servers, and usage.');
          if (countEl) countEl.textContent = '';
          return;
        }
        if (state.obError) {
          if (state.obError.status === 403) {
            const box = el('div', null, 'empty-state');
            const ub = el('button', 'Unlock Session', 'btn capsule prominent sm'); ub.type = 'button';
            ub.addEventListener('click', () => openUnlockDrawer({ reason: 'Unlock this session to view OpenBot workspace.', onUnlocked: loadOpenBotWorkspace }));
            box.append(el('h3', 'OpenBot locked'), el('p', 'Private access is required to inspect OpenBot instances.'), ub);
            listEl.replaceChildren(box);
          } else {
            emptyBox(listEl, 'OpenBot unavailable', state.obError.message || 'Error', loadOpenBotWorkspace);
          }
          renderOpenBotReader();
          return;
        }
        if (!state.obInstances.length) {
          emptyBox(listEl, 'No OpenBot instances configured', 'Add [connectors.openbot] in arisoo.toml to connect an OpenBot instance.');
          if (countEl) countEl.textContent = '0';
          renderOpenBotReader();
          return;
        }

        if (state.obView === 'overview') {
          const insts = selInsts;
          const parts = [];
          const offInst = insts.find(i => obControlState(i, state.obOverviews?.get?.(i.id)) === 'local_scripts_off');
          if (offInst) {
            const ov = state.obOverviews?.get?.(offInst.id);
            const banner = el('div', null, 'ob-banner');
            const txt = el('div');
            txt.append(el('strong', 'Local Scripts Off: '), el('span', ov?.localScriptsHint || 'Enable Local scripts on an agent in OpenBot Settings to unlock live controls.'));
            banner.append(txt);
            parts.push(banner);
          }
          let totalAgs = 0, totalRts = 0, activeRts = 0, failedRuns = 0, staleMcps = 0, workflowsCnt = 0, threadsCnt = 0, memsCnt = 0, followUpsCnt = 0;
          const msgConns = [];
          const workflows = [];
          const threads = [];
          insts.forEach(inst => {
            const ov = state.obOverviews?.get?.(inst.id);
            const c = ov?.counts || {};
            totalAgs += c.agents ?? state.obAgents.filter(a => a._instanceId === inst.id).length;
            totalRts += c.routines ?? state.obRoutines.filter(r => r._instanceId === inst.id).length;
            activeRts += c.activeRoutines ?? state.obRoutines.filter(r => r._instanceId === inst.id && r.active).length;
            failedRuns += c.failedRuns ?? 0;
            staleMcps += c.staleMcpWarnings ?? 0;
            workflowsCnt += c.workflows ?? (ov?.workflows?.length || 0);
            threadsCnt += c.threads ?? (ov?.threads?.length || 0);
            memsCnt += ov?.agentMemoriesCount ?? c.agentMemories ?? 0;
            followUpsCnt += ov?.followUpsCount ?? c.followUps ?? 0;
            (ov?.messagingConnections || []).forEach(mc => msgConns.push({ ...mc, _inst: inst.displayName || inst.id }));
            (ov?.workflows || []).forEach(wf => workflows.push({ ...wf, _inst: inst.displayName || inst.id }));
            (ov?.threads || []).forEach(th => threads.push({ ...th, _inst: inst.displayName || inst.id }));
          });
          if (countEl) countEl.textContent = `${insts.length} instance${insts.length === 1 ? '' : 's'}`;
          const stats = el('div', null, 'ob-overview-stats');
          [
            ['Instances', insts.length],
            ['Agents', totalAgs],
            ['Active Routines', `${activeRts}/${totalRts}`],
            ['Failed Runs', failedRuns],
            ['Stale MCP', staleMcps],
            ['Workflows', workflowsCnt],
            ['Threads', threadsCnt],
            ['Memories', memsCnt],
            ['Follow-ups', followUpsCnt],
          ].forEach(([l, v]) => {
            const c = el('div', null, 'ob-stat-card');
            c.append(el('span', typeof v === 'number' ? fmtNum(v) : String(v), 'ob-stat-v'), el('span', l, 'ob-stat-l'));
            stats.append(c);
          });
          parts.push(stats);

          if (failedRuns > 0 || staleMcps > 0) {
            const qa = el('div', null, 'ob-quick-actions');
            if (failedRuns > 0) {
              const b = el('button', `Jump to ${failedRuns} Failed Run(s)`, 'btn capsule sm'); b.type = 'button';
              b.addEventListener('click', () => { state.obView = 'routines'; state.obStatusFilter = 'failed'; renderOpenBotWorkspace(); });
              qa.append(b);
            }
            if (staleMcps > 0) {
              const b = el('button', `Inspect ${staleMcps} Stale MCP Warning(s)`, 'btn capsule sm'); b.type = 'button';
              b.addEventListener('click', () => { state.obView = 'mcp'; renderOpenBotWorkspace(); });
              qa.append(b);
            }
            parts.push(qa);
          }

          insts.forEach(inst => {
            const ov = state.obOverviews?.get?.(inst.id);
            const cs = obControlState(inst, ov);
            const httpLive = ov?.httpAPIConnected === true || inst.httpAPIConnected === true || inst.mode === 'http_api';
            const c = el('div', null, 'ob-panel');
            const h = el('div', null, 'ob-panel-head');
            const badges = el('div', null, 'ob-badges');
            badges.append(
              el('span', httpLive ? 'HTTP API Live' : 'SQLite Read-Only', 'ob-badge ' + (httpLive ? 'ok' : '')),
              el('span', obControlLabel(cs), 'ob-badge ' + obControlTone(cs))
            );
            h.append(el('h4', inst.displayName || inst.id, 'ob-panel-title'), badges);
            c.append(h);
            if (inst.detail) c.append(el('div', inst.detail, 'dim mono'));
            parts.push(c);
          });

          if (msgConns.length) {
            const mp = el('div', null, 'ob-panel');
            mp.append(el('h4', `Messaging Connections (${msgConns.length})`, 'ob-panel-title'));
            msgConns.forEach(mc => {
              const r = el('div', null, 'ob-row-head');
              r.append(el('span', `${mc.provider || 'conn'} · ${mc.label || mc.id}`, 'ob-row-title'), el('span', mc.lastErrorCode ? `${mc.status} (${mc.lastErrorCode})` : (mc.status || '-'), 'ob-badge ' + (mc.lastErrorCode ? 'err' : (mc.status === 'enabled' ? 'ok' : ''))));
              mp.append(r);
            });
            parts.push(mp);
          }
          if (workflows.length) {
            const wp = el('div', null, 'ob-panel');
            wp.append(el('h4', `Workflows (${workflows.length})`, 'ob-panel-title'));
            workflows.forEach(wf => {
              const r = el('div', null, 'ob-row-head');
              r.append(el('span', wf.name || wf.id, 'ob-row-title'), el('span', wf.enabled ? 'enabled' : 'disabled', 'ob-badge ' + (wf.enabled ? 'ok' : '')));
              wp.append(r);
            });
            parts.push(wp);
          }
          const whReceipts = [];
          insts.forEach(inst => {
            (state.obOverviews?.get?.(inst.id)?.webhookReceipts || []).forEach(w => whReceipts.push({ ...w, _inst: inst.displayName || inst.id }));
          });
          if (whReceipts.length) {
            const whp = el('div', null, 'ob-panel');
            whp.append(el('h4', `Webhook Receipts (${whReceipts.length})`, 'ob-panel-title'));
            whReceipts.slice(0, 12).forEach(w => {
              const r = el('div', null, 'ob-row-head');
              r.append(el('span', `${w.eventType || w.ownerKind || 'webhook'} · ${w.routineID || w.id}`, 'ob-row-title'), el('span', w.status || '-', 'ob-badge ' + obRunTone(w.status)));
              whp.append(r);
            });
            parts.push(whp);
          }
          if (threads.length) {
            const tp = el('div', null, 'ob-panel');
            tp.append(el('h4', `Recent Threads (${Math.min(20, threads.length)})`, 'ob-panel-title'));
            threads.sort((a, b) => String(b.updatedAt || '').localeCompare(String(a.updatedAt || ''))).slice(0, 20).forEach(th => {
              const tid = th.threadID || th.id;
              const instId = insts.find(i => (i.displayName || i.id) === th._inst)?.id || insts[0]?.id;
              const card = el('button', null, 'ob-click-card'); card.type = 'button';
              const r = el('div', null, 'ob-row-head');
              const left = el('div'); left.style.minWidth = '0';
              left.append(el('div', th.title || tid, 'ob-row-title'), el('div', `${th.agentName || th.agentID || '-'} · ${th.origin || '-'} · ${relTime(th.updatedAt)}`, 'ob-row-meta'));
              r.append(left, el('span', th.outcome || 'open', 'ob-badge ' + obRunTone(th.outcome)));
              card.append(r);
              if (th.lastMessagePreview) card.append(el('div', th.lastMessagePreview, 'ob-row-snip'));
              card.addEventListener('click', () => openOpenBotThread(instId, tid, 'Overview'));
              tp.append(card);
            });
            parts.push(tp);
          }
          listEl.replaceChildren(...parts);
          renderOpenBotReader();
          return;
        }

        if (state.obView === 'threads') {
          const q = (state.obSearch || '').trim().toLowerCase();
          const list = state.obThreads.filter(th => {
            if (state.obSelectedInstance !== 'all' && th._instanceId !== state.obSelectedInstance) return false;
            if (!q) return true;
            return [th.title, th.id, th.threadID, th.agentName, th.agentID, th.lastMessagePreview, th.origin].some(v => String(v || '').toLowerCase().includes(q));
          });
          if (countEl) countEl.textContent = `${fmtNum(list.length)} thread${list.length === 1 ? '' : 's'}`;
          const nodes = [];
          const wInst = selInsts.find(i => obInstanceWritable(i));
          if (wInst) {
            const newChatBtn = el('button', '+ New Chat', 'btn capsule prominent sm'); newChatBtn.type = 'button';
            newChatBtn.style.alignSelf = 'flex-start';
            newChatBtn.addEventListener('click', () => {
              const ags = state.obAgents.filter(a => a._instanceId === wInst.id);
              const f = el('form', null, 'ob-form');
              let agId = ags[0]?.id || '';
              const agH = el('div'); mountListbox(agH, ags.map(a => ({ value: a.id, label: a.name || a.id })), agId, v => { agId = v; });
              const agF = el('div', null, 'field'); agF.append(el('span', 'Agent', 'kv-k'), agH);
              const msgIn = el('textarea', null, 'input'); msgIn.required = true; msgIn.placeholder = 'Start a new conversation…';
              const msgF = el('label', 'Message', 'field'); msgF.append(msgIn);
              const send = el('button', 'Send', 'btn prominent sm'); send.type = 'submit';
              f.append(agF, msgF, send);
              f.addEventListener('submit', async e => {
                e.preventDefault(); if (!agId) return; send.disabled = true;
                const res = await obMutate(wInst.id, `agents/${encodeURIComponent(agId)}/messages`, { text: msgIn.value.trim() }, 'Chat started');
                send.disabled = false;
                if (res) { closeDrawer(); loadOpenBotWorkspace(); }
              });
              openDrawer('New Chat', f);
            });
            nodes.push(newChatBtn);
          }
          if (!list.length) {
            emptyBox(listEl, 'No threads found', 'Agent conversations appear here once started.');
            if (nodes.length) listEl.prepend(...nodes);
            renderOpenBotReader();
            return;
          }
          list.forEach(th => {
            const tid = th.threadID || th.id;
            const key = `thread:${th._instanceId}:${tid}`;
            const row = el('button', null, 'ob-row' + (state.obSelectedId === key ? ' sel' : '')); row.type = 'button';
            const head = el('div', null, 'ob-row-head');
            head.append(el('span', th.title || tid, 'ob-row-title'), el('span', th.outcome || 'open', 'ob-badge ' + obRunTone(th.outcome)));
            const meta = el('div', null, 'ob-row-meta');
            if (th.agentID) {
              const agL = el('button', th.agentName || obAgentName(th.agentID, th._instanceId), 'ob-agent-link'); agL.type = 'button';
              agL.addEventListener('click', e => { e.stopPropagation(); obGoToAgent(th.agentID, th._instanceId, 'Threads'); });
              meta.append(agL, el('span', ' · '));
            }
            meta.append(el('span', `${th.origin || '-'} · ${th.messageCount ?? 0} msgs · ${relTime(th.updatedAt)}`));
            row.append(head, meta);
            if (th.lastMessagePreview) row.append(el('div', th.lastMessagePreview, 'ob-row-snip'));
            row.addEventListener('click', () => openOpenBotThread(th._instanceId, tid, 'Threads'));
            nodes.push(row);
          });
          listEl.replaceChildren(...nodes);
          renderOpenBotReader();
          return;
        }

        if (state.obView === 'mcp') {
          const servers = obAllMcpServers();
          if (countEl) countEl.textContent = `${fmtNum(servers.length)} server${servers.length === 1 ? '' : 's'}`;
          if (!servers.length) {
            emptyBox(listEl, 'No MCP servers found', 'Adjust search or Active Only filter.');
            renderOpenBotReader();
            return;
          }
          if (!state.obSelectedId || !servers.some(s => `${s._instanceId}:${s.id}` === state.obSelectedId)) {
            state.obSelectedId = `${servers[0]._instanceId}:${servers[0].id}`;
          }
          const srvNodes = servers.map(s => {
            const key = `${s._instanceId}:${s.id}`;
            const row = el('button', null, 'ob-row' + (state.obSelectedId === key ? ' sel' : '')); row.type = 'button';
            const head = el('div', null, 'ob-row-head');
            const badges = el('span', null, 'ob-badges');
            badges.append(el('span', s.transport || '-', 'ob-badge'), el('span', s.enabled ? 'on' : 'off', 'ob-badge ' + (s.enabled ? 'ok' : '')));
            if (s.staleBinaryWarning) badges.append(el('span', 'stale', 'ob-badge warn'));
            head.append(el('span', s.name || s.id, 'ob-row-title'), badges);
            const meta = [s.command || s.url || '-', s.everyone === 'use' ? 'everyone' : `${s.allowedAgentIDs?.length || 0} allowed`];
            if (s.envKeys?.length) meta.push(`env:${s.envKeys.join(',')}`);
            if (s.headerKeys?.length) meta.push(`hdr:${s.headerKeys.join(',')}`);
            row.append(head, el('div', meta.join(' · '), 'ob-row-meta'));
            if (s.staleBinaryWarning) row.append(el('div', s.staleBinaryWarning, 'ob-row-snip err-text'));
            row.addEventListener('click', () => {
              state.obSelectedId = key;
              listEl.querySelectorAll('.ob-row').forEach(r => r.classList.toggle('sel', r === row));
              renderOpenBotReader();
              if (isCompact()) openSheet(s.name || s.id, byId('ob-reader'), { borrow: true, restoreFocus: row, kind: 'ob-reader' });
            });
            return row;
          });

          const agents = state.obAgents.filter(a => selInsts.some(i => i.id === a._instanceId));
          const matrixPanel = el('div', null, 'ob-panel');
          matrixPanel.append(el('h4', 'Per-Agent MCP Access Matrix', 'ob-panel-title'));
          if (!agents.length) {
            matrixPanel.append(el('div', 'No agents available.', 'dim'));
          } else {
            const mw = el('div', null, 'ob-matrix-wrap');
            const tbl = el('table', null, 'dt');
            const hr = tbl.createTHead().insertRow();
            hr.append(el('th', 'Agent'));
            servers.slice(0, 12).forEach(s => hr.append(el('th', (s.name || s.id).slice(0, 14))));
            const tb = tbl.createTBody();
            agents.forEach(ag => {
              const tr = tb.insertRow();
              tr.append(el('td', ag.name || ag.id, 'mono'));
              servers.slice(0, 12).forEach(s => {
                const sameInst = s._instanceId === ag._instanceId;
                const allowed = sameInst && (s.everyone === 'use' || (s.allowedAgentIDs || []).includes(ag.id));
                const td = el('td', sameInst ? (allowed ? (s.everyone === 'use' ? 'All' : 'Allow') : '—') : 'n/a', 'ob-matrix-cell');
                if (allowed) td.style.color = 'var(--ok)';
                tr.append(td);
              });
            });
            mw.append(tbl);
            matrixPanel.append(mw);
          }
          listEl.replaceChildren(...srvNodes, matrixPanel);
          renderOpenBotReader();
          return;
        }

        if (state.obView === 'usage') {
          const days = Number(state.obUsageDays || 30);
          const wins = { '24h': { costUsd: 0, inputTokens: 0, outputTokens: 0, cacheReadTokens: 0, requestCount: 0 }, '7d': { costUsd: 0, inputTokens: 0, outputTokens: 0, cacheReadTokens: 0, requestCount: 0 }, '30d': { costUsd: 0, inputTokens: 0, outputTokens: 0, cacheReadTokens: 0, requestCount: 0 } };
          const agentMap = new Map();
          const modelMap = new Map();
          const skillMap = new Map();
          let turns = 0, userMsgs = 0, asstMsgs = 0, lastAt = null;
          selInsts.forEach(inst => {
            const u = state.obUsages?.get?.(inst.id);
            if (!u) return;
            ['24h', '7d', '30d'].forEach(k => {
              const w = u.windows?.[k]; if (!w) return;
              wins[k].costUsd += Number(w.costUsd || 0);
              wins[k].inputTokens += Number(w.inputTokens || 0);
              wins[k].outputTokens += Number(w.outputTokens || 0);
              wins[k].cacheReadTokens += Number(w.cacheReadTokens || 0);
              wins[k].requestCount += Number(w.requestCount || 0);
            });
            (u.byAgent || []).forEach(a => {
              const k = `${inst.id}:${a.agentID}`;
              const prev = agentMap.get(k) || { label: a.agentName || a.agentID, costUsd: 0, inputTokens: 0, outputTokens: 0, requestCount: 0 };
              prev.costUsd += Number(a.costUsd || 0); prev.inputTokens += Number(a.inputTokens || 0); prev.outputTokens += Number(a.outputTokens || 0); prev.requestCount += Number(a.requestCount || 0);
              agentMap.set(k, prev);
            });
            (u.byModel || []).forEach(m => {
              const k = `${m.provider || ''}/${m.model || '-'}`;
              const prev = modelMap.get(k) || { label: k, costUsd: 0, inputTokens: 0, outputTokens: 0, requestCount: 0 };
              prev.costUsd += Number(m.costUsd || 0); prev.inputTokens += Number(m.inputTokens || 0); prev.outputTokens += Number(m.outputTokens || 0); prev.requestCount += Number(m.requestCount || 0);
              modelMap.set(k, prev);
            });
            (u.topSkills || []).forEach(sk => {
              const prev = skillMap.get(sk.skill) || { skill: sk.skill, loads: 0, tokens: 0, costUsd: 0 };
              prev.loads += Number(sk.loads || 0); prev.tokens += Number(sk.tokens || 0); prev.costUsd += Number(sk.costUsd || 0);
              skillMap.set(sk.skill, prev);
            });
            if (u.recentActivity) {
              turns += Number(u.recentActivity.turns || 0);
              userMsgs += Number(u.recentActivity.userMessages || 0);
              asstMsgs += Number(u.recentActivity.assistantMessages || 0);
              if (u.recentActivity.lastOccurredAt && (!lastAt || u.recentActivity.lastOccurredAt > lastAt)) lastAt = u.recentActivity.lastOccurredAt;
            }
          });
          if (countEl) countEl.textContent = `${days}d window`;
          const kpiGrid = el('div', null, 'ob-overview-stats ob-usage-kpis');
          ['24h', '7d', '30d'].forEach(k => {
            const w = wins[k];
            const card = el('div', null, 'ob-stat-card');
            card.append(
              el('span', obFmtUsd(w.costUsd), 'ob-stat-v'),
              el('span', `${k} · ${fmtCompact(w.inputTokens + w.outputTokens)} tok · ${fmtNum(w.requestCount)} req`, 'ob-stat-l num')
            );
            kpiGrid.append(card);
          });
          const actCard = el('div', null, 'ob-stat-card');
          actCard.append(
            el('span', `${fmtNum(turns)} turns`, 'ob-stat-v'),
            el('span', `${fmtNum(userMsgs)} user · ${fmtNum(asstMsgs)} assistant${lastAt ? ' · ' + relTime(lastAt) : ''}`, 'ob-stat-l num')
          );
          kpiGrid.append(actCard);

          const byAg = [...agentMap.values()].sort((a, b) => (b.costUsd - a.costUsd) || (b.inputTokens - a.inputTokens));
          const byMd = [...modelMap.values()].sort((a, b) => (b.costUsd - a.costUsd) || (b.inputTokens - a.inputTokens));
          const skills = [...skillMap.values()].sort((a, b) => (b.loads - a.loads) || (b.tokens - a.tokens));

          const skPanel = el('div', null, 'ob-panel');
          skPanel.append(el('h4', `Top Loaded Skills (${skills.length})`, 'ob-panel-title'));
          if (!skills.length) skPanel.append(el('div', 'No skill loads recorded.', 'dim'));
          else {
            const sw = el('div', null, 'ob-matrix-wrap');
            const tbl = el('table', null, 'dt');
            const hr = tbl.createTHead().insertRow();
            ['Skill', 'Loads', 'Tokens', 'Cost'].forEach(h => hr.append(el('th', h)));
            const tb = tbl.createTBody();
            skills.slice(0, 20).forEach(sk => {
              const tr = tb.insertRow();
              tr.append(el('td', sk.skill, 'mono'), el('td', fmtNum(sk.loads), 'num'), el('td', fmtCompact(sk.tokens), 'num'), el('td', obFmtUsd(sk.costUsd), 'num'));
            });
            sw.append(tbl); skPanel.append(sw);
          }

          listEl.replaceChildren(
            kpiGrid,
            obBarSection('By Agent', byAg, r => r.label, r => `${obFmtUsd(r.costUsd)} · ${fmtCompact(r.inputTokens + r.outputTokens)}`),
            obBarSection('By Model', byMd, r => r.label, r => `${obFmtUsd(r.costUsd)} · ${fmtNum(r.requestCount)} req`),
            skPanel
          );
          renderOpenBotReader();
          return;
        }

        if (state.obView === 'agents') {
          const items = obFilteredAgents();
          if (countEl) countEl.textContent = `${fmtNum(items.length)} agent${items.length === 1 ? '' : 's'}`;
          if (!items.length) { emptyBox(listEl, 'No matching agents', 'Adjust search or instance filters.'); renderOpenBotReader(); return; }
          if (!state.obSelectedId || !items.some(a => `${a._instanceId}:${a.id}` === state.obSelectedId)) {
            state.obSelectedId = `${items[0]._instanceId}:${items[0].id}`;
          }
          listEl.replaceChildren(...items.map(a => {
            const key = `${a._instanceId}:${a.id}`;
            const row = el('button', null, 'ob-row' + (state.obSelectedId === key ? ' sel' : '')); row.type = 'button';
            const head = el('div', null, 'ob-row-head');
            head.append(el('span', a.name || a.id, 'ob-row-title'), el('span', a.model || a.provider || '', 'dim mono'));
            const rCnt = a.activeRoutineCount ?? state.obRoutines.filter(r => r._instanceId === a._instanceId && r.agentID === a.id && r.active).length;
            const meta = [a._instanceName, `${rCnt} active rt`];
            if (a.totalRunCount != null) meta.push(`${a.totalRunCount} runs`);
            if (a.workspace) meta.push(a.workspace.split('/').pop());
            const badges = el('div', null, 'ob-badges');
            if (a.reasoningEffort) badges.append(el('span', a.reasoningEffort, 'ob-badge accent'));
            if (a.memoryEnabled) badges.append(el('span', 'mem', 'ob-badge ok'));
            if (a.computerUse) badges.append(el('span', 'gui', 'ob-badge warn'));
            if (a.accessMode) badges.append(el('span', a.accessMode, 'ob-badge'));
            row.append(head, el('div', meta.join(' · '), 'ob-row-meta'));
            if (badges.childNodes.length) row.append(badges);
            if (a.title || a.description) row.append(el('div', a.title || a.description, 'ob-row-snip'));
            row.addEventListener('click', () => {
              state.obSelectedId = key;
              listEl.querySelectorAll('.ob-row').forEach(r => r.classList.toggle('sel', r === row));
              renderOpenBotReader();
              if (isCompact()) openSheet(a.name || a.id, byId('ob-reader'), { borrow: true, restoreFocus: row, kind: 'ob-reader' });
            });
            return row;
          }));
          renderOpenBotReader();
          return;
        }

        // Routines & Runs list
        const items = obFilteredRoutines();
        if (countEl) countEl.textContent = `${fmtNum(items.length)} routine${items.length === 1 ? '' : 's'}`;
        if (!items.length) { emptyBox(listEl, 'No matching routines', 'Adjust search, status pills, or instance filters.'); renderOpenBotReader(); return; }
        if (!state.obSelectedId || !items.some(r => `${r._instanceId}:${r.id}` === state.obSelectedId)) {
          state.obSelectedId = `${items[0]._instanceId}:${items[0].id}`;
        }
        listEl.replaceChildren(...items.map(rt => {
          const key = `${rt._instanceId}:${rt.id}`;
          const row = el('button', null, 'ob-row' + (state.obSelectedId === key ? ' sel' : '')); row.type = 'button';
          const head = el('div', null, 'ob-row-head');
          const left = el('span'); left.style.display = 'inline-flex'; left.style.alignItems = 'center'; left.style.gap = '7px'; left.style.minWidth = '0';
          left.append(el('span', null, 'ob-dot ' + (rt.active ? 'ok' : '')), el('span', rt.name || rt.id, 'ob-row-title'));
          const right = el('span'); right.style.display = 'inline-flex'; right.style.alignItems = 'center'; right.style.gap = '8px'; right.style.flexShrink = '0';
          right.append(obSparkline(rt.recentStatuses), el('span', rt.active ? 'active' : 'paused', 'dim mono'));
          head.append(left, right);
          const meta = el('div', null, 'ob-row-meta');
          const agLink = el('button', obAgentName(rt.agentID, rt._instanceId), 'ob-agent-link'); agLink.type = 'button';
          agLink.title = 'Open Agent profile';
          agLink.addEventListener('click', e => { e.stopPropagation(); obGoToAgent(rt.agentID, rt._instanceId, 'Routines'); });
          meta.append(agLink, el('span', ' · ' + obFormatSchedule(rt) + (state.obSelectedInstance === 'all' ? ' · ' + rt._instanceName : '')));
          row.append(head, meta);
          if (rt.lastRunError) row.append(el('div', rt.lastRunError, 'ob-row-snip err-text'));
          else if (rt.instruction) row.append(el('div', rt.instruction, 'ob-row-snip'));
          row.addEventListener('click', () => {
            state.obSelectedId = key;
            listEl.querySelectorAll('.ob-row').forEach(r => r.classList.toggle('sel', r === row));
            renderOpenBotReader();
            if (isCompact()) openSheet(rt.name || rt.id, byId('ob-reader'), { borrow: true, restoreFocus: row, kind: 'ob-reader' });
          });
          return row;
        }));
        renderOpenBotReader();
      }

      ['ob-view-tabs', 'ob-mobile-views'].forEach(tid => {
        byId(tid)?.querySelectorAll('button[data-obview]').forEach(b => b.addEventListener('click', () => {
          obStopDeliveryPoll();
          state.obView = b.dataset.obview;
          state.obSelectedId = null;
          state.obSelectedThreadDetail = null;
          state.obSelectedRunDetail = null;
          renderOpenBotWorkspace();
        }));
      });
      byId('ob-status-pills')?.querySelectorAll('button[data-obstatus]').forEach(b => b.addEventListener('click', () => {
        state.obStatusFilter = b.dataset.obstatus;
        state.obActiveOnly = b.dataset.obstatus === 'active';
        renderOpenBotWorkspace();
      }));
      byId('ob-usage-days')?.querySelectorAll('button[data-obdays]').forEach(b => b.addEventListener('click', () => {
        state.obUsageDays = Number(b.dataset.obdays) || 30;
        loadOpenBotUsageOnly();
      }));
      byId('ob-new-routine-btn')?.addEventListener('click', () => openRoutineDrawer(null));
      byId('ob-agent-chip')?.addEventListener('click', () => { state.obAgentFilter = ''; renderOpenBotWorkspace(); });
      byId('ob-search')?.addEventListener('input', e => { state.obSearch = e.target.value; renderOpenBotWorkspace(); });
      byId('ob-active-only')?.addEventListener('click', () => {
        state.obActiveOnly = !state.obActiveOnly;
        state.obStatusFilter = state.obActiveOnly ? 'active' : 'all';
        renderOpenBotWorkspace();
      });
      byId('ob-refresh-btn')?.addEventListener('click', loadOpenBotWorkspace);
      byId('ob-instances-btn')?.addEventListener('click', () => {
        const pane = byId('ob-sidebar');
        if (pane) openSheet('OpenBot Instances', pane, { borrow: true, restoreFocus: byId('ob-instances-btn'), kind: 'ob-inst' });
      });
      byId('ob-reader-btn')?.addEventListener('click', () => {
        const pane = byId('ob-reader');
        if (pane) openSheet('OpenBot Details', pane, { borrow: true, restoreFocus: byId('ob-reader-btn'), kind: 'ob-reader' });
      });

      // Command Palette
      function buildCmd(q) {
        const n = (q || '').toLowerCase().trim();
        const pluginCmds = (state.plugins || []).map(p => [p.name, p.pinned ? 'Pinned Plugin' : 'Plugin', () => openPluginWorkspace(p.id)]);
        const all = [
          ['Home', 'Space', () => switchSpace('home')],
          ['Assets', 'Space', () => switchSpace('assets')],
          ['Workbench', 'Space', () => switchSpace('workbench')],
          ['Pipelines', 'Space', () => switchSpace('pipelines')],
          ['Memory', 'Space', () => switchSpace('memory')],
          ['Settings', 'Space', () => switchSpace('settings')],
          ['Plugins & Connectors', 'Settings', () => { state.setSec = 'connectors'; switchSpace('settings'); }],
          ['Appearance & App', 'Settings', () => { state.setSec = 'appearance'; switchSpace('settings'); }],
          ['Toggle Light / Dark', 'Action', () => byId('theme-toggle')?.click()],
          ...pluginCmds,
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
      byId('cmd-open')?.addEventListener('click', openCmd);
      byId('cmd-bg')?.addEventListener('click', e => { if (e.target === byId('cmd-bg')) byId('cmd-bg').hidden = true; });
      byId('cmd-input')?.addEventListener('input', e => { state.cmdItems = buildCmd(e.target.value); state.cmdIdx = 0; renderCmd(); });
      byId('cmd-input')?.addEventListener('keydown', e => {
        if (e.key === 'ArrowDown') { e.preventDefault(); state.cmdIdx = Math.min(state.cmdItems.length - 1, state.cmdIdx + 1); renderCmd(); }
        else if (e.key === 'ArrowUp') { e.preventDefault(); state.cmdIdx = Math.max(0, state.cmdIdx - 1); renderCmd(); }
        else if (e.key === 'Enter' && state.cmdItems[state.cmdIdx]) { e.preventDefault(); const go = state.cmdItems[state.cmdIdx][2]; byId('cmd-bg').hidden = true; go(); }
        else if (e.key === 'Escape') byId('cmd-bg').hidden = true;
      });
      window.addEventListener('keydown', e => {
        if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') { e.preventDefault(); byId('cmd-bg').hidden ? openCmd() : (byId('cmd-bg').hidden = true); return; }
        if (e.key === 'Escape') {
          if (state.obThreadFullscreen) { setObThreadFullscreen(false); return; }
          if (state.lvOpen) { closeRunLogViewer(); return; }
          if (!byId('cmd-bg').hidden) { byId('cmd-bg').hidden = true; return; }
          if (!byId('drawer-bg').hidden) { closeDrawer(); return; }
          if (sheetState) { closeSheet(); return; }
          return;
        }
        const tag = (e.target?.tagName || '').toLowerCase();
        if (['input', 'textarea'].includes(tag) || e.metaKey || e.ctrlKey || e.altKey) return;
        const order = ['home', 'assets', 'workbench', 'pipelines', 'memory', 'settings'];
        const n = Number(e.key);
        if (/^[1-6]$/.test(e.key) && order[n - 1]) switchSpace(order[n - 1]);
      });

      // PWA: Service Worker registration, update banner, offline banner, beforeinstallprompt
      function syncOnlineBanner() {
        const banner = byId('offline-banner');
        if (banner) banner.hidden = navigator.onLine;
        if (state.space === 'settings' && state.setSec === 'appearance') renderSettings();
      }
      window.addEventListener('online', syncOnlineBanner);
      window.addEventListener('offline', syncOnlineBanner);
      syncOnlineBanner();

      async function triggerInstallPrompt() {
        const promptEvent = state.installPrompt;
        if (!promptEvent) return;
        try {
          promptEvent.prompt();
          await promptEvent.userChoice;
        } catch (_) {}
        state.installPrompt = null;
        if (state.space === 'settings' && state.setSec === 'appearance') renderSettings();
      }
      window.addEventListener('beforeinstallprompt', e => {
        e.preventDefault();
        state.installPrompt = e;
        if (state.space === 'settings' && state.setSec === 'appearance') renderSettings();
      });
      window.addEventListener('appinstalled', () => {
        state.installPrompt = null;
        toast('Arisoo installed');
        if (state.space === 'settings' && state.setSec === 'appearance') renderSettings();
      });

      function showUpdateBanner(waitingWorker) {
        state.swWaiting = waitingWorker;
        state.swStatus = 'Update available';
        const banner = byId('sw-update-banner');
        if (banner) banner.hidden = false;
        if (state.space === 'settings' && state.setSec === 'appearance') renderSettings();
      }
      byId('sw-update-btn')?.addEventListener('click', () => {
        if (state.swWaiting) state.swWaiting.postMessage({ type: 'SKIP_WAITING' });
        const banner = byId('sw-update-banner');
        if (banner) banner.hidden = true;
      });
      byId('sw-dismiss-btn')?.addEventListener('click', () => {
        const banner = byId('sw-update-banner');
        if (banner) banner.hidden = true;
      });

      if ('serviceWorker' in navigator) {
        let refreshing = false;
        navigator.serviceWorker.addEventListener('controllerchange', () => {
          if (refreshing) return;
          refreshing = true;
          window.location.reload();
        });
        window.addEventListener('load', () => {
          navigator.serviceWorker.register('/sw.js', { scope: '/' }).then(reg => {
            state.swReg = reg;
            if (reg.waiting) showUpdateBanner(reg.waiting);
            else if (reg.active) state.swStatus = 'Active';
            reg.addEventListener('updatefound', () => {
              const nw = reg.installing;
              if (!nw) return;
              state.swStatus = 'Installing';
              nw.addEventListener('statechange', () => {
                if (nw.state === 'installed' && navigator.serviceWorker.controller) showUpdateBanner(nw);
                else if (nw.state === 'activated') state.swStatus = 'Active';
              });
            });
          }).catch(() => { state.swStatus = 'Unavailable'; });
        });
      }

      // 8. HOST & PORTS WORKSPACE (Phase 1)
      function hostStateInit() {
        if (!state.hostView) state.hostView = 'services';
        if (!state.hostKind) state.hostKind = 'all';
        if (state.hostHomelabOnly == null) state.hostHomelabOnly = true;
        if (!state.hostSearch) state.hostSearch = '';
        if (!state.hostServices) state.hostServices = [];
        if (!state.hostPorts) state.hostPorts = [];
        if (!state.hostDrift) state.hostDrift = null;
      }

      function hostModeBadge(mode) {
        if (mode === 'protected') return el('span', 'protected', 'obs-status-chip contradicts');
        if (mode === 'readonly') return el('span', 'read-only', 'obs-status-chip machine');
        return el('span', 'direct', 'obs-status-chip human');
      }

      async function hostRunAction(svc, action, btn = null) {
        let confirmProtected = false;
        if (svc.control_mode === 'protected') {
          if (action === 'stop' || action === 'disable') {
            toast(`Hard-blocked: cannot ${action} protected router service ${svc.label}`, true);
            return;
          }
          if (btn && btn.dataset.armed !== '1') {
            btn.dataset.armed = '1';
            const orig = btn.textContent;
            btn.textContent = `Confirm ${action}`;
            toast(`Click again to confirm ${action} on protected router service ${svc.label}`);
            setTimeout(() => { if (btn.dataset.armed === '1') { btn.dataset.armed = ''; btn.textContent = orig; } }, 5000);
            return;
          }
          confirmProtected = true;
          if (btn) btn.dataset.armed = '';
        }
        try {
          const res = await api(`host/services/${encodeURIComponent(svc.id)}/action`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ action, confirm_protected: confirmProtected }),
          });
          toast(res?.message || `${action} sent to ${svc.label}`);
          await loadHostWorkspace(true);
        } catch (err) {
          toast(err?.message || `Action ${action} failed`, true);
        }
      }

      async function openHostServiceInspector(svc) {
        const insp = byId('host-reader');
        if (!insp) return;
        insp.replaceChildren(el('div', 'Loading service details...', 'muted'));
        try {
          const [detR, logR] = await Promise.allSettled([
            api(`host/services/${encodeURIComponent(svc.id)}`),
            api(`host/services/${encodeURIComponent(svc.id)}/logs?stream=both&lines=80`),
          ]);
          const det = detR.status === 'fulfilled' ? detR.value : { service: svc, ports: [] };
          const logs = logR.status === 'fulfilled' ? logR.value : { stdout: '', stderr: '' };
          const s = det.service || svc;
          const parts = [];
          parts.push(el('div', s.label, 'insp-name'));
          const badges = el('div', null, 'host-badges');
          badges.append(el('span', s.kind, 'mem-pill'), el('span', s.state, 'mem-pill'), hostModeBadge(s.control_mode));
          parts.push(badges);
          if (s.control_mode === 'direct' || (s.control_mode === 'protected' && s.kind !== 'launchd_system')) {
            const actRow = el('div', null, 'insp-foot');
            ['restart', 'start', 'stop'].forEach(act => {
              if (s.control_mode === 'protected' && act === 'stop') return;
              const b = el('button', act[0].toUpperCase() + act.slice(1), 'btn capsule sm' + (act === 'restart' ? ' prominent' : ''));
              b.type = 'button';
              b.addEventListener('click', () => hostRunAction(s, act, b));
              actRow.append(b);
            });
            parts.push(actRow);
          }
          const kvs = el('div', null, 'kv-rows');
          [
            ['Contour', s.contour || '-'],
            ['PID', s.pid != null ? String(s.pid) : '-'],
            ['RSS', s.rss_mb != null ? `${s.rss_mb} MB` : '-'],
            ['Schedule', s.schedule || '-'],
            ['Exit Code', s.last_exit_code != null ? String(s.last_exit_code) : '-'],
            ['Program', s.program || '-'],
            ['Ports', (s.ports || []).join(', ') || '-'],
          ].forEach(([k, v]) => {
            const r = el('div', null, 'kv-row');
            r.append(el('span', k, 'kv-k'), el('span', v, 'kv-v mono'));
            kvs.append(r);
          });
          parts.push(kvs);
          if (logs.stdout || logs.stderr) {
            parts.push(el('div', 'Log Tail', 'mem-facet-lbl'));
            const pre = el('pre', [logs.stdout, logs.stderr].filter(Boolean).join('\n--- stderr ---\n').slice(-4000), 'host-log-pre mono');
            parts.push(pre);
          }
          if (det.masked_plist_xml) {
            parts.push(el('div', 'Plist (redacted)', 'mem-facet-lbl'));
            parts.push(el('pre', det.masked_plist_xml.slice(0, 4000), 'host-log-pre mono'));
          }
          insp.replaceChildren(...parts);
        } catch (err) {
          emptyBox(insp, 'Failed to inspect service', err?.message || 'Error');
        }
      }

      function renderHostWorkspace() {
        hostStateInit();
        const body = byId('host-body');
        if (!body) return;
        const headingMap = { services: 'Services', ports: 'Port Registry', cron: 'Scripts & Cron', drift: 'Drift & Audit' };
        if (byId('host-heading')) byId('host-heading').textContent = headingMap[state.hostView] || 'Services';
        const kp = byId('host-kind-pills');
        if (kp) kp.hidden = state.hostView !== 'services';
        const cp = byId('host-check-port');
        if (cp) cp.hidden = state.hostView !== 'ports';
        byId('host-view-tabs')?.querySelectorAll('button[data-hostview]').forEach(b => {
          b.classList.toggle('active', b.dataset.hostview === state.hostView);
        });
        const hBtn = byId('host-homelab-only');
        if (hBtn) hBtn.setAttribute('aria-checked', String(Boolean(state.hostHomelabOnly)));

        const needle = (state.hostSearch || '').trim().toLowerCase();
        if (state.hostView === 'ports') {
          const checkPort = Number(cp?.value || 0);
          const rows = (state.hostPorts || []).filter(p => {
            if (checkPort > 0 && p.port !== checkPort) return false;
            if (!needle) return true;
            return [String(p.port), p.process_name || '', p.container_name || '', p.caddy_domain || '', p.inventory_id || '']
              .some(x => x.toLowerCase().includes(needle));
          });
          if (byId('host-count')) {
            byId('host-count').textContent = checkPort > 0
              ? (rows.length ? `Port ${checkPort}: IN USE` : `Port ${checkPort}: FREE`)
              : `${fmtNum(rows.length)} bindings`;
          }
          if (!rows.length) { emptyBox(body, checkPort > 0 ? `Port ${checkPort} is free` : 'No matching ports', 'No TCP/UDP bindings matched your filter.'); return; }
          const sc = el('div', null, 'table-scroll hug');
          const tbl = el('table', null, 'dt');
          const hr = tbl.createTHead().insertRow();
          ['Port', 'Proto', 'Bind', 'Process / Container', 'Caddy Domain', 'Inventory', 'State'].forEach(h => hr.append(el('th', h)));
          const tb = tbl.createTBody();
          rows.forEach(p => {
            const tr = tb.insertRow();
            const cls = p.state === 'conflict' ? 'contradicts' : (p.state === 'declared_down' ? 'stale' : (p.state === 'unregistered' ? 'unverified' : 'human'));
            const st = el('span', p.state, 'obs-status-chip ' + cls);
            const stTd = el('td'); stTd.append(st);
            tr.append(
              el('td', String(p.port), 'num mono'),
              el('td', String(p.proto || '').toUpperCase(), 'mono muted'),
              el('td', p.address || '-', 'mono muted'),
              el('td', p.container_name || (p.process_name ? `${p.process_name}${p.pid ? ':' + p.pid : ''}` : '-'), 'mono'),
              el('td', p.caddy_domain || '-', 'mono muted'),
              el('td', p.inventory_id || '-', 'muted'),
              stTd
            );
          });
          sc.append(tbl);
          body.replaceChildren(sc);
          return;
        }

        if (state.hostView === 'drift') {
          const d = state.hostDrift || {};
          const mkListCard = (title, items, fmt) => {
            const c = el('div', null, 'obs-card');
            c.append(el('h3', `${title} (${items.length})`));
            if (!items.length) c.append(el('div', 'None detected.', 'muted'));
            else items.slice(0, 40).forEach(it => c.append(el('div', fmt(it), 'mono host-drift-row')));
            return c;
          };
          if (byId('host-count')) {
            const total = (d.conflicts?.length || 0) + (d.declared_down_ports?.length || 0) + (d.dead_units?.length || 0);
            byId('host-count').textContent = `${fmtNum(total)} alerts`;
          }
          body.replaceChildren(
            mkListCard('Port Conflicts', d.conflicts || [], p => `${p.proto}:${p.port} ${p.process_name || '-'} (${p.address})`),
            mkListCard('Declared Down Ports', d.declared_down_ports || [], p => `:${p.port} ${p.inventory_id || p.service_id || '-'}`),
            mkListCard('Dead / Failed Units', d.dead_units || [], u => `${u.kind}:${u.label} state=${u.state} exit=${u.last_exit_code ?? '-'}`),
            mkListCard('Unregistered Listeners', d.unregistered_ports || [], p => `${p.proto}:${p.port} ${p.process_name || '-'}`),
            mkListCard('Control Audit Trail', d.audit || [], a => `${a.timestamp} · ${a.actor} · ${a.action} ${a.service_id} · ${a.ok === 'true' ? 'OK' : 'FAIL'} · ${a.detail}`)
          );
          return;
        }

        const isCronView = state.hostView === 'cron';
        const rows = (state.hostServices || []).filter(s => {
          if (isCronView && s.kind !== 'cron' && !s.schedule && s.enabled !== false) return false;
          if (!isCronView && state.hostKind !== 'all' && s.kind !== state.hostKind) return false;
          if (!needle) return true;
          return [s.label, s.program || '', s.contour || '', s.state || ''].some(x => x.toLowerCase().includes(needle));
        });
        if (byId('host-count')) byId('host-count').textContent = `${fmtNum(rows.length)} units`;
        if (!rows.length) { emptyBox(body, 'No matching units', 'Adjust filters or click Refresh.'); return; }
        const sc = el('div', null, 'table-scroll hug');
        const tbl = el('table', null, 'dt');
        const hr = tbl.createTHead().insertRow();
        ['Label', 'Kind', 'State', 'PID / RSS', 'Schedule', 'Control'].forEach(h => hr.append(el('th', h)));
        const tb = tbl.createTBody();
        rows.forEach(s => {
          const tr = tb.insertRow();
          tr.className = 'ev-row-click';
          const ctrlTd = el('td'); ctrlTd.append(hostModeBadge(s.control_mode));
          tr.append(
            el('td', s.label, 'mono'),
            el('td', s.kind, 'muted'),
            el('td', s.state),
            el('td', s.pid != null ? `${s.pid}${s.rss_mb != null ? ' · ' + s.rss_mb + ' MB' : ''}` : '-', 'num muted'),
            el('td', s.schedule || (s.enabled === false ? 'disabled' : '-'), 'muted'),
            ctrlTd
          );
          tr.addEventListener('click', () => openHostServiceInspector(s));
        });
        sc.append(tbl);
        body.replaceChildren(sc);
      }

      async function loadHostWorkspace(refresh = false) {
        hostStateInit();
        const qs = new URLSearchParams();
        if (state.hostHomelabOnly) qs.set('homelab_only', '1');
        if (refresh) qs.set('refresh', '1');
        const [sR, pR, dR] = await Promise.allSettled([
          api('host/services?' + qs),
          api('host/ports'),
          api('host/drift'),
        ]);
        if (sR.status === 'fulfilled') state.hostServices = sR.value?.services || [];
        if (pR.status === 'fulfilled') state.hostPorts = pR.value?.ports || [];
        if (dR.status === 'fulfilled') state.hostDrift = dR.value || null;
        renderHostWorkspace();
      }

      byId('host-view-tabs')?.addEventListener('click', e => {
        const b = e.target.closest('button[data-hostview]');
        if (!b) return;
        state.hostView = b.dataset.hostview;
        syncHashRoute(true);
        renderHostWorkspace();
      });
      byId('host-kind-pills')?.addEventListener('click', e => {
        const b = e.target.closest('button[data-hostkind]');
        if (!b) return;
        state.hostKind = b.dataset.hostkind;
        byId('host-kind-pills').querySelectorAll('button').forEach(x => x.classList.toggle('active', x === b));
        renderHostWorkspace();
      });
      byId('host-homelab-only')?.addEventListener('click', () => {
        hostStateInit();
        state.hostHomelabOnly = !state.hostHomelabOnly;
        loadHostWorkspace(false);
      });
      byId('host-search')?.addEventListener('input', e => {
        state.hostSearch = e.target.value || '';
        renderHostWorkspace();
      });
      byId('host-check-port')?.addEventListener('input', () => renderHostWorkspace());
      byId('host-refresh-btn')?.addEventListener('click', () => loadHostWorkspace(true));

      // Space Loaders (Promise.allSettled + monotonic sequence guards)
      const loaders = {
        async 'plugin-host'() { await loadHostWorkspace(false); },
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
          const [hR, tR, msR] = await Promise.allSettled([api('health'), api('tenants'), api('memory/status')]);
          if (hR.status === 'fulfilled') state.health = hR.value;
          if (tR.status === 'fulfilled' && Array.isArray(tR.value)) state.tenants = tR.value;
          if (msR.status === 'fulfilled' && msR.value) {
            state.memUnlocked = msR.value.unlocked !== false;
            state.memLockedCols = msR.value.lockedCollections || [];
            state.memSupportsLinkAndRetract = msR.value.supportsLinkAndRetract !== false;
            if (msR.value.unlock_hint) state.unlockHint = msR.value.unlock_hint;
          }
          renderWbCatalogPicker();
          loadWbCatalog();
          renderWbTabs();
          if (!state.wbExplainResult && state.wbOut === 'tree') await runWbExplain(true, 'tree');
          else renderWbLower();
        },
        async pipelines() {
          const [jR, rR] = await Promise.allSettled([api('jobs'), api('runs?limit=400')]);
          if (jR.status === 'fulfilled') state.jobs = jR.value;
          if (rR.status === 'fulfilled') state.runs = rR.value;
          if (state.pipeDetailJobId) {
            const listView = byId('pipe-list-view');
            const detailView = byId('pipe-detail-view');
            if (listView) listView.hidden = true;
            if (detailView) detailView.hidden = false;
            renderPipelineDetail();
          } else {
            renderPipelines();
          }
          updateRailDots();
        },
        memory() { renderMemory(); },
        settings() { renderSettings(); },
        'plugin-openbot'() { loadOpenBotWorkspace(); },
      };

      // ResizeObserver on graph canvases so SVG is never 0x0 on reveal/resize
      if (typeof ResizeObserver !== 'undefined') {
        const ro = new ResizeObserver(entries => {
          entries.forEach(entry => {
            if (entry.contentRect.width < 10 || entry.contentRect.height < 10) return;
            if (entry.target.id === 'asset-graph-wrap' && state.space === 'assets' && state.assetSub === 'graph') fitGraph();
            if (entry.target.id === 'mem-graph-wrap' && state.space === 'memory' && state.memView === 'graph') fitMemGraph();
          });
        });
        const agw = byId('asset-graph-wrap'); if (agw) ro.observe(agw);
        const mgw = byId('mem-graph-wrap'); if (mgw) ro.observe(mgw);
      }

      // Boot & URL hash/query routing (restores route on Cmd+R & hashchange)
      const params = new URLSearchParams(location.search);
      const qTheme = params.get('theme');
      if (qTheme === 'dark' || qTheme === 'light' || qTheme === 'auto') state.themeMode = qTheme;
      applyTheme();
      if (params.get('assetDomain')) state.assetDomain = params.get('assetDomain');
      if (params.get('assetSub')) state.assetSub = params.get('assetSub');
      if (params.get('wbOut')) state.wbOut = params.get('wbOut');
      if (params.get('setSec')) state.setSec = params.get('setSec');
      loadPlugins();
      window.addEventListener('hashchange', () => {
        if (!state.routeSyncing) applyHashRoute(window.location.hash, false);
      });
      if (!applyHashRoute(window.location.hash, true)) {
        const initial = params.get('tab') || 'home';
        switchSpace(initial);
        syncHashRoute(true);
      }
    })();
    """#
}
