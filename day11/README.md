# Day 11: Sprawling Warehouse

A program for a machine with one register, `acc`. Each line is
`acc = acc + X` or `acc = X - acc`, optionally followed by `if acc < Y` or
`if acc > Y`. Start with `acc = 2026`, run every line once from top to bottom,
and report `acc`.

## Parsing

```sql
SELECT n,
       CASE WHEN m[1] IS NOT NULL THEN '+' ELSE '-' END AS op,
       coalesce(m[1], m[2])::bigint AS x,
       m[3] AS cmp,
       m[4]::bigint AS y
FROM lines, regexp_match(line,
  '^acc = (?:acc \+ (-?\d+)|(-?\d+) - acc)(?: if acc ([<>]) (-?\d+))?$') AS m
WHERE m IS NOT NULL;
```

One regular expression covers every form:

- `(?:acc \+ (-?\d+)|(-?\d+) - acc)`: either `acc + X` (X lands in group 1)
  or `X - acc` (X lands in group 2). Whichever group is filled tells the
  operation.
- `(?: if acc ([<>]) (-?\d+))?`: the optional condition, with the comparison in
  group 3 and Y in group 4. Without a condition both are `NULL`.
- `(?: ... )` groups without capturing, so only the four useful parts become
  `m[1]` to `m[4]`.

## Running it

```sql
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
```

The recursive query is the machine: each round joins the current row to the
next instruction (`p.n = r.n + 1`) and computes the new `acc`. If the
instruction has a condition that doesn't hold, `acc` stays the same.
Otherwise it's `acc + x` or `x - acc`. It stops after the last line, where
there's no next instruction to join. The last row holds the answer.

The item number is a psql variable (`-v item=...`, default 2026).

Tested on the example (3545).

## Part 2: every location that gives 2026

Now the program runs the other way round: it turns a location ID (any
integer, even negative) into an item number. Count the location IDs that come
out as 2026.

There are far too many integers to try, so the program is run **backwards**
on whole ranges of values.

### One line backwards

Take a range `[lo, hi]` of values that are fine *after* a line. Which values
*before* the line land in it?

- **The line runs** (its condition holds, or it has none): undo the operation.
  `acc + x` in `[lo, hi]` means acc in `[lo - x, hi - x]`. `x - acc` in
  `[lo, hi]` means acc in `[x - hi, x - lo]` (the ends swap). Then keep only
  the values for which the condition holds: `if acc < y` means `acc <= y - 1`,
  `if acc > y` means `acc >= y + 1`.
- **The line doesn't run** (condition fails): the value passes through
  unchanged, so it's the part of `[lo, hi]` where the condition fails
  (`acc >= y` for `<`, `acc <= y` for `>`).

So each range becomes at most two ranges. Starting from `[2026, 2026]` after
the last line and going back to the first gives every location ID that works.
Ranges can be unbounded, which `numeric` handles with `'Infinity'` and
`'-Infinity'` (`'Infinity' - 5` is still `'Infinity'`).

The resulting ranges never overlap: the program sends each value to exactly
one result, so values leading to different ranges are different. That means
the answer is just the sum of the range lengths.

### Merging ranges that touch

On the real input the ranges keep splitting, and without merging their number
explodes (a quick Python test didn't finish in five minutes). Most of the
pieces touch each other, though (`[5, 9]` and `[10, 20]`), and merging those
keeps it at about 131,000 ranges.

A recursive query can't group its own rows, so, as on days 7 and 10, each row
holds one whole step: all its ranges as two arrays, `lo` and `hi`. A step
unpacks them with `unnest(b.lo, b.hi)`, works out the new ranges, and merges
them in a subquery:

```sql
SELECT lo, hi,
       CASE WHEN lo = lag(hi) OVER (ORDER BY lo) + 1 THEN 0 ELSE 1 END AS brk
...
SELECT lo, hi, sum(brk) OVER (ORDER BY lo) AS run
...
SELECT min(lo), max(hi) ... GROUP BY run
```

This is the "gaps and islands" pattern:

1. Sorted by `lo`, mark each range with 1 if it starts a new group and 0 if it
   continues the previous one (it starts right after the previous `hi`).
2. A running `sum` of those marks numbers the groups.
3. One range per group: from its smallest `lo` to its largest `hi`.

Then `array_agg(... ORDER BY lo)` packs the merged ranges into the next row.

### Answer

```sql
SELECT sum(r.hi - r.lo + 1) AS answer
FROM back, unnest(lo, hi) AS r(lo, hi)
WHERE n = 1;
```

Tested on the example (40). On the real input it takes about 1.3 s. A Python
version of the same method gives the same count, and running the program
forwards on 20,000 random values from the ranges (plus the values just outside
each one) confirmed that exactly the values inside give 2026.
