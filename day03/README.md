# Day 3: Foggy Forest

Interactive picture of the solution: open [`visualization.html`](visualization.html) in a browser.

The input is a grid of trees (`#`) and ground (`.`). Count the squares whose
four corners are all trees.

## Loading the grid into a table of trees

```sql
CREATE TEMP TABLE lines(r serial, line text);
\copy lines(line) FROM pstdin

CREATE TEMP TABLE trees(r int, c int, PRIMARY KEY (r, c));
INSERT INTO trees
SELECT r, c
FROM lines, string_to_table(line, NULL) WITH ORDINALITY AS s(ch, c)
WHERE ch = '#';
```

- `serial` gives each line its row number `r`.
- `string_to_table(line, NULL) WITH ORDINALITY` splits a line into characters
  with their column number `c`.
- Only the trees are kept, so the table is just a list of tree positions `(r, c)`.
- `PRIMARY KEY (r, c)` builds an index, so "is there a tree at (r, c)?" is a fast
  lookup. Everything below is a series of such lookups.

## Part 1: squares lined up with the grid

```sql
SELECT count(*) AS answer
FROM trees tl
JOIN trees tr ON tr.r = tl.r AND tr.c > tl.c
JOIN trees bl ON bl.r = tl.r + (tr.c - tl.c) AND bl.c = tl.c
JOIN trees br ON br.r = bl.r AND br.c = tr.c;
```

Build each square from its top edge:

1. `tl` and `tr` are two trees in the same row, `tr` to the right. They're the
   top-left and top-right corners, and the gap `tr.c - tl.c` is the side length.
2. `bl` is the tree that many rows below `tl` (bottom-left corner).
3. `br` is the tree in that same lower row, below `tr` (bottom-right corner).

Each row that survives all the joins is one square. The top-left corner and the
side length fix a square completely, so no square is counted twice.

## Part 2: squares at any rotation

A tilted square still has corners on grid points. Describe one side as an
offset `(dr, dc)`: `dr` rows down and `dc` columns across, from corner `a` to
corner `b`.

Turning that offset by 90° gives `(-dc, dr)`. It has the same length and is at
a right angle, so it's the next side of the square. The four corners are:

```
a
b = a + (dr, dc)
c = b + (-dc, dr)
d = a + (-dc, dr)
```

For a grid-aligned square `dr = 0`, which is exactly part 1.

**Counting each square once.** Going around a square, its four sides point in
four directions that are each a 90° turn from the last, so exactly one of them
points "right and not up": `dc > 0` and `dr >= 0`. Only using that side means
each square is found once instead of four times.

```sql
SELECT count(*) AS answer
FROM trees a
JOIN trees b ON b.c > a.c AND b.r >= a.r
JOIN trees c ON c.r = b.r - (b.c - a.c) AND c.c = b.c + (b.r - a.r)
JOIN trees d ON d.r = a.r - (b.c - a.c) AND d.c = a.c + (b.r - a.r);
```

Here `b.r - a.r` is `dr` and `b.c - a.c` is `dc`.

This tries every suitable pair of trees as a side, which is fine for this input
(141 rows, about 0.2 s). `ANALYZE trees` gives Postgres row counts so it picks a
good join plan.

The result was checked against a separate Python brute force, which gives the
same answer on the real input.
