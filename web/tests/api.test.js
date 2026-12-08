// Сервер финансов: авторизация, импорт Millennium без дублей, исправления, шифрование ключей. Без обращений к внешним API.
const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const DATA = fs.mkdtempSync(path.join(os.tmpdir(), 'lifeos-api-'));
Object.assign(process.env, { LIFEOS_DATA: DATA, LIFEOS_API_TOKEN: 't'.repeat(40), LIFEOS_MASTER_KEY: 'm'.repeat(40) });
const S = require('../api/server.js');

// CSV в духе экспорта Millenet: точка с запятой, польские заголовки, десятичная запятая, кавычки.
const CSV = `"Numer rachunku/karty";"Data transakcji";"Data rozliczenia";"Rodzaj transakcji";"Na konto/Z konta";"Odbiorca/Zleceniodawca";"Opis";"Obciążenia";"Uznania";"Saldo";"Waluta"
"PL 12 1160 2202 0000 0000 1234 5678";"2026-12-05";"2026-12-05";"TRANSAKCJA KARTĄ PŁATNICZĄ";"";"BIEDRONKA 123 WARSZAWA";"Zakupy; spożywcze";"-84,50";"";"12 395,50";"PLN"
"PL 12 1160 2202 0000 0000 1234 5678";"2026-12-04";"2026-12-04";"PRZELEW PRZYCHODZĄCY";"PL99...";"ACME SP. Z O.O.";"Wynagrodzenie 11/2026";"";"8 320,00";"12 480,00";"PLN"
"PL 12 1160 2202 0000 0000 1234 5678";"2026-12-04";"2026-12-04";"TRANSAKCJA KARTĄ PŁATNICZĄ";"";"BIEDRONKA 123 WARSZAWA";"Zakupy; spożywcze";"-84,50";"";"4 160,00";"PLN"
"PL 12 1160 2202 0000 0000 1234 5678";"2026-12-03";"2026-12-03";"TRANSAKCJA KARTĄ PŁATNICZĄ";"";"BIEDRONKA 123 WARSZAWA";"Zakupy; spożywcze";"-84,50";"";"4 244,50";"PLN"
`;

(async () => {
  // разбор
  const r = S.parseMillennium(CSV, null, '');
  assert(!r.error, r.error); assert.strictEqual(r.ops.length, 4); assert.deepStrictEqual(r.bad, []);
  const [a, b] = r.ops; assert.strictEqual(a.amount, -84.5); assert.strictEqual(a.date, '2026-12-05'); assert.strictEqual(a.currency, 'PLN'); assert.strictEqual(a.counterparty, 'BIEDRONKA 123 WARSZAWA');
  assert(a.desc.includes('Zakupy; spożywcze'), 'quoted ; inside field'); assert.strictEqual(b.amount, 8320); assert.strictEqual(a.balanceAfter, 12395.5);
  assert.strictEqual(new Set(r.ops.map(o => o.id)).size, 4, 'одинаковые покупки в разные дни — разные операции');
  assert.strictEqual(S.pnum('1.234,56'), 1234.56); assert.strictEqual(S.pnum('1,234.56'), 1234.56); assert.strictEqual(S.pdate('05.12.2026'), '2026-12-05');
  const r2 = S.parseMillennium('Data;Kwota\n05.12.2026;-10,00\n05.12.2026;-10,00\n', null, 'konto');
  assert.strictEqual(r2.ops.length, 2); assert.notStrictEqual(r2.ops[0].id, r2.ops[1].id, 'две одинаковые строки в одном файле — две операции');
  assert(S.parseMillennium('foo;bar\n1;2\n').error, 'неизвестные колонки — ошибка, не догадки');
  // monobank: преобразование без потери исходной валюты, кредитный лимит не считается своими деньгами
  const acc = S.monoAccounts({ accounts: [{ id: 'A1', currencyCode: 980, balance: 1500000, creditLimit: 1000000, type: 'black', maskedPan: ['537541******1234'], iban: 'UA00' }] })['mono:A1'];
  assert.strictEqual(acc.balance, 5000); assert.strictEqual(acc.currency, 'UAH');
  const op = S.monoOp(acc, { id: 'x1', time: 1765000000, description: 'Netflix', mcc: 4899, amount: -45000, operationAmount: -1199, currencyCode: 840, commissionRate: 0, hold: false });
  assert.strictEqual(op.amount, -450); assert.strictEqual(op.origAmount, -11.99); assert.strictEqual(op.origCurrency, 'USD'); assert.strictEqual(op.id, 'mono:x1');

  // HTTP
  S.load(); await new Promise(ok => S.server.listen(0, ok));
  const port = S.server.address().port, U = p => `http://127.0.0.1:${port}/api${p}`;
  const call = async (p, o = {}, tok = 't'.repeat(40)) => { const res = await fetch(U(p), Object.assign({}, o, { headers: Object.assign({ Authorization: 'Bearer ' + tok, 'Content-Type': 'application/json' }, o.headers || {}) })); return { s: res.status, j: await res.json() }; };
  assert.strictEqual((await call('/health', {}, '')).s, 200);
  assert.strictEqual((await call('/status', {}, 'wrong'.repeat(8))).s, 401, 'чужой ключ');
  assert.strictEqual((await call('/status', {}, '')).s, 401, 'без ключа');
  const dry = await call('/import/millennium', { method: 'POST', body: JSON.stringify({ text: CSV, dry: true }) });
  assert.strictEqual(dry.s, 200); assert.strictEqual(dry.j.count, 4); assert.strictEqual(dry.j.dup, 0);
  const imp = await call('/import/millennium', { method: 'POST', body: JSON.stringify({ text: CSV, file: 'h.csv' }) });
  assert.deepStrictEqual([imp.j.added, imp.j.dup], [4, 0]);
  const again = await call('/import/millennium', { method: 'POST', body: JSON.stringify({ text: CSV }) });
  assert.deepStrictEqual([again.j.added, again.j.dup], [0, 4], 'повторный импорт без дублей');
  const overlap = CSV + `"PL 12 1160 2202 0000 0000 1234 5678";"2026-12-06";"2026-12-06";"PRZELEW";"";"Czynsz";"Najem grudzień";"-3 400,00";"";"8 995,50";"PLN"\n`;
  const ov = await call('/import/millennium', { method: 'POST', body: JSON.stringify({ text: overlap }) });
  assert.deepStrictEqual([ov.j.added, ov.j.dup], [1, 4], 'пересекающийся период: только новое');
  let F = (await call('/finance')).j;
  assert.strictEqual(F.ops.length, 5); const accs = Object.values(F.accounts); assert.strictEqual(accs.length, 1); assert.strictEqual(accs[0].balance, 8995.5, 'остаток из последней строки Saldo');
  // исправление: исходные данные операции не меняются
  const id = F.ops.find(o => o.counterparty === 'Czynsz').id;
  assert.strictEqual((await call('/ops/' + encodeURIComponent(id), { method: 'PATCH', body: JSON.stringify({ category: 'Жильё', rule: true }) })).s, 200);
  F = (await call('/finance')).j; assert.strictEqual(F.overrides[id].category, 'Жильё'); assert.strictEqual(F.ops.find(o => o.id === id).desc.includes('Najem'), true); assert.strictEqual(F.rules[0].category, 'Жильё');
  assert.strictEqual((await call('/accounts/' + encodeURIComponent(accs[0].id), { method: 'PATCH', body: JSON.stringify({ kind: 'business' }) })).s, 200);
  assert.strictEqual((await call('/planned', { method: 'PUT', body: JSON.stringify({ items: [{ id: 1, title: 'Оплата заказа', amount: 24000, currency: 'UAH', date: '2026-12-16', status: 'expected' }] }) })).s, 200);
  // счёт ФОП — бизнес по умолчанию; ваш выбор сохраняется при перезагрузке
  S._db().accounts['mono:F'] = { id: 'mono:F', src: 'monobank', type: 'fop', name: 'monobank fop', currency: 'UAH', balance: 1, kind: 'personal' };
  S.load && (await new Promise(ok => setTimeout(ok, 300)));
  { const fs2 = require('fs'); const st = JSON.parse(fs2.readFileSync(path.join(DATA, 'store.json'), 'utf8')); st.accounts['mono:F'] = S._db().accounts['mono:F']; fs2.writeFileSync(path.join(DATA, 'store.json'), JSON.stringify(st)); S.load(); }
  assert.strictEqual(S._db().accounts['mono:F'].kind, 'business', 'ФОП → бизнес');
  await call('/accounts/mono%3AF', { method: 'PATCH', body: JSON.stringify({ kind: 'personal' }) }); await new Promise(ok => setTimeout(ok, 300)); S.load();
  assert.strictEqual(S._db().accounts['mono:F'].kind, 'personal', 'выбор пользователя важнее');
  assert.strictEqual((await call('/settings', { method: 'PATCH', body: JSON.stringify({ fop: { taxRate: 0.05, group: '3' } }) })).j.settings.fop.taxRate, 0.05);
  assert.strictEqual((await call('/settings', { method: 'PATCH', body: JSON.stringify({ fop: { taxRate: 2 } }) })).s, 400);
  // ключи: без проверки не сохраняются; на диске — только шифротекст
  const bad = await call('/secrets/binance', { method: 'PUT', body: JSON.stringify({ apiKey: '' }) }); assert.strictEqual(bad.s, 400);
  S.writeSecrets({ binance: { apiKey: 'AKEY-public-123456', apiSecret: 'SUPERSECRET-987654' } });
  const raw = fs.readFileSync(path.join(DATA, 'secrets.enc')); assert(!raw.toString('latin1').includes('SUPERSECRET'), 'ключ зашифрован');
  assert.strictEqual(S.readSecrets().binance.apiSecret, 'SUPERSECRET-987654');
  const st = (await call('/status')).j; assert.strictEqual(st.sources.binance.configured, true); assert(!JSON.stringify(st).includes('SUPERSECRET') && !JSON.stringify(st).includes('AKEY'), 'ключи не возвращаются');
  const ex = (await call('/export')).j; assert(!JSON.stringify(ex).includes('SUPERSECRET'), 'экспорт без ключей');
  // перезапуск: данные на месте
  await new Promise(ok => setTimeout(ok, 400)); S.load(); F = (await call('/finance')).j; assert.strictEqual(F.ops.length, 5); assert.strictEqual(F.planned.length, 1);
  // перебор ключа ограничен
  for (let i = 0; i < 10; i++) await call('/status', {}, 'x'.repeat(40));
  assert.strictEqual((await call('/status')).s, 429, 'после 10 ошибок — пауза');
  S.server.close(); console.log('API TESTS PASSED'); process.exit(0);
})().catch(e => { console.error(e); process.exit(1); });
