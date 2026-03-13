# Тест-кейсы: n8n Mini Orchestrator + Worker

## Как тестировать

Все тесты выполняются через POST-запрос к Webhook orchestrator.

**URL (при локальном n8n):**
```
POST http://localhost:5678/webhook/orchestrator
Content-Type: application/json
```

**Через curl:**
```bash
curl -X POST http://localhost:5678/webhook/orchestrator \
  -H "Content-Type: application/json" \
  -d '{"user_id":"10001","message":"Найди варианты на завтра в 19:00 на двоих в центре"}'
```

---

## Тест 1: success — полный запрос с валидными данными

### Запрос
```json
{
  "user_id": "10001",
  "message": "Найди варианты на завтра в 19:00 на двоих в центре"
}
```

### Ожидаемый ответ (HTTP 200)
```json
{
  "status": "success",
  "intent": "search_options",
  "session_id": "sess_...",
  "results": [
    {
      "name": "Гастробар \"Соль\"",
      "area": "center",
      "rating": 4.8,
      "price_range": "high",
      "max_guests": 10
    },
    {
      "name": "Суши-бар \"Токио\"",
      "area": "center",
      "rating": 4.7,
      "price_range": "high",
      "max_guests": 6
    },
    {
      "name": "Ресторан \"У Камина\"",
      "area": "center",
      "rating": 4.5,
      "price_range": "high",
      "max_guests": 8
    }
  ],
  "message": "Найдено 3 варианта"
}
```

### Что проверяем
- `status` = `"success"`
- `intent` = `"search_options"`
- `session_id` начинается с `"sess_"`
- `results` содержит не более 3 объектов
- Все варианты из `area: "center"` с `max_guests >= 2`
- Результаты отсортированы по `rating` DESC
- В `session_state` создана запись со `status = "success"` и заполненным `result`
- В `execution_log` есть записи: `call_worker/started` и `call_worker/completed`

---

## Тест 2: missing_data — неполный запрос без обязательных полей

### Запрос
```json
{
  "user_id": "10002",
  "message": "Найди что-нибудь"
}
```

### Ожидаемый ответ (HTTP 400)
```json
{
  "status": "missing_data",
  "intent": "search_options",
  "missing_fields": ["date", "guests", "location"],
  "message": "Недостаточно данных для поиска"
}
```

### Что проверяем
- `status` = `"missing_data"`
- `intent` = `"search_options"`
- `missing_fields` содержит названия отсутствующих полей
- Worker **НЕ вызывается** — валидация останавливает поток до вызова worker
- В `session_state` создана запись со `status = "missing_data"`
- В `execution_log` есть запись: `validation/failed`

---

## Тест 3: error — ошибка выполнения worker

### Способ воспроизведения
Для воспроизведения ошибки worker нужно **один из вариантов**:

1. **Деактивировать** workflow `search_worker_test` (toggle off)
2. **Отключить** PostgreSQL credentials в worker (поменять пароль на неверный)
3. **Удалить** таблицу `options_catalog` временно

### Запрос
```json
{
  "user_id": "10003",
  "message": "Найди варианты на завтра в 20:00 на троих в центре"
}
```

### Ожидаемый ответ (HTTP 500)
```json
{
  "status": "error",
  "intent": "search_options",
  "session_id": "sess_...",
  "message": "Worker execution failed",
  "error_detail": "The workflow was not found..."
}
```

### Что проверяем
- `status` = `"error"`
- `intent` = `"search_options"`
- `session_id` присутствует (сессия была создана ДО вызова worker)
- `message` содержит описание ошибки
- `error_detail` содержит техническую информацию
- В `session_state` запись обновлена до `status = "error"`, `error_message` заполнен
- В `execution_log` есть записи: `call_worker/started` и `call_worker/failed`
- Retry срабатывает 3 раза перед финальной ошибкой

---

## Проверка данных в PostgreSQL

### Проверка session_state после всех тестов
```sql
SELECT session_id, user_id, intent, status, error_message, created_at
FROM session_state
ORDER BY created_at DESC
LIMIT 10;
```

Ожидаемый результат: 3 записи с разными статусами (`success`, `missing_data`, `error`).

### Проверка execution_log
```sql
SELECT session_id, workflow_name, step, status, error_detail, executed_at
FROM execution_log
ORDER BY executed_at DESC
LIMIT 20;
```

Ожидаемый результат:
- Тест 1: 2 записи (`call_worker/started`, `call_worker/completed`)
- Тест 2: 1 запись (`validation/failed`)
- Тест 3: 2 записи (`call_worker/started`, `call_worker/failed`)
