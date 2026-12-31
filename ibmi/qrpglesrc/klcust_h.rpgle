**free
// Keel: what service program KLCUSTS offers.  Copy this into any
// program that works with customers, after KLCOMM_H.  Someone must be
// signed on through KLUSERS first.

dcl-ds customer_t qualified template;
  id        int(10);
  name      varchar(40);
  contact   varchar(40);
  phone     varchar(20);
  email     varchar(60);
  address   varchar(40);
  city      varchar(30);
  region    varchar(20);
  postcode  varchar(12);
  creditlim packed(11: 2);
  taxrate   packed(5: 3);
  active    char(1);
  changed   timestamp(6);
  changedby varchar(30);      // the Keel user who last saved it
end-ds;

// Read one customer
dcl-pr cust_get likeds(result_t);
  id   int(10) value;
  cust likeds(customer_t);
end-pr;

// Check and save.  Id 0 adds one.  Otherwise changed must be as it was
// read, so that nobody's change is lost.  Gives back the saved customer
dcl-pr cust_save likeds(result_t);
  cust likeds(customer_t);
end-pr;

// Customers whose name contains the search, by name.
// Open, call next until it returns *off, then close
dcl-pr cust_listOpen likeds(result_t);
  search varchar(40) const;
  archived ind value options(*nopass);
end-pr;

dcl-pr cust_listNext ind;
  cust likeds(customer_t);
end-pr;

dcl-pr cust_listClose end-pr;

// cust_save for SQL callers: REST, web and MCP use it as procedure
// KLCUST_SAVE.  UserId is the Keel user the caller has signed on.
// Id and changed come back as saved
dcl-pr cust_sqlSave;
  userId    int(10) const;
  id        int(10);
  name      varchar(40) const;
  contact   varchar(40) const;
  phone     varchar(20) const;
  email     varchar(60) const;
  address   varchar(40) const;
  city      varchar(30) const;
  region    varchar(20) const;
  postcode  varchar(12) const;
  creditlim packed(11: 2) const;
  taxrate   packed(5: 3) const;
  active    char(1) const;
  changed   timestamp(6);
  ok        char(1);
  field     varchar(10);
  message   varchar(76);
end-pr;
