#!/QOpenSys/usr/bin/sh
# Add another company to Keel, in a library of its own.
#   sh company.sh LIBRARY "Company name"
# The library must be there already, and be empty. Those who are
# administrators in the main company become administrators in it.
# Run it again with a company's library to build that company again, which has
# to be done after each new version of Keel. The name is then left as it is.

here=$(cd "$(dirname "$0")" && pwd)
[ -f "$here/keel.env" ] && . "$here/keel.env"
main=${KEEL_LIB:-KEEL}
lib=$(echo "$1" | tr a-z A-Z)
name=$(echo "$2" | sed "s/'/''/g")
log=$here/company.log

quit() { echo "$1"; exit 1; }
echo "$lib" | grep -Eq '^[A-Z$#@][A-Z0-9$#@_]{0,9}$' || quit 'Use: sh company.sh LIBRARY "Company name"'
[ "$lib" = "$main" ] && quit "$lib is the main company's library. Use build.sh for it."
[ -d "/QSYS.LIB/$lib.LIB" ] || quit "There is no library $lib. Make it first."

cl() {
  system "$1" > "$log" 2>&1 || { cat "$log"; quit "FAILED  $1"; }
}
statements() {
  rm -f "$here/company.sql"
  /usr/bin/qsh -c 'touch -C 1208 "$1"' "$here/company.sql" "$here/company.sql"
  cat > "$here/company.sql"
  cl "RUNSQLSTM SRCSTMF('$here/company.sql') COMMIT(*NONE) NAMING(*SQL)"
  rm -f "$here/company.sql"
}

# With KEEL.BNDDIR there, it is one of ours, perhaps one that stopped part of
# the way, and it goes on
if [ ! -e "/QSYS.LIB/$lib.LIB/KEEL.BNDDIR" ]; then
  [ -n "$name" ] || quit 'Give the company a name: sh company.sh LIBRARY "Company name"'
  [ -z "$(ls "/QSYS.LIB/$lib.LIB")" ] || quit "Library $lib isn't empty. Keel leaves it alone."
  cl "CRTJRNRCV JRNRCV($lib/KLRCV0001) THRESHOLD(20000) TEXT('Keel: journal receiver')"
  cl "CRTJRN JRN($lib/QSQJRN) JRNRCV($lib/KLRCV0001) MNGRCV(*SYSTEM) DLTRCV(*YES) TEXT('Keel: journal')"
  cl "CRTBNDDIR BNDDIR($lib/KEEL) TEXT('Keel: service programs')"
fi

# Nobody can go into it before it's finished
statements <<END
MERGE INTO $main.KLCOMP C USING (VALUES ('$lib')) AS N (LIBRARY) ON C.LIBRARY = N.LIBRARY
 WHEN NOT MATCHED THEN INSERT (LIBRARY, ACTIVE) VALUES (N.LIBRARY, 'N');
END

KEEL_LIB=$lib KEEL_MAIN=$main sh "$here/build.sh" || exit 1

# Its programs must use only its own service programs, and so its own tables
statements <<END
BEGIN
  IF EXISTS (SELECT 1 FROM QSYS2.BOUND_SRVPGM_INFO WHERE PROGRAM_LIBRARY = '$lib'
              AND BOUND_SERVICE_PROGRAM LIKE 'KL%' AND BOUND_SERVICE_PROGRAM_LIBRARY <> '$lib') THEN
    UPDATE $main.KLCOMP SET ACTIVE = 'N' WHERE LIBRARY = '$lib';
    SIGNAL SQLSTATE '75001' SET MESSAGE_TEXT = 'Some programs are bound to another library. The company was not opened.';
  END IF;
END;
END

statements <<END
UPDATE $lib.KLSET SET NAME = '$name' WHERE NAME = '' AND '$name' <> '';
INSERT INTO $lib.KLUSERRL (USERID, ROLEID)
  SELECT M.USERID, R.ID FROM $main.KLMAY M JOIN $lib.KLROLE R ON R.ISADMIN = 'Y'
   WHERE M.CODE = 'admin' AND NOT EXISTS (SELECT 1 FROM $lib.KLMAY L WHERE L.CODE = 'admin')
     AND NOT EXISTS (SELECT 1 FROM $lib.KLUSERRL X WHERE X.USERID = M.USERID AND X.ROLEID = R.ID);
UPDATE $main.KLCOMP SET ACTIVE = 'Y' WHERE LIBRARY = '$lib';
END
KEEL_LIB=$lib KEEL_MAIN=$main sh "$here/build.sh" klenter || exit 1
rm -f "$log"
echo "$lib is ready."
