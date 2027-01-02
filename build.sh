#!/QOpenSys/usr/bin/sh
# Build Keel's programs, screens and command on IBM i, from the source members
# in its library: KEEL, unless KEEL_LIB says otherwise, here or in a file
# keel.env next to this one.
#   sh build.sh            everything
#   sh build.sh KLITEMS KLITEMD KLITEMR    only these
# There is one set of them for all companies. Program KLSETUP makes the tables
# of a company, in that one's library: KEEL calls it, and so does company.sh.
# It stops at the first failure and shows the end of the log.

here=$(cd "$(dirname "$0")" && pwd)
asked=$KEEL_LIB
[ -f "$here/keel.env" ] && . "$here/keel.env"
lib=${asked:-${KEEL_LIB:-KEEL}}
# The oldest release that savf.sh is to save for, such as V7R4M0
rls=${KEEL_RLS:-*CURRENT}
main=$lib
log=$here/build.log
only=" $* "
. "$here/common.sh"

wanted() {
  [ "$only" = "  " ] && return 0
  case "$only" in *" $1 "*) return 0 ;; esac
  return 1
}

# Nothing says which library the programs are in, nor whose tables they use, so
# that the library list decides: service programs are bound as *LIBL, and SQL
# has no default library
# service NAME COMMIT TEXT [SERVICE PROGRAMS IT CALLS] [ACTIVATION GROUP]
service() {
  wanted "$1" || return 0
  bound=
  for s in $4; do bound="$bound (*LIBL/$s)"; done
  [ -n "$bound" ] && bound="BNDSRVPGM($bound)"
  run "module $1" "CRTSQLRPGI OBJ($lib/$1) SRCFILE($lib/QRPGLESRC) SRCMBR($1) OBJTYPE(*MODULE) OPTION(*SYS) COMMIT($2) DBGVIEW(*SOURCE) TGTRLS($rls) REPLACE(*YES)"
  run "service program $1" "CRTSRVPGM SRVPGM($lib/$1) MODULE($lib/$1) EXPORT(*SRCFILE) SRCFILE($lib/QCLSRC) SRCMBR($1) $bound ACTGRP(${5:-*CALLER}) TGTRLS($rls) TEXT('$3')"
  # Fails when it's listed already, which is fine
  system "ADDBNDDIRE BNDDIR($lib/KEEL) OBJ((*LIBL/$1 *SRVPGM))" > /dev/null 2>&1
}

screen() {
  wanted "$1" || return 0
  run "screen $1" "CRTDSPF FILE($lib/$1) SRCFILE($lib/QDDSSRC) SRCMBR($1) REPLACE(*YES) CHRID(*JOBCCSID) TEXT('$2')"
}

program() {
  wanted "$1" || return 0
  run "program $1" "CRTBNDRPG PGM($lib/$1) SRCFILE($lib/QRPGLESRC) SRCMBR($1) REPLACE(*YES) DBGVIEW(*SOURCE) TGTRLS($rls) TEXT('$2')"
}

# A program with SQL in it
sqlprogram() {
  wanted "$1" || return 0
  run "program $1" "CRTSQLRPGI OBJ($lib/$1) SRCFILE($lib/QRPGLESRC) SRCMBR($1) OBJTYPE(*PGM) OPTION(*SYS) COMMIT(*NONE) DBGVIEW(*SOURCE) TGTRLS($rls) REPLACE(*YES) TEXT('$2')"
}

if [ ! -e "/QSYS.LIB/$lib.LIB/KEEL.BNDDIR" ]; then
  run "binding directory" "CRTBNDDIR BNDDIR($lib/KEEL) TEXT('Keel: service programs')"
fi
tables klcomp KLCOMP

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
wanted KLAPI && script klapi
wanted KLCUSTS && script klcustsv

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
screen KLSETUPD 'Keel: first company screen'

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
sqlprogram KLSETUP 'Keel: make what a company needs'
program KEEL     'Keel: the way in'

# The library must be in the library list to use it
wanted KEEL && run "command KEEL" "CRTCMD CMD($lib/KEEL) PGM(*LIBL/KEEL) SRCFILE($lib/QCLSRC) SRCMBR(KEEL) REPLACE(*YES) TEXT('Keel: open the main menu')"

# After a whole build, KEEL brings each company up to date as it is opened
if [ "$only" = "  " ]; then
  [ -e "/QSYS.LIB/$lib.LIB/KEELBUILD.DTAARA" ] ||
    run "data area KEELBUILD" "CRTDTAARA DTAARA($lib/KEELBUILD) TYPE(*CHAR) LEN(30) TEXT('Keel: which build this is')"
  run "build number" "CHGDTAARA DTAARA($lib/KEELBUILD *ALL) VALUE('$(date +%Y%m%d%H%M%S)')"
fi

rm -f "$log"
echo "Done."
