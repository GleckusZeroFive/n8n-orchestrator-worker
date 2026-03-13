-- ============================================================
-- n8n Mini Orchestrator + Worker — Seed Data
-- Mock-данные для таблицы options_catalog
-- ============================================================

INSERT INTO options_catalog (name, area, max_guests, available, rating, price_range, tags) VALUES
('Ресторан "У Камина"',    'center', 8,   TRUE,  4.5, 'high',   ARRAY['романтика', 'живая музыка']),
('Кафе "Берёзка"',         'center', 4,   TRUE,  4.2, 'medium', ARRAY['уютное', 'завтраки']),
('Бар "Лофт"',             'center', 12,  TRUE,  3.9, 'medium', ARRAY['коктейли', 'вечеринки']),
('Пиццерия "Маргарита"',   'north',  6,   TRUE,  4.0, 'low',    ARRAY['пицца', 'семейное']),
('Суши-бар "Токио"',       'center', 6,   TRUE,  4.7, 'high',   ARRAY['японская кухня', 'суши']),
('Столовая "Домашняя"',    'south',  20,  TRUE,  3.5, 'low',    ARRAY['бизнес-ланч', 'быстро']),
('Гастробар "Соль"',       'center', 10,  TRUE,  4.8, 'high',   ARRAY['авторская кухня', 'вино'])
ON CONFLICT DO NOTHING;
