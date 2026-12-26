#!/bin/bash
# tools/testdb.sh starts servers that answer, only on this machine, and removes them; also when the command fails.
cd "$(dirname "$0")/.."
fails=0
check() { if ! eval "$2"; then echo "FAIL: $1"; fails=$((fails + 1)); fi; }

out=$(tools/testdb.sh run bash -c '
  echo "dir=$MKDATA_TESTDB"
  if [ -n "${MKDATA_PGTEST:-}" ]; then
    IFS="|" read -r h d u p port <<< "$MKDATA_PGTEST"
    psql=$(command -v psql)
    echo "pg=$(PGPASSWORD=$p $psql -X -t -A -h $h -p $port -U $u -d $d -c "select current_database()")"
    echo "pglisten=$(PGPASSWORD=$p $psql -X -t -A -h $h -p $port -U $u -d $d -c "show listen_addresses")"
    echo "pgwrong=$(PGPASSWORD=wrong $psql -X -t -A -h $h -p $port -U $u -d $d -c "select 1" 2>/dev/null)"
  else echo pg=skipped; fi
  if [ -n "${MKDATA_MYTEST:-}" ]; then
    IFS="|" read -r h d u p port <<< "$MKDATA_MYTEST"
    echo "my=$(MYSQL_PWD=$p mariadb --no-defaults --skip-ssl -N -h $h -P $port -u $u $d -e "select database()")"
    echo "myroot=$(mariadb --no-defaults -N -h $h -P $port -u root -e "select 1" 2>/dev/null)"
  else echo my=skipped; fi
  exit 7')
code=$?
value() { sed -n "s/^$1=//p" <<< "$out"; }
dir=$(value dir)

check "exit code of the command is passed on" '[ $code = 7 ]'
check "the folder is removed" '[ -n "$dir" ] && [ ! -e "$dir" ]'
if [ "$(value pg)" = skipped ]; then echo "PostgreSQL: skipped"; else
  check "PostgreSQL answers" '[ "$(value pg)" = mkdata ]'
  check "PostgreSQL listens on this machine only" '[ "$(value pglisten)" = 127.0.0.1 ]'
  check "PostgreSQL refuses a wrong password" '[ -z "$(value pgwrong)" ]'
fi
if [ "$(value my)" = skipped ]; then echo "MariaDB: skipped"; else
  check "MariaDB answers" '[ "$(value my)" = mkdata ]'
  check "MariaDB has no open root account" '[ -z "$(value myroot)" ]'
fi
check "no server is left running" '! pgrep -f -- "$dir" > /dev/null'
[ $fails = 0 ] && echo "testdb: all checks passed"
exit $((fails > 0))
