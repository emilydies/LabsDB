CREATE VIEW branches AS
SELECT 'north' AS site, * FROM north.car
UNION ALL
SELECT 'south', * FROM south.car;

CREATE VIEW changes AS
SELECT id, base, fleet.rate AS central, branches.rate AS local_rate
FROM fleet JOIN branches USING(site,id)
WHERE fleet.rate<>base OR branches.rate<>base;
