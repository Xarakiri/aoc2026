# Day 1: Dusty Shed

Interactive picture of the solution: open [`visualization.html`](visualization.html) in a browser.

The input is a list of IDs, one per line. Both parts count how often each ID
appears and multiply three of them together.

## Loading

```sql
CREATE TEMP TABLE ids(id bigint);
\copy ids FROM pstdin
```

`\copy ... FROM pstdin` reads the input that `run.sh` pipes into `psql`, one row
per line. The table is `TEMP`, so it disappears when the session ends.

## Part 1: the three most common IDs

```sql
SELECT a[1] * a[2] * a[3] AS answer
FROM (
  SELECT array_agg(id ORDER BY cnt DESC) AS a
  FROM (SELECT id, count(*) AS cnt FROM ids GROUP BY id)
);
```

1. **Count.** `GROUP BY id` with `count(*)` gives one row per ID with how many
   times it appears.
2. **Sort into an array.** `array_agg(id ORDER BY cnt DESC)` collects all the IDs
   into one array, most common first.
3. **Multiply.** Postgres has no "product" aggregate, but we only need three
   values, so we take the first three elements of the array (arrays start at 1)
   and multiply them.

## Part 2: the three least common IDs

The same query with `ORDER BY cnt ASC`, so the array starts with the rarest IDs.

## Ties

If two IDs had the same count at the edge of the top three, the answer would
depend on which one comes first. The puzzle avoids that: in the input the counts
at the edges are unique (one ID appears 7 times and two appear 6 times; at the
other end two appear once and one appears twice).
