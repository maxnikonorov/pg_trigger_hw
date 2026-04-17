CREATE TABLE users (
    id SERIAL PRIMARY KEY,
    name TEXT,
    email TEXT,
    role TEXT,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE users_audit (
    id SERIAL PRIMARY KEY,
    user_id INTEGER,
    changed_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    changed_by TEXT,
    field_changed TEXT,
    old_value TEXT,
    new_value TEXT
);

-- 1. Создайте функцию логирования изменений по трем полям.

CREATE OR REPLACE FUNCTION log_user_audit()
RETURNS TRIGGER AS $$
BEGIN
    IF OLD.name IS DISTINCT FROM NEW.name THEN
        INSERT INTO users_audit (user_id, changed_by, field_changed, old_value, new_value)
        VALUES (OLD.id, current_user, 'name', OLD.name, NEW.name);
    END IF;

    IF OLD.email IS DISTINCT FROM NEW.email THEN
        INSERT INTO users_audit (user_id, changed_by, field_changed, old_value, new_value)
        VALUES (OLD.id, current_user, 'email', OLD.email, NEW.email);
    END IF;

    IF OLD.role IS DISTINCT FROM NEW.role THEN
        INSERT INTO users_audit (user_id, changed_by, field_changed, old_value, new_value)
        VALUES (OLD.id, current_user, 'role', OLD.role, NEW.role);
    END IF;

    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- 2. Создайте trigger на таблицу users.
CREATE TRIGGER trigger_log_user_audit
BEFORE UPDATE ON users
FOR EACH ROW
EXECUTE FUNCTION log_user_audit();

-- Проверим работоспособность триггера
INSERT INTO users (name, email, role)
VALUES 
('Ivan Ivanov', 'ivan@example.com', 'admin'),
('Anna Petrova', 'anna@example.com', 'worker');

UPDATE users
SET email = 'ivan.new@example.com'
WHERE name = 'Ivan Ivanov';

UPDATE users
SET role = 'DE'
WHERE id = 2;

SELECT * FROM users_audit;
SELECT * FROM users;

-- 3. Установите расширение pg_cron.
CREATE EXTENSION IF NOT EXISTS pg_cron;

-- 4. Создайте функцию, которая будет доставать только свежие данные (за вчерашний день)
-- и будет сохранять их в образе Docker по пути /tmp/users_audit_export_,
-- а далее указываете ту дату, за который этот csv был создан.

CREATE OR REPLACE FUNCTION export_users_audit()
RETURNS text AS $$
DECLARE
    yesterday_date text;
    file_path text;
    sql_query text;
BEGIN
    yesterday_date := to_char(CURRENT_DATE - INTERVAL '1 day', 'YYYY-MM-DD');
    file_path := '/tmp/users_audit_export_' || yesterday_date || '.csv';
    
    sql_query := 'COPY (
        SELECT * FROM users_audit 
        WHERE changed_at >= CURRENT_DATE - INTERVAL ''1 day'' 
          AND changed_at < CURRENT_DATE
    ) TO ' || quote_literal(file_path) || ' WITH CSV HEADER';

    EXECUTE sql_query;
    RETURN file_path;
END;
$$ LANGUAGE plpgsql;

-- 5. Установите планировщик pg_cron на 3:00 ночи.
SELECT cron.schedule('export_audit_job', '0 3 * * *', 'SELECT export_users_audit()');

-- Проверка работоспособности cron и функции
SELECT cron.schedule('test', '* * * * *', 'SELECT export_users_audit()');
SELECT * FROM cron.job_run_details ORDER BY start_time DESC LIMIT 5;
SELECT cron.unschedule('test');
