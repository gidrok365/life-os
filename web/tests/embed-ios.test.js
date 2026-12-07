// Встраивание в приложение iOS (?app=ios): веб-навигация скрыта, вкладки и «Здоровье» приходят из нативной части.
const { JSDOM } = require('jsdom');
const fs = require('fs');
const path = require('path');
const assert = require('assert');
const { webcrypto } = require('crypto');
const html = fs.readFileSync(path.join(__dirname, '../index.html'), 'utf8');
const msgs = [], errors = [];
const dom = new JSDOM(html, { runScripts: 'dangerously', pretendToBeVisual: true, url: 'https://example.org/?app=ios',
  beforeParse(w) {
    w.ResizeObserver = class { observe() {} disconnect() {} }; w.scrollTo = () => {}; w.addEventListener('error', e => errors.push(e.message));
    Object.defineProperty(w, 'crypto', { value: webcrypto }); w.TextEncoder = TextEncoder; w.TextDecoder = TextDecoder;
    w.webkit = { messageHandlers: { lifeos: { postMessage: m => msgs.push(m) } } };
  } });
const w = dom.window, d = w.document;
(async () => {
  await new Promise(r => setTimeout(r, 60));
  assert.strictEqual(errors.length, 0, errors.join());
  assert(d.documentElement.classList.contains('embed'), 'embed class');
  assert(!d.getElementById('app').textContent.includes('Личная операционная система дня'), 'без повторного знакомства');
  assert.strictEqual(w.__lifeos.S.route, 'course', 'открывается «Курс»');
  assert(msgs.some(m => m.tab === 'course'), 'вкладка сообщена приложению');
  w.lifeosNative.tab('finance'); assert(msgs.some(m => m.tab === 'finance'));
  const n = w.lifeosNative.health({ '2026-12-06': { sleepHours: 7.2, steps: 8123, hrAvg: 71 } }, { steps: ['Mi Fitness'] });
  assert.strictEqual(n, 3);
  const h = JSON.parse(w.localStorage.getItem('lifeos')).health;
  assert.strictEqual(h.days['2026-12-06'].steps, 8123); assert.strictEqual(h.days['2026-12-06'].src.steps, 'native');
  assert.deepStrictEqual(JSON.stringify(h.syncs[0].names), JSON.stringify({ steps: ['Mi Fitness'] }));
  // ручное значение не перезаписывается
  w.__lifeos.putHealth && w.__lifeos.putHealth({ '2026-12-05': { steps: 100 } }, 'manual');
  console.log('EMBED iOS TESTS PASSED');
})().catch(e => { console.error(e); process.exit(1); });
