#!/QOpenSys/usr/bin/sh
# Build Keel on IBM i, from the source members in its library: KEEL, unless
# KEEL_LIB says otherwise, here or in a file keel.env next to this one.
#   sh build.sh            everything
#   sh build.sh KLITEMS KLITEMD KLITEMR    only these
# Tables are made only when they aren't there. klrole, klarch, klset and klcred
# also add columns to older tables, once. Nothing is ever deleted.
# It stops at the first failure and shows the end of the log.

here=$(cd "$(dirname "$0")" && pwd)
[ -f "$here/keel.env" ] && . "$here/keel.env"
lib=${KEEL_LIB:-KEEL}
log=$here/build.log
only=" $* "

wanted() {
  [ "$only" = "  " ] && return 0
  case "$only" in *" $1 "*) return 0 ;; esac
  return 1
}

# in_library COMMAND: run it with the library first in the library list
in_library() {
  /usr/bin/qsh -c 'liblist -d "$1" >/dev/null 2>&1; liblist -af "$1" >/dev/null; system "$2"' "$lib" "$1"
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
  wanted "$1" || return 0
  if [ -e "/QSYS.LIB/$lib.LIB/$2.FILE" ]; then
    echo "there   tables of $1"
  else
    run "tables of $1" "RUNSQLSTM SRCSTMF('$here/sql/$1.sql') COMMIT(*NONE) NAMING(*SQL) DFTRDBCOL($lib)"
  fi
}

# service NAME COMMIT TEXT [SERVICE PROGRAMS IT CALLS] [ACTIVATION GROUP]
service() {
  wanted "$1" || return 0
  bound=
  for s in $4; do bound="$bound ($lib/$s)"; done
  [ -n "$bound" ] && bound="BNDSRVPGM($bound)"
  run "module $1" "CRTSQLRPGI OBJ($lib/$1) SRCFILE($lib/QRPGLESRC) SRCMBR($1) OBJTYPE(*MODULE) COMMIT($2) DFTRDBCOL($lib) DBGVIEW(*SOURCE) REPLACE(*YES)"
  run "service program $1" "CRTSRVPGM SRVPGM($lib/$1) MODULE($lib/$1) EXPORT(*SRCFILE) SRCFILE($lib/QCLSRC) SRCMBR($1) $bound ACTGRP(${5:-*CALLER}) TEXT('$3')"
  # Fails when it's listed already, which is fine
  system "ADDBNDDIRE BNDDIR($lib/KEEL) OBJ(($lib/$1 *SRVPGM))" > /dev/null 2>&1
}

# procedures FILE: run sql/FILE.sql each time, as it only puts in place what
# belongs there: procedures, views and the list of rights.
# &LIB in it stands for the library
procedures() {
  wanted "$1" || return 0
  sed "s/&LIB/$lib/g" "$here/sql/$1.sql" > "$here/procedures.sql"
  run "$1" "RUNSQLSTM SRCSTMF('$here/procedures.sql') COMMIT(*NONE) NAMING(*SQL)"
  rm -f "$here/procedures.sql"
}

screen() {
  wanted "$1" || return 0
  run "screen $1" "CRTDSPF FILE($lib/$1) SRCFILE($lib/QDDSSRC) SRCMBR($1) REPLACE(*YES) CHRID(*JOBCCSID) TEXT('$2')"
}

program() {
  wanted "$1" || return 0
  run "program $1" "CRTBNDRPG PGM($lib/$1) SRCFILE($lib/QRPGLESRC) SRCMBR($1) REPLACE(*YES) DBGVIEW(*SOURCE) TEXT('$2')"
}

tables klcust   KLCUST
tables kluser   KLUSER
tables klacct   KLLINE
tables klweb    KLSESS
tables klitem   KLMOVE
tables klorder  KLSHIPLN
tables klinv    KLPAY
tables klwork   KLWORKPT
tables klpur    KLVPAY
tables klrole   KLFIRST
tables klarch   KLORDERX1
tables klset    KLSETACX1
tables klcred   KLCREDX1
procedures klrights

service KLUSERS *NONE 'Keel: users'
service KLARCHS *NONE 'Keel: archiving' "KLUSERS"
service KLSETS  *NONE 'Keel: company settings' "KLUSERS"
service KLCUSTS *NONE 'Keel: customers' "KLUSERS KLARCHS KLSETS"
service KLACCTS *CHG  'Keel: accounting' "KLUSERS KLARCHS"
service KLITEMS *CHG  'Keel: items and stock' "KLUSERS KLACCTS KLARCHS KLSETS"
service KLORDRS *CHG  'Keel: sales orders and shipments' "KLUSERS KLACCTS KLITEMS KLSETS"
service KLINVS  *CHG  'Keel: invoices and payments' "KLUSERS KLACCTS KLITEMS KLSETS"
service KLWORKS *CHG  'Keel: parts lists and work orders' "KLUSERS KLACCTS KLITEMS KLSETS"
service KLVENDS *NONE 'Keel: vendors' "KLUSERS KLARCHS"
service KLPURS  *CHG  'Keel: purchase orders and receipts' "KLUSERS KLACCTS KLITEMS KLSETS"
service KLBILLS *CHG  'Keel: vendor bills and payments' "KLUSERS KLACCTS KLSETS"
service KLAPI   *CHG  'Keel: the way in for the web' "KLUSERS KLCUSTS KLACCTS KLITEMS KLORDRS KLINVS KLWORKS KLVENDS KLPURS KLBILLS KLARCHS KLSETS" KEELAPI
procedures klapi
procedures klcust_save

screen KLUSERD  'Keel: user screens'
screen KLCUSTD  'Keel: customer screens'
screen KLACCTD  'Keel: account screens'
screen KLJRNLD  'Keel: journal entry screens'
screen KLTRBALD 'Keel: trial balance screen'
screen KLPICKD  'Keel: F4 window for choosing'
screen KLITEMD  'Keel: item and stock screens'
screen KLBOMD   'Keel: parts list screen'
screen KLORDRD  'Keel: sales order screens'
screen KLSHIPD  'Keel: shipment screens'
screen KLINVD   'Keel: invoice screens'
screen KLAGED   'Keel: who owes what screen'
screen KLWORKD  'Keel: work order screens'
screen KLVENDD  'Keel: vendor screens'
screen KLPURD   'Keel: purchase order screens'
screen KLRCPTD  'Keel: receipt screens'
screen KLBILLD  'Keel: vendor bill screens'
screen KLOWED   'Keel: what we owe screen'
screen KLROLED  'Keel: role screens'
screen KLSETD   'Keel: company settings screen'
screen KLMENUD  'Keel: main menu'

program KLUSERR  'Keel: user screens program'
program KLCUSTR  'Keel: customer screens program'
program KLACCTR  'Keel: account screens program'
program KLJRNLR  'Keel: journal entry screens program'
program KLTRBALR 'Keel: trial balance program'
program KLPICKR  'Keel: F4 window for choosing'
program KLBOMR   'Keel: parts list screen program'
program KLITEMR  'Keel: item and stock screens program'
program KLORDRR  'Keel: sales order screens program'
program KLSHIPR  'Keel: shipment screens program'
program KLINVR   'Keel: invoice screens program'
program KLAGER   'Keel: who owes what program'
program KLWORKR  'Keel: work order screens program'
program KLVENDR  'Keel: vendor screens program'
program KLPURR   'Keel: purchase order screens program'
program KLRCPTR  'Keel: receipt screens program'
program KLBILLR  'Keel: vendor bill screens program'
program KLOWER   'Keel: what we owe program'
program KLROLER  'Keel: role screens program'
program KLSETR   'Keel: company settings program'
program KLPKLR   'Keel: print a picking list'
program KLMENUR  'Keel: main menu program'

# PRDLIB puts the library in the library list while Keel is open
wanted KEEL && run "command KEEL" "CRTCMD CMD($lib/KEEL) PGM($lib/KLMENUR) SRCFILE($lib/QCLSRC) SRCMBR(KEEL) PRDLIB($lib) REPLACE(*YES) TEXT('Keel: open the main menu')"

rm -f "$log"
echo "Done."
