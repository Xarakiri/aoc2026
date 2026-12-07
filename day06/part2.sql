-- Day 6, part 2: rebuild the grid, orient it so lights 1, 2, 3 land on given
-- coordinates, and report where light 2026 ends up.
--
-- Coordinates of lights 1, 2, 3 and the light asked about; override with
-- psql -v (the example uses t1=11,20 t2=10,22 t3=12,20 target=7).
\if :{?t1}     \else \set t1 '47,30' \endif
\if :{?t2}     \else \set t2 '29,59' \endif
\if :{?t3}     \else \set t3 '56,35' \endif
\if :{?target} \else \set target 2026 \endif

CREATE TEMP TABLE lines(line text);
\copy lines FROM pstdin

-- wires in both directions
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

SELECT round(sqrt(count(DISTINCT a)))::int AS n FROM wires \gset

-- shortest steps from one light to every light, one BFS layer per row.
-- In a grid, the neighbours of layer d are in layer d-1 or d+1, so the next
-- layer is "neighbours of this layer, minus the previous layer".
CREATE FUNCTION pg_temp.bfs(start int) RETURNS TABLE (light int, d int) LANGUAGE sql AS $$
  WITH RECURSIVE layer(d, cur, prev) AS (
    SELECT 0, ARRAY[start], ARRAY[]::int[]
    UNION ALL
    SELECT d + 1,
           (SELECT array_agg(DISTINCT b) FROM wires WHERE a = ANY(cur) AND b <> ALL(prev)),
           cur
    FROM layer
    WHERE cur IS NOT NULL
  )
  SELECT unnest(cur), d FROM layer
$$;

-- corner A, and corner B on the same edge (N-1 steps away)
SELECT min(id) AS ca FROM corners \gset
CREATE TEMP TABLE from_a AS SELECT * FROM pg_temp.bfs(:ca);
SELECT min(light) AS cb FROM from_a WHERE d = :n - 1 AND light IN (SELECT id FROM corners) \gset
CREATE TEMP TABLE from_b AS SELECT * FROM pg_temp.bfs(:cb);

-- with A at (0,0) and B at (0,N-1):  dA = r + c,  dB = r + (N-1-c)
CREATE TEMP TABLE grid AS
SELECT light,
       (a.d + b.d - (:n - 1)) / 2 AS r,
       (a.d - b.d + (:n - 1)) / 2 AS c
FROM from_a a JOIN from_b b USING (light);

-- try the 8 rotations/flips M; the spacing s scales the grid.
-- Light k ends up at  t1 + s * M * (pos(k) - pos(1)).
WITH pin(id, x, y) AS (
  VALUES (1, split_part(:'t1', ',', 1)::numeric, split_part(:'t1', ',', 2)::numeric),
         (2, split_part(:'t2', ',', 1)::numeric, split_part(:'t2', ',', 2)::numeric),
         (3, split_part(:'t3', ',', 1)::numeric, split_part(:'t3', ',', 2)::numeric)
),
-- each pinned light relative to light 1: in the grid (dr, dc) and on the floor (dx, dy)
rel AS (
  SELECT p.id, g.r - g1.r AS dr, g.c - g1.c AS dc, p.x - p1.x AS dx, p.y - p1.y AS dy
  FROM pin p
  JOIN grid g ON g.light = p.id
  JOIN grid g1 ON g1.light = 1
  JOIN pin p1 ON p1.id = 1
  WHERE p.id > 1
),
mats(m11, m12, m21, m22) AS (
  VALUES (1, 0, 0, 1), (1, 0, 0, -1), (-1, 0, 0, 1), (-1, 0, 0, -1),
         (0, 1, 1, 0), (0, 1, -1, 0), (0, -1, 1, 0), (0, -1, -1, 0)
),
fit AS (
  -- spacing from the distances between light 1 and light 2
  SELECT m.*, sqrt((dx * dx + dy * dy) / (dr * dr + dc * dc)) AS s
  FROM mats m, rel WHERE rel.id = 2
),
good AS (
  SELECT f.*
  FROM fit f
  WHERE NOT EXISTS (
    SELECT 1 FROM rel
    WHERE abs(f.s * (f.m11 * dr + f.m12 * dc) - dx) > 1e-9
       OR abs(f.s * (f.m21 * dr + f.m22 * dc) - dy) > 1e-9
  )
)
SELECT round(p1.x + s * (m11 * (g.r - g1.r) + m12 * (g.c - g1.c))) || ',' ||
       round(p1.y + s * (m21 * (g.r - g1.r) + m22 * (g.c - g1.c))) AS answer
FROM good, pin p1, grid g, grid g1
WHERE p1.id = 1 AND g1.light = 1 AND g.light = :target;
