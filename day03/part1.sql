-- Day 3, part 1: count grid-aligned squares whose four corners are all trees.
CREATE TEMP TABLE lines(r serial, line text);
\copy lines(line) FROM pstdin

CREATE TEMP TABLE trees(r int, c int, PRIMARY KEY (r, c));
INSERT INTO trees
SELECT r, c
FROM lines, string_to_table(line, NULL) WITH ORDINALITY AS s(ch, c)
WHERE ch = '#';

-- pick the top edge (two trees in one row, d apart), then check the two
-- corners d rows below
SELECT count(*) AS answer
FROM trees tl
JOIN trees tr ON tr.r = tl.r AND tr.c > tl.c
JOIN trees bl ON bl.r = tl.r + (tr.c - tl.c) AND bl.c = tl.c
JOIN trees br ON br.r = bl.r AND br.c = tr.c;
