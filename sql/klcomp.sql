-- Keel: the companies to choose from.  This one is in the library with the
-- programs, and company.sh fills it.  Everything else about a company, its
-- users too, is in the company's own library.
-- After restoring a company under another name, change LIBRARY here.
-- NAME is a copy of the name in that company's own settings.
CREATE TABLE KLCOMP (
  ID        INTEGER GENERATED ALWAYS AS IDENTITY (START WITH 1 INCREMENT BY 1 NO CACHE) PRIMARY KEY,
  LIBRARY   VARCHAR(10) NOT NULL UNIQUE,
  NAME      VARCHAR(40) NOT NULL DEFAULT '',
  ACTIVE    CHAR(1)     NOT NULL DEFAULT 'Y' CHECK (ACTIVE IN ('Y', 'N')),
  MADE      TIMESTAMP   NOT NULL DEFAULT CURRENT TIMESTAMP
);
