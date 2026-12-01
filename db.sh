#!/bin/sh
# Project-local Postgres: data and socket live in ./.pg (not in git).
#   ./db.sh start | stop | status | psql [args...]
# Or `source ./db.sh env` to make plain `psql` in this shell use it.
ROOT="$(cd "$(dirname "$0")" && pwd)"
PG_BIN="$(brew --prefix postgresql@17)/bin"
export PGDATA="$ROOT/.pg/data" PGHOST="$ROOT/.pg" PGPORT=5499 PGUSER=postgres PGDATABASE=aoc

case "$1" in
  start)
    if [ ! -d "$PGDATA" ]; then
      "$PG_BIN/initdb" -D "$PGDATA" -U postgres -A trust >/dev/null || exit 1
      fresh=1
    fi
    "$PG_BIN/pg_ctl" -D "$PGDATA" -l "$ROOT/.pg/server.log" -w \
      -o "-k '$PGHOST' -p $PGPORT -c listen_addresses=''" start || exit 1
    [ -n "$fresh" ] && "$PG_BIN/createdb" aoc
    ;;
  stop)   "$PG_BIN/pg_ctl" -D "$PGDATA" stop ;;
  status) "$PG_BIN/pg_ctl" -D "$PGDATA" status ;;
  psql)   shift; exec "$PG_BIN/psql" "$@" ;;
  env)    export PATH="$PG_BIN:$PATH" ;;
  *)      echo "usage: $0 start|stop|status|psql [args]"; exit 1 ;;
esac
