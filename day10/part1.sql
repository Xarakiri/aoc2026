CREATE TEMP TABLE lines(n serial, line text);
\copy lines(line) FROM pstdin

-- Open tiles. A tile's id is line * 1000 + column, so neighbours are id ± 1
-- and id ± 1000. Regions are separated by blank lines (which have no tiles)
-- and walled in by crystals, so ids never connect two regions.
CREATE TEMP TABLE tiles(id int PRIMARY KEY, region int, ch text);
INSERT INTO tiles
SELECT n * 1000 + c, region, ch
FROM (SELECT n, line, count(*) FILTER (WHERE line = '') OVER (ORDER BY n) AS region FROM lines) l,
     string_to_table(line, NULL) WITH ORDINALITY AS s(ch, c)
WHERE ch <> '#';

-- Robots and shelters, numbered from 0 within their region.
CREATE TEMP TABLE robots AS
SELECT id, region, row_number() OVER (PARTITION BY region ORDER BY id) - 1 AS i
FROM tiles WHERE ch = '@';
CREATE TEMP TABLE shelters AS
SELECT id, region, row_number() OVER (PARTITION BY region ORDER BY id) - 1 AS j
FROM tiles WHERE ch = 'S';

-- Breadth-first search from every robot, one layer of tiles per row. In a
-- grid, the next layer is "neighbours of this layer not in the previous one".
CREATE TEMP TABLE dist AS
WITH RECURSIVE layer(robot, d, cur, prev) AS (
  SELECT id, 0, ARRAY[id], '{}'::int[] FROM robots
  UNION ALL
  SELECT robot, d + 1,
         (SELECT array_agg(DISTINCT t.id)
          FROM unnest(cur) AS x, LATERAL (VALUES (x + 1), (x - 1), (x + 1000), (x - 1000)) AS v(y)
          JOIN tiles t ON t.id = v.y
          WHERE t.id <> ALL(prev)),
         cur
  FROM layer
  WHERE cur IS NOT NULL
)
SELECT r.region, r.i, s.j, l.d
FROM layer l
JOIN robots r ON r.id = l.robot
JOIN shelters s ON s.id = ANY(l.cur);

-- Cheapest assignment of robots to different shelters, robot by robot.
-- best maps "set of shelters used so far" (a bitmask) to the cheapest cost.
CREATE AGGREGATE pg_temp.product(numeric) (sfunc = numeric_mul, stype = numeric, initcond = 1);

WITH RECURSIVE dp(region, i, best) AS (
  SELECT DISTINCT region, 0::bigint, '{"0": 0}'::jsonb FROM robots
  UNION ALL
  SELECT region, i + 1,
         (SELECT jsonb_object_agg(mask, cost)
          FROM (SELECT b.key::bigint | (1::bigint << d.j::int) AS mask, min(b.value::bigint + d.d) AS cost
                FROM jsonb_each_text(best) AS b
                JOIN dist d ON d.region = dp.region AND d.i = dp.i
                WHERE (b.key::bigint >> d.j::int) & 1 = 0
                GROUP BY 1) x)
  FROM dp
  WHERE i < (SELECT count(*) FROM robots r WHERE r.region = dp.region)
)
SELECT pg_temp.product(fewest) AS answer
FROM (
  SELECT dp.region, (SELECT min(value::bigint) FROM jsonb_each_text(best)) AS fewest
  FROM dp
  WHERE i = (SELECT count(*) FROM robots r WHERE r.region = dp.region)
) per_region;
