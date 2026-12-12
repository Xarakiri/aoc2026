CREATE TEMP TABLE lines(i serial, line text);
\copy lines(line) FROM pstdin

\if :{?expansions} \else \set expansions 8 \endif
SELECT set_config('aoc.expansions', :'expansions', false) \g /dev/null

-- Every line gets the room whose block it's in, and which part of the block:
-- 1 = the template (recursive mode), 2 = the picture (mundane mode).
-- Rows within a part are numbered from 1.
CREATE TEMP TABLE parts AS
SELECT room, part, row_number() OVER (PARTITION BY room, part ORDER BY i) AS r, line
FROM (
  SELECT i, line, room,
         count(*) FILTER (WHERE line = '') OVER (PARTITION BY room ORDER BY i) AS part
  FROM (
    SELECT i, line,
           (array_agg(substring(line FROM '^Room "(.)":$')) FILTER (WHERE line LIKE 'Room %')
              OVER (ORDER BY i))[count(*) FILTER (WHERE line LIKE 'Room %') OVER (ORDER BY i)] AS room
    FROM lines
  ) l
  WHERE line NOT LIKE 'Room %'
) p
WHERE line <> '' AND part IN (1, 2);

-- Template cells: which room u sits at row r, column c of room t's template.
CREATE TEMP TABLE tmpl AS
SELECT room AS t, r, c, u
FROM parts, string_to_table(line, NULL) WITH ORDINALITY AS s(u, c)
WHERE part = 1;

-- Open cells of each room's picture.
CREATE TEMP TABLE pic AS
SELECT room AS t, r, c
FROM parts, string_to_table(line, NULL) WITH ORDINALITY AS s(ch, c)
WHERE part = 2 AND ch = '.';

SELECT max(r) AS n FROM tmpl \gset
SELECT max(r) AS k FROM parts WHERE part = 2 \gset
SELECT set_config('aoc.n', :'n', false) \g /dev/null

-- A block summary, for every room type at the current level:
--   ports(t, p, side, off): its doors that lead anywhere, with the side they
--     are on and their offset along that side (in rooms);
--   dist(t, a, b, d): steps from door a to door b inside the block.
CREATE TEMP TABLE ports(t text, p int, side text, off bigint);
CREATE TEMP TABLE dist(t text, a int, b int, d bigint);

-- Level 0, a single mundane room: its four doorways are the open cells on its
-- outer edge.
INSERT INTO ports
SELECT t, row_number() OVER (PARTITION BY t ORDER BY side), side, 0
FROM (
  SELECT t, CASE WHEN r = 1 THEN 'N' WHEN r = :k THEN 'S' WHEN c = 1 THEN 'W' ELSE 'E' END AS side
  FROM pic WHERE r IN (1, :k) OR c IN (1, :k)
) d;

-- Steps between doorways inside a room: a walk from each doorway (rooms are
-- tiny, so walking up to k*k steps and keeping the shortest is cheap).
INSERT INTO dist
WITH RECURSIVE door AS (
  SELECT p.t, p.p, x.r, x.c
  FROM ports p
  JOIN pic x ON x.t = p.t
   AND (p.side = 'N' AND x.r = 1 OR p.side = 'S' AND x.r = :k
        OR p.side = 'W' AND x.c = 1 OR p.side = 'E' AND x.c = :k)
),
walk(t, src, r, c, d) AS (
  SELECT t, p, r, c, 0 FROM door
  UNION
  SELECT w.t, w.src, x.r, x.c, w.d + 1
  FROM walk w JOIN pic x ON x.t = w.t AND abs(x.r - w.r) + abs(x.c - w.c) = 1
  WHERE w.d < :k * :k
)
SELECT w.t, w.src, door.p, min(w.d)
FROM walk w JOIN door ON door.t = w.t AND door.r = w.r AND door.c = w.c
WHERE door.p <> w.src
GROUP BY 1, 2, 3;

-- Graph of the doors inside one level-up block, and shortest paths in it.
CREATE TEMP TABLE nodes(t text, id int, side text, off bigint, outer_side text, outer_off bigint);
CREATE TEMP TABLE edges(t text, a int, b int, w bigint);
CREATE TEMP TABLE sp(t text, src int, node int, d bigint, PRIMARY KEY (t, src, node));

DO $$
DECLARE
  n int := current_setting('aoc.n')::int;
  size bigint := 1;           -- side of a child block, in rooms
  changed int;
BEGIN
  FOR level IN 1 .. current_setting('aoc.expansions')::int + 1 LOOP
    TRUNCATE nodes, edges, sp;

    -- Every door of every child block. A node id packs (row, column, door).
    -- Doors on the block's outer edge also get their side and offset in the
    -- bigger block.
    INSERT INTO nodes
    SELECT x.t, ((x.r - 1) * n + (x.c - 1)) * 100 + p.p, p.side, p.off,
           CASE WHEN p.side = 'W' AND x.c = 1 OR p.side = 'E' AND x.c = n
                  OR p.side = 'N' AND x.r = 1 OR p.side = 'S' AND x.r = n THEN p.side END,
           CASE WHEN p.side IN ('W', 'E') THEN (x.r - 1) * size ELSE (x.c - 1) * size END + p.off
    FROM tmpl x JOIN ports p ON p.t = x.u;

    -- Inside a child: its own door-to-door distances.
    INSERT INTO edges
    SELECT x.t, ((x.r - 1) * n + (x.c - 1)) * 100 + d.a, ((x.r - 1) * n + (x.c - 1)) * 100 + d.b, d.d
    FROM tmpl x JOIN dist d ON d.t = x.u;

    -- Between neighbours: facing doors at the same offset are one step apart.
    INSERT INTO edges
    SELECT a.t, a.id, b.id, 1
    FROM nodes a JOIN nodes b ON b.t = a.t AND b.off = a.off
     AND (a.side = 'E' AND b.side = 'W' AND b.id / 100 = a.id / 100 + 1 AND (a.id / 100) % n <> n - 1
       OR a.side = 'W' AND b.side = 'E' AND b.id / 100 = a.id / 100 - 1 AND (a.id / 100) % n <> 0
       OR a.side = 'S' AND b.side = 'N' AND b.id / 100 = a.id / 100 + n
       OR a.side = 'N' AND b.side = 'S' AND b.id / 100 = a.id / 100 - n);

    -- Shortest paths from every outer door: keep relaxing edges until no
    -- distance improves.
    INSERT INTO sp SELECT t, id, id, 0 FROM nodes WHERE outer_side IS NOT NULL;
    LOOP
      INSERT INTO sp
      SELECT s.t, s.src, e.b, min(s.d + e.w)
      FROM sp s JOIN edges e ON e.t = s.t AND e.a = s.node
      GROUP BY 1, 2, 3
      ON CONFLICT (t, src, node) DO UPDATE SET d = excluded.d WHERE sp.d > excluded.d;
      GET DIAGNOSTICS changed = ROW_COUNT;
      EXIT WHEN changed = 0;
    END LOOP;

    -- The new summary: outer doors that reach another outer door.
    CREATE TEMP TABLE new_dist AS
    SELECT s.t, s.src AS a, s.node AS b, s.d
    FROM sp s JOIN nodes o ON o.t = s.t AND o.id = s.node AND o.outer_side IS NOT NULL
    WHERE s.node <> s.src;

    TRUNCATE ports, dist;
    INSERT INTO ports
    SELECT o.t, o.id, o.outer_side, o.outer_off
    FROM nodes o WHERE o.outer_side IS NOT NULL
      AND EXISTS (SELECT FROM new_dist d WHERE d.t = o.t AND d.a = o.id);
    INSERT INTO dist SELECT * FROM new_dist;
    DROP TABLE new_dist;

    -- Renumber the doors 1, 2, 3, ... so ids stay small at the next level.
    CREATE TEMP TABLE renum AS
    SELECT t, p AS old, row_number() OVER (PARTITION BY t ORDER BY side, off) AS new FROM ports;
    UPDATE dist d SET a = ra.new, b = rb.new
    FROM renum ra, renum rb
    WHERE ra.t = d.t AND ra.old = d.a AND rb.t = d.t AND rb.old = d.b;
    UPDATE ports p SET p = r.new FROM renum r WHERE r.t = p.t AND r.old = p.p;
    DROP TABLE renum;

    size := size * n;
  END LOOP;
END $$;

-- The whole workshop is room T at the top level: the shortest way from a door
-- on its left edge to a door on its right edge.
SELECT min(d.d) AS answer
FROM dist d
JOIN ports a ON a.t = d.t AND a.p = d.a
JOIN ports b ON b.t = d.t AND b.p = d.b
WHERE d.t = 'T' AND a.side = 'W' AND b.side = 'E';
