-- Keel: units of measure, and how they convert.
-- A unit's FACTOR says how many of the smallest unit of its KIND it is, such
-- as 12 for a dozen. Units of one kind convert by themselves. KIND is
-- C=count, W=weight, L=length, A=area, V=volume, T=time, P=pack. How much is
-- in a pack depends on the item, so it has no factor: see KLITUNIT.

CREATE TABLE KLUNIT (
  ID        INTEGER GENERATED ALWAYS AS IDENTITY (START WITH 1 INCREMENT BY 1 NO CACHE) PRIMARY KEY,
  CODE      VARCHAR(6)     NOT NULL UNIQUE,
  NAME      VARCHAR(30)    NOT NULL,
  KIND      CHAR(1)        NOT NULL CHECK (KIND IN ('C', 'W', 'L', 'A', 'V', 'T', 'P')),
  FACTOR    DECIMAL(17,10) NOT NULL DEFAULT 0,
  ACTIVE    CHAR(1)        NOT NULL DEFAULT 'Y' CHECK (ACTIVE IN ('Y', 'N')),
  CHANGEDBY VARCHAR(30)    NOT NULL DEFAULT '',
  CHANGED   TIMESTAMP      NOT NULL GENERATED ALWAYS FOR EACH ROW ON UPDATE AS ROW CHANGE TIMESTAMP,
  CHECK ((KIND = 'P' AND FACTOR = 0) OR (KIND <> 'P' AND FACTOR > 0))
);

-- Count is in each, weight in grams, length in millimeters, area in square
-- centimeters, volume in milliliters and time in minutes
INSERT INTO KLUNIT (CODE, NAME, KIND, FACTOR, CHANGEDBY) VALUES
 ('EA', 'Each', 'C', 1, 'setup'),
 ('PR', 'Pair', 'C', 2, 'setup'),
 ('DOZ', 'Dozen', 'C', 12, 'setup'),
 ('GRS', 'Gross', 'C', 144, 'setup'),
 ('G', 'Gram', 'W', 1, 'setup'),
 ('KG', 'Kilogram', 'W', 1000, 'setup'),
 ('OZ', 'Ounce', 'W', 28.349523125, 'setup'),
 ('LB', 'Pound', 'W', 453.59237, 'setup'),
 ('TON', 'Short ton', 'W', 907184.74, 'setup'),
 ('MM', 'Millimeter', 'L', 1, 'setup'),
 ('CM', 'Centimeter', 'L', 10, 'setup'),
 ('M', 'Meter', 'L', 1000, 'setup'),
 ('IN', 'Inch', 'L', 25.4, 'setup'),
 ('FT', 'Foot', 'L', 304.8, 'setup'),
 ('YD', 'Yard', 'L', 914.4, 'setup'),
 ('SQIN', 'Square inch', 'A', 6.4516, 'setup'),
 ('SQFT', 'Square foot', 'A', 929.0304, 'setup'),
 ('SQYD', 'Square yard', 'A', 8361.2736, 'setup'),
 ('SQM', 'Square meter', 'A', 10000, 'setup'),
 ('ML', 'Milliliter', 'V', 1, 'setup'),
 ('L', 'Liter', 'V', 1000, 'setup'),
 ('FLOZ', 'Fluid ounce', 'V', 29.5735295625, 'setup'),
 ('PT', 'Pint', 'V', 473.176473, 'setup'),
 ('QT', 'Quart', 'V', 946.352946, 'setup'),
 ('GAL', 'Gallon', 'V', 3785.411784, 'setup'),
 ('MIN', 'Minute', 'T', 1, 'setup'),
 ('HR', 'Hour', 'T', 60, 'setup'),
 ('BOX', 'Box', 'P', 0, 'setup'),
 ('CASE', 'Case', 'P', 0, 'setup'),
 ('BAG', 'Bag', 'P', 0, 'setup'),
 ('PACK', 'Pack', 'P', 0, 'setup'),
 ('ROLL', 'Roll', 'P', 0, 'setup'),
 ('PAL', 'Pallet', 'P', 0, 'setup');

-- Units that items had before there was a list
INSERT INTO KLUNIT (CODE, NAME, KIND, FACTOR, CHANGEDBY)
  SELECT DISTINCT UNIT, UNIT, 'P', 0, 'setup' FROM KLITEM
   WHERE UNIT <> '' AND UNIT NOT IN (SELECT CODE FROM KLUNIT);

-- An item's own conversions: UNITQTY of UNIT is STOCKQTY of the unit the item
-- is kept in. Two whole numbers, so that 12 to a box is exact either way
CREATE TABLE KLITUNIT (
  ITEMID    INTEGER       NOT NULL REFERENCES KLITEM (ID) ON DELETE RESTRICT,
  UNIT      VARCHAR(6)    NOT NULL REFERENCES KLUNIT (CODE) ON DELETE RESTRICT,
  UNITQTY   DECIMAL(13,4) NOT NULL CHECK (UNITQTY > 0),
  STOCKQTY  DECIMAL(13,4) NOT NULL CHECK (STOCKQTY > 0),
  ACTIVE    CHAR(1)       NOT NULL DEFAULT 'Y' CHECK (ACTIVE IN ('Y', 'N')),
  PRIMARY KEY (ITEMID, UNIT)
);

-- What it is usually sold and bought in. Blank is the unit it is kept in
ALTER TABLE KLITEM
  ADD COLUMN SELLUNIT VARCHAR(6) NOT NULL DEFAULT ''
  ADD COLUMN BUYUNIT VARCHAR(6) NOT NULL DEFAULT '';

-- A line keeps the conversion it was saved with: QTY * NUM / DEN is in the
-- item's own unit. QTY, PRICE and what is done are in the line's unit
ALTER TABLE KLORDLN
  ADD COLUMN UNIT VARCHAR(6) NOT NULL DEFAULT ''
  ADD COLUMN NUM DECIMAL(31,14) NOT NULL DEFAULT 1
  ADD COLUMN DEN DECIMAL(31,14) NOT NULL DEFAULT 1;
ALTER TABLE KLPOLN
  ADD COLUMN UNIT VARCHAR(6) NOT NULL DEFAULT ''
  ADD COLUMN NUM DECIMAL(31,14) NOT NULL DEFAULT 1
  ADD COLUMN DEN DECIMAL(31,14) NOT NULL DEFAULT 1;
ALTER TABLE KLBOM ADD COLUMN UNIT VARCHAR(6) NOT NULL DEFAULT '';
ALTER TABLE KLSHIPLN ADD COLUMN STOCKQTY DECIMAL(13,3) NOT NULL DEFAULT 0;
ALTER TABLE KLRCPTLN ADD COLUMN STOCKQTY DECIMAL(13,3) NOT NULL DEFAULT 0;

UPDATE KLORDLN L SET UNIT = (SELECT I.UNIT FROM KLITEM I WHERE I.ID = L.ITEMID);
UPDATE KLPOLN L SET UNIT = (SELECT I.UNIT FROM KLITEM I WHERE I.ID = L.ITEMID);
UPDATE KLBOM L SET UNIT = (SELECT I.UNIT FROM KLITEM I WHERE I.ID = L.PARTID);
UPDATE KLSHIPLN SET STOCKQTY = QTY;
UPDATE KLRCPTLN SET STOCKQTY = QTY;

-- The log says which item and unit a line was for
ALTER TABLE KLLOG ALTER COLUMN ABOUT SET DATA TYPE VARCHAR(30);

-- Roles that may add items may look after units too
INSERT INTO KLROLERT (ROLEID, CODE)
  SELECT T.ROLEID, X.CODE FROM KLROLERT T
   CROSS JOIN (VALUES ('units.add'), ('units.change'), ('units.archive')) AS X (CODE)
   WHERE T.CODE = 'items.add';

-- build.sh looks for this last one
CREATE INDEX KLITUNITX1 ON KLITUNIT (UNIT);
