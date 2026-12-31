**free
// Keel: what service program KLACCTS offers: accounts, journal entries
// and balances.  Copy KLCOMM_H first.  Someone must be signed on
// through KLUSERS first.

dcl-c ACCT_MAXLINES 40;

// The accounts that the other parts of Keel post to
dcl-c ACCT_CASH       1000;
dcl-c ACCT_RECEIVABLE 1100;
dcl-c ACCT_INVENTORY  1200;
dcl-c ACCT_WIP        1250;
dcl-c ACCT_PAYABLE    2000;
dcl-c ACCT_TAX        2100;
dcl-c ACCT_UNBILLED   2200;
dcl-c ACCT_SALES      4000;
dcl-c ACCT_FREIGHT    4200;
dcl-c ACCT_COGS       5000;
dcl-c ACCT_ADJUST     5100;
dcl-c ACCT_PRICEDIFF  5100;    // bills that differ from the order
dcl-c ACCT_FREIGHTIN  6400;

dcl-ds account_t qualified template;
  acctno    int(10);          // 1000 to 9999
  name      varchar(40);
  type      char(1);          // A=asset, L=liability, E=equity,
                              // I=income, X=expense
  active    char(1);
  changedby varchar(30);
  changed   timestamp(6);
end-ds;

dcl-ds entry_t qualified template;
  id         int(10);
  entrydate  date(*iso);
  descr      varchar(50);
  source     varchar(10);     // MANUAL, or the part of Keel it came from
  reverses   int(10);         // the entry this one reverses, or 0
  reversedby int(10);         // the entry that reverses this one, or 0
  postedby   varchar(30);
  posted     timestamp(6);
  total      packed(13: 2);   // its debits, which equal its credits
end-ds;

dcl-ds line_t qualified template;
  acctno int(10);
  name   varchar(40);         // filled in for you
  amount packed(13: 2);       // above 0 is a debit, below 0 a credit
end-ds;

dcl-ds balance_t qualified template;
  acctno  int(10);
  name    varchar(40);
  type    char(1);
  balance packed(13: 2);      // above 0 is a debit, below 0 a credit
end-ds;

// Accounts
dcl-pr acct_get likeds(result_t);
  acctno  int(10) value;
  account likeds(account_t);
end-pr;

// To change one, changed must be as it was read
dcl-pr acct_save likeds(result_t);
  account likeds(account_t);
  isNew   ind value;
end-pr;

dcl-pr acct_listOpen likeds(result_t) end-pr;

dcl-pr acct_listNext ind;
  account likeds(account_t);
end-pr;

dcl-pr acct_listClose end-pr;

// Journal entries.  Fields used: entrydate, descr and source.  A line at
// fault comes back as field 'line' and its number, such as line3
dcl-pr acct_check likeds(result_t);
  entry likeds(entry_t);
  lines likeds(line_t) dim(40);
  count int(10) value;
end-pr;

// Checks and saves the entry and its lines, all or nothing.  Entry.id
// comes back.  A posted entry can't be changed, only reversed
dcl-pr acct_post likeds(result_t);
  entry likeds(entry_t);
  lines likeds(line_t) dim(40);
  count int(10) value;
end-pr;

// The same, as part of a larger change: the caller commits it, or rolls
// back if anything went wrong.  For Keel's other service programs
dcl-pr acct_add likeds(result_t);
  entry likeds(entry_t);
  lines likeds(line_t) dim(40);
  count int(10) value;
end-pr;

dcl-pr acct_reverse likeds(result_t);
  id        int(10) value;
  entrydate date(*iso) value;
  newId     int(10);
end-pr;

dcl-pr acct_entryGet likeds(result_t);
  id    int(10) value;
  entry likeds(entry_t);
  lines likeds(line_t) dim(40);
  count int(10);
end-pr;

// Newest first
dcl-pr acct_entryOpen likeds(result_t) end-pr;

dcl-pr acct_entryNext ind;
  entry likeds(entry_t);
end-pr;

dcl-pr acct_entryClose end-pr;

// Balance of each account that has one, at the end of a day
dcl-pr acct_balOpen likeds(result_t);
  asOf date(*iso) value;
end-pr;

dcl-pr acct_balNext ind;
  balance likeds(balance_t);
end-pr;

dcl-pr acct_balClose end-pr;
