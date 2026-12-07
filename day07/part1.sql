-- Day 7, part 1: follow the location instructions to find the SHOVEL.
CREATE TEMP TABLE lines(line text);
\copy lines FROM pstdin

-- one row per instruction:
--   X is at 1,2            -> kind 'at',      x, y
--   Y is -2,+8 from X      -> kind 'from',    x, y = offset, r1 = X
--   Z is between X and Y   -> kind 'between', r1 = X, r2 = Y
CREATE TEMP TABLE ins AS
SELECT m[1] AS name, 'at' AS kind, m[2]::numeric AS x, m[3]::numeric AS y, NULL AS r1, NULL AS r2
FROM lines, regexp_match(line, '^(\w+) is at (-?\d+),(-?\d+)$') AS m
WHERE m IS NOT NULL
UNION ALL
SELECT m[1], 'from', m[2]::numeric, m[3]::numeric, m[4], NULL
FROM lines, regexp_match(line, '^(\w+) is ([+-]?\d+),([+-]?\d+) from (\w+)$') AS m
WHERE m IS NOT NULL
UNION ALL
SELECT m[1], 'between', NULL, NULL, m[2], m[3]
FROM lines, regexp_match(line, '^(\w+) is between (\w+) and (\w+)$') AS m
WHERE m IS NOT NULL;

-- Each step holds every known location as one JSON map  name -> [x, y]
-- and adds every location whose references are already known. A recursive
-- query can only refer to itself once per step, so keeping the whole map in
-- one row is what lets "between" look up two locations at once.
WITH RECURSIVE step(i, known) AS (
  SELECT 0, jsonb_object_agg(name, jsonb_build_array(x, y))
  FROM ins WHERE kind = 'at'
  UNION ALL
  SELECT i + 1, known || (
    SELECT jsonb_object_agg(name, CASE kind
      WHEN 'from' THEN jsonb_build_array(
        (known -> r1 ->> 0)::numeric + x,
        (known -> r1 ->> 1)::numeric + y)
      WHEN 'between' THEN jsonb_build_array(
        ((known -> r1 ->> 0)::numeric + (known -> r2 ->> 0)::numeric) / 2,
        ((known -> r1 ->> 1)::numeric + (known -> r2 ->> 1)::numeric) / 2)
    END)
    FROM ins
    WHERE kind <> 'at' AND NOT known ? name
      AND known ? r1 AND (kind = 'from' OR known ? r2)
  )
  FROM step
  -- stop once SHOVEL is known; "known || NULL" (nothing new) also ends it
  WHERE NOT known ? 'SHOVEL'
)
SELECT trim_scale((known -> 'SHOVEL' ->> 0)::numeric) || ',' ||
       trim_scale((known -> 'SHOVEL' ->> 1)::numeric) AS answer
FROM step
WHERE known ? 'SHOVEL';
