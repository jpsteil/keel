"""Copy Keel's source members from IBM i into ibmi/, so git keeps them.
Run from the project folder: .venv/bin/python -m tools.pull"""
from keel import config
from keel.db import Db

SUFFIX = {"RPGLE": "rpgle", "SQLRPGLE": "sqlrpgle", "DSPF": "dspf", "BND": "bnd", "CLLE": "clle"}


def main():
    db = Db(config.load())
    try:
        members = db.select(
            "SELECT SYSTEM_TABLE_NAME AS F, SYSTEM_TABLE_MEMBER AS M, SOURCE_TYPE AS T "
            "FROM QSYS2.SYSPARTITIONSTAT WHERE SYSTEM_TABLE_SCHEMA = ? "
            "AND SYSTEM_TABLE_NAME IN ('QRPGLESRC', 'QDDSSRC', 'QCLSRC') "
            "AND SYSTEM_TABLE_MEMBER LIKE 'KL%' ORDER BY 1, 2", [db.library])
        for m in members:
            file, member = m["F"].strip(), m["M"].strip()
            db.select(f"CREATE OR REPLACE ALIAS QTEMP.KLPULL FOR {db.library}.{file}({member})")
            lines = db.select("SELECT SRCDTA FROM QTEMP.KLPULL ORDER BY SRCSEQ", rows=20000)
            kind = (m["T"] or "txt").strip()
            path = config.ROOT / "ibmi" / file.lower() / f"{member.lower()}.{SUFFIX.get(kind, kind.lower())}"
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("".join(row["SRCDTA"].rstrip() + "\n" for row in lines))
            print(f"{path.relative_to(config.ROOT)}  {len(lines)} lines")
    finally:
        db.close()


if __name__ == "__main__":
    main()
