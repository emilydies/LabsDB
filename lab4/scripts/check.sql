-- При совпадении всех строк результат пуст.
SELECT * FROM fleet FULL JOIN branches USING(site,id)
WHERE fleet.id IS NULL OR branches.id IS NULL
   OR fleet.rate IS DISTINCT FROM branches.rate
   OR fleet.model IS DISTINCT FROM branches.model
   OR fleet.rate<>base;
