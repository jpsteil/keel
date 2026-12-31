**free
// Keel: what service program KLVENDS offers.  Copy this into any
// program that works with vendors, after KLCOMM_H.  Someone must be
// signed on through KLUSERS first.

dcl-ds vendor_t qualified template;
  id        int(10);
  name      varchar(40);
  contact   varchar(40);
  phone     varchar(20);
  email     varchar(60);
  address   varchar(40);
  city      varchar(30);
  region    varchar(20);
  postcode  varchar(12);
  terms     int(10);          // days to pay their bills
  active    char(1);
  changed   timestamp(6);
  changedby varchar(30);      // the Keel user who last saved it
end-ds;

// Read one vendor
dcl-pr vend_get likeds(result_t);
  id   int(10) value;
  vend likeds(vendor_t);
end-pr;

// Check and save.  Id 0 adds one.  Otherwise changed must be as it was
// read, so that nobody's change is lost.  Gives back the saved vendor
dcl-pr vend_save likeds(result_t);
  vend likeds(vendor_t);
end-pr;

// Vendors whose name contains the search, by name.
// Open, call next until it returns *off, then close
dcl-pr vend_listOpen likeds(result_t);
  search varchar(40) const;
  archived ind value options(*nopass);
end-pr;

dcl-pr vend_listNext ind;
  vend likeds(vendor_t);
end-pr;

dcl-pr vend_listClose end-pr;
