**free
// Keel: customer rules and data.  No screens here, so that 5250, REST,
// web and MCP can all use the same rules.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLARCH_H
/copy QRPGLESRC,KLSET_H
/copy QRPGLESRC,KLCUST_H

dcl-ds rec likeds(customer_t);
dcl-s  wanted varchar(40);
dcl-s seeCredit ind;
dcl-s wantLive  char(1);

exec sql set option commit = *none, closqlcsr = *endactgrp, naming = *sys,
                    datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc cust_get export;
  dcl-pi *n likeds(result_t);
    id   int(10) value;   // not const: callers may pass rec.id
    cust likeds(customer_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('customers.see');
  if result.ok;
    result = readCust(id: cust);
  endif;
  if result.ok and not user_can('money.credit');
    cust.creditlim = 0;
  endif;
  return result;
end-proc;

// Without the right or the hiding, for use in here
dcl-proc readCust;
  dcl-pi *n likeds(result_t);
    id   int(10) value;   // not const: callers may pass rec.id
    cust likeds(customer_t);
  end-pi;

  clear rec;
  rec.id = id;
  exec sql select id, name, contact, phone, email, address, city, region,
                  postcode, creditlim, taxrate, active, changed,
                  changedby
             into :rec
             from klcust
            where id = :rec.id;
  if sqlcode = 100;
    return problem('': 'There is no customer ' + %char(id) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the customer');
  endif;

  cust = rec;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc cust_save export;
  dcl-pi *n likeds(result_t);
    cust likeds(customer_t);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds company likeds(settings_t);
  dcl-s was  char(1);
  dcl-s keep char(1) inz('N');

  if cust.id = 0;
    result = user_may('customers.add');
  else;
    result = user_may('customers.change');
  endif;
  if not result.ok;
    return result;
  endif;

  rec = cust;
  rec.changedby = user_current();
  rec.name     = %trim(rec.name);
  rec.contact  = %trim(rec.contact);
  rec.phone    = %trim(rec.phone);
  rec.email    = %trim(rec.email);
  rec.address  = %trim(rec.address);
  rec.city     = %trim(rec.city);
  rec.region   = %trim(rec.region);
  rec.postcode = %trim(rec.postcode);
  rec.active   = %upper(rec.active);

  result = check();
  if not result.ok;
    return result;
  endif;

  // Making one inactive is archiving it, which is a right of its own
  if rec.id <> 0;
    exec sql select active into :was from klcust where id = :rec.id
               with nc;
    if sqlcode = 0 and was <> rec.active;
      result = arch_check('customers': rec.id: (rec.active = 'N'));
      if not result.ok;
        return result;
      endif;
    endif;
  endif;

  // The credit limit stays as it is if they can't see it, and a new
  // customer gets the company's usual one
  if not user_can('money.credit');
    keep = 'Y';
    rec.creditlim = 0;
    if rec.id = 0;
      result = set_get(company);
      if not result.ok;
        return result;
      endif;
      rec.creditlim = company.creditlim;
    endif;
  endif;

  log_start('customers': rec.id);
  if rec.id = 0;
    exec sql select id into :rec.id from final table (
      insert into klcust
             (name, contact, phone, email, address, city, region,
              postcode, creditlim, taxrate, active, changedby)
      values (:rec.name, :rec.contact, :rec.phone, :rec.email,
              :rec.address, :rec.city, :rec.region, :rec.postcode,
              :rec.creditlim, :rec.taxrate, :rec.active,
              :rec.changedby));
  else;
    exec sql update klcust
                set name = :rec.name, contact = :rec.contact,
                    phone = :rec.phone, email = :rec.email,
                    address = :rec.address, city = :rec.city,
                    region = :rec.region, postcode = :rec.postcode,

                    creditlim = case when :keep = 'Y' then creditlim
                                     else :rec.creditlim end,
                    taxrate = :rec.taxrate,
                    active = :rec.active, changedby = :rec.changedby
              where id = :rec.id and changed = :rec.changed;
    if sqlcode = 100;
      return problem('': 'Someone else changed this customer. '
                       + 'Open it again to see the change.');
    endif;
  endif;
  if sqlcode < 0;
    return sqlProblem('save the customer');
  endif;

  log_save('customers': rec.id);
  return cust_get(rec.id: cust);
end-proc;

// ---------------------------------------------------------------
// The rules for a customer, whoever is asking
// ---------------------------------------------------------------
dcl-proc check;
  dcl-pi *n likeds(result_t) end-pi;

  if rec.name = '';
    return problem('name': 'Type a name.');
  elseif rec.email <> '' and %scan('@': rec.email) = 0;
    return problem('email': 'An email address needs an @, '
                          + 'such as name@example.com.');
  elseif rec.creditlim < 0;
    return problem('creditlim': 'The credit limit can''t be below 0.');
  elseif rec.taxrate < 0 or rec.taxrate >= 100;
    return problem('taxrate': 'The tax rate must be from 0 to 99.999.');
  elseif rec.active <> 'Y' and rec.active <> 'N';
    return problem('active': 'Active must be Y or N.');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc cust_listOpen export;
  dcl-pi *n likeds(result_t);
    search varchar(40) const;
    archived ind value options(*nopass);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('customers.see');
  if not result.ok;
    return result;
  endif;
  seeCredit = user_can('money.credit');
  wantLive = 'Y';
  if %parms >= 2;
    if archived;
      wantLive = 'N';
    endif;
  endif;

  wanted = %trim(search);
  exec sql declare custlist cursor for
    select id, name, contact, phone, email, address, city, region,
           postcode, creditlim, taxrate, active, changed,
           changedby
      from klcust
     where active = :wantLive
       and (:wanted = '' or locate(upper(:wanted), upper(name)) > 0)
     order by upper(name), id
     for read only;

  exec sql close custlist;
  exec sql open custlist;
  if sqlcode < 0;
    return sqlProblem('list the customers');
  endif;
  return fine();
end-proc;

dcl-proc cust_listNext export;
  dcl-pi *n ind;
    cust likeds(customer_t);
  end-pi;

  exec sql fetch custlist into :rec;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  cust = rec;
  if not seeCredit;
    cust.creditlim = 0;
  endif;
  return *on;
end-proc;

dcl-proc cust_listClose export;
  exec sql close custlist;
end-proc;

// ---------------------------------------------------------------
// cust_save for SQL callers, one parameter for each column
// ---------------------------------------------------------------
dcl-proc cust_sqlSave export;
  dcl-pi *n;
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
  end-pi;
  dcl-ds one    likeds(customer_t);
  dcl-ds result likeds(result_t);

  clear one;
  one.id        = id;
  one.name      = name;
  one.contact   = contact;
  one.phone     = phone;
  one.email     = email;
  one.address   = address;
  one.city      = city;
  one.region    = region;
  one.postcode  = postcode;
  one.creditlim = creditlim;
  one.taxrate   = taxrate;
  one.active    = active;
  one.changed   = changed;

  result = user_actAs(userId);
  if result.ok;
    result = cust_save(one);
  endif;
  if result.ok;
    ok = 'Y';
    id = one.id;
    changed = one.changed;
  else;
    ok = 'N';
  endif;
  field = result.field;
  message = result.message;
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
