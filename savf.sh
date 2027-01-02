#!/QOpenSys/usr/bin/sh
# Save Keel's programs, without any company's data, to install it elsewhere.
# Run build.sh first.
#   sh savf.sh            makes keel.savf next to this script
# For an older release than this system's, put KEEL_RLS=V7R4M0 in keel.env
# and build everything again first.

here=$(cd "$(dirname "$0")" && pwd)
asked=$KEEL_LIB
[ -f "$here/keel.env" ] && . "$here/keel.env"
lib=${asked:-${KEEL_LIB:-KEEL}}
main=$lib
rls=${KEEL_RLS:-*CURRENT}
log=$here/savf.log
. "$here/common.sh"

[ -e "/QSYS.LIB/$lib.LIB/KEELBUILD.DTAARA" ] || { echo "Run sh build.sh first, for all of Keel."; exit 1; }

# Each by name, as a company's tables can be in this library too
names="KEEL KEELBUILD QSQLSRC"
for f in "$here"/ibmi/qddssrc/*.dspf "$here"/ibmi/qclsrc/*.bnd "$here"/ibmi/qrpglesrc/*r.rpgle "$here"/ibmi/qrpglesrc/klsetup.sqlrpgle; do
  name=$(basename "$f" | sed 's/\..*//' | tr a-z A-Z)
  names="$names $name"
done

if [ -e "/QSYS.LIB/$lib.LIB/KEELSAVF.FILE" ]; then
  run "empty save file" "CLRSAVF FILE($lib/KEELSAVF)"
else
  run "save file" "CRTSAVF FILE($lib/KEELSAVF) TEXT('Keel: to install elsewhere')"
fi
run "save" "SAVOBJ OBJ($names) LIB($lib) DEV(*SAVF) OBJTYPE(*PGM *SRVPGM *CMD *BNDDIR *DTAARA *FILE) SAVF($lib/KEELSAVF) TGTRLS($rls) DTACPR(*YES)"
run "copy" "CPYTOSTMF FROMMBR('/QSYS.LIB/$lib.LIB/KEELSAVF.FILE') TOSTMF('$here/keel.savf') STMFOPT(*REPLACE)"
rm -f "$log"
echo "keel.savf is ready. It was saved from library $lib."
