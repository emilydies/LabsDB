ALTER TABLE route ADD duration_min int DEFAULT 30;
INSERT INTO route
SELECT i,'T'||i,1+i%9,1,'Тест',15+i%67
FROM generate_series(101,30100) i;
INSERT INTO bus_stop SELECT i,'Остановка '||i FROM generate_series(101,10100) i;
INSERT INTO route_stop
SELECT i*20+j,i,101+(i*13+j)%10000,j
FROM generate_series(101,30100) i CROSS JOIN generate_series(1,10) j;
VACUUM route; VACUUM route_stop;
UPDATE bus_stop SET stop_name='Дворцовая площадь' WHERE stop_id=102;
ANALYZE;
\echo BEFORE
\ir queries.sql
CREATE INDEX carrier ON route(company_id) INCLUDE(route_id,route_number,duration_min);
CREATE INDEX by_stop ON route_stop(stop_id,route_id);
CREATE INDEX by_route ON route_stop(route_id,stop_id);
CREATE INDEX names ON bus_stop(stop_name);
VACUUM ANALYZE route_stop;
VACUUM ANALYZE route;
\echo AFTER
\ir queries.sql
-- До LOAD подсказки в запросах являются обычными комментариями.
LOAD :'module';
SET pg_hint_plan.debug_print=on;
SET pg_hint_plan.message_level=notice;
\echo HINTS
\ir queries.sql
