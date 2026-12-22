const inGame = typeof window.GetParentResourceName === 'function';
const resourceName = inGame ? window.GetParentResourceName() : 'fx-gangs';

let gangs = [];
let currentGang = null;
let pendingGangId = null;
let mockPlacing = null;
let deleteArmed = false;
let deleteTimer = null;

const $ = (sel) => document.querySelector(sel);
const $$ = (sel) => Array.from(document.querySelectorAll(sel));

const app = $('#app');
const viewList = $('#viewList');
const viewCreate = $('#viewCreate');
const viewConfig = $('#viewConfig');
const bossApp = $('#bossApp');
const f5App = $('#f5App');
const helpModal = $('#helpModal');
const gangListEl = $('#gangList');
const emptyListEl = $('#emptyList');
const placingBar = $('#placingBar');

const SPOT_TOTAL = 7;

function escapeHtml(str) {
    return String(str == null ? '' : str)
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/"/g, '&quot;')
        .replace(/'/g, '&#039;');
}

function gangInitial(name) {
    const clean = String(name || '?').trim();
    return clean ? clean.charAt(0).toUpperCase() : '?';
}

function spotsCountOf(gang) {
    if (typeof gang.spotsCount === 'number') return gang.spotsCount;
    return gang.spots ? Object.keys(gang.spots).length : 0;
}

function showView(name) {
    viewList.hidden = name !== 'list';
    viewCreate.hidden = name !== 'create';
    viewConfig.hidden = name !== 'config';

    if (name !== 'config') {
        currentGang = null;
        disarmDelete();
    }

    if (name === 'list' || name === 'create') {
        const headerGangEl = $('#headerGangName');
        if (headerGangEl) headerGangEl.textContent = '- Admin';
    }

    setActiveNav(name);
}

function setActiveNav(view) {
    $$('.nav-item').forEach((btn) => btn.classList.remove('active'));
    $$('.nav-item[data-view]').forEach((btn) => {
        btn.classList.toggle('active', btn.dataset.view === view);
    });
}

function showToast(text, type) {
    nui('showNotification', { text: text, type: type || 'info' });
}

function showPreviewToast(text, type) {
    let wrap = $('#notifyWrap');
    if (!wrap) {
        wrap = document.createElement('div');
        wrap.id = 'notifyWrap';
        document.body.appendChild(wrap);
    }
    while (wrap.children.length >= 4) wrap.removeChild(wrap.firstChild);

    const toast = document.createElement('div');
    toast.className = 'toast ' + (type || 'info');
    toast.textContent = text;
    wrap.appendChild(toast);

    requestAnimationFrame(() => toast.classList.add('show'));
    setTimeout(() => {
        toast.classList.remove('show');
        setTimeout(() => toast.remove(), 250);
    }, 3300);
}

function renderList() {
    const filtered = gangs;

    const doneSpots = gangs.reduce((sum, g) => sum + spotsCountOf(g), 0);
    const totalSpots = gangs.length * SPOT_TOTAL;
    const fillEl = document.querySelector('#spotsProgressFill');
    const textEl = $('#spotsProgressText');
    if (fillEl) fillEl.style.width = (totalSpots ? Math.round((doneSpots / totalSpots) * 100) : 0) + '%';
    if (textEl) textEl.textContent = doneSpots + ' / ' + totalSpots;

    if (emptyListEl) emptyListEl.hidden = gangs.length !== 0;
    if (!gangListEl) return;
    gangListEl.innerHTML = '';

    filtered.forEach((gang) => {
        const count = spotsCountOf(gang);
        const percent = Math.round((count / SPOT_TOTAL) * 100);

        const createdText = gang.createdAt && String(gang.createdAt).includes('-')
            ? String(gang.createdAt).slice(0, 10)
            : null;

        const card = document.createElement('article');
        card.className = 'gang-card';
        card.innerHTML =
            '<h3>' + escapeHtml(gang.name) + '</h3>' +
            '<p class="gang-desc">Boss: <b>' + escapeHtml(gang.bossName || 'Unknown') + '</b>' +
                (createdText ? '<br>Created: ' + escapeHtml(createdText) : '') + '</p>' +
            '<div class="rewards-row">' +
                '<span class="reward ' + (gang.online ? 'green' : 'gray') + '"><img src="' + (gang.online ? 'icons/eye-on.png' : 'icons/pause.png') + '" alt="">' + (gang.online ? 'Online' : 'Offline') + '</span>' +
                '<span class="reward yellow"><img src="icons/star.png" alt="">' + count + '/' + SPOT_TOTAL + ' spots</span>' +
                '<span class="reward purple">#' + escapeHtml(gang.id) + '</span>' +
            '</div>' +
            '<div class="card-divider"></div>' +
            '<div class="req-block">' +
                '<div class="req-title">BOSS</div>' +
                '<div class="req-line"><img src="icons/user.png" alt=""><b>' + escapeHtml(gang.bossName || 'Unknown') + '</b></div>' +
                '<div class="req-line"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><rect x="3" y="5" width="18" height="14" rx="2"/><circle cx="8.5" cy="10.5" r="1.6"/><path d="M5.5 17c.8-1.6 1.7-2.4 3-2.4s2.2.8 3 2.4M14 9.5h4.5M14 12.5h4.5"/></svg>Boss ID: <b>' + escapeHtml(gang.bossId || '—') + '</b></div>' +
            '</div>' +
            '<button class="card-btn" type="button"><img class="btn-icon" src="icons/play.png" alt="">Open Config</button>';

        card.addEventListener('click', () => openConfig(gang.id));
        gangListEl.appendChild(card);
    });
}

function findGang(id) {
    return gangs.find((g) => Number(g.id) === Number(id)) || null;
}

function openConfig(id) {
    const gang = findGang(id);
    if (!gang) return;
    currentGang = gang;
    renderConfig();
    showView('config');

    currentGang = gang;
}

function renderConfig() {
    if (!currentGang) return;
    const gang = currentGang;
    const spots = gang.spots || {};

    const avatarEl = $('#cfgAvatar');
    if (avatarEl) avatarEl.textContent = gangInitial(gang.name);
    const nameEl = $('#cfgName');
    if (nameEl) nameEl.textContent = gang.name;
    const bossEl = $('#cfgBoss');
    if (bossEl) bossEl.textContent = 'Boss: ' + (gang.bossName || 'Unknown');
    const headerGangEl = $('#headerGangName');
    if (headerGangEl) headerGangEl.textContent = '- ' + gang.name;
    $('#cfgMeta').textContent =
        'DB ID: ' + (gang.bossId || '—') +
        (gang.createdAt ? '  •  ' + String(gang.createdAt).replace('T', ' ').slice(0, 16) : '');

    const pill = $('#cfgOnline');
    if (pill) {
        pill.className = 'online-pill ' + (gang.online ? 'on' : '');
        pill.innerHTML = gang.online ? '<img src="icons/eye-on.png" alt="">Online' : '<img src="icons/pause.png" alt="">Offline';
    }

    const spotsCountEl = $('#cfgSpotsCount');
    if (spotsCountEl) spotsCountEl.textContent = spotsCountOf(gang) + ' / ' + SPOT_TOTAL + ' set';

    $$('.spot-row').forEach((row) => {
        const key = row.dataset.key;
        const spot = spots[key];
        const statusEl = row.querySelector('.spot-status');
        const coordsEl = row.querySelector('.spot-coords');
        const setBtn = row.querySelector('.set-spot-btn');
        const clearBtn = row.querySelector('.clear-spot-btn');

        row.classList.toggle('is-set', !!spot);
        if (statusEl) statusEl.textContent = spot ? 'Set' : 'Not set';
        if (coordsEl) coordsEl.textContent = spot
            ? ('x ' + Number(spot.x).toFixed(1) + '  y ' + Number(spot.y).toFixed(1) + '  z ' + Number(spot.z).toFixed(1) + '  h ' + Number(spot.h || 0).toFixed(0))
            : '—';
        setBtn.innerHTML = spot ? '<img class="btn-icon" src="icons/done.png" alt="">Edit' : '<img class="btn-icon" src="icons/hand.png" alt="">Set';
        clearBtn.classList.toggle('hidden', !spot);
    });

    renderRanks(gang);
    disarmDelete();
}

const MAX_RANKS = 10;

function ranksOf(gang) {
    return gang && Array.isArray(gang.ranks) ? gang.ranks : [];
}

function renderRanks(gang) {
    const list = $('#rankList');
    if (!list) return;
    const ranks = ranksOf(gang);

    const countEl = $('#cfgRanksCount');
    if (countEl) countEl.textContent = ranks.length + ' / ' + MAX_RANKS;

    if (ranks.length === 0) {
        list.innerHTML = '<div class="rank-empty">No ranks defined yet. Add ranks above, then pick the boss rank.</div>';
        return;
    }

    list.innerHTML = '';
    ranks.forEach((rank, idx) => {
        const row = document.createElement('div');
        row.className = 'rank-row' + (rank.is_boss ? ' is-boss' : '');
        row.innerHTML =
            '<span class="rank-index">' + (idx + 1) + '</span>' +
            '<span class="rank-name">' + escapeHtml(rank.name) + '</span>' +
            (rank.is_boss
                ? '<span class="rank-badge">Boss</span>'
                : '<button type="button" class="rank-btn" data-set-boss="' + escapeHtml(rank.name) + '">Set as Boss</button>') +
            '<button type="button" class="rank-btn del-btn" data-del-rank="' + escapeHtml(rank.name) + '" title="Remove rank"><img src="icons/close.png" alt=""></button>';
        list.appendChild(row);
    });
}

function showRankError(text) {
    const el = $('#rankError');
    if (!el) return;
    el.textContent = text;
    el.hidden = !text;
}

function addRankFromInput() {
    if (!currentGang) return;
    const input = $('#rankNameInput');
    const name = input.value.trim();

    if (name.length < 1) {
        showRankError('Enter a rank name.');
        return;
    }

    const ranks = ranksOf(currentGang);
    if (ranks.length >= MAX_RANKS) {
        showRankError('This gang already has the maximum of 10 ranks.');
        return;
    }
    if (ranks.some((r) => String(r.name).toLowerCase() === name.toLowerCase())) {
        showRankError('A rank with this name already exists.');
        return;
    }

    showRankError('');
    input.value = '';
    nui('addGangRank', { gangId: currentGang.id, name: name });
}

const addRankBtn = $('#addRankBtn');
if (addRankBtn) addRankBtn.addEventListener('click', addRankFromInput);

const rankNameInputEl = $('#rankNameInput');
if (rankNameInputEl) {
    rankNameInputEl.addEventListener('keydown', (e) => {
        if (e.key === 'Enter') addRankFromInput();
    });
}

const rankListEl = $('#rankList');
if (rankListEl) {
    rankListEl.addEventListener('click', (e) => {
        if (!currentGang) return;
        const bossBtn = e.target.closest('[data-set-boss]');
        const delBtn = e.target.closest('[data-del-rank]');
        if (bossBtn) {
            nui('setBossRank', { gangId: currentGang.id, name: bossBtn.dataset.setBoss });
        } else if (delBtn) {
            nui('removeGangRank', { gangId: currentGang.id, name: delBtn.dataset.delRank });
        }
    });
}

let bossData = null;

function formatMoney(amount) {
    const n = Math.floor(Number(amount) || 0);
    return '$' + n.toLocaleString('en-US');
}

function renderBoss(data) {
    if (!data) return;
    bossData = data;

    const nameEl = $('#bossGangName');
    if (nameEl) nameEl.textContent = data.gangName || '—';

    const members = Array.isArray(data.members) ? data.members : [];
    const bossMember = members.find((m) => m.isBoss);
    const bossEl = $('#bossGangBoss');
    if (bossEl) bossEl.textContent = bossMember ? bossMember.name : '—';

    const fundEl = $('#bossFundText');
    if (fundEl) fundEl.textContent = formatMoney(data.fund);

    const countEl = $('#bossMemberCount');
    if (countEl) countEl.textContent = members.length + (members.length === 1 ? ' member' : ' members');

    const list = $('#bossMemberList');
    if (!list) return;

    const bossRankName = String(data.bossRank || 'Boss').toLowerCase();
    const rankOptions = (Array.isArray(data.ranks) ? data.ranks : [])
        .filter((r) => String(r).toLowerCase() !== bossRankName)
        .map((r) => '<option value="' + escapeHtml(r) + '">' + escapeHtml(r) + '</option>')
        .join('');

    list.innerHTML = '';
    members.forEach((member) => {
        const row = document.createElement('tr');

        const statusCell = member.online
            ? '<span class="st st-on"><img src="icons/eye-on.png" alt="">Online</span>'
            : '<span class="st st-off"><img src="icons/pause.png" alt="">Offline</span>';

        const fireBtn = '<button type="button" class="icon-btn danger" data-member-fire="' + escapeHtml(member.identifier) + '" title="Remove from gang"><img src="icons/close.png" alt=""></button>';

        let rankCell = '';
        let shiftCell = '';
        let actionCell = '';
        if (member.isBoss) {
            rankCell = '<span class="rank-badge"><img src="icons/crown.png" alt="">Boss</span>';
        } else if (rankOptions) {
            rankCell = '<select class="rank-select" data-member-rank="' + escapeHtml(member.identifier) + '">' + rankOptions + '</select>';
            shiftCell =
                '<button type="button" class="icon-btn" data-rank-up="' + escapeHtml(member.identifier) + '" title="Rank up"><img src="icons/arrow-up-left.png" alt=""></button>' +
                '<button type="button" class="icon-btn" data-rank-down="' + escapeHtml(member.identifier) + '" title="Rank down"><img src="icons/arrow-down-right.png" alt=""></button>';
            actionCell = fireBtn;
        } else {
            rankCell = '<span class="boss-member-rank">' + escapeHtml(member.rank || 'Member') + '</span>';
            actionCell = fireBtn;
        }

        row.innerHTML =
            '<td><span class="boss-member-name">' + escapeHtml(member.name) + '</span></td>' +
            '<td>' + statusCell + '</td>' +
            '<td>' + rankCell + '</td>' +
            '<td><div class="shift-cell">' + shiftCell + '</div></td>' +
            '<td><div class="action-cell">' + actionCell + '</div></td>';

        list.appendChild(row);

        if (!member.isBoss && rankOptions) {
            const select = row.querySelector('[data-member-rank]');
            if (select) select.value = member.rank || '';
        }
    });

    const vehicleList = $('#bossVehicleList');
    if (vehicleList) {
        const vehicles = Array.isArray(data.vehicles) ? data.vehicles : [];
        const vehicleCountEl = $('#bossVehicleCount');
        if (vehicleCountEl) vehicleCountEl.textContent = vehicles.length + (vehicles.length === 1 ? ' vehicle' : ' vehicles');

        vehicleList.innerHTML = '';
        if (vehicles.length === 0) {
            vehicleList.innerHTML = '<tr><td colspan="4" class="boss-empty">No vehicles in the gang garage yet.</td></tr>';
        }

        vehicles.forEach((vehicle) => {
            const row = document.createElement('tr');
            const statusCell = vehicle.stored
                ? '<span class="st st-on"><img src="icons/done.png" alt="">In Garage</span>'
                : '<span class="st st-out"><img src="icons/arrow-down-right.png" alt="">Outside</span>';
            const actionCell = vehicle.stored
                ? '<span class="cell-dash">—</span>'
                : '<button type="button" class="rank-btn respawn-btn" data-vehicle-respawn="' + escapeHtml(vehicle.plate) + '"><img class="btn-icon" src="icons/rotate.png" alt="">Respawn $500</button>';

            row.innerHTML =
                '<td><span class="boss-member-name">' + escapeHtml(vehicle.label || vehicle.plate) + '</span></td>' +
                '<td><span class="plate-text">' + escapeHtml(vehicle.plate) + '</span></td>' +
                '<td>' + statusCell + '</td>' +
                '<td>' + actionCell + '</td>';

            vehicleList.appendChild(row);
        });
    }
}

function renderOutfits(data) {
    const list = $('#bossOutfitList');
    if (!list || !data) return;

    const ranks = Array.isArray(data.ranks) ? data.ranks : [];
    const savedRanks = Array.isArray(data.rankOutfits) ? data.rankOutfits : [];
    const hasDefault = data.hasDefaultOutfit === true;

    const countEl = $('#bossOutfitCount');
    if (countEl) {
        const savedCount = savedRanks.length + (hasDefault ? 1 : 0);
        countEl.textContent = savedCount + ' saved';
    }

    function outfitRow(label, rankKey, isSet) {
        const row = document.createElement('div');
        row.className = 'outfit-row';
        const status = isSet
            ? '<span class="st st-on"><img src="icons/done.png" alt="">Saved</span>'
            : '<span class="st st-off"><img src="icons/pause.png" alt="">Not set</span>';
        row.innerHTML =
            '<span class="outfit-name">' + escapeHtml(label) + '</span>' +
            status +
            '<button type="button" class="rank-btn outfit-save-btn" data-outfit-rank="' + escapeHtml(rankKey) + '"><img class="btn-icon" src="icons/hanger.png" alt="">Save current outfit</button>';
        return row;
    }

    list.innerHTML = '';
    list.appendChild(outfitRow('All ranks (default)', '', hasDefault));
    ranks.forEach((rankName) => {
        list.appendChild(outfitRow(rankName, rankName, savedRanks.indexOf(rankName) !== -1));
    });
    if (ranks.length === 0) {
        const empty = document.createElement('div');
        empty.className = 'boss-empty';
        empty.textContent = 'No ranks defined yet. Add ranks in the gang config first.';
        list.appendChild(empty);
    }
}

function bossAmountFrom(inputEl) {
    if (!inputEl || !inputEl.value) return null;
    const amount = Math.floor(Number(inputEl.value));
    return (isNaN(amount) || amount <= 0) ? null : amount;
}

const bossDepositBtnEl = $('#bossDepositBtn');
if (bossDepositBtnEl) {
    bossDepositBtnEl.addEventListener('click', () => {
        const input = $('#bossDepositInput');
        const amount = bossAmountFrom(input);
        if (!amount) { showToast('Enter a valid amount to deposit.', 'error'); return; }
        if (input) input.value = '';
        nui('bossDeposit', { amount: amount });
    });
}

const bossWithdrawBtnEl = $('#bossWithdrawBtn');
if (bossWithdrawBtnEl) {
    bossWithdrawBtnEl.addEventListener('click', () => {
        const input = $('#bossWithdrawInput');
        const amount = bossAmountFrom(input);
        if (!amount) { showToast('Enter a valid amount to withdraw.', 'error'); return; }
        if (input) input.value = '';
        nui('bossWithdraw', { amount: amount });
    });
}

const bossCloseBtnEl = $('#bossCloseBtn');
if (bossCloseBtnEl) bossCloseBtnEl.addEventListener('click', closePanel);

const bossBellBtnEl = $('#bossBellBtn');
if (bossBellBtnEl) bossBellBtnEl.addEventListener('click', () => showToast('No announcements right now.', 'info'));

const bossMoreBtnEl = $('#bossMoreBtn');
if (bossMoreBtnEl) bossMoreBtnEl.addEventListener('click', () => showToast('No extra options available.', 'info'));

const bossMemberListEl = $('#bossMemberList');
if (bossMemberListEl) {
    bossMemberListEl.addEventListener('change', (e) => {
        const select = e.target.closest('[data-member-rank]');
        if (!select) return;
        nui('bossSetRank', { identifier: select.dataset.memberRank, rank: select.value });
    });
    bossMemberListEl.addEventListener('click', (e) => {
        const upBtn = e.target.closest('[data-rank-up]');
        if (upBtn) {
            nui('bossRankUp', { identifier: upBtn.dataset.rankUp });
            return;
        }
        const downBtn = e.target.closest('[data-rank-down]');
        if (downBtn) {
            nui('bossRankDown', { identifier: downBtn.dataset.rankDown });
            return;
        }
        const fireBtn = e.target.closest('[data-member-fire]');
        if (!fireBtn) return;
        nui('bossFire', { identifier: fireBtn.dataset.memberFire });
    });
}

const bossOutfitListEl = $('#bossOutfitList');
if (bossOutfitListEl) {
    bossOutfitListEl.addEventListener('click', (e) => {
        const btn = e.target.closest('[data-outfit-rank]');
        if (!btn) return;
        nui('bossSaveOutfit', { rank: btn.dataset.outfitRank !== undefined ? btn.dataset.outfitRank : '' });
    });
}

const bossVehicleListEl = $('#bossVehicleList');
if (bossVehicleListEl) {
    bossVehicleListEl.addEventListener('click', (e) => {
        const respawnBtn = e.target.closest('[data-vehicle-respawn]');
        if (!respawnBtn) return;
        nui('bossRespawnVehicle', { plate: respawnBtn.dataset.vehicleRespawn });
    });
}

const deleteBtn = $('#deleteGangBtn');

function disarmDelete() {
    deleteArmed = false;
    if (deleteTimer) clearTimeout(deleteTimer);
    deleteTimer = null;
    if (deleteBtn) {
        deleteBtn.classList.remove('armed');
        deleteBtn.textContent = 'Delete Gang';
    }
}

if (deleteBtn) deleteBtn.addEventListener('click', () => {
    if (!currentGang) return;

    if (!deleteArmed) {
        deleteArmed = true;
        deleteBtn.classList.add('armed');
        deleteBtn.textContent = 'Are you sure? Click again';
        deleteTimer = setTimeout(disarmDelete, 3000);
        return;
    }

    disarmDelete();
    nui('deleteGang', { id: currentGang.id });
});

function nui(callback, data) {
    if (!inGame) {
        mockHandle(callback, data || {});
        return;
    }
    fetch('https://' + resourceName + '/' + callback, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json; charset=UTF-8' },
        body: JSON.stringify(data || {})
    }).catch((err) => console.error('[P-gang] NUI callback failed:', callback, err));
}

function showCreateError(text) {
    const el = $('#createError');
    if (!el) return;
    el.textContent = text;
    el.hidden = !text;
}

function hideCreateError() {
    const el = $('#createError');
    if (el) el.hidden = true;
}

const openCreateBtnEl = $('#openCreateBtn');
if (openCreateBtnEl) openCreateBtnEl.addEventListener('click', () => {
    hideCreateError();
    showView('create');
    setTimeout(() => { const gi = $('#gangNameInput'); if (gi) gi.focus(); }, 50);
});

$$('[data-back]').forEach((btn) => {
    btn.addEventListener('click', () => {
        showView('list');
        renderList();
    });
});

let createResetTimer = null;
function setCreateButtonBusy(busy) {
    const btn = $('#createBtn');
    if (!btn) return;
    btn.disabled = busy;
    btn.textContent = busy ? 'Creating...' : 'Create Gang';
    if (createResetTimer) clearTimeout(createResetTimer);
    createResetTimer = null;
    if (busy) {
        createResetTimer = setTimeout(() => {
            setCreateButtonBusy(false);
            showToast('No response from the server. Check the server console for P-gang errors.', 'error');
        }, 6000);
    }
}

const createBtnEl = $('#createBtn');
if (createBtnEl) createBtnEl.addEventListener('click', () => {
    const nameEl = $('#gangNameInput');
    const name = nameEl ? nameEl.value.trim() : '';

    if (name.length < 2) {
        showCreateError('Enter a gang name.');
        return;
    }

    hideCreateError();
    setCreateButtonBusy(true);
    nui('createGang', { name: name });
});

$$('.nav-item[data-view]').forEach((btn) => {
    btn.addEventListener('click', () => {
        const view = btn.dataset.view;

        if (view === 'list') {
            showView('list');
            renderList();
        } else if (view === 'create') {
            hideCreateError();
            showView('create');
            setTimeout(() => { const gi = $('#gangNameInput'); if (gi) gi.focus(); }, 50);
        } else if (view === 'config') {
            if (currentGang) {
                renderConfig();
                showView('config');
            } else {
                showToast('Select a gang from the list first.', 'info');
            }
        }
    });
});

const helpBtn = $('#helpBtn');
if (helpBtn) {
    helpBtn.addEventListener('click', () => {
        if (helpModal) helpModal.classList.remove('hidden');
    });
}

const helpCloseBtnEl = $('#helpCloseBtn');
if (helpCloseBtnEl) {
    helpCloseBtnEl.addEventListener('click', () => {
        if (helpModal) helpModal.classList.add('hidden');
    });
}

if (helpModal) {
    helpModal.addEventListener('click', (e) => {
        if (e.target === helpModal) helpModal.classList.add('hidden');
    });
}

$$('.nav-item[data-spot]').forEach((btn) => {
    btn.addEventListener('click', () => {
        if (!currentGang) {
            showToast('Select a gang from the list first.', 'info');
            return;
        }

        const key = btn.dataset.spot;
        renderConfig();
        showView('config');
        currentGang = findGang(currentGang.id);

        $$('.nav-item').forEach((b) => b.classList.remove('active'));
        btn.classList.add('active');

        const row = document.querySelector('.spot-row[data-key="' + key + '"]');
        if (row) {
            row.scrollIntoView({ behavior: 'smooth', block: 'center' });
            row.classList.remove('spot-flash');
            void row.offsetWidth;
            row.classList.add('spot-flash');
            setTimeout(() => row.classList.remove('spot-flash'), 1800);
        }
    });
});

const closeBtnEl = $('#closeBtn');
if (closeBtnEl) closeBtnEl.addEventListener('click', closePanel);

function closePanel() {
    if (app) app.classList.add('hidden');
    if (bossApp) bossApp.classList.add('hidden');
    if (helpModal) helpModal.classList.add('hidden');
    if (inGame) nui('close', {});
}

function openPanel(gangId) {
    if (!app) return;
    app.classList.remove('hidden');
    if (bossApp) bossApp.classList.add('hidden');
    if (helpModal) helpModal.classList.add('hidden');
    if (gangId) {
        pendingGangId = gangId;
        const gang = findGang(gangId);
        if (gang) {
            pendingGangId = null;
            openConfig(gang.id);
            return;
        }
    }
    if (!viewConfig.hidden && currentGang) return;
    showView('list');
    renderList();
}

$$('.spot-row').forEach((row) => {
    const key = row.dataset.key;
    const label = row.dataset.label;

    const setBtnEl = row.querySelector('.set-spot-btn');
    if (setBtnEl) setBtnEl.addEventListener('click', () => {
        if (!currentGang) return;
        nui('setSpot', {
            gangId: currentGang.id,
            key: key,
            label: label,
            gangName: currentGang.name
        });
    });

    const clearBtnEl = row.querySelector('.clear-spot-btn');
    if (clearBtnEl) clearBtnEl.addEventListener('click', () => {
        if (!currentGang) return;
        nui('clearSpot', { gangId: currentGang.id, key: key });
    });
});

function showPlacing(label, gangName) {
    const titleEl = $('#placingTitle');
    if (titleEl) titleEl.textContent = 'Setting "' + label + '"' + (gangName ? ' — ' + gangName : '');
    const subEl = $('#placingSub');
    if (subEl) subEl.textContent = 'Stand on the spot and press E to save it';
    if (placingBar) placingBar.classList.remove('hidden');
}

function hidePlacing() {
    if (placingBar) placingBar.classList.add('hidden');
}

window.addEventListener('message', (event) => {
    const data = event.data || {};

    switch (data.action) {
        case 'open':
            if (data.adminName) { const rn = $('#roleName'); if (rn) rn.textContent = data.adminName; }
            if (data.adminGroup) { const rs = $('#roleSub'); if (rs) rs.textContent = data.adminGroup; }
            openPanel(data.gangId);
            break;

        case 'close':
            if (app) app.classList.add('hidden');
            if (bossApp) bossApp.classList.add('hidden');
            break;

        case 'gangs': {
            gangs = Array.isArray(data.gangs) ? data.gangs : [];

            if (pendingGangId) {
                const target = findGang(pendingGangId);
                pendingGangId = null;
                if (target) {
                    openConfig(target.id);
                    break;
                }
            }

            if (currentGang && !viewConfig.hidden) {
                const refreshed = findGang(currentGang.id);
                if (refreshed) {
                    currentGang = refreshed;
                    renderConfig();
                } else {

                    showView('list');
                    renderList();
                }
                break;
            }

            renderList();
            break;
        }

        case 'gangCreated': {
            const gang = data.gang;
            if (!gang) break;
            if (!findGang(gang.id)) gangs.unshift(gang);
            setCreateButtonBusy(false);
            showToast('Gang "' + gang.name + '" created.', 'success');
            const gi = $('#gangNameInput');
            if (gi) gi.value = '';
            openConfig(gang.id);
            break;
        }

        case 'notify':

            setCreateButtonBusy(false);
            break;

        case 'bossData':
            if (data.data) {
                renderBoss(data.data);
                if (app) app.classList.add('hidden');
                if (bossApp) bossApp.classList.remove('hidden');
            }
            break;

        case 'bossOutfits':
            renderOutfits(data.data);
            break;

        case 'f5Open':
            renderF5Info({ target: data.target || 0 });
            if (f5App) f5App.classList.remove('hidden');
            break;

        case 'f5Info':
            renderF5Info(data.data || {});
            if (f5App) f5App.classList.remove('hidden');
            break;

        case 'f5Close':
            if (f5App) f5App.classList.add('hidden');
            break;

        case 'placing':
            showPlacing(data.label, data.gangName);
            break;

        case 'placingEnd':
            hidePlacing();
            break;
    }
});

let f5Target = 0;

function renderF5Info(data) {
    data = data || {};
    f5Target = data.target || 0;

    const gangEl = $('#f5GangName');
    if (gangEl && data.gangName) gangEl.textContent = data.gangName;

    const label = $('#f5TargetLabel');
    if (label) {
        if (data.notInGang) {
            label.textContent = 'No access';
        } else if (f5Target > 0) {
            label.textContent = data.targetName || ('Player ' + f5Target);
        } else {
            label.textContent = 'No target';
        }
    }

    const cuffBtn = $('#f5CuffBtn');
    if (cuffBtn) cuffBtn.textContent = data.cuffed ? 'Uncuff' : 'Handcuff';
    const escortBtn = $('#f5EscortBtn');
    if (escortBtn) escortBtn.textContent = data.escortedByMe ? 'Release Escort' : 'Escort';
    const blindBtn = $('#f5BlindBtn');
    if (blindBtn) blindBtn.textContent = data.blindfolded ? 'Remove Blindfold' : 'Blindfold';

    document.querySelectorAll('#f5App [data-f5]').forEach((btn) => {
        const act = btn.getAttribute('data-f5');
        const needsTarget = act !== 'handsup' && act !== 'refresh';
        btn.disabled = needsTarget && f5Target <= 0;
    });
}

if (f5App) {
    f5App.addEventListener('click', (e) => {
        if (e.target.closest('[data-f5-close]')) {
            nui('f5Close');
            return;
        }
        const btn = e.target.closest('[data-f5]');
        if (!btn || btn.disabled) return;
        const act = btn.getAttribute('data-f5');
        if (act === 'refresh') {
            nui('f5Refresh');
        } else {
            nui('f5Action', { action: act, target: f5Target });
        }
    });
}

document.addEventListener('keydown', (e) => {
    if (mockPlacing) {
        if (e.code === 'KeyE') {
            finishMockPlacing(true);
        } else if (e.code === 'Backspace' || e.code === 'Escape') {
            finishMockPlacing(false);
        }
        return;
    }

    if (e.key === 'Escape' && helpModal && !helpModal.classList.contains('hidden')) {
        helpModal.classList.add('hidden');
        return;
    }

    if (e.key === 'Escape' && f5App && !f5App.classList.contains('hidden')) {
        nui('f5Close');
        return;
    }

    if (e.key === 'Escape' && ((app && !app.classList.contains('hidden')) || (bossApp && !bossApp.classList.contains('hidden')))) {
        closePanel();
    }
});

function mockHandle(callback, data) {
    if (callback === 'close') {
        app.classList.add('hidden');
        return;
    }

    if (callback === 'createGang') {
        const gang = {
            id: gangs.reduce((m, g) => Math.max(m, Number(g.id) || 0), 0) + 1,
            name: data.name,
            bossName: 'No boss yet',
            bossId: null,
            online: true,
            spots: {},
            spotsCount: 0,
            ranks: [],
            createdAt: '2026-12-21 12:00:00'
        };
        gangs.unshift(gang);
        window.dispatchEvent(new MessageEvent('message', { data: { action: 'gangCreated', gang: gang } }));
        return;
    }

    if (callback === 'deleteGang') {
        gangs = gangs.filter((g) => Number(g.id) !== Number(data.id));
        showToast('Gang deleted.', 'success');
        showView('list');
        renderList();
        return;
    }

    if (callback === 'bossSaveOutfit') {
        showToast(data && data.rank ? ('Outfit saved for rank "' + data.rank + '" (preview only).') : 'Outfit saved for all ranks (preview only).', 'success');
        return;
    }

    if (callback === 'f5Close') {
        if (f5App) f5App.classList.add('hidden');
        return;
    }

    if (callback === 'f5Action' || callback === 'f5Refresh') {
        showToast('Criminal action sent (preview only).', 'success');
        return;
    }

    if (callback === 'bossDeposit' || callback === 'bossWithdraw' || callback === 'bossSetRank' || callback === 'bossFire' || callback === 'bossRankUp' || callback === 'bossRankDown' || callback === 'bossRespawnVehicle') {
        showToast('Boss action sent (preview only).', 'success');
        return;
    }

    if (callback === 'clearSpot') {
        const gang = findGang(data.gangId);
        if (gang && gang.spots) {
            delete gang.spots[data.key];
            gang.spotsCount = Object.keys(gang.spots).length;
            currentGang = gang;
            renderConfig();
        }
        showToast('Location removed.', 'info');
        return;
    }

    if (callback === 'showNotification') {
        showPreviewToast(data.text, data.type);
        return;
    }

    if (callback === 'addGangRank') {
        const gang = findGang(data.gangId);
        if (gang) {
            gang.ranks = ranksOf(gang);
            gang.ranks.push({ name: data.name, is_boss: false });
            currentGang = gang;
            renderConfig();
        }
        showToast('Rank "' + data.name + '" added.', 'success');
        return;
    }

    if (callback === 'removeGangRank') {
        const gang = findGang(data.gangId);
        if (gang) {
            gang.ranks = ranksOf(gang).filter((r) => String(r.name).toLowerCase() !== String(data.name).toLowerCase());
            currentGang = gang;
            renderConfig();
        }
        showToast('Rank removed.', 'success');
        return;
    }

    if (callback === 'setBossRank') {
        const gang = findGang(data.gangId);
        if (gang) {
            gang.ranks = ranksOf(gang).map((r) => ({
                name: r.name,
                is_boss: String(r.name).toLowerCase() === String(data.name).toLowerCase()
            }));
            currentGang = gang;
            renderConfig();
        }
        showToast('Boss rank updated.', 'success');
        return;
    }

    if (callback === 'setSpot') {
        mockPlacing = data;
        app.classList.add('hidden');
        showPlacing(data.label, data.gangName);
        showToast('Preview: press E to save, Backspace to cancel.', 'info');
        return;
    }
}

function finishMockPlacing(saved) {
    const data = mockPlacing;
    mockPlacing = null;
    hidePlacing();
    app.classList.remove('hidden');

    if (!data) return;

    const gang = findGang(data.gangId);
    if (saved && gang) {
        gang.spots = gang.spots || {};
        gang.spots[data.key] = {
            x: 214.35 + Math.random() * 8,
            y: -792.12 + Math.random() * 8,
            z: 30.5,
            h: 142
        };
        gang.spotsCount = Object.keys(gang.spots).length;
        showToast('"' + data.label + '" location saved.', 'success');
    } else {
        showToast('Location setting cancelled.', 'info');
    }

    if (gang) openConfig(gang.id);
    else renderList();
}

if (!inGame) {
    gangs = [
        {
            id: 3,
            name: 'Black Shadows',
            bossName: 'Ali Rezaei',
            bossId: 7,
            online: true,
            spots: {
                boss: { x: 214.3, y: -792.1, z: 30.5, h: 142 },
                garage: { x: 228.7, y: -781.4, z: 30.4, h: 88 }
            },
            spotsCount: 2,
            ranks: [
                { name: 'Boss', is_boss: true },
                { name: 'Capo', is_boss: false },
                { name: 'Member', is_boss: false }
            ],
            createdAt: '2026-12-10 21:14:00'
        },
        {
            id: 2,
            name: 'Iron Wolves',
            bossName: 'Reza Karimi',
            bossId: 19,
            online: false,
            spots: {
                boss: { x: -512.8, y: 298.6, z: 83.2, h: 12 },
                locker: { x: -508.1, y: 301.9, z: 83.2, h: 250 },
                stash: { x: -515.4, y: 295.0, z: 83.2, h: 60 },
                craft: { x: -519.9, y: 306.3, z: 83.2, h: 178 }
            },
            spotsCount: 4,
            ranks: [
                { name: 'Leader', is_boss: true },
                { name: 'Soldier', is_boss: false }
            ],
            createdAt: '2026-11-28 18:02:00'
        },
        {
            id: 1,
            name: 'Night Thieves',
            bossName: 'Mehdi Sadeghi',
            bossId: 31,
            online: false,
            spots: {},
            spotsCount: 0,
            ranks: [],
            createdAt: '2026-11-03 09:47:00'
        }
    ];

    openPanel(null);
    showToast('Browser preview mode — in FiveM use /gangs', 'info');
}
