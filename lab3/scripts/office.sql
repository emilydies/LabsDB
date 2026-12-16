\ir schema.sql
INSERT INTO car VALUES(1,'Polo',2400);
CREATE PUBLICATION fleet FOR TABLE car;
-- Обе базы в одном кластере, поэтому слот создаём заранее.
SELECT pg_create_logical_replication_slot('mirror','pgoutput');
