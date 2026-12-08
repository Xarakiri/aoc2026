CREATE TEMP TABLE lines(n serial, line text);
\copy lines(line) FROM pstdin

SELECT max(CASE WHEN line ILIKE 'seed%'     THEN trim(split_part(line, ':', 2)) END) AS seed,
       max(CASE WHEN line ILIKE '%start%'   THEN trim(split_part(line, ':', 2)) END) AS pstart,
       max(CASE WHEN line ILIKE '%length%'  THEN trim(split_part(line, ':', 2)) END) AS plen
FROM lines \gset

-- Position p (1-based) beyond the seed lies in the block appended at step k,
-- where k(k-1)/2 < p - L <= k(k+1)/2. Its j-th letter (0-based) is a copy of
-- position 2k-1-j. Follow copies back until we land inside the seed.
CREATE FUNCTION pg_temp.src(p numeric, l numeric) RETURNS numeric LANGUAGE sql AS $$
  SELECT 2 * k - 1 - (p - l - k * (k - 1) / 2 - 1)
  FROM (SELECT ceil((sqrt(8 * (p - l) + 1) - 1) / 2) AS k0) a,
       LATERAL (SELECT CASE WHEN k0 * (k0 - 1) / 2 >= p - l THEN k0 - 1
                            WHEN k0 * (k0 + 1) / 2 <  p - l THEN k0 + 1
                            ELSE k0 END AS k) b
$$;

WITH RECURSIVE chase(i, p) AS (
  SELECT i, (:pstart + 100000000000000 + i)::numeric FROM generate_series(0, :plen - 1) AS i
  UNION ALL
  SELECT i, pg_temp.src(p, length(:'seed')) FROM chase WHERE p > length(:'seed')
)
SELECT string_agg(substr(:'seed', p::int, 1), '' ORDER BY i) AS answer
FROM chase WHERE p <= length(:'seed');
