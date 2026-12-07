-- Day 7, part 2: where is X?
--
-- X is never defined, and many locations can't be resolved forwards. Every line
-- is a linear equation in the unknown locations, though:
--   N is at x,y            ->  N            = (x, y)
--   N is dx,dy from R      ->  N - R        = (dx, dy)
--   N is between A and B   ->  2N - A - B   = (0, 0)
-- and names defined twice tie undefined names together. So: Gaussian
-- elimination. Take the equations one by one; if one mentions a location other
-- than X, solve it for that location and substitute into all the others. The
-- first equation left with only X in it gives X.
\if :{?target} \else \set target X \endif

CREATE TEMP TABLE lines(line text);
\copy lines FROM pstdin

-- one row per (equation, variable, coefficient), plus the right-hand side
CREATE TEMP TABLE terms(eq int, var text, coef numeric);
CREATE TEMP TABLE rhs(eq int, x numeric, y numeric);
CREATE TEMP TABLE parsed AS
SELECT row_number() OVER () AS eq, *
FROM (
  SELECT m[1] AS n, 'at' AS kind, m[2]::numeric AS x, m[3]::numeric AS y, NULL AS r1, NULL AS r2
  FROM lines, regexp_match(line, '^(\w+) is at (-?\d+),(-?\d+)$') AS m WHERE m IS NOT NULL
  UNION ALL
  SELECT m[1], 'from', m[2]::numeric, m[3]::numeric, m[4], NULL
  FROM lines, regexp_match(line, '^(\w+) is ([+-]?\d+),([+-]?\d+) from (\w+)$') AS m WHERE m IS NOT NULL
  UNION ALL
  SELECT m[1], 'between', 0, 0, m[2], m[3]
  FROM lines, regexp_match(line, '^(\w+) is between (\w+) and (\w+)$') AS m WHERE m IS NOT NULL
) p;
INSERT INTO rhs SELECT eq, x, y FROM parsed;
INSERT INTO terms
SELECT eq, var, sum(coef)
FROM parsed, LATERAL (VALUES
  (n,  CASE kind WHEN 'between' THEN 2 ELSE 1 END),
  (r1, -1),
  (r2, -1)) AS t(var, coef)
WHERE var IS NOT NULL
GROUP BY eq, var;

-- an equation as JSON: {"t": {"VAR": coef, ...}, "x": .., "y": ..}
CREATE TEMP TABLE eqs AS
SELECT eq, jsonb_build_object('t', jsonb_object_agg(var, coef), 'x', x, 'y', y) AS e
FROM terms JOIN rhs USING (eq)
GROUP BY eq, x, y;

-- substitute pivot equation p (solved for variable v) into equation r:
--   r := r - (r.v / p.v) * p      so that v disappears from r
CREATE FUNCTION pg_temp.subst(r jsonb, p jsonb, v text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT CASE WHEN NOT (r -> 't') ? v THEN r ELSE (
    SELECT jsonb_build_object(
      't', coalesce((
        SELECT jsonb_object_agg(var, c)
        FROM (
          SELECT var, sum(c) AS c
          FROM (
            SELECT key AS var, value::numeric AS c FROM jsonb_each(r -> 't')
            UNION ALL
            SELECT key, -f * value::numeric FROM jsonb_each(p -> 't')
          ) both_sides
          GROUP BY var
        ) merged
        WHERE var <> v AND abs(c) > 1e-12), '{}'),
      'x', (r ->> 'x')::numeric - f * (p ->> 'x')::numeric,
      'y', (r ->> 'y')::numeric - f * (p ->> 'y')::numeric)
    FROM (SELECT (r -> 't' ->> v)::numeric / (p -> 't' ->> v)::numeric AS f) k
  ) END
$$;

WITH RECURSIVE elim(pending, answer) AS (
  SELECT jsonb_agg(e ORDER BY eq), NULL::jsonb FROM eqs
  UNION ALL
  SELECT
    -- drop the first equation; substitute it into the rest if it has a pivot
    CASE WHEN v IS NULL THEN rest
         ELSE (SELECT coalesce(jsonb_agg(pg_temp.subst(r, e, v) ORDER BY i), '[]')
               FROM jsonb_array_elements(rest) WITH ORDINALITY AS a(r, i)) END,
    -- only the target left: target = rhs / coefficient
    CASE WHEN v IS NULL AND (e -> 't') ? :'target' THEN
      jsonb_build_array((e ->> 'x')::numeric / (e -> 't' ->> :'target')::numeric,
                        (e ->> 'y')::numeric / (e -> 't' ->> :'target')::numeric) END
  FROM elim,
       LATERAL (SELECT pending -> 0 AS e, pending - 0 AS rest) cur,
       -- pivot: any variable of the first equation other than the target
       LATERAL (SELECT min(key) AS v FROM jsonb_object_keys(e -> 't') AS key
                WHERE key <> :'target') piv
  WHERE answer IS NULL AND jsonb_array_length(pending) > 0
)
SELECT trim_scale(round((answer ->> 0)::numeric, 6)) || ',' ||
       trim_scale(round((answer ->> 1)::numeric, 6)) AS answer
FROM elim
WHERE answer IS NOT NULL;
