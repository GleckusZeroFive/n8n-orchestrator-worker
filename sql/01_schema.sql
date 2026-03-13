-- ============================================================
-- n8n Mini Orchestrator + Worker — Database Schema
-- Target: PostgreSQL 15+ / Supabase
-- ============================================================

-- 1. Session State — хранение состояния каждой пользовательской сессии
CREATE TABLE IF NOT EXISTS session_state (
    session_id    TEXT PRIMARY KEY,
    user_id       TEXT NOT NULL,
    intent        TEXT NOT NULL,
    status        TEXT NOT NULL DEFAULT 'pending'
                  CHECK (status IN ('pending', 'processing', 'success', 'missing_data', 'error')),
    params        JSONB NOT NULL DEFAULT '{}',
    result        JSONB,
    error_message TEXT,
    retry_count   INTEGER NOT NULL DEFAULT 0,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_session_state_user   ON session_state(user_id);
CREATE INDEX IF NOT EXISTS idx_session_state_status ON session_state(status);

-- 2. Options Catalog — справочник вариантов для поиска (mock data)
CREATE TABLE IF NOT EXISTS options_catalog (
    id          SERIAL PRIMARY KEY,
    name        TEXT NOT NULL,
    area        TEXT NOT NULL,
    max_guests  INTEGER NOT NULL DEFAULT 10,
    available   BOOLEAN NOT NULL DEFAULT TRUE,
    rating      NUMERIC(2,1),
    price_range TEXT CHECK (price_range IN ('low', 'medium', 'high')),
    tags        TEXT[]
);

CREATE INDEX IF NOT EXISTS idx_options_catalog_area ON options_catalog(area);

-- 3. Execution Log — журнал выполнения (logging / tracing)
CREATE TABLE IF NOT EXISTS execution_log (
    id            SERIAL PRIMARY KEY,
    session_id    TEXT REFERENCES session_state(session_id) ON DELETE CASCADE,
    workflow_name TEXT NOT NULL,
    step          TEXT NOT NULL,
    status        TEXT NOT NULL CHECK (status IN ('started', 'completed', 'failed')),
    payload       JSONB,
    error_detail  TEXT,
    executed_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_execution_log_session ON execution_log(session_id);
CREATE INDEX IF NOT EXISTS idx_execution_log_time    ON execution_log(executed_at);

-- 4. Функция автообновления updated_at
CREATE OR REPLACE FUNCTION update_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_session_state_updated
    BEFORE UPDATE ON session_state
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at();
