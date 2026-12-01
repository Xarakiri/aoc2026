-- Day 1, part 1: product of the three most common IDs.
CREATE TEMP TABLE ids(id bigint);
\copy ids FROM pstdin

SELECT a[1] * a[2] * a[3] AS answer
FROM (
  SELECT array_agg(id ORDER BY cnt DESC) AS a
  FROM (SELECT id, count(*) AS cnt FROM ids GROUP BY id)
);
