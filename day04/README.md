# Day 4: Perilous Pier

Interactive picture of the solution: open [`visualization.html`](visualization.html) in a browser.

Each line is a barcode of colours (`roygbv`) with `?` for unreadable positions.
The printer repeats a list of instructions until the barcode is long enough.
Find the shortest list that matches every known colour, and add up the lengths.

## The idea

With an instruction list of length `p`, position `i` of the barcode (counting
from 0) is printed by instruction `i % p`. So positions `0, p, 2p, ...` all get
the same colour, positions `1, p+1, 2p+1, ...` all get the same colour, and so on.

A length `p` **works** if, in each of those groups, the known colours all agree.
`?` positions don't matter: the instruction for that group can be whatever the
known colours need, or anything if the whole group is `?`.

Length `p` = the barcode's own length always works (every group is one
position), so a smallest working `p` always exists. That's the answer for the
barcode.

Example `o??v???y` (length 8): the known colours are `o` at 0, `v` at 3 and `y`
at 7. With `p = 4`, positions 3 and 7 are in the same group (both `% 4 = 3`) but
hold `v` and `y`, so it fails. With `p = 5` the three colours land in groups 0,
3 and 2, so nothing clashes and 5 is the answer.

## Part 1

### Loading

```sql
CREATE TEMP TABLE barcodes(b serial, code text);
\copy barcodes(code) FROM pstdin

CREATE TEMP TABLE known AS
SELECT b, i - 1 AS i, ch
FROM barcodes, string_to_table(code, NULL) WITH ORDINALITY AS s(ch, i)
WHERE ch <> '?';
```

Each barcode gets a number `b`. `known` lists every readable colour with its
position `i` (made 0-based so that `i % p` lines up with the instructions). The
`?` positions are dropped, since they can never cause a conflict.

### Finding lengths that fail

```sql
CREATE TEMP TABLE bad AS
SELECT DISTINCT k.b, p
FROM known k
JOIN barcodes USING (b)
CROSS JOIN generate_series(1, length(code)) AS p
GROUP BY k.b, p, k.i % p
HAVING count(DISTINCT ch) > 1;
```

- `generate_series(1, length(code))` tries every possible length `p` for each
  barcode.
- `GROUP BY k.b, p, k.i % p` puts each known colour into its group for that `p`.
- `HAVING count(DISTINCT ch) > 1` keeps groups with two different colours: a
  conflict, so that `p` fails for that barcode.

### Picking the smallest length that works

```sql
SELECT sum(best) AS answer
FROM (
  SELECT (SELECT min(len)
          FROM generate_series(1, length(code)) AS len
          WHERE NOT EXISTS (SELECT 1 FROM bad WHERE bad.b = barcodes.b AND bad.p = len)) AS best
  FROM barcodes
);
```

For each barcode, the smallest `len` with no entry in `bad`; then add them up.

The series column is called `len` rather than `p` on purpose. Inside the
`NOT EXISTS` subquery, a bare `p` would mean `bad.p` (the nearest table with
that column), so `bad.p = p` would always be true and every length would look
like it fails.

## Part 2: one giant barcode

Now the whole input is a single barcode: join all lines (`string_agg(line, ''
ORDER BY n)`) and solve it once. The barcode is about 24,000 characters long
with about 6,700 known colours, so part 1's approach (every length × every
known position) would mean well over 100 million rows. Instead we flip the
question around.

### Failing lengths come from gaps

Two positions `i < j` are printed by the same instruction exactly when
`(j - i) % p = 0`, i.e. when `p` divides the gap `j - i`. So:

> Length `p` fails ⇔ some gap between two **different** known colours is a
> multiple of `p`.

```sql
CREATE TEMP TABLE gaps AS
SELECT DISTINCT b.i - a.i AS gap
FROM known a
JOIN known b ON b.i > a.i AND b.ch <> a.ch;
```

This pairs up known colours that differ and keeps each distinct gap once.
That's about 20 million pairs, but at most ~24,000 distinct gaps remain.

### Smallest length that works

```sql
SELECT min(p) AS answer
FROM generate_series(1, (SELECT sum(length(line)) FROM lines)) AS p
WHERE NOT EXISTS (
  SELECT 1
  FROM generate_series(p, (SELECT max(gap) FROM gaps), p) AS m
  JOIN gaps ON gap = m
);
```

For each candidate `p`, `generate_series(p, max_gap, p)` lists its multiples
`p, 2p, 3p, ...`, and the join checks whether any of them is a gap. The first
`p` with no such multiple is the answer. Checking multiples is cheap: summed
over all `p` it's roughly `L × ln L` lookups, not `L²`.

If the barcode has no conflicting colours at all, `gaps` is empty and `p = 1`
is the answer, which the query also gives (the series of multiples is empty).

Runs in about 2.5 s; the answer was checked with a separate Python brute force.
