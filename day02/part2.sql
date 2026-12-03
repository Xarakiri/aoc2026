-- Day 2, part 2: greedily reorder the program so every move is as long as possible.
--
-- Greedy always prefers the colour the robot stands on (distance 6), then the one
-- just behind it (5), and so on. So it uses up all of the current colour, then moves
-- to the nearest remaining colour behind it: r, v, b, g, y, o. Each colour's run
-- costs its first move (from the previous colour) plus 6 for every repeat.
CREATE TEMP TABLE lines(n serial, line text);
\copy lines(line) FROM pstdin

WITH counts AS (
  -- colours numbered r=0 ... v=5
  SELECT strpos('roygbv', c) - 1 AS color, count(*) AS cnt
  FROM (SELECT string_agg(line, '') AS program FROM lines),
       string_to_table(program, NULL) AS c
  GROUP BY 1
),
runs AS (
  -- visit order r, v, b, g, y, o; robot starts on red
  SELECT color, cnt,
         lag(color, 1, 0) OVER (ORDER BY (6 - color) % 6) AS prev
  FROM counts
)
SELECT sum((color - prev + 5) % 6 + 1 + 6 * (cnt - 1)) AS answer
FROM runs;
