**free
// Keel: customer rules and data.  No screens here, so that 5250, REST,
// web and MCP can all use the same rules.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy KEEL/QRPGLESRC,KLCOMM_H
/copy KEEL/QRPGLESRC,KLUSER_H
/copy KEEL/QRPGLESRC,KLCUST_H

dcl-ds rec likeds(customer_t);
dcl-s  wanted varchar(40);

exec sql set option commit = *none, closqlcsr = *endactgrp, datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc cust_get export;
  dcl-pi *n likeds(result_t);
    id   int(10) value;   // not const: callers may pass rec.id
    cust likeds(customer_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('V');
  if not result.ok;
    return result;
  endif;

  clear rec;
  rec.id = id;
  exec sql select id, name, contact, phone, email, address, city, region,
                  postcode, creditlim, taxrate, active, changed,
                  changedby
             into :rec
             from keel.klcust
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

  result = user_may('C');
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

  if rec.id = 0;
    exec sql select id into :rec.id from final table (
      insert into keel.klcust
             (name, contact, phone, email, address, city, region,
              postcode, creditlim, taxrate, active, changedby)
      values (:rec.name, :rec.contact, :rec.phone, :rec.email,
              :rec.address, :rec.city, :rec.region, :rec.postcode,
              :rec.creditlim, :rec.taxrate, :rec.active,
              :rec.changedby));
  else;
    exec sql update keel.klcust
                set name = :rec.name, contact = :rec.contact,
                    phone = :rec.phone, email = :rec.email,
                    address = :rec.address, city = :rec.city,
                    region = :rec.region, postcode = :rec.postcode,
                    creditlim = :rec.creditlim, taxrate = :rec.taxrate,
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
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('V');
  if not result.ok;
    return result;
  endif;

  wanted = %trim(search);
  exec sql declare custlist cursor for
    select id, name, contact, phone, email, address, city, region,
           postcode, creditlim, taxrate, active, changed,
           changedby
      from keel.klcust
     where :wanted = '' or locate(upper(:wanted), upper(name)) > 0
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
