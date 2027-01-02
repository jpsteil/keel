#!/QOpenSys/usr/bin/sh
# Add a company without the 5250 screens: make its tables in a library of its
# own, and add it to the list that Keel offers.
#   sh company.sh LIBRARY "Company name"
# The library must be there already, and be empty. It can also be the one with
# the programs. Program KLSETUP does the work, and can be run again: it adds
# what is missing, and nothing is ever deleted. A name that is there is kept.

here=$(cd "$(dirname "$0")" && pwd)
asked=$KEEL_LIB
[ -f "$here/keel.env" ] && . "$here/keel.env"
main=${asked:-${KEEL_LIB:-KEEL}}
lib=$(echo "$1" | tr a-z A-Z)
log=$here/company.log

quit() { echo "$1"; exit 1; }
echo "$lib" | grep -Eq '^[A-Z$#@][A-Z0-9$#@_]{0,9}$' || quit 'Use: sh company.sh LIBRARY "Company name"'
[ -e "/QSYS.LIB/$main.LIB/KLSETUP.PGM" ] || quit "Keel isn't in $main. Run build.sh first."

# A parameter must be as long as the program expects
name=$(printf '%-40.40s' "$2" | sed "s/'/''/g")
if system "CALL PGM($main/KLSETUP) PARM('$lib' '$name')" > "$log" 2>&1; then
  rm -f "$log"
  echo "$lib is ready."
else
  cat "$log"
  quit "FAILED"
fi
