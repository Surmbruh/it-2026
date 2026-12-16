-- ============================================================
-- Основные запросы для системы управления заданиями студентов
-- ============================================================


-- ============================================================
-- 1. СТУДЕНТЫ
-- ============================================================

-- Вывести список студентов (без хешей паролей)
SELECT student_id, name, email, created_at
FROM students
ORDER BY name;

-- Найти студента по электронной почте
SELECT student_id, name, email
FROM students
WHERE email = 'anna@example.org';

-- Пример регистрации нового студента.
-- Значение password_hash должно быть получено безопасным
-- алгоритмом хеширования в приложении.
-- INSERT INTO students (student_id, name, email, password_hash)
-- VALUES (
--     '00000000-0000-4000-8000-000000000006',
--     'Новый студент', 'new@example.org', '<password_hash>'
-- );

-- ============================================================
-- 2. ГРУППЫ И УЧАСТНИКИ
-- ============================================================

-- Список групп конкретного студента и его роль в каждой группе
SELECT g.group_id, g.name AS group_name, gm.role, gm.joined_at
FROM group_members gm
JOIN groups g ON g.group_id = gm.group_id
WHERE gm.student_id = '00000000-0000-4000-8000-000000000002'
ORDER BY g.name;

-- Список участников конкретной группы
SELECT s.student_id, s.name AS student_name, s.email, gm.role, gm.joined_at
FROM group_members gm
JOIN students s ON s.student_id = gm.student_id
WHERE gm.group_id = '10000000-0000-4000-8000-000000000001'
ORDER BY gm.role, s.name;

-- Пример создания группы вместе с участием создателя и ссылкой приглашения
-- BEGIN;
-- INSERT INTO groups (group_id, name)
-- VALUES ('10000000-0000-4000-8000-000000000004', 'Новая группа');
-- INSERT INTO group_members (student_id, group_id, role)
-- VALUES ('00000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000004', 'admin');
-- INSERT INTO invite_links (group_id, token)
-- VALUES ('10000000-0000-4000-8000-000000000004', '30000000-0000-4000-8000-000000000005');
-- COMMIT;

-- Пример вступления по ссылке приглашения. Повторный переход сохраняет роль и статусы.
-- INSERT INTO group_members (student_id, group_id, role)
-- SELECT '00000000-0000-4000-8000-000000000004', group_id, 'member'
-- FROM invite_links
-- WHERE token = '30000000-0000-4000-8000-000000000001'
-- ON CONFLICT (student_id, group_id) DO NOTHING;

-- Пример изменения роли участника
-- UPDATE group_members
-- SET role = 'admin'
-- WHERE student_id = '00000000-0000-4000-8000-000000000002'
--   AND group_id = '10000000-0000-4000-8000-000000000001';

-- ============================================================
-- 3. ССЫЛКИ ПРИГЛАШЕНИЯ
-- ============================================================

-- Получить токен ссылки приглашения для конкретной группы
SELECT g.name AS group_name, il.token, il.created_at
FROM invite_links il
JOIN groups g ON g.group_id = il.group_id
WHERE g.group_id = '10000000-0000-4000-8000-000000000001';

-- Найти группу по токену из ссылки приглашения
SELECT g.group_id, g.name AS group_name
FROM invite_links il
JOIN groups g ON g.group_id = il.group_id
WHERE il.token = '30000000-0000-4000-8000-000000000002';

-- Пример перевыпуска ссылки приглашения. Старый токен перестаёт работать.
-- UPDATE invite_links
-- SET token = '30000000-0000-4000-8000-000000000004',
--     created_at = NOW()
-- WHERE group_id = '10000000-0000-4000-8000-000000000001';

-- ============================================================
-- 4. ЛИЧНЫЕ ЗАДАЧИ И ОБЩИЕ ЗАДАНИЯ
-- ============================================================

-- Личные задачи, созданные конкретным студентом
SELECT task_id, title, description, due_at
FROM tasks
WHERE author_id = '00000000-0000-4000-8000-000000000001'
  AND kind = 'personal'
ORDER BY due_at;

-- Общие задания с названием группы и автором
SELECT t.task_id, t.title, g.name AS group_name,
       s.name AS author_name, t.due_at
FROM tasks t
JOIN groups g ON g.group_id = t.group_id
JOIN students s ON s.student_id = t.author_id
WHERE t.kind = 'shared'
ORDER BY t.due_at;

-- Задания конкретной группы по сроку сдачи
SELECT task_id, title, description, due_at
FROM tasks
WHERE group_id = '10000000-0000-4000-8000-000000000001'
ORDER BY due_at;

-- Просроченные задания конкретного студента
SELECT t.task_id, t.title, t.kind, t.due_at, COALESCE(ts.status, 'not_started') AS status
FROM students s
JOIN tasks t ON (t.kind = 'personal' AND t.author_id = s.student_id)
    OR (t.kind = 'shared' AND EXISTS (
        SELECT 1 FROM group_members gm
        WHERE gm.student_id = s.student_id AND gm.group_id = t.group_id
    ))
LEFT JOIN task_statuses ts ON ts.student_id = s.student_id AND ts.task_id = t.task_id
WHERE s.student_id = '00000000-0000-4000-8000-000000000003'
  AND t.due_at < NOW()
  AND COALESCE(ts.status, 'not_started') <> 'done'
ORDER BY t.due_at;

-- Пример создания личной задачи
-- INSERT INTO tasks
--     (task_id, title, description, due_at, kind, author_id, group_id)
-- VALUES (
--     '20000000-0000-4000-8000-000000000008',
--     'Подготовить отчёт', 'Написать индивидуальный отчёт',
--     NOW() + INTERVAL '10 days', 'personal',
--     '00000000-0000-4000-8000-000000000001', NULL
-- );

-- Пример публикации общего задания админом группы
-- INSERT INTO tasks
--     (task_id, title, description, due_at, kind, author_id, group_id)
-- VALUES (
--     '20000000-0000-4000-8000-000000000009',
--     'Подготовить презентацию', 'Общий доклад группы',
--     NOW() + INTERVAL '14 days', 'shared',
--     '00000000-0000-4000-8000-000000000001',
--     '10000000-0000-4000-8000-000000000001'
-- );

-- ============================================================
-- 5. СТАТУСЫ ВЫПОЛНЕНИЯ
-- ============================================================

-- Служебная проверка БД. Статусы всех студентов по заданию недоступны в приложении, в том числе админу группы.
SELECT s.name AS student_name, ts.status, ts.changed_at
FROM task_statuses ts
JOIN students s ON s.student_id = ts.student_id
WHERE ts.task_id = '20000000-0000-4000-8000-000000000001'
ORDER BY s.name;

-- Дашборд студента. У Павла для «Задание_2.1» нет записи о статусе, в списке будет «не начато».
SELECT t.task_id, t.title, t.kind, t.group_id, g.name AS group_name, t.due_at,
       COALESCE(ts.status, 'not_started') AS status,
       t.due_at < NOW() AS is_overdue,
       t.due_at BETWEEN NOW() AND NOW() + INTERVAL '72 hours' AS is_urgent
FROM students s
JOIN tasks t ON (t.kind = 'personal' AND t.author_id = s.student_id)
    OR (t.kind = 'shared' AND EXISTS (
        SELECT 1 FROM group_members gm
        WHERE gm.student_id = s.student_id AND gm.group_id = t.group_id
    ))
LEFT JOIN task_statuses ts ON ts.student_id = s.student_id AND ts.task_id = t.task_id
LEFT JOIN groups g ON g.group_id = t.group_id
WHERE s.student_id = '00000000-0000-4000-8000-000000000003'
  AND COALESCE(ts.status, 'not_started') <> 'done'
ORDER BY t.due_at;

-- Пример первого изменения статуса Павлом для задания «Задание_2.1»
-- INSERT INTO task_statuses (student_id, task_id, status)
-- VALUES (
--     '00000000-0000-4000-8000-000000000003',
--     '20000000-0000-4000-8000-000000000002',
--     'in_progress'
-- );

-- Пример изменения статуса с обновлением времени
-- UPDATE task_statuses
-- SET status = 'done', changed_at = NOW()
-- WHERE student_id = '00000000-0000-4000-8000-000000000001'
--   AND task_id = '20000000-0000-4000-8000-000000000001';

-- ============================================================
-- 6. СТАТИСТИКА И ОТЧЁТЫ
-- ============================================================

-- Количество участников в каждой группе
SELECT g.group_id, g.name AS group_name,
       COUNT(gm.student_id) AS members_count
FROM groups g
LEFT JOIN group_members gm ON gm.group_id = g.group_id
GROUP BY g.group_id, g.name
ORDER BY g.name;

-- Число личных задач и общих заданий
SELECT kind, COUNT(*) AS tasks_count
FROM tasks
GROUP BY kind
ORDER BY kind;

-- Служебная проверка БД. Число записанных статусов каждого типа по всем студентам.
SELECT status, COUNT(*) AS students_tasks_count
FROM task_statuses
GROUP BY status
ORDER BY status;

-- Служебная проверка БД. Статистика по записанным статусам всех студентов, без доступа из приложения.
SELECT t.task_id, t.title,
       COUNT(ts.student_id) AS statuses_count,
       COUNT(*) FILTER (WHERE ts.status = 'done') AS done_count,
       COUNT(*) FILTER (WHERE ts.status = 'in_progress') AS in_progress_count,
       COUNT(*) FILTER (WHERE ts.status = 'not_started') AS not_started_count
FROM tasks t
LEFT JOIN task_statuses ts ON ts.task_id = t.task_id
GROUP BY t.task_id, t.title
ORDER BY t.title;

-- Для каждого студента считаем его группы и опубликованные им общие задания
SELECT s.student_id, s.name,
       COUNT(DISTINCT gm.group_id) AS groups_count,
       COUNT(DISTINCT t.task_id) AS authored_shared_tasks_count
FROM students s
LEFT JOIN group_members gm ON gm.student_id = s.student_id
LEFT JOIN tasks t ON t.author_id = s.student_id AND t.kind = 'shared'
GROUP BY s.student_id, s.name
ORDER BY s.name;
