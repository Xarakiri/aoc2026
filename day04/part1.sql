-- Day 4, part 1: shortest repeating instruction list that matches each barcode.
--
-- Instructions of length p print a barcode where position i gets instruction i % p.
-- So p works when, for every remainder i % p, the known colours at those positions
-- all agree. The answer for a barcode is the smallest p that works.
CREATE TEMP TABLE barcodes(b serial, code text);
\copy barcodes(code) FROM pstdin

-- the known colours, with 0-based positions
CREATE TEMP TABLE known AS
SELECT b, i - 1 AS i, ch
FROM barcodes, string_to_table(code, NULL) WITH ORDINALITY AS s(ch, i)
WHERE ch <> '?';

-- every (barcode, p) where some remainder class has two different colours
CREATE TEMP TABLE bad AS
SELECT DISTINCT k.b, p
FROM known k
JOIN barcodes USING (b)
CROSS JOIN generate_series(1, length(code)) AS p
GROUP BY k.b, p, k.i % p
HAVING count(DISTINCT ch) > 1;

SELECT sum(best) AS answer
FROM (
  SELECT (SELECT min(len)
          FROM generate_series(1, length(code)) AS len
          WHERE NOT EXISTS (SELECT 1 FROM bad WHERE bad.b = barcodes.b AND bad.p = len)) AS best
  FROM barcodes
);
