-- Keel: accounting.  The library's journal is QSQJRN, so tables made with
-- SQL are journaled by themselves.  Create it first:
--   CRTJRNRCV JRNRCV(KEEL/KLRCV0001) THRESHOLD(20000)
--   CRTJRN JRN(KEEL/QSQJRN) JRNRCV(KEEL/KLRCV0001) MNGRCV(*SYSTEM) DLTRCV(*YES)
--
-- ACCTTYPE is A=asset, L=liability, E=equity, I=income, X=expense.
-- AMOUNT above 0 is a debit, below 0 a credit.
-- A posted entry is never changed, only reversed, and only once.

CREATE TABLE KEEL.KLACCT (
  ACCTNO    INTEGER     NOT NULL PRIMARY KEY CHECK (ACCTNO BETWEEN 1000 AND 9999),
  NAME      VARCHAR(40) NOT NULL,
  ACCTTYPE  CHAR(1)     NOT NULL CHECK (ACCTTYPE IN ('A', 'L', 'E', 'I', 'X')),
  ACTIVE    CHAR(1)     NOT NULL DEFAULT 'Y' CHECK (ACTIVE IN ('Y', 'N')),
  CHANGEDBY VARCHAR(30) NOT NULL DEFAULT '',
  CHANGED   TIMESTAMP   NOT NULL GENERATED ALWAYS FOR EACH ROW ON UPDATE AS ROW CHANGE TIMESTAMP
);

CREATE TABLE KEEL.KLENTRY (
  ID        INTEGER GENERATED ALWAYS AS IDENTITY (START WITH 1 INCREMENT BY 1 NO CACHE) PRIMARY KEY,
  ENTRYDATE DATE        NOT NULL,
  DESCR     VARCHAR(50) NOT NULL,
  SOURCE    VARCHAR(10) NOT NULL DEFAULT 'MANUAL',
  REVERSES  INTEGER     REFERENCES KEEL.KLENTRY (ID) ON DELETE RESTRICT,
  POSTEDBY  VARCHAR(30) NOT NULL,
  POSTED    TIMESTAMP   NOT NULL DEFAULT CURRENT TIMESTAMP
);

CREATE UNIQUE WHERE NOT NULL INDEX KEEL.KLENTRYX1 ON KEEL.KLENTRY (REVERSES);

CREATE TABLE KEEL.KLLINE (
  ENTRYID   INTEGER       NOT NULL REFERENCES KEEL.KLENTRY (ID) ON DELETE RESTRICT,
  LINENO    SMALLINT      NOT NULL,
  ACCTNO    INTEGER       NOT NULL REFERENCES KEEL.KLACCT (ACCTNO) ON DELETE RESTRICT,
  AMOUNT    DECIMAL(13,2) NOT NULL CHECK (AMOUNT <> 0),
  PRIMARY KEY (ENTRYID, LINENO)
);

INSERT INTO KEEL.KLACCT (ACCTNO, NAME, ACCTTYPE, CHANGEDBY) VALUES
 (1000, 'Cash', 'A', 'setup'),
 (1100, 'Accounts receivable', 'A', 'setup'),
 (1200, 'Inventory', 'A', 'setup'),
 (1250, 'Work in process', 'A', 'setup'),
 (1500, 'Equipment', 'A', 'setup'),
 (1590, 'Accumulated depreciation', 'A', 'setup'),
 (2000, 'Accounts payable', 'L', 'setup'),
 (2100, 'Sales tax payable', 'L', 'setup'),
 (2200, 'Goods received, not billed', 'L', 'setup'),
 (2500, 'Loans', 'L', 'setup'),
 (3000, 'Owner''s equity', 'E', 'setup'),
 (3900, 'Retained earnings', 'E', 'setup'),
 (4000, 'Sales', 'I', 'setup'),
 (4100, 'Sales returns', 'I', 'setup'),
 (4200, 'Freight charged to customers', 'I', 'setup'),
 (5000, 'Cost of goods sold', 'X', 'setup'),
 (5100, 'Inventory adjustments', 'X', 'setup'),
 (6000, 'Wages', 'X', 'setup'),
 (6100, 'Rent', 'X', 'setup'),
 (6200, 'Utilities', 'X', 'setup'),
 (6300, 'Office supplies', 'X', 'setup'),
 (6400, 'Freight paid', 'X', 'setup'),
 (6500, 'Depreciation', 'X', 'setup'),
 (6900, 'Other expenses', 'X', 'setup');
