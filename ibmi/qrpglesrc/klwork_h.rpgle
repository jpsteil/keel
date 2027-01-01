**free
// Keel: what service program KLWORKS offers: parts lists and work
// orders.  Copy KLCOMM_H first.

dcl-c WORK_MAXPARTS 40;

dcl-ds part_t qualified template;
  itemid int(10);
  sku    varchar(20);
  name   varchar(40);         // filled in for you
  qty    packed(11: 4);       // for one, on a parts list
  need   packed(13: 3);       // for all of them, on a work order
  onhand packed(13: 3);
  unit   varchar(6);          // qty is in this
  kept   varchar(6);          // the part's own unit: need and onhand are
                              // in this
end-ds;

dcl-ds work_t qualified template;
  id        int(10);
  itemid    int(10);
  sku       varchar(20);
  name      varchar(40);      // filled in for you
  qty       packed(13: 3);
  duedate   date(*iso);
  status    char(1);          // O=open, I=parts issued, D=done,
                              // X=cancelled
  doneqty   packed(13: 3);
  cost      packed(13: 2);    // of the parts issued
  changedby varchar(30);
  changed   timestamp(6);
  unit      varchar(6);       // the item's own, once it is saved
end-ds;

// What one of an item is made of
dcl-pr bom_get likeds(result_t);
  itemid int(10) value;
  parts  likeds(part_t) dim(40);
  count  int(10);
end-pr;

// Replaces the whole list.  Parts need sku and qty,
// and a unit if it isn't the part's own.  A part at fault
// comes back as field 'line' and its number
dcl-pr bom_save likeds(result_t);
  itemid int(10) value;
  parts  likeds(part_t) dim(40);
  count  int(10) value;
end-pr;

dcl-pr work_get likeds(result_t);
  id    int(10) value;
  work  likeds(work_t);
  parts likeds(part_t) dim(40);
  count int(10);
end-pr;

// Fields used: sku, qty, duedate, and unit if qty isn't in the item's own.
// Copies the parts list as it is now
dcl-pr work_add likeds(result_t);
  work likeds(work_t);
end-pr;

// Take all the parts out of stock, or none if any is short
dcl-pr work_issue likeds(result_t);
  id      int(10) value;
  movedate date(*iso) value;
end-pr;

// Put what was made into stock, at the cost of all the parts issued
dcl-pr work_finish likeds(result_t);
  id       int(10) value;
  qty      packed(13: 3) value;
  movedate date(*iso) value;
end-pr;

// Only before its parts are issued
dcl-pr work_cancel likeds(result_t);
  id int(10) value;
end-pr;

// Newest first.  Unfinished leaves out done and cancelled ones
dcl-pr work_listOpen likeds(result_t);
  unfinished ind value;
  archived ind value options(*nopass);
end-pr;

dcl-pr work_listNext ind;
  work likeds(work_t);
end-pr;

dcl-pr work_listClose end-pr;
