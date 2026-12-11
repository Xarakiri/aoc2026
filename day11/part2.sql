CREATE TEMP TABLE lines(n serial, line text);
\copy lines(line) FROM pstdin

-- op '+': acc = acc + x;  op '-': acc = x - acc.
-- cmp/y: the optional condition "if acc < y" / "if acc > y".
CREATE TEMP TABLE prog AS
SELECT n,
       CASE WHEN m[1] IS NOT NULL THEN '+' ELSE '-' END AS op,
       coalesce(m[1], m[2])::numeric AS x,
       m[3] AS cmp,
       m[4]::numeric AS y
FROM lines, regexp_match(line, '^acc = (?:acc \+ (-?\d+)|(-?\d+) - acc)(?: if acc ([<>]) (-?\d+))?$') AS m
WHERE m IS NOT NULL;

\if :{?item} \else \set item 2026 \endif

-- Work backwards from the item number. Each row holds, for one line n, the
-- set of acc values that end up as the item number when the program runs
-- from line n on, as sorted, non-touching ranges [lo[i], hi[i]].
-- Going back over a line, every range turns into the acc values before that
-- line which land in it: at most two ranges, one where the line runs and one
-- where it doesn't. Unbounded ends are numeric 'Infinity'.
WITH RECURSIVE back(n, lo, hi) AS (
  SELECT (SELECT max(n) FROM prog) + 1, ARRAY[:item::numeric], ARRAY[:item::numeric]
  UNION ALL
  SELECT p.n, m.lo, m.hi
  FROM back b
  JOIN prog p ON p.n = b.n - 1,
  LATERAL (
    -- Merge ranges that touch (lo = previous hi + 1): number the runs of
    -- touching ranges with a running sum, then one range per run.
    SELECT array_agg(lo ORDER BY lo) AS lo, array_agg(hi ORDER BY lo) AS hi
    FROM (
      SELECT min(lo) AS lo, max(hi) AS hi
      FROM (
        SELECT lo, hi, sum(brk) OVER (ORDER BY lo) AS run
        FROM (
          SELECT lo, hi,
                 CASE WHEN lo = lag(hi) OVER (ORDER BY lo) + 1 THEN 0 ELSE 1 END AS brk
          FROM (
            -- the values for which the line runs: undo the operation, then
            -- keep only the values that satisfy the condition
            SELECT greatest(CASE p.op WHEN '+' THEN r.lo - p.x ELSE p.x - r.hi END,
                            CASE p.cmp WHEN '>' THEN p.y + 1 ELSE '-Infinity' END) AS lo,
                   least(CASE p.op WHEN '+' THEN r.hi - p.x ELSE p.x - r.lo END,
                         CASE p.cmp WHEN '<' THEN p.y - 1 ELSE 'Infinity' END) AS hi
            FROM unnest(b.lo, b.hi) AS r(lo, hi)
            UNION ALL
            -- the values for which the condition fails: unchanged
            SELECT greatest(r.lo, CASE p.cmp WHEN '<' THEN p.y ELSE '-Infinity' END),
                   least(r.hi, CASE p.cmp WHEN '>' THEN p.y ELSE 'Infinity' END)
            FROM unnest(b.lo, b.hi) AS r(lo, hi)
            WHERE p.cmp IS NOT NULL
          ) parts
          WHERE lo <= hi
        ) marked
      ) numbered
      GROUP BY run
    ) merged
  ) m
)
SELECT sum(r.hi - r.lo + 1) AS answer
FROM back, unnest(lo, hi) AS r(lo, hi)
WHERE n = 1;
