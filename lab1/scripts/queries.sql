\echo Q1
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ SeqScan(route) */ route_number FROM route WHERE company_id=1;
\echo Q2
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ HashJoin(b s) */ DISTINCT r.route_number FROM bus_stop b JOIN route_stop s USING(stop_id)
 JOIN route r USING(route_id) WHERE stop_name='Дворцовая площадь';
\echo Q3
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ HashJoin(a b) SeqScan(a) SeqScan(b) */ DISTINCT a.route_id,b.route_id FROM route_stop a JOIN route_stop b USING(stop_id)
 WHERE a.route_id<b.route_id;
\echo Q4
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ NestLoop(c r) IndexOnlyScan(r carrier) */ c.company_name,count(r.route_id) FROM transport_company c LEFT JOIN route r USING(company_id)
 GROUP BY c.company_id;
\echo Q5
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ IndexOnlyScan(route carrier) */ company_id,count(*) FROM route GROUP BY company_id ORDER BY count(*) DESC FETCH FIRST 1 ROW WITH TIES;
\echo Q6
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ IndexOnlyScan(route carrier) */ company_id,avg(duration_min) FROM route GROUP BY company_id
 HAVING avg(duration_min)<(SELECT avg(m) FROM (SELECT avg(duration_min) m FROM route GROUP BY company_id) x);
\echo Q7
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ Set(enable_hashjoin off) */ company_id FROM transport_company c WHERE NOT EXISTS
 (SELECT FROM route JOIN route_stop USING(route_id) JOIN bus_stop USING(stop_id)
 WHERE company_id=c.company_id AND stop_name='Дворцовая площадь');
\echo Q8
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ Set(enable_seqscan off) */ company_id FROM transport_company c WHERE NOT EXISTS
 (SELECT r.route_id FROM route r LEFT JOIN route_stop USING(route_id)
 WHERE r.company_id=c.company_id GROUP BY r.route_id HAVING count(stop_id)<10);
\echo Q9
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ Set(enable_hashjoin off) */ r.route_number FROM route r JOIN (
 SELECT route_id FROM route_stop
 WHERE stop_id IN (SELECT stop_id FROM route_stop WHERE route_id=1)
 GROUP BY route_id HAVING count(DISTINCT stop_id)=
 (SELECT count(DISTINCT stop_id) FROM route_stop WHERE route_id=1)
) s USING(route_id);
