// Сценарий: цель (данные профиля) → показатели → главное действие → фиксация результата → недельный обзор → перезагрузка.
const { JSDOM } = require('jsdom');
const fs = require('fs');
const path = require('path');
const assert = require('assert');
const { webcrypto } = require('crypto');

const html = fs.readFileSync(path.join(__dirname, '../index.html'), 'utf8');
function open(storage) {
  const errors = [];
  const dom = new JSDOM(html, {
    runScripts: 'dangerously', pretendToBeVisual: true, url: 'https://example.org/',
    beforeParse(w) {
      w.ResizeObserver = class { observe() {} disconnect() {} };
      w.scrollTo = () => {};
      w.addEventListener('error', e => errors.push(e.message));
      Object.defineProperty(w, 'crypto', { value: webcrypto });
      w.TextEncoder = TextEncoder; w.TextDecoder = TextDecoder;
      if (storage) w.localStorage.setItem('lifeos', storage);
    },
  });
  return { dom, w: dom.window, d: dom.window.document, errors };
}
const H = ({ w, d }) => ({
  click(sel) { const el = d.querySelector(sel); assert(el, 'no element ' + sel); el.dispatchEvent(new w.MouseEvent('click', { bubbles: true })); },
  clickText(t) { const el = [...d.querySelectorAll('button,[data-go],[data-a]')].find(e => e.textContent.includes(t)); assert(el, 'no button ' + t); el.dispatchEvent(new w.MouseEvent('click', { bubbles: true })); },
  set(id, v) { const el = d.getElementById(id); assert(el, 'no field ' + id); el.value = v; },
  text: () => d.getElementById('app').textContent.replace(/[  ]/g, ' '),
});
const wait = ms => new Promise(r => setTimeout(r, ms));

(async () => {
  let A = open(); await wait(50);
  assert.strictEqual(A.errors.length, 0, A.errors.join());
  let h = H(A), L = A.w.__lifeos;
  // онбординг
  h.set('on', 'Тест'); A.d.getElementById('oa').checked = true; h.click('[data-a="onboard"]');
  assert(h.text().includes('Сегодня'), 'today screen');
  assert(h.text().includes('Главное пока не выбрано'), 'honest empty main');
  assert(!/300 000|GIDROK|20 000/.test(h.text()), 'no hardcoded personal data');

  // нижняя навигация: 4 раздела + быстрый ввод
  ['course', 'week', 'sources', 'today'].forEach(t => { h.click(`nav [data-tab="${t}"]`); assert(A.d.querySelector(`nav [data-tab="${t}"]`).classList.contains('on'), 'tab on ' + t); });

  // 1. цель как данные профиля
  h.click('nav [data-tab="course"]'); h.clickText('Настроить цель');
  h.set('cs_t', 'GIDROK'); h.set('cs_v', '300000'); h.set('cs_u', 'грн'); h.set('cs_c', '120000'); h.set('cs_p', 'Сайт и реклама\nНовый модуль');
  h.click('[data-a="saveCourse"]');
  assert(h.text().includes('GIDROK') && h.text().includes('300 000 грн'), 'goal saved: ' + h.text().slice(0, 300));
  assert(h.text().includes('Прогноза нет'), 'forecast hidden without data');
  assert(h.text().includes('Фактов пока нет'), 'empty facts');

  // 2. события из быстрого ввода → проверка → факты
  h.click('nav [data-tab="today"]');
  h.set('qt0', 'Пришла заявка от Петренко. Срочно перезвонить поставщику. Сделал замер на объекте.');
  h.click('[data-a="quickGo"]');
  const p = L.S.ui.parsed;
  assert.strictEqual(p.biz.length, 1); assert.strictEqual(p.biz[0].type, 'lead'); assert.strictEqual(p.biz[0].client, 'Петренко');
  assert.strictEqual(JSON.stringify(p.urgent), JSON.stringify(['Перезвонить поставщику']));
  assert.strictEqual(p.work.length, 1);
  h.click('[data-a="applyQ"]');
  assert.strictEqual(L.facts().length, 1); assert.strictEqual(L.facts()[0].lead, 1); assert.strictEqual(L.facts()[0].status, 'confirmed');

  // срочное становится главным, рядом — заявка
  const today = (() => { const x = new Date(); return x.getFullYear() + '-' + String(x.getMonth() + 1).padStart(2, '0') + '-' + String(x.getDate()).padStart(2, '0'); })();
  let C = L.candidates(today);
  assert.strictEqual(C[0].title, 'Перезвонить поставщику'); assert(C.some(c => c.key === 'lead:1:contact'));
  assert(h.text().includes('ГЛАВНОЕ СЕЙЧАС') && h.text().includes('Перезвонить поставщику') && h.text().includes('Почему'));
  // «Помешало» → главное пересчитывается на заявку
  h.click('[data-a="fBlock"]'); h.clickText('Срочная работа');
  assert(h.text().includes('Связаться по заявке №1'), 'main recomputed');
  // «Начать» и «Сделано» для действия воронки → форма результата → подтверждённый факт
  h.click('[data-a="fStart"]'); assert(h.text().includes('В работе с'));
  h.click('[data-a="fDone"]'); h.click('[data-a="fRes"]');
  assert(L.facts().some(f => f.type === 'contact' && f.lead === 1 && f.source === 'action'), 'contact fact');

  // 3. денежный факт с суммой — «предположено», вопрос на подтверждение; КП ≠ заказ
  L.commitBiz(L.parseBiz('Отправил КП по заявке 1 на 180 тыс грн'), 'Отправил КП по заявке 1 на 180 тыс грн');
  const kp = L.facts().find(f => f.type === 'kp'); assert.strictEqual(kp.amount, 180000); assert.strictEqual(kp.lead, 1);
  assert.strictEqual(L.bizSummary(L.bizGoal(), today).F.c.order, undefined, 'КП не заказ');
  L.commitBiz(L.parseBiz('Маржа по заказу 1 — 95 000 грн'), 'Маржа по заказу 1 — 95 000 грн');
  const mg = L.facts().find(f => f.type === 'margin'); assert.strictEqual(mg.status, 'assumed');
  let S1 = L.bizSummary(L.bizGoal(), today); assert.strictEqual(S1.margin, 0); assert.strictEqual(S1.pendMoney, 95000);
  L.render(); h.click('nav [data-tab="today"]');
  assert(h.text().includes('Сумма верна'), 'ask shown');
  const askBtn = [...A.d.querySelectorAll('[data-a="askYes"]')].find(b => b.closest('.ask').textContent.includes('маржа'));
  askBtn.dispatchEvent(new A.w.MouseEvent('click', { bubbles: true }));
  S1 = L.bizSummary(L.bizGoal(), today); assert.strictEqual(S1.margin, 95000); assert.strictEqual(S1.profit, 95000 - 120000); assert.strictEqual(S1.gap, 300000 + 25000);
  // ссылка без номера → вопрос о привязке
  L.commitBiz(L.parseBiz('Отправил КП по заявке 2 на 50 тыс'), 'Отправил КП по заявке 2 на 50 тыс');
  L.commitBiz(L.parseBiz('Подписали договор с Ивановым'), 'Подписали договор с Ивановым');
  assert(L.asks().some(a => a.kind === 'link' && /Связать с заявкой №2/.test(a.q)), 'link ask ' + JSON.stringify(L.asks()));
  const la = L.asks().find(a => a.kind === 'link'); L.A.askYes({ dataset: { id: String(la.id) } });
  assert.strictEqual(L.facts().find(f => f.type === 'order').lead, 2);
  assert.strictEqual(L.facts().find(f => f.type === 'order').status, 'confirmed');
  // исправление факта сохраняет историю и исходный текст
  L.updateFact(mg.id, { amount: 90000 }, 'исправлено вами');
  const mg2 = L.facts().find(f => f.id === mg.id); assert.strictEqual(mg2.history.length >= 1, true); assert(mg2.raw.includes('95 000'));

  // 4. курс показывает воронку и цепочку
  h.click('nav [data-tab="course"]');
  assert(h.text().includes('Чистая прибыль') && h.text().includes('Разрыв с целью') && h.text().includes('ЦЕПОЧКА'));
  assert(h.text().includes('Для узкого места нужно'), 'bottleneck honest');

  // 5. недельный обзор: факты отдельно от предположений
  h.click('nav [data-tab="week"]');
  assert(h.text().includes('НАБЛЮДАЕМЫЕ ФАКТЫ') && h.text().includes('ПРЕДПОЛОЖЕНИЯ — НЕ ДОКАЗАНО'));
  assert(/Главных действий: выбрано \d+, сделано 1, помешало 1/.test(h.text()), 'week facts: ' + h.text());
  assert(h.text().includes('Сделано вне плана: 1'), 'out-of-plan counted');

  // 6. источники: честные статусы
  h.click('nav [data-tab="sources"]');
  assert(h.text().includes('не подключено') && !/Синхронизировано/.test(h.text()));
  // календарь .ics → события в «Сегодня» и плане
  const t = today.replace(/-/g, '');
  const r = L.importICS(`BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:a\nDTSTART:${t}T230000\nDTEND:${t}T233000\nSUMMARY:Созвон с прорабом\nEND:VEVENT\nEND:VCALENDAR`, 'cal.ics');
  assert.strictEqual(r.today, 1); assert.strictEqual(L.eventTasks(today)[0].fixed, true);
  // выключенный источник не входит в расчёт
  const chkSrc = A.d.querySelector('[data-a="srcTog"][data-k="manual"]');
  chkSrc.checked = false; L.A.srcTog(chkSrc);
  assert.strictEqual(L.funnel('2000-01-01', today).c.lead, undefined, 'source off');
  chkSrc.checked = true; L.A.srcTog(chkSrc);
  assert.strictEqual(L.funnel('2000-01-01', today).c.lead, 1);

  // 7. перезагрузка — всё на месте
  const saved = A.w.localStorage.getItem('lifeos');
  const B = open(saved); await wait(50); assert.strictEqual(B.errors.length, 0, B.errors.join());
  const LB = B.w.__lifeos, hb = H(B);
  assert.strictEqual(LB.facts().length, L.facts().length); assert.strictEqual(LB.bizGoal().title, 'GIDROK');
  hb.click('nav [data-tab="week"]'); assert(hb.text().includes('сделано 1'));
  hb.click('nav [data-tab="today"]'); assert(hb.text().includes('Что изменилось') || hb.text().includes('без изменений'));
  assert(hb.text().includes('ГЛАВНОЕ СЕЙЧАС'));
  // шаблоны направлений без личных данных
  assert(!JSON.stringify(LB.directionProposals()).match(/GIDROK|каннабис|20 000/i));
  console.log('course scenario: PASS');
})().catch(e => { console.error(e); process.exit(1); });
