**free
// Keel: what service program KLINVS offers: invoices and payments.
// Copy KLCOMM_H first.  An invoice's lines are its shipment's: use
// ship_get.

dcl-ds inv_t qualified template;
  id       int(10);
  custid   int(10);
  custname varchar(40);
  shipid   int(10);
  orderid  int(10);
  invdate  date(*iso);
  duedate  date(*iso);
  goods    packed(13: 2);
  freight  packed(9: 2);
  tax      packed(13: 2);
  total    packed(13: 2);
  paid     packed(13: 2);
  entryid  int(10);           // its journal entry, or 0
  postedby varchar(30);
  posted   timestamp(6);
end-ds;

dcl-pr inv_get likeds(result_t);
  id  int(10) value;
  inv likeds(inv_t);
end-pr;

// Invoice a shipment.  It is due 30 days later
dcl-pr inv_post likeds(result_t);
  shipid  int(10) value;
  invdate date(*iso) value;
  newId   int(10);
end-pr;

// Take a payment, up to what is still owed
dcl-pr inv_pay likeds(result_t);
  id      int(10) value;
  paydate date(*iso) value;
  amount  packed(13: 2) value;
  ref     varchar(20) const;
end-pr;

// Newest first.  Unpaid leaves out those paid in full
dcl-pr inv_listOpen likeds(result_t);
  search varchar(40) const;
  unpaid ind value;
end-pr;

dcl-pr inv_listNext ind;
  inv likeds(inv_t);
end-pr;

dcl-pr inv_listClose end-pr;

// What each customer still owes today, by how late it is.  Those who owe
// nothing are left out
dcl-ds aged_t qualified template;
  custid   int(10);
  custname varchar(40);
  notdue   packed(15: 2);
  to30     packed(15: 2);     // 1 to 30 days late
  to60     packed(15: 2);     // 31 to 60
  over60   packed(15: 2);
  total    packed(15: 2);
end-ds;

dcl-pr inv_agedOpen likeds(result_t) end-pr;

dcl-pr inv_agedNext ind;
  aged likeds(aged_t);
end-pr;

dcl-pr inv_agedClose end-pr;
