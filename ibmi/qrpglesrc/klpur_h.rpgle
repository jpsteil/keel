**free
// Keel: what service program KLPURS offers: purchase orders and their
// receipts.  Copy KLCOMM_H first.

dcl-c PO_MAXLINES 40;

dcl-ds po_t qualified template;
  id        int(10);
  vendid    int(10);
  vendname  varchar(40);      // filled in for you
  orderdate date(*iso);
  vendref   varchar(20);      // the vendor's own order number
  status    char(1);          // O=open, R=received, X=cancelled
  total     packed(13: 2);
  changedby varchar(30);
  changed   timestamp(6);
end-ds;

dcl-ds poline_t qualified template;
  itemid  int(10);
  sku     varchar(20);
  name    varchar(40);        // filled in for you
  qty     packed(13: 3);
  cost    packed(11: 4);
  received packed(13: 3);
  unit    varchar(6);         // qty, cost and received are in this
  num     packed(31: 14);     // qty * num / den is in the item's own
  den     packed(31: 14);     // unit. both are filled in for you
end-ds;

dcl-ds rcpt_t qualified template;
  id         int(10);
  poid       int(10);
  vendname   varchar(40);
  rcptdate   date(*iso);
  slip       varchar(20);     // the packing slip
  goods      packed(13: 2);   // worked out for you, at the order's costs
  billid     int(10);         // its bill, or 0
  receivedby varchar(30);
  received   timestamp(6);
end-ds;

dcl-pr po_get likeds(result_t);
  id    int(10) value;
  po    likeds(po_t);
  lines likeds(poline_t) dim(40);
  count int(10);
end-pr;

// Fill in the names, and check without saving
dcl-pr po_check likeds(result_t);
  po    likeds(po_t);
  lines likeds(poline_t) dim(40);
  count int(10) value;
end-pr;

// Id 0 adds one.  Otherwise changed must be as it was read, and nothing
// may have been received.  Lines need sku, qty and cost, and a unit if
// it isn't the item's own.  A line at fault
// comes back as field 'line' and its number
dcl-pr po_save likeds(result_t);
  po    likeds(po_t);
  lines likeds(poline_t) dim(40);
  count int(10) value;
end-pr;

// Cancel what hasn't been received
dcl-pr po_cancel likeds(result_t);
  id int(10) value;
end-pr;

// Newest first.  Status blank means all
dcl-pr po_listOpen likeds(result_t);
  search varchar(40) const;
  status char(1) value;
  archived ind value options(*nopass);
end-pr;

dcl-pr po_listNext ind;
  po    likeds(po_t);
end-pr;

dcl-pr po_listClose end-pr;

// Receive some or all of an order.  Fields used: poid, rcptdate and
// slip.  Qtys go with the order's lines
dcl-pr rcpt_post likeds(result_t);
  rcpt likeds(rcpt_t);
  qtys packed(13: 3) dim(40);
end-pr;

// The lines' qty is what this receipt had
dcl-pr rcpt_get likeds(result_t);
  id    int(10) value;
  rcpt  likeds(rcpt_t);
  lines likeds(poline_t) dim(40);
  count int(10);
end-pr;

// Newest first.  ToBill leaves out those already billed
dcl-pr rcpt_listOpen likeds(result_t);
  toBill ind value;
  archived ind value options(*nopass);
end-pr;

dcl-pr rcpt_listNext ind;
  rcpt likeds(rcpt_t);
end-pr;

dcl-pr rcpt_listClose end-pr;
