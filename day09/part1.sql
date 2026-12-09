CREATE TEMP TABLE lines(r serial, line text);
\copy lines(line) FROM pstdin

-- The board, one row per tile.
CREATE TEMP TABLE board(r int, c int, ch text, PRIMARY KEY (r, c));
INSERT INTO board
SELECT r, c, ch
FROM lines, string_to_table(line, NULL) WITH ORDINALITY AS s(ch, c);

-- Each trace shape and which of its four sides connect.
CREATE TEMP TABLE shapes(ch text PRIMARY KEY, n bool, e bool, s bool, w bool, cost int);
INSERT INTO shapes VALUES
  ('|', true,  false, true,  false,  2),
  ('-', false, true,  false, true,   3),
  ('F', false, true,  true,  false,  5),
  ('7', false, false, true,  true,   7),
  ('L', true,  true,  false, false, 11),
  ('J', true,  false, false, true,  13);

-- One side of a tile, as seen from the neighbour on that side:
--   off the board or an obstruction -> false (no connection),
--   a known trace                   -> whether it connects back,
--   a damaged trace                 -> NULL (unknown).
CREATE FUNCTION pg_temp.side(nb text, back bool) RETURNS bool LANGUAGE sql AS $$
  SELECT CASE WHEN nb IS NULL OR nb = '#' THEN false
              WHEN nb = '.' THEN NULL
              ELSE back END
$$;

-- Repeat until a round deduces nothing: a damaged tile whose known sides
-- leave exactly one possible shape becomes that shape.
DO $$
DECLARE changed int;
BEGIN
  LOOP
    WITH sides AS (
      SELECT b.r, b.c,
             pg_temp.side(nn.ch, sn.s) AS n,
             pg_temp.side(ne.ch, se.w) AS e,
             pg_temp.side(ns.ch, ss.n) AS s,
             pg_temp.side(nw.ch, sw.e) AS w
      FROM board b
      LEFT JOIN board nn ON nn.r = b.r - 1 AND nn.c = b.c LEFT JOIN shapes sn ON sn.ch = nn.ch
      LEFT JOIN board ne ON ne.r = b.r AND ne.c = b.c + 1 LEFT JOIN shapes se ON se.ch = ne.ch
      LEFT JOIN board ns ON ns.r = b.r + 1 AND ns.c = b.c LEFT JOIN shapes ss ON ss.ch = ns.ch
      LEFT JOIN board nw ON nw.r = b.r AND nw.c = b.c - 1 LEFT JOIN shapes sw ON sw.ch = nw.ch
      WHERE b.ch = '.'
    ),
    deduced AS (
      SELECT d.r, d.c, min(sh.ch) AS ch
      FROM sides d
      JOIN shapes sh ON (d.n IS NULL OR d.n = sh.n) AND (d.e IS NULL OR d.e = sh.e)
                    AND (d.s IS NULL OR d.s = sh.s) AND (d.w IS NULL OR d.w = sh.w)
      GROUP BY d.r, d.c
      HAVING count(*) = 1
    )
    UPDATE board b SET ch = d.ch FROM deduced d WHERE b.r = d.r AND b.c = d.c;
    GET DIAGNOSTICS changed = ROW_COUNT;
    EXIT WHEN changed = 0;
  END LOOP;
END $$;

SELECT sum(sh.cost * (1 + (b.r - 1) + 1000 * (b.c - 1))) AS answer
FROM board b JOIN shapes sh USING (ch);
