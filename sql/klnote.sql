-- Keel: notes on records, who was told about them, and what was changed.
-- KIND and RECID say which record: KIND is as in KLARCHS, such as orders,
-- and the right to see it is KIND with .see after it.
-- WROTE and LOGGED are in UTC.

CREATE TABLE KLNOTE (
  ID        INTEGER GENERATED ALWAYS AS IDENTITY (START WITH 1 INCREMENT BY 1 NO CACHE) PRIMARY KEY,
  KIND      VARCHAR(10)   NOT NULL,
  RECID     INTEGER       NOT NULL,
  BODY      VARCHAR(6000) CCSID 1208 NOT NULL,
  USERID    INTEGER       NOT NULL,
  WHOBY     VARCHAR(30)   NOT NULL,
  WROTE     TIMESTAMP     NOT NULL,
  ACTIVE    CHAR(1)       NOT NULL DEFAULT 'Y' CHECK (ACTIVE IN ('Y', 'N')),
  ARCHBY    VARCHAR(30)   NOT NULL DEFAULT '',
  ARCHIVED  TIMESTAMP
);
CREATE INDEX KLNOTEX1 ON KLNOTE (KIND, RECID);

-- SEEN is null until they have seen it
CREATE TABLE KLNOTETO (
  NOTEID    INTEGER       NOT NULL REFERENCES KLNOTE (ID) ON DELETE RESTRICT,
  USERID    INTEGER       NOT NULL,
  SEEN      TIMESTAMP,
  PRIMARY KEY (USERID, NOTEID)
);
CREATE INDEX KLNOTETOX1 ON KLNOTETO (NOTEID);

-- Filled by the service programs as they save.  NEEDS is the right it takes
-- to see this one, blank if none beyond the record's, so that amounts stay hidden
CREATE TABLE KLLOG (
  ID        INTEGER GENERATED ALWAYS AS IDENTITY (START WITH 1 INCREMENT BY 1 NO CACHE) PRIMARY KEY,
  KIND      VARCHAR(10)   NOT NULL,
  RECID     INTEGER       NOT NULL,
  FIELD     VARCHAR(12)   NOT NULL,
  ABOUT     VARCHAR(20)   NOT NULL DEFAULT '',
  OLDVAL    VARCHAR(60)   NOT NULL DEFAULT '',
  NEWVAL    VARCHAR(60)   NOT NULL DEFAULT '',
  NEEDS     VARCHAR(20)   NOT NULL DEFAULT '',
  WHOBY     VARCHAR(30)   NOT NULL,
  LOGGED    TIMESTAMP     NOT NULL
);

-- Roles that already let someone do more than look may write notes too
INSERT INTO KLROLERT (ROLEID, CODE)
  SELECT DISTINCT T.ROLEID, 'notes.write' FROM KLROLERT T
   WHERE T.CODE NOT LIKE '%.see' AND T.CODE NOT LIKE 'money.%' AND T.CODE <> 'tokens.make';

-- build.sh looks for this last one
CREATE INDEX KLLOGX1 ON KLLOG (KIND, RECID);
