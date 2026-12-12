# Day 12: Unfathomable Workshop

Every room type has a **template** (a grid of room names) and a **picture**
(walls and floor, with one doorway in the middle of each outer wall). The
workshop is room T's template, expanded 8 more times (every name replaced by
that room's template), and then every room drawn as its picture. Find the
fewest steps from the left edge to the right edge.

In the example that's a 9,765,625 × 9,765,625 map, so it can't be built. But
it's self-similar, and that's the way in.

## Blocks behave like rooms

Call a single picture a **level 0 block**. A **level L block** of type t is
t's template, with every name drawn as a level L-1 block. The whole workshop
is a level 9 block of type T (one level for the template itself, plus eight
expansions).

A level L block has `n^L` rooms along each side, so in principle that many
doorways per side. But most lead nowhere. Checking the example at levels 1,
2 and 3 shows that a block **never has more than 4 doorways that connect to
another of its doorways**, and they sit at the same offsets at every level.
So each block type can be summarised like a single room: a short list of
doorways, and the steps between them.

## The summary of a block

```sql
CREATE TEMP TABLE ports(t text, p int, side text, off bigint);
CREATE TEMP TABLE dist(t text, a int, b int, d bigint);
```

- `ports`: block type `t`'s useful doorways, numbered `p`, each with its side
  (`N E S W`) and its offset along that side, counted in rooms.
- `dist`: the fewest steps from doorway `a` to doorway `b` inside the block.

**Level 0** comes from the pictures: the open cells on the outer edge are
the doorways, and a small walk inside each picture gives the steps between
them.

## Going up a level

A level L block of type t is an `n × n` grid of level L-1 blocks, with
summaries already known. Its doors form a small graph:

- **Nodes:** every doorway of every child block. A node id packs the child's
  position and the doorway: `(row * n + column) * 100 + p`.
- **Inside a child:** that child's `dist`.
- **Between neighbours:** a doorway on a child's E side and one on the W
  side of the child to its right, **at the same offset**, are next to each
  other: one step. The same for S and N.

Then shortest paths from every doorway on the outer edge, by relaxing edges
until nothing improves:

```sql
INSERT INTO sp
SELECT s.t, s.src, e.b, min(s.d + e.w)
FROM sp s JOIN edges e ON e.t = s.t AND e.a = s.node
GROUP BY 1, 2, 3
ON CONFLICT (t, src, node) DO UPDATE SET d = excluded.d WHERE sp.d > excluded.d;
```

`ON CONFLICT ... DO UPDATE ... WHERE` inserts a new distance or lowers an
existing one, and leaves it alone otherwise. When a round changes no rows,
the distances are final.

The outer doorways that reach another outer doorway become the new block's
`ports`. A doorway of the child in row `r` on the W side gets offset
`(r-1) · size + off`, where `size` is the child's side length in rooms. The
distances between them become its `dist`. The graph only has `n² · 4` nodes
per room type, so each level is quick, no matter how huge the block is.

## The answer

After the last level, the workshop is block T. The answer is the smallest
`dist` from one of its W doorways to one of its E doorways.

The number of expansions is a psql variable (`-v expansions=...`, default
8). On the example, expansions 0 to 3 give 40, 222, 1168 and 6006, the same
as a direct shortest-path search over the full map. With 8 it gives
19472200, the puzzle's answer (about 0.5 s).
