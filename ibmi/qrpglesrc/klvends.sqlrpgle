**free
// Keel: vendor rules and data.  No screens here, so that 5250, REST,
// web and MCP can all use the same rules.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy KEEL/QRPGLESRC,KLCOMM_H
/copy KEEL/QRPGLESRC,KLUSER_H
/copy KEEL/QRPGLESRC,KLVEND_H

dcl-ds rec likeds(vendor_t);
dcl-s  wanted varchar(40);

exec sql set option commit = *none, closqlcsr = *endactgrp, datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc vend_get export;
  dcl-pi *n likeds(result_t);
    id   int(10) value;   // not const: callers may pass rec.id
    vend likeds(vendor_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('V');
  if not result.ok;
    return result;
  endif;

  clear rec;
  rec.id = id;
  exec sql select id, name, contact, phone, email, address, city, region,
                  postcode, terms, active, changed, changedby
             into :rec
             from keel.klvend
            where id = :rec.id;
  if sqlcode = 100;
    return problem('': 'There is no vendor ' + %char(id) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the vendor');
  endif;

  vend = rec;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc vend_save export;
  dcl-pi *n likeds(result_t);
    vend likeds(vendor_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('C');
  if not result.ok;
    return result;
  endif;

  rec = vend;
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
      insert into keel.klvend
             (name, contact, phone, email, address, city, region,
              postcode, terms, active, changedby)
      values (:rec.name, :rec.contact, :rec.phone, :rec.email,
              :rec.address, :rec.city, :rec.region, :rec.postcode,
              :rec.terms, :rec.active,
              :rec.changedby));
  else;
    exec sql update keel.klvend
                set name = :rec.name, contact = :rec.contact,
                    phone = :rec.phone, email = :rec.email,
                    address = :rec.address, city = :rec.city,
                    region = :rec.region, postcode = :rec.postcode,
                    terms = :rec.terms,
                    active = :rec.active, changedby = :rec.changedby
              where id = :rec.id and changed = :rec.changed;
    if sqlcode = 100;
      return problem('': 'Someone else changed this vendor. '
                       + 'Open it again to see the change.');
    endif;
  endif;
  if sqlcode < 0;
    return sqlProblem('save the vendor');
  endif;

  return vend_get(rec.id: vend);
end-proc;

// ---------------------------------------------------------------
// The rules for a vendor, whoever is asking
// ---------------------------------------------------------------
dcl-proc check;
  dcl-pi *n likeds(result_t) end-pi;

  if rec.name = '';
    return problem('name': 'Type a name.');
  elseif rec.email <> '' and %scan('@': rec.email) = 0;
    return problem('email': 'An email address needs an @, '
                          + 'such as name@example.com.');
  elseif rec.terms < 0 or rec.terms > 365;
    return problem('terms': 'Days to pay must be from 0 to 365.');
  elseif rec.active <> 'Y' and rec.active <> 'N';
    return problem('active': 'Active must be Y or N.');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc vend_listOpen export;
  dcl-pi *n likeds(result_t);
    search varchar(40) const;
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('V');
  if not result.ok;
    return result;
  endif;

  wanted = %trim(search);
  exec sql declare vendlist cursor for
    select id, name, contact, phone, email, address, city, region,
           postcode, terms, active, changed, changedby
      from keel.klvend
     where :wanted = '' or locate(upper(:wanted), upper(name)) > 0
     order by upper(name), id
     for read only;

  exec sql close vendlist;
  exec sql open vendlist;
  if sqlcode < 0;
    return sqlProblem('list the vendors');
  endif;
  return fine();
end-proc;

dcl-proc vend_listNext export;
  dcl-pi *n ind;
    vend likeds(vendor_t);
  end-pi;

  exec sql fetch vendlist into :rec;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  vend = rec;
  return *on;
end-proc;

dcl-proc vend_listClose export;
  exec sql close vendlist;
end-proc;

/copy KEEL/QRPGLESRC,KLRSLT_C
