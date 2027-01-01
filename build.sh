#!/QOpenSys/usr/bin/sh
# Build Keel on IBM i, from the source members in its library: KEEL, unless
# KEEL_LIB says otherwise, here or in a file keel.env next to this one.
#   sh build.sh            everything
#   sh build.sh KLITEMS KLITEMD KLITEMR    only these
# Tables are made only when they aren't there. klrole, klarch, klset, klcred,
# klunit and klcomp also add columns to older tables, once. Nothing is ever deleted.
# KEEL_MAIN is the main company's library, when this one is for another company:
# see company.sh. The source is always the main one's.
# It stops at the first failure and shows the end of the log.

here=$(cd "$(dirname "$0")" && pwd)
asked=$KEEL_LIB
[ -f "$here/keel.env" ] && . "$here/keel.env"
lib=${asked:-${KEEL_LIB:-KEEL}}
main=${KEEL_MAIN:-$lib}
log=$here/build.log
only=" $* "

wanted() {
  [ "$only" = "  " ] && return 0
  case "$only" in *" $1 "*) return 0 ;; esac
  return 1
}

# in_library COMMAND: run it with the library first in the library list, and
# the main one, for the source, last. The current library comes before both, so
# it is set too: else programs could be bound to another company's
in_library() {
  /usr/bin/qsh -c 'liblist -c "$1" >/dev/null || exit 1
    liblist -d "$1" >/dev/null 2>&1; liblist -af "$1" >/dev/null
    [ "$1" = "$3" ] || { liblist -d "$3" >/dev/null 2>&1; liblist -al "$3" >/dev/null; }
    system "$2"' "$lib" "$1" "$main"
}

# sql FILE: a copy of sql/FILE.sql, with &LIB and &MAIN as the libraries
sql() {
  sed "s/&LIB/$lib/g; s/&MAIN/$main/g" "$here/sql/$1.sql" > "$here/ready.sql"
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
    sql "$1"
    run "tables of $1" "RUNSQLSTM SRCSTMF('$here/ready.sql') COMMIT(*NONE) NAMING(*SQL) DFTRDBCOL($lib)"
    rm -f "$here/ready.sql"
  fi
}

# service NAME COMMIT TEXT [SERVICE PROGRAMS IT CALLS] [ACTIVATION GROUP]
service() {
  wanted "$1" || return 0
  bound=
  for s in $4; do bound="$bound ($lib/$s)"; done
  [ -n "$bound" ] && bound="BNDSRVPGM($bound)"
  run "module $1" "CRTSQLRPGI OBJ($lib/$1) SRCFILE($main/QRPGLESRC) SRCMBR($1) OBJTYPE(*MODULE) COMMIT($2) DFTRDBCOL($lib) DBGVIEW(*SOURCE) REPLACE(*YES)"
  run "service program $1" "CRTSRVPGM SRVPGM($lib/$1) MODULE($lib/$1) EXPORT(*SRCFILE) SRCFILE($main/QCLSRC) SRCMBR($1) $bound ACTGRP(${5:-*CALLER}) TEXT('$3')"
  # Fails when it's listed already, which is fine
  system "ADDBNDDIRE BNDDIR($lib/KEEL) OBJ(($lib/$1 *SRVPGM))" > /dev/null 2>&1
}

# procedures FILE: run sql/FILE.sql each time, as it only puts in place what
# belongs there: procedures, views and the list of rights.
procedures() {
  wanted "$1" || return 0
  sql "$1"
  run "$1" "RUNSQLSTM SRCSTMF('$here/ready.sql') COMMIT(*NONE) NAMING(*SQL) DFTRDBCOL($lib)"
  rm -f "$here/ready.sql"
}

screen() {
  wanted "$1" || return 0
  run "screen $1" "CRTDSPF FILE($lib/$1) SRCFILE($main/QDDSSRC) SRCMBR($1) REPLACE(*YES) CHRID(*JOBCCSID) TEXT('$2')"
}

program() {
  wanted "$1" || return 0
  run "program $1" "CRTBNDRPG PGM($lib/$1) SRCFILE($main/QRPGLESRC) SRCMBR($1) REPLACE(*YES) DBGVIEW(*SOURCE) TEXT('$2')"
}

tables klcust   KLCUST
if [ "$lib" = "$main" ]; then tables kluser KLUSER; else procedures klshare; fi
tables klacct   KLLINE
[ "$lib" = "$main" ] && tables klweb KLSESS
[ "$lib" = "$main" ] && tables klfav KLFAV
tables klitem   KLMOVE
tables klorder  KLSHIPLN
tables klinv    KLPAY
tables klwork   KLWORKPT
tables klpur    KLVPAY
tables klrole   KLFIRST
tables klarch   KLORDERX1
tables klset    KLSETACX1
tables klcred   KLCREDX1
[ "$lib" = "$main" ] && tables klcomp KLCOMPX1
tables klnote   KLLOGX1
tables klunit   KLITUNITX1
procedures klrights
procedures klenter
procedures klnotev
procedures klunitv

service KLUSERS *NONE 'Keel: users'
service KLNOTES *CHG  'Keel: notes and the log' "KLUSERS"
service KLARCHS *NONE 'Keel: archiving' "KLUSERS KLNOTES"
service KLSETS  *NONE 'Keel: company settings' "KLUSERS"
service KLCUSTS *NONE 'Keel: customers' "KLUSERS KLARCHS KLSETS KLNOTES"
service KLACCTS *CHG  'Keel: accounting' "KLUSERS KLARCHS KLNOTES"
service KLUNITS *CHG  'Keel: units of measure' "KLUSERS KLARCHS KLNOTES"
service KLITEMS *CHG  'Keel: items and stock' "KLUNITS KLUSERS KLACCTS KLARCHS KLSETS KLNOTES"
service KLORDRS *CHG  'Keel: sales orders and shipments' "KLUNITS KLUSERS KLACCTS KLITEMS KLSETS KLNOTES"
service KLINVS  *CHG  'Keel: invoices and payments' "KLUSERS KLACCTS KLITEMS KLSETS KLNOTES"
service KLWORKS *CHG  'Keel: parts lists and work orders' "KLUNITS KLUSERS KLACCTS KLITEMS KLSETS KLNOTES"
service KLVENDS *NONE 'Keel: vendors' "KLUSERS KLARCHS KLNOTES"
service KLPURS  *CHG  'Keel: purchase orders and receipts' "KLUNITS KLUSERS KLACCTS KLITEMS KLSETS KLNOTES"
service KLBILLS *CHG  'Keel: vendor bills and payments' "KLUSERS KLACCTS KLSETS KLNOTES"
service KLAPI   *CHG  'Keel: the way in for the web' "KLUNITS KLUSERS KLCUSTS KLACCTS KLITEMS KLORDRS KLINVS KLWORKS KLVENDS KLPURS KLBILLS KLARCHS KLSETS KLNOTES" KEELAPI
procedures klapi
procedures klcust_save

screen KLUSERD  'Keel: user screens'
screen KLCUSTD  'Keel: customer screens'
screen KLACCTD  'Keel: account screens'
screen KLJRNLD  'Keel: journal entry screens'
screen KLTRBALD 'Keel: trial balance screen'
screen KLPICKD  'Keel: F4 window for choosing'
screen KLITEMD  'Keel: item and stock screens'
screen KLUNITD  'Keel: units of measure screens'
screen KLITUND  'Keel: units of an item screen'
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
screen KLTOKD   'Keel: tokens screen'
screen KLNOTED  'Keel: notes screens'
screen KLINBD   'Keel: notes for you screen'
screen KLMENUD  'Keel: main menu'
screen KLCOMPD  'Keel: company screen'

program KLUSERR  'Keel: user screens program'
program KLCUSTR  'Keel: customer screens program'
program KLACCTR  'Keel: account screens program'
program KLJRNLR  'Keel: journal entry screens program'
program KLTRBALR 'Keel: trial balance program'
program KLPICKR  'Keel: F4 window for choosing'
program KLUNITR  'Keel: units of measure screens program'
program KLITUNR  'Keel: units of an item screen program'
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
program KLTOKR   'Keel: tokens program'
program KLNOTER  'Keel: notes on a record'
program KLINBR   'Keel: notes for you'
program KLPKLR   'Keel: print a picking list'
program KLMENUR  'Keel: main menu program'
program KLCOMPR  'Keel: choose a company'

# PRDLIB puts the library in the library list while Keel is open. KEEL asks
# which company, if there is more than one to choose from. It then runs that
# company's KEELMENU, so that its library takes the place of this one
wanted KEEL && run "command KEEL" "CRTCMD CMD($lib/KEEL) PGM($lib/KLCOMPR) SRCFILE($main/QCLSRC) SRCMBR(KEEL) PRDLIB($lib) REPLACE(*YES) TEXT('Keel: open the main menu')"
wanted KEELMENU && run "command KEELMENU" "CRTCMD CMD($lib/KEELMENU) PGM($lib/KLMENUR) SRCFILE($main/QCLSRC) SRCMBR(KEEL) PRDLIB($lib) REPLACE(*YES) TEXT('Keel: the menu of one company')"

rm -f "$log"
echo "Done."
