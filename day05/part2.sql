-- Day 5, part 2: sum of every number reachable with any number of presses,
-- on a screen that shows at most four digits (a press that would overflow does nothing).
CREATE TEMP TABLE lines(n serial, line text);
\copy lines(line) FROM pstdin

-- one row per button: [9] [*9] [/2] [1->9] [oct] [bksp]
CREATE TEMP TABLE buttons AS
SELECT m[1] AS label
FROM lines, regexp_matches(line, '\[([^]]*)\]', 'g') AS m;

-- octal digits of n, read back as a decimal number (works for any size, unlike to_oct)
CREATE FUNCTION pg_temp.oct(n numeric) RETURNS numeric LANGUAGE sql AS $$
  WITH RECURSIVE r(q, digits) AS (
    SELECT n, ''
    UNION ALL
    SELECT div(q, 8), mod(q, 8)::text || digits FROM r WHERE q > 0
  )
  SELECT coalesce(nullif(digits, ''), '0')::numeric FROM r WHERE q = 0
$$;

-- what one press of a button does to the displayed value v
CREATE FUNCTION pg_temp.press(label text, v numeric) RETURNS numeric LANGUAGE sql AS $$
  SELECT CASE
    WHEN label ~ '^\d+$'      THEN CASE WHEN v = 0 THEN label::numeric
                                        ELSE (v::text || label)::numeric END
    WHEN label ~ '^\*\d+$'    THEN v * substr(label, 2)::numeric
    WHEN label ~ '^/\d+$'     THEN div(v, substr(label, 2)::numeric)
    WHEN label ~ '^\d+->\d+$' THEN replace(v::text, split_part(label, '->', 1),
                                                    split_part(label, '->', 2))::numeric
    WHEN label = 'oct'        THEN pg_temp.oct(v)
    WHEN label = 'bksp'       THEN CASE WHEN length(v::text) = 1 THEN 0
                                        ELSE left(v::text, -1)::numeric END
  END
$$;

-- flood fill: keep pressing buttons until no new value appears. UNION (not
-- UNION ALL) drops values already found, so the recursion stops by itself;
-- there are at most 10,000 values (0..9999). Overflowing presses are dropped
-- because "does nothing" leaves a value that's already in the set.
WITH RECURSIVE reach(v) AS (
  SELECT 0::numeric
  UNION
  SELECT nv
  FROM reach, buttons, pg_temp.press(label, v) AS nv
  WHERE nv <= 9999
)
SELECT sum(v) AS answer FROM reach;
