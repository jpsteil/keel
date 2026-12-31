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
  credited packed(13: 2);     // what is owed is total - paid - credited
  entryid  int(10);           // its journal entry, or 0
  postedby varchar(30);
  posted   timestamp(6);
end-ds;

dcl-pr inv_get likeds(result_t);
  id  int(10) value;
  inv likeds(inv_t);
end-pr;

// Invoice a shipment.  When it is due is a company setting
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

dcl-ds credit_t qualified template;
  id       int(10);
  invid    int(10);
  kind     char(1);           // V=void the whole invoice, C=part of it
  creddate date(*iso);
  reason   varchar(40);
  goods    packed(13: 2);
  freight  packed(9: 2);
  tax      packed(13: 2);     // worked out for you
  total    packed(13: 2);
  refund   packed(13: 2);     // paid back, as it had been paid already
  restock  char(1);           // Y=the goods came back into stock
  entryid  int(10);
  postedby varchar(30);
  posted   timestamp(6);
end-ds;

// A credit note.  Fields used: invid, kind, creddate, reason, restock, and
// for kind C goods and freight.  Only kind V can put goods back in stock
dcl-pr inv_credit likeds(result_t);
  credit likeds(credit_t);
end-pr;

// An invoice's credit notes
dcl-pr inv_credits likeds(result_t);
  invid   int(10) value;
  credits likeds(credit_t) dim(20);
  count   int(10);
end-pr;

// Newest first.  Unpaid leaves out those paid in full
dcl-pr inv_listOpen likeds(result_t);
  search varchar(40) const;
  unpaid ind value;
  archived ind value options(*nopass);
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
