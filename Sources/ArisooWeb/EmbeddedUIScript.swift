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
        if (!t) return;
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
        const close = () => {
          open = false; menu.hidden = true; btn.setAttribute('aria-expanded', 'false');
          if (activeListbox && activeListbox.wrap === wrap) activeListbox = null;
        };
        const entry = { wrap, close };
        const draw = () => menu.replaceChildren(...safe.map((o, i) => {
          const b = el('button', o.label, 'lb-opt' + (i === fIdx ? ' focused' : ''));
          b.type = 'button';
          b.setAttribute('role', 'option');
          b.setAttribute('aria-selected', String(o.value === cur));
          b.addEventListener('click', ev => { ev.stopPropagation(); cur = o.value; close(); sync(); onChange(cur); });
          return b;
        }));
        btn.addEventListener('click', e => {
          e.stopPropagation();
          if (open) { close(); return; }
          if (activeListbox) activeListbox.close();
          open = true; menu.hidden = false; btn.setAttribute('aria-expanded', 'true');
          activeListbox = entry;
          fIdx = Math.max(0, safe.findIndex(o => o.value === cur)); draw();
        });
        btn.addEventListener('keydown', e => {
          if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
            e.preventDefault();
            if (!open) {
              if (activeListbox) activeListbox.close();
              open = true; menu.hidden = false; btn.setAttribute('aria-expanded', 'true');
              activeListbox = entry;
            }
            fIdx = (fIdx + (e.key === 'ArrowDown' ? 1 : -1) + safe.length) % safe.length;
            draw();
          } else if (e.key === 'Enter' && open) {
            e.preventDefault(); cur = safe[fIdx].value; close(); sync(); onChange(cur);
          } else if (e.key === 'Escape' && open) { e.preventDefault(); close(); }
        });
        sync();
        wrap.append(btn, menu);
        host.replaceChildren(wrap);
        return { getValue: () => cur };
      }

      // Shared touch pinch-zoom & single-pointer pan helper
      function attachPinchPan(wrap, getState, apply, limits, opts = {}) {
        if (!wrap) return;
        const pointers = new Map();
        let dragStart = null;
        let pinchStart = null;
        let lastTap = { t: 0, x: 0, y: 0 };
        const isIgnoredTarget = t => Boolean(
          t.closest?.('.river-node') ||
          t.closest?.('.mem-node') ||
          t.closest?.('.graph-hud') ||
          t.closest?.('.mem-edge-filters')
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
        pipeRunAllConfirm: false,
        memView: 'list',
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
        memLockedCols: [],
        memFacets: null,
        memItems: [],
        memSelectedId: null,
        memSelectedDetail: null,
        memConfirmId: null,
        memGraph: { nodes: [], edges: [], totalMemories: 0 },
        memGraphFocus: null,
        memGraphZoom: 1,
        memGraphPan: { x: 24, y: 24 },
        memEdgeTypes: { relation: true, supersedes: true, evidence: true, shared_tag: false },
        memoryRenderSeq: 0,
        compIdx: -1,
        compHits: [],
        setSec: 'tenants',
        opsRenderSeq: 0,
        secConfirmKey: null,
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
        syncThemeColorMeta(Boolean(isDark));
        localStorage.setItem('arisoo-theme', state.themeMode);
      }
      function setThemeMode(mode) {
        state.themeMode = ['auto', 'light', 'dark'].includes(mode) ? mode : 'auto';
        applyTheme();
        if (state.space === 'settings' && state.setSec === 'appearance') renderSettings();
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

      // Drag-to-dismiss gesture on #sheet-handle
      (() => {
        const handle = byId('sheet-handle');
        const panel = byId('sheet-panel');
        if (!handle || !panel) return;
        let drag = null;
        handle.addEventListener('pointerdown', e => {
          if (!sheetState) return;
          try { handle.setPointerCapture(e.pointerId); } catch (_) {}
          drag = { startY: e.clientY, startT: performance.now(), dy: 0 };
          panel.classList.add('dragging');
        });
        handle.addEventListener('pointermove', e => {
          if (!drag) return;
          drag.dy = Math.max(0, e.clientY - drag.startY);
          panel.style.transform = `translateY(${drag.dy}px)`;
        });
        const finishDrag = () => {
          if (!drag) return;
          const elapsed = Math.max(1, performance.now() - drag.startT);
          const velocity = drag.dy / elapsed;
          const shouldClose = drag.dy > 110 || velocity > 0.5;
          drag = null;
          panel.classList.remove('dragging');
          if (shouldClose) closeSheet();
          else panel.style.transform = '';
        };
        handle.addEventListener('pointerup', finishDrag);
        handle.addEventListener('pointercancel', finishDrag);
      })();

      // Focus trap inside #sheet-panel
      document.addEventListener('keydown', e => {
        if (e.key !== 'Tab' || !sheetState) return;
        const panel = byId('sheet-panel');
        if (!panel) return;
        const focusables = [...panel.querySelectorAll(focusableSelector)].filter(n => n.offsetParent !== null);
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

      function syncMobileNav(id) {
        const titleEl = byId('mobile-page-title');
        if (titleEl) titleEl.textContent = SPACE_TITLES[id] || 'Arisoo';
        bottomBtns.forEach(b => {
          const sp = b.dataset.space;
          const on = sp === id || (sp === 'more' && (id === 'memory' || id === 'settings'));
          b.classList.toggle('active', on);
          if (on) b.setAttribute('aria-current', 'page');
          else b.removeAttribute('aria-current');
        });
      }

      function switchSpace(id, load = true) {
        if (!byId('space-' + id)) return;
        if (sheetState) closeSheet(true);
        state.space = id;
        tabEls.forEach(t => {
          const target = t.getAttribute('aria-controls').replace('space-', '');
          const on = target === id;
          t.setAttribute('aria-selected', String(on));
          t.tabIndex = on ? 0 : -1;
          byId('space-' + target).hidden = !on;
        });
        syncMobileNav(id);
        if (load) loaders[id]?.();
      }
      tabEls.forEach(t => t.addEventListener('click', () => switchSpace(t.getAttribute('aria-controls').replace('space-', ''))));

      function openMoreSheet() {
        const container = byId('more-sheet') || el('div', null, 'more-sheet');
        const list = el('div', null, 'more-menu-list');
        const items = [
          ['Memory', state.memUnlocked ? 'Browse & search' : 'Locked private store', state.space === 'memory', () => switchSpace('memory'), 'memory'],
          ['Settings', 'Tenants, secrets & app', state.space === 'settings', () => switchSpace('settings'), 'settings'],
          ['Appearance & App', 'Theme & PWA status', state.space === 'settings' && state.setSec === 'appearance', () => { state.setSec = 'appearance'; switchSpace('settings'); }, 'appearance'],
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
      const codeForRun = st => st === 'succeeded' ? 'ok' : (st === 'failed' || st === 'timed_out') ? 'err' : st === 'running' ? 'run' : 'skip';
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
        latestFailed.forEach(r => {
          if (attn.length >= 6) return;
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
        activeRuns.forEach(r => { if (!byJob.has(r.jobID)) byJob.set(r.jobID, []); byJob.get(r.jobID).push(r); });
        const topJobs = [...state.jobs]
          .sort((a, b) => (byJob.get(b.id)?.length || 0) - (byJob.get(a.id)?.length || 0))
          .slice(0, 5);
        const miniHost = byId('home-mini-grid');
        if (!topJobs.length) {
          miniHost.classList.remove('card-mode');
          miniHost.replaceChildren(el('div', 'No jobs configured.', 'empty-state'));
          return;
        }
        if (isMobile()) {
          miniHost.classList.add('card-mode');
          const list = el('div', null, 'pipe-cards');
          topJobs.forEach(j => {
            const hist = (byJob.get(j.id) || []).slice(0, 10).reverse();
            const card = el('button', null, 'pipe-card click'); card.type = 'button';
            const top = el('div', null, 'pipe-card-top');
            const latestR = hist[hist.length - 1];
            top.append(el('span', j.id, 'pipe-card-title'), latestR ? stInline(latestR.status) : el('span', 'idle', 'dim'));
            const meta = el('div', null, 'pipe-card-meta');
            meta.append(el('span', j.pool || 'default'), buildCompactStrip(hist, 'cells', 10));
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
        ['Pipeline', 'Pool', 'Recent runs'].forEach(h => hr.append(el('th', h)));
        const tb = tbl.createTBody();
        topJobs.forEach(j => {
          const hist = (byJob.get(j.id) || []).slice(0, 14).reverse();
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
          const tdS = tr.insertCell(); tdS.append(strip);
          tr.replaceChildren(el('td', j.id, 'mono'), el('td', j.pool || '-', 'muted'), tdS);
          tr.addEventListener('click', () => { state.pipeSelJobId = j.id; state.pipeSelRun = hist[hist.length - 1] || null; switchSpace('pipelines'); });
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
        state.dagZoom = Math.min(1.08, Math.max(0.16, Math.min((vw * 0.94) / sw, (vh * 0.88) / sh)));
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
          g.append(svgEl('rect', { class: 'r-box', width: colW, height: rowH, rx: 10 }));
          const short = n.label.includes('.') ? n.label.split('.').slice(1).join('.') : n.label;
          const t = svgEl('text', { class: 'r-title r-halo', x: 10, y: 22 });
          t.textContent = short.length > 16 ? short.slice(0, 15) + '…' : short;
          const dotColor = n.freshness === 'stale' ? 'var(--warn-dot)' : (isSel ? 'var(--ok-dot)' : 'var(--ink-3)');
          g.append(svgEl('circle', { cx: colW - 12, cy: 38, r: 3.5, fill: dotColor }));
          const sub = n.rowCount != null ? (n.kind === 'seed' ? 'seed · ' + fmtCompact(n.rowCount) : fmtCompact(n.rowCount) + ' rows') : n.kind;
          const m = svgEl('text', { class: 'r-meta r-halo', x: 10, y: 40 }); m.textContent = sub;
          g.append(t, m);
          const selectNode = () => {
            state.assetSelected = n.id;
            renderAssets();
            if (isCompact()) openSheet('Asset Inspector', byId('asset-inspector'), { borrow: true, restoreFocus: g, kind: 'asset-insp' });
          };
          g.addEventListener('click', selectNode);
          g.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); selectNode(); } });
          svg.append(g);
        });
        mount.replaceChildren(svg);
        byId('asset-graph-note').textContent = `${state.assetDomain}: ${list.length} assets. Tap any node to trace flow.`;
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
        const foot = el('div', null, 'insp-foot');
        const openWb = el('button', 'Open SQL in Workbench', 'btn prominent sm'); openWb.type = 'button';
        openWb.addEventListener('click', () => openInWorkbench(`-- Metric: ${m.id}\n-- Source: ${m.sql_file || 'semantic definition'}\nSELECT * FROM ${m.domain || 'marts'}.${m.id.replace(/[^a-zA-Z0-9_]/g, '_')} LIMIT 100;`, m.id + '.sql'));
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
      byId('g-fit').addEventListener('click', fitGraph);

      attachPinchPan(
        byId('asset-graph-wrap'),
        () => ({ zoom: state.dagZoom, pan: state.dagPan }),
        (z, p) => { state.dagZoom = z; state.dagPan = p; applyGraphTransform(); },
        { min: 0.16, max: 2.4 },
        { onFit: fitGraph }
      );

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
                if (isCompact() && sheetState?.kind === 'wb-schemas') closeSheet();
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
                      state.wbTabs[state.wbTabIdx].sql = ta.value; saveWbTabs(); syncHighlight();
                      if (isCompact() && sheetState?.kind === 'wb-schemas') closeSheet();
                      else ta.focus();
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

      async function runWbSQL() {
        const sql = byId('wb-textarea').value;
        byId('wb-receipt').textContent = 'Running…';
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
        byId('wb-receipt').textContent = analyze ? 'Analyzing…' : 'Planning…';
        try {
          const res = await api('sql/explain', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ sql, analyze: Boolean(analyze) }) });
          state.wbExplainResult = res; state.wbOpIdx = 0; state.wbOut = outMode;
          byId('wb-receipt').textContent = `${analyze ? 'Analyzed' : 'Planned'} in ${fmtDur(res.elapsedMs)}`;
          renderWbLower();
        } catch (e) { byId('wb-receipt').textContent = e.message; toast(e.message, true); }
      }

      let compTimer;
      function renderCompPop() {
        const pop = byId('sql-completions'), ta = byId('wb-textarea');
        if (!state.compHits.length) { pop.hidden = true; return; }
        pop.replaceChildren(...state.compHits.map(([lbl, rep, tokLen, end], i) => {
          const b = el('button', lbl, i === state.compIdx ? 'active' : ''); b.type = 'button';
          b.addEventListener('click', () => {
            ta.setRangeText(rep, end - tokLen, end, 'end');
            state.wbTabs[state.wbTabIdx].sql = ta.value; saveWbTabs(); syncHighlight();
            pop.hidden = true; state.compHits = []; state.compIdx = -1; ta.focus();
          });
          return b;
        }));
        pop.hidden = false;
      }
      function suggestComp() {
        const ta = byId('wb-textarea'), pop = byId('sql-completions');
        const end = ta.selectionStart, before = ta.value.slice(0, end);
        const tok = (before.match(/[\w.]*$/) || [''])[0];
        if (tok.length < 2) { pop.hidden = true; state.compHits = []; state.compIdx = -1; return; }
        const tokL = tok.toLowerCase();
        state.compHits = state.catalogTree.flatMap(s => s.tables.filter(t => (s.name + '.' + t.name).toLowerCase().includes(tokL)).map(t => [s.name + '.' + t.name, `${quoteIdent(s.name)}.${quoteIdent(t.name)}`, tok.length, end])).slice(0, 6);
        state.compIdx = state.compHits.length ? 0 : -1;
        renderCompPop();
      }

      byId('wb-textarea').addEventListener('input', () => { state.wbTabs[state.wbTabIdx].sql = byId('wb-textarea').value; saveWbTabs(); syncHighlight(); clearTimeout(compTimer); compTimer = setTimeout(suggestComp, 120); });
      byId('wb-textarea').addEventListener('scroll', () => { byId('wb-pre').scrollTop = byId('wb-textarea').scrollTop; byId('wb-pre').scrollLeft = byId('wb-textarea').scrollLeft; });
      byId('wb-textarea').addEventListener('keydown', e => {
        const cmd = e.metaKey || e.ctrlKey;
        const pop = byId('sql-completions');
        if (!pop.hidden && state.compHits.length) {
          if (e.key === 'ArrowDown') { e.preventDefault(); state.compIdx = (state.compIdx + 1) % state.compHits.length; renderCompPop(); return; }
          if (e.key === 'ArrowUp') { e.preventDefault(); state.compIdx = (state.compIdx - 1 + state.compHits.length) % state.compHits.length; renderCompPop(); return; }
          if ((e.key === 'Tab' || (e.key === 'Enter' && !cmd)) && state.compIdx >= 0) {
            e.preventDefault();
            const [, rep, tokLen, end] = state.compHits[state.compIdx];
            const ta = byId('wb-textarea');
            ta.setRangeText(rep, end - tokLen, end, 'end');
            state.wbTabs[state.wbTabIdx].sql = ta.value; saveWbTabs(); syncHighlight();
            pop.hidden = true; state.compHits = []; state.compIdx = -1; return;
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

      // 4. PIPELINES
      function renderPipeInspector(byJob) {
        const insp = byId('pipe-inspector');
        const job = state.jobs.find(j => j.id === state.pipeSelJobId);
        if (!job) { emptyBox(insp, 'Run Inspector', 'Click any pipeline row or card to inspect logs.'); return; }
        const run = (state.pipeSelRun && state.pipeSelRun.jobID === job.id) ? state.pipeSelRun : ((byJob.get(job.id) || [])[0] || null);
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
        trigNow.disabled = job.enabled === false;
        trigNow.addEventListener('click', async () => {
          trigNow.disabled = true;
          try {
            const r = await api('jobs/' + encodeURIComponent(job.id) + '/trigger', { method: 'POST' });
            state.pipeSelJobId = job.id; state.pipeSelRun = r;
            toast(job.id + ': ' + r.status); loaders.pipelines();
          } catch (e) { toast(e.message, true); } finally { trigNow.disabled = job.enabled === false; }
        });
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
              renderPipelines();
              openSheet('Run Inspector', byId('pipe-inspector'), { borrow: true, restoreFocus: card, kind: 'pipe-insp' });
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
          const trig = el('button', 'Trigger', 'btn capsule sm'); trig.type = 'button'; trig.disabled = j.enabled === false;
          trig.addEventListener('click', async e => {
            e.stopPropagation(); trig.disabled = true;
            try {
              const run = await api('jobs/' + encodeURIComponent(j.id) + '/trigger', { method: 'POST' });
              state.pipeSelJobId = j.id; state.pipeSelRun = run;
              toast(j.id + ': ' + run.status); loaders.pipelines();
            } catch (err) { toast(err.message, true); } finally { trig.disabled = j.enabled === false; }
          });
          const tdA = tr.insertCell(); tdA.append(trig);
          tr.replaceChildren(el('td', j.id, 'mono'), el('td', j.pool || '-', 'muted'), el('td', j.schedule || 'manual', 'mono dim'), tdS, tdSw, tdA);
          tr.addEventListener('click', () => {
            state.pipeSelJobId = j.id; state.pipeSelRun = hist.length ? hist[hist.length - 1] : null; renderPipelines();
            if (isCompact()) openSheet('Run Inspector', byId('pipe-inspector'), { borrow: true, restoreFocus: tr, kind: 'pipe-insp' });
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

      // 5. MEMORY (Faceted Store + Interactive Relationship Graph + Safe Markdown Reader)
      let memTimer;
      const memNsLabel = ns => {
        const parts = String(ns).split('/').filter(Boolean);
        if (parts.length <= 2 || ns.length <= 24) return ns;
        return '…/' + parts.slice(-2).join('/');
      };

      function appendInlineMd(parent, text) {
        const re = /(\*\*[^*]+\*\*|`[^`]+`|\*[^*]+\*|\[[^\]]+\]\(https?:\/\/[^\s)]+\))/g;
        let last = 0, m;
        while ((m = re.exec(text)) !== null) {
          if (m.index > last) parent.append(document.createTextNode(text.slice(last, m.index)));
          const tok = m[0];
          if (tok.startsWith('**')) parent.append(el('strong', tok.slice(2, -2)));
          else if (tok.startsWith('`')) parent.append(el('code', tok.slice(1, -1)));
          else if (tok.startsWith('*')) parent.append(el('em', tok.slice(1, -1)));
          else {
            const lm = tok.match(/^\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)$/);
            if (lm) {
              const a = el('a', lm[1]); a.href = lm[2]; a.target = '_blank'; a.rel = 'noopener noreferrer';
              parent.append(a);
            } else parent.append(document.createTextNode(tok));
          }
          last = m.index + tok.length;
        }
        if (last < text.length) parent.append(document.createTextNode(text.slice(last)));
      }

      function renderMarkdownSafe(text) {
        const root = el('div', null, 'mem-md');
        const lines = String(text || '').split('\n');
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
          const hm = line.match(/^(#{1,4})\s+(.*)$/);
          if (hm) { const h = el('h' + hm[1].length); appendInlineMd(h, hm[2]); root.append(h); i++; continue; }
          if (/^>\s?/.test(line)) { const bq = el('blockquote'); appendInlineMd(bq, line.replace(/^>\s?/, '')); root.append(bq); i++; continue; }
          if (/^[-*]\s+/.test(line)) {
            const ul = el('ul');
            while (i < lines.length && /^[-*]\s+/.test(lines[i])) {
              const li = el('li'); appendInlineMd(li, lines[i].replace(/^[-*]\s+/, '')); ul.append(li); i++;
            }
            root.append(ul); continue;
          }
          if (/^\d+\.\s+/.test(line)) {
            const ol = el('ol');
            while (i < lines.length && /^\d+\.\s+/.test(lines[i])) {
              const li = el('li'); appendInlineMd(li, lines[i].replace(/^\d+\.\s+/, '')); ol.append(li); i++;
            }
            root.append(ol); continue;
          }
          if (!line.trim()) { i++; continue; }
          const p = el('p'); appendInlineMd(p, line); root.append(p); i++;
        }
        return root;
      }

      function applyMemGraphTransform() {
        const svg = byId('mem-graph-mount').querySelector('svg');
        if (!svg) return;
        svg.style.transform = `translate(${state.memGraphPan.x}px, ${state.memGraphPan.y}px) scale(${state.memGraphZoom})`;
        byId('mg-pct').textContent = Math.round(state.memGraphZoom * 100) + '%';
      }
      function fitMemGraph() {
        const wrap = byId('mem-graph-wrap');
        const svg = byId('mem-graph-mount').querySelector('svg');
        if (!svg) return;
        const vw = wrap.clientWidth || 720, vh = wrap.clientHeight || 560;
        const sw = Number(svg.getAttribute('width')) || 720, sh = Number(svg.getAttribute('height')) || 520;
        state.memGraphZoom = Math.min(1.15, Math.max(0.24, Math.min((vw * 0.94) / sw, (vh * 0.88) / sh)));
        state.memGraphPan = { x: (vw - sw * state.memGraphZoom) / 2, y: (vh - sh * state.memGraphZoom) / 2 + 12 };
        applyMemGraphTransform();
      }

      function renderMemoryGraph() {
        const mount = byId('mem-graph-mount');
        const g = state.memGraph || { nodes: [], edges: [] };
        const activeEdges = g.edges.filter(e => state.memEdgeTypes[e.kind] !== false);
        if (!g.nodes.length) {
          emptyBox(mount, 'No memory graph nodes', 'Adjust filters or add a memory entry.');
          byId('mem-graph-note').textContent = '';
          return;
        }
        const allMems = g.nodes.filter(n => n.kind === 'memory');
        const mems = state.memGraphFocus ? allMems : allMems.slice(0, 24);
        const keptIds = new Set(mems.map(m => m.id));
        const allExtras = g.nodes.filter(n => n.kind !== 'memory');
        const extras = allExtras.filter(ex => activeEdges.some(e => (e.from === ex.id && keptIds.has(e.to)) || (e.to === ex.id && keptIds.has(e.from)))).slice(0, 14);
        extras.forEach(ex => keptIds.add(ex.id));
        const visEdges = activeEdges.filter(e => keptIds.has(e.from) && keptIds.has(e.to));

        const nw = 128, nh = 34;
        const inner = state.memGraphFocus ? mems.filter(m => m.id !== state.memGraphFocus).slice(0, 8) : mems.slice(0, Math.min(8, mems.length));
        const mid = state.memGraphFocus ? mems.filter(m => m.id !== state.memGraphFocus).slice(8) : mems.slice(inner.length);
        const rxInner = Math.max(152, (inner.length * (nw + 14)) / (2 * Math.PI));
        const ryInner = Math.max(96, rxInner * 0.72);
        const rxMid = Math.max(rxInner + nw + 26, (mid.length * (nw + 14)) / (2 * Math.PI));
        const ryMid = Math.max(ryInner + nh + 64, rxMid * 0.72);
        const rxExt = extras.length ? Math.max(rxMid + nw + 26, (extras.length * (nw + 14)) / (2 * Math.PI)) : rxMid;
        const ryExt = extras.length ? Math.max(ryMid + nh + 64, rxExt * 0.72) : ryMid;
        const padX = nw / 2 + 24;
        const padY = nh / 2 + 28;
        const W = Math.round(rxExt * 2 + padX * 2), H = Math.round(ryExt * 2 + padY * 2);
        const cx = W / 2, cy = H / 2;
        const pos = new Map();
        const placeRing = (arr, rx, ry, offsetAng) => {
          arr.forEach((n, i) => {
            const ang = (i / Math.max(1, arr.length)) * Math.PI * 2 - Math.PI / 2 + offsetAng;
            pos.set(n.id, { x: cx + Math.cos(ang) * rx, y: cy + Math.sin(ang) * ry, n });
          });
        };
        if (state.memGraphFocus && mems.some(m => m.id === state.memGraphFocus)) {
          const center = mems.find(m => m.id === state.memGraphFocus);
          pos.set(center.id, { x: cx, y: cy, n: center });
          placeRing(inner, rxInner, ryInner, 0);
          placeRing(mid, rxMid, ryMid, 0.2);
        } else {
          placeRing(inner, inner.length <= 1 ? 0 : rxInner, inner.length <= 1 ? 0 : ryInner, 0);
          placeRing(mid, rxMid, ryMid, 0.2);
        }
        if (extras.length) placeRing(extras, rxExt, ryExt, 0.35);

        const sel = state.memSelectedId;
        const neigh = new Set();
        if (sel) {
          neigh.add(sel);
          visEdges.forEach(e => {
            if (e.from === sel) neigh.add(e.to);
            if (e.to === sel) neigh.add(e.from);
          });
        }

        const svg = svgEl('svg', { width: W, height: H, class: 'mem-graph-svg', role: 'img', 'aria-label': 'Memory relationship graph' });
        visEdges.forEach(e => {
          const p1 = pos.get(e.from), p2 = pos.get(e.to);
          if (!p1 || !p2) return;
          const isHot = sel && (e.from === sel || e.to === sel);
          const isDim = sel && !isHot;
          const mx = (p1.x + p2.x) / 2, my = (p1.y + p2.y) / 2 - 14;
          const path = svgEl('path', {
            d: `M ${p1.x} ${p1.y} Q ${mx} ${my} ${p2.x} ${p2.y}`,
            class: `mem-edge ${e.kind}` + (isHot ? ' hot' : (isDim ? ' dim' : ''))
          });
          path.addEventListener('mouseenter', ev => showTip(ev, `${e.kind}: ${e.label}`));
          path.addEventListener('mouseleave', hideTip);
          svg.append(path);
        });

        pos.forEach(({ x, y, n }) => {
          const isSel = sel === n.id;
          const isDim = sel && !neigh.has(n.id);
          const grp = svgEl('g', {
            class: `mem-node kind-${n.kind}` + (isSel ? ' selected' : '') + (isDim ? ' dim' : ''),
            transform: `translate(${x - nw / 2} ${y - nh / 2})`,
            tabindex: 0, role: 'button'
          });
          grp.append(svgEl('rect', { class: 'm-box', width: nw, height: nh, rx: n.kind === 'memory' ? 9 : 17 }));
          const t = svgEl('text', { class: 'm-label', x: nw / 2, y: 21, 'text-anchor': 'middle', 'font-size': 12 });
          const rawLabel = String(n.label || n.id);
          t.textContent = rawLabel.length > 15 ? rawLabel.slice(0, 14) + '…' : rawLabel;
          grp.append(t);
          grp.addEventListener('mouseenter', ev => showTip(ev, `${n.kind}: ${n.label}${n.namespace ? ' · ' + n.namespace : ''}`));
          grp.addEventListener('mouseleave', hideTip);
          grp.addEventListener('click', () => {
            if (n.kind === 'memory') {
              state.memSelectedId = n.id;
              loadMemoryDetail(n.id, n.collection);
              renderMemoryGraph();
              if (isCompact()) openSheet('Memory Reader', byId('mem-inspector'), { borrow: true, restoreFocus: grp, kind: 'mem-reader' });
            } else if (n.kind === 'evidence') {
              const id = String(n.label).replace(/^doc:/, '').replaceAll("'", "''");
              openInWorkbench(`SELECT document_id, digest, kind FROM raw.docs__evidence WHERE document_id = '${id}';`, 'evidence.sql');
            }
          });
          svg.append(grp);
        });
        mount.replaceChildren(svg);
        byId('mem-graph-note').textContent = `${pos.size} nodes · ${visEdges.length} edges${allMems.length > mems.length ? ` (top ${mems.length} of ${allMems.length})` : ''}. Tap a node to inspect.`;
        fitMemGraph();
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

        const nsList = f?.namespaces || [];
        const total = f?.total ?? state.memTotal;
        const nsItems = [{ value: '', label: 'All namespaces', count: total }, ...nsList.map(x => ({ value: x.value, label: memNsLabel(x.value), count: x.count }))];
        byId('mem-ns-list').replaceChildren(...nsItems.map(it => {
          const b = el('button', null, 'side-item' + (state.memNs === it.value ? ' active' : '')); b.type = 'button';
          if (it.value) b.title = it.value;
          b.append(el('span', it.label, it.value ? 'mono' : ''), el('span', String(it.count), 'side-count'));
          b.addEventListener('click', () => { state.memNs = it.value; state.memOffset = 0; renderMemory(); });
          return b;
        }));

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
        const parts = [el('div', m.title, 'insp-name')];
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

        parts.push(renderMarkdownSafe(m.content));

        if (m.evidence_ref) {
          const ev = el('button', 'Evidence: ' + m.evidence_ref, 'mem-link'); ev.type = 'button';
          ev.addEventListener('click', () => {
            const id = String(m.evidence_ref).replace(/^doc:/, '').replaceAll("'", "''");
            openInWorkbench(`SELECT document_id, digest, kind FROM raw.docs__evidence WHERE document_id = '${id}';`, 'evidence.sql');
          });
          parts.push(ev);
        }

        const neigh = detail?.neighbors || [];
        if (neigh.length) {
          const nh = el('div', 'Connected', 'mem-facet-lbl');
          const nlist = el('div', null, 'hop-list');
          neigh.forEach(n => {
            const chip = el('button', `${n.relation}: ${String(n.label).slice(0, 32)}`, 'hop-chip'); chip.type = 'button';
            chip.addEventListener('click', () => {
              if (n.kind === 'memory') { state.memSelectedId = n.id; loadMemoryDetail(n.id, m.collection); }
              else if (n.kind === 'evidence') {
                const id = String(n.id).replace(/^doc:/, '').replaceAll("'", "''");
                openInWorkbench(`SELECT document_id, digest, kind FROM raw.docs__evidence WHERE document_id = '${id}';`, 'evidence.sql');
              }
            });
            nlist.append(chip);
          });
          parts.push(nh, nlist);
        }

        const foot = el('div', null, 'insp-foot');
        const editBtn = el('button', 'Edit', 'btn sm'); editBtn.type = 'button'; editBtn.addEventListener('click', () => openMemoryEditDrawer(m));
        const linkBtn = el('button', 'Link', 'btn sm'); linkBtn.type = 'button'; linkBtn.addEventListener('click', () => openMemoryLinkDrawer(m));
        const graphBtn = el('button', 'Show in Graph', 'btn sm'); graphBtn.type = 'button';
        graphBtn.addEventListener('click', () => {
          if (sheetState?.kind === 'mem-reader') closeSheet(true);
          state.memView = 'graph'; state.memGraphFocus = m.id; state.memSelectedId = m.id; renderMemory();
        });
        const archBtn = el('button', m.archived ? 'Restore' : 'Archive', m.archived ? 'btn prominent sm' : 'btn danger sm'); archBtn.type = 'button';
        archBtn.addEventListener('click', () => { state.memConfirmId = m.id; renderMemoryInspector(detail); });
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
            closeDrawer(); state.memSelectedId = created.id; toast('Memory created'); renderMemory();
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
            closeDrawer(); toast('Saved memory revision'); renderMemory();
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
          await api('memory/lock', { method: 'POST' });
          state.memUnlockedViaToken = false;
          purgeRuntimeCache();
          toast('Private collections locked');
          renderMemory();
        } catch (err) { toast(err.message, true); }
      }

      function openUnlockDrawer() {
        const f = el('form'); f.style.display = 'flex'; f.style.flexDirection = 'column'; f.style.gap = '12px';
        f.append(el('p', 'Enter your unlock token to view private memory collections in this browser session.', 'muted'));
        const tL = el('label', 'Unlock token', 'field');
        const tok = el('input', null, 'input');
        tok.type = 'password';
        tok.required = true;
        tok.setAttribute('autocomplete', 'current-password');
        tL.append(tok);
        const errBox = el('div', '', 'err-text'); errBox.style.fontSize = 'var(--text-sub)'; errBox.hidden = true;
        const sub = el('button', 'Unlock Private Memory', 'btn prominent sm'); sub.type = 'submit';
        f.append(tL, errBox, sub);
        f.addEventListener('submit', async e => {
          e.preventDefault(); sub.disabled = true; errBox.hidden = true;
          try {
            await api('memory/unlock', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ token: tok.value }) });
            state.memUnlockedViaToken = true;
            closeDrawer(); toast('Private collections unlocked'); renderMemory();
          } catch (err) {
            errBox.textContent = err.message || 'Invalid token';
            errBox.hidden = false;
            tok.focus();
          } finally { sub.disabled = false; }
        });
        openDrawer('Unlock Private Memory', f);
      }

      async function renderMemory() {
        const seq = ++state.memoryRenderSeq;
        mountListbox(byId('mem-sort-lb'), [
          { value: 'recent', label: 'Recent' },
          { value: 'used', label: 'Most Used' },
          { value: 'namespace', label: 'Namespace' },
        ], state.memSort, v => { state.memSort = v; state.memOffset = 0; renderMemory(); }, 'Sort');

        byId('mem-view-mode').querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.view === state.memView));
        byId('mem-filter').querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.state === state.memState));
        byId('mem-list-wrap').hidden = state.memView !== 'list';
        byId('mem-graph-wrap').hidden = state.memView !== 'graph';

        const list = byId('mem-list');
        if (state.memView === 'list') emptyBox(list, 'Loading memory…', 'Fetching context entries.');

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
          const [fRes, pRes] = await Promise.allSettled([api('memory/facets?' + fQs), api('memory?' + qQs)]);
          if (seq !== state.memoryRenderSeq) return;
          if (pRes.status === 'rejected') {
            const e = pRes.reason;
            if (e?.status === 404 || e?.status === 400) emptyBox(list, 'Memory store not configured', 'Attach a MemoryStoreProvider in your daemon config to browse context entries.');
            else emptyBox(list, 'Memory unavailable', e?.message || 'Error');
            return;
          }
          const raw = pRes.value;
          const items = Array.isArray(raw) ? raw : (raw.items || []);
          state.memItems = items;
          state.memTotal = Array.isArray(raw) ? items.length : (raw.total ?? items.length);
          state.memHasMore = Array.isArray(raw) ? false : Boolean(raw.hasMore);
          state.memUnlocked = Array.isArray(raw) ? true : (raw.unlocked !== false);
          state.memLockedCols = Array.isArray(raw) ? [] : (raw.lockedCollections || []);
          if (fRes.status === 'fulfilled') state.memFacets = fRes.value;
          renderMemoryFacets();

          const lockBar = byId('mem-lock-bar');
          if (!state.memUnlocked && state.memLockedCols.length) {
            const ub = el('button', 'Unlock', 'btn capsule prominent sm'); ub.type = 'button'; ub.addEventListener('click', openUnlockDrawer);
            lockBar.replaceChildren(el('span', `Locked private collections: ${state.memLockedCols.join(', ')}`), ub);
            lockBar.hidden = false;
          } else if (state.memUnlocked && state.memUnlockedViaToken) {
            const lb = el('button', 'Lock', 'btn capsule sm'); lb.type = 'button'; lb.addEventListener('click', lockMemory);
            lockBar.replaceChildren(el('span', 'Private collections unlocked for this session.'), lb);
            lockBar.hidden = false;
          } else {
            lockBar.hidden = true;
          }

          byId('mem-count').textContent = `${fmtNum(state.memTotal)} entr${state.memTotal === 1 ? 'y' : 'ies'}`;

          if (state.memView === 'graph') {
            const gQs = new URLSearchParams({ q: state.memSearch, limit: '80', shared_tags: state.memEdgeTypes.shared_tag ? '1' : '0' });
            if (state.memCol) gQs.set('collection', state.memCol);
            if (state.memNs) gQs.set('namespace', state.memNs);
            if (state.memGraphFocus) gQs.set('focus', state.memGraphFocus);
            const gData = await api('memory/graph?' + gQs);
            if (seq !== state.memoryRenderSeq) return;
            state.memGraph = gData;
            renderMemoryGraph();
            loadMemoryDetail(state.memSelectedId || items[0]?.id, items[0]?.collection);
            return;
          }

          if (!items.length) { emptyBox(list, 'No matching entries', 'Try clearing filters or adding a new memory.'); byId('mem-pager').hidden = true; loadMemoryDetail(null); return; }
          list.replaceChildren(...items.map(m => {
            const card = el('article', null, 'mem-card' + (state.memSelectedId === m.id ? ' sel' : ''));
            const head = el('div', null, 'mem-head');
            head.append(el('span', m.title, 'mem-title'), el('span', memNsLabel(m.namespace), 'dim mono'));
            card.append(head, el('p', m.content, 'mem-snippet'));
            const meta = el('div', null, 'mem-meta-row');
            if (m.collection) meta.append(el('span', m.collection, 'mem-pill'));
            if (m.record_kind) meta.append(el('span', m.record_kind));
            (m.tags || []).slice(0, 3).forEach(t => meta.append(el('span', '#' + t, 'mono')));
            if (m.evidence_ref) meta.append(el('span', 'evidence'));
            if (m.archived) meta.append(stInline('archived'));
            card.append(meta);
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
          if (seq === state.memoryRenderSeq) emptyBox(list, 'Memory unavailable', err.message);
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
      byId('mem-view-mode').querySelectorAll('button').forEach(b => b.addEventListener('click', () => { state.memView = b.dataset.view; state.memGraphFocus = null; renderMemory(); }));
      byId('mem-filter').querySelectorAll('button').forEach(b => b.addEventListener('click', () => { state.memState = b.dataset.state; state.memOffset = 0; renderMemory(); }));
      byId('mem-new-btn').addEventListener('click', openMemoryCreateDrawer);
      byId('mem-prev').addEventListener('click', () => { state.memOffset = Math.max(0, state.memOffset - state.memLimit); renderMemory(); });
      byId('mem-next').addEventListener('click', () => { if (state.memHasMore) { state.memOffset += state.memLimit; renderMemory(); } });
      byId('mem-edge-filters').querySelectorAll('button').forEach(b => b.addEventListener('click', () => {
        const k = b.dataset.edge;
        state.memEdgeTypes[k] = !state.memEdgeTypes[k];
        b.classList.toggle('active', state.memEdgeTypes[k]);
        if (k === 'shared_tag') renderMemory(); else renderMemoryGraph();
      }));
      byId('mg-in').addEventListener('click', () => { state.memGraphZoom = Math.min(2.4, state.memGraphZoom * 1.18); applyMemGraphTransform(); });
      byId('mg-out').addEventListener('click', () => { state.memGraphZoom = Math.max(0.24, state.memGraphZoom / 1.18); applyMemGraphTransform(); });
      byId('mg-fit').addEventListener('click', fitMemGraph);

      attachPinchPan(
        byId('mem-graph-wrap'),
        () => ({ zoom: state.memGraphZoom, pan: state.memGraphPan }),
        (z, p) => { state.memGraphZoom = z; state.memGraphPan = p; applyMemGraphTransform(); },
        { min: 0.24, max: 2.4 },
        { onFit: fitMemGraph }
      );

      // 6. SETTINGS (monotonic opsRenderSeq guard + Promise.allSettled + mobile cards + Appearance & App)
      async function renderSettings() {
        const seq = ++state.opsRenderSeq;
        byId('set-nav').querySelectorAll('button').forEach(b => b.classList.toggle('active', b.dataset.sec === state.setSec));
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
        } else if (state.setSec === 'secrets') {
          byId('set-heading').textContent = 'Secrets (Keychain)';
          const add = el('button', '+ Add Secret', 'btn capsule prominent sm'); add.type = 'button'; add.addEventListener('click', () => openSecretDrawer('', ''));
          acts.append(add);
          const [secR, nsR] = await Promise.allSettled([api('secrets'), api('secrets/namespaces')]);
          if (seq !== state.opsRenderSeq) return;
          if (nsR.status === 'fulfilled' && Array.isArray(nsR.value) && nsR.value.length) state.secretNamespaces = nsR.value;
          if (secR.status === 'rejected') { emptyBox(body, 'Secrets unavailable', secR.reason?.message || 'Unable to read Keychain metadata.'); return; }
          state.secrets = secR.value || [];
          const buildSecActions = s => {
            const sk = s.namespace + ':' + s.name;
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
            return wrap;
          };
          if (isMobile()) {
            body.classList.add('card-mode');
            const cards = el('div', null, 'kv-cards');
            state.secrets.forEach(s => {
              const c = el('div', null, 'kv-card');
              c.append(el('div', s.name, 'kv-card-title'));
              const m = el('div', null, 'kv-card-meta');
              m.append(el('span', `${s.namespace} · ${s.source || 'Keychain'}`));
              const ac = buildSecActions(s); ac.className = 'kv-card-actions';
              c.append(m, ac); cards.append(c);
            });
            body.replaceChildren(state.secrets.length ? cards : el('div', 'No secrets found.', 'empty-state'));
            return;
          }
          const tbl = el('table', null, 'dt');
          const hr = tbl.createTHead().insertRow(); ['Name', 'Namespace', 'Store', 'Action'].forEach(h => hr.append(el('th', h)));
          const tb = tbl.createTBody();
          state.secrets.forEach(s => {
            const tr = tb.insertRow();
            const tdA = tr.insertCell(); tdA.append(buildSecActions(s));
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

      byId('set-nav').querySelectorAll('button').forEach(b => b.addEventListener('click', () => {
        state.setSec = b.dataset.sec;
        if (isMobile() && sheetState?.kind === 'set-nav') closeSheet();
        renderSettings();
      }));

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
          ['Appearance & App', 'Settings', () => { state.setSec = 'appearance'; switchSpace('settings'); }],
          ['Toggle Light / Dark', 'Action', () => byId('theme-toggle')?.click()],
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
      if (qTheme === 'dark' || qTheme === 'light' || qTheme === 'auto') state.themeMode = qTheme;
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
