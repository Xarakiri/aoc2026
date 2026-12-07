# Day 6: Obscured Airfield

The input lists which lights are wired to which. Untangled, the lights form an
N×N grid where each light is wired to its neighbours up, down, left and right.
Find the ID of the light in the middle.

## The idea

We never rebuild the grid; we only use distances along the wires.

- **Corners** are the only lights with exactly 2 wires (edge lights have 3,
  inner lights 4). So we can find all four corners without knowing the layout.
- In a grid, the number of steps between two lights is the row difference plus
  the column difference. The middle light is `N-1` steps from **every** corner.
- Any other light is further than `N-1` from at least one corner. For a light at
  row `r`, column `c`, the distances to two opposite corners are `r + c` and
  `(N-1-r) + (N-1-c)`, which always add up to `2(N-1)`. If both are at most
  `N-1`, both are exactly `N-1`, so the light is on that diagonal. Being on both
  diagonals means being in the middle.

So: **the middle light is the only one that all four corners can reach within
`N-1` steps.**

Example (N = 3): the corners are 4, 2, 3, 7. Within 2 steps, every corner
reaches 6, and no other light is reached by all four.

```
4--9--2
|  |  |
1--6--5
|  |  |
3--8--7
```

## Loading the wires

```sql
CREATE TEMP TABLE wires AS
SELECT DISTINCT a, b
FROM (
  SELECT split_part(line, '-', 1)::int AS x, y::int AS y
  FROM lines, string_to_table(split_part(line, '-', 2), ',') AS y
) w,
LATERAL (VALUES (x, y), (y, x)) AS v(a, b);
```

- `split_part(line, '-', 1)` is the light before the dash; the part after it is
  split on commas into one row per neighbour.
- Wires work both ways, but each one may be listed only once (`7-8` appears, `8-7`
  doesn't). `VALUES (x, y), (y, x)` stores every wire in both directions, and
  `DISTINCT` removes the doubles when a wire *is* listed from both ends.

With wires stored both ways, a light's number of wires is just
`count(*) ... GROUP BY a`, which finds the corners.

## Grid size

```sql
SELECT round(sqrt(count(DISTINCT a)))::int AS n FROM wires \gset
```

There are `N²` lights, so `N` is the square root of the count. `\gset` is a psql
command that stores the query's result in a psql variable (`:n`) for the next
query to use.

## Walking out from the corners

```sql
WITH RECURSIVE walk(corner, light, steps) AS (
  SELECT id, id, 0 FROM corners
  UNION
  SELECT w.corner, e.b, w.steps + 1
  FROM walk w
  JOIN wires e ON e.a = w.light
  WHERE w.steps < :n - 1
)
SELECT light AS answer
FROM walk
GROUP BY light
HAVING count(DISTINCT corner) = 4;
```

1. Start at each corner with 0 steps.
2. Each round, follow every wire from every light reached so far, one step more.
   Stop at `N-1` steps.
3. Keep the light that was reached from all four corners.

A walk may step back and forth, so it reaches lights at more step counts than
the shortest. That's fine: we only ask *whether* a corner reaches a light within
`N-1` steps. `UNION` drops repeated `(corner, light, steps)` rows so the same
walk isn't followed many times.

Tested on the example and on a generated 141×141 grid with shuffled IDs, where
it found the right light in about 1 second.

## Part 2: lay out the grid and orient it

Now we need every light's position, then the rotation/flip (and spacing) that
puts lights 1, 2 and 3 on their given coordinates. Then we place light 2026 the
same way.

### Shortest distances with a BFS

Part 1 only needed "reachable within N-1 steps". Here we need exact shortest
distances, and the walk from part 1 would get huge over the whole grid (it
revisits lights at many step counts). Instead, `pg_temp.bfs` builds one BFS
**layer** per row, with the layer stored as an array:

```sql
WITH RECURSIVE layer(d, cur, prev) AS (
  SELECT 0, ARRAY[start], ARRAY[]::int[]
  UNION ALL
  SELECT d + 1,
         (SELECT array_agg(DISTINCT b) FROM wires WHERE a = ANY(cur) AND b <> ALL(prev)),
         cur
  FROM layer
  WHERE cur IS NOT NULL
)
SELECT unnest(cur), d FROM layer
```

In a grid, a light `d` steps from the start only has neighbours `d-1` or `d+1`
steps away, never `d` (moving one step always changes row or column by one).
So the next layer is simply "neighbours of this layer that aren't in the
previous layer". Each row carries its own layer (`cur`) and the one before it
(`prev`), so no other bookkeeping is needed. When a layer has no new neighbours,
`array_agg` returns `NULL` and the recursion stops. `unnest` then turns the
layers back into one `(light, d)` row per light.

### Row and column from two corners

Take corner A at row 0, column 0, and corner B on the same edge, N-1 steps away,
at row 0, column N-1. For a light at row `r`, column `c`:

```
dA = r + c
dB = r + (N-1-c)
```

Solving for `r` and `c`:

```
r = (dA + dB - (N-1)) / 2
c = (dA - dB + (N-1)) / 2
```

So two BFS runs give every light's position. This layout may be rotated or
mirrored compared to the real one; the next step fixes that.

### Orienting it

The real position of a light `k` is

```
t1 + s · M · (pos(k) − pos(1))
```

where `t1` is where light 1 must go, `s` is the spacing between lights, and `M`
is one of the 8 ways to rotate or flip a square: the 2×2 matrices with one `±1`
in each row and column.

- The query tries all 8 matrices (`mats`).
- For each, the spacing `s` comes from the distances between lights 1 and 2: on
  the floor vs. in the grid.
- The matrix that also sends lights 2 **and** 3 to their coordinates is the
  right one. Two lights are needed: one alone can't tell a rotation from a flip.
- Light 2026 is then placed with the same formula.

The pinned coordinates and the light asked about are psql variables with the
puzzle's values as defaults, so the example can be run with its own:

```sh
./db.sh psql -X -q -At -v t1=11,20 -v t2=10,22 -v t3=12,20 -v target=7 \
  -f day06/part2.sql < day06/example.txt
```

Tested on the example, on generated 141×141 grids with a random rotation/flip,
spacing and offset, and against a separate Python solution on the real input.
