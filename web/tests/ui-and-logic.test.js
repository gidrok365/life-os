const { JSDOM } = require('jsdom');
const fs = require('fs');
const assert = require('assert');
const { webcrypto } = require('crypto');

const html = fs.readFileSync('' + require('path').join(__dirname, '../index.html') + '', 'utf8');
const errors = [];
const dom = new JSDOM(html, {
  runScripts: 'dangerously', pretendToBeVisual: true, url: 'https://example.org/',
  beforeParse(w) {
    w.ResizeObserver = class { observe() {} disconnect() {} };
    w.scrollTo = () => {};
    w.addEventListener('error', e => errors.push(e.message));
    Object.defineProperty(w, 'crypto', { value: webcrypto });
    w.TextEncoder = TextEncoder; w.TextDecoder = TextDecoder;
    w.DecompressionStream = DecompressionStream; w.Response = Response; w.Blob = Blob;
  },
});
const w = dom.window, d = w.document;
const click = sel => { const el = d.querySelector(sel); assert(el, 'no element ' + sel); el.dispatchEvent(new w.MouseEvent('click', { bubbles: true })); };
const clickText = (txt) => { const el = [...d.querySelectorAll('button,[data-go],[data-a]')].find(e => e.textContent.includes(txt)); assert(el, 'no button ' + txt); el.dispatchEvent(new w.MouseEvent('click', { bubbles: true })); };
const setRange = (id, v) => { const el = d.getElementById(id); el.value = v; el.dispatchEvent(new w.Event('input', { bubbles: true })); };
const text = () => d.getElementById('app').textContent;

(async () => {
  await new Promise(r => setTimeout(r, 50));
  assert.deepStrictEqual(errors, [], 'script errors: ' + errors);
  const L = w.__lifeos;

  // логика
  const p = L.parseInput('Сегодня плохо спал, настроение четыре из десяти, нужно отправить коммерческое предложение и позвонить клиенту');
  assert.strictEqual(p.sleepQuality, 3); assert.strictEqual(p.mood, 4);
  assert.strictEqual(JSON.stringify(p.tasks), JSON.stringify(['Отправить коммерческое предложение', 'Позвонить клиенту']));
  assert.strictEqual(JSON.stringify(L.parseInput('Надо подготовить отчёт и презентацию, потом позвонить маме').tasks), JSON.stringify(['Подготовить отчёт и презентацию', 'Позвонить маме']));
  const q = L.parseInput('спал 6 часов, энергия 7, стресс 8 из 10, настроение 3 из 5');
  assert.strictEqual(q.sleepHours, 6); assert.strictEqual(q.energy, 7); assert.strictEqual(q.stress, 8); assert.strictEqual(q.mood, 6);
  assert(L.readiness({ sleepHours: 8, sleepQuality: 9, energy: 9, mood: 9, stress: 2 }) >= 75);
  assert(L.readiness({ sleepHours: 4.5, sleepQuality: 2, energy: 2, mood: 3, stress: 9 }) < 50);
  assert.strictEqual(L.readiness({}), null);
  const tasks = Array.from({ length: 10 }, (_, i) => ({ id: i + 1, title: 'T' + i, estimateMin: 60, priority: i ? 2 : 3, energy: i ? 2 : 3, done: false }));
  const plan = L.buildPlan(tasks, 'NORMAL', 540, 1140, 780, 480);
  assert.strictEqual(plan.blocks.find(b => b.k === 'task').id, 1);
  assert(plan.blocks.some(b => b.t === 'Обед') && plan.blocks.some(b => b.t === 'Перерыв') && plan.over.length);
  plan.blocks.reduce((a, b) => { assert(a.e <= b.s); return b; });
  const fx = [{ id: 1, title: 'Встреча', estimateMin: 60, priority: 2, energy: 2, done: false, fixed: true, startMin: 600 },
    { id: 2, title: 'A', estimateMin: 45, priority: 3, energy: 2, done: false }, { id: 3, title: 'B', estimateMin: 45, priority: 2, energy: 2, done: false }];
  const fp = L.buildPlan(fx, 'NORMAL', 540, 1140, 780, 480);
  assert.strictEqual(fp.blocks.find(b => b.id === 1).s, 600, 'fixed at 10:00');
  fp.blocks.reduce((a, b) => { assert(a.e <= b.s, 'overlap ' + JSON.stringify([a, b])); return b; });
  assert(L.safetyText('сильные судороги')); assert(L.safetyText('не хочу жить')); assert(!L.safetyText('позвонить клиенту'));

  // zip+crc: собственный архив читается собственным распаковщиком
  const z = L.zipOne('data.json', new TextEncoder().encode('{"a":1}'));
  const files = await L.unzip(z);
  assert.strictEqual(new TextDecoder().decode(files['data.json']), '{"a":1}');
  assert.strictEqual(L.CRC(new TextEncoder().encode('123456789')), 0xCBF43926);

  // UI: онбординг (локальный режим, без claude)
  assert(text().includes('Личная операционная система дня'), 'onboarding');
  d.getElementById('on').value = 'Кос';
  clickText('Начать'); assert(text().includes('Личная операционная'), 'consent required');
  d.getElementById('oa').checked = true; clickText('Начать');
  assert(text().includes('Кос') && text().includes('ГЛАВНОЕ СЕГОДНЯ'), 'today screen');
  assert(!text().includes('Вы не вошли в claude.ai'), 'no claude note on self-hosted');

  // утренний опрос
  clickText('Утренний опрос');
  assert(text().includes('Качество сна'));
  setRange('sh', 7.5); setRange('en', 8); setRange('mo', 7); setRange('stx', 3);
  clickText('Сохранить и построить план');
  assert(text().includes('Ёмкость дня'), 'plan after morning');

  // новая задача
  clickText('Новая задача'); d.getElementById('tt').value = 'Встреча с клиентом';
  d.getElementById('tdate').value = '2030-05-20'; d.getElementById('tdate').dispatchEvent(new w.Event('change', { bubbles: true }));
  d.getElementById('ttime').value = '14:30'; clickText('Сохранить');
  clickText('Все задачи'); clickText('Открытые'); assert(text().includes('Встреча с клиентом') && text().includes('в 14:30') && text().includes('20.05'), 'dated task');
  clickText('День');
  clickText('Новая задача'); d.getElementById('tt').value = 'Отправить КП';
  d.getElementById('ttime').value = '18:00';
  [...d.querySelectorAll('[data-n="priority"]')].find(b => b.textContent === 'Главная').dispatchEvent(new w.MouseEvent('click', { bubbles: true }));
  clickText('Сохранить');
  assert(text().includes('Отправить КП') && text().includes('главная'), 'task added');
  clickText('Принять план');
  click('input[data-a="toggle"]');
  assert(d.querySelector('.task.done'), 'task toggled');

  // быстрый ввод
  click('[data-tab="quick"]');
  d.getElementById('qt').value = 'Настроение 6, нужно позвонить клиенту';
  clickText('Разобрать'); assert(text().includes('Позвонить клиенту'));
  clickText('Подтвердить и сохранить'); assert(text().includes('Позвонить клиенту'), 'quick task in plan');

  // дневник
  click('[data-tab="journal"]'); clickText('Новая запись');
  d.getElementById('jt').value = 'Тестовая запись дня'; clickText('Сохранить');
  assert(text().includes('Тестовая запись дня'), 'journal saved');

  // ещё → разделы
  for (const [r, must] of [['state', 'СОСТАВЛЯЮЩИЕ'], ['analytics', 'САМОЧУВСТВИЕ'], ['recovery', 'ОТ ЧЕГО'], ['goals', 'Новая цель'], ['assistant', 'Локальный алгоритм'], ['memory', 'НОВЫЙ ФАКТ'], ['settings', 'РЕЗЕРВНАЯ КОПИЯ'], ['health', 'ВВЕСТИ ВРУЧНУЮ'], ['mimport', 'Извлечь и показать']]) {
    click('[data-tab="more"]'); click(`[data-go="${r}"]`); assert(text().includes(must), r);
  }
  // восстановление
  click('[data-tab="more"]'); click('[data-go="recovery"]'); clickText('Включить трекер');
  assert(text().includes('дней подряд'));
  d.getElementById('sy_SEIZURE').checked = true; d.getElementById('sy_SEIZURE').dispatchEvent(new w.Event('change', { bubbles: true }));
  assert(text().includes('Сначала — медицинская помощь'), 'safety alert');
  // ассистент локально
  click('[data-tab="more"]'); click('[data-go="assistant"]');
  [...d.querySelectorAll('[data-a="askq"]')][1].dispatchEvent(new w.MouseEvent('click', { bubbles: true }));
  await new Promise(r => setTimeout(r, 30));
  assert(text().includes('Индекс готовности'), 'local reply');
  d.getElementById('aq').value = 'запомни, что я не пью кофе после обеда'; clickText('Отправить');
  await new Promise(r => setTimeout(r, 30));
  click('[data-tab="more"]'); click('[data-go="memory"]'); assert(text().includes('не пью кофе'), 'memory');

  // персистентность в localStorage
  const saved = JSON.parse(w.localStorage.getItem('lifeos'));
  assert(saved.tasks.items.length === 3 && Object.keys(saved).some(k => k.startsWith('journal-')), 'persisted');
  assert.deepStrictEqual(errors, [], 'runtime errors: ' + errors);
  console.log('ALL WEB TESTS PASSED');
})().catch(e => { console.error('FAIL', e.message, errors); process.exit(1); });
