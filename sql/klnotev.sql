-- Keel: views over the notes, made again at each build.

-- What each record is called, and so also whether it is there
CREATE OR REPLACE VIEW &LIB.KLTITLE (KIND, RECID, TITLE) AS
  SELECT 'customers', ID, NAME FROM &LIB.KLCUST
  UNION ALL SELECT 'vendors', ID, NAME FROM &LIB.KLVEND
  UNION ALL SELECT 'items', ID, SKU CONCAT ' - ' CONCAT NAME FROM &LIB.KLITEM
  UNION ALL SELECT 'accounts', ACCTNO, VARCHAR(ACCTNO) CONCAT ' - ' CONCAT NAME FROM &LIB.KLACCT
  UNION ALL SELECT 'entries', ID, 'Journal entry ' CONCAT VARCHAR(ID) CONCAT ' - ' CONCAT DESCR FROM &LIB.KLENTRY
  UNION ALL SELECT 'orders', O.ID, 'Sales order ' CONCAT VARCHAR(O.ID) CONCAT ' - ' CONCAT C.NAME
    FROM &LIB.KLORDER O JOIN &LIB.KLCUST C ON C.ID = O.CUSTID
  UNION ALL SELECT 'shipments', S.ID, 'Shipment ' CONCAT VARCHAR(S.ID) CONCAT ' - ' CONCAT C.NAME
    FROM &LIB.KLSHIP S JOIN &LIB.KLORDER O ON O.ID = S.ORDERID JOIN &LIB.KLCUST C ON C.ID = O.CUSTID
  UNION ALL SELECT 'invoices', V.ID, 'Invoice ' CONCAT VARCHAR(V.ID) CONCAT ' - ' CONCAT C.NAME
    FROM &LIB.KLINV V JOIN &LIB.KLCUST C ON C.ID = V.CUSTID
  UNION ALL SELECT 'pos', O.ID, 'Purchase order ' CONCAT VARCHAR(O.ID) CONCAT ' - ' CONCAT C.NAME
    FROM &LIB.KLPO O JOIN &LIB.KLVEND C ON C.ID = O.VENDID
  UNION ALL SELECT 'receipts', S.ID, 'Receipt ' CONCAT VARCHAR(S.ID) CONCAT ' - ' CONCAT C.NAME
    FROM &LIB.KLRCPT S JOIN &LIB.KLPO O ON O.ID = S.POID JOIN &LIB.KLVEND C ON C.ID = O.VENDID
  UNION ALL SELECT 'bills', B.ID, 'Bill ' CONCAT VARCHAR(B.ID) CONCAT ' - ' CONCAT C.NAME
    FROM &LIB.KLBILL B JOIN &LIB.KLVEND C ON C.ID = B.VENDID
  UNION ALL SELECT 'work', W.ID, 'Work order ' CONCAT VARCHAR(W.ID) CONCAT ' - ' CONCAT I.SKU
    FROM &LIB.KLWORK W JOIN &LIB.KLITEM I ON I.ID = W.ITEMID;

-- The fields whose changes are logged, each as a row.  KLNOTES reads them
-- before and after a record is saved.  NEEDS is the right to see one
CREATE OR REPLACE VIEW &LIB.KLFIELDS (KIND, RECID, SEQ, FIELD, VAL, NEEDS) AS
  SELECT 'customers', R.ID, X.SEQ, X.FIELD, X.VAL, X.NEEDS FROM &LIB.KLCUST R CROSS JOIN LATERAL (VALUES
    (1, 'name', CAST(R.NAME AS VARCHAR(60)), ''),
    (2, 'contact', CAST(R.CONTACT AS VARCHAR(60)), ''),
    (3, 'phone', CAST(R.PHONE AS VARCHAR(60)), ''),
    (4, 'email', CAST(R.EMAIL AS VARCHAR(60)), ''),
    (5, 'address', CAST(R.ADDRESS AS VARCHAR(60)), ''),
    (6, 'city', CAST(R.CITY AS VARCHAR(60)), ''),
    (7, 'region', CAST(R.REGION AS VARCHAR(60)), ''),
    (8, 'postcode', CAST(R.POSTCODE AS VARCHAR(60)), ''),
    (9, 'creditlim', CAST(VARCHAR(R.CREDITLIM) AS VARCHAR(60)), 'money.credit'),
    (10, 'taxrate', CAST(VARCHAR(R.TAXRATE) AS VARCHAR(60)), ''),
    (11, 'active', CAST(R.ACTIVE AS VARCHAR(60)), '')) AS X (SEQ, FIELD, VAL, NEEDS)
  UNION ALL
  SELECT 'vendors', R.ID, X.SEQ, X.FIELD, X.VAL, X.NEEDS FROM &LIB.KLVEND R CROSS JOIN LATERAL (VALUES
    (1, 'name', CAST(R.NAME AS VARCHAR(60)), ''),
    (2, 'contact', CAST(R.CONTACT AS VARCHAR(60)), ''),
    (3, 'phone', CAST(R.PHONE AS VARCHAR(60)), ''),
    (4, 'email', CAST(R.EMAIL AS VARCHAR(60)), ''),
    (5, 'address', CAST(R.ADDRESS AS VARCHAR(60)), ''),
    (6, 'city', CAST(R.CITY AS VARCHAR(60)), ''),
    (7, 'region', CAST(R.REGION AS VARCHAR(60)), ''),
    (8, 'postcode', CAST(R.POSTCODE AS VARCHAR(60)), ''),
    (9, 'terms', CAST(VARCHAR(R.TERMS) AS VARCHAR(60)), ''),
    (10, 'active', CAST(R.ACTIVE AS VARCHAR(60)), '')) AS X (SEQ, FIELD, VAL, NEEDS)
  UNION ALL
  SELECT 'items', R.ID, X.SEQ, X.FIELD, X.VAL, X.NEEDS FROM &LIB.KLITEM R CROSS JOIN LATERAL (VALUES
    (1, 'sku', CAST(R.SKU AS VARCHAR(60)), ''),
    (2, 'name', CAST(R.NAME AS VARCHAR(60)), ''),
    (3, 'unit', CAST(R.UNIT AS VARCHAR(60)), ''),
    (4, 'type', CAST(CASE R.ITEMTYPE WHEN 'B' THEN 'Bought' WHEN 'M' THEN 'Made here' END AS VARCHAR(60)), ''),
    (5, 'price', CAST(VARCHAR(R.PRICE) AS VARCHAR(60)), 'money.price'),
    (6, 'reorder', CAST(VARCHAR(R.REORDER) AS VARCHAR(60)), ''),
    (7, 'sellunit', CAST(R.SELLUNIT AS VARCHAR(60)), ''),
    (8, 'buyunit', CAST(R.BUYUNIT AS VARCHAR(60)), ''),
    (9, 'active', CAST(R.ACTIVE AS VARCHAR(60)), '')) AS X (SEQ, FIELD, VAL, NEEDS)
  UNION ALL
  SELECT 'accounts', R.ACCTNO, X.SEQ, X.FIELD, X.VAL, X.NEEDS FROM &LIB.KLACCT R CROSS JOIN LATERAL (VALUES
    (1, 'name', CAST(R.NAME AS VARCHAR(60)), ''),
    (2, 'type', CAST(CASE R.ACCTTYPE WHEN 'A' THEN 'Asset' WHEN 'L' THEN 'Liability' WHEN 'E' THEN 'Equity' WHEN 'I' THEN 'Income' WHEN 'X' THEN 'Expense' END AS VARCHAR(60)), ''),
    (3, 'active', CAST(R.ACTIVE AS VARCHAR(60)), '')) AS X (SEQ, FIELD, VAL, NEEDS)
  UNION ALL
  SELECT 'orders', R.ID, X.SEQ, X.FIELD, X.VAL, X.NEEDS FROM &LIB.KLORDER R CROSS JOIN LATERAL (VALUES
    (1, 'customer', CAST((SELECT C.NAME FROM &LIB.KLCUST C WHERE C.ID = R.CUSTID) AS VARCHAR(60)), ''),
    (2, 'date', CAST(CHAR(R.ORDERDATE, ISO) AS VARCHAR(60)), ''),
    (3, 'ref', CAST(R.PONUMBER AS VARCHAR(60)), ''),
    (4, 'status', CAST(CASE R.STATUS WHEN 'O' THEN 'Open' WHEN 'H' THEN 'On hold' WHEN 'S' THEN 'Shipped' WHEN 'X' THEN 'Cancelled' END AS VARCHAR(60)), '')) AS X (SEQ, FIELD, VAL, NEEDS)
  UNION ALL
  SELECT 'pos', R.ID, X.SEQ, X.FIELD, X.VAL, X.NEEDS FROM &LIB.KLPO R CROSS JOIN LATERAL (VALUES
    (1, 'vendor', CAST((SELECT C.NAME FROM &LIB.KLVEND C WHERE C.ID = R.VENDID) AS VARCHAR(60)), ''),
    (2, 'date', CAST(CHAR(R.ORDERDATE, ISO) AS VARCHAR(60)), ''),
    (3, 'ref', CAST(R.VENDREF AS VARCHAR(60)), ''),
    (4, 'status', CAST(CASE R.STATUS WHEN 'O' THEN 'Open' WHEN 'R' THEN 'Received' WHEN 'X' THEN 'Cancelled' END AS VARCHAR(60)), '')) AS X (SEQ, FIELD, VAL, NEEDS)
  UNION ALL
  SELECT 'work', R.ID, X.SEQ, X.FIELD, X.VAL, X.NEEDS FROM &LIB.KLWORK R CROSS JOIN LATERAL (VALUES
    (1, 'status', CAST(CASE R.STATUS WHEN 'O' THEN 'Open' WHEN 'I' THEN 'Parts issued' WHEN 'D' THEN 'Done' WHEN 'X' THEN 'Cancelled' END AS VARCHAR(60)), ''),
    (2, 'done', CAST(VARCHAR(R.DONEQTY) AS VARCHAR(60)), '')) AS X (SEQ, FIELD, VAL, NEEDS);

-- The log, with each field's name in English, and no needless zeros
CREATE OR REPLACE VIEW &LIB.KLLOGV (ID, KIND, RECID, FIELD, LABEL, ABOUT, WAS, NOW, NEEDS, WHOBY, LOGGED) AS
  SELECT ID, KIND, RECID, FIELD,
         CASE FIELD
           WHEN 'added' THEN 'Added' WHEN 'archived' THEN 'Archived' WHEN 'restored' THEN 'Brought back'
           WHEN 'parts' THEN 'Parts list changed' WHEN 'units' THEN 'Conversions changed'
           WHEN 'sellunit' THEN 'Sold in' WHEN 'buyunit' THEN 'Bought in'
           WHEN 'postcode' THEN 'Postal code' WHEN 'region' THEN 'State' WHEN 'creditlim' THEN 'Credit limit'
           WHEN 'taxrate' THEN 'Tax rate' WHEN 'terms' THEN 'Days to pay' WHEN 'sku' THEN 'Item code'
           WHEN 'reorder' THEN 'Reorder at' WHEN 'ref' THEN 'Their number' WHEN 'done' THEN 'Quantity made'
           WHEN 'qty' THEN 'Quantity' WHEN 'credit' THEN 'Credit note' WHEN 'credited' THEN 'Amount credited'
           WHEN 'amount' THEN 'Amount paid'
           ELSE UPPER(LEFT(FIELD, 1)) CONCAT SUBSTR(FIELD, 2) END,
         ABOUT,
         CASE WHEN OLDVAL = '' THEN ''
              WHEN FIELD IN ('qty', 'reorder', 'done', 'taxrate')
                THEN CASE WHEN OLDVAL LIKE '.%' THEN '0' ELSE '' END CONCAT CASE WHEN LOCATE('.', OLDVAL) = 0 THEN OLDVAL
                     ELSE TRIM(TRAILING '.' FROM TRIM(TRAILING '0' FROM OLDVAL)) END
              WHEN FIELD IN ('price', 'cost', 'creditlim', 'amount', 'credited') AND OLDVAL LIKE '.%' THEN '0' CONCAT OLDVAL
              ELSE OLDVAL END,
         CASE WHEN NEWVAL = '' THEN ''
              WHEN FIELD IN ('qty', 'reorder', 'done', 'taxrate')
                THEN CASE WHEN NEWVAL LIKE '.%' THEN '0' ELSE '' END CONCAT CASE WHEN LOCATE('.', NEWVAL) = 0 THEN NEWVAL
                     ELSE TRIM(TRAILING '.' FROM TRIM(TRAILING '0' FROM NEWVAL)) END
              WHEN FIELD IN ('price', 'cost', 'creditlim', 'amount', 'credited') AND NEWVAL LIKE '.%' THEN '0' CONCAT NEWVAL
              ELSE NEWVAL END,
         NEEDS, WHOBY, LOGGED
    FROM &LIB.KLLOG;

-- Both together.  SAYS is a change as one line of text
CREATE OR REPLACE VIEW &LIB.KLFEED (TYPE, ID, KIND, RECID, WHOBY, NAME, WROTE, BODY, TELLS, SAYS, LABEL, ABOUT, WAS, NOW, NEEDS) AS
  SELECT 'N', N.ID, N.KIND, N.RECID, N.WHOBY, COALESCE(U.NAME, N.WHOBY), N.WROTE, N.BODY,
         COALESCE((SELECT LISTAGG(P.NAME, ', ') WITHIN GROUP (ORDER BY P.NAME)
                     FROM &LIB.KLNOTETO T JOIN &LIB.KLUSER P ON P.ID = T.USERID WHERE T.NOTEID = N.ID), ''),
         '', '', '', '', '', ''
    FROM &LIB.KLNOTE N LEFT JOIN &LIB.KLUSER U ON U.ID = N.USERID
   WHERE N.ACTIVE = 'Y'
  UNION ALL
  SELECT 'C', L.ID, L.KIND, L.RECID, L.WHOBY, COALESCE(U.NAME, L.WHOBY), L.LOGGED, CAST('' AS VARCHAR(6000) CCSID 1208), '',
         CASE WHEN L.ABOUT = '' THEN L.LABEL ELSE L.ABOUT CONCAT ' ' CONCAT LOWER(L.LABEL) END CONCAT
         CASE WHEN L.FIELD IN ('added', 'archived', 'restored', 'parts', 'units') THEN ''
              WHEN L.FIELD IN ('shipment', 'receipt', 'invoice', 'bill', 'reversal', 'credit', 'credited', 'amount', 'payment')
                THEN CASE WHEN L.NOW = '' THEN '' ELSE ': ' CONCAT L.NOW END
              ELSE ': ' CONCAT CASE L.WAS WHEN '' THEN 'blank' ELSE L.WAS END CONCAT ' -> '
                        CONCAT CASE L.NOW WHEN '' THEN 'blank' ELSE L.NOW END END,
         L.LABEL, L.ABOUT, L.WAS, L.NOW, L.NEEDS
    FROM &LIB.KLLOGV L LEFT JOIN &LIB.KLUSER U ON U.USERNAME = L.WHOBY;

-- What people were told about, as long as they may still see the record
CREATE OR REPLACE VIEW &LIB.KLINBOX (USERID, ID, KIND, RECID, NAME, WROTE, BODY, SEEN) AS
  SELECT T.USERID, N.ID, N.KIND, N.RECID, COALESCE(U.NAME, N.WHOBY), N.WROTE, N.BODY,
         CASE WHEN T.SEEN IS NULL THEN 'N' ELSE 'Y' END
    FROM &LIB.KLNOTETO T JOIN &LIB.KLNOTE N ON N.ID = T.NOTEID AND N.ACTIVE = 'Y'
    LEFT JOIN &LIB.KLUSER U ON U.ID = N.USERID
   WHERE EXISTS (SELECT 1 FROM &LIB.KLMAY M WHERE M.USERID = T.USERID AND M.CODE = N.KIND CONCAT '.see');
