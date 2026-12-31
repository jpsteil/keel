-- Keel: searches people saved on the web page, each for one list of one
-- company.  QUERY is as in the page's address.  ATOPEN is Y for the one
-- that comes up when the list opens.  Only the main company has this table.
CREATE TABLE KLFAV (
  ID        INTEGER GENERATED ALWAYS AS IDENTITY (START WITH 1 INCREMENT BY 1 NO CACHE) PRIMARY KEY,
  USERID    INTEGER       NOT NULL REFERENCES KLUSER (ID) ON DELETE CASCADE,
  COMPID    INTEGER       NOT NULL,
  LISTNAME  VARCHAR(20)   NOT NULL,
  NAME      VARCHAR(40)   NOT NULL CHECK (NAME <> ''),
  QUERY     VARCHAR(2000) NOT NULL DEFAULT '',
  ATOPEN    CHAR(1)       NOT NULL DEFAULT 'N' CHECK (ATOPEN IN ('Y', 'N')),
  UNIQUE (USERID, COMPID, LISTNAME, NAME)
);
