**free
// Keel: what service program KLUNITS offers: units of measure, and how
// they convert for an item.  Copy KLCOMM_H first.

dcl-c ITUN_MAXLINES 20;

dcl-ds unit_t qualified template;
  id        int(10);
  code      varchar(6);
  name      varchar(30);
  kind      char(1);          // C=count, W=weight, L=length, A=area,
                              // V=volume, T=time, P=pack
  factor    packed(17: 10);   // how many of the smallest of its kind.
                              // 0 for a pack
  active    char(1);
  changedby varchar(30);
  changed   timestamp(6);
end-ds;

// An item's own conversion: unitqty of unit is stockqty of the unit the
// item is kept in
dcl-ds itun_t qualified template;
  unit     varchar(6);
  name     varchar(30);       // filled in for you
  unitqty  packed(13: 4);
  stockqty packed(13: 4);
end-ds;

// A unit the item can be counted in.  num / den of the item's own unit
dcl-ds use_t qualified template;
  unit varchar(6);
  name varchar(30);
  num  packed(31: 14);
  den  packed(31: 14);
  how  char(1);               // S=the item's own unit, O=own conversion,
                              // K=by its kind
end-ds;

dcl-pr unit_get likeds(result_t);
  id   int(10) value;
  unit likeds(unit_t);
end-pr;

// Is it on the list, and active?  Code comes back in capitals
dcl-pr unit_check likeds(result_t);
  code varchar(6);
end-pr;

// Id 0 adds one.  Otherwise changed must be as it was read.  The code and
// kind stay as they are once an item uses it
dcl-pr unit_save likeds(result_t);
  unit likeds(unit_t);
end-pr;

// By kind and size.  Kind blank is all
dcl-pr unit_listOpen likeds(result_t);
  search   varchar(40) const;
  kind     char(1) value;
  archived ind value options(*nopass);
end-pr;

dcl-pr unit_listNext ind;
  unit likeds(unit_t);
end-pr;

dcl-pr unit_listClose end-pr;

// How a unit converts for an item.  Blank is the item's own unit.  Unit
// comes back in capitals
dcl-pr unit_factor likeds(result_t);
  itemid int(10) value;
  unit   varchar(6);
  num    packed(31: 14);
  den    packed(31: 14);
end-pr;

// Answer is amount * num / den, with this many decimals.  Turn num and den
// around to go from the item's own unit to another
dcl-pr unit_convert likeds(result_t);
  amount packed(19: 6) value;
  num    packed(31: 14) value;
  den    packed(31: 14) value;
  places int(10) value;
  answer packed(19: 6);
end-pr;

dcl-pr itun_get likeds(result_t);
  itemid int(10) value;
  lines  likeds(itun_t) dim(20);
  count  int(10);
end-pr;

// Replaces them all.  One at fault comes back as field 'line' and its
// number.  What is on orders already keeps the conversion it had
dcl-pr itun_save likeds(result_t);
  itemid int(10) value;
  lines  likeds(itun_t) dim(20);
  count  int(10) value;
end-pr;

// Every unit the item can be counted in, its own first
dcl-pr itun_listOpen likeds(result_t);
  itemid int(10) value;
end-pr;

dcl-pr itun_listNext ind;
  one likeds(use_t);
end-pr;

dcl-pr itun_listClose end-pr;
