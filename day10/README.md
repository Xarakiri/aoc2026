# Day 10: Icy Expanse

Each region is a maze with robots (`@`) and shelters (`S`). Find the fewest
moves that put every robot in its own shelter, and multiply the answers of all
regions.

## The idea

Robots move one at a time, so they don't have to share the maze at the same
moment. The answer is then the best **assignment**: pick a different shelter
for every robot so that the sum of shortest-path lengths is as small as
possible. On the example this gives exactly 28, 36 and 48. If two robots would
get in each other's way, swapping their shelters costs the same and avoids it.

So there are two steps: shortest distances from every robot to every shelter,
then the cheapest assignment.

## Loading

```sql
SELECT n * 1000 + c, region, ch
FROM (SELECT n, line, count(*) FILTER (WHERE line = '') OVER (ORDER BY n) AS region FROM lines) l,
     string_to_table(line, NULL) WITH ORDINALITY AS s(ch, c)
WHERE ch <> '#';
```

- `count(*) FILTER (WHERE line = '') OVER (ORDER BY n)` counts the blank lines
  so far, which is the region number.
- Only open tiles are kept, with id `line * 1000 + column`. Neighbours are
  `id ± 1` and `id ± 1000`. Lines are numbered across the whole file, and
  regions are walled in by crystals with a blank line in between, so no tile
  ever has a neighbour in another region.
- Robots and shelters get numbers `i` and `j` within their region
  (`row_number() ... - 1`).

## Shortest distances

The breadth-first search from day 6, run from every robot at once:

```sql
WITH RECURSIVE layer(robot, d, cur, prev) AS (
  SELECT id, 0, ARRAY[id], '{}'::int[] FROM robots
  UNION ALL
  SELECT robot, d + 1,
         (SELECT array_agg(DISTINCT t.id)
          FROM unnest(cur) AS x, LATERAL (VALUES (x + 1), (x - 1), (x + 1000), (x - 1000)) AS v(y)
          JOIN tiles t ON t.id = v.y
          WHERE t.id <> ALL(prev)),
         cur
  FROM layer
  WHERE cur IS NOT NULL
)
```

Each row is one layer: the tiles exactly `d` moves from the robot. On a grid,
neighbours of layer `d` are always in layer `d-1` or `d+1`, so the next layer
is just "neighbours not in the previous layer". A shelter's distance is the `d`
of the layer that contains it.

## Cheapest assignment

Give the robots their shelters one at a time, remembering only **which
shelters are taken** (a bitmask) and the cheapest cost to get there:

```
after robot 0: {shelter 1}: 8, {shelter 2}: 20, ...
after robot 1: {1, 2}: 16, ...
```

Two different orders that take the same set of shelters only keep the cheaper
one. That's what makes this fast: at most "number of shelter sets" states
instead of every permutation.

```sql
WITH RECURSIVE dp(region, i, best) AS (
  SELECT DISTINCT region, 0::bigint, '{"0": 0}'::jsonb FROM robots
  UNION ALL
  SELECT region, i + 1,
         (SELECT jsonb_object_agg(mask, cost)
          FROM (SELECT b.key::bigint | (1::bigint << d.j::int) AS mask,
                       min(b.value::bigint + d.d) AS cost
                FROM jsonb_each_text(best) AS b
                JOIN dist d ON d.region = dp.region AND d.i = dp.i
                WHERE (b.key::bigint >> d.j::int) & 1 = 0
                GROUP BY 1) x)
  FROM dp
  WHERE i < <number of robots in the region>
)
```

- One row per region and step, carrying all states as a JSON map
  `mask → cost`.
- Each step gives robot `i` every shelter `j` that isn't taken yet
  (`(mask >> j) & 1 = 0`), sets that bit, adds the distance, and keeps the
  cheapest cost per new mask with `min ... GROUP BY`.
- Why JSON: a recursive query can't use `GROUP BY` or `DISTINCT ON` on itself
  directly. Here the grouping happens inside a subquery that only reads the
  current row's JSON, the same trick as day 7.

After the last robot, the smallest cost in the map is the region's answer.

## Multiplying

Postgres has `sum` but no product aggregate, so one is made from the built-in
multiplication function:

```sql
CREATE AGGREGATE pg_temp.product(numeric) (sfunc = numeric_mul, stype = numeric, initcond = 1);
```

`numeric` so that the product can't overflow.

Tested on the example (48384) and against a separate Python version on twelve
generated regions up to 61×61 with up to 9 robots (about 0.3 s).

## Part 2: broadcast mode

Now every instruction goes to all robots of a region at once; a robot that
can't move that way stays put. Find the fewest instructions until all robots
are on their own shelters at the same time.

The robots share one instruction sequence, so they can't be planned
separately. A **state** is where every robot is: an array of tile ids, robots
in a fixed order. Each instruction leads from a state to a new state, and we
want the shortest path to a state with every robot on a different shelter.

### Plain breadth-first search is too slow

The input has a region with 12 robots. Searching all states layer by layer
(the first version of this file) reaches millions of states there without
finishing. So the search needs a sense of direction: **A\***.

### A*: a lower bound on the remaining instructions

```sql
CREATE TEMP TABLE near(id int PRIMARY KEY, h int);  -- moves from a tile to the nearest shelter
```

`near` comes from one breadth-first search per shelter (the layer trick
again), keeping the smallest distance per tile.

For a state, `h` = the **largest** `near` distance among its robots. One
instruction moves each robot at most one tile, so the slowest robot needs at
least `h` more instructions: `h` never overestimates. It also changes by at
most 1 per instruction. These two properties mean A* finds the optimum:
always expand states in order of `f = g + h` (`g` = instructions so far), and
the first goal reached is optimal.

On the real input this expands about 260,000 states in total instead of
millions.

### A* in SQL

Postgres has no priority queue, but A* still works in batches: expand **all**
states with the current smallest `f` at once.

```sql
CREATE TEMP TABLE queue(f int, g int, st int[]);   -- every state ever generated
CREATE TEMP TABLE done(st int[] PRIMARY KEY, g int); -- every state expanded
```

Each round:

1. If a state at `f` has `g = f` (so `h = 0`, every robot on a shelter) and
   its robots are on different shelters, `f` is the answer for this region.
2. Move the states at `f` that aren't in `done` yet into `done`, keeping the
   smallest `g` per state.
3. Expand them: for each of the 4 instructions, build the new state and its
   `h`, and queue it unless it's already `done`.
4. A child has `f' = g + 1 + h'` with `h' >= h - 1`, so `f' >= f`. If some
   children landed on the same `f`, repeat this `f`; otherwise move on to the
   next smallest `f` in the queue.

The tables are only ever **inserted into**. A state can be queued several
times; the later copies are simply skipped because it's already `done`.
(A first version updated rows in place. Every update leaves a dead row
version behind, and inside one long transaction nothing cleans them up, so it
slowed to a crawl: 14 minutes.)

### One instruction

```sql
CREATE TEMP TABLE moves(id int, step int, dest int, h int, PRIMARY KEY (id, step));
```

For every tile and instruction (`step`: ±1 left/right, ±1000 up/down): the
tile the robot ends up on (itself if blocked) and that tile's `near`
distance. A child state and its `h` are then one join per robot:

```sql
LATERAL (SELECT array_agg(mv.dest ORDER BY k) AS st, max(mv.h) AS h
         FROM unnest(b.st) WITH ORDINALITY AS u(p, k)
         JOIN moves mv ON mv.id = u.p AND mv.step = m.step) x
```

### Keeping the planner honest

The loop runs thousands of small queries against tables that keep growing.
Temp tables never get statistics automatically, and PL/pgSQL caches each
query's plan, so plans made while the tables were tiny stay in use: whole-table
scans and hash joins that are fine for 10 rows and terrible for 100,000.

```sql
SET enable_seqscan = off;
SET enable_hashjoin = off;
SET enable_mergejoin = off;
```

This leaves the planner nothing but index lookups, which is the right plan
here at every size. The search also runs one region at a time (`TRUNCATE
queue, done` in between), so `done` is keyed by the state alone and "already
expanded?" is a single primary-key lookup.

Tested on the example (21, 16, 34, product 11424) and against a separate
Python A* on the real input (same five answers). About 15 s on the real
input.
