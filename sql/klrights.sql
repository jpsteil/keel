-- Keel: every right there is, run at each build.  &LIB is the library.
-- 'money.' rights let someone see amounts.  Without one, the amounts are
-- left out of everything they see.  'admin' can't be given to a role: only
-- the administrator role has it.

MERGE INTO &LIB.KLRIGHT R USING (VALUES
 ('customers.see', 'Customers', 'See customers', 10),
 ('customers.add', 'Customers', 'Add customers', 20),
 ('customers.change', 'Customers', 'Change customers', 30),
 ('customers.archive', 'Customers', 'Archive customers', 40),
 ('vendors.see', 'Vendors', 'See vendors', 50),
 ('vendors.add', 'Vendors', 'Add vendors', 60),
 ('vendors.change', 'Vendors', 'Change vendors', 70),
 ('vendors.archive', 'Vendors', 'Archive vendors', 80),
 ('items.see', 'Items', 'See items', 90),
 ('items.add', 'Items', 'Add items', 100),
 ('items.change', 'Items', 'Change items', 110),
 ('items.archive', 'Items', 'Archive items', 120),
 ('items.stock', 'Items', 'Receive, count and adjust stock', 130),
 ('items.parts', 'Items', 'Change parts lists', 140),
 ('units.add', 'Units of measure', 'Add units of measure', 142),
 ('units.change', 'Units of measure', 'Change units of measure', 144),
 ('units.archive', 'Units of measure', 'Archive units of measure', 146),
 ('orders.see', 'Sales orders', 'See sales orders', 150),
 ('orders.add', 'Sales orders', 'Add sales orders', 160),
 ('orders.change', 'Sales orders', 'Change sales orders', 170),
 ('orders.archive', 'Sales orders', 'Archive sales orders', 180),
 ('orders.cancel', 'Sales orders', 'Cancel sales orders', 190),
 ('orders.release', 'Sales orders', 'Release orders from credit hold', 200),
 ('orders.ship', 'Sales orders', 'Ship sales orders', 210),
 ('shipments.see', 'Shipments', 'See shipments', 220),
 ('shipments.archive', 'Shipments', 'Archive shipments', 230),
 ('invoices.see', 'Invoices', 'See invoices', 240),
 ('invoices.add', 'Invoices', 'Invoice shipments', 250),
 ('invoices.pay', 'Invoices', 'Take payments', 260),
 ('invoices.credit', 'Invoices', 'Credit and void invoices', 270),
 ('invoices.archive', 'Invoices', 'Archive invoices', 280),
 ('pos.see', 'Purchase orders', 'See purchase orders', 290),
 ('pos.add', 'Purchase orders', 'Add purchase orders', 300),
 ('pos.change', 'Purchase orders', 'Change purchase orders', 310),
 ('pos.archive', 'Purchase orders', 'Archive purchase orders', 320),
 ('pos.cancel', 'Purchase orders', 'Cancel purchase orders', 330),
 ('pos.receive', 'Purchase orders', 'Receive purchase orders', 340),
 ('receipts.see', 'Receipts', 'See receipts', 350),
 ('receipts.archive', 'Receipts', 'Archive receipts', 360),
 ('bills.see', 'Bills', 'See bills', 370),
 ('bills.add', 'Bills', 'Enter bills', 380),
 ('bills.pay', 'Bills', 'Pay bills', 390),
 ('bills.archive', 'Bills', 'Archive bills', 400),
 ('work.see', 'Work orders', 'See work orders', 410),
 ('work.add', 'Work orders', 'Add work orders', 420),
 ('work.issue', 'Work orders', 'Issue parts', 430),
 ('work.finish', 'Work orders', 'Finish work orders', 440),
 ('work.cancel', 'Work orders', 'Cancel work orders', 450),
 ('work.archive', 'Work orders', 'Archive work orders', 460),
 ('accounts.see', 'Accounts', 'See accounts', 470),
 ('accounts.add', 'Accounts', 'Add accounts', 480),
 ('accounts.change', 'Accounts', 'Change accounts', 490),
 ('accounts.archive', 'Accounts', 'Archive accounts', 500),
 ('entries.see', 'Journal entries', 'See journal entries', 510),
 ('entries.add', 'Journal entries', 'Post journal entries', 520),
 ('entries.reverse', 'Journal entries', 'Reverse journal entries', 530),
 ('entries.archive', 'Journal entries', 'Archive journal entries', 540),
 ('settings.see', 'Company settings', 'See company settings', 550),
 ('settings.change', 'Company settings', 'Change company settings', 560),
 ('tokens.make', 'Programs', 'Make tokens for programs', 570),
 ('notes.write', 'Notes', 'Write notes', 575),
 ('money.price', 'Amounts', 'See prices and sales amounts', 580),
 ('money.cost', 'Amounts', 'See costs and purchase amounts', 590),
 ('money.credit', 'Amounts', 'See credit limits and who owes what', 600),
 ('money.books', 'Amounts', 'See amounts in the books', 610),
 ('admin', '', 'Administer users and roles', 620)
 ) AS N (CODE, AREA, NAME, SEQ) ON R.CODE = N.CODE
 WHEN MATCHED THEN UPDATE SET AREA = N.AREA, NAME = N.NAME, SEQ = N.SEQ
 WHEN NOT MATCHED THEN INSERT (CODE, AREA, NAME, SEQ) VALUES (N.CODE, N.AREA, N.NAME, N.SEQ);

MERGE INTO &LIB.KLRTNEED R USING (VALUES
 ('customers.add', 'customers.see'),
 ('customers.change', 'customers.see'),
 ('customers.archive', 'customers.see'),
 ('vendors.add', 'vendors.see'),
 ('vendors.change', 'vendors.see'),
 ('vendors.archive', 'vendors.see'),
 ('items.add', 'items.see'),
 ('items.change', 'items.see'),
 ('items.archive', 'items.see'),
 ('items.stock', 'items.see'),
 ('items.parts', 'items.see'),
 ('units.add', 'items.see'),
 ('units.change', 'items.see'),
 ('units.archive', 'items.see'),
 ('orders.add', 'orders.see'),
 ('orders.add', 'customers.see'),
 ('orders.add', 'items.see'),
 ('orders.add', 'money.price'),
 ('orders.change', 'orders.see'),
 ('orders.change', 'customers.see'),
 ('orders.change', 'items.see'),
 ('orders.change', 'money.price'),
 ('orders.archive', 'orders.see'),
 ('orders.cancel', 'orders.see'),
 ('orders.release', 'orders.see'),
 ('orders.ship', 'orders.see'),
 ('orders.ship', 'shipments.see'),
 ('shipments.archive', 'shipments.see'),
 ('invoices.add', 'invoices.see'),
 ('invoices.add', 'shipments.see'),
 ('invoices.pay', 'invoices.see'),
 ('invoices.pay', 'money.price'),
 ('invoices.credit', 'invoices.see'),
 ('invoices.credit', 'money.price'),
 ('invoices.archive', 'invoices.see'),
 ('pos.add', 'pos.see'),
 ('pos.add', 'vendors.see'),
 ('pos.add', 'items.see'),
 ('pos.add', 'money.cost'),
 ('pos.change', 'pos.see'),
 ('pos.change', 'vendors.see'),
 ('pos.change', 'items.see'),
 ('pos.change', 'money.cost'),
 ('pos.archive', 'pos.see'),
 ('pos.cancel', 'pos.see'),
 ('pos.receive', 'pos.see'),
 ('pos.receive', 'receipts.see'),
 ('receipts.archive', 'receipts.see'),
 ('bills.add', 'bills.see'),
 ('bills.add', 'receipts.see'),
 ('bills.add', 'money.cost'),
 ('bills.pay', 'bills.see'),
 ('bills.pay', 'money.cost'),
 ('bills.archive', 'bills.see'),
 ('work.add', 'work.see'),
 ('work.add', 'items.see'),
 ('work.issue', 'work.see'),
 ('work.finish', 'work.see'),
 ('work.cancel', 'work.see'),
 ('work.archive', 'work.see'),
 ('accounts.add', 'accounts.see'),
 ('accounts.change', 'accounts.see'),
 ('accounts.archive', 'accounts.see'),
 ('entries.add', 'entries.see'),
 ('entries.add', 'accounts.see'),
 ('entries.add', 'money.books'),
 ('entries.reverse', 'entries.see'),
 ('entries.reverse', 'money.books'),
 ('entries.archive', 'entries.see'),
 ('settings.change', 'settings.see'),
 ('settings.change', 'accounts.see')
 ) AS N (CODE, NEEDS) ON R.CODE = N.CODE AND R.NEEDS = N.NEEDS
 WHEN NOT MATCHED THEN INSERT (CODE, NEEDS) VALUES (N.CODE, N.NEEDS);

-- What each active user may do.  Every part of Keel asks this.  The main
-- company's administrators have every right in every company
CREATE OR REPLACE VIEW &LIB.KLMAY (USERID, CODE) AS
  SELECT DISTINCT U.ID, G.CODE
    FROM &LIB.KLUSER U
    JOIN &LIB.KLUSERRL X ON X.USERID = U.ID
    JOIN &LIB.KLROLE R ON R.ID = X.ROLEID AND R.ACTIVE = 'Y'
   CROSS JOIN &LIB.KLRIGHT G
   WHERE U.ACTIVE = 'Y' AND (R.ISADMIN = 'Y'
      OR (G.CODE <> 'admin' AND EXISTS (
            SELECT 1 FROM &LIB.KLROLERT T WHERE T.ROLEID = R.ID AND T.CODE = G.CODE)))
  UNION
  SELECT U.ID, G.CODE
    FROM &MAIN.KLUSER U
    JOIN &MAIN.KLUSERRL X ON X.USERID = U.ID
    JOIN &MAIN.KLROLE R ON R.ID = X.ROLEID AND R.ACTIVE = 'Y' AND R.ISADMIN = 'Y'
   CROSS JOIN &LIB.KLRIGHT G
   WHERE U.ACTIVE = 'Y';
