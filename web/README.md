# LIFE OS — веб-версия (`web/index.html`)

Один самодостаточный HTML-файл без сборки. Опубликован как приватный артефакт claude.ai и работает на iPhone через «На экран „Домой“».

## Устройство

- **Хранилище** — capability `db` артефакта claude.ai. Коллекция `data/users/<id>` приватна для каждого пользователя. Без входа — `localStorage`.
  Документы:
  - `profile` → `{settings:{name, dayStart, dayEnd, lunch, recoveryEnabled, recoveryLabel, recoveryStart, aiConsent, aiJournal, aiRecovery, onboarded}}`
  - `day-YYYY-MM-DD` → `{checkin:{…поля CheckIn из Android}, recovery:{craving, lapse, triggers, symptoms[], note}, recs:[{text, source, reaction}]}`
  - `tasks` → `{items:[TaskItem]}`. Поля как в Android + `fixed: true`, когда пользователь задал время (`startMin`).
  - `journal-YYYY-MM` → `{entries:[JournalEntry]}`
  - `goals`, `memory`, `chat` → `{items|messages:[…]}`
- **ИИ** — capability `sample`: Claude через аккаунт пользователя, без API-ключа. Нужно согласие (`aiConsent`). Дневник и восстановление уходят только при отдельных флагах.
- **Логика** перенесена из Android (`app/src/main/java/com/lifeos/personal/domain/`):
  - `readiness`, `modeOf`, `recommendations`;
  - `buildPlan` — плюс **закреплённые по времени задачи**: блоки `fixed` ставятся первыми, остальные задачи обходят их через `free()`;
  - `parseInput` (= VoiceParser), `safetyText` / `safetySym`, `patterns`, `localReply`, `context` (= ContextBuilder).
- **Резервная копия `.lifeos`** совместима с Android в обе стороны:
  - формат: `LIFEOS1` | salt 16 | iv 12 | AES-GCM(PBKDF2-SHA256, 120 000);
  - внутри ZIP с `data.json` в формате `Codec` из `BackupManager.kt`;
  - распаковка через `DecompressionStream('deflate-raw')`, упаковка — stored-ZIP с CRC32.
- **Экраны** — объект `V` (функции, возвращающие HTML). Действия — объект `A`, события через `data-a`, `data-go`, `data-tab`.
  Маршруты: `today, morning, evening, plan, task, journal, jnew, quick, more, state, analytics, recovery, goals, goal, assistant, memory, settings`.

## Что есть в вебе, но ещё нет в Android

- Произвольная дата задачи (календарь) и закреплённое время начала.
- ИИ без API-ключа (через claude.ai).

## Тесты

Логика и UI проверены в jsdom:
- парсер, план, в том числе закреплённое время без пересечений;
- безопасность;
- CRC/ZIP;
- совместимость `.lifeos` с форматом Android;
- проход по всем экранам.
