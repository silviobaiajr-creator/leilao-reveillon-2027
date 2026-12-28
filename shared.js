/* =========================================================================
   Leilão da Família Baia — Réveillon 2027 (Utilitários compartilhados)
   Usado por index.html (Leiloeiro), tv.html (Telão) e entrar.html (Convidado)
   ========================================================================= */
(function () {
  const SUPABASE_URL = 'https://lkojrehlklcwfycrhgzq.supabase.co';
  const SUPABASE_PUBLISHABLE_KEY = 'sb_publishable_R6GZNPe3Akdpi9QR-yymzg_ooxZWgfV';
  const STORAGE_PLAYER_ID_KEY = 'leilao_2027_player_id';

  const DEFAULT_LOTS = [
    { id: 1, secretItem: 'Caixa de bombom ou panetone', type: 'good', clue: 'É o item mais disputado de qualquer festa. Se você abrir agora, todo mundo aqui vai virar seu melhor amigo.', revealed: false, status: 'pending', soldPrice: 0, winnerName: '' },
    { id: 2, secretItem: '1 rolo de papel higiênico numa caixa gigante', type: 'prank', clue: 'Absolutamente indispensável em qualquer casa. A gente só dá o devido valor na hora do aperto.', revealed: false, status: 'pending', soldPrice: 0, winnerName: '' },
    { id: 3, secretItem: 'Bebida especial gelada', type: 'good', clue: 'Vai muito bem gelado, solta a língua e garante que a conversa na mesa renda bem mais.', revealed: false, status: 'pending', soldPrice: 0, winnerName: '' },
    { id: 4, secretItem: 'Esponja de louça + detergente', type: 'prank', clue: 'Um kit completo de tratamento para as mãos, garantindo momentos de paz e reflexão logo após o almoço.', revealed: false, status: 'pending', soldPrice: 0, winnerName: '' },
    { id: 5, secretItem: 'Nota surpresa em dinheiro numa caixa grande', type: 'good', clue: 'Dizem que não traz felicidade, mas todo mundo aqui brigaria por isso. Já adianto: vale muito mais que a caixa!', revealed: false, status: 'pending', soldPrice: 0, winnerName: '' },
    { id: 6, secretItem: 'Uma cebola bonita num saquinho de presente', type: 'prank', clue: 'Um presente tão emocionante que é capaz de fazer até o mais durão da família derramar uma lágrima.', revealed: false, status: 'pending', soldPrice: 0, winnerName: '' },
    { id: 7, secretItem: 'Vale "Fugir da Louça" / 1º da fila do almoço', type: 'good', clue: 'Não pesa quase nada e não vende no mercado, mas amanhã na hora do almoço vai valer ouro puro!', revealed: false, status: 'pending', soldPrice: 0, winnerName: '' },
    { id: 8, secretItem: 'Kit café ou lanche caprichado', type: 'good', clue: 'Ideal para começar o primeiro dia de 2027 com o pé direito e com muito mais disposição.', revealed: false, status: 'pending', soldPrice: 0, winnerName: '' },
    { id: 9, secretItem: 'Pente ou pacote de pregadores de roupa', type: 'prank', clue: 'Serve para colocar ordem na bagunça e segurar firme o que não pode cair de jeito nenhum.', revealed: false, status: 'pending', soldPrice: 0, winnerName: '' },
    { id: 10, secretItem: 'Kit Grande Final (chocolate + petisco + mimo surpresa)', type: 'good', clue: 'A joia da coroa desta noite. Quem guardou fôlego e teve paciência até agora vai sair rindo à toa!', revealed: false, status: 'pending', soldPrice: 0, winnerName: '' }
  ];

  function escapeHtml(value) {
    return String(value ?? '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function formatBRL(v) {
    const num = Number(v || 0);
    const unit = Math.abs(num) === 1 ? 'Baia' : 'Baias';
    return `B$ ${num.toLocaleString('pt-BR')} ${unit}`;
  }

  function formatRpcError(err) {
    const msg = String(err?.message || err || '');
    if (msg.includes('SALA_NAO_ENCONTRADA')) return 'Sala não encontrada. Confira o código de 4 dígitos.';
    if (msg.includes('PIN_INVALIDO')) return 'PIN do leiloeiro incorreto!';
    if (msg.includes('PIN_FORMATO_INVALIDO')) return 'Informe exatamente 4 dígitos numéricos para o PIN (ou deixe em branco).';
    if (msg.includes('CONFIRMACAO_INVALIDA')) return 'Digite ZERAR para confirmar a limpeza total.';
    if (msg.includes('NOME_OBRIGATORIO')) return 'Digite um nome para continuar.';
    if (msg.includes('NOME_JA_EXISTE')) return 'Já existe outro participante com esse nome nesta sala.';
    if (msg.includes('LOTE_ENCERRADO')) return 'Este lote já foi encerrado!';
    if (msg.includes('LEILAO_NAO_INICIADO')) return '⏳ Aguarde o leiloeiro iniciar o leilão!';
    if (msg.includes('TEMPO_ESGOTADO')) return '⏱️ Tempo esgotado! Os lances estão travados aguardando o leiloeiro.';
    if (msg.includes('LOTE_JA_VENDIDO')) return 'Este lote já foi vendido.';
    if (msg.includes('SEM_LANCES')) return 'Nenhum lance registrado ainda.';
    if (msg.includes('LOTES_MINIMO_UM')) return 'A sala precisa ter pelo menos 1 lote.';
    if (msg.includes('CONSORCIO_INVALIDO')) return 'Escolha um sócio diferente para o consórcio.';
    if (msg.includes('PARTICIPANTE_NAO_ENCONTRADO')) return 'Participante não encontrado na sala.';
    if (msg.includes('PARTICIPANTE_BLOQUEADO')) return '🚫 Você está temporariamente bloqueado(a) pelo leiloeiro.';
    if (msg.includes('SOCIO_BLOQUEADO')) return '🚫 O sócio selecionado está bloqueado pelo leiloeiro.';
    if (msg.includes('PEDIDO_NAO_ENCONTRADO')) return 'Este pedido de entrada já foi atendido ou cancelado.';
    if (msg.includes('VALOR_INVALIDO')) return 'Informe um valor de lance válido.';
    if (msg.includes('LANCE_SUPERADO:')) {
      const cur = msg.split('LANCE_SUPERADO:')[1].trim().split(/\s/)[0];
      return `Opa! Alguém acabou de cobrir para ${formatBRL(cur)}.`;
    }
    if (msg.includes('SALDO_INSUFICIENTE:')) {
      const max = msg.split('SALDO_INSUFICIENTE:')[1].trim().split(/\s/)[0];
      return `Saldo insuficiente! Máximo disponível: ${formatBRL(max)}.`;
    }
    return msg || 'Erro ao comunicar com o servidor.';
  }

  function saveJson(key, obj) {
    try { localStorage.setItem(key, JSON.stringify(obj)); } catch { /* ignore */ }
  }

  function loadJson(key) {
    try {
      const raw = localStorage.getItem(key);
      return raw ? JSON.parse(raw) : null;
    } catch {
      return null;
    }
  }

  function clearKey(key) {
    try { localStorage.removeItem(key); } catch { /* ignore */ }
  }

  function clearAllLocalSessions(includePlayerId = false) {
    [
      'leilao_2027_session',
      'leilao_2027_host_session',
      'leilao_2027_tv_session',
      'leilao_2027_player_session'
    ].forEach(clearKey);
    if (includePlayerId) clearKey(STORAGE_PLAYER_ID_KEY);
  }

  const IDB_NAME = 'leilao_familia_baia_idb';
  const IDB_STORE = 'kv';

  function getCookie(name) {
    try {
      const m = document.cookie.match(new RegExp('(?:^|;\\s*)' + name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '=([^;]*)'));
      return m ? decodeURIComponent(m[1]) : null;
    } catch { return null; }
  }

  function setCookie(name, val) {
    try {
      document.cookie = `${name}=${encodeURIComponent(String(val))}; max-age=2592000; path=/; SameSite=Lax`;
    } catch { /* ignore */ }
  }

  function openIdb() {
    return new Promise((resolve) => {
      try {
        if (!window.indexedDB) { resolve(null); return; }
        const req = window.indexedDB.open(IDB_NAME, 1);
        req.onupgradeneeded = () => {
          try {
            if (!req.result.objectStoreNames.contains(IDB_STORE)) {
              req.result.createObjectStore(IDB_STORE);
            }
          } catch { /* ignore */ }
        };
        req.onsuccess = () => resolve(req.result);
        req.onerror = () => resolve(null);
        setTimeout(() => resolve(null), 500);
      } catch { resolve(null); }
    });
  }

  async function idbGet(key) {
    try {
      const db = await openIdb();
      if (!db) return null;
      return await new Promise((resolve) => {
        try {
          const tx = db.transaction(IDB_STORE, 'readonly');
          const r = tx.objectStore(IDB_STORE).get(key);
          r.onsuccess = () => resolve(r.result || null);
          r.onerror = () => resolve(null);
        } catch { resolve(null); }
      });
    } catch { return null; }
  }

  async function idbSet(key, val) {
    try {
      const db = await openIdb();
      if (!db) return;
      await new Promise((resolve) => {
        try {
          const tx = db.transaction(IDB_STORE, 'readwrite');
          tx.objectStore(IDB_STORE).put(String(val), key);
          tx.oncomplete = () => resolve();
          tx.onerror = () => resolve();
        } catch { resolve(); }
      });
    } catch { /* ignore */ }
  }

  async function readMultiKey(key) {
    try {
      const ls = localStorage.getItem(key);
      if (ls) return ls;
    } catch { /* ignore */ }
    const ck = getCookie(key);
    if (ck) return ck;
    return await idbGet(key);
  }

  async function writeMultiKey(key, val) {
    if (!val) return;
    const s = String(val);
    try { localStorage.setItem(key, s); } catch { /* ignore */ }
    setCookie(key, s);
    await idbSet(key, s);
  }

  function makeRandomPlayerId() {
    if (window.crypto && typeof window.crypto.randomUUID === 'function') {
      return 'p_' + window.crypto.randomUUID();
    }
    return 'p_' + Date.now() + '_' + Math.random().toString(36).slice(2, 10);
  }

  function getOrCreatePlayerId() {
    try {
      let id = localStorage.getItem(STORAGE_PLAYER_ID_KEY) || getCookie(STORAGE_PLAYER_ID_KEY);
      if (!id) {
        id = makeRandomPlayerId();
      }
      localStorage.setItem(STORAGE_PLAYER_ID_KEY, id);
      setCookie(STORAGE_PLAYER_ID_KEY, id);
      return id;
    } catch {
      return makeRandomPlayerId();
    }
  }

  function setPlayerId(id) {
    if (!id) return;
    const s = String(id);
    try { localStorage.setItem(STORAGE_PLAYER_ID_KEY, s); } catch { /* ignore */ }
    setCookie(STORAGE_PLAYER_ID_KEY, s);
    idbSet(STORAGE_PLAYER_ID_KEY, s);
  }

  async function resolveDevicePlayerId() {
    let id = await readMultiKey(STORAGE_PLAYER_ID_KEY);
    if (!id) id = makeRandomPlayerId();
    await writeMultiKey(STORAGE_PLAYER_ID_KEY, id);
    return id;
  }

  async function resolveRoomBoundPlayerId(roomCode) {
    const code = String(roomCode || '').trim();
    if (!/^\d{4}$/.test(code)) return null;
    return await readMultiKey(`leilao_2027_room_pid_${code}`);
  }

  async function persistDeviceIdentity(roomCode, playerId) {
    if (!playerId) return;
    await writeMultiKey(STORAGE_PLAYER_ID_KEY, playerId);
    const code = String(roomCode || '').trim();
    if (/^\d{4}$/.test(code)) {
      await writeMultiKey(`leilao_2027_room_pid_${code}`, playerId);
    }
  }

  function createSupabaseClient() {
    if (!window.supabase || typeof window.supabase.createClient !== 'function') {
      return null;
    }
    return window.supabase.createClient(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, {
      auth: { persistSession: false, autoRefreshToken: false }
    });
  }

  function parseJsonVal(val, fallback) {
    if (val === null || val === undefined) return fallback;
    if (typeof val === 'string') {
      try { return JSON.parse(val); } catch { return fallback; }
    }
    return val;
  }

  function parseBoolVal(val) {
    return val === true || val === 't' || val === 'true' || val === 1 || val === '1';
  }

  function mapRoomRow(row) {
    if (!row) return null;
    const recentBids = parseJsonVal(row.recent_bids, []);
    const lots = parseJsonVal(row.lots, []);
    const players = parseJsonVal(row.players, {});
    const pendingObj = parseJsonVal(row.pending_join_requests, {});
    return {
      roomCode: String(row.room_code || ''),
      updatedAt: String(row.updated_at || ''),
      startingBalance: Number(row.starting_balance ?? 100),
      currentLotIndex: Number(row.current_lot_index ?? 0),
      biddingOpen: parseBoolVal(row.bidding_open),
      currentBid: Number(row.current_bid ?? 0),
      leaderId: row.leader_id || null,
      leaderName: row.leader_name || '',
      leaderType: row.leader_type || null,
      leaderCoId: row.leader_co_id || null,
      leaderCoName: row.leader_co_name || '',
      previousBidState: parseJsonVal(row.previous_bid_state, null),
      recentBids: Array.isArray(recentBids) ? recentBids : [],
      timerDuration: Number(row.timer_duration ?? 30),
      timerEndAt: row.timer_end_at != null && row.timer_end_at !== '' ? Number(row.timer_end_at) : null,
      timerPausedRemaining: row.timer_paused_remaining != null && row.timer_paused_remaining !== '' ? Number(row.timer_paused_remaining) : null,
      antiSniping: parseBoolVal(row.anti_sniping),
      auctionStarted: row.auction_started === undefined || row.auction_started === null ? true : parseBoolVal(row.auction_started),
      startCountdownSeconds: Number(row.start_countdown_seconds ?? 30),
      startCountdownEndAt: row.start_countdown_end_at != null && row.start_countdown_end_at !== '' ? Number(row.start_countdown_end_at) : null,
      lots: Array.isArray(lots) ? lots : [],
      players: players && typeof players === 'object' && !Array.isArray(players) ? players : {},
      entriesLocked: parseBoolVal(row.entries_locked),
      pendingJoinRequests: pendingObj && typeof pendingObj === 'object' && !Array.isArray(pendingObj) ? pendingObj : {}
    };
  }

  function parseUpdatedAtMs(str) {
    if (!str) return 0;
    const ms = Date.parse(String(str).trim().replace(' ', 'T'));
    return Number.isFinite(ms) ? ms : 0;
  }

  function getRoomSignature(r) {
    if (!r) return '';
    const lotsPart = (r.lots || []).map(l => `${l.id}:${l.status}:${l.revealed ? 1 : 0}:${l.soldPrice}:${l.winnerName}:${l.type}:${l.secretItem}:${l.clue}`).join('~');
    const bidsPart = (r.recentBids || []).map(b => `${b.amount}:${b.bidderName}:${b.at || ''}`).join('~');
    const pKeys = Object.keys(r.players || {}).sort();
    const playersPart = pKeys.map(k => {
      const p = r.players[k] || {};
      return `${k}:${p.name}:${p.avatar}:${p.balance}:${p.wins}:${p.blocked ? 1 : 0}`;
    }).join('~');
    const reqKeys = Object.keys(r.pendingJoinRequests || {}).sort();
    const pendingPart = reqKeys.map(k => {
      const q = r.pendingJoinRequests[k] || {};
      return `${k}:${q.name}:${q.avatar}:${q.requestedAt || ''}`;
    }).join('~');
    return [
      r.roomCode,
      r.startingBalance,
      r.currentLotIndex,
      r.biddingOpen ? 1 : 0,
      r.currentBid,
      r.leaderId || '',
      r.leaderName || '',
      r.leaderCoId || '',
      r.leaderCoName || '',
      r.timerDuration,
      r.timerEndAt ?? '',
      r.timerPausedRemaining ?? '',
      r.antiSniping ? 1 : 0,
      r.auctionStarted ? 1 : 0,
      r.startCountdownSeconds ?? 30,
      r.startCountdownEndAt ?? '',
      r.entriesLocked ? 1 : 0,
      bidsPart,
      lotsPart,
      playersPart,
      pendingPart
    ].join('|');
  }

  function shouldApplySnapshot(prevRoom, nextRoom) {
    if (!nextRoom) return false;
    if (!prevRoom) return true;
    const prevMs = parseUpdatedAtMs(prevRoom.updatedAt);
    const nextMs = parseUpdatedAtMs(nextRoom.updatedAt);
    if (prevMs > 0 && nextMs > 0 && nextMs < prevMs) return false;
    return getRoomSignature(prevRoom) !== getRoomSignature(nextRoom);
  }

  function subscribeRoomSync(sb, code, handlers = {}) {
    const channel = sb.channel(`leilao-sync-${code}`, {
      config: { broadcast: { self: false, ack: false } }
    });
    channel._isJoined = false;

    channel
      .on('broadcast', { event: 'room_sync' }, (msg) => {
        const p = msg?.payload;
        if (!p) return;
        if (p.deleted) {
          if (typeof handlers.onDelete === 'function') handlers.onDelete();
          return;
        }
        if (p.room && typeof handlers.onRoom === 'function') {
          handlers.onRoom(p.room, p.server_now_ms ?? null);
        }
      })
      .on('postgres_changes', {
        event: 'UPDATE',
        schema: 'public',
        table: 'leilao_rooms',
        filter: `room_code=eq.${code}`
      }, (payload) => {
        if (payload?.new && typeof handlers.onRoom === 'function') {
          handlers.onRoom(payload.new, null);
        }
      })
      .on('postgres_changes', {
        event: 'DELETE',
        schema: 'public',
        table: 'leilao_rooms',
        filter: `room_code=eq.${code}`
      }, () => {
        if (typeof handlers.onDelete === 'function') handlers.onDelete();
      })
      .subscribe((status) => {
        if (status === 'SUBSCRIBED') {
          channel._isJoined = true;
          if (typeof handlers.onStatus === 'function') handlers.onStatus(true);
        } else if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT' || status === 'CLOSED') {
          channel._isJoined = false;
          if (typeof handlers.onStatus === 'function') handlers.onStatus(false);
        }
      });

    return channel;
  }

  function broadcastRoomSync(channel, payload) {
    if (!channel || !channel._isJoined) return;
    try {
      const p = channel.send({
        type: 'broadcast',
        event: 'room_sync',
        payload
      });
      if (p && typeof p.catch === 'function') p.catch(() => {});
    } catch { /* ignore */ }
  }

  function isAuctionLive(roomData, serverOffsetMs = 0) {
    if (!roomData) return false;
    if (roomData.auctionStarted) return true;
    if (roomData.startCountdownEndAt != null) {
      return (Date.now() + serverOffsetMs) >= roomData.startCountdownEndAt;
    }
    return false;
  }

  function getStartCountdownMs(roomData, serverOffsetMs = 0) {
    if (!roomData || roomData.auctionStarted || roomData.startCountdownEndAt == null) return 0;
    return Math.max(0, roomData.startCountdownEndAt - (Date.now() + serverOffsetMs));
  }

  function isTimerExpired(roomData, serverOffsetMs = 0) {
    if (!roomData || !roomData.timerEndAt) return false;
    return (Date.now() + serverOffsetMs) >= roomData.timerEndAt;
  }

  function getRemainingMs(roomData, serverOffsetMs = 0) {
    if (!roomData) return 30000;
    if (roomData.timerEndAt) {
      return Math.max(0, roomData.timerEndAt - (Date.now() + serverOffsetMs));
    }
    return roomData.timerPausedRemaining ?? ((roomData.timerDuration || 30) * 1000);
  }

  function formatTimer(ms) {
    const sec = Math.ceil(Math.max(0, ms) / 1000);
    const m = String(Math.floor(sec / 60)).padStart(2, '0');
    const s = String(sec % 60).padStart(2, '0');
    return { text: `${m}:${s}`, sec };
  }

  function getBaseUrl() {
    const url = new URL(window.location.href);
    url.search = '';
    url.hash = '';
    if (!url.pathname.endsWith('/')) {
      url.pathname = url.pathname.replace(/[^/]+$/, '');
    }
    return url;
  }

  function getPageUrl(filename, params = {}) {
    const url = getBaseUrl();
    url.pathname = url.pathname + filename;
    Object.entries(params).forEach(([k, v]) => {
      if (v != null && String(v) !== '') url.searchParams.set(k, String(v));
    });
    return url.toString();
  }

  function getWhatsAppInviteUrl(roomCode) {
    const link = getPageUrl('entrar.html', { sala: roomCode });
    const msg = `🥂 *Leilão da Família Baia — Réveillon 2027!*\n\nEntre pelo seu celular e dê seus lances em *Baias (B$)* ao vivo:\n${link}\n\nCódigo da sala: *${roomCode}*`;
    return `https://wa.me/?text=${encodeURIComponent(msg)}`;
  }

  function showToast(msg, type = 'info') {
    let wrap = document.getElementById('toast-wrap');
    if (!wrap) {
      wrap = document.createElement('div');
      wrap.id = 'toast-wrap';
      document.body.appendChild(wrap);
    }
    const el = document.createElement('div');
    el.className = `toast ${type}`;
    el.textContent = msg;
    wrap.appendChild(el);
    setTimeout(() => {
      el.style.opacity = '0';
      el.style.transition = 'opacity 0.25s ease';
      setTimeout(() => el.remove(), 260);
    }, 2800);
  }

  async function copyText(text, okMsg) {
    try {
      if (navigator.clipboard && window.isSecureContext) {
        await navigator.clipboard.writeText(text);
      } else {
        throw new Error('Clipboard indisponível');
      }
      showToast(okMsg, 'success');
    } catch {
      const ta = document.createElement('textarea');
      ta.value = text;
      ta.style.position = 'fixed';
      ta.style.opacity = '0';
      document.body.appendChild(ta);
      ta.focus();
      ta.select();
      try {
        document.execCommand('copy');
        showToast(okMsg, 'success');
      } catch {
        showToast('Copie manualmente: ' + text, 'warn');
      }
      ta.remove();
    }
  }

  function renderQrInto(containerId, url, size = 188, fallbackCode = '') {
    const container = document.getElementById(containerId);
    if (!container) return;
    container.innerHTML = '';
    if (typeof window.QRCode !== 'undefined') {
      new window.QRCode(container, { text: url, width: size, height: size, colorDark: '#070B19', colorLight: '#FFFFFF' });
    } else {
      container.innerHTML = `<div style="color:#070B19; font-weight:900; padding:16px;">Código: ${escapeHtml(fallbackCode)}</div>`;
    }
  }

  // Wake Lock API
  let wakeSentinel = null;
  const WakeLockHelper = {
    async acquire() {
      if (!('wakeLock' in navigator) || wakeSentinel) return;
      try {
        wakeSentinel = await navigator.wakeLock.request('screen');
        wakeSentinel.addEventListener('release', () => { wakeSentinel = null; });
      } catch { /* ignore */ }
    },
    async release() {
      if (!wakeSentinel) return;
      try { await wakeSentinel.release(); } catch { /* ignore */ }
      wakeSentinel = null;
    }
  };

  // Web Audio API (efeitos sonoros sem arquivos externos)
  let audioCtx = null;
  const SoundFX = {
    enabled: false,
    ensureContext() {
      if (!audioCtx) {
        const Ctx = window.AudioContext || window.webkitAudioContext;
        if (Ctx) audioCtx = new Ctx();
      }
      if (audioCtx && audioCtx.state === 'suspended') {
        audioCtx.resume().catch(() => {});
      }
      return audioCtx;
    },
    isRunning() {
      return Boolean(audioCtx && audioCtx.state === 'running');
    },
    playBid() {
      if (!this.enabled) return;
      const ctx = this.ensureContext();
      if (!ctx || ctx.state !== 'running') return;
      const now = ctx.currentTime;
      [660, 990].forEach((freq, i) => {
        const osc = ctx.createOscillator();
        const gain = ctx.createGain();
        osc.type = 'sine';
        osc.frequency.setValueAtTime(freq, now + i * 0.055);
        gain.gain.setValueAtTime(0.18, now + i * 0.055);
        gain.gain.exponentialRampToValueAtTime(0.001, now + i * 0.055 + 0.14);
        osc.connect(gain); gain.connect(ctx.destination);
        osc.start(now + i * 0.055); osc.stop(now + i * 0.055 + 0.15);
      });
    },
    playTick() {
      if (!this.enabled) return;
      const ctx = this.ensureContext();
      if (!ctx || ctx.state !== 'running') return;
      const t = ctx.currentTime;
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.type = 'sine';
      osc.frequency.setValueAtTime(1046, t);
      gain.gain.setValueAtTime(0.16, t);
      gain.gain.exponentialRampToValueAtTime(0.001, t + 0.07);
      osc.connect(gain); gain.connect(ctx.destination);
      osc.start(t); osc.stop(t + 0.08);
    },
    playGavel() {
      if (!this.enabled) return;
      const ctx = this.ensureContext();
      if (!ctx || ctx.state !== 'running') return;
      for (let i = 0; i < 2; i++) {
        const t = ctx.currentTime + i * 0.18;
        const osc = ctx.createOscillator();
        const gain = ctx.createGain();
        osc.type = 'triangle';
        osc.frequency.setValueAtTime(220, t);
        osc.frequency.exponentialRampToValueAtTime(50, t + 0.12);
        gain.gain.setValueAtTime(0.85, t);
        gain.gain.exponentialRampToValueAtTime(0.001, t + 0.16);
        osc.connect(gain); gain.connect(ctx.destination);
        osc.start(t); osc.stop(t + 0.17);
      }
    },
    playFanfare() {
      if (!this.enabled) return;
      const ctx = this.ensureContext();
      if (!ctx || ctx.state !== 'running') return;
      [523.25, 659.25, 783.99, 1046.5].forEach((f, idx) => {
        const t = ctx.currentTime + idx * 0.1;
        const osc = ctx.createOscillator();
        const gain = ctx.createGain();
        osc.type = 'triangle';
        osc.frequency.setValueAtTime(f, t);
        gain.gain.setValueAtTime(0.24, t);
        gain.gain.exponentialRampToValueAtTime(0.001, t + (idx === 3 ? 0.5 : 0.15));
        osc.connect(gain); gain.connect(ctx.destination);
        osc.start(t); osc.stop(t + (idx === 3 ? 0.52 : 0.17));
      });
    },
    playWompWomp() {
      if (!this.enabled) return;
      const ctx = this.ensureContext();
      if (!ctx || ctx.state !== 'running') return;
      const notes = [
        { f: 392.0, d: 0.24 },
        { f: 369.99, d: 0.24 },
        { f: 349.23, d: 0.24 },
        { f: 329.63, d: 0.62, slide: 277.18 }
      ];
      let offset = 0;
      notes.forEach((n) => {
        const t = ctx.currentTime + offset;
        const osc = ctx.createOscillator();
        const filter = ctx.createBiquadFilter();
        const gain = ctx.createGain();
        osc.type = 'sawtooth';
        filter.type = 'lowpass';
        filter.frequency.setValueAtTime(880, t);
        osc.frequency.setValueAtTime(n.f, t);
        if (n.slide) osc.frequency.linearRampToValueAtTime(n.slide, t + n.d);
        gain.gain.setValueAtTime(0.18, t);
        gain.gain.exponentialRampToValueAtTime(0.001, t + n.d);
        osc.connect(filter); filter.connect(gain); gain.connect(ctx.destination);
        osc.start(t); osc.stop(t + n.d + 0.02);
        offset += n.d * 0.92;
      });
    }
  };

  // Confetes em Canvas
  let cCanvas = null;
  let cCtx = null;
  let particles = [];
  let animId = null;

  function resizeConfetti() {
    if (!cCanvas) return;
    cCanvas.width = Math.min(window.innerWidth || 1280, 1280);
    cCanvas.height = Math.min(window.innerHeight || 720, 720);
  }

  function animateConfetti() {
    if (!cCtx || !cCanvas) return;
    cCtx.clearRect(0, 0, cCanvas.width, cCanvas.height);
    particles.forEach(p => {
      p.x += p.vx; p.y += p.vy; p.vy += 0.32; p.vx *= 0.99; p.rot += p.vRot; p.life -= 0.013;
      cCtx.save();
      cCtx.translate(p.x, p.y);
      cCtx.rotate((p.rot * Math.PI) / 180);
      cCtx.globalAlpha = Math.max(0, p.life);
      cCtx.fillStyle = p.color;
      cCtx.fillRect(-p.size / 2, -p.size / 4, p.size, p.size / 2);
      cCtx.restore();
    });
    particles = particles.filter(p => p.life > 0 && p.y < cCanvas.height + 40);
    if (particles.length > 0) {
      animId = requestAnimationFrame(animateConfetti);
    } else {
      animId = null;
      cCtx.clearRect(0, 0, cCanvas.width, cCanvas.height);
      cCanvas.style.display = 'none';
    }
  }

  const Confetti = {
    init(canvasId = 'confetti-canvas') {
      cCanvas = document.getElementById(canvasId);
      if (!cCanvas) return;
      cCanvas.style.display = 'none';
      cCtx = cCanvas.getContext('2d');
      window.addEventListener('resize', resizeConfetti);
      resizeConfetti();
    },
    launch(count = 80) {
      if (!cCanvas || !cCtx) return;
      resizeConfetti();
      cCanvas.style.display = 'block';
      const colors = ['#FEF08A', '#F5C542', '#10B981', '#FFFFFF', '#06B6D4', '#FB7185'];
      for (let i = 0; i < count; i++) {
        particles.push({
          x: cCanvas.width * (0.15 + Math.random() * 0.7),
          y: cCanvas.height * 0.35 + (Math.random() * 40 - 20),
          vx: (Math.random() - 0.5) * 12,
          vy: -Math.random() * 12 - 3,
          size: Math.random() * 7 + 4,
          color: colors[Math.floor(Math.random() * colors.length)],
          rot: Math.random() * 360,
          vRot: (Math.random() - 0.5) * 12,
          life: 1
        });
      }
      if (!animId) animateConfetti();
    }
  };

  window.LeilaoShared = {
    SUPABASE_URL,
    SUPABASE_PUBLISHABLE_KEY,
    DEFAULT_LOTS,
    escapeHtml,
    formatBRL,
    formatRpcError,
    saveJson,
    loadJson,
    clearKey,
    clearAllLocalSessions,
    getOrCreatePlayerId,
    setPlayerId,
    resolveDevicePlayerId,
    resolveRoomBoundPlayerId,
    persistDeviceIdentity,
    createSupabaseClient,
    mapRoomRow,
    getRoomSignature,
    shouldApplySnapshot,
    subscribeRoomSync,
    broadcastRoomSync,
    isAuctionLive,
    getStartCountdownMs,
    isTimerExpired,
    getRemainingMs,
    formatTimer,
    getPageUrl,
    getWhatsAppInviteUrl,
    showToast,
    copyText,
    renderQrInto,
    WakeLockHelper,
    SoundFX,
    Confetti
  };
})();
