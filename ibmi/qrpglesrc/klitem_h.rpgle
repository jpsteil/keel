**free
// Keel: what service program KLITEMS offers: items and their stock.
// Copy KLCOMM_H first.

dcl-ds item_t qualified template;
  id        int(10);
  sku       varchar(20);
  name      varchar(40);
  unit      varchar(6);       // stock, price and cost are in this
  type      char(1);          // B=bought, M=made here
  price     packed(11: 2);
  reorder   packed(13: 3);    // low when stock is at or under this
  active    char(1);
  onhand    packed(13: 3);    // these three only change through movements
  value     packed(13: 2);
  cost      packed(13: 4);    // value / onhand
  changedby varchar(30);
  changed   timestamp(6);
  sellunit  varchar(6);       // what it is usually sold and bought in.
  buyunit   varchar(6);       // blank is unit, which it is kept in
end-ds;

dcl-ds move_t qualified template;
  id       int(10);
  itemid   int(10);
  movedate date(*iso);
  kind     char(1);           // R=received, S=shipped, A=adjusted,
                              // I=issued to a work order, P=produced
  qty      packed(13: 3);     // below 0 is out
  value    packed(13: 2);
  ref      varchar(20);
  entryid  int(10);           // its journal entry, or 0
  movedby  varchar(30);
  moved    timestamp(6);
end-ds;

dcl-pr item_get likeds(result_t);
  id   int(10) value;
  item likeds(item_t);
end-pr;

dcl-pr item_find likeds(result_t);
  sku  varchar(20) const;
  item likeds(item_t);
end-pr;

// Id 0 adds one.  Otherwise changed must be as it was read
dcl-pr item_save likeds(result_t);
  item likeds(item_t);
end-pr;

// Only: blank=all, L=low on stock
dcl-pr item_listOpen likeds(result_t);
  search varchar(40) const;
  only   char(1) value;
  archived ind value options(*nopass);
end-pr;

dcl-pr item_listNext ind;
  item likeds(item_t);
end-pr;

dcl-pr item_listClose end-pr;

// Receive bought goods (kind R), or adjust stock up or down (kind A).
// A unit cost of 0 when adjusting up means the average cost, and also when
// receiving, for someone who can't see costs.  Qty and unit cost are in
// unit, which is the item's own if left out or blank
dcl-pr item_stock likeds(result_t);
  id       int(10) value;
  kind     char(1) value;
  qty      packed(13: 3) value;
  unitcost packed(13: 4) value;
  movedate date(*iso) value;
  ref      varchar(20) const;
  unit     varchar(6) const options(*nopass);
end-pr;

// Move stock and post its value, as part of a larger change: the caller
// commits it, or rolls back if anything went wrong.  Going out, value is
// worked out and comes back below 0
dcl-pr item_move likeds(result_t);
  id       int(10) value;
  kind     char(1) value;
  qty      packed(13: 3) value;
  value    packed(13: 2);
  movedate date(*iso) value;
  ref      varchar(20) const;
  contra   int(10) value;     // the account on the other side
end-pr;

// An item's movements, newest first
dcl-pr item_moveOpen likeds(result_t);
  id int(10) value;
end-pr;

dcl-pr item_moveNext ind;
  move likeds(move_t);
end-pr;

dcl-pr item_moveClose end-pr;
