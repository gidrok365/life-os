// LIFE OS — серверная часть финансов. Без внешних зависимостей (Node ≥ 20).
// Ключи банков и бирж хранятся только здесь, зашифрованными (AES-256-GCM, ключ — LIFEOS_MASTER_KEY из env).
// Клиенту ключи никогда не возвращаются и в логи не пишутся. Торговые и платёжные методы не вызываются вообще:
// разрешённые команды перечислены явно (ALLOW_*).
'use strict';
const http = require('node:http');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const DATA = process.env.LIFEOS_DATA || '/data';
const PORT = Number(process.env.PORT || 8787);
const TOKEN = process.env.LIFEOS_API_TOKEN || '';
const MASTER = process.env.LIFEOS_MASTER_KEY ? crypto.createHash('sha256').update(process.env.LIFEOS_MASTER_KEY).digest() : null;
const VERSION = '1';
const DAY = 864e5;

// ---------------- хранилище (JSON, атомарная запись) ----------------
const STORE_F = path.join(DATA, 'store.json'), SECRET_F = path.join(DATA, 'secrets.enc');
const EMPTY = () => ({ accounts: {}, ops: {}, overrides: {}, rules: [], planned: [], status: {}, invest: {}, rates: null, settings: { base: 'PLN', sections: { binance: { spot: true, funding: false, earn: false } } } });
let db = EMPTY();
// счёт ФОП в monobank — деньги бизнеса, пока вы сами не выбрали иначе
const autoKind = a => a.kindSet ? a.kind : a.type === 'fop' ? 'business' : (a.kind || 'personal');
function load() {
  try { db = Object.assign(EMPTY(), JSON.parse(fs.readFileSync(STORE_F, 'utf8'))); } catch (e) { if (e.code !== 'ENOENT') console.error('store read failed'); }
  Object.values(db.accounts).forEach(a => { a.kind = autoKind(a); });
  db.settings.fop = Object.assign({ taxRate: null, group: null }, db.settings.fop);
}
let saveT = null;
function save() { clearTimeout(saveT); saveT = setTimeout(saveNow, 200); }
function saveNow() { const tmp = STORE_F + '.tmp'; fs.writeFileSync(tmp, JSON.stringify(db)); fs.renameSync(tmp, STORE_F); }
function readSecrets() {
  if (!MASTER) return {};
  try { const b = fs.readFileSync(SECRET_F); const iv = b.subarray(0, 12), tag = b.subarray(12, 28), ct = b.subarray(28);
    const d = crypto.createDecipheriv('aes-256-gcm', MASTER, iv); d.setAuthTag(tag); return JSON.parse(Buffer.concat([d.update(ct), d.final()]).toString('utf8'));
  } catch (e) { if (e.code !== 'ENOENT') console.error('secrets read failed'); return {}; }
}
function writeSecrets(s) {
  const iv = crypto.randomBytes(12), c = crypto.createCipheriv('aes-256-gcm', MASTER, iv);
  const ct = Buffer.concat([c.update(JSON.stringify(s), 'utf8'), c.final()]);
  const tmp = SECRET_F + '.tmp'; fs.writeFileSync(tmp, Buffer.concat([iv, c.getAuthTag(), ct]), { mode: 0o600 }); fs.renameSync(tmp, SECRET_F);
}
// любые значения секретов вырезаются из текста ошибок
function clean(msg) { let m = String(msg || 'ошибка'); const s = readSecrets(); Object.values(s).forEach(o => Object.values(o || {}).forEach(v => { if (typeof v === 'string' && v.length >= 6) m = m.split(v).join('***'); })); return m.replace(/signature=[0-9a-f]+/gi, 'signature=***').slice(0, 300); }
function setStatus(src, patch) { db.status[src] = Object.assign({}, db.status[src], patch); save(); }

// ---------------- общие помощники ----------------
const ISO = { 980: 'UAH', 985: 'PLN', 978: 'EUR', 840: 'USD', 826: 'GBP', 203: 'CZK', 756: 'CHF', 348: 'HUF', 946: 'RON', 975: 'BGN', 933: 'BYN', 643: 'RUB' };
const cur = n => ISO[n] || String(n);
const ymd = ms => new Date(ms).toISOString().slice(0, 10);
const sleep = ms => new Promise(r => setTimeout(r, ms));
const hash = s => crypto.createHash('sha256').update(s).digest('hex').slice(0, 24);
async function getJSON(url, opt = {}) {
  const r = await fetch(url, Object.assign({ signal: AbortSignal.timeout(30000) }, opt));
  const t = await r.text(); let j = null; try { j = JSON.parse(t); } catch (e) {}
  if (!r.ok) { const e = new Error((j && (j.errorDescription || j.msg || j.error || j.message)) || ('HTTP ' + r.status)); e.status = r.status; throw e; }
  return j;
}
function putOps(list) { let added = 0, dup = 0; list.forEach(o => { if (db.ops[o.id]) { const old = db.ops[o.id]; if (old.hold && !o.hold) db.ops[o.id] = Object.assign(o, { importedAt: old.importedAt }); dup++; } else { db.ops[o.id] = o; added++; } }); save(); return { added, dup }; }

// ---------------- курсы валют (публичный API monobank, кэш 1 ч) ----------------
async function rates() {
  if (db.rates && Date.now() - db.rates.at < 3600e3) return db.rates;
  try {
    const j = await getJSON('https://api.monobank.ua/bank/currency'), toUAH = { UAH: 1 }, date = {};
    j.filter(x => x.currencyCodeB === 980).forEach(x => { const c = cur(x.currencyCodeA), v = x.rateCross || ((x.rateBuy && x.rateSell) ? (x.rateBuy + x.rateSell) / 2 : null); if (v) { toUAH[c] = v; date[c] = x.date * 1000; } });
    db.rates = { at: Date.now(), source: 'monobank, публичные курсы', toUAH, date }; save();
  } catch (e) { if (!db.rates) db.rates = { at: 0, source: 'нет данных', toUAH: { UAH: 1 }, date: {}, error: clean(e.message) }; }
  return db.rates;
}

// ---------------- monobank (личный токен; лимит 1 запрос в 60 с) ----------------
let monoLast = 0;
async function monoCall(token, p) { const w = monoLast + 61000 - Date.now(); if (w > 0) await sleep(w); monoLast = Date.now(); return getJSON('https://api.monobank.ua' + p, { headers: { 'X-Token': token } }); }
function monoAccounts(info) {
  const out = {};
  (info.accounts || []).forEach(a => { out['mono:' + a.id] = { id: 'mono:' + a.id, src: 'monobank', ext: a.id, name: 'monobank ' + (a.type || '') + ' ' + (a.maskedPan && a.maskedPan[0] ? a.maskedPan[0].slice(-4) : cur(a.currencyCode)), currency: cur(a.currencyCode), balance: (a.balance - (a.creditLimit || 0)) / 100, creditLimit: (a.creditLimit || 0) / 100, iban: a.iban || '', type: a.type || '', at: Date.now() }; });
  (info.jars || []).forEach(a => { out['monojar:' + a.id] = { id: 'monojar:' + a.id, src: 'monobank', ext: a.id, jar: true, name: 'Банка «' + (a.title || '') + '»', currency: cur(a.currencyCode), balance: a.balance / 100, creditLimit: 0, iban: '', type: 'jar', at: Date.now() }; });
  return out;
}
const monoOp = (a, x) => ({ id: 'mono:' + x.id, src: 'monobank', acc: a.id, time: x.time * 1000, date: ymd(x.time * 1000), amount: x.amount / 100, currency: a.currency, origAmount: x.operationAmount / 100, origCurrency: cur(x.currencyCode), desc: x.description || '', counterparty: x.counterName || '', counterIban: x.counterIban || '', mcc: x.mcc || null, comment: x.comment || '', hold: !!x.hold, fee: (x.commissionRate || 0) / 100, importedAt: Date.now() });
let monoRun = null;
async function syncMono(opt = {}) {
  if (monoRun) return monoRun;
  monoRun = (async () => {
    const S = readSecrets().monobank; if (!S || !S.token) throw new Error('токен не задан');
    setStatus('monobank', { running: true, error: null, progress: 'счета' });
    try {
      const info = await monoCall(S.token, '/personal/client-info'), accs = monoAccounts(info);
      Object.values(accs).forEach(a => { const old = db.accounts[a.id] || {}; db.accounts[a.id] = Object.assign({ kind: 'personal' }, old, a, { kind: autoKind(Object.assign({}, old, a)) }); });
      save();
      const st = db.status.monobank || {}, cursor = Object.assign({}, st.cursor), now = Math.floor(Date.now() / 1000), days = opt.days || 90;
      let added = 0, dup = 0, n = 0; const list = Object.values(accs);
      for (const a of list) {
        let from = Math.max(now - days * 86400, (cursor[a.id] || 0) - 3 * 86400);
        while (from < now) {
          let to = Math.min(now, from + 31 * 86400);
          for (;;) { // постранично: больше 500 операций за окно
            setStatus('monobank', { progress: `${a.name}: ${ymd(from * 1000)}…${ymd(to * 1000)} (${++n})` });
            const items = await monoCall(S.token, `/personal/statement/${a.ext}/${from}/${to}`);
            const r = putOps(items.map(x => monoOp(a, x))); added += r.added; dup += r.dup;
            if (items.length < 500) break; to = Math.min(...items.map(x => x.time)) - 1;
          }
          from = Math.min(now, from + 31 * 86400);
        }
        cursor[a.id] = now; setStatus('monobank', { cursor });
      }
      setStatus('monobank', { running: false, progress: null, lastSync: Date.now(), lastResult: { added, dup, accounts: list.length }, error: null });
    } catch (e) { setStatus('monobank', { running: false, progress: null, error: clean(e.message), errorAt: Date.now() }); throw e; }
    finally { monoRun = null; }
  })();
  return monoRun;
}

// ---------------- Binance (только чтение) ----------------
const ALLOW_BINANCE = new Set(['/sapi/v1/account/apiRestrictions', '/api/v3/account', '/api/v3/myTrades', '/sapi/v1/simple-earn/flexible/position', '/sapi/v1/simple-earn/locked/position', '/sapi/v1/asset/get-funding-asset']);
async function bnc(S, p, q = {}, method = 'GET') {
  if (!ALLOW_BINANCE.has(p)) throw new Error('метод не разрешён');
  const qs = new URLSearchParams(Object.assign({}, q, { recvWindow: 10000, timestamp: Date.now() })).toString();
  const sig = crypto.createHmac('sha256', S.apiSecret).update(qs).digest('hex');
  return getJSON('https://api.binance.com' + p + '?' + qs + '&signature=' + sig, { method, headers: { 'X-MBX-APIKEY': S.apiKey } });
}
const DANGER = ['enableWithdrawals', 'enableInternalTransfer', 'permitsUniversalTransfer', 'enableSpotAndMarginTrading', 'enableMargin', 'enableFutures', 'enableVanillaOptions', 'enablePortfolioMarginTrading', 'enableFixApiTrade'];
async function binanceCheck(S) {
  const r = await bnc(S, '/sapi/v1/account/apiRestrictions');
  const bad = DANGER.filter(k => r[k] === true);
  if (!r.enableReading) throw new Error('у ключа нет права на чтение');
  if (bad.length) throw new Error('ключ имеет лишние права: ' + bad.join(', ') + '. Создайте ключ только с «Enable Reading».');
  return r;
}
const STABLE = new Set(['USDT', 'USDC', 'FDUSD', 'TUSD', 'DAI', 'BUSD', 'USDP']);
async function syncBinance() {
  const S = readSecrets().binance; if (!S) throw new Error('ключ не задан');
  setStatus('binance', { running: true, error: null });
  try {
    await binanceCheck(S);
    const sec = db.settings.sections.binance, hold = {}, sections = {}, add = (asset, qty, where) => { if (!(qty > 0)) return; const a = asset.startsWith('LD') && asset.length > 3 && where === 'spot' ? null : asset; if (!a) return; (hold[a] = hold[a] || { qty: 0, where: {} }).qty += qty; hold[a].where[where] = (hold[a].where[where] || 0) + qty; };
    try { const acc = await bnc(S, '/api/v3/account', { omitZeroBalances: true }); acc.balances.forEach(b => add(b.asset, Number(b.free) + Number(b.locked), 'spot')); sections.spot = { ok: true }; } catch (e) { sections.spot = { ok: false, error: clean(e.message) }; }
    if (sec.earn) {
      try { const f = await bnc(S, '/sapi/v1/simple-earn/flexible/position', { size: 100 }); (f.rows || []).forEach(x => add(x.asset, Number(x.totalAmount), 'earn')); const l = await bnc(S, '/sapi/v1/simple-earn/locked/position', { size: 100 }); (l.rows || []).forEach(x => add(x.asset, Number(x.amount), 'earn')); sections.earn = { ok: true }; } catch (e) { sections.earn = { ok: false, error: clean(e.message) }; }
    } else sections.earn = { ok: null, note: 'выключено вами' };
    if (sec.funding) { try { const f = await bnc(S, '/sapi/v1/asset/get-funding-asset', {}, 'POST'); f.forEach(x => add(x.asset, Number(x.free) + Number(x.locked) + Number(x.freeze || 0), 'funding')); sections.funding = { ok: true }; } catch (e) { sections.funding = { ok: false, error: clean(e.message) }; } }
    else sections.funding = { ok: null, note: 'выключено вами' };
    const px = {}; (await getJSON('https://api.binance.com/api/v3/ticker/price')).forEach(x => px[x.symbol] = Number(x.price));
    const priceUSDT = a => a === 'USDT' ? 1 : px[a + 'USDT'] ?? (px[a + 'BTC'] && px.BTCUSDT ? px[a + 'BTC'] * px.BTCUSDT : (STABLE.has(a) ? 1 : null));
    const pos = [];
    for (const [asset, h] of Object.entries(hold)) {
      const p = priceUSDT(asset), P = { asset, qty: h.qty, where: h.where, price: p, priceCur: 'USDT', value: p != null ? p * h.qty : null, avg: null, cost: null, realized: 0, fees: {}, trades: 0, coverage: null };
      if (!STABLE.has(asset) && px[asset + 'USDT']) {
        try { // средняя цена — только из реальных сделок к USDT; если их не хватает — не считаем
          let fromId = 0, all = [];
          for (let i = 0; i < 10; i++) { const t = await bnc(S, '/api/v3/myTrades', Object.assign({ symbol: asset + 'USDT', limit: 1000 }, fromId ? { fromId } : {})); all = all.concat(t); if (t.length < 1000) break; fromId = t[t.length - 1].id + 1; }
          let q = 0, cost = 0, real = 0;
          all.sort((a, b) => a.time - b.time).forEach(t => {
            const tq = Number(t.qty), tp = Number(t.price), fee = Number(t.commission), fa = t.commissionAsset;
            P.fees[fa] = (P.fees[fa] || 0) + fee;
            const feeUSDT = fa === 'USDT' ? fee : fa === asset ? fee * tp : 0;
            if (t.isBuyer) { const got = tq - (fa === asset ? fee : 0); cost += tq * tp + (fa === 'USDT' ? fee : 0); q += got; }
            else { const avg = q > 0 ? cost / q : 0; real += (tp - avg) * tq - feeUSDT; cost -= avg * tq; q -= tq; }
          });
          P.trades = all.length; P.realized = real; P.coverage = h.qty > 0 ? q / h.qty : null;
          if (q > 0 && P.coverage >= 0.98 && P.coverage <= 1.02) { P.avg = cost / q; P.cost = P.avg * h.qty; }
          db.invest.binanceTrades = db.invest.binanceTrades || {}; all.forEach(t => db.invest.binanceTrades[t.id + ':' + t.symbol] = { id: t.id, symbol: t.symbol, time: t.time, side: t.isBuyer ? 'buy' : 'sell', qty: Number(t.qty), price: Number(t.price), fee: Number(t.commission), feeAsset: t.commissionAsset });
        } catch (e) { P.tradeError = clean(e.message); }
      }
      pos.push(P);
    }
    db.invest.binance = { at: Date.now(), priceSource: 'Binance /api/v3/ticker/price', pos, sections, note: 'USDT пересчитывается в USD 1:1 — это допущение.' };
    setStatus('binance', { running: false, lastSync: Date.now(), error: null, lastResult: { assets: pos.length } });
  } catch (e) { setStatus('binance', { running: false, error: clean(e.message), errorAt: Date.now() }); throw e; }
}

// ---------------- Freedom24 / Tradernet API v3 (только чтение) ----------------
const ALLOW_TN = new Set(['getPositionJson', 'getTradesHistory']);
async function tn(S, cmd, body) {
  if (!ALLOW_TN.has(cmd)) throw new Error('метод не разрешён');
  const ts = Math.floor(Date.now() / 1000), host = (S.host || 'https://tradernet.com').replace(/\/+$/, '');
  if (body) { const b = JSON.stringify(body), sig = crypto.createHmac('sha256', S.privateKey).update(b + ts).digest('hex');
    return getJSON(host + '/api/' + cmd, { method: 'POST', body: b, headers: { 'Content-Type': 'application/json', 'X-NtApi-PublicKey': S.publicKey, 'X-NtApi-Sig': sig, 'X-NtApi-Timestamp': String(ts) } }); }
  const sig = crypto.createHmac('sha256', S.privateKey).update(String(ts)).digest('hex');
  return getJSON(host + '/api/' + cmd, { headers: { 'X-NtApi-PublicKey': S.publicKey, 'X-NtApi-Sig': sig, 'X-NtApi-Timestamp': String(ts) } });
}
async function syncFreedom() {
  const S = readSecrets().freedom24; if (!S) throw new Error('ключ не задан');
  setStatus('freedom24', { running: true, error: null });
  try {
    const r = await tn(S, 'getPositionJson'); if (r.error) throw new Error(r.error);
    const ps = (r.result || {}).ps || {};
    const cash = (ps.acc || []).map(a => ({ currency: a.curr, amount: Number(a.s), forecastIn: Number(a.forecast_in || 0), forecastOut: Number(a.forecast_out || 0) }));
    const pos = (ps.pos || []).map(p => ({ ticker: p.i, name: p.name || p.name2 || p.i, isin: p.issue_nb || '', qty: Number(p.q), currency: p.curr, price: Number(p.mkt_price), value: Number(p.market_value ?? p.s), avg: p.bal_price_a != null ? Number(p.bal_price_a) : null, cost: p.open_bal != null ? Number(p.open_bal) : null, unrealized: p.profit_price != null ? Number(p.profit_price) : null, prevClose: Number(p.close_price || 0) }));
    let trades = [], tradeError = null;
    try { let tradeId = null; for (let i = 0; i < 20; i++) { const t = await tn(S, 'getTradesHistory', Object.assign({ sort: 0, max: 1000 }, tradeId ? { tradeId } : {})); const list = (((t || {}).trades || {}).trade) || []; trades = trades.concat(list); const mx = t && t.max_trade_id && (t.max_trade_id['@text'] ?? t.max_trade_id); if (list.length < 1000 || !mx) break; tradeId = mx; } }
    catch (e) { tradeError = clean(e.message); }
    const tr = trades.map(t => ({ id: t.id, time: Date.parse(t.date), ticker: t.instr_nm, side: Number(t.type) === 1 ? 'buy' : 'sell', qty: Number(t.q), price: Number(t.p), sum: Number(t.summ ?? t.v), currency: t.curr_c, profit: Number(t.profit || 0), fee: Number(t.commission || 0), feeCurrency: t.commission_currency || t.curr_c }));
    db.invest.freedom24 = { at: Date.now(), priceSource: 'Tradernet getPositionJson (цены брокера)', cash, pos, trades: tr, tradeError };
    setStatus('freedom24', { running: false, lastSync: Date.now(), error: null, lastResult: { positions: pos.length, trades: tr.length } });
  } catch (e) { setStatus('freedom24', { running: false, error: clean(e.message), errorAt: Date.now() }); throw e; }
}

// ---------------- Bank Millennium: CSV из Millenet ----------------
function csvRows(text) {
  text = text.replace(/^﻿/, ''); const first = text.split(/\r?\n/).find(l => l.trim()) || '';
  const d = (first.match(/;/g) || []).length >= (first.match(/,/g) || []).length ? ';' : (first.match(/\t/g) || []).length > 1 ? '\t' : ',';
  const rows = []; let row = [], f = '', q = false;
  for (let i = 0; i < text.length; i++) { const c = text[i];
    if (q) { if (c === '"') { if (text[i + 1] === '"') { f += '"'; i++; } else q = false; } else f += c; }
    else if (c === '"') q = true; else if (c === d) { row.push(f); f = ''; } else if (c === '\n' || c === '\r') { if (c === '\r' && text[i + 1] === '\n') i++; row.push(f); rows.push(row); row = []; f = ''; } else f += c; }
  if (f !== '' || row.length) { row.push(f); rows.push(row); }
  return rows.filter(r => r.some(x => x.trim()));
}
const COLS = { date: /^(data transakcji|data operacji|transaction date|data)$/i, booked: /data (rozliczenia|księgowania|ksiegowania|waluty)|settlement|booking date/i, desc: /^(opis|tytu[łl]|description|title|szczeg)/i, party: /odbiorca|zleceniodawca|nadawca|kontrahent|beneficiary|counterparty|payee/i, debit: /obci[ąa][żz]eni|debit|wyp[łl]ata|withdraw/i, credit: /uznani|credit|wp[łl]ata|deposit/i, amount: /^(kwota|amount)$/i, balance: /saldo|balance/i, currency: /^(waluta|currency)$/i, account: /numer rachunku|rachunek|account/i, type: /rodzaj|typ transakcji|transaction type/i };
function detectCols(h) { const m = {}; h.forEach((x, i) => { const s = x.trim(); for (const [k, re] of Object.entries(COLS)) if (m[k] == null && re.test(s)) { m[k] = i; break; } }); return m; }
const pnum = s => { if (s == null) return null; s = String(s).replace(/\s| /g, '').replace(/[^\d,.\-+]/g, ''); if (!s) return null; if (s.includes(',') && s.includes('.')) s = s.lastIndexOf(',') > s.lastIndexOf('.') ? s.replace(/\./g, '').replace(',', '.') : s.replace(/,/g, ''); else s = s.replace(',', '.'); const v = Number(s); return isFinite(v) ? v : null; };
const pdate = s => { s = String(s || '').trim(); let m = /^(\d{4})-(\d{2})-(\d{2})/.exec(s); if (m) return m[1] + '-' + m[2] + '-' + m[3]; m = /^(\d{1,2})[.\/-](\d{1,2})[.\/-](\d{4})/.exec(s); if (m) return m[3] + '-' + m[2].padStart(2, '0') + '-' + m[1].padStart(2, '0'); return null; };
function parseMillennium(text, map, accName) {
  const rows = csvRows(text); if (rows.length < 2) return { error: 'в файле нет строк' };
  let hi = rows.findIndex(r => { const m = detectCols(r); return m.date != null && (m.amount != null || m.debit != null || m.credit != null); });
  const m = map || (hi >= 0 ? detectCols(rows[hi]) : null);
  if (!m || m.date == null || (m.amount == null && m.debit == null && m.credit == null)) return { error: 'не узнал колонки', headers: rows[0], sample: rows.slice(1, 3) };
  if (hi < 0) hi = 0;
  const out = [], seen = {}, bad = [];
  rows.slice(hi + 1).forEach((r, i) => {
    const date = pdate(r[m.date]); let amt = m.amount != null ? pnum(r[m.amount]) : null;
    if (amt == null) { const dv = m.debit != null ? pnum(r[m.debit]) : null, cv = m.credit != null ? pnum(r[m.credit]) : null; if (dv != null && dv !== 0) amt = -Math.abs(dv); else if (cv != null && cv !== 0) amt = Math.abs(cv); }
    if (!date || amt == null) { bad.push(hi + 2 + i); return; }
    const currency = (m.currency != null && (r[m.currency] || '').trim().toUpperCase()) || 'PLN';
    const acc = (m.account != null && (r[m.account] || '').replace(/\s/g, '')) || accName || 'millennium';
    const desc = [m.type != null ? r[m.type] : '', m.desc != null ? r[m.desc] : ''].map(x => (x || '').trim()).filter(Boolean).join(' · ');
    const party = m.party != null ? (r[m.party] || '').trim() : '', bal = m.balance != null ? pnum(r[m.balance]) : null;
    const key = [acc, date, amt.toFixed(2), currency, desc, party, bal == null ? '' : bal.toFixed(2)].join('|'); seen[key] = (seen[key] || 0) + 1;
    out.push({ id: 'mil:' + hash(key + '#' + seen[key]), src: 'millennium', acc: 'mil:' + hash(acc), accLabel: acc, time: Date.parse(date + 'T12:00:00Z'), date, amount: amt, currency, origAmount: amt, origCurrency: currency, desc, counterparty: party, mcc: null, balanceAfter: bal, raw: r.join(' | ').slice(0, 500), importedAt: Date.now() });
  });
  return { ops: out, bad, cols: m, header: rows[hi] };
}

// ---------------- HTTP ----------------
const send = (res, code, body) => { const b = JSON.stringify(body); res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' }); res.end(b); };
const authOK = req => { const h = req.headers.authorization || '', t = h.startsWith('Bearer ') ? h.slice(7) : ''; if (!TOKEN || t.length !== TOKEN.length) return false; return crypto.timingSafeEqual(Buffer.from(t), Buffer.from(TOKEN)); };
const fails = new Map();
function readBody(req, max = 12e6) { return new Promise((ok, no) => { let n = 0; const ch = []; req.on('data', c => { n += c.length; if (n > max) { no(new Error('слишком большой файл')); req.destroy(); } else ch.push(c); }); req.on('end', () => { const s = Buffer.concat(ch).toString('utf8'); try { ok(s ? JSON.parse(s) : {}); } catch (e) { no(new Error('неверный JSON')); } }); req.on('error', no); }); }
function publicStatus() {
  const s = readSecrets(), st = db.status, f = k => Object.assign({ configured: !!s[k] }, st[k] || {}, { cursor: undefined });
  return { version: VERSION, crypto: !!MASTER, base: db.settings.base, sections: db.settings.sections, sources: { monobank: f('monobank'), binance: f('binance'), freedom24: Object.assign(f('freedom24'), { host: s.freedom24 ? (s.freedom24.host || 'https://tradernet.com') : null }), millennium: Object.assign({ configured: Object.values(db.ops).some(o => o.src === 'millennium') }, st.millennium || {}) } };
}
async function route(req, res, u) {
  const p = u.pathname.replace(/^\/api/, ''), M = req.method;
  if (p === '/health') return send(res, 200, { ok: true, version: VERSION });
  const ip = req.headers['x-forwarded-for'] || req.socket.remoteAddress, fl = fails.get(ip) || { n: 0, t: 0 };
  if (fl.n >= 10 && Date.now() - fl.t < 15 * 60e3) return send(res, 429, { error: 'слишком много неверных попыток, подождите 15 минут' });
  if (!authOK(req)) { fails.set(ip, { n: fl.n + 1, t: Date.now() }); return send(res, 401, { error: 'нужен ключ доступа к серверу' }); }
  fails.delete(ip);
  if (p === '/status' && M === 'GET') return send(res, 200, publicStatus());
  if (p === '/finance' && M === 'GET') { await rates().catch(() => {}); const { accounts, ops, overrides, rules, planned, invest, rates: R, settings } = db; return send(res, 200, { accounts, ops: Object.values(ops).sort((a, b) => b.time - a.time), overrides, rules, planned, invest: { binance: invest.binance || null, freedom24: invest.freedom24 || null }, rates: R, settings, status: publicStatus(), now: Date.now() }); }
  let m;
  if ((m = /^\/secrets\/(monobank|binance|freedom24)$/.exec(p))) {
    if (!MASTER) return send(res, 500, { error: 'на сервере не задан LIFEOS_MASTER_KEY — ключи не могут храниться зашифрованными' });
    const k = m[1], all = readSecrets();
    if (M === 'DELETE') { delete all[k]; writeSecrets(all); setStatus(k, { error: null, lastSync: db.status[k] && db.status[k].lastSync }); return send(res, 200, { ok: true }); }
    if (M !== 'PUT') return send(res, 405, { error: 'метод' });
    const b = await readBody(req, 1e5); let S;
    if (k === 'monobank') { if (!b.token || b.token.length < 20) return send(res, 400, { error: 'вставьте личный токен monobank' }); S = { token: b.token.trim() }; }
    if (k === 'binance') { if (!b.apiKey || !b.apiSecret) return send(res, 400, { error: 'нужны API Key и Secret Key' }); S = { apiKey: b.apiKey.trim(), apiSecret: b.apiSecret.trim() }; }
    if (k === 'freedom24') { if (!b.publicKey || !b.privateKey) return send(res, 400, { error: 'нужны открытый и закрытый ключи API' }); const host = (b.host || 'https://tradernet.com').trim(); if (!/^https:\/\/[a-z0-9.-]+$/i.test(host)) return send(res, 400, { error: 'адрес API должен начинаться с https://' }); S = { publicKey: b.publicKey.trim(), privateKey: b.privateKey.trim(), host }; }
    // ключ сохраняется только после успешной проверки чтением
    try {
      if (k === 'monobank') { const info = await monoCall(S.token, '/personal/client-info'); if (!info || !info.accounts) throw new Error('ответ без счетов'); }
      if (k === 'binance') await binanceCheck(S);
      if (k === 'freedom24') { const r = await tn(S, 'getPositionJson'); if (!r || r.error || !r.result) throw new Error((r && r.error) || 'нет данных портфеля'); }
    } catch (e) { return send(res, 400, { error: 'проверка не прошла: ' + clean(e.message).split(S.token || S.apiSecret || S.privateKey || '\u0000').join('***') }); }
    all[k] = S; writeSecrets(all); setStatus(k, { error: null, connectedAt: Date.now() });
    (k === 'monobank' ? syncMono() : k === 'binance' ? syncBinance() : syncFreedom()).catch(() => {});
    return send(res, 200, { ok: true });
  }
  if ((m = /^\/sync\/(monobank|binance|freedom24)$/.exec(p)) && M === 'POST') {
    const k = m[1]; if (!readSecrets()[k]) return send(res, 400, { error: 'источник не подключён' });
    const job = k === 'monobank' ? syncMono() : k === 'binance' ? syncBinance() : syncFreedom(); job.catch(() => {});
    if (k !== 'monobank') { try { await job; } catch (e) { return send(res, 502, { error: clean(e.message) }); } }
    return send(res, 202, publicStatus());
  }
  if (p === '/import/millennium' && M === 'POST') {
    const b = await readBody(req); const r = parseMillennium(String(b.text || ''), b.map || null, (b.account || '').trim());
    if (r.error) return send(res, 422, r);
    if (b.dry) return send(res, 200, { count: r.ops.length, bad: r.bad, header: r.header, cols: r.cols, sample: r.ops.slice(0, 5), dup: r.ops.filter(o => db.ops[o.id]).length });
    r.ops.forEach(o => { if (!db.accounts[o.acc]) db.accounts[o.acc] = { id: o.acc, src: 'millennium', name: 'Millennium ' + (o.accLabel.length > 8 ? '…' + o.accLabel.slice(-4) : o.accLabel), currency: o.currency, balance: null, kind: 'personal', at: Date.now() }; });
    const res2 = putOps(r.ops);
    // остаток счёта — из последней строки с колонкой «Saldo», если она есть
    const byAcc = {}; r.ops.forEach(o => { if (o.balanceAfter != null && (!byAcc[o.acc] || o.time >= byAcc[o.acc].time)) byAcc[o.acc] = o; });
    Object.values(byAcc).forEach(o => Object.assign(db.accounts[o.acc], { balance: o.balanceAfter, balanceDate: o.date, at: Date.now() }));
    setStatus('millennium', { lastSync: Date.now(), lastResult: Object.assign({ bad: r.bad.length, file: (b.file || '').slice(0, 80) }, res2), error: null });
    return send(res, 200, Object.assign({ bad: r.bad }, res2));
  }
  if ((m = /^\/ops\/([^/]+)$/.exec(p)) && M === 'PATCH') {
    const id = decodeURIComponent(m[1]); if (!db.ops[id]) return send(res, 404, { error: 'нет операции' });
    const b = await readBody(req, 1e4), o = Object.assign({}, db.overrides[id]);
    ['category', 'transfer', 'ignore', 'note', 'business'].forEach(k => { if (k in b) { if (b[k] === null) delete o[k]; else o[k] = b[k]; } });
    o.at = Date.now(); db.overrides[id] = o;
    if (b.rule && b.category) { const op = db.ops[id], key = (op.counterparty || op.desc || '').toLowerCase().trim(); if (key) { db.rules = db.rules.filter(r => r.key !== key); db.rules.push({ key, category: b.category, at: Date.now() }); } }
    save(); return send(res, 200, { ok: true, override: o });
  }
  if ((m = /^\/accounts\/([^/]+)$/.exec(p)) && M === 'PATCH') {
    const id = decodeURIComponent(m[1]); if (!db.accounts[id]) return send(res, 404, { error: 'нет счёта' });
    const b = await readBody(req, 1e4); ['kind', 'label', 'hidden'].forEach(k => { if (k in b) db.accounts[id][k] = b[k]; }); if ('kind' in b) db.accounts[id].kindSet = true; if (b.balance !== undefined && db.accounts[id].src === 'millennium') Object.assign(db.accounts[id], { balance: b.balance, balanceDate: new Date().toISOString().slice(0, 10), balanceManual: true });
    save(); return send(res, 200, { ok: true });
  }
  if (p === '/planned' && M === 'PUT') { const b = await readBody(req, 2e5); if (!Array.isArray(b.items)) return send(res, 400, { error: 'items' }); db.planned = b.items.slice(0, 500); save(); return send(res, 200, { ok: true }); }
  if (p === '/settings' && M === 'PATCH') { const b = await readBody(req, 1e4); if (b.base && /^[A-Z]{3}$/.test(b.base)) db.settings.base = b.base; if (b.binance) Object.assign(db.settings.sections.binance, { earn: !!b.binance.earn, funding: !!b.binance.funding });
    if (b.fop) { const r = b.fop.taxRate == null || b.fop.taxRate === '' ? null : Number(b.fop.taxRate); if (r != null && !(r >= 0 && r <= 0.5)) return send(res, 400, { error: 'ставка налога — от 0 до 50%' }); db.settings.fop = { taxRate: r, group: b.fop.group == null ? null : String(b.fop.group).slice(0, 20) }; }
    save(); return send(res, 200, { ok: true, settings: db.settings }); }
  if (p === '/export' && M === 'GET') { const { status, ...rest } = db; return send(res, 200, Object.assign({ exportedAt: new Date().toISOString(), note: 'ключи доступа не экспортируются' }, rest)); }
  return send(res, 404, { error: 'нет такого метода' });
}
const server = http.createServer((req, res) => {
  const u = new URL(req.url, 'http://x');
  if (!u.pathname.startsWith('/api/')) return send(res, 404, { error: 'not found' });
  route(req, res, u).catch(e => send(res, 500, { error: clean(e.message) }));
});

// автообновление: monobank — раз в 2 часа, биржа и брокер — раз в час
function tick() {
  const s = readSecrets(), st = db.status, old = (k, h) => !st[k] || !st[k].lastSync || Date.now() - st[k].lastSync > h * 3600e3;
  if (s.monobank && old('monobank', 2) && !(st.monobank || {}).running) syncMono().catch(() => {});
  if (s.binance && old('binance', 1)) syncBinance().catch(() => {});
  if (s.freedom24 && old('freedom24', 1)) syncFreedom().catch(() => {});
}
if (require.main === module) {
  fs.mkdirSync(DATA, { recursive: true }); load();
  Object.keys(db.status).forEach(k => { if (db.status[k].running) db.status[k].running = false; });
  if (!TOKEN || TOKEN.length < 24) console.error('LIFEOS_API_TOKEN не задан или короткий — API закрыт для всех запросов');
  server.listen(PORT, () => console.log('lifeos-api on', PORT));
  setTimeout(tick, 20e3); setInterval(tick, 15 * 60e3);
}
module.exports = { readSecrets, writeSecrets, server, load, parseMillennium, csvRows, monoOp, monoAccounts, pnum, pdate, _db: () => db, _set: x => { db = x; } };
