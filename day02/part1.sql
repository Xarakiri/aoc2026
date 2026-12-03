-- Day 2, part 1: total distance travelled along the repeating roygbv waypoints.
CREATE TEMP TABLE lines(n serial, line text);
\copy lines(line) FROM pstdin

WITH steps AS (
  -- one row per instruction; colours numbered r=0 ... v=5; robot starts on red
  SELECT strpos('roygbv', c) - 1 AS color,
         lag(strpos('roygbv', c) - 1, 1, 0) OVER (ORDER BY i) AS prev
  FROM (SELECT string_agg(line, '' ORDER BY n) AS program FROM lines),
       string_to_table(program, NULL) WITH ORDINALITY AS s(c, i)
)
-- distance to the next waypoint of a colour: 1..6 (6 when it's the same colour)
SELECT sum((color - prev + 5) % 6 + 1) AS answer
FROM steps;
