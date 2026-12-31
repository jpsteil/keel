**free
// Keel: company settings.  No screens here.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLSET_H

dcl-ds pgm psds qualified;
  library char(10) pos(81);
end-ds;

dcl-ds cfg likeds(settings_t);
dcl-ds sac likeds(setacct_t);

exec sql set option commit = *none, closqlcsr = *endactgrp, datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc set_get export;
  dcl-pi *n likeds(result_t);
    settings likeds(settings_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('');
  if not result.ok;
    return result;
  endif;
  exec sql select name, address, city, region, postcode, phone, email,
                  taxno, invdays, taxrate, creditlim, terms, changedby,
                  changed, ''
             into :cfg from klset where id = 1;
  if sqlcode = 100;
    return problem('': 'The company settings are missing.');
  elseif sqlcode < 0;
    return sqlProblem('read the settings');
  endif;
  cfg.library = %trimr(pgm.library);
  settings = cfg;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc set_save export;
  dcl-pi *n likeds(result_t);
    settings likeds(settings_t);
    accts    likeds(setacct_t) dim(20);
    count    int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s i       int(10);
  dcl-s library varchar(10);

  result = user_may('settings.change');
  if not result.ok;
    return result;
  endif;

  cfg = settings;
  cfg.name     = %trim(cfg.name);
  cfg.address  = %trim(cfg.address);
  cfg.city     = %trim(cfg.city);
  cfg.region   = %trim(cfg.region);
  cfg.postcode = %trim(cfg.postcode);
  cfg.phone    = %trim(cfg.phone);
  cfg.email    = %trim(cfg.email);
  cfg.taxno    = %trim(cfg.taxno);
  cfg.changedby = user_current();
  if cfg.email <> '' and %scan('@': cfg.email) = 0;
    return problem('email': 'An email address needs an @, '
                          + 'such as name@example.com.');
  elseif cfg.invdays < 0 or cfg.invdays > 365;
    return problem('invdays': 'Days to pay must be from 0 to 365.');
  elseif cfg.terms < 0 or cfg.terms > 365;
    return problem('terms': 'Days to pay must be from 0 to 365.');
  elseif cfg.taxrate < 0 or cfg.taxrate >= 100;
    return problem('taxrate': 'The tax rate must be from 0 to 99.999.');
  elseif cfg.creditlim < 0;
    return problem('creditlim': 'The credit limit can''t be below 0.');
  elseif count < 0 or count > MAX_SETACCTS;
    return problem('': 'That is too many accounts.');
  endif;
  for i = 1 to count;
    result = checkAcct(accts(i));
    if not result.ok;
      return problem('line' + %char(i): result.message);
    endif;
  endfor;

  exec sql update klset
              set name = :cfg.name, address = :cfg.address,
                  city = :cfg.city, region = :cfg.region,
                  postcode = :cfg.postcode, phone = :cfg.phone,
                  email = :cfg.email, taxno = :cfg.taxno,
                  invdays = :cfg.invdays, taxrate = :cfg.taxrate,
                  creditlim = :cfg.creditlim, terms = :cfg.terms,
                  changedby = :cfg.changedby
            where id = 1 and changed = :cfg.changed;
  if sqlcode = 100;
    return problem('': 'Someone else changed the settings. '
                     + 'Open them again to see the change.');
  elseif sqlcode < 0;
    return sqlProblem('save the settings');
  endif;
  // The list of companies has a copy of the name
  library = %trimr(pgm.library);
  exec sql update klcomp set name = :cfg.name where library = :library;
  if sqlcode < 0;
    return sqlProblem('save the company''s name');
  endif;
  for i = 1 to count;
    sac = accts(i);
    exec sql update klsetac set acctno = :sac.acctno
              where code = :sac.code;
    if sqlcode < 0;
      return sqlProblem('save the accounts');
    endif;
  endfor;
  return set_get(settings);
end-proc;

// ---------------------------------------------------------------
// It must be active and of the right type.  What Keel has already posted
// stays where it is, so an account that Keel clears later, such as what
// customers owe, can't be swapped while there is something in it
// ---------------------------------------------------------------
dcl-proc checkAcct;
  dcl-pi *n likeds(result_t);
    acct likeds(setacct_t) const;
  end-pi;
  dcl-s was     int(10);
  dcl-s type    char(1);
  dcl-s newType char(1);
  dcl-s active  char(1);
  dcl-s balance packed(15: 2);

  sac = acct;
  exec sql select acctno, accttype into :was, :type
             from klsetac where code = :sac.code;
  if sqlcode = 100;
    return problem('': 'Keel has no setting ' + sac.code + '.');
  elseif sqlcode < 0;
    return sqlProblem('check the accounts');
  elseif was = sac.acctno;
    return fine();
  endif;

  exec sql select accttype, active into :newType, :active
             from klacct where acctno = :sac.acctno;
  if sqlcode = 100;
    return problem('': 'There is no account ' + %char(sac.acctno) + '.');
  elseif sqlcode < 0;
    return sqlProblem('check the accounts');
  elseif active <> 'Y';
    return problem('': 'Account ' + %char(sac.acctno) + ' is not active.');
  elseif newType <> type;
    return problem('': 'Account ' + %char(sac.acctno)
                     + ' is not the right type for this.');
  endif;

  if sac.code = 'RECEIVABLE' or sac.code = 'INVENTORY' or sac.code = 'WIP'
      or sac.code = 'PAYABLE' or sac.code = 'UNBILLED';
    exec sql select coalesce(sum(amount), 0) into :balance
               from klline where acctno = :was;
    if sqlcode < 0;
      return sqlProblem('check the balance');
    elseif balance <> 0;
      return problem('': 'Account ' + %char(was) + ' still has a balance, '
                       + 'so it can''t be swapped now.');
    endif;
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc set_acct export;
  dcl-pi *n int(10);
    code varchar(10) const;
  end-pi;
  dcl-s want   varchar(10);
  dcl-s acctno int(10) inz(0);

  want = code;
  exec sql select acctno into :acctno from klsetac where code = :want;
  if sqlcode <> 0;
    return 0;
  endif;
  return acctno;
end-proc;

// ---------------------------------------------------------------
dcl-proc set_accts export;
  dcl-pi *n likeds(result_t);
    accts likeds(setacct_t) dim(20);
    count int(10);
  end-pi;
  dcl-ds result likeds(result_t);

  count = 0;
  result = user_may('settings.see');
  if not result.ok;
    return result;
  endif;
  exec sql declare setlist cursor for
    select s.code, s.name, s.acctno, a.name
      from klsetac s join klacct a on a.acctno = s.acctno
     order by s.seq
     for read only;
  exec sql close setlist;
  exec sql open setlist;
  if sqlcode < 0;
    return sqlProblem('read the accounts');
  endif;
  dow count < MAX_SETACCTS;
    exec sql fetch setlist into :sac;
    if sqlcode <> 0;
      leave;
    endif;
    count += 1;
    accts(count) = sac;
  enddo;
  exec sql close setlist;
  return fine();
end-proc;

/copy QRPGLESRC,KLRSLT_C
