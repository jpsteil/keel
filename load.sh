#!/QOpenSys/usr/bin/sh
# Copy source files into the members of Keel's library, before build.sh,
# which says how the library is chosen.
#   sh load.sh            every file under ibmi/ and sql/ next to this script
# The source files are made if they aren't there, but not the library. A member that is already there is replaced.

here=$(cd "$(dirname "$0")" && pwd)
asked=$KEEL_LIB
[ -f "$here/keel.env" ] && . "$here/keel.env"
lib=${asked:-${KEEL_LIB:-KEEL}}

[ -d "/QSYS.LIB/$lib.LIB" ] || { echo "There is no library $lib. Make it first."; exit 1; }
# QSQLSRC goes into the save file, for KLSETUP to run
for made in QRPGLESRC:112 QDDSSRC:92 QCLSRC:92 QSQLSRC:240; do
  file=${made%:*}
  [ -e "/QSYS.LIB/$lib.LIB/$file.FILE" ] && continue
  system "CRTSRCPF FILE($lib/$file) RCDLEN(${made#*:}) CCSID(37) TEXT('Keel: source')" || exit 1
done

for f in "$here"/ibmi/*/* "$here"/sql/*.sql; do
  file=$(basename "$(dirname "$f")" | tr a-z A-Z)
  [ "$file" = SQL ] && file=QSQLSRC
  name=$(basename "$f")
  member=$(echo "${name%.*}" | tr a-z A-Z)
  type=$(echo "${name##*.}" | tr a-z A-Z)
  to=/QSYS.LIB/$lib.LIB/$file.FILE/$member.MBR
  if system "CPYFRMSTMF FROMSTMF('$f') TOMBR('$to') MBROPT(*REPLACE) STMFCCSID(1208) DBFCCSID(*FILE)" > "$here/load.log" 2>&1 &&
     system "CHGPFM FILE($lib/$file) MBR($member) SRCTYPE($type)" >> "$here/load.log" 2>&1; then
    echo "loaded  $file($member) $type"
  else
    echo "FAILED  $file($member)"
    cat "$here/load.log"
    exit 1
  fi
done
rm -f "$here/load.log"
echo "Loaded."
