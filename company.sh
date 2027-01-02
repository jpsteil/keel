#!/QOpenSys/usr/bin/sh
# Make a company's tables in a library of its own, and add it to the list that
# Keel offers.
#   sh company.sh LIBRARY "Company name"
# The library must be there already, and be empty. It can also be the one with
# the programs. Run build.sh first.
# Run it again after each new version of Keel, for every company. It adds what
# is new, and nothing is ever deleted. The name is then left as it is.

here=$(cd "$(dirname "$0")" && pwd)
[ -f "$here/keel.env" ] && . "$here/keel.env"
main=${KEEL_LIB:-KEEL}
lib=$(echo "$1" | tr a-z A-Z)
name=$(echo "$2" | sed "s/'/''/g")
log=$here/company.log
. "$here/common.sh"

quit() { echo "$1"; exit 1; }
echo "$lib" | grep -Eq '^[A-Z$#@][A-Z0-9$#@_]{0,9}$' || quit 'Use: sh company.sh LIBRARY "Company name"'
[ -d "/QSYS.LIB/$lib.LIB" ] || quit "There is no library $lib. Make it first."
[ -e "/QSYS.LIB/$main.LIB/KLCOMP.FILE" ] || quit "Keel isn't in $main. Run build.sh first."

cl() {
  system "$1" > "$log" 2>&1 || { cat "$log"; quit "FAILED  $1"; }
}
statements() {
  rm -f "$here/company.sql"
  /usr/bin/qsh -c 'touch -C 1208 "$1"' "$here/company.sql" "$here/company.sql" < /dev/null
  cat > "$here/company.sql"
  cl "RUNSQLSTM SRCSTMF('$here/company.sql') COMMIT(*NONE) NAMING(*SQL)"
  rm -f "$here/company.sql"
}

# With the journal there it is one of ours, perhaps one that stopped part of
# the way, and it goes on
if [ ! -e "/QSYS.LIB/$lib.LIB/QSQJRN.JRN" ]; then
  [ -n "$name" ] || quit 'Give the company a name: sh company.sh LIBRARY "Company name"'
  [ "$lib" = "$main" ] || [ -z "$(ls "/QSYS.LIB/$lib.LIB")" ] || quit "Library $lib isn't empty. Keel leaves it alone."
  cl "CRTJRNRCV JRNRCV($lib/KLRCV0001) THRESHOLD(20000) TEXT('Keel: journal receiver')"
  cl "CRTJRN JRN($lib/QSQJRN) JRNRCV($lib/KLRCV0001) MNGRCV(*SYSTEM) DLTRCV(*YES) TEXT('Keel: journal')"
fi

# Nobody can choose it before it's finished
statements <<END
MERGE INTO $main.KLCOMP C USING (VALUES ('$lib')) AS N (LIBRARY) ON C.LIBRARY = N.LIBRARY
 WHEN NOT MATCHED THEN INSERT (LIBRARY, ACTIVE) VALUES (N.LIBRARY, 'N');
END

# klrole, klarch, klset, klcred and klunit also add columns to older tables, once
tables klcust   KLCUST
tables kluser   KLUSER
tables klacct   KLLINE
tables klweb    KLSESS
tables klfav    KLFAV
tables klitem   KLMOVE
tables klorder  KLSHIPLN
tables klinv    KLPAY
tables klwork   KLWORKPT
tables klpur    KLVPAY
tables klrole   KLFIRST
tables klarch   KLORDERX1
tables klset    KLSETACX1
tables klcred   KLCREDX1
tables klnote   KLLOGX1
tables klunit   KLITUNITX1
# Each time, as these only put in place what belongs there: views, and the
# list of rights
script klrights
script klnotev
script klunitv

statements <<END
UPDATE $lib.KLSET SET NAME = '$name' WHERE NAME = '' AND '$name' <> '';
UPDATE $main.KLCOMP SET ACTIVE = 'Y', NAME = COALESCE((SELECT NAME FROM $lib.KLSET), '') WHERE LIBRARY = '$lib';
END
rm -f "$log"
echo "$lib is ready."
