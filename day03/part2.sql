-- Day 3, part 2: count squares of trees at any rotation.
--
-- Take a side from corner a to corner b with offset (dr, dc), and turn it 90 degrees
-- to get the other side (-dc, dr). The four corners are then
--   a,  b = a + (dr, dc),  b + (-dc, dr),  a + (-dc, dr).
-- Every square has exactly one side whose offset has dc > 0 and dr >= 0
-- (going round the square, the four sides point into the four quadrants),
-- so requiring that counts each square once.
CREATE TEMP TABLE lines(r serial, line text);
\copy lines(line) FROM pstdin

CREATE TEMP TABLE trees(r int, c int, PRIMARY KEY (r, c));
INSERT INTO trees
SELECT r, c
FROM lines, string_to_table(line, NULL) WITH ORDINALITY AS s(ch, c)
WHERE ch = '#';
ANALYZE trees;

SELECT count(*) AS answer
FROM trees a
JOIN trees b ON b.c > a.c AND b.r >= a.r
JOIN trees c ON c.r = b.r - (b.c - a.c) AND c.c = b.c + (b.r - a.r)
JOIN trees d ON d.r = a.r - (b.c - a.c) AND d.c = a.c + (b.r - a.r);
