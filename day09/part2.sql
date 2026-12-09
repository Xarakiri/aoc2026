CREATE TEMP TABLE lines(r serial, line text);
\copy lines(line) FROM pstdin

-- Tiles that can hold a trace (everything but obstructions). A tile's id is
-- r * 1000 + c, so a step right is +1 and a step down is +1000.
CREATE TEMP TABLE board(id int PRIMARY KEY, r int, c int, ch text);
INSERT INTO board
SELECT r * 1000 + c, r, c, ch
FROM lines, string_to_table(line, NULL) WITH ORDINALITY AS s(ch, c)
WHERE ch <> '#';

-- Which of the four sides each trace shape connects.
CREATE TEMP TABLE shapes(ch text PRIMARY KEY, n bool, e bool, s bool, w bool, cost int);
INSERT INTO shapes VALUES
  ('|', true,  false, true,  false,  2),
  ('-', false, true,  false, true,   3),
  ('F', false, true,  true,  false,  5),
  ('7', false, false, true,  true,   7),
  ('L', true,  true,  false, false, 11),
  ('J', true,  false, false, true,  13);

-- One row per pair of neighbouring tiles (a above or left of b).
-- val: true = the loop uses this link, false = it doesn't, NULL = unknown yet.
CREATE TEMP TABLE links(a int, b int, val bool, PRIMARY KEY (a, b));
INSERT INTO links
SELECT x.id, y.id, NULL
FROM board x JOIN board y ON y.id IN (x.id + 1, x.id + 1000);

-- Every link seen from both of its tiles, for "the links of tile X".
CREATE TEMP TABLE ends(id int, a int, b int, nb int);
INSERT INTO ends SELECT a, a, b, b FROM links UNION ALL SELECT b, a, b, a FROM links;
CREATE INDEX ON ends(id);

-- Undamaged traces fix all their links.
UPDATE links l SET val = x.v
FROM (
  SELECT e.a, e.b, CASE e.nb - e.id WHEN 1 THEN s.e WHEN -1 THEN s.w WHEN 1000 THEN s.s ELSE s.n END AS v
  FROM ends e JOIN board t ON t.id = e.id JOIN shapes s ON s.ch = t.ch
) x
WHERE l.a = x.a AND l.b = x.b;

-- The tile count, readable inside the DO block (psql variables aren't).
SELECT set_config('aoc.total', count(*)::text, false) FROM board \g /dev/null

DO $$
DECLARE changed int;
BEGIN
  LOOP
    -- Rule 1: every tile has exactly two links in use.
    --   two in use already      -> the unknown ones are not used;
    --   only two still possible -> the unknown ones are used.
    WITH st AS (
      SELECT e.id, count(*) FILTER (WHERE l.val) AS used,
                   count(*) FILTER (WHERE l.val IS NULL) AS open
      FROM ends e JOIN links l USING (a, b)
      GROUP BY e.id
    ),
    dec AS (
      SELECT DISTINCT ON (l.a, l.b) l.a, l.b, st.used < 2 AS v
      FROM st JOIN ends e USING (id) JOIN links l USING (a, b)
      WHERE l.val IS NULL AND st.open > 0 AND (st.used = 2 OR st.used + st.open = 2)
    )
    UPDATE links l SET val = dec.v FROM dec WHERE l.a = dec.a AND l.b = dec.b;
    GET DIAGNOSTICS changed = ROW_COUNT;
    CONTINUE WHEN changed > 0;

    -- Rule 2: no loop may close early. Walk every chain of used links from
    -- one end to the other; an unknown link joining a chain's two ends would
    -- close a loop that misses some tiles, so it is not used (unless the
    -- chain already covers every tile).
    WITH RECURSIVE deg AS (
      SELECT e.id, count(*) AS d
      FROM ends e JOIN links l USING (a, b) WHERE l.val GROUP BY e.id
    ),
    walk(start, prev, cur, len) AS (
      SELECT id, NULL::int, id, 1 FROM deg WHERE d = 1
      UNION ALL
      SELECT w.start, w.cur, e.nb, w.len + 1
      FROM walk w JOIN ends e ON e.id = w.cur JOIN links l USING (a, b)
      WHERE l.val AND e.nb IS DISTINCT FROM w.prev
    ),
    chain AS (
      SELECT w.start, w.cur AS finish, w.len
      FROM walk w JOIN deg ON deg.id = w.cur
      WHERE deg.d = 1 AND w.cur <> w.start
    )
    UPDATE links l SET val = false
    FROM chain
    WHERE l.val IS NULL AND l.a = chain.start AND l.b = chain.finish
      AND chain.len < current_setting('aoc.total')::int;
    GET DIAGNOSTICS changed = ROW_COUNT;
    EXIT WHEN changed = 0;
  END LOOP;
END $$;

-- Each tile's shape is the one whose sides match its two used links.
SELECT sum(s.cost * (1 + (t.r - 1) + 1000 * (t.c - 1))) AS answer
FROM (
  SELECT e.id,
         bool_or(e.nb = e.id - 1000) AS n, bool_or(e.nb = e.id + 1) AS e,
         bool_or(e.nb = e.id + 1000) AS s, bool_or(e.nb = e.id - 1) AS w
  FROM ends e JOIN links l USING (a, b)
  WHERE l.val
  GROUP BY e.id
) u
JOIN board t USING (id)
JOIN shapes s ON (s.n, s.e, s.s, s.w) = (u.n, u.e, u.s, u.w);
