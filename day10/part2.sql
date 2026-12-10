CREATE TEMP TABLE lines(n serial, line text);
\copy lines(line) FROM pstdin

-- Open tiles. A tile's id is line * 1000 + column, so neighbours are id ± 1
-- and id ± 1000. Regions are separated by blank lines (which have no tiles)
-- and walled in by crystals, so ids never connect two regions.
CREATE TEMP TABLE tiles(id int PRIMARY KEY, region int, ch text);
INSERT INTO tiles
SELECT n * 1000 + c, region, ch
FROM (SELECT n, line, count(*) FILTER (WHERE line = '') OVER (ORDER BY n) AS region FROM lines) l,
     string_to_table(line, NULL) WITH ORDINALITY AS s(ch, c)
WHERE ch <> '#';

-- Robots in a fixed order per region; a state is the array of their positions.
CREATE TEMP TABLE robots AS
SELECT id, region, row_number() OVER (PARTITION BY region ORDER BY id) AS i
FROM tiles WHERE ch = '@';

-- h(tile): moves from the tile to the nearest shelter. One breadth-first
-- search per shelter (the day 6 layer trick), then the minimum.
CREATE TEMP TABLE near(id int PRIMARY KEY, h int);
INSERT INTO near
WITH RECURSIVE layer(src, d, cur, prev) AS (
  SELECT id, 0, ARRAY[id], '{}'::int[] FROM tiles WHERE ch = 'S'
  UNION ALL
  SELECT src, d + 1,
         (SELECT array_agg(DISTINCT t.id)
          FROM unnest(cur) AS x, LATERAL (VALUES (x + 1), (x - 1), (x + 1000), (x - 1000)) AS v(y)
          JOIN tiles t ON t.id = v.y
          WHERE t.id <> ALL(prev)),
         cur
  FROM layer
  WHERE cur IS NOT NULL
)
SELECT id, min(d) FROM layer, unnest(cur) AS id GROUP BY id;

-- Every move from every tile: where the robot ends up (it stays put if the
-- way is blocked) and how far that tile is from a shelter.
CREATE TEMP TABLE moves(id int, step int, dest int, h int, PRIMARY KEY (id, step));
INSERT INTO moves
SELECT t.id, m.step, coalesce(n.id, t.id), near.h
FROM tiles t
CROSS JOIN (VALUES (1), (-1), (1000), (-1000)) AS m(step)
LEFT JOIN tiles n ON n.id = t.id + m.step
JOIN near ON near.id = coalesce(n.id, t.id);

-- A* search, one region at a time, with tables that are only ever inserted
-- into: queue holds every generated state with f = g + h, where g is the
-- number of instructions so far and h the slowest robot's distance to a
-- shelter; done holds every expanded state.
CREATE TEMP TABLE queue(f int, g int, st int[]);
CREATE INDEX ON queue (f);
CREATE TEMP TABLE done(st int[] PRIMARY KEY, g int);
CREATE TEMP TABLE fewest(region int PRIMARY KEY, d int);

-- The search makes thousands of small lookups into tables that keep
-- growing. Plans get cached while the tables are still tiny, and a plan that
-- scans a whole table each time is a disaster later on, so only allow index
-- lookups.
SET enable_seqscan = off;
SET enable_hashjoin = off;
SET enable_mergejoin = off;

DO $$
DECLARE r int; cf int; n int;
BEGIN
  FOR r IN SELECT DISTINCT region FROM robots ORDER BY 1 LOOP
    TRUNCATE queue, done;
    INSERT INTO queue
    SELECT max(nr.h), 0, array_agg(rb.id ORDER BY rb.i)
    FROM robots rb JOIN near nr USING (id)
    WHERE rb.region = r;
    cf := (SELECT f FROM queue);

    LOOP
      -- A state at f with h = 0 (so g = f) has every robot on a shelter.
      -- If they're on different shelters, it's the answer.
      IF EXISTS (
           SELECT FROM queue q
           WHERE q.f = cf AND q.g = cf
             AND (SELECT count(DISTINCT p) FROM unnest(q.st) AS p) = cardinality(q.st)) THEN
        INSERT INTO fewest VALUES (r, cf);
        EXIT;
      END IF;

      -- Expand the states at f that weren't expanded before: mark them
      -- done, and queue what each instruction (to everyone) leads to.
      WITH batch AS (
        INSERT INTO done
        SELECT DISTINCT ON (q.st) q.st, q.g FROM queue q
        WHERE q.f = cf AND NOT EXISTS (SELECT FROM done d WHERE d.st = q.st)
        ORDER BY q.st, q.g
        RETURNING st, g
      ),
      ins AS (
        INSERT INTO queue
        SELECT c.g + c.h, c.g, c.st
        FROM (
          SELECT DISTINCT ON (x.st) b.g + 1 AS g, x.st, x.h
          FROM batch b,
               (VALUES (1), (-1), (1000), (-1000)) AS m(step),
               LATERAL (SELECT array_agg(mv.dest ORDER BY k) AS st, max(mv.h) AS h
                        FROM unnest(b.st) WITH ORDINALITY AS u(p, k)
                        JOIN moves mv ON mv.id = u.p AND mv.step = m.step) x
          ORDER BY x.st, b.g
        ) c
        WHERE NOT EXISTS (SELECT FROM done d WHERE d.st = c.st)
        RETURNING f
      )
      SELECT count(*) INTO n FROM ins WHERE f = cf;

      -- Children have f' >= f. Everything at f is done now except the
      -- children just queued at f, so stay at f while there are any, then
      -- move on to the next f in the queue.
      IF n = 0 THEN
        cf := (SELECT min(f) FROM queue WHERE f > cf);
        EXIT WHEN cf IS NULL;
      END IF;
    END LOOP;
  END LOOP;
END $$;

CREATE AGGREGATE pg_temp.product(numeric) (sfunc = numeric_mul, stype = numeric, initcond = 1);
SELECT pg_temp.product(d) AS answer FROM fewest;
