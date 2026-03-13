# n8n Mini Orchestrator + Worker

Модульная AI/automation-система на n8n с разделением orchestration и worker логики, хранением session state в PostgreSQL (Supabase) и структурированными JSON-контрактами.

---

## Структура проекта

```
├── README.md                         # Этот файл
├── .env.example                      # Пример env-переменных
├── workflows/
│   ├── orchestrator_test.json        # Главный orchestration workflow
│   └── search_worker_test.json       # Worker workflow (поиск)
├── sql/
│   ├── 01_schema.sql                 # SQL schema (3 таблицы)
│   └── 02_seed_data.sql              # Mock-данные для options_catalog
└── docs/
    ├── architecture.md               # Детальное архитектурное описание
    ├── test_cases.md                 # 3 тест-кейса (success, missing_data, error)
    └── test_results.json             # Реальные результаты прогона тестов
```

---

## Быстрый старт (инструкция по развёртыванию)

### Шаг 1: Подготовка базы данных (Supabase)

1. Создайте проект на [supabase.com](https://supabase.com)
2. Откройте **SQL Editor**
3. Выполните скрипт `sql/01_schema.sql` — создаст 3 таблицы:
   - `session_state` — хранение состояния сессий
   - `options_catalog` — справочник вариантов для поиска
   - `execution_log` — журнал выполнения (logging)
4. Выполните скрипт `sql/02_seed_data.sql` — заполнит `options_catalog` 7 записями

### Шаг 2: Настройка n8n

1. Установите n8n (если ещё не установлен):
   ```bash
   npm install -g n8n
   n8n start
   ```
2. Откройте n8n UI: `http://localhost:5678`

### Шаг 3: Создание PostgreSQL Credentials в n8n

1. **Settings** → **Credentials** → **Add Credential** → **Postgres**
2. Заполните параметры подключения из `.env.example`:
   - Host: `db.xxxxxxxxxxxxx.supabase.co` (из Supabase Dashboard → Settings → Database)
   - Port: `5432`
   - Database: `postgres`
   - User: `postgres`
   - Password: `ваш пароль Supabase`
3. **Имя credential**: `Supabase PostgreSQL`
4. Нажмите **Test Connection** → **Save**

### Шаг 4: Импорт Workflow

1. **Импортируйте Worker** первым:
   - В n8n: **Add Workflow** → **Import from file** → выберите `workflows/search_worker_test.json`
   - Откройте workflow → в каждой Postgres-ноде выберите credential `Supabase PostgreSQL`
   - **Сохраните** workflow

2. **Импортируйте Orchestrator**:
   - **Add Workflow** → **Import from file** → выберите `workflows/orchestrator_test.json`
   - Откройте workflow → в каждой Postgres-ноде выберите credential `Supabase PostgreSQL`
   - В ноде **Call Worker** → выберите workflow `search_worker_test` из списка
   - **Сохраните** и **активируйте** workflow (toggle Active)

### Шаг 5: Тестирование

```bash
# Тест 1: success — полный запрос
curl -X POST http://localhost:5678/webhook/orchestrator \
  -H "Content-Type: application/json" \
  -d '{"user_id":"10001","message":"Найди варианты на завтра в 19:00 на двоих в центре"}'

# Тест 2: missing_data — неполный запрос
curl -X POST http://localhost:5678/webhook/orchestrator \
  -H "Content-Type: application/json" \
  -d '{"user_id":"10002","message":"Найди что-нибудь"}'

# Тест 3: error — деактивируйте search_worker_test, затем:
curl -X POST http://localhost:5678/webhook/orchestrator \
  -H "Content-Type: application/json" \
  -d '{"user_id":"10003","message":"Найди варианты на завтра в 20:00 на троих в центре"}'
```

Подробные ожидаемые ответы — см. `docs/test_cases.md`.

---

## Описание логики Orchestrator Workflow

**Имя**: `orchestrator_test`

Последовательность нод:

| # | Нода | Тип | Описание |
|---|------|-----|----------|
| 1 | Webhook | Webhook | POST `/orchestrator`, принимает `{user_id, message}` |
| 2 | Parse Message | Code | Извлекает параметры из текста: date, time, guests, location |
| 3 | Detect Intent | Code | Определяет intent по ключевым словам (search_options, book, cancel) |
| 4 | Validate Fields | Code | Проверяет наличие обязательных полей: date, guests, location |
| 5 | IF Valid | IF | Ветвление: valid → основной поток, invalid → missing_data |
| 6 | Save Session | Postgres | INSERT в `session_state` со статусом `processing` |
| 7 | Log Start | Postgres | INSERT в `execution_log` (step: call_worker, status: started) |
| 8 | Call Worker | Execute Workflow | Вызов `search_worker_test` с retry x3 и onError: continueErrorOutput |
| 9a | Format Success Response | Code | Формирует JSON ответ status=success |
| 9b | Format Error Response | Code | Формирует JSON ответ status=error |
| 10 | Update Session | Postgres | UPDATE `session_state` до финального статуса |
| 11 | Log End | Postgres | INSERT в `execution_log` (completed/failed) |
| 12 | Respond to Webhook | Respond | Возвращает JSON (200/400/500) |

**Missing Data ветка** (IF → false): Format Missing Data → Save Missing Session → Log Missing Data → Respond Missing Data (400).

---

## Описание логики Worker Workflow

**Имя**: `search_worker_test`

| # | Нода | Тип | Описание |
|---|------|-----|----------|
| 1 | Execute Workflow Trigger | Trigger | Принимает `{session_id, intent, params}` от orchestrator |
| 2 | Validate Input | Code | Проверяет наличие params.location |
| 3 | Query Catalog | Postgres | SELECT из `options_catalog` WHERE area + max_guests, ORDER BY rating DESC, LIMIT 3 |
| 4 | Format Results | Code | Формирует `{status, results, count}` |

Worker **не знает** об orchestrator — принимает generic JSON и возвращает generic JSON. Это обеспечивает изоляцию и переиспользуемость.

---

## Форматы ответов

### success (HTTP 200)
```json
{
  "status": "success",
  "intent": "search_options",
  "session_id": "sess_001",
  "results": [
    {"name": "Option A", "area": "Center"},
    {"name": "Option B", "area": "Center"}
  ],
  "message": "Найдено 2 варианта"
}
```

### missing_data (HTTP 400)
```json
{
  "status": "missing_data",
  "intent": "search_options",
  "missing_fields": ["date", "guests"],
  "message": "Недостаточно данных для поиска"
}
```

### error (HTTP 500)
```json
{
  "status": "error",
  "intent": "search_options",
  "session_id": "sess_001",
  "message": "Worker execution failed",
  "error_detail": "Connection timeout"
}
```

---

## Минимальные технические требования (чеклист)

| # | Требование | Статус | Реализация |
|---|-----------|--------|------------|
| 1 | Минимум 2 отдельных workflow | Done | `orchestrator_test` + `search_worker_test` |
| 2 | Разделение orchestration и worker logic | Done | Orchestrator: routing/validation/session. Worker: бизнес-логика поиска |
| 3 | Structured JSON обмен данными | Done | Чёткие JSON-контракты (см. docs/architecture.md) |
| 4 | Чёткий contract между flow | Done | Orchestrator→Worker: `{session_id, intent, params}`. Worker→Orchestrator: `{status, results, count}` |
| 5 | Персистентный session state | Done | Таблица `session_state` в PostgreSQL/Supabase |
| 6 | Базовая валидация входных данных | Done | Нода Validate Fields проверяет date, guests, location |
| 7 | Обработка ошибок | Done | 3 уровня: validation, onError, session update |
| 8 | Retry (хотя бы на уровне идеи) | Done | Execute Workflow node: retryOnFail=true, maxTries=3, waitBetweenTries=3000ms |
| 9 | Logging / execution journal | Done | Таблица `execution_log` — каждый шаг записывается |
| 10 | Читаемые workflow + naming | Done | Naming convention из ТЗ: orchestrator_test, search_worker_test, session_state, options_catalog |
| 11 | Понятная техническая документация | Done | README + docs/architecture.md + docs/test_cases.md |

---

## Env-переменные

См. `.env.example`. Необходимо:
- PostgreSQL connection данные от Supabase
- n8n (стандартная установка, localhost:5678)

---

## Naming Convention

| Объект | Имя |
|--------|-----|
| Orchestrator workflow | `orchestrator_test` |
| Worker workflow | `search_worker_test` |
| Таблица сессий | `session_state` |
| Таблица каталога | `options_catalog` |
| Таблица логов | `execution_log` |
| Поля | `user_id`, `session_id`, `intent`, `date`, `time`, `guests`, `location`, `status` |

---

## Результаты тестирования

Все 3 теста пройдены. Дата прогона: **2026-03-12**.

| Тест | HTTP | Статус | Описание |
|------|------|--------|----------|
| Test 1 — success | 200 | `success` | 3 результата из `center`, отсортированы по rating DESC |
| Test 2 — missing_data | 400 | `missing_data` | Worker не вызван, `missing_fields: [date, guests, location]` |
| Test 3 — error | 500 | `error` | Worker упал (таблица отключена), retry ×3, session обновлена |

Подробные ответы — `docs/test_results.json`.

---

## Архитектурные решения

### Почему Orchestrator и Worker разделены

Orchestrator отвечает за **управление потоком**: приём запроса, парсинг, валидацию, сохранение сессии, маршрутизацию, обработку ошибок, финальный ответ. Worker отвечает только за **бизнес-логику поиска**. Такое разделение позволяет:
- добавлять новые worker-ы (бронирование, отмена) без изменения orchestrator
- тестировать worker-ы изолированно
- менять реализацию поиска без риска сломать роутинг

### Как организован session state

Каждый входящий запрос создаёт запись в `session_state` ещё до вызова worker. Это гарантирует: даже при падении worker — сессия зафиксирована. После завершения запись обновляется до `success`, `missing_data` или `error`. Хранение в PostgreSQL (Supabase) обеспечивает персистентность между перезапусками n8n.

### Как сделан error handling

Три уровня защиты:
1. **Валидация** — если нет date/guests/location, возвращаем 400 без вызова worker
2. **onError: continueErrorOutput** на Call Worker — ошибки уходят в отдельную ветку, не роняют весь flow
3. **Retry ×3** — попытки перед признанием ошибки

При любом исходе session_state обновляется и в execution_log добавляется финальная запись.
