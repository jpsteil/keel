**free
// Keel: accounts, journal entries and balances.  No screens here.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLARCH_H
/copy QRPGLESRC,KLACCT_H

dcl-ds acc likeds(account_t);
dcl-ds ent likeds(entry_t);
dcl-ds lin likeds(line_t);
dcl-ds bal likeds(balance_t);
dcl-s seeBooks ind;
dcl-s wantLive char(1);

// Commitment control, so that an entry is never saved without its lines
exec sql set option commit = *chg, closqlcsr = *endactgrp, naming = *sys,
                    datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc acct_get export;
  dcl-pi *n likeds(result_t);
    acctno  int(10) value;
    account likeds(account_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('accounts.see');
  if not result.ok;
    return result;
  endif;

  clear acc;
  acc.acctno = acctno;
  exec sql select acctno, name, accttype, active, changedby, changed
             into :acc
             from klacct where acctno = :acc.acctno
             with nc;
  if sqlcode = 100;
    return problem('acctno': 'There is no account ' + %char(acctno) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the account');
  endif;

  account = acc;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc acct_save export;
  dcl-pi *n likeds(result_t);
    account likeds(account_t);
    isNew   ind value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s oldType char(1);
  dcl-s used    int(10);
  dcl-s was     char(1);

  if isNew;
    result = user_may('accounts.add');
  else;
    result = user_may('accounts.change');
  endif;
  if not result.ok;
    return result;
  endif;

  acc = account;
  acc.name      = %trim(acc.name);
  acc.type      = %upper(acc.type);
  acc.active    = %upper(acc.active);
  acc.changedby = user_current();

  if acc.acctno < 1000 or acc.acctno > 9999;
    return problem('acctno': 'The account number must be 1000 to 9999.');
  elseif acc.name = '';
    return problem('name': 'Type a name.');
  elseif %check('ALEIX': acc.type) > 0;
    return problem('type': 'The type must be A, L, E, I or X.');
  elseif acc.active <> 'Y' and acc.active <> 'N';
    return problem('active': 'Active must be Y or N.');
  endif;

  // Making one inactive is archiving it, which is a right of its own
  if not isNew;
    exec sql select active into :was from klacct where acctno = :acc.acctno
               with nc;
    if sqlcode = 0 and was <> acc.active;
      result = arch_check('accounts': acc.acctno: (acc.active = 'N'));
      if not result.ok;
        return result;
      endif;
    endif;
  endif;

  if isNew;
    log_start('accounts': 0);
  else;
    log_start('accounts': acc.acctno);
  endif;
  if isNew;
    exec sql insert into klacct
                    (acctno, name, accttype, active, changedby)
             values (:acc.acctno, :acc.name, :acc.type, :acc.active,
                     :acc.changedby)
             with nc;
    if sqlcode = -803;
      return problem('acctno': 'There is already an account '
                             + %char(acc.acctno) + '.');
    endif;
  else;
    exec sql select accttype,
                    (select count(*) from klline l
                      where l.acctno = a.acctno)
               into :oldType, :used
               from klacct a where a.acctno = :acc.acctno
               with nc;
    if sqlcode = 100;
      return problem('acctno': 'There is no account '
                             + %char(acc.acctno) + '.');
    elseif sqlcode < 0;
      return sqlProblem('check the account');
    elseif acc.type <> oldType and used > 0;
      return problem('type': 'The account is in use, so its type '
                           + 'must stay ' + oldType + '.');
    endif;

    exec sql update klacct
                set name = :acc.name, accttype = :acc.type,
                    active = :acc.active, changedby = :acc.changedby
              where acctno = :acc.acctno and changed = :acc.changed
               with nc;
    if sqlcode = 100;
      return problem('': 'Someone else changed this account. '
                       + 'Open it again to see the change.');
    endif;
  endif;
  if sqlcode < 0;
    return sqlProblem('save the account');
  endif;

  log_save('accounts': acc.acctno);
  return acct_get(acc.acctno: account);
end-proc;

// ---------------------------------------------------------------
dcl-proc acct_listOpen export;
  dcl-pi *n likeds(result_t);
    archived ind value options(*nopass);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('accounts.see');
  if not result.ok;
    return result;
  endif;
  wantLive = 'Y';
  if %parms >= 1;
    if archived;
      wantLive = 'N';
    endif;
  endif;

  exec sql declare acctlist cursor with hold for
    select acctno, name, accttype, active, changedby, changed
      from klacct
     where active = :wantLive
     order by acctno
     for read only
     with nc;

  exec sql close acctlist;
  exec sql open acctlist;
  if sqlcode < 0;
    return sqlProblem('list the accounts');
  endif;
  return fine();
end-proc;

dcl-proc acct_listNext export;
  dcl-pi *n ind;
    account likeds(account_t);
  end-pi;

  exec sql fetch acctlist into :acc;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  account = acc;
  return *on;
end-proc;

dcl-proc acct_listClose export;
  exec sql close acctlist;
end-proc;

// ---------------------------------------------------------------
dcl-proc acct_check export;
  dcl-pi *n likeds(result_t);
    entry likeds(entry_t);
    lines likeds(line_t) dim(40);
    count int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('entries.add');
  if not result.ok;
    return result;
  endif;
  return check(entry: lines: count: *off);
end-proc;

// ---------------------------------------------------------------
dcl-proc acct_post export;
  dcl-pi *n likeds(result_t);
    entry likeds(entry_t);
    lines likeds(line_t) dim(40);
    count int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('entries.add');
  if not result.ok;
    return result;
  endif;

  entry.reverses = 0;
  if entry.source = '';
    entry.source = 'MANUAL';
  endif;
  result = check(entry: lines: count: *off);
  if not result.ok;
    return result;
  endif;
  result = write(entry: lines: count);
  if result.ok;
    log_event('entries': entry.id: 'added');
  endif;
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc acct_add export;
  dcl-pi *n likeds(result_t);
    entry likeds(entry_t);
    lines likeds(line_t) dim(40);
    count int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('');
  if not result.ok;
    return result;
  endif;

  entry.reverses = 0;
  result = check(entry: lines: count: *off);
  if not result.ok;
    return result;
  endif;
  return addEntry(entry: lines: count);
end-proc;

// ---------------------------------------------------------------
dcl-proc acct_reverse export;
  dcl-pi *n likeds(result_t);
    id        int(10) value;
    entrydate date(*iso) value;
    newId     int(10);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds old    likeds(entry_t);
  dcl-ds new    likeds(entry_t);
  dcl-ds lines  likeds(line_t) dim(40);
  dcl-s count int(10);
  dcl-s i     int(10);

  newId = 0;
  result = user_may('entries.reverse');
  if not result.ok;
    return result;
  endif;

  result = readEntry(id: old: lines: count);
  if not result.ok;
    return result;
  elseif old.reversedby > 0;
    return problem('': 'Entry ' + %char(old.reversedby)
                     + ' already reverses this one.');
  elseif old.reverses > 0;
    return problem('': 'This entry is itself a reversal. '
                     + 'Post a new entry instead.');
  elseif old.source <> 'MANUAL';
    // Or the stock and the invoices would no longer match the accounts
    return problem('': 'This came from stock or an invoice, so it can''t '
                     + 'be reversed here.');
  elseif entrydate < old.entrydate;
    return problem('entrydate': 'The date can''t be before '
                              + 'the entry''s own date.');
  endif;

  clear new;
  new.entrydate = entrydate;
  new.descr     = 'Reversal of entry ' + %char(id);
  new.source    = old.source;
  new.reverses  = id;
  for i = 1 to count;
    lines(i).amount = -lines(i).amount;
  endfor;

  // Accounts made inactive since then can still be put right
  result = check(new: lines: count: *on);
  if result.ok;
    result = write(new: lines: count);
  endif;
  if result.ok;
    newId = new.id;
    log_event('entries': newId: 'added');
    log_event('entries': id: 'reversal': %char(newId));
  endif;
  return result;
end-proc;

// ---------------------------------------------------------------
// Fills in the account names and the total
// ---------------------------------------------------------------
dcl-proc check;
  dcl-pi *n likeds(result_t);
    entry      likeds(entry_t);
    lines      likeds(line_t) dim(40);
    count      int(10) value;
    inactiveOk ind value;
  end-pi;
  dcl-ds first likeds(result_t);
  dcl-s i       int(10);
  dcl-s acctno  int(10);
  dcl-s name    varchar(40);
  dcl-s active  char(1);
  dcl-s why     varchar(76);
  dcl-s debits  packed(15: 2) inz(0);
  dcl-s credits packed(15: 2) inz(0);

  first = fine();
  entry.descr = %trim(entry.descr);
  if count < 0 or count > ACCT_MAXLINES;
    return problem('': 'An entry can have up to '
                     + %char(ACCT_MAXLINES) + ' lines.');
  endif;

  if entry.entrydate < d'2000-01-01';
    first = problem('entrydate': 'Type a date from 2000 on.');
  elseif entry.entrydate > %date() + %years(1);
    first = problem('entrydate': 'The date is over a year from now.');
  elseif entry.descr = '';
    first = problem('descr': 'Type a description.');
  endif;

  for i = 1 to count;
    why = '';
    acctno = lines(i).acctno;
    lines(i).name = '';
    if acctno = 0;
      why = 'Type an account number.';
    else;
      exec sql select name, active into :name, :active
                 from klacct where acctno = :acctno
                 with nc;
      if sqlcode < 0;
        return sqlProblem('check the accounts');
      elseif sqlcode = 100;
        why = 'There is no account ' + %char(acctno) + '.';
      else;
        lines(i).name = name;
        if active <> 'Y' and not inactiveOk;
          why = 'Account ' + %char(acctno) + ' is not active.';
        elseif lines(i).amount = 0;
          why = 'Type a debit or a credit.';
        endif;
      endif;
    endif;

    if lines(i).amount > 0;
      debits += lines(i).amount;
    else;
      credits -= lines(i).amount;
    endif;
    if why <> '' and first.ok;
      first = problem('line' + %char(i): why);
    endif;
  endfor;

  if not first.ok;
    return first;
  elseif count < 2;
    return problem('': 'An entry needs at least two lines.');
  elseif debits <> credits;
    return problem('': 'Debits and credits differ by '
                     + %char(%abs(debits - credits)) + '.');
  elseif debits > 999999999.99;
    return problem('': 'The total is too large.');
  endif;
  entry.total = debits;
  return first;
end-proc;

// ---------------------------------------------------------------
// Save a checked entry and its lines, all or nothing
// ---------------------------------------------------------------
dcl-proc write;
  dcl-pi *n likeds(result_t);
    entry likeds(entry_t);
    lines likeds(line_t) dim(40);
    count int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);

  result = addEntry(entry: lines: count);
  if result.ok;
    exec sql commit;
    if sqlcode < 0;
      result = sqlProblem('finish the entry');
    endif;
  endif;
  if not result.ok;
    exec sql rollback;
  endif;
  return result;
end-proc;

// ---------------------------------------------------------------
// The same, but the caller commits, or rolls back after a problem
// ---------------------------------------------------------------
dcl-proc addEntry;
  dcl-pi *n likeds(result_t);
    entry likeds(entry_t);
    lines likeds(line_t) dim(40);
    count int(10) value;
  end-pi;
  dcl-s i int(10);

  ent = entry;
  ent.id = 0;
  ent.postedby = user_current();

  exec sql select id, posted into :ent.id, :ent.posted from final table (
    insert into klentry
           (entrydate, descr, source, reverses, postedby)
    values (:ent.entrydate, :ent.descr, :ent.source,
            nullif(:ent.reverses, 0), :ent.postedby));
  if sqlcode = -803;
    return problem('': 'Someone else has just reversed this entry.');
  elseif sqlcode < 0 or sqlcode = 100;
    return sqlProblem('save the entry');
  endif;

  for i = 1 to count;
    lin = lines(i);
    exec sql insert into klline (entryid, lineno, acctno, amount)
             values (:ent.id, :i, :lin.acctno, :lin.amount);
    if sqlcode < 0;
      return sqlProblem('save the lines');
    endif;
  endfor;

  entry = ent;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc acct_entryGet export;
  dcl-pi *n likeds(result_t);
    id    int(10) value;
    entry likeds(entry_t);
    lines likeds(line_t) dim(40);
    count int(10);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s i int(10);

  count = 0;
  result = user_may('entries.see');
  if result.ok;
    result = readEntry(id: entry: lines: count);
  endif;
  if result.ok and not user_can('money.books');
    entry.total = 0;
    for i = 1 to count;
      lines(i).amount = 0;
    endfor;
  endif;
  return result;
end-proc;

// Without the right or the hiding, for use in here
dcl-proc readEntry;
  dcl-pi *n likeds(result_t);
    id    int(10) value;
    entry likeds(entry_t);
    lines likeds(line_t) dim(40);
    count int(10);
  end-pi;
  dcl-ds result likeds(result_t);

  count = 0;
  clear ent;
  ent.id = id;
  exec sql select e.id, e.entrydate, e.descr, e.source,
                  coalesce(e.reverses, 0),
                  coalesce((select r.id from klentry r
                             where r.reverses = e.id), 0),
                  e.postedby, e.posted,
                  coalesce((select sum(l.amount) from klline l
                             where l.entryid = e.id and l.amount > 0), 0)
             into :ent
             from klentry e where e.id = :ent.id
             with nc;
  if sqlcode = 100;
    return problem('': 'There is no entry ' + %char(id) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the entry');
  endif;

  exec sql declare linelist cursor with hold for
    select l.acctno, a.name, l.amount
      from klline l join klacct a on a.acctno = l.acctno
     where l.entryid = :ent.id
     order by l.lineno
     for read only
     with nc;

  exec sql close linelist;
  exec sql open linelist;
  if sqlcode < 0;
    return sqlProblem('read the lines');
  endif;
  dow count < ACCT_MAXLINES;
    exec sql fetch linelist into :lin;
    if sqlcode < 0;
      result = sqlProblem('read the lines');
      exec sql close linelist;
      return result;
    elseif sqlcode = 100;
      leave;
    endif;
    count += 1;
    lines(count) = lin;
  enddo;
  exec sql close linelist;

  entry = ent;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc acct_entryOpen export;
  dcl-pi *n likeds(result_t);
    archived ind value options(*nopass);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('entries.see');
  if not result.ok;
    return result;
  endif;
  seeBooks = user_can('money.books');
  wantLive = 'Y';
  if %parms >= 1;
    if archived;
      wantLive = 'N';
    endif;
  endif;

  exec sql declare entrylist cursor with hold for
    select e.id, e.entrydate, e.descr, e.source,
           coalesce(e.reverses, 0),
           coalesce((select r.id from klentry r
                      where r.reverses = e.id), 0),
           e.postedby, e.posted,
           coalesce((select sum(l.amount) from klline l
                      where l.entryid = e.id and l.amount > 0), 0)
      from klentry e
     where e.active = :wantLive
     order by e.entrydate desc, e.id desc
     for read only
     with nc;

  exec sql close entrylist;
  exec sql open entrylist;
  if sqlcode < 0;
    return sqlProblem('list the entries');
  endif;
  return fine();
end-proc;

dcl-proc acct_entryNext export;
  dcl-pi *n ind;
    entry likeds(entry_t);
  end-pi;

  exec sql fetch entrylist into :ent;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  entry = ent;
  if not seeBooks;
    entry.total = 0;
  endif;
  return *on;
end-proc;

dcl-proc acct_entryClose export;
  exec sql close entrylist;
end-proc;

// ---------------------------------------------------------------
dcl-proc acct_balOpen export;
  dcl-pi *n likeds(result_t);
    asOf date(*iso) value;
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('accounts.see');
  if result.ok;
    result = user_may('money.books');
  endif;
  if not result.ok;
    return result;
  endif;

  exec sql declare ballist cursor with hold for
    select a.acctno, a.name, a.accttype, sum(l.amount)
      from klacct a
      join klline l on l.acctno = a.acctno
      join klentry e on e.id = l.entryid
     where e.entrydate <= :asOf
     group by a.acctno, a.name, a.accttype
    having sum(l.amount) <> 0
     order by a.acctno
     for read only
     with nc;

  exec sql close ballist;
  exec sql open ballist;
  if sqlcode < 0;
    return sqlProblem('work out the balances');
  endif;
  return fine();
end-proc;

dcl-proc acct_balNext export;
  dcl-pi *n ind;
    balance likeds(balance_t);
  end-pi;

  exec sql fetch ballist into :bal;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  balance = bal;
  return *on;
end-proc;

dcl-proc acct_balClose export;
  exec sql close ballist;
end-proc;

// ---------------------------------------------------------------
dcl-proc fine;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds result likeds(result_t);

  clear result;
  result.ok = *on;
  return result;
end-proc;

dcl-proc problem;
  dcl-pi *n likeds(result_t);
    field   varchar(10) const;
    message varchar(76) const;
  end-pi;
  dcl-ds result likeds(result_t);

  result.ok = *off;
  result.field = field;
  result.message = message;
  return result;
end-proc;

dcl-proc sqlProblem;
  dcl-pi *n likeds(result_t);
    action varchar(30) const;
  end-pi;

  return problem('': 'Could not ' + action + '. SQL code '
                   + %char(sqlcode) + '.');
end-proc;
