# What build.sh, company.sh and savf.sh share. Not to be run by itself.
# lib is the library to work on, main the one with the programs and source.

# in_library COMMAND: run it with lib as the current library, and the one with
# the programs last in the library list
in_library() {
  /usr/bin/qsh -c 'liblist -c "$1" >/dev/null || exit 1
    liblist -d "$1" >/dev/null 2>&1; liblist -af "$1" >/dev/null
    [ "$1" = "$3" ] || { liblist -d "$3" >/dev/null 2>&1; liblist -al "$3" >/dev/null; }
    system "$2"' "$lib" "$1" "$main"
}

run() {
  if in_library "$2" > "$log" 2>&1; then
    echo "ok      $1"
  else
    echo "FAILED  $1: $2"
    grep -E '^(CP|SQ|RN|MC)[A-Z0-9]+' "$log" | tail -15
    tail -25 "$log"
    exit 1
  fi
}

# tables FILE LAST: run sql/FILE.sql unless table LAST, its last one, exists
tables() {
  if [ -e "/QSYS.LIB/$lib.LIB/$2.FILE" ]; then
    echo "there   tables of $1"
  else
    script "$1" "tables of $1"
  fi
}

# script FILE [TEXT]: run sql/FILE.sql, with lib in place of &LIB
script() {
  sed "s/&LIB/$lib/g" "$here/sql/$1.sql" > "$here/ready.sql"
  run "${2:-$1}" "RUNSQLSTM SRCSTMF('$here/ready.sql') COMMIT(*NONE) NAMING(*SQL) DFTRDBCOL($lib)"
  rm -f "$here/ready.sql"
}
