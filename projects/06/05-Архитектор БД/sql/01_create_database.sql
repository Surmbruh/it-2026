-- ============================================================
-- Система контроля учебных заданий «task control»
-- Создание структуры базы данных (PostgreSQL)
-- ============================================================

-- Выполняется один раз в новой схеме. ID студента сервер получает из сессии.
BEGIN;

-- ============================================================
-- ТИПЫ ДАННЫХ
-- ============================================================

CREATE TYPE member_role AS ENUM ('admin','member');
CREATE TYPE task_kind AS ENUM ('personal','shared');
CREATE TYPE task_state AS ENUM ('not_started','in_progress','done');

-- ============================================================
-- МОДУЛЬ «УЧЁТНЫЕ ЗАПИСИ»
-- ============================================================

CREATE TABLE students (
    student_id UUID PRIMARY KEY,
    name VARCHAR(255) NOT NULL CHECK (btrim(name)<>''),
    email VARCHAR(255) NOT NULL UNIQUE CHECK (email=lower(btrim(email))),
    password_hash VARCHAR(255) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ============================================================
-- МОДУЛЬ «ГРУППЫ И ПРИГЛАШЕНИЯ»
-- ============================================================

CREATE TABLE groups (
    group_id UUID PRIMARY KEY,
    name VARCHAR(255) NOT NULL CHECK (btrim(name)<>''),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE group_members (
    student_id UUID NOT NULL REFERENCES students(student_id),
    group_id UUID NOT NULL REFERENCES groups(group_id) ON DELETE CASCADE,
    role member_role NOT NULL DEFAULT 'member',
    joined_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY(student_id,group_id)
);
CREATE INDEX idx_group_members_group_id ON group_members(group_id);
CREATE TABLE invite_links (
    group_id UUID PRIMARY KEY REFERENCES groups(group_id) ON DELETE CASCADE,
    token UUID NOT NULL UNIQUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ============================================================
-- МОДУЛЬ «ЗАДАНИЯ И ЛИЧНЫЕ СТАТУСЫ»
-- ============================================================

CREATE TABLE tasks (
    task_id UUID PRIMARY KEY,
    title VARCHAR(200) NOT NULL CHECK (btrim(title)<>''),
    description TEXT,
    due_at TIMESTAMPTZ NOT NULL,
    kind task_kind NOT NULL,
    author_id UUID NOT NULL REFERENCES students(student_id),
    group_id UUID REFERENCES groups(group_id) ON DELETE CASCADE,
    CHECK ((kind='shared')=(group_id IS NOT NULL))
);
CREATE INDEX idx_tasks_group_due_at ON tasks(group_id,due_at,task_id);
CREATE INDEX idx_tasks_author_due_at ON tasks(author_id,due_at,task_id);
CREATE TABLE task_statuses (
    student_id UUID NOT NULL REFERENCES students(student_id),
    task_id UUID NOT NULL REFERENCES tasks(task_id) ON DELETE CASCADE,
    status task_state NOT NULL,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY(student_id,task_id)
);
CREATE INDEX idx_task_statuses_task_id ON task_statuses(task_id);


-- ============================================================
-- ОГРАНИЧЕНИЯ ЦЕЛОСТНОСТИ И ТРИГГЕРЫ
-- ============================================================

-- Блокировка группы сериализует изменения членства и приглашения.
CREATE FUNCTION tc_lock_group_row() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE gid UUID;
BEGIN
 IF TG_OP='DELETE' THEN gid:=OLD.group_id; ELSE gid:=NEW.group_id; END IF;
 PERFORM 1 FROM groups WHERE group_id=gid FOR UPDATE;
 IF TG_OP='UPDATE' AND NEW.group_id<>OLD.group_id THEN
  RAISE EXCEPTION 'Идентификатор группы связи неизменяем';
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
END $$;
CREATE TRIGGER member_lock BEFORE INSERT OR UPDATE OR DELETE ON group_members
 FOR EACH ROW EXECUTE FUNCTION tc_lock_group_row();
CREATE TRIGGER invite_lock BEFORE INSERT OR UPDATE OR DELETE ON invite_links
 FOR EACH ROW EXECUTE FUNCTION tc_lock_group_row();

-- Проверяется конечное состояние транзакции, а не промежуточный INSERT группы.
CREATE FUNCTION tc_check_group_final() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE gid UUID;
BEGIN
 IF TG_OP='DELETE' THEN gid:=OLD.group_id; ELSE gid:=NEW.group_id; END IF;
 IF EXISTS(SELECT 1 FROM groups WHERE group_id=gid) THEN
  IF NOT EXISTS(SELECT 1 FROM group_members WHERE group_id=gid AND role='admin') THEN
   RAISE EXCEPTION 'У группы должен быть хотя бы один админ';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM invite_links WHERE group_id=gid) THEN
   RAISE EXCEPTION 'У группы должна быть одна текущая ссылка';
  END IF;
 END IF;
 RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER group_final AFTER INSERT OR UPDATE ON groups
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION tc_check_group_final();
CREATE CONSTRAINT TRIGGER member_final AFTER INSERT OR UPDATE OR DELETE ON group_members
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION tc_check_group_final();
CREATE CONSTRAINT TRIGGER invite_final AFTER INSERT OR UPDATE OR DELETE ON invite_links
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION tc_check_group_final();

CREATE FUNCTION tc_cleanup_member_statuses() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 DELETE FROM task_statuses s USING tasks t
 WHERE s.task_id=t.task_id AND s.student_id=OLD.student_id AND t.group_id=OLD.group_id;
 RETURN OLD;
END $$;
CREATE TRIGGER member_status_cleanup AFTER DELETE ON group_members
 FOR EACH ROW EXECUTE FUNCTION tc_cleanup_member_statuses();

CREATE FUNCTION tc_guard_task() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='UPDATE' AND (NEW.author_id<>OLD.author_id OR NEW.kind<>OLD.kind
    OR NEW.group_id IS DISTINCT FROM OLD.group_id) THEN
  RAISE EXCEPTION 'Автор, вид и группа задания неизменяемы';
 END IF;
 IF TG_OP='INSERT' AND NEW.kind='shared' THEN
  PERFORM 1 FROM groups WHERE group_id=NEW.group_id FOR UPDATE;
  IF NOT EXISTS(SELECT 1 FROM group_members WHERE group_id=NEW.group_id
    AND student_id=NEW.author_id AND role='admin') THEN
   RAISE EXCEPTION 'Публикация общего задания доступна только админу';
  END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER task_guard BEFORE INSERT OR UPDATE ON tasks
 FOR EACH ROW EXECUTE FUNCTION tc_guard_task();


-- ============================================================
-- ПРОВЕРКА ДОСТУПА
-- ============================================================

CREATE FUNCTION tc_can_access(p_actor UUID,p_task UUID) RETURNS BOOLEAN
LANGUAGE sql STABLE AS $$
 SELECT EXISTS(SELECT 1 FROM tasks t WHERE t.task_id=p_task AND
 ((t.kind='personal' AND t.author_id=p_actor) OR (t.kind='shared' AND EXISTS
 (SELECT 1 FROM group_members m WHERE m.group_id=t.group_id AND m.student_id=p_actor))))
$$;
CREATE FUNCTION tc_guard_status() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE gid UUID;
BEGIN
 SELECT group_id INTO gid FROM tasks WHERE task_id=NEW.task_id;
 IF gid IS NOT NULL THEN PERFORM 1 FROM groups WHERE group_id=gid FOR UPDATE; END IF;
 IF NOT tc_can_access(NEW.student_id,NEW.task_id) THEN RAISE EXCEPTION 'Нет доступа к заданию'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER status_guard BEFORE INSERT OR UPDATE ON task_statuses
 FOR EACH ROW EXECUTE FUNCTION tc_guard_status();

CREATE FUNCTION tc_require_admin(p_actor UUID,p_group UUID) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 PERFORM 1 FROM groups WHERE group_id=p_group FOR UPDATE;
 IF NOT EXISTS(SELECT 1 FROM group_members WHERE student_id=p_actor AND group_id=p_group AND role='admin')
 THEN RAISE EXCEPTION 'Требуется роль админа этой группы'; END IF;
END $$;

-- ============================================================
-- ОПЕРАЦИИ С ГРУППАМИ И ПРИГЛАШЕНИЯМИ
-- ============================================================

CREATE FUNCTION tc_create_group(p_actor UUID,p_id UUID,p_name TEXT,p_token UUID) RETURNS UUID LANGUAGE plpgsql AS $$
BEGIN
 IF EXISTS(SELECT 1 FROM groups WHERE group_id=p_id) THEN
  PERFORM tc_require_admin(p_actor,p_id);
  IF (SELECT name FROM groups WHERE group_id=p_id)<>btrim(p_name) THEN RAISE EXCEPTION 'Конфликт повторного запроса'; END IF;
  RETURN p_id;
 END IF;
 INSERT INTO groups(group_id,name) VALUES(p_id,btrim(p_name));
 INSERT INTO group_members(student_id,group_id,role) VALUES(p_actor,p_id,'admin');
 INSERT INTO invite_links(group_id,token) VALUES(p_id,p_token);
 RETURN p_id;
END $$;
CREATE FUNCTION tc_join_group(p_actor UUID,p_token UUID) RETURNS UUID LANGUAGE plpgsql AS $$
DECLARE gid UUID;
BEGIN
 SELECT group_id INTO gid FROM invite_links WHERE token=p_token;
 IF gid IS NULL THEN RAISE EXCEPTION 'Неверная ссылка'; END IF;
 PERFORM 1 FROM groups WHERE group_id=gid FOR UPDATE;
 IF NOT EXISTS(SELECT 1 FROM invite_links WHERE group_id=gid AND token=p_token) THEN
  RAISE EXCEPTION 'Неверная ссылка'; END IF;
 INSERT INTO group_members(student_id,group_id) VALUES(p_actor,gid) ON CONFLICT DO NOTHING;
 RETURN gid;
END $$;
CREATE FUNCTION tc_rotate_invite(p_actor UUID,p_group UUID,p_token UUID) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 PERFORM tc_require_admin(p_actor,p_group);
 UPDATE invite_links SET token=p_token,created_at=now() WHERE group_id=p_group;
END $$;
CREATE FUNCTION tc_promote_member(p_actor UUID,p_group UUID,p_member UUID) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 PERFORM tc_require_admin(p_actor,p_group);
 UPDATE group_members SET role='admin' WHERE group_id=p_group AND student_id=p_member;
 IF NOT FOUND THEN RAISE EXCEPTION 'Участник не найден'; END IF;
END $$;
CREATE FUNCTION tc_remove_member(p_actor UUID,p_group UUID,p_member UUID) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 PERFORM 1 FROM groups WHERE group_id=p_group FOR UPDATE;
 IF p_actor<>p_member THEN PERFORM tc_require_admin(p_actor,p_group); END IF;
 IF NOT EXISTS(SELECT 1 FROM group_members WHERE group_id=p_group AND student_id=p_member) THEN RETURN; END IF;
 IF EXISTS(SELECT 1 FROM group_members WHERE group_id=p_group AND student_id=p_member AND role='admin')
 AND NOT EXISTS(SELECT 1 FROM group_members WHERE group_id=p_group AND student_id<>p_member AND role='admin')
 THEN RAISE EXCEPTION 'Нельзя удалить последнего админа'; END IF;
 DELETE FROM group_members WHERE group_id=p_group AND student_id=p_member;
END $$;
CREATE FUNCTION tc_delete_group(p_actor UUID,p_group UUID) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 PERFORM tc_require_admin(p_actor,p_group);
 DELETE FROM groups WHERE group_id=p_group;
END $$;

-- ============================================================
-- ОПЕРАЦИИ С ЗАДАНИЯМИ И СТАТУСАМИ
-- ============================================================

CREATE FUNCTION tc_create_task(p_actor UUID,p_id UUID,p_title TEXT,p_desc TEXT,p_due TIMESTAMPTZ,p_kind task_kind,p_group UUID)
RETURNS UUID LANGUAGE plpgsql AS $$
DECLARE old_task tasks%ROWTYPE;
BEGIN
 SELECT * INTO old_task FROM tasks WHERE task_id=p_id;
 IF FOUND THEN
  IF old_task.author_id<>p_actor OR old_task.title IS DISTINCT FROM btrim(p_title) OR old_task.description IS DISTINCT FROM p_desc
   OR old_task.due_at IS DISTINCT FROM p_due OR old_task.kind<>p_kind OR old_task.group_id IS DISTINCT FROM p_group
   THEN RAISE EXCEPTION 'Конфликт повторного запроса'; END IF;
  RETURN p_id;
 END IF;
 IF p_due<=now() THEN RAISE EXCEPTION 'Новый срок должен быть будущим'; END IF;
 IF p_kind='shared' THEN PERFORM tc_require_admin(p_actor,p_group); END IF;
 INSERT INTO tasks(task_id,title,description,due_at,kind,author_id,group_id)
 VALUES(p_id,btrim(p_title),p_desc,p_due,p_kind,p_actor,p_group);
 RETURN p_id;
END $$;
CREATE FUNCTION tc_require_task_edit(p_actor UUID,p_task UUID) RETURNS void LANGUAGE plpgsql AS $$
DECLARE t tasks%ROWTYPE;
BEGIN
 SELECT * INTO t FROM tasks WHERE task_id=p_task;
 IF NOT FOUND THEN RAISE EXCEPTION 'Задание не найдено'; END IF;
 IF t.kind='shared' THEN PERFORM tc_require_admin(p_actor,t.group_id);
 ELSIF t.author_id<>p_actor THEN RAISE EXCEPTION 'Личная задача доступна только автору'; END IF;
END $$;
CREATE FUNCTION tc_update_task(p_actor UUID,p_task UUID,p_title TEXT,p_desc TEXT,p_due TIMESTAMPTZ)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 PERFORM tc_require_task_edit(p_actor,p_task);
 UPDATE tasks SET title=btrim(p_title),description=p_desc,due_at=p_due WHERE task_id=p_task;
END $$;
CREATE FUNCTION tc_delete_task(p_actor UUID,p_task UUID) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 PERFORM tc_require_task_edit(p_actor,p_task);
 DELETE FROM tasks WHERE task_id=p_task;
END $$;
CREATE FUNCTION tc_set_status(p_actor UUID,p_task UUID,p_status task_state) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 INSERT INTO task_statuses(student_id,task_id,status) VALUES(p_actor,p_task,p_status)
 ON CONFLICT(student_id,task_id) DO UPDATE SET status=EXCLUDED.status,changed_at=now();
END $$;

-- ============================================================
-- ВЫБОРКА ДЛЯ ДАШБОРДА И КАЛЕНДАРЯ
-- ============================================================

CREATE FUNCTION tc_tasks(p_actor UUID,p_view TEXT DEFAULT 'dashboard',p_from TIMESTAMPTZ DEFAULT NULL,p_to TIMESTAMPTZ DEFAULT NULL)
RETURNS TABLE(task_id UUID,title VARCHAR,description TEXT,due_at TIMESTAMPTZ,kind task_kind,group_id UUID,group_name VARCHAR,status task_state,is_overdue BOOLEAN,is_urgent BOOLEAN)
LANGUAGE sql STABLE AS $$
 SELECT t.task_id,t.title,t.description,t.due_at,t.kind,t.group_id,g.name,
 COALESCE(s.status,'not_started'::task_state),
 COALESCE(s.status,'not_started'::task_state)<>'done' AND t.due_at<now(),
 COALESCE(s.status,'not_started'::task_state)<>'done' AND t.due_at>=now() AND t.due_at<=now()+interval '72 hours'
 FROM tasks t LEFT JOIN groups g ON g.group_id=t.group_id
 LEFT JOIN task_statuses s ON s.task_id=t.task_id AND s.student_id=p_actor
 WHERE tc_can_access(p_actor,t.task_id)
 AND p_view IN ('dashboard','calendar','personal','all')
 AND (p_view<>'dashboard' OR COALESCE(s.status,'not_started'::task_state)<>'done')
 AND (p_view<>'personal' OR t.kind='personal')
 AND (p_from IS NULL OR t.due_at>=p_from) AND (p_to IS NULL OR t.due_at<p_to)
 ORDER BY t.due_at,t.task_id
$$;
COMMIT;
