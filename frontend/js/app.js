/**
 * LumaHome Dashboard - Frontend Controller
 * ----------------------------------------
 * This file only handles UI rendering and user interactions.
 * All smart-home decisions/state changes are executed by SWI-Prolog via /api/* endpoints.
 */

const API = {
  state: '/api/state',
  roomAction: '/api/room/action',
  roomBrightness: '/api/room/brightness',
  roomMotion: '/api/room/motion',
  roomOccupancy: '/api/room/occupancy',
  all: '/api/all',
  automationApply: '/api/automation/apply',
  energyApply: '/api/energy/apply',
  timeMode: '/api/time_mode',
  mode: '/api/mode',
  planDefault: '/api/plan/default',
  planApply: '/api/plan/apply',
  planCustom: '/api/plan/custom',
  reset: '/api/reset',
  health: '/api/health'
};

const ROOM_ICONS = {
  living_room: 'fa-couch',
  bedroom: 'fa-bed',
  kitchen: 'fa-utensils',
  bathroom: 'fa-bath'
};

let appState = null;
let isBusy = false;
let refreshTimer = null;
const pendingBrightness = new Map(); // roomId -> timeout id

/* -------------------- Utilities -------------------- */

function $(id) { return document.getElementById(id); }

function escapeHtml(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function titleCaseFromId(id) {
  return String(id).replace(/_/g, ' ').replace(/\b\w/g, c => c.toUpperCase());
}

function formatTime(tsSeconds) {
  if (!tsSeconds || Number.isNaN(Number(tsSeconds))) return 'Just now';
  const d = new Date(Number(tsSeconds) * 1000);
  return d.toLocaleString([], { hour: '2-digit', minute: '2-digit', second: '2-digit', month: 'short', day: '2-digit' });
}

function setLoading(loading) {
  isBusy = loading;
  const bar = $('loadingBar');
  if (bar) bar.classList.toggle('show', loading);
  document.querySelectorAll('button').forEach(btn => {
    // keep sidebar/menu button usable; others disabled during requests to avoid racey clicks
    if (btn.id === 'mobileMenuBtn') return;
    btn.disabled = loading ? true : false;
  });
}

function showToast(message, type = 'info') {
  const container = $('toastContainer');
  if (!container) return;
  const el = document.createElement('div');
  el.className = `toast ${type}`;
  const icon = type === 'success' ? 'fa-circle-check' : type === 'error' ? 'fa-circle-exclamation' : 'fa-circle-info';
  el.innerHTML = `
    <div class="toast-icon"><i class="fa-solid ${icon}"></i></div>
    <p class="toast-msg">${escapeHtml(message)}</p>
  `;
  container.appendChild(el);
  setTimeout(() => {
    el.classList.add('hide');
    setTimeout(() => el.remove(), 180);
  }, 2600);
}

async function apiRequest(url, options = {}) {
  const config = {
    headers: { 'Content-Type': 'application/json', ...(options.headers || {}) },
    ...options
  };
  const res = await fetch(url, config);
  const text = await res.text();
  let data = null;
  try { data = text ? JSON.parse(text) : null; } catch (e) { data = null; }
  if (!res.ok) {
    const msg = (data && (data.error || data.message)) || `Request failed (${res.status})`;
    throw new Error(msg);
  }
  if (!data) throw new Error('Empty response from server.');
  if (data.ok === false) throw new Error(data.error || 'Request rejected by Prolog server.');
  return data;
}

async function loadState(showLoader = true) {
  try {
    if (showLoader) setLoading(true);
    const data = await apiRequest(API.state, { method: 'GET' });
    appState = data.state;
    renderAll();
    setApiStatus(true);
    return data.state;
  } catch (err) {
    console.error(err);
    setApiStatus(false);
    showToast(`Could not load state from Prolog: ${err.message}`, 'error');
  } finally {
    if (showLoader) setLoading(false);
  }
}

async function runAction(requestFn, successMessage, opts = {}) {
  const { silentSuccess = false, reload = true } = opts;
  try {
    setLoading(true);
    const data = await requestFn();
    if (data && data.state) {
      appState = data.state;
      renderAll();
    } else if (reload) {
      await loadState(false);
    }
    if (!silentSuccess) showToast(successMessage || data?.message || 'Action completed.', 'success');
    return data;
  } catch (err) {
    console.error(err);
    showToast(err.message || 'Action failed.', 'error');
    // Re-sync with actual Prolog state in case of partial changes
    try { await loadState(false); } catch (_) {}
  } finally {
    setLoading(false);
  }
}

function setApiStatus(connected) {
  const apiStatusText = $('apiStatusText');
  if (apiStatusText) {
    apiStatusText.textContent = connected ? 'Connected' : 'Disconnected';
    apiStatusText.style.color = connected ? '#b7ffdf' : '#fecaca';
  }
}

/* -------------------- Renderers -------------------- */

function renderAll() {
  if (!appState) return;
  renderSummary();
  renderRooms();
  renderAutomationPanel();
  renderEnergy();
  renderPlanning();
  renderActivity();
}

function renderSummary() {
  const s = appState.summary || {};
  const energy = appState.energy || {};

  setText('statTotalRooms', s.totalRooms ?? '-');
  setText('statLightsOn', s.lightsOn ?? '-');
  setText('statLightsOff', s.lightsOff ?? '-');
  setText('statAvgBrightness', `${s.averageBrightness ?? 0}%`);
  setText('statMode', (s.timeMode || '-').toString().toUpperCase() === 'DAY' ? 'Day Mode' : 'Night Mode');
  setText('statSmartMode', `Smart mode: ${s.smartModeLabel || 'None'}`);
  setText('statEnergy', `${energy.estimatedPercentOfMax ?? 0}% used (est.)`);
  setText('lastActionText', s.lastAction || 'No actions yet.');

  // Top mode pill
  const modePill = $('modePill');
  const modePillText = $('modePillText');
  const modePillIcon = $('modePillIcon');
  const isNight = s.timeMode === 'night';
  if (modePill) modePill.classList.toggle('night', isNight);
  if (modePillText) modePillText.textContent = isNight ? 'Night Mode' : 'Day Mode';
  if (modePillIcon) modePillIcon.className = isNight ? 'fa-solid fa-moon' : 'fa-solid fa-sun';

  // Segmented control
  document.querySelectorAll('[data-time-mode]').forEach(btn => {
    btn.classList.toggle('active', btn.dataset.timeMode === s.timeMode);
  });

  // Smart mode select
  const smartModeSelect = $('smartModeSelect');
  if (smartModeSelect && s.smartMode) smartModeSelect.value = s.smartMode;
}

function setText(id, value) {
  const el = $(id);
  if (el) el.textContent = value;
}

function renderRooms() {
  const grid = $('roomsGrid');
  if (!grid) return;
  const rooms = appState.rooms || [];
  if (!rooms.length) {
    grid.innerHTML = '<div class="panel">No rooms found in Prolog state.</div>';
    return;
  }

  grid.innerHTML = rooms.map(room => roomCardHtml(room)).join('');
  bindRoomCardEvents();
  renderCustomGoalGrid(rooms);
}

function roomCardHtml(room) {
  const isOn = room.status === 'on';
  const icon = ROOM_ICONS[room.id] || 'fa-lightbulb';
  const brightness = Number(room.brightness ?? 0);
  const glowOpacity = Math.max(0.15, Math.min(1, brightness / 100));
  const motionText = room.motion === 'yes' ? 'Detected' : 'No motion';
  const occupancyText = room.occupancy === 'occupied' ? 'Occupied' : 'Empty';
  const motionIcon = room.motion === 'yes' ? 'fa-person-walking' : 'fa-person-circle-xmark';
  const occupancyIcon = room.occupancy === 'occupied' ? 'fa-user-check' : 'fa-user-slash';
  const activeText = room.active ? 'Active' : 'Inactive';

  return `
    <article class="room-card ${isOn ? 'is-on' : 'is-off'}" data-room-card="${escapeHtml(room.id)}" style="--glow-opacity:${glowOpacity}">
      <div class="room-card-top">
        <div class="room-name-wrap">
          <div class="room-icon"><i class="fa-solid ${icon}"></i></div>
          <div style="min-width:0;">
            <h3 class="room-name">${escapeHtml(room.label || titleCaseFromId(room.id))}</h3>
            <p class="room-id">${escapeHtml(String(room.id).replace(/_/g, ' '))}</p>
          </div>
        </div>
        <span class="room-status-pill ${isOn ? 'on' : 'off'}">${isOn ? 'ON' : 'OFF'}</span>
      </div>

      <div class="room-visual">
        <div class="bulb-wrap" aria-hidden="true">
          <div class="bulb-glow"></div>
          <i class="fa-solid fa-lightbulb bulb-icon"></i>
        </div>
        <div class="room-visual-meta">
          <p class="room-brightness-big" id="brightnessBig-${escapeHtml(room.id)}">${brightness}%</p>
          <p class="room-brightness-label">Brightness level</p>
        </div>
      </div>

      <div class="toggle-row">
        <span class="toggle-label">Power</span>
        <label class="switch" title="Toggle light ON/OFF">
          <input type="checkbox" class="room-toggle" data-room="${escapeHtml(room.id)}" ${isOn ? 'checked' : ''}>
          <span class="switch-slider"></span>
        </label>
      </div>

      <div class="brightness-control">
        <div class="brightness-head">
          <span>Brightness</span>
          <strong id="brightnessValue-${escapeHtml(room.id)}">${brightness}%</strong>
        </div>
        <input
          type="range"
          min="0"
          max="100"
          value="${brightness}"
          class="range room-brightness"
          data-room="${escapeHtml(room.id)}"
          id="brightnessRange-${escapeHtml(room.id)}"
          style="--range-pct:${brightness}%"
          aria-label="Brightness for ${escapeHtml(room.label || room.id)}"
        />
      </div>

      <div class="room-meta">
        <div class="meta-item">
          <span class="meta-label">Motion</span>
          <div class="meta-value">
            <i class="fa-solid ${motionIcon} ${room.motion === 'yes' ? 'warn' : 'muted'}"></i>
            <span>${motionText}</span>
          </div>
        </div>
        <div class="meta-item">
          <span class="meta-label">Occupancy</span>
          <div class="meta-value">
            <i class="fa-solid ${occupancyIcon} ${room.occupancy === 'occupied' ? 'ok' : 'muted'}"></i>
            <span>${occupancyText}</span>
          </div>
        </div>
        <div class="meta-item">
          <span class="meta-label">Prolog Rule</span>
          <div class="meta-value">
            <i class="fa-solid fa-circle-nodes ${room.active ? 'ok' : 'muted'}"></i>
            <span>${activeText}</span>
          </div>
        </div>
        <div class="meta-item">
          <span class="meta-label">Quick Facts</span>
          <div class="meta-value" style="gap:6px;">
            <button class="btn btn-ghost btn-sm" style="padding:6px 8px; font-size:0.68rem;" data-motion-toggle="${escapeHtml(room.id)}" title="Toggle motion fact in Prolog">
              <i class="fa-solid fa-person-rays"></i>
            </button>
            <button class="btn btn-ghost btn-sm" style="padding:6px 8px; font-size:0.68rem;" data-occupancy-toggle="${escapeHtml(room.id)}" title="Toggle occupancy fact in Prolog">
              <i class="fa-solid fa-user"></i>
            </button>
          </div>
        </div>
      </div>
    </article>
  `;
}

function bindRoomCardEvents() {
  // Toggle on/off
  document.querySelectorAll('.room-toggle').forEach(input => {
    input.addEventListener('change', async (e) => {
      const room = e.target.dataset.room;
      const action = e.target.checked ? 'on' : 'off';
      await runAction(() => apiRequest(API.roomAction, {
        method: 'POST',
        body: JSON.stringify({ room, action })
      }), `Room ${titleCaseFromId(room)} turned ${action.toUpperCase()} via Prolog.`);
    });
  });

  // Brightness slider (debounced)
  document.querySelectorAll('.room-brightness').forEach(input => {
    input.addEventListener('input', (e) => {
      const room = e.target.dataset.room;
      const value = Number(e.target.value);
      updateBrightnessUI(room, value);

      // Debounce API call to avoid flooding Prolog server
      if (pendingBrightness.has(room)) clearTimeout(pendingBrightness.get(room));
      const timeout = setTimeout(async () => {
        pendingBrightness.delete(room);
        await runAction(() => apiRequest(API.roomBrightness, {
          method: 'POST',
          body: JSON.stringify({ room, brightness: value })
        }), `Brightness for ${titleCaseFromId(room)} set to ${value}%.`);
      }, 350);
      pendingBrightness.set(room, timeout);
    });

    // Commit immediately on change (for keyboard / click release)
    input.addEventListener('change', async (e) => {
      const room = e.target.dataset.room;
      const value = Number(e.target.value);
      if (pendingBrightness.has(room)) {
        clearTimeout(pendingBrightness.get(room));
        pendingBrightness.delete(room);
        await runAction(() => apiRequest(API.roomBrightness, {
          method: 'POST',
          body: JSON.stringify({ room, brightness: value })
        }), `Brightness for ${titleCaseFromId(room)} set to ${value}%.`);
      }
    });
  });

  // Motion toggle (fact)
  document.querySelectorAll('[data-motion-toggle]').forEach(btn => {
    btn.addEventListener('click', async () => {
      const room = btn.getAttribute('data-motion-toggle');
      const current = (appState.rooms || []).find(r => r.id === room);
      const next = current && current.motion === 'yes' ? 'no' : 'yes';
      await runAction(() => apiRequest(API.roomMotion, {
        method: 'POST',
        body: JSON.stringify({ room, motion: next })
      }), `Motion fact for ${titleCaseFromId(room)} set to ${next}.`);
    });
  });

  // Occupancy toggle (fact)
  document.querySelectorAll('[data-occupancy-toggle]').forEach(btn => {
    btn.addEventListener('click', async () => {
      const room = btn.getAttribute('data-occupancy-toggle');
      const current = (appState.rooms || []).find(r => r.id === room);
      const next = current && current.occupancy === 'occupied' ? 'empty' : 'occupied';
      await runAction(() => apiRequest(API.roomOccupancy, {
        method: 'POST',
        body: JSON.stringify({ room, occupancy: next })
      }), `Occupancy fact for ${titleCaseFromId(room)} set to ${next}.`);
    });
  });
}

function updateBrightnessUI(room, value) {
  const pct = Math.max(0, Math.min(100, Number(value)));
  const valueEl = $(`brightnessValue-${room}`);
  const bigEl = $(`brightnessBig-${room}`);
  const rangeEl = $(`brightnessRange-${room}`);
  if (valueEl) valueEl.textContent = `${pct}%`;
  if (bigEl) bigEl.textContent = `${pct}%`;
  if (rangeEl) rangeEl.style.setProperty('--range-pct', `${pct}%`);

  const card = document.querySelector(`[data-room-card="${room}"]`);
  if (card) {
    card.style.setProperty('--glow-opacity', String(Math.max(0.15, Math.min(1, pct / 100))));
    // Visual hint only; actual ON/OFF comes from Prolog after request completes
    if (pct > 0) card.classList.add('is-on');
  }
}

function renderAutomationPanel() {
  // Nothing dynamic beyond summary-selected controls; kept for completeness/future extension
  if (!appState) return;
}

function renderEnergy() {
  if (!appState) return;
  const e = appState.energy || {};
  const s = appState.summary || {};
  const pct = Math.max(0, Math.min(100, Number(e.estimatedPercentOfMax ?? 0)));
  const units = Number(e.estimatedUnits ?? 0);
  const maxUnits = (Number(s.totalRooms ?? 4) * 100);

  setText('energyActiveLights', String(e.activeLights ?? 0));
  setText('energyPercentText', `${pct}%`);
  setText('energyUnitsText', `${units} / ${maxUnits} units (brightness sum)`);
  setText('energyRuleStatus', 'Active (rule-based)');

  const bar = $('energyBarFill');
  if (bar) bar.style.width = `${pct}%`;
}

function renderPlanning() {
  if (!appState) return;
  const p = appState.planning || {};
  setText('planCurrentState', p.currentStateText || '-');
  setText('planDefaultGoal', p.defaultGoalText || '-');

  const planOutput = $('planOutput');
  if (planOutput) planOutput.textContent = p.lastResult || 'No plan generated yet.';

  renderPlanStepsFromResult(p.lastResult || '');
}

function renderPlanStepsFromResult(resultText) {
  const container = $('planSteps');
  const chip = $('planStatusChip');
  if (!container) return;

  // Parse "Plan: ..." line if present
  let planLine = '';
  const lines = String(resultText || '').split('\n');
  for (const line of lines) {
    if (line.toLowerCase().startsWith('plan:')) {
      planLine = line.replace(/^Plan:\s*/i, '').trim();
      break;
    }
  }

  if (!planLine) {
    // Try to detect inline "Plan generated and applied: ..."
    const m = String(resultText || '').match(/Plan generated and applied:\s*(.*)$/i);
    if (m) planLine = m[1].trim();
  }

  if (!planLine || planLine === 'No plan generated yet.') {
    container.innerHTML = '';
    if (chip) chip.textContent = 'No plan yet';
    return;
  }

  if (planLine.includes('No actions needed')) {
    container.innerHTML = `
      <div class="plan-step">
        <span class="plan-step-num"><i class="fa-solid fa-check" style="font-size:0.6rem"></i></span>
        <span>Goal already satisfied. No actions required.</span>
      </div>`;
    if (chip) chip.textContent = 'Goal satisfied';
    return;
  }

  const parts = planLine.split('|').map(s => s.trim()).filter(Boolean);
  if (!parts.length) {
    container.innerHTML = '';
    if (chip) chip.textContent = 'Plan available';
    return;
  }

  container.innerHTML = parts.map((step, idx) => {
    const clean = step.replace(/^\d+\.\s*/, '');
    return `
      <div class="plan-step">
        <span class="plan-step-num">${idx + 1}</span>
        <span>${escapeHtml(clean)}</span>
      </div>
    `;
  }).join('');

  if (chip) chip.textContent = `${parts.length} step${parts.length === 1 ? '' : 's'}`;
}

function renderCustomGoalGrid(rooms) {
  const grid = $('customGoalGrid');
  if (!grid) return;
  const source = rooms && rooms.length ? rooms : (appState?.rooms || []);
  grid.innerHTML = source.map(room => {
    const defaultGoal = (room.id === 'living_room') ? 'on' : (room.id === 'bedroom' ? 'off' : 'off');
    // Prefer current room state as a convenient starting point? better keep defaults aligned with project goal
    return `
      <div class="goal-item">
        <label class="goal-item-label" for="goal-${escapeHtml(room.id)}">${escapeHtml(room.label || titleCaseFromId(room.id))}</label>
        <select class="goal-select" id="goal-${escapeHtml(room.id)}" data-goal-room="${escapeHtml(room.id)}">
          <option value="on" ${defaultGoal === 'on' ? 'selected' : ''}>ON</option>
          <option value="off" ${defaultGoal === 'off' ? 'selected' : ''}>OFF</option>
        </select>
      </div>
    `;
  }).join('');
}

function renderActivity() {
  const list = $('activityList');
  if (!list) return;
  const history = appState?.history || [];
  if (!history.length) {
    list.innerHTML = '<div class="activity-empty">No activity recorded yet.</div>';
    return;
  }

  list.innerHTML = history.map(item => {
    const msg = String(item.message || '');
    const meta = iconForMessage(msg);
    return `
      <div class="activity-item">
        <div class="activity-icon ${meta.colorClass}"><i class="fa-solid ${meta.icon}"></i></div>
        <div style="min-width:0;">
          <p class="activity-msg">${escapeHtml(msg)}</p>
          <p class="activity-time">${escapeHtml(formatTime(item.timestamp))}</p>
        </div>
      </div>
    `;
  }).join('');
}

function iconForMessage(msg) {
  const m = msg.toLowerCase();
  if (m.includes('error') || m.includes('failed')) return { icon: 'fa-triangle-exclamation', colorClass: 'rose' };
  if (m.includes('plan')) return { icon: 'fa-route', colorClass: 'amber' };
  if (m.includes('mode') || m.includes('automatic') || m.includes('energy')) return { icon: 'fa-wand-magic-sparkles', colorClass: 'cyan' };
  if (m.includes('off')) return { icon: 'fa-power-off', colorClass: 'amber' };
  if (m.includes('on') || m.includes('brightness')) return { icon: 'fa-lightbulb', colorClass: 'green' };
  if (m.includes('reset')) return { icon: 'fa-arrow-rotate-left', colorClass: 'cyan' };
  return { icon: 'fa-circle-check', colorClass: '' };
}

/* -------------------- Event bindings -------------------- */

function bindStaticEvents() {
  // Refresh/reset
  $('refreshBtn')?.addEventListener('click', () => loadState(true));
  $('refreshLogBtn')?.addEventListener('click', () => loadState(true));
  $('resetBtn')?.addEventListener('click', async () => {
    if (!confirm('Reset the Prolog system to its default state?')) return;
    await runAction(() => apiRequest(API.reset, { method: 'POST' }), 'System reset to default Prolog state.');
  });

  // Global controls
  $('allOnBtn')?.addEventListener('click', () => runAction(
    () => apiRequest(API.all, { method: 'POST', body: JSON.stringify({ action: 'on' }) }),
    'All lights turned ON (Prolog).'
  ));
  $('allOffBtn')?.addEventListener('click', () => runAction(
    () => apiRequest(API.all, { method: 'POST', body: JSON.stringify({ action: 'off' }) }),
    'All lights turned OFF (Prolog).'
  ));
  $('applyAutoBtnTop')?.addEventListener('click', () => applyAutomaticLighting());
  $('applyAutoBtn')?.addEventListener('click', () => applyAutomaticLighting());
  $('applyEnergyBtnTop')?.addEventListener('click', () => applyEnergySaving());
  $('applyEnergyBtn')?.addEventListener('click', () => applyEnergySaving());

  // Time mode segmented
  document.querySelectorAll('[data-time-mode]').forEach(btn => {
    btn.addEventListener('click', async () => {
      const mode = btn.dataset.timeMode;
      await runAction(() => apiRequest(API.timeMode, {
        method: 'POST',
        body: JSON.stringify({ mode })
      }), `Time mode set to ${mode.toUpperCase()} (Prolog).`);
    });
  });

  // Smart mode
  $('applyModeBtn')?.addEventListener('click', async () => {
    const mode = $('smartModeSelect')?.value || 'none';
    await runAction(() => apiRequest(API.mode, {
      method: 'POST',
      body: JSON.stringify({ mode })
    }), `Smart mode "${mode}" applied by Prolog.`);
  });

  // Planning
  $('planDefaultBtn')?.addEventListener('click', async () => {
    await runAction(() => apiRequest(API.planDefault, { method: 'GET' }), 'Default plan generated from Prolog.');
  });
  $('planApplyBtn')?.addEventListener('click', async () => {
    await runAction(() => apiRequest(API.planApply, { method: 'POST' }), 'Plan generated and applied by Prolog.');
  });
  $('planCustomBtn')?.addEventListener('click', async () => {
    const goal = {};
    document.querySelectorAll('[data-goal-room]').forEach(sel => {
      goal[sel.getAttribute('data-goal-room')] = sel.value;
    });
    await runAction(() => apiRequest(API.planCustom, {
      method: 'POST',
      body: JSON.stringify({ goal })
    }), 'Custom plan generated from Prolog.');
  });

  // Mobile menu
  setupMobileSidebar();

  // Smooth nav active state on scroll
  setupScrollSpy();

  // Close sidebar when clicking nav links on mobile
  document.querySelectorAll('.nav-link[data-section]').forEach(link => {
    link.addEventListener('click', () => {
      closeSidebar();
    });
  });
}

function applyAutomaticLighting() {
  return runAction(() => apiRequest(API.automationApply, { method: 'POST' }), 'Automatic lighting applied by Prolog rules.');
}

function applyEnergySaving() {
  return runAction(() => apiRequest(API.energyApply, { method: 'POST' }), 'Energy-saving rules applied by Prolog.');
}

function setupMobileSidebar() {
  const btn = $('mobileMenuBtn');
  const sidebar = $('sidebar');
  if (!btn || !sidebar) return;

  let overlay = document.querySelector('.sidebar-overlay');
  if (!overlay) {
    overlay = document.createElement('div');
    overlay.className = 'sidebar-overlay';
    document.body.appendChild(overlay);
  }

  btn.addEventListener('click', () => {
    const isOpen = sidebar.classList.toggle('open');
    overlay.classList.toggle('show', isOpen);
  });
  overlay.addEventListener('click', closeSidebar);
  window.addEventListener('resize', () => {
    if (window.innerWidth > 960) closeSidebar();
  });
}

function closeSidebar() {
  const sidebar = $('sidebar');
  const overlay = document.querySelector('.sidebar-overlay');
  sidebar?.classList.remove('open');
  overlay?.classList.remove('show');
}

function setupScrollSpy() {
  const links = Array.from(document.querySelectorAll('.nav-link[data-section]'));
  const sections = links
    .map(link => document.getElementById(link.dataset.section))
    .filter(Boolean);

  if (!('IntersectionObserver' in window) || sections.length === 0) return;

  const observer = new IntersectionObserver((entries) => {
    entries.forEach(entry => {
      if (entry.isIntersecting) {
        const id = entry.target.id;
        links.forEach(link => link.classList.toggle('active', link.dataset.section === id));
      }
    });
  }, { rootMargin: '-25% 0px -55% 0px', threshold: 0.05 });

  sections.forEach(section => observer.observe(section));
}

/* -------------------- Init -------------------- */

async function init() {
  bindStaticEvents();
  await loadState(true);
  // Periodic refresh to keep UI synced with Prolog state (lightweight polling)
  refreshTimer = setInterval(() => {
    // Don't refresh while user is actively dragging slider
    if (pendingBrightness.size > 0 || isBusy) return;
    loadState(false);
  }, 10000);
}

document.addEventListener('DOMContentLoaded', init);
