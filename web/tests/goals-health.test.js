// Цели, здоровье, извлечение памяти и цикл дня. Все данные в тесте вымышленные.
const { JSDOM } = require('jsdom');
const fs = require('fs'), path = require('path'), assert = require('assert');
const { webcrypto } = require('crypto');

const html = fs.readFileSync(path.join(__dirname, '../index.html'), 'utf8');
const errors = [];
const dom = new JSDOM(html, {
  runScripts: 'dangerously', pretendToBeVisual: true, url: 'https://lifeos.example/',
  beforeParse(w) {
    w.ResizeObserver = class { observe() {} disconnect() {} };
    w.scrollTo = () => {}; w.Element.prototype.scrollIntoView = () => {};
    w.addEventListener('error', e => errors.push(e.message));
    Object.defineProperty(w, 'crypto', { value: webcrypto });
    Object.assign(w, { TextEncoder, TextDecoder, TextDecoderStream, DecompressionStream, Response, Blob });
  },
});
const w = dom.window, d = w.document;
const fire = (el, type) => el.dispatchEvent(new w.Event(type, { bubbles: true }));
const click = sel => { const el = d.querySelector(sel); assert(el, 'no element ' + sel); el.dispatchEvent(new w.MouseEvent('click', { bubbles: true })); };
const clickText = txt => { const el = [...d.querySelectorAll('button,[data-go],[data-a]')].find(e => e.textContent.includes(txt)); assert(el, 'no button ' + txt); el.dispatchEvent(new w.MouseEvent('click', { bubbles: true })); };
const text = () => d.getElementById('app').textContent;
const set = (id, v) => { const el = d.getElementById(id); assert(el, 'no #' + id); el.value = v; fire(el, 'input'); fire(el, 'change'); };
const tick = (ms = 20) => new Promise(r => setTimeout(r, ms));
const store = () => JSON.parse(w.localStorage.getItem('lifeos'));
const pad = n => String(n).padStart(2, '0'), ds = x => x.getFullYear() + '-' + pad(x.getMonth() + 1) + '-' + pad(x.getDate());
const TODAY = ds(new Date()), Y = ds(new Date(Date.now() - 864e5));

(async () => {
  await tick(50);
  const L = w.__lifeos;

  // --- CSV из «Команд» ---
  const csv = L.parseHealthText('дата;сон;шаги;тренировки;пульс;покой\n2026-12-05;6,5;8 400;40;72;58\n06.12.2026;7,25;;;;61');
  assert.deepStrictEqual(Object.keys(csv), ['2026-12-05', '2026-12-06']);
  assert.strictEqual(csv['2026-12-05'].sleepHours, 6.5); assert.strictEqual(csv['2026-12-05'].steps, 8400);
  assert.strictEqual(csv['2026-12-06'].restingHr, 61); assert.strictEqual(csv['2026-12-06'].steps, null);
  assert.strictEqual(L.parseHealthText('[{"date":"2026-12-04","sleepHours":8,"steps":1000}]')['2026-12-04'].sleepHours, 8);

  // --- экспорт Apple Health: XML и ZIP (deflate, с лишними файлами в архиве) ---
  for (const f of ['export.xml', 'export.zip']) {
    const file = new File([fs.readFileSync(path.join(__dirname, 'fixtures', f))], f);
    const { rows, records } = await L.parseAppleHealthFile(file, '2026-10-01');
    assert(records > 10, f + ' records');
    assert.strictEqual(rows['2026-12-06'].steps, 6000, f + ': шаги iPhone+Watch не складываются');
    assert(Math.abs(rows['2026-12-07'].sleepHours - 31 / 6) < 0.01, f + ': сон с перекрытием = 5 ч 10 мин, InBed не считается: ' + rows['2026-12-07'].sleepHours);
    assert.strictEqual(rows['2026-12-07'].hrAvg, 70); assert.strictEqual(rows['2026-12-07'].restingHr, 64);
    assert.strictEqual(rows['2026-12-05'].workoutMin, 33);
    assert(!rows['2020-01-01'], 'старые записи отброшены');
  }

  // --- извлечение памяти ---
  const mem = L.extractMemory(`- Хочу выйти на доход 20 000 € в месяц.
- Каждый день встаю в 7:00.
- Не работаю после 21:00.
- Играю в шахматы по выходным.
- В 2019 году бегал марафоны.
- Живу в Варшаве.
- Хочу выйти на доход 20 000 € в месяц.`);
  assert.strictEqual(mem.chess, 1, 'шахматы пропущены');
  const kinds = Object.fromEntries(mem.items.map(x => [x.text.slice(0, 12), x.kind]));
  assert.strictEqual(mem.items.length, 5, 'дубликат убран');
  assert.strictEqual(kinds['Хочу выйти н'], 'goal'); assert.strictEqual(kinds['Каждый день '], 'habit');
  assert.strictEqual(kinds['Не работаю п'], 'constraint'); assert.strictEqual(kinds['Живу в Варша'], 'fact');
  const old = mem.items.find(x => x.text.includes('марафон')); assert(old.stale && !old.accept, 'старое помечено и не отмечено');
  const js = L.extractMemory(JSON.stringify([{ content: 'Тренируюсь три раза в неделю', updated_at: '2022-03-01T10:00:00Z' }, { content: 'Цель — выучить шахматы' }]));
  assert.strictEqual(js.items.length, 1); assert(js.items[0].stale.includes('старше полугода'));

  // --- онбординг ---
  d.getElementById('on').value = 'Тест'; d.getElementById('oa').checked = true; clickText('Начать');
  assert(text().includes('Цикл') || d.querySelector('.cycle'), 'cycle on today');
  assert(text().includes('нет данных') && !/\d+ ч \d+ мин/.test(text()), 'нет выдуманных данных здоровья');

  // --- направления → проверка → цели ---
  w.__lifeos.tab('more'); click('[data-go="goals"]'); clickText('Предложить по направлениям');
  assert(text().includes('Проверка') && text().includes('Личный доход в месяц') && !/GIDROK|каннабис|20 000/i.test(text()), 'generic proposals shown');
  assert(!/шахмат/i.test(text()), 'no chess');
  assert.strictEqual(Object.keys(store()).includes('goals'), false, 'ничего не сохранено до подтверждения');
  // правим текст и снимаем один пункт
  const ta = [...d.querySelectorAll('textarea[data-rv="text"]')].find(t => t.value.startsWith('Устойчивый'));
  ta.value = 'Устойчивый режим: подъём в 7:30'; fire(ta, 'change');
  const rid = ta.dataset.id; const cb = d.querySelector(`input[data-rv="accept"][data-id="${rid}"]`); cb.checked = false; fire(cb, 'change');
  clickText('Сохранить отмеченные');
  let G = store().goals.items;
  assert.strictEqual(G.length, 2, 'сохранены 2 из 3');
  assert(!G.some(g => g.title.startsWith('Устойчивый')), 'снятый пункт не сохранён');
  const sales = G.find(g => g.title.startsWith('Личный доход'));
  assert(sales.weekly.length === 1 && sales.metric.target === null, 'шаблон без чужих чисел');
  assert(!store().profile.settings.recoveryEnabled, 'трекер не включается шаблоном');
  assert(text().includes('НА ЭТОЙ НЕДЕЛЕ') && text().includes('Обновить доход за неделю'), 'goals screen');

  // ручная недельная отметка
  [...d.querySelectorAll('[data-a="wkInc"]')].find(b => b.closest('.card').textContent.includes('Личный доход')).dispatchEvent(new w.MouseEvent('click', { bubbles: true }));
  assert(text().includes('1 / 1'), 'manual weekly +1');

  // редактор цели: меняем число и добавляем действие
  [...d.querySelectorAll('[data-go="goal"]')].find(b => b.closest('.card') && b.closest('.card').textContent.includes('Личный доход')).dispatchEvent(new w.MouseEvent('click', { bubbles: true }));
  set('wt0', '25'); clickText('+ Ежедневное действие'); set('dt0', 'Пост о продукте'); set('de0', '20');
  clickText('Сохранить');
  G = store().goals.items; const s2 = G.find(g => g.title.startsWith('Личный доход'));
  assert.strictEqual(s2.weekly[0].target, 25); assert.strictEqual(s2.daily[0].title, 'Пост о продукте');

  // --- вчера: 1 из 4 задач ---
  // цели пользователя — это данные профиля (тестовые), а не шаблоны приложения
  { const st0 = store(); st0.goals.items.push(
    { id: 9001, title: 'Продажи', horizon: 'QUARTER', archived: false, metric: null, weekly: [], weekLog: {}, daily: [{ id: 1, title: '4 касания с потенциальными клиентами', min: '1 касание с клиентом', est: 60, main: true }, { id: 2, title: 'Обновить воронку', min: '', est: 10 }] },
    { id: 9002, title: 'Доход от продаж', horizon: 'YEAR', archived: false, metric: { name: 'Доход в этом месяце', unit: '€', target: 20000, current: null }, weekly: [], weekLog: {}, daily: [], progress: 0 });
    w.localStorage.setItem('lifeos', JSON.stringify(st0)); L.S.docs = st0; }
  const st = store(); st.tasks = { items: [1, 2, 3, 4].map(i => ({ id: i, title: 'Вчера ' + i, date: Y, priority: 2, energy: 2, estimateMin: 30, done: i === 1 })).concat([5, 6, 7, 8].map(i => ({ id: i, title: 'Работа ' + i, date: TODAY, priority: 2, energy: 2, estimateMin: 30, done: false }))) };
  w.localStorage.setItem('lifeos', JSON.stringify(st)); L.S.docs = st;

  // --- здоровье: ручной ввод плохого сна и высокого пульса покоя ---
  w.__lifeos.tab('more'); click('[data-go="health"]');
  assert(text().includes('не может сама читать Apple Health'), 'honest note');
  const base = {}; for (let i = 1; i <= 7; i++) base[ds(new Date(Date.now() - i * 864e5))] = { restingHr: 55 };
  set('hc', Object.entries(base).map(([k, v]) => k + ';;;;;' + v.restingHr).join('\n')); clickText('Импортировать текст');
  set('hd', TODAY); set('h_sleepHours', '5.2'); set('h_restingHr', '63'); clickText('Сохранить'); await tick();
  const hd = store().health.days[TODAY];
  assert.strictEqual(hd.src.sleepHours, 'manual'); assert.strictEqual(hd.sleepHours, 5.2);
  assert(text().includes('введено вручную') || text().includes('*'), 'source shown');
  // импорт не перезаписывает ручное
  set('hc', TODAY + ';8;;;;50'); clickText('Импортировать текст'); await tick();
  assert.strictEqual(store().health.days[TODAY].sleepHours, 5.2, 'manual kept');

  const adj = L.adjustFor(TODAY);
  assert(adj.minimum && adj.maxTasks === 3, 'minimum mode');
  assert(adj.reasons.some(r => r.includes('Сон 5,2 ч (введено вручную)')), 'sleep reason with source');
  assert(adj.reasons.some(r => r.includes('Пульс в покое 63 при обычных 55')), 'rhr reason');
  assert(adj.reasons.some(r => r.includes('Вчера выполнено 1 из 4')) && adj.factor === 0.85, 'yesterday reason');

  // ежедневные действия — короткие варианты
  const todayT = store().tasks.items.filter(t => t.date === TODAY && t.action);
  assert(todayT.length >= 4, 'actions created: ' + todayT.length);
  const touch = todayT.find(t => t.title === '1 касание с клиентом'); assert(touch && touch.actionMin && /короткий вариант/.test(touch.why), 'min variant with reason');

  // --- план: причины и минимум ---
  w.__lifeos.tab('plan');
  assert(text().includes('ПОСИЛЬНЫЙ МИНИМУМ') && text().includes('ПОЧЕМУ ПЛАН ТАКОЙ') && text().includes('Пульс в покое 63'), 'plan reasons');
  assert(text().includes('НЕ ПОМЕЩАЕТСЯ В ДЕНЬ') && text().includes('посильный минимум: сегодня только 3'), 'overflow reason');
  assert(text().includes('ИЗМЕНЕНИЯ ЗА ДЕНЬ') && text().includes('→ «1 касание с клиентом»: короткий вариант'), 'change log');
  clickText('Перенести на завтра');
  assert(store().tasks.items.some(t => t.date === ds(new Date(Date.now() + 864e5)) && /перенесено с/.test(t.why)), 'moved with reason');

  // хороший сон → полный вариант, с причиной в журнале
  w.__lifeos.tab('more'); click('[data-go="health"]'); set('hd', TODAY); set('h_sleepHours', '7.8'); set('h_restingHr', '55'); clickText('Сохранить');
  const full = store().tasks.items.find(t => t.date === TODAY && t.action && t.title === '4 касания с потенциальными клиентами');
  assert(full && !full.actionMin, 'back to full variant');

  // --- выполнение и вечерняя отметка ---
  Object.assign(w.__lifeos.S.ui, { planTab: 'all', taskFilter: 'today' }); w.__lifeos.tab('plan'); click('input[data-a="toggle"]'); w.__lifeos.S.ui.planTab = 'day'; click('[data-tab="today"]');
  click('.cycle button:nth-child(3)'); assert(text().includes('Вечерняя отметка') && text().includes('СДЕЛАНО СЕГОДНЯ ПО ЦЕЛЯМ'), 'evening');
  const inc = [...d.querySelectorAll('input[id^="wk_"]')][0]; inc.value = '3';
  const gm = [...d.querySelectorAll('input[id^="gm_"]')].find(i => i.closest('label').textContent.includes('Доход')); gm.value = '6200';
  clickText('Завершить день');
  G = store().goals.items; const inc2 = G.find(g => g.title.startsWith('Доход'));
  assert.strictEqual(inc2.metric.current, 6200); assert.strictEqual(inc2.progress, 31);
  assert(store()['day-' + TODAY].results.planned > 0, 'results stored');
  if (!(text().includes('ЦЕЛИ · ЭТА НЕДЕЛЯ') && /6\s200 из 20\s000/.test(text()))) { console.log(text().slice(0, 1500)); assert.fail('today digest'); }

  // --- импорт памяти через экран ---
  w.__lifeos.tab('more'); click('[data-go="mimport"]');
  set('mx', 'Ложусь спать около 1 ночи.\nНе пью кофе после 15:00.\nШахматы — люблю блиц.'); clickText('Извлечь и показать');
  assert(text().includes('Пропущено про шахматы: 1'), 'chess skipped note');
  const ks = d.querySelector('select[data-rv="kind"]'); ks.value = 'constraint'; fire(ks, 'change');
  clickText('Сохранить отмеченные');
  const M = store().memory.items; assert(M.some(m => m.category === 'CONSTRAINT' && m.content.includes('Ложусь')), 'kind changed by user');
  w.__lifeos.tab('plan'); assert(text().includes('ВАШИ ОГРАНИЧЕНИЯ') && text().includes('Не пью кофе'), 'constraints in plan');

  // локальный ассистент знает про цели
  w.__lifeos.tab('more'); click('[data-go="assistant"]'); clickText('Цели'); await tick();
  assert(text().includes('Личный доход'), 'assistant goals');

  assert.deepStrictEqual(errors, [], 'runtime errors: ' + errors);
  console.log('GOALS/HEALTH TESTS PASSED');
})().catch(e => { console.error('FAIL', e.stack || e.message, errors); process.exit(1); });
