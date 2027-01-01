-- Keel: every unit that an item can be counted in, made again at each build.
-- QTY of UNIT is QTY * NUM / DEN of the unit the item is kept in.  HOW is
-- S=that unit itself, O=the item's own conversion, K=a unit of the same kind
-- as the item's, or of the same kind as one it has its own conversion for.
-- KLUNITS sees to it that there is only one way to get to each.

CREATE OR REPLACE VIEW &LIB.KLITEMUN (ITEMID, UNIT, NAME, NUM, DEN, HOW) AS
  SELECT I.ID, I.UNIT, COALESCE(U.NAME, I.UNIT), DEC(1, 31, 14), DEC(1, 31, 14), 'S'
    FROM &LIB.KLITEM I LEFT JOIN &LIB.KLUNIT U ON U.CODE = I.UNIT
  UNION ALL
  SELECT X.ITEMID, X.UNIT, U.NAME, DEC(X.STOCKQTY, 31, 14), DEC(X.UNITQTY, 31, 14), 'O'
    FROM &LIB.KLITUNIT X JOIN &LIB.KLUNIT U ON U.CODE = X.UNIT
   WHERE X.ACTIVE = 'Y'
  UNION ALL
  SELECT I.ID, V.CODE, V.NAME, DEC(V.FACTOR, 31, 14), DEC(S.FACTOR, 31, 14), 'K'
    FROM &LIB.KLITEM I
    JOIN &LIB.KLUNIT S ON S.CODE = I.UNIT AND S.KIND <> 'P'
    JOIN &LIB.KLUNIT V ON V.KIND = S.KIND AND V.CODE <> S.CODE AND V.ACTIVE = 'Y'
  UNION ALL
  SELECT X.ITEMID, V.CODE, V.NAME, DEC(V.FACTOR * X.STOCKQTY, 31, 14), DEC(U.FACTOR * X.UNITQTY, 31, 14), 'K'
    FROM &LIB.KLITUNIT X
    JOIN &LIB.KLUNIT U ON U.CODE = X.UNIT AND U.KIND <> 'P'
    JOIN &LIB.KLUNIT V ON V.KIND = U.KIND AND V.CODE <> U.CODE AND V.ACTIVE = 'Y'
   WHERE X.ACTIVE = 'Y';
