-- Day 4, part 2: the whole input is one barcode (newlines removed).
--
-- Length p fails exactly when two known positions with different colours are a
-- multiple of p apart (then they'd be printed by the same instruction). So:
--   1. collect every gap j - i between two different known colours;
--   2. p fails if some multiple of p is one of those gaps;
--   3. the answer is the smallest p that doesn't fail.
CREATE TEMP TABLE lines(n serial, line text);
\copy lines(line) FROM pstdin

CREATE TEMP TABLE known AS
SELECT i, ch
FROM (SELECT string_agg(line, '' ORDER BY n) AS code FROM lines),
     string_to_table(code, NULL) WITH ORDINALITY AS s(ch, i)
WHERE ch <> '?';

CREATE TEMP TABLE gaps AS
SELECT DISTINCT b.i - a.i AS gap
FROM known a
JOIN known b ON b.i > a.i AND b.ch <> a.ch;
CREATE INDEX ON gaps (gap);
ANALYZE gaps;

SELECT min(p) AS answer
FROM generate_series(1, (SELECT sum(length(line)) FROM lines)) AS p
WHERE NOT EXISTS (
  SELECT 1
  FROM generate_series(p, (SELECT max(gap) FROM gaps), p) AS m
  JOIN gaps ON gap = m
);
