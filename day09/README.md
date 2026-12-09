# Day 9: Peaceful Parlor

A board of traces (`| - F 7 L J`), obstructions (`#`) and damaged traces (`.`).
Every trace connects in exactly two directions. Deduce as many damaged traces as
possible and add up their print times.

## Loading

```sql
CREATE TEMP TABLE board(r int, c int, ch text, PRIMARY KEY (r, c));
INSERT INTO board
SELECT r, c, ch
FROM lines, string_to_table(line, NULL) WITH ORDINALITY AS s(ch, c);
```

One row per tile, and a small `shapes` table that says for every trace which of
its sides (`n e s w`) connect, plus its base print time.

## What a damaged tile knows

Each side of a damaged tile is decided by the tile next to it on that side:

| neighbour | that side |
|---|---|
| off the board, or `#` | doesn't connect |
| a known trace | connects exactly if the neighbour connects back |
| another damaged tile | unknown |

That's `pg_temp.side(neighbour, connects_back)`. A tile's known sides rule out
shapes, and if **exactly one** of the six shapes fits, the tile must be that
shape. (This covers all the puzzle's cases: two sides known to connect, two
known not to, or three sides known.)

## Deducing until nothing changes

```sql
DO $$
DECLARE changed int;
BEGIN
  LOOP
    WITH sides AS (... the four sides of every damaged tile ...),
    deduced AS (
      SELECT d.r, d.c, min(sh.ch) AS ch
      FROM sides d
      JOIN shapes sh ON (d.n IS NULL OR d.n = sh.n) AND ... same for e, s, w
      GROUP BY d.r, d.c
      HAVING count(*) = 1
    )
    UPDATE board b SET ch = d.ch FROM deduced d WHERE b.r = d.r AND b.c = d.c;
    GET DIAGNOSTICS changed = ROW_COUNT;
    EXIT WHEN changed = 0;
  END LOOP;
END $$;
```

- `sides` joins each damaged tile to its four neighbours (with `LEFT JOIN`, so
  a missing neighbour off the edge comes through as `NULL`) and to their shapes.
- `deduced` joins every damaged tile to every shape that agrees with all its
  known sides (an unknown side, `NULL`, fits anything) and keeps the tiles with
  exactly one match. With one match, `min(sh.ch)` is that shape.
- The `UPDATE` writes those shapes into the board. A newly placed trace gives
  its damaged neighbours new information, so the loop runs another round, until
  a round deduces nothing.

This time it's a small PL/pgSQL loop instead of a recursive query: each round
needs to look at the whole board as updated by the previous round, and
updating the table in place is the simplest way to do that. `GET DIAGNOSTICS
... ROW_COUNT` tells how many tiles the round filled in.

## Print time

```sql
SELECT sum(sh.cost * (1 + (b.r - 1) + 1000 * (b.c - 1))) AS answer
FROM board b JOIN shapes sh USING (ch);
```

Joining to `shapes` keeps only traces (obstructions and still-damaged tiles have
no shape). Rows and columns are numbered from 1, so the position factor is
`1 + (r-1) + 1000·(c-1)`.

Tested on all three examples (290521, 50104, 1853455) and against a separate
Python version on a generated 141×141 board (about 1 s).

## Part 2: one closed loop through every tile

Now every non-obstruction tile must be a trace, and together they must form a
single closed loop. Working tile by tile isn't enough any more, so part 2
reasons about the **links** between neighbouring tiles instead.

### Links

```sql
CREATE TEMP TABLE links(a int, b int, val bool, PRIMARY KEY (a, b));
```

One row per pair of neighbouring tiles. A tile's id is `r * 1000 + c`, so a
neighbour to the right is `+1` and one below is `+1000`. `val` is `true` if
the loop uses the link, `false` if it doesn't, `NULL` while unknown.
Undamaged traces set their own links at the start. Links to obstructions or off
the board don't exist at all.

`ends(id, a, b, nb)` lists every link from both of its tiles (`nb` is the tile
on the other side), with an index on `id`, so "the links of tile X" is a quick
lookup.

### Rule 1: every tile uses exactly two links

```sql
WITH st AS (
  SELECT e.id, count(*) FILTER (WHERE l.val) AS used,
               count(*) FILTER (WHERE l.val IS NULL) AS open
  ...
)
-- used = 2         -> the open links are not used
-- used + open = 2  -> the open links are used
```

This is part 1's rule, but on links. It's stronger: a damaged tile can learn
one link from a neighbour, another from a different rule, and so on, without
being fully known yet.

### Rule 2: no loop may close early

When rule 1 gets stuck, look at the chains of used links. Every chain is a path
with two end tiles. If an unknown link joins **the two ends of the same chain**,
using it would close a loop that leaves out other tiles, so it can't be used.
(Unless the chain already covers every tile; then that link finishes the
answer.)

```sql
WITH RECURSIVE deg AS (... number of used links per tile ...),
walk(start, prev, cur, len) AS (
  SELECT id, NULL::int, id, 1 FROM deg WHERE d = 1
  UNION ALL
  SELECT w.start, w.cur, e.nb, w.len + 1
  FROM walk w JOIN ends e ON e.id = w.cur JOIN links l USING (a, b)
  WHERE l.val AND e.nb IS DISTINCT FROM w.prev
)
```

The recursive query walks every chain from each of its end tiles (the tiles
with one used link), one step per round, never stepping back to `prev`. It
stops at the other end, where there is nowhere further to go. `len` counts the
tiles on the chain. Each pair `(start, finish)` then marks the link between them,
if there is one and it's still unknown, as unused.

### The loop

A small PL/pgSQL loop runs rule 1 until it stops changing anything, then rule 2
once, then back to rule 1, and stops when neither rule changes anything. On the
real input that's 57 rounds of rule 1 and just 5 of rule 2, and every link
gets decided: no guessing or backtracking needed.

The tile count is needed inside the `DO` block, where psql variables don't
work, so it's passed with `set_config('aoc.total', ...)` and read back with
`current_setting('aoc.total')`.

### Print time

Each tile's two used links give its shape: `bool_or(e.nb = e.id - 1000)` is
"connects up", and so on. These four flags are matched against the `shapes`
table, and the print time is summed the same way as part 1.

Tested on both examples (662985, 2663193). On the real input it takes about
4 s. A separate Python solver gives the same answer and confirms that the
result is a single loop through every tile.
