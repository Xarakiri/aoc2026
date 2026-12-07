# Day 7: Lava Flows

The input describes named locations three ways: at fixed coordinates, as an
offset from another location, or halfway between two others. Find the SHOVEL.

## Parsing

```sql
SELECT m[1] AS name, 'at' AS kind, m[2]::numeric AS x, m[3]::numeric AS y, NULL AS r1, NULL AS r2
FROM lines, regexp_match(line, '^(\w+) is at (-?\d+),(-?\d+)$') AS m
WHERE m IS NOT NULL
UNION ALL
...
```

One regular expression per kind of line, glued together with `UNION ALL`, gives
one table of instructions:

| kind | example | stored |
|---|---|---|
| `at` | `A is at 10606,13707` | `x, y` |
| `from` | `B is +17,-161 from A` | offset in `x, y`, `r1 = A` |
| `between` | `D is between E and B` | `r1 = E`, `r2 = B` |

`WHERE m IS NOT NULL` matters: `regexp_match` returns `NULL` for a line that
doesn't match instead of dropping it. Without the filter every line would come
through all three branches, mostly as rows with a `NULL` name.

## Resolving the locations

The natural plan is "start from the known locations, keep adding any location
whose references are known, until the SHOVEL is known". The snag: a recursive
query may refer to itself only **once** per step, but `between` needs to look
up **two** known locations at the same time.

The fix is to keep everything known in a single row, as a JSON map from name
to `[x, y]`:

```sql
WITH RECURSIVE step(i, known) AS (
  SELECT 0, jsonb_object_agg(name, jsonb_build_array(x, y))
  FROM ins WHERE kind = 'at'
  UNION ALL
  SELECT i + 1, known || (
    SELECT jsonb_object_agg(name, CASE kind
      WHEN 'from' THEN ... known -> r1 ... + offset
      WHEN 'between' THEN ... (known -> r1 + known -> r2) / 2
    END)
    FROM ins
    WHERE kind <> 'at' AND NOT known ? name
      AND known ? r1 AND (kind = 'from' OR known ? r2)
  )
  FROM step
  WHERE NOT known ? 'SHOVEL'
)
```

1. **Start:** a map of every `at` location.
2. **Each step:** go through the instructions not yet in the map (`NOT known ?
   name`) whose references are all in it (`known ? r1`, and `known ? r2` for
   `between`). Work out their coordinates, collect them into a small map with
   `jsonb_object_agg`, and merge it into the big one with `||`.
3. **Stop** when the SHOVEL is in the map. If a step finds nothing new, the
   inner query gives `NULL`, `known || NULL` is `NULL`, and the recursion also
   ends, so an unsolvable input can't loop forever.

Because the map is a column of the current row, the subquery can read it as
many times as it likes, which is what `between` needs.

Each step resolves a whole "layer" of locations at once, so the number of steps
is the length of the longest chain of references, not the number of lines.
Extra instructions that the SHOVEL doesn't depend on get resolved along the way
too, which is harmless. Instructions that reference unknown names (like
`G is +0,-0 from H` in the example) simply never resolve.

## Output

```sql
SELECT trim_scale((known -> 'SHOVEL' ->> 0)::numeric) || ',' ||
       trim_scale((known -> 'SHOVEL' ->> 1)::numeric) AS answer
```

`->` reads a JSON value and `->>` reads it as text. Coordinates are `numeric`
so that halving never loses precision, and `trim_scale` drops the trailing
zeros that division leaves (`10185.0000` becomes `10185`).

Tested on the example and on a generated set of 5,000 shuffled instructions
with long reference chains (about 0.3 s).

## Part 2: where is X?

No line says where `X` is; it only appears once, as `GPFN is between SPG and X`.
And resolving forwards from the `at` lines like part 1 only reaches about a
third of the input. Two things in the input make the rest solvable:

- **Undefined names.** About 300 names are referenced but never defined. They
  can still be worked out *backwards*: if `B is between A and U` and A and B are
  known, then `U = 2B - A`.
- **Names defined twice.** For example

  ```
  GPFN is between JH and NP
  GPFN is between SPG and X
  ```

  together say `JH + NP = SPG + X`. Neither JH nor NP can be found on its own,
  but their sum can, and that's enough to find X.

Simple "one unknown at a time" solving still gets stuck (it only finds about
40% of the locations). The general tool is a system of linear equations.

### Every line is a linear equation

| line | equation |
|---|---|
| `N is at x,y` | `N = (x, y)` |
| `N is dx,dy from R` | `N - R = (dx, dy)` |
| `N is between A and B` | `2N - A - B = (0, 0)` |

The x and y coordinates follow the same equations, so each equation just carries
two right-hand sides.

The equations go into a `terms(eq, var, coef)` table, grouped by equation and
variable (so `between A and A` gives `-2A`, not two `-A` rows). Then each
equation becomes one JSON object:

```json
{"t": {"GPFN": 2, "SPG": -1, "X": -1}, "x": 0, "y": 0}
```

### Gaussian elimination in a recursive query

```sql
WITH RECURSIVE elim(pending, answer) AS (
  SELECT jsonb_agg(e ORDER BY eq), NULL::jsonb FROM eqs
  UNION ALL
  SELECT
    CASE WHEN v IS NULL THEN rest
         ELSE (SELECT jsonb_agg(pg_temp.subst(r, e, v) ...) FROM jsonb_array_elements(rest) ...) END,
    CASE WHEN v IS NULL AND (e -> 't') ? 'X' THEN <X = rhs / coefficient> END
  FROM elim, <first equation e and the rest>, <pivot variable v of e, not X>
  WHERE answer IS NULL AND jsonb_array_length(pending) > 0
)
```

Each step takes the first pending equation `e`:

1. If `e` mentions any location other than X, pick one of them (`v`, the
   **pivot**). `pg_temp.subst` removes `v` from every remaining equation by
   subtracting the right multiple of `e`, the same as solving `e` for `v` and
   substituting. Then `e` is dropped.
2. If `e` mentions only X, it reads `c·X = (x, y)`, so `X = (x/c, y/c)`. Done.
3. If `e` mentions nothing (it was a repeat of earlier information), it's
   dropped.

Why this must find X if X is determined at all: every pivot is a location other
than X, and pivots never come back (they're substituted out of every later
equation). If all equations got a non-X pivot, X could take any value. So if X
has one fixed value, some equation has to end up with only X in it.

Same trick as part 1: the pending equations are one JSON array in one row, so a
step can read the first equation and rewrite all the others, even though a
recursive query may refer to itself only once per step.

`pg_temp.subst(r, p, v)` does `r := r - (r.v / p.v) · p` on the JSON: it lists
both equations' terms with `jsonb_each`, adds them up per variable, and drops
`v` and anything that cancels to (almost) zero. Coefficients are `numeric`, and
the answer is rounded to 6 decimals at the end to clean up division leftovers.

### Interpretation and checks

"Buried under a giant X" is read as the location named `X`. Plotting all the
locations that can be resolved shows no X-shaped pattern, and the equations
give `X` exactly one value, so that's the answer this computes.

- The target is a psql variable (`-v target=...`, default `X`). Running it with
  `target=SHOVEL` gives the same answer as part 1, on both the example and the
  real input.
- An exact Python solver (fractions instead of decimals) gives the same X.
- Runs in about 2.5 s on the real input.
