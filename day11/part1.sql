CREATE TEMP TABLE lines(n serial, line text);
\copy lines(line) FROM pstdin

-- op '+': acc = acc + x;  op '-': acc = x - acc.
-- cmp/y: the optional condition "if acc < y" / "if acc > y".
CREATE TEMP TABLE prog AS
SELECT n,
       CASE WHEN m[1] IS NOT NULL THEN '+' ELSE '-' END AS op,
       coalesce(m[1], m[2])::bigint AS x,
       m[3] AS cmp,
       m[4]::bigint AS y
FROM lines, regexp_match(line, '^acc = (?:acc \+ (-?\d+)|(-?\d+) - acc)(?: if acc ([<>]) (-?\d+))?$') AS m
WHERE m IS NOT NULL;

\if :{?item} \else \set item 2026 \endif

-- Run the program: one row per instruction executed.
WITH RECURSIVE run(n, acc) AS (
  SELECT 0, :item::bigint
  UNION ALL
  SELECT p.n,
         CASE WHEN p.cmp = '<' AND NOT r.acc < p.y THEN r.acc
              WHEN p.cmp = '>' AND NOT r.acc > p.y THEN r.acc
              WHEN p.op = '+' THEN r.acc + p.x
              ELSE p.x - r.acc END
  FROM run r JOIN prog p ON p.n = r.n + 1
)
SELECT acc AS answer FROM run ORDER BY n DESC LIMIT 1;
