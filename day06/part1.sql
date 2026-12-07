-- Day 6, part 1: ID of the light in the middle of an N x N grid.
--
-- Corners are the only lights with 2 wires. The middle light is N-1 steps from
-- every corner; any other light is further than N-1 from at least one corner
-- (distances to two opposite corners always add up to 2(N-1)). So the middle
-- is the one light that all four corners reach within N-1 steps.
CREATE TEMP TABLE lines(line text);
\copy lines FROM pstdin

-- wires in both directions: "5-7,6,2" gives 5-7, 5-6, 5-2 and back
CREATE TEMP TABLE wires AS
SELECT DISTINCT a, b
FROM (
  SELECT split_part(line, '-', 1)::int AS x, y::int AS y
  FROM lines, string_to_table(split_part(line, '-', 2), ',') AS y
) w,
LATERAL (VALUES (x, y), (y, x)) AS v(a, b);
CREATE INDEX ON wires (a);
ANALYZE wires;

CREATE TEMP TABLE corners AS
SELECT a AS id FROM wires GROUP BY a HAVING count(*) = 2;

-- side length N = sqrt(number of lights)
SELECT round(sqrt(count(DISTINCT a)))::int AS n FROM wires \gset

-- every light each corner reaches within N-1 steps
WITH RECURSIVE walk(corner, light, steps) AS (
  SELECT id, id, 0 FROM corners
  UNION
  SELECT w.corner, e.b, w.steps + 1
  FROM walk w
  JOIN wires e ON e.a = w.light
  WHERE w.steps < :n - 1
)
SELECT light AS answer
FROM walk
GROUP BY light
HAVING count(DISTINCT corner) = 4;
