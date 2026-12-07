# Day 5: Rhythmic Factory

The input is a list of microwave buttons like `[9] [*9] [/2] [1->9] [oct] [bksp]`.
Starting from 0, find every number reachable in at most three presses and add
up the distinct ones.

## Loading the buttons

```sql
CREATE TEMP TABLE buttons AS
SELECT m[1] AS label
FROM lines, regexp_matches(line, '\[([^]]*)\]', 'g') AS m;
```

`regexp_matches(..., 'g')` returns every `[...]` on a line, and the capture
group keeps what's inside the brackets: `9`, `*9`, `/2`, `1->9`, `oct`, `bksp`.

## What a press does

`pg_temp.press(label, v)` is a small SQL function: one `CASE` that picks the
button type from its label (with regular expressions) and returns the new value.

| Button | Rule | SQL |
|---|---|---|
| `[A]` | append A; on 0, replace with A | `(v::text \|\| A)::numeric` |
| `[*A]` | multiply | `v * A` |
| `[/A]` | divide, rounded down | `div(v, A)` |
| `[A->B]` | replace every A with B | `replace(v::text, A, B)::numeric` |
| `[oct]` | octal digits, read as a number | `pg_temp.oct(v)` |
| `[bksp]` | drop last digit; one digit becomes 0 | `left(v::text, -1)::numeric` |

Most rules are text operations on the digits, so the value is turned into text,
changed, and turned back into a number. Reading it back also drops any leading
zeros a replacement creates (`10` with `[1->0]` gives `00`, which is `0`).

Values are `numeric`, not `bigint`. Three presses of `[*A]` or of a long
`[A]` button can easily go past what `bigint` holds, and `numeric` has no size
limit.

### Octal

Postgres has `to_oct`, but only for `bigint`, so `pg_temp.oct` does it by hand
with a small recursive query: keep dividing by 8 and put each remainder in front
of the digits so far.

```sql
WITH RECURSIVE r(q, digits) AS (
  SELECT n, ''
  UNION ALL
  SELECT div(q, 8), mod(q, 8)::text || digits FROM r WHERE q > 0
)
SELECT coalesce(nullif(digits, ''), '0')::numeric FROM r WHERE q = 0
```

For 123: 123 → 15 r 3 → 1 r 7 → 0 r 1, giving `173`. For 0 there are no
digits at all, so it returns `0`.

Functions in the `pg_temp` schema are temporary like the tables, and disappear
when the session ends.

## Part 1: three presses

```sql
WITH RECURSIVE reach(v, presses) AS (
  SELECT 0::numeric, 0
  UNION
  SELECT pg_temp.press(label, v), presses + 1
  FROM reach, buttons
  WHERE presses < 3
)
SELECT sum(DISTINCT v) AS answer FROM reach;
```

A recursive query that works like a breadth-first search:

1. Start with the screen showing 0 after 0 presses.
2. Each round, press every button on every value from the previous round
   (`FROM reach, buttons` pairs them all up), one press later.
3. Stop after 3 presses.

`UNION` (not `UNION ALL`) drops repeated `(value, presses)` rows, so a value
reached several ways in the same round is only expanded once. At the end,
`sum(DISTINCT v)` counts each number once, whichever round it was first reached
in. "At most three presses" is covered because rounds 0, 1 and 2 are kept too.

## Part 2: any number of presses, four-digit screen

Now there's no limit on presses, but the screen shows at most four digits, and
a press that would go past that does nothing. So every value is between 0 and
9999, and there are at most 10,000 of them. Find them all and add them up.

```sql
WITH RECURSIVE reach(v) AS (
  SELECT 0::numeric
  UNION
  SELECT nv
  FROM reach, buttons, pg_temp.press(label, v) AS nv
  WHERE nv <= 9999
)
SELECT sum(v) AS answer FROM reach;
```

This is a flood fill: press every button on every newly found value, keep the
results, repeat.

- **Why it stops.** In a recursive query, `UNION` throws away any row that's
  already in the result, so each round only carries the values that are new.
  Once a round finds nothing new, the recursion ends. With at most 10,000
  possible values that has to happen.
- **Overflow.** `WHERE nv <= 9999` drops presses that would go past four digits.
  The real button "does nothing" there, which leaves the screen on a value we
  already have, so dropping the row loses nothing.
- **No press count.** Part 1 kept `presses` in each row to stop after three.
  Here it's left out on purpose: with it, the same value reached after 5 and
  after 6 presses would be two different rows and the recursion would never end.

`pg_temp.press` and `pg_temp.oct` are the same as in part 1.

Both parts were checked against a separate Python version on the real input.
