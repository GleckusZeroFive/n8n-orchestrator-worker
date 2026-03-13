# Архитектура: n8n Mini Orchestrator + Worker

## Общий принцип

Система построена на паттерне **Orchestrator → Worker** с чётким разделением ответственности:

- **Orchestrator** (`orchestrator_test`) — единая точка входа, управление потоком, валидация, session state, routing, error handling.
- **Worker** (`search_worker_test`) — изолированная единица работы, ничего не знает об orchestrator, принимает generic JSON и возвращает generic JSON.

Связь между ними — через **Execute Workflow** node с определённым JSON-контрактом.

---

## Диаграмма потока данных

```
┌─────────────────────────────────────────────────────────────────────┐
│                       ORCHESTRATOR WORKFLOW                         │
│                                                                     │
│  [Webhook POST]                                                     │
│       │                                                             │
│       ▼                                                             │
│  [Parse Message] ── извлечение date, time, guests, location         │
│       │                                                             │
│       ▼                                                             │
│  [Detect Intent] ── определение intent (search_options)             │
│       │                                                             │
│       ▼                                                             │
│  [Validate Fields] ── проверка обязательных полей                   │
│       │                                                             │
│       ├── INVALID ──► [Format Missing Data] ──► [Save Session]      │
│       │                    ──► [Log] ──► [Respond 400]              │
│       │                                                             │
│       └── VALID ──► [Save Session status=processing]                │
│                          │                                          │
│                     [Log Start]                                     │
│                          │                                          │
│                   [Call Worker] ── retry x3, onError: errorOutput   │
│                      │        │                                     │
│                  success    error                                   │
│                      │        │                                     │
│              [Format OK]  [Format Error]                            │
│                  │              │                                    │
│          [Update Session] [Update Session]                          │
│                  │              │                                    │
│            [Log Success]  [Log Error]                               │
│                  │              │                                    │
│          [Respond 200]   [Respond 500]                              │
└─────────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────────┐
│                        WORKER WORKFLOW                               │
│                                                                     │
│  [Execute Workflow Trigger] ── принимает {session_id, intent, params}│
│       │                                                             │
│       ▼                                                             │
│  [Validate Input] ── проверка params.location                       │
│       │                                                             │
│       ▼                                                             │
│  [Query Catalog] ── SELECT FROM options_catalog                     │
│       │               WHERE area = ? AND max_guests >= ?            │
│       │               ORDER BY rating DESC LIMIT 3                  │
│       ▼                                                             │
│  [Format Results] ── {status, results[], count}                     │
└─────────────────────────────────────────────────────────────────────┘
```

---

## Разделение Orchestration и Worker логики

| Аспект | Orchestrator | Worker |
|--------|-------------|--------|
| Ответственность | Приём запроса, парсинг, валидация, routing, session management, error handling, response formatting | Выполнение конкретной бизнес-операции (поиск) |
| Знание о контексте | Знает о пользователе, сессии, intent | Получает только необходимые параметры |
| State management | Управляет `session_state` | Не трогает `session_state` |
| Error handling | Ловит ошибки worker, обновляет session, логирует | Возвращает ошибку в структурированном формате |
| Расширяемость | Добавление нового worker = один IF + один Execute Workflow | Каждый worker — независимый workflow |

---

## JSON-контракты

### Вход в систему (Webhook body)
```json
{
  "user_id": "10001",
  "message": "Найди варианты на завтра в 19:00 на двоих в центре"
}
```

### Orchestrator → Worker
```json
{
  "session_id": "sess_1710000000000_abc123",
  "intent": "search_options",
  "params": {
    "date": "2026-03-13",
    "time": "19:00",
    "guests": 2,
    "location": "center"
  }
}
```

### Worker → Orchestrator
```json
{
  "status": "success",
  "results": [
    {"name": "Гастробар \"Соль\"", "area": "center", "rating": 4.8, "price_range": "high", "max_guests": 10},
    {"name": "Суши-бар \"Токио\"", "area": "center", "rating": 4.7, "price_range": "high", "max_guests": 6},
    {"name": "Ресторан \"У Камина\"", "area": "center", "rating": 4.5, "price_range": "high", "max_guests": 8}
  ],
  "count": 3
}
```

---

## Session State

Каждый запрос создаёт запись в `session_state`:

1. **При валидном запросе**: INSERT со статусом `processing` → после worker обновление до `success` или `error`
2. **При невалидном запросе**: INSERT со статусом `missing_data` (worker не вызывается)

Таблица хранит:
- Входные параметры (`params` JSONB)
- Результат работы (`result` JSONB)
- Количество retry (`retry_count`)
- Текст ошибки (`error_message`)
- Временные метки создания и обновления

**Почему PostgreSQL, а не in-memory**: state переживает перезапуск n8n, доступен для аналитики, позволяет восстановить контекст при повторном запросе.

---

## Error Handling

### Уровни защиты:

1. **Валидация на входе** — если обязательные поля отсутствуют, worker не вызывается, сразу возвращается `missing_data`
2. **onError: continueErrorOutput** на Execute Workflow node — при ошибке worker данные идут во второй output (error branch)
3. **Retry** — 3 попытки с интервалом 3 секунды перед тем как признать ошибку
4. **Session update** — при любом исходе session_state обновляется до финального статуса
5. **Execution log** — каждый значимый шаг записывается в `execution_log`

### Обработка ошибок Worker:
- Worker может вернуть `{status: "error", ...}` — orchestrator обработает как business error
- Worker может упасть (timeout, crash) — n8n перехватит через onError

---

## Logging / Execution Journal

Таблица `execution_log` ведёт журнал выполнения:

```
session_id | workflow_name      | step         | status    | executed_at
-----------+-------------------+--------------+-----------+--------------------
sess_001   | orchestrator_test | call_worker  | started   | 2026-03-13 19:00:01
sess_001   | orchestrator_test | call_worker  | completed | 2026-03-13 19:00:02
sess_002   | orchestrator_test | validation   | failed    | 2026-03-13 19:01:00
sess_003   | orchestrator_test | call_worker  | started   | 2026-03-13 19:02:00
sess_003   | orchestrator_test | call_worker  | failed    | 2026-03-13 19:02:10
```

Позволяет:
- Трейсить всю цепочку по `session_id`
- Находить проблемные шаги
- Считать время выполнения
- Анализировать частоту ошибок

---

## Naming Convention

Строго по ТЗ:

| Объект | Название |
|--------|----------|
| Orchestrator workflow | `orchestrator_test` |
| Worker workflow | `search_worker_test` |
| Таблица сессий | `session_state` |
| Таблица каталога | `options_catalog` |
| Таблица логов | `execution_log` |
| Поля | `user_id`, `session_id`, `intent`, `date`, `time`, `guests`, `location`, `status` |
