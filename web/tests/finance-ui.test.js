// Финансы в интерфейсе: данные сервера подменены тестовыми (fetch-заглушка), внешних запросов нет.
const { JSDOM } = require('jsdom');
const fs = require('fs');
const path = require('path');
const assert = require('assert');
const { webcrypto } = require('crypto');
const html = fs.readFileSync(path.join(__dirname, '../index.html'), 'utf8');
const D = 864e5, now = Date.now(), dd = t => new Date(t).toISOString().slice(0, 10);
const op = (id, acc, daysAgo, amount, cur, desc, x = {}) => Object.assign({ id, src: acc.startsWith('mono') ? 'monobank' : 'millennium', acc, time: now - daysAgo * D, date: dd(now - daysAgo * D), amount, currency: cur, origAmount: amount, origCurrency: cur, desc, counterparty: '', mcc: null }, x);
const ops = [];
for (let i = 1; i <= 60; i++) ops.push(op('g' + i, 'mil:1', i, -40, 'PLN', 'BIEDRONKA', { counterparty: 'BIEDRONKA ' + i % 3 }));
[5, 35, 65].forEach((a, i) => ops.push(op('r' + i, 'mil:1', a, -3400, 'PLN', 'Najem', { counterparty: 'Czynsz Sp' })));
[8, 38, 68].forEach((a, i) => ops.push(op('s' + i, 'mil:1', a, 8000, 'PLN', 'Wynagrodzenie', { counterparty: 'ACME' })));
[3, 33].forEach((a, i) => ops.push(op('n' + i, 'mono:U', a, -450, 'UAH', 'Netflix', { mcc: 4899 })));
ops.push(op('t1', 'mono:U', 10, -4000, 'UAH', 'Переказ'), op('t2', 'mil:1', 9, 400, 'PLN', 'Przelew przychodzący'));
ops.push(op('b1', 'mil:B', 4, 50000, 'PLN', 'Klient GIDROK'));
const FIX = {
  accounts: { 'mono:U': { id: 'mono:U', src: 'monobank', name: 'monobank black 1234', currency: 'UAH', balance: 84300, kind: 'personal', at: now - 600e3 }, 'mil:1': { id: 'mil:1', src: 'millennium', name: 'Millennium …5678', currency: 'PLN', balance: 12480, balanceDate: dd(now), kind: 'personal', at: now }, 'mil:B': { id: 'mil:B', src: 'millennium', name: 'GIDROK konto', currency: 'PLN', balance: 90000, balanceDate: dd(now), kind: 'business', at: now } },
  ops: ops.sort((a, b) => b.time - a.time), overrides: {}, rules: [], planned: [{ id: 7, title: 'Оплата заказа №24', amount: 24000, currency: 'UAH', date: dd(now + 9 * D), status: 'expected', kind: 'personal' }],
  invest: { freedom24: { at: now, priceSource: 'брокер', cash: [{ currency: 'EUR', amount: 1350 }], pos: [{ ticker: 'AAPL.US', name: 'Apple', qty: 10, currency: 'USD', price: 200, value: 2000, avg: 150, cost: 1500, unrealized: 500 }], trades: [{ id: 1, time: now, ticker: 'MSFT.US', side: 'sell', qty: 1, price: 400, sum: 400, currency: 'USD', profit: 35, fee: 2, feeCurrency: 'USD' }] },
    binance: { at: now, priceSource: 'Binance', note: 'USDT = USD 1:1 — допущение.', pos: [{ asset: 'BTC', qty: 0.1, where: { spot: 0.1 }, price: 90000, value: 9000, avg: null, cost: null, coverage: 0.4, realized: 0, fees: {}, trades: 3 }] } },
  rates: { at: now, source: 'monobank, публичные курсы', toUAH: { UAH: 1, PLN: 10, EUR: 45, USD: 41 }, date: {} }, settings: { base: 'PLN', sections: { binance: { earn: false, funding: false } } },
  status: { sources: { monobank: { configured: true, lastSync: now - 600e3 }, millennium: { configured: true, lastSync: now }, binance: { configured: true, lastSync: now }, freedom24: { configured: false } }, sections: { binance: {} } },
};
const calls = [];
const errors = [];
const dom = new JSDOM(html, { runScripts: 'dangerously', pretendToBeVisual: true, url: 'https://example.org/',
  beforeParse(w) {
    w.ResizeObserver = class { observe() {} disconnect() {} }; w.scrollTo = () => {}; w.addEventListener('error', e => errors.push(e.message));
    Object.defineProperty(w, 'crypto', { value: webcrypto }); w.TextEncoder = TextEncoder; w.TextDecoder = TextDecoder;
    w.localStorage.setItem('lifeos', JSON.stringify({ profile: { settings: { onboarded: true } } }));
    w.localStorage.setItem('lifeos.api', 'k'.repeat(40));
    w.fetch = async (u, o = {}) => { calls.push([u, o.method || 'GET', o.body, o.headers]); const body = u === '/api/finance' ? JSON.parse(JSON.stringify(FIX)) : { ok: true }; return { ok: true, status: 200, json: async () => body }; };
  } });
const w = dom.window, d = w.document, text = () => d.getElementById('app').textContent.replace(/[  ]/g, ' ');
const click = s => { const e = d.querySelector(s); assert(e, 'no ' + s); e.dispatchEvent(new w.MouseEvent('click', { bubbles: true })); };
const tick = () => new Promise(r => setTimeout(r, 30));
(async () => {
  await tick(); await tick(); assert.strictEqual(errors.length, 0, errors.join());
  const L = w.__lifeos; assert(L.FIN.data, 'finance loaded'); assert.strictEqual(calls[0][3].Authorization, 'Bearer ' + 'k'.repeat(40));
  // доступно: только личные счета, бизнес отдельно
  const N = L.finNow(L.FIN.data); assert.strictEqual(Math.round(N.personal), 12480 + 8430); assert.strictEqual(N.business, 90000);
  // перевод между своими найден парой и не считается доходом/расходом
  const T = L.transfers(L.FIN.data); assert(T.t1 && T.t2 && T.t1.st === 'assumed', 'transfer pair');
  // регулярные платежи: аренда, зарплата
  const R = L.recurring(L.finOps(L.FIN.data)); assert(R.some(r => /czynsz/i.test(r.title) && !r.income)); assert(R.some(r => r.income && /acme/i.test(r.title)));
  const P = L.forecast30(L.FIN.data, 30); assert(P.ok, P.need.join());
  assert(P.inExp >= 2400 - 1 && P.inExp > 0, 'ожидаемая оплата — отдельно от гарантированных'); assert.strictEqual(P.inSure, 0);
  assert(P.res.cautious.end < P.res.base.end && P.res.base.end < P.res.optimistic.end, 'scenarios order');
  // категории
  const cat = id => L.finOps(L.FIN.data).find(o => o.id === id).cat; assert.strictEqual(cat('g1'), 'Продукты'); assert.strictEqual(cat('n0'), 'Подписки'); assert.strictEqual(cat('r0'), 'Жильё');
  // экран «Сегодня» — деньги одной строкой
  assert(text().includes('Деньги · личные счета') && text().includes('20 910 zł'), 'today money: ' + text().slice(0, 600));
  // «Финансы»: бюджет
  click('nav [data-tab="finance"]'); assert(d.querySelector('nav [data-tab="finance"]').classList.contains('on'));
  assert(text().includes('Доступно сейчас') && text().includes('Деньги бизнеса') && text().includes('Осторожный') && text().includes('Ожидаемые, не подтверждены'));
  assert(text().includes('Перевод между своими?'), 'confirm block'); assert(d.querySelector('[data-chart="cash"]'), 'chart');
  assert(!/Синхронизировано/.test(text()));
  // аналитика: личное без ФОП, ФОП отдельно, налог — только по указанной ставке
  click('[data-a="finTab"][data-k="analytics"]'); assert(text().includes('Личные счета') && text().includes('КАТЕГОРИИ РАСХОДОВ') && !text().includes('Klient GIDROK'), 'personal analytics');
  click('[data-a="faScope"][data-k="fop"]'); assert(text().includes('Поступления на счета ФОП') && text().includes('Klient GIDROK') && text().includes('это оборот, не прибыль'), 'fop analytics');
  assert(text().includes('Укажите ставку единого налога'), 'без ставки — без оценки');
  d.getElementById('fop_rate').value = '5'; click('[data-a="fopTax"]');
  assert(text().includes('Оценка налога: 5% от поступлений'), 'tax estimate'); await tick(); assert(calls.some(c => c[1] === 'PATCH' && c[0].endsWith('/settings') && JSON.parse(c[2]).fop.taxRate === 0.05));
  click('[data-a="faScope"][data-k="all"]'); assert(text().includes('Личное и ФОП вместе'));
  // инвестиции отдельно, средняя цена Binance не выдумывается
  click('[data-a="finTab"][data-k="invest"]');
  assert(text().includes('Стоимость портфеля') && text().includes('AAPL.US') && text().includes('средняя цена неизвестна') && text().includes('Реализованный результат, USD'));
  // операции: фильтр по источнику и исправление категории одним нажатием
  click('[data-a="finTab"][data-k="ops"]'); assert(text().includes('BIEDRONKA'));
  const sel = d.getElementById('fo_src'); sel.value = 'monobank'; sel.dispatchEvent(new w.Event('change', { bubbles: true }));
  assert(!text().includes('BIEDRONKA') && text().includes('Netflix'), 'filter');
  click('[data-go="fop"][data-id="n0"]'); assert(text().includes('Исходное описание') && text().includes('MCC: 4899'));
  click('[data-a="opCat"][data-k="Развлечения"]'); await tick();
  const patch = calls.find(c => c[1] === 'PATCH' && c[0].includes('/ops/n0')); assert(patch && JSON.parse(patch[2]).category === 'Развлечения');
  click('[data-a="opTr"][data-k="1"]'); await tick(); assert(calls.some(c => c[1] === 'PATCH' && JSON.parse(c[2]).transfer === true));
  // источники: честные статусы
  click('nav [data-tab="sources"]'); assert(text().includes('monobank') && text().includes('данные получены') && text().includes('Freedom24') && text().includes('не подключено'));
  // ключ доступа и кэш финансов не попадают в данные приложения (экспорт/копия)
  assert(!w.localStorage.getItem('lifeos').includes('k'.repeat(40)) && !JSON.stringify(L.S.docs).includes('BIEDRONKA'));
  // мобильная ширина: нет горизонтальной прокрутки в разметке нет фиксированных широких блоков (проверяется в браузере)
  assert.strictEqual(errors.length, 0, errors.join()); console.log('FINANCE UI TESTS PASSED');
})().catch(e => { console.error(e); process.exit(1); });
