#!/bin/sh
# Usage: ./run.sh 01 1 [example]  -> runs dayNN/partP.sql on dayNN/input.txt (or example.txt)
# Input is piped to psql's stdin; scripts load it with "\copy ... FROM pstdin".
cd "$(dirname "$0")"
day=$1; part=$2; file=${3:-input}
./db.sh psql -X -q -At -v ON_ERROR_STOP=1 -f "day$day/part$part.sql" < "day$day/$file.txt"
