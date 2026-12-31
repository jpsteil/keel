-- Keel: companies.  Each has its own library, with its own tables and
-- programs.  These are only in the main company's library, and the others
-- reach them there (see klshare.sql).  company.sh adds a company.
-- NAME is a copy of the name in that company's own settings.
CREATE TABLE KLCOMP (
  ID        INTEGER GENERATED ALWAYS AS IDENTITY (START WITH 1 INCREMENT BY 1 NO CACHE) PRIMARY KEY,
  LIBRARY   VARCHAR(10) NOT NULL UNIQUE,
  NAME      VARCHAR(40) NOT NULL DEFAULT '',
  ISMAIN    CHAR(1)     NOT NULL DEFAULT 'N' CHECK (ISMAIN IN ('Y', 'N')),
  ACTIVE    CHAR(1)     NOT NULL DEFAULT 'Y' CHECK (ACTIVE IN ('Y', 'N')),
  MADE      TIMESTAMP   NOT NULL DEFAULT CURRENT TIMESTAMP
);
INSERT INTO KLCOMP (LIBRARY, ISMAIN) VALUES ('&LIB', 'Y');

-- The company someone is signed in to, or a token is for.  Null is the main
-- one, for those from before there were others
ALTER TABLE KLSESS ADD COLUMN COMPID INTEGER;

CREATE INDEX KLCOMPX1 ON KLCOMP (ISMAIN);
