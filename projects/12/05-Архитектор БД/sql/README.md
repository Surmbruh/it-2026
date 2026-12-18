# Как запустить SQL RoomBook

В отдельной пустой учебной БД PostgreSQL 14+ выполните команды из этой папки. Нужны права на создание базы и расширения btree_gist.

```sh
createdb -T template0 -E UTF8 roombook_demo
psql -X -v ON_ERROR_STOP=1 -1 -d roombook_demo -f 01_create_database.sql
psql -X -v ON_ERROR_STOP=1 -1 -d roombook_demo -f 02_test_data.sql
psql -X -d roombook_demo
```

В psql проверьте, что загружены четыре аудитории и две брони.

```sql
SET search_path TO roombook, public;
SELECT count(*) FROM rooms;
SELECT booking_id, status FROM bookings ORDER BY booking_id;
```

Ожидаемые статусы — pending и confirmed. Запросы из 03_queries.sql предназначены для запуска по одному. Передавайте значения через драйвер или используйте PREPARE и EXECUTE. Например, запрос личного кабинета для автора с ID 1:

```sql
PREPARE my_bookings(bigint) AS
SELECT booking_id, booking_date, starts_at, ends_at, status
FROM bookings WHERE author_id = $1 ORDER BY created_at DESC;

EXECUTE my_bookings(1);
```

Результат — заявка студента со статусом pending. Загрузка демонстрационных данных рассчитана на однократный запуск.
