**free
// Keel: what service program KLORDRS offers: sales orders and their
// shipments.  Copy KLCOMM_H first.

dcl-c ORDER_MAXLINES 40;

dcl-ds order_t qualified template;
  id        int(10);
  custid    int(10);
  custname  varchar(40);      // filled in for you
  orderdate date(*iso);
  ponumber  varchar(20);      // the customer's own order number
  status    char(1);          // O=open, H=on hold for credit,
                              // S=shipped, X=cancelled
  taxrate   packed(5: 3);     // the customer's when it was last saved
  total     packed(13: 2);    // goods only
  changedby varchar(30);
  changed   timestamp(6);
end-ds;

dcl-ds ordline_t qualified template;
  itemid  int(10);
  sku     varchar(20);
  name    varchar(40);        // filled in for you
  qty     packed(13: 3);
  price   packed(11: 2);
  shipped packed(13: 3);
  unit    varchar(6);         // qty, price and shipped are in this
  num     packed(31: 14);     // qty * num / den is in the item's own
  den     packed(31: 14);     // unit. both are filled in for you
end-ds;

dcl-ds ship_t qualified template;
  id        int(10);
  orderid   int(10);
  custname  varchar(40);
  shipdate  date(*iso);
  carrier   varchar(20);
  tracking  varchar(30);
  freight   packed(9: 2);     // to charge the customer
  invoiceid int(10);          // its invoice, or 0
  shippedby varchar(30);
  shipped   timestamp(6);
end-ds;

dcl-pr order_get likeds(result_t);
  id    int(10) value;
  order likeds(order_t);
  lines likeds(ordline_t) dim(40);
  count int(10);
end-pr;

// Fill in the names, and check without saving
dcl-pr order_check likeds(result_t);
  order likeds(order_t);
  lines likeds(ordline_t) dim(40);
  count int(10) value;
end-pr;

// Id 0 adds one.  Otherwise changed must be as it was read, and nothing
// may have shipped.  Lines need sku, qty and price, and a unit if
// it isn't the item's own.  A line at fault
// comes back as field 'line' and its number.  Over the customer's credit
// limit, the order is saved on hold
dcl-pr order_save likeds(result_t);
  order likeds(order_t);
  lines likeds(ordline_t) dim(40);
  count int(10) value;
end-pr;

// Cancel what hasn't shipped
dcl-pr order_cancel likeds(result_t);
  id int(10) value;
end-pr;

// Take an order off hold
dcl-pr order_release likeds(result_t);
  id int(10) value;
end-pr;

// Newest first.  Status blank means all
dcl-pr order_listOpen likeds(result_t);
  search varchar(40) const;
  status char(1) value;
  archived ind value options(*nopass);
end-pr;

dcl-pr order_listNext ind;
  order likeds(order_t);
end-pr;

dcl-pr order_listClose end-pr;

// Ship some or all of an order.  Fields used: orderid, shipdate,
// carrier, tracking and freight.  Qtys go with the order's lines
dcl-pr ship_post likeds(result_t);
  ship likeds(ship_t);
  qtys packed(13: 3) dim(40);
end-pr;

// The lines' qty is what this shipment had
dcl-pr ship_get likeds(result_t);
  id    int(10) value;
  ship  likeds(ship_t);
  lines likeds(ordline_t) dim(40);
  count int(10);
end-pr;

// Newest first.  ToInvoice leaves out those already invoiced
dcl-pr ship_listOpen likeds(result_t);
  toInvoice ind value;
  archived ind value options(*nopass);
end-pr;

dcl-pr ship_listNext ind;
  ship likeds(ship_t);
end-pr;

dcl-pr ship_listClose end-pr;
