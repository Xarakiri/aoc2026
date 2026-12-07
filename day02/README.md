# Day 2: Fulminating Farmland

Interactive picture of the solution: open [`visualization.html`](visualization.html) in a browser.

The waypoints repeat `roygbv` forever and the robot starts on red. The program
is a string of colours; for each one the robot moves to the next waypoint of
that colour.

## Colours as numbers

Number the colours by their position in `roygbv`: r=0, o=1, y=2, g=3, b=4, v=5.
In SQL that's `strpos('roygbv', c) - 1`.

The distance from colour `from` to the next waypoint of colour `to` is

```
(to - from + 5) % 6 + 1
```

It's always between 1 and 6. `to - from` is the forward gap; the `+ 5 ... + 1`
shifts it so that a gap of 0 (same colour) becomes 6 instead of 0, because the
robot has to go all the way around to the next waypoint of its own colour.
Adding 5 also keeps the number positive before `%`.

## Loading

```sql
CREATE TEMP TABLE lines(n serial, line text);
\copy lines(line) FROM pstdin
```

`serial` numbers the lines in the order they're read. If the program wraps over
several lines, `string_agg(line, '' ORDER BY n)` joins them back into one string.

## Part 1: run the program as written

```sql
WITH steps AS (
  SELECT strpos('roygbv', c) - 1 AS color,
         lag(strpos('roygbv', c) - 1, 1, 0) OVER (ORDER BY i) AS prev
  FROM (SELECT string_agg(line, '' ORDER BY n) AS program FROM lines),
       string_to_table(program, NULL) WITH ORDINALITY AS s(c, i)
)
SELECT sum((color - prev + 5) % 6 + 1) AS answer
FROM steps;
```

1. **Split.** `string_to_table(program, NULL)` turns the string into one row per
   character. `WITH ORDINALITY` adds `i`, the character's position, so the order
   is kept.
2. **Where was the robot?** The robot is always standing on the colour of the
   previous instruction. `lag(..., 1, 0)` reads that from the row before; for the
   first row there is none, so it defaults to 0 (red, the start).
3. **Add up the moves** with the distance formula.

The distances are worked out inside the `WITH` first because Postgres doesn't
allow a window function like `lag` inside an aggregate like `sum`.

## Part 2: reorder greedily

The robot should always pick the instruction that moves it furthest. A step by
step simulation would work, but there is a shortcut.

- The longest possible move is 6, and you only get it by repeating the colour
  you're standing on. So the robot uses up **all** instructions of its current
  colour before doing anything else.
- When that colour is used up, the next best is the colour just *behind* it
  (distance 5), then two behind (4), and so on. The robot moves to the nearest
  colour behind it that still has instructions left, and again uses all of them.
- Colours it has left behind are used up and never come back, so starting from
  red it simply works through the colours backwards: **r, v, b, g, y, o**,
  skipping any that the program doesn't contain.

So the answer only depends on how many of each colour there are. Each colour is
one "run": a first move from the previous run's colour, then 6 for every repeat.

```sql
WITH counts AS (
  SELECT strpos('roygbv', c) - 1 AS color, count(*) AS cnt
  FROM (SELECT string_agg(line, '') AS program FROM lines),
       string_to_table(program, NULL) AS c
  GROUP BY 1
),
runs AS (
  SELECT color, cnt,
         lag(color, 1, 0) OVER (ORDER BY (6 - color) % 6) AS prev
  FROM counts
)
SELECT sum((color - prev + 5) % 6 + 1 + 6 * (cnt - 1)) AS answer
FROM runs;
```

1. **Count** each colour.
2. **Put the runs in visit order.** `(6 - color) % 6` maps r→0, v→1, b→2, g→3,
   y→4, o→5, which is the order r, v, b, g, y, o.
3. **First move of each run.** `lag(color, 1, 0)` is the previous run's colour
   (red for the first run), and the same distance formula gives the move into
   this colour.
4. **Total** = first move + `6 * (cnt - 1)` for the repeats, summed over all runs.

Example `rybryb`: r×2, b×2, y×2. Runs: r = 6 + 6, then r→b = 4, + 6, then
b→y = 4, + 6. Total 12 + 10 + 10 = 32.

This shortcut was checked against a plain move-by-move simulation in Python,
which gives the same answer on the real input.
