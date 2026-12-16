BEGIN;
TABLE changes;
INSERT INTO conflicts
SELECT *, 'office' FROM changes
WHERE central<>base AND local_rate<>base AND central<>local_rate;
-- Если офис не менял цену, принимаем тариф филиала.
UPDATE fleet SET rate=changes.local_rate
FROM changes WHERE fleet.id=changes.id AND changes.central=changes.base;

-- Раздаём итоговые тарифы и запоминаем их для следующего сравнения.
UPDATE north.car l SET rate=f.rate FROM fleet f
WHERE f.site='north' AND l.id=f.id AND l.rate<>f.rate;
UPDATE south.car l SET rate=f.rate FROM fleet f
WHERE f.site='south' AND l.id=f.id AND l.rate<>f.rate;
UPDATE fleet SET base=rate WHERE base<>rate;
COMMIT;
