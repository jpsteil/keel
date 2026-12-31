**free
// Keel: what service program KLBILLS offers: bills from vendors, one for
// each receipt, and paying them.  Copy KLCOMM_H first.

dcl-ds bill_t qualified template;
  id       int(10);
  vendid   int(10);
  vendname varchar(40);
  rcptid   int(10);
  poid     int(10);
  vendref  varchar(20);       // the number on the vendor's bill
  billdate date(*iso);
  duedate  date(*iso);
  goods    packed(13: 2);
  freight  packed(9: 2);      // and anything else they charge
  total    packed(13: 2);
  paid     packed(13: 2);
  entryid  int(10);           // its journal entry
  postedby varchar(30);
  posted   timestamp(6);
end-ds;

dcl-pr bill_get likeds(result_t);
  id   int(10) value;
  bill likeds(bill_t);
end-pr;

// Enter the bill for a receipt.  Fields used: rcptid, vendref, billdate,
// goods and freight.  It is due after the vendor's days to pay
dcl-pr bill_post likeds(result_t);
  bill likeds(bill_t);
end-pr;

// Pay some or all of what is still owed
dcl-pr bill_pay likeds(result_t);
  id      int(10) value;
  paydate date(*iso) value;
  amount  packed(13: 2) value;
  ref     varchar(20) const;
end-pr;

// Newest first.  Unpaid leaves out those paid in full
dcl-pr bill_listOpen likeds(result_t);
  search varchar(40) const;
  unpaid ind value;
  archived ind value options(*nopass);
end-pr;

dcl-pr bill_listNext ind;
  bill likeds(bill_t);
end-pr;

dcl-pr bill_listClose end-pr;

// What we still owe each vendor today, by how late it is.  Those we owe
// nothing are left out
dcl-ds due_t qualified template;
  vendid   int(10);
  vendname varchar(40);
  notdue   packed(15: 2);
  to30     packed(15: 2);     // 1 to 30 days late
  to60     packed(15: 2);     // 31 to 60
  over60   packed(15: 2);
  total    packed(15: 2);
end-ds;

dcl-pr bill_agedOpen likeds(result_t) end-pr;

dcl-pr bill_agedNext ind;
  aged likeds(due_t);
end-pr;

dcl-pr bill_agedClose end-pr;
