# Day 8: Word Pass

A seed string grows step by step: on step N, the N letters starting at the Nth
letter are copied, reversed, onto the end. Read the password at a given start
and length.

## Loading

```sql
SELECT max(CASE WHEN line ILIKE 'seed%'    THEN trim(split_part(line, ':', 2)) END) AS seed,
       max(CASE WHEN line ILIKE '%start%'  THEN trim(split_part(line, ':', 2)) END) AS pstart,
       max(CASE WHEN line ILIKE '%length%' THEN trim(split_part(line, ':', 2)) END) AS plen
FROM lines \gset
```

Each line is `Label: value`. `\gset` stores the three values in psql variables
`:seed`, `:pstart` and `:plen`.

## Don't build the string: follow each letter back

Instead of growing the string, ask for each password position "which earlier
position was this letter copied from?", and repeat until we land inside the
seed.

With a seed of length `L`, step `k` appends `k` letters, so after `k` steps the
string is `L + k(k+1)/2` long. A position `p` past the seed therefore belongs to
the block of step `k` with

```
k(k-1)/2  <  p - L  <=  k(k+1)/2
```

and is letter `j = p - L - k(k-1)/2 - 1` (counting from 0) of that block. The
block is positions `k .. 2k-1` reversed, so letter `j` is a copy of position

```
2k - 1 - j
```

`k` comes from solving the quadratic, `k = ceil((sqrt(8(p-L)+1) - 1) / 2)`, with
a ±1 correction in case the square root rounds the wrong way. That's
`pg_temp.src(p, L)`.

Example (`abcde`, L = 5): position 7 is `p - L = 2`, so step `k = 2`, `j = 0`,
copied from position 3, which is `c`. Matches `abcdea`**`c`**`b`.

## Chasing in a recursive query

```sql
WITH RECURSIVE chase(i, p) AS (
  SELECT i, (:pstart + i)::numeric FROM generate_series(0, :plen - 1) AS i
  UNION ALL
  SELECT i, pg_temp.src(p, length(:'seed')) FROM chase WHERE p > length(:'seed')
)
SELECT string_agg(substr(:'seed', p::int, 1), '' ORDER BY i) AS answer
FROM chase WHERE p <= length(:'seed');
```

1. One row per password letter `i`, at position `pstart + i`.
2. Each round replaces a position with the one it was copied from; rows already
   inside the seed stop.
3. Each letter ends with exactly one row inside the seed; read its letter and
   join them in order.

A position `p` maps to about `2·sqrt(2p)`, so each step roughly takes a square
root of the position, and even huge positions reach the seed in a handful of
steps. Positions are `numeric` so nothing overflows.

The copy always comes from an earlier position as long as the seed has at least
2 letters: the block of step `k` starts at `L + k(k-1)/2 + 1`, and its sources
end at `2k - 1`, which is smaller whenever `(k-1)(k-4)/2 + L > 0`. With a
one-letter seed, step 2 would copy a letter that doesn't exist yet, and the
chase would loop on it.

## Part 2: add 100000000000000 to the start

The string would be 10¹⁴ letters long, far too big to build, but the chase
above never builds it. `part2.sql` is part 1 with the start shifted:

```sql
SELECT i, (:pstart + 100000000000000 + i)::numeric FROM generate_series(0, :plen - 1) AS i
```

It runs in milliseconds.

Part 1 was checked against a brute-force Python version (actually growing the
string) on 300 random seeds, starts and lengths; both parts give the example's
answers.
