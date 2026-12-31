**free
// Keel: what service program KLSETS offers: company settings, and the
// accounts that Keel posts to by itself.  Copy KLCOMM_H first.

dcl-c MAX_SETACCTS 20;

dcl-ds settings_t qualified template;
  name      varchar(40);
  address   varchar(40);
  city      varchar(30);
  region    varchar(20);
  postcode  varchar(12);
  phone     varchar(20);
  email     varchar(60);
  taxno     varchar(20);
  invdays   int(10);          // how long customers have to pay
  taxrate   packed(5: 3);     // these three are for new ones
  creditlim packed(11: 2);
  terms     int(10);          // how long to pay a vendor
  changedby varchar(30);
  changed   timestamp(6);
  library   varchar(10);      // where Keel is; filled in for you
end-ds;

dcl-ds setacct_t qualified template;
  code     varchar(10);       // CASH, RECEIVABLE and so on
  name     varchar(30);
  acctno   int(10);
  acctname varchar(40);       // filled in for you
end-ds;

// Anyone signed on may read them, as every part of Keel uses them
dcl-pr set_get likeds(result_t);
  settings likeds(settings_t);
end-pr;

// Changed must be as it was read.  Only code and acctno of the accounts
// are used, and a count of 0 leaves them alone.  An account at fault comes
// back as field 'line' and its number
dcl-pr set_save likeds(result_t);
  settings likeds(settings_t);
  accts    likeds(setacct_t) dim(20);
  count    int(10) value;
end-pr;

// The account for one of the codes, or 0, which can't be posted to
dcl-pr set_acct int(10);
  code varchar(10) const;
end-pr;

dcl-pr set_accts likeds(result_t);
  accts likeds(setacct_t) dim(20);
  count int(10);
end-pr;
