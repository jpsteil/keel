-- Keel: roles, what each may do, and who has which.  A person can have
-- more than one, and the rights add up.
-- KLRIGHT is every right there is. klrights.sql fills it at each build.
-- The administrator role has every right and can't be changed.

CREATE TABLE KLRIGHT (
  CODE      VARCHAR(20) NOT NULL PRIMARY KEY,
  AREA      VARCHAR(20) NOT NULL,
  NAME      VARCHAR(40) NOT NULL,
  SEQ       INTEGER     NOT NULL
);

-- What a right is no use without.  Saving a role adds these too
CREATE TABLE KLRTNEED (
  CODE      VARCHAR(20) NOT NULL,
  NEEDS     VARCHAR(20) NOT NULL,
  PRIMARY KEY (CODE, NEEDS)
);

CREATE TABLE KLROLE (
  ID        INTEGER GENERATED ALWAYS AS IDENTITY (START WITH 1 INCREMENT BY 1 NO CACHE) PRIMARY KEY,
  NAME      VARCHAR(30) NOT NULL UNIQUE,
  ABOUT     VARCHAR(60) NOT NULL DEFAULT '',
  ISADMIN   CHAR(1)     NOT NULL DEFAULT 'N' CHECK (ISADMIN IN ('Y', 'N')),
  ACTIVE    CHAR(1)     NOT NULL DEFAULT 'Y' CHECK (ACTIVE IN ('Y', 'N')),
  CHANGEDBY VARCHAR(30) NOT NULL DEFAULT '',
  CHANGED   TIMESTAMP   NOT NULL GENERATED ALWAYS FOR EACH ROW ON UPDATE AS ROW CHANGE TIMESTAMP
);

CREATE TABLE KLROLERT (
  ROLEID    INTEGER     NOT NULL REFERENCES KLROLE (ID) ON DELETE CASCADE,
  CODE      VARCHAR(20) NOT NULL,
  PRIMARY KEY (ROLEID, CODE)
);

-- RESTRICT, as KLUSER may be in another library, with another journal
CREATE TABLE KLUSERRL (
  USERID    INTEGER     NOT NULL REFERENCES &MAIN.KLUSER (ID) ON DELETE RESTRICT ON UPDATE RESTRICT,
  ROLEID    INTEGER     NOT NULL REFERENCES KLROLE (ID) ON DELETE RESTRICT,
  PRIMARY KEY (USERID, ROLEID)
);

INSERT INTO KLROLE (NAME, ABOUT, ISADMIN, CHANGEDBY) VALUES
 ('Administrator', 'Everything, with users and roles', 'Y', 'setup'),
 ('User', 'Everything but users, roles, settings and credit holds', 'N', 'setup'),
 ('View only', 'Sees everything, amounts too, and changes nothing', 'N', 'setup'),
 ('Sales', 'Customers, sales orders and invoices', 'N', 'setup'),
 ('Purchasing', 'Works purchase orders', 'N', 'setup'),
 ('Purchasing manager', 'Purchase orders, and adds items and vendors', 'N', 'setup'),
 ('Warehouse', 'Ships, receives and counts, without amounts', 'N', 'setup'),
 ('Production', 'Work orders and parts lists, without amounts', 'N', 'setup'),
 ('Accounting', 'The books, invoices, bills and payments', 'N', 'setup');

INSERT INTO KLROLERT (ROLEID, CODE)
  SELECT R.ID, X.CODE FROM (VALUES
   ('User', 'accounts.add'), ('User', 'accounts.archive'), ('User', 'accounts.change'),
   ('User', 'accounts.see'), ('User', 'bills.add'), ('User', 'bills.archive'),
   ('User', 'bills.pay'), ('User', 'bills.see'), ('User', 'customers.add'),
   ('User', 'customers.archive'), ('User', 'customers.change'), ('User', 'customers.see'),
   ('User', 'entries.add'), ('User', 'entries.archive'), ('User', 'entries.reverse'),
   ('User', 'entries.see'), ('User', 'invoices.add'), ('User', 'invoices.archive'),
   ('User', 'invoices.credit'), ('User', 'invoices.pay'), ('User', 'invoices.see'),
   ('User', 'items.add'), ('User', 'items.archive'), ('User', 'items.change'),
   ('User', 'items.parts'), ('User', 'items.see'), ('User', 'items.stock'),
   ('User', 'money.books'), ('User', 'money.cost'), ('User', 'money.credit'),
   ('User', 'money.price'), ('User', 'orders.add'), ('User', 'orders.archive'),
   ('User', 'orders.cancel'), ('User', 'orders.change'), ('User', 'orders.see'),
   ('User', 'orders.ship'), ('User', 'pos.add'), ('User', 'pos.archive'),
   ('User', 'pos.cancel'), ('User', 'pos.change'), ('User', 'pos.receive'),
   ('User', 'pos.see'), ('User', 'receipts.archive'), ('User', 'receipts.see'),
   ('User', 'settings.see'), ('User', 'shipments.archive'), ('User', 'shipments.see'),
   ('User', 'tokens.make'), ('User', 'vendors.add'), ('User', 'vendors.archive'),
   ('User', 'vendors.change'), ('User', 'vendors.see'), ('User', 'work.add'),
   ('User', 'work.archive'), ('User', 'work.cancel'), ('User', 'work.finish'),
   ('User', 'work.issue'), ('User', 'work.see'), ('View only', 'accounts.see'),
   ('View only', 'bills.see'), ('View only', 'customers.see'), ('View only', 'entries.see'),
   ('View only', 'invoices.see'), ('View only', 'items.see'), ('View only', 'money.books'),
   ('View only', 'money.cost'), ('View only', 'money.credit'), ('View only', 'money.price'),
   ('View only', 'orders.see'), ('View only', 'pos.see'), ('View only', 'receipts.see'),
   ('View only', 'settings.see'), ('View only', 'shipments.see'), ('View only', 'tokens.make'),
   ('View only', 'vendors.see'), ('View only', 'work.see'), ('Sales', 'customers.add'),
   ('Sales', 'customers.archive'), ('Sales', 'customers.change'), ('Sales', 'customers.see'),
   ('Sales', 'invoices.add'), ('Sales', 'invoices.archive'), ('Sales', 'invoices.pay'),
   ('Sales', 'invoices.see'), ('Sales', 'items.see'), ('Sales', 'money.credit'),
   ('Sales', 'money.price'), ('Sales', 'orders.add'), ('Sales', 'orders.archive'),
   ('Sales', 'orders.cancel'), ('Sales', 'orders.change'), ('Sales', 'orders.see'),
   ('Sales', 'orders.ship'), ('Sales', 'shipments.archive'), ('Sales', 'shipments.see'),
   ('Purchasing', 'items.see'), ('Purchasing', 'money.cost'), ('Purchasing', 'pos.add'),
   ('Purchasing', 'pos.archive'), ('Purchasing', 'pos.cancel'), ('Purchasing', 'pos.change'),
   ('Purchasing', 'pos.receive'), ('Purchasing', 'pos.see'), ('Purchasing', 'receipts.see'),
   ('Purchasing', 'vendors.see'), ('Purchasing manager', 'bills.see'), ('Purchasing manager', 'items.add'),
   ('Purchasing manager', 'items.archive'), ('Purchasing manager', 'items.change'), ('Purchasing manager', 'items.see'),
   ('Purchasing manager', 'money.cost'), ('Purchasing manager', 'pos.add'), ('Purchasing manager', 'pos.archive'),
   ('Purchasing manager', 'pos.cancel'), ('Purchasing manager', 'pos.change'), ('Purchasing manager', 'pos.receive'),
   ('Purchasing manager', 'pos.see'), ('Purchasing manager', 'receipts.archive'), ('Purchasing manager', 'receipts.see'),
   ('Purchasing manager', 'vendors.add'), ('Purchasing manager', 'vendors.archive'), ('Purchasing manager', 'vendors.change'),
   ('Purchasing manager', 'vendors.see'), ('Warehouse', 'customers.see'), ('Warehouse', 'items.see'),
   ('Warehouse', 'items.stock'), ('Warehouse', 'orders.see'), ('Warehouse', 'orders.ship'),
   ('Warehouse', 'pos.receive'), ('Warehouse', 'pos.see'), ('Warehouse', 'receipts.see'),
   ('Warehouse', 'shipments.see'), ('Warehouse', 'vendors.see'), ('Warehouse', 'work.see'),
   ('Production', 'items.parts'), ('Production', 'items.see'), ('Production', 'items.stock'),
   ('Production', 'work.add'), ('Production', 'work.archive'), ('Production', 'work.cancel'),
   ('Production', 'work.finish'), ('Production', 'work.issue'), ('Production', 'work.see'),
   ('Accounting', 'accounts.add'), ('Accounting', 'accounts.archive'), ('Accounting', 'accounts.change'),
   ('Accounting', 'accounts.see'), ('Accounting', 'bills.add'), ('Accounting', 'bills.archive'),
   ('Accounting', 'bills.pay'), ('Accounting', 'bills.see'), ('Accounting', 'customers.see'),
   ('Accounting', 'entries.add'), ('Accounting', 'entries.archive'), ('Accounting', 'entries.reverse'),
   ('Accounting', 'entries.see'), ('Accounting', 'invoices.add'), ('Accounting', 'invoices.archive'),
   ('Accounting', 'invoices.credit'), ('Accounting', 'invoices.pay'), ('Accounting', 'invoices.see'),
   ('Accounting', 'items.see'), ('Accounting', 'money.books'), ('Accounting', 'money.cost'),
   ('Accounting', 'money.credit'), ('Accounting', 'money.price'), ('Accounting', 'orders.see'),
   ('Accounting', 'pos.see'), ('Accounting', 'receipts.see'), ('Accounting', 'settings.see'),
   ('Accounting', 'shipments.see'), ('Accounting', 'vendors.see')
  ) AS X (NAME, CODE) JOIN KLROLE R ON R.NAME = X.NAME;

-- Someone's roles before there were any of these. KLUSER's own ROLE isn't
-- used any more. Only for the main company: in others, nobody has one yet
INSERT INTO KLUSERRL (USERID, ROLEID)
  SELECT U.ID, R.ID FROM KLUSER U
    JOIN KLROLE R ON R.NAME = CASE U.ROLE WHEN 'A' THEN 'Administrator' WHEN 'U' THEN 'User' ELSE 'View only' END
   WHERE '&LIB' = '&MAIN';

-- Its one row says that Keel has had its first user, so nobody else can
-- become the administrator by being first
CREATE TABLE KLFIRST (
  ID        INTEGER     NOT NULL PRIMARY KEY CHECK (ID = 1),
  USERNAME  VARCHAR(30) NOT NULL,
  MADE      TIMESTAMP   NOT NULL DEFAULT CURRENT TIMESTAMP
);
INSERT INTO KLFIRST (ID, USERNAME)
  SELECT 1, USERNAME FROM KLUSER ORDER BY ID FETCH FIRST 1 ROW ONLY;
