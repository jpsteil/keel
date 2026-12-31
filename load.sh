#!/QOpenSys/usr/bin/sh
# Copy source files into the members of Keel's library, before build.sh,
# which says how the library is chosen.
#   sh load.sh            every file under ibmi/ next to this script
# A member that is already there is replaced.

here=$(cd "$(dirname "$0")" && pwd)
asked=$KEEL_LIB
[ -f "$here/keel.env" ] && . "$here/keel.env"
lib=${asked:-${KEEL_LIB:-KEEL}}

for f in "$here"/ibmi/*/*; do
  file=$(basename "$(dirname "$f")" | tr a-z A-Z)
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
