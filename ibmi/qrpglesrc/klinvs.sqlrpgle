**free
// Keel: invoices and payments.  No screens here.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy KEEL/QRPGLESRC,KLCOMM_H
/copy KEEL/QRPGLESRC,KLUSER_H
/copy KEEL/QRPGLESRC,KLACCT_H
/copy KEEL/QRPGLESRC,KLINV_H

dcl-c DAYS_TO_PAY 30;

dcl-ds rec likeds(inv_t);
dcl-ds old likeds(aged_t);
dcl-s wanted  varchar(40);
dcl-s wantAll char(1);

exec sql set option commit = *chg, closqlcsr = *endactgrp, datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc inv_get export;
  dcl-pi *n likeds(result_t);
    id  int(10) value;
    inv likeds(inv_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('V');
  if not result.ok;
    return result;
  endif;

  exec sql select v.id, v.custid, c.name, v.shipid, s.orderid, v.invdate,
                  v.duedate, v.goods, v.freight, v.tax, v.total, v.paid,
                  coalesce(v.entryid, 0), v.postedby, v.posted
             into :rec
             from keel.klinv v
             join keel.klcust c on c.id = v.custid
             join keel.klship s on s.id = v.shipid
            where v.id = :id
             with nc;
  if sqlcode = 100;
    return problem('': 'There is no invoice ' + %char(id) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the invoice');
  endif;

  inv = rec;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc inv_post export;
  dcl-pi *n likeds(result_t);
    shipid  int(10) value;
    invdate date(*iso) value;
    newId   int(10);
  end-pi;
  dcl-ds result likeds(result_t);

  newId = 0;
  result = user_may('C');
  if not result.ok;
    return result;
  elseif invdate < d'2000-01-01' or invdate > %date() + %years(1);
    return problem('invdate': 'Check the date.');
  endif;

  clear rec;
  rec.shipid   = shipid;
  rec.invdate  = invdate;
  rec.duedate  = invdate + %days(DAYS_TO_PAY);
  rec.postedby = user_current();
  result = writeInvoice();
  if result.ok;
    exec sql commit;
    if sqlcode < 0;
      result = sqlProblem('finish the invoice');
    endif;
  endif;
  if not result.ok;
    exec sql rollback;
    return result;
  endif;
  newId = rec.id;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc writeInvoice;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds entry  likeds(entry_t);
  dcl-ds lines  likeds(line_t) dim(40);
  dcl-s rate  packed(5: 3);
  dcl-s shipdate date(*iso);
  dcl-s count int(10) inz(0);

  exec sql select o.custid, o.taxrate, s.freight, s.orderid,
                  coalesce((select sum(dec(round(sl.qty * l.price, 2), 13, 2))
                              from keel.klshipln sl
                              join keel.klordln l
                                on l.orderid = sl.orderid
                               and l.lineno = sl.lineno
                             where sl.shipid = s.id), 0),
                  s.shipdate
             into :rec.custid, :rate, :rec.freight, :rec.orderid,
                  :rec.goods, :shipdate
             from keel.klship s
             join keel.klorder o on o.id = s.orderid
            where s.id = :rec.shipid;
  if sqlcode = 100;
    return problem('': 'There is no shipment ' + %char(rec.shipid) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the shipment');
  elseif rec.invdate < shipdate;
    return problem('invdate': 'It shipped on ' + %char(shipdate: *iso)
                            + ', so it can''t be invoiced before that.');
  endif;
  eval(h) rec.tax = rec.goods * rate / 100;
  rec.total = rec.goods + rec.freight + rec.tax;

  exec sql select id into :rec.id from final table (
    insert into keel.klinv
           (custid, shipid, invdate, duedate, goods, freight, tax, total,
            postedby)
    values (:rec.custid, :rec.shipid, :rec.invdate, :rec.duedate,
            :rec.goods, :rec.freight, :rec.tax, :rec.total, :rec.postedby));
  if sqlcode = -803;
    return problem('': 'Shipment ' + %char(rec.shipid)
                     + ' already has an invoice.');
  elseif sqlcode < 0;
    return sqlProblem('save the invoice');
  endif;
  if rec.total = 0;
    return fine();          // all free, so there is nothing to post
  endif;

  clear entry;
  clear lines;
  entry.entrydate = rec.invdate;
  entry.descr = 'Invoice ' + %char(rec.id);
  entry.source = 'INVOICE';
  addLine(lines: count: ACCT_RECEIVABLE: rec.total);
  addLine(lines: count: ACCT_SALES: -rec.goods);
  addLine(lines: count: ACCT_FREIGHT: -rec.freight);
  addLine(lines: count: ACCT_TAX: -rec.tax);
  result = acct_add(entry: lines: count);
  if not result.ok;
    return result;
  endif;
  rec.entryid = entry.id;
  exec sql update keel.klinv set entryid = :rec.entryid
            where id = :rec.id;
  if sqlcode < 0;
    return sqlProblem('finish the invoice');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc addLine;
  dcl-pi *n;
    lines  likeds(line_t) dim(40);
    count  int(10);
    acctno int(10) value;
    amount packed(13: 2) value;
  end-pi;

  if amount <> 0;
    count += 1;
    lines(count).acctno = acctno;
    lines(count).amount = amount;
  endif;
end-proc;

// ---------------------------------------------------------------
dcl-proc inv_pay export;
  dcl-pi *n likeds(result_t);
    id      int(10) value;
    paydate date(*iso) value;
    amount  packed(13: 2) value;
    ref     varchar(20) const;
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('C');
  if not result.ok;
    return result;
  elseif amount <= 0;
    return problem('amount': 'Type an amount above 0.');
  endif;

  result = writePayment(id: paydate: amount: ref);
  if result.ok;
    exec sql commit;
    if sqlcode < 0;
      result = sqlProblem('finish the payment');
    endif;
  endif;
  if not result.ok;
    exec sql rollback;
  endif;
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc writePayment;
  dcl-pi *n likeds(result_t);
    id      int(10) value;
    paydate date(*iso) value;
    amount  packed(13: 2) value;
    ref     varchar(20) const;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds inv    likeds(inv_t);
  dcl-ds entry  likeds(entry_t);
  dcl-ds lines  likeds(line_t) dim(40);
  dcl-s who  varchar(30);
  dcl-s note varchar(20);

  // Only up to what is owed, even if two people take payments at once
  exec sql update keel.klinv set paid = paid + :amount
            where id = :id and paid + :amount <= total;
  if sqlcode < 0;
    return sqlProblem('pay the invoice');
  elseif sqlcode = 100;
    result = inv_get(id: inv);
    if result.ok;
      result = problem('amount': 'Only ' + %char(inv.total - inv.paid)
                               + ' is still owed.');
    endif;
    return result;
  endif;
  result = inv_get(id: inv);
  if not result.ok;
    return result;
  elseif paydate < inv.invdate;
    return problem('paydate': 'The date can''t be before the invoice''s.');
  endif;

  note = %trim(ref);
  clear entry;
  clear lines;
  entry.entrydate = paydate;
  entry.descr = 'Payment for invoice ' + %char(id);
  if note <> '';
    entry.descr += ', ' + note;
  endif;
  entry.source = 'INVOICE';
  lines(1).acctno = ACCT_CASH;
  lines(1).amount = amount;
  lines(2).acctno = ACCT_RECEIVABLE;
  lines(2).amount = -amount;
  result = acct_add(entry: lines: 2);
  if not result.ok;
    if result.field = 'entrydate';
      result.field = 'paydate';
    endif;
    return result;
  endif;

  who = user_current();
  exec sql insert into keel.klpay
                  (invid, paydate, amount, ref, entryid, postedby)
           values (:id, :paydate, :amount, :note, :entry.id, :who);
  if sqlcode < 0;
    return sqlProblem('save the payment');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc inv_listOpen export;
  dcl-pi *n likeds(result_t);
    search varchar(40) const;
    unpaid ind value;
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('V');
  if not result.ok;
    return result;
  endif;
  wanted = %upper(%trim(search));
  wantAll = 'Y';
  if unpaid;
    wantAll = 'N';
  endif;

  exec sql declare invlist cursor with hold for
    select v.id, v.custid, c.name, v.shipid, s.orderid, v.invdate,
           v.duedate, v.goods, v.freight, v.tax, v.total, v.paid,
           coalesce(v.entryid, 0), v.postedby, v.posted
      from keel.klinv v
      join keel.klcust c on c.id = v.custid
      join keel.klship s on s.id = v.shipid
     where (:wanted = '' or locate(:wanted, upper(c.name)) > 0)
       and (:wantAll = 'Y' or v.paid < v.total)
     order by v.id desc
     for read only
     with nc;

  exec sql close invlist;
  exec sql open invlist;
  if sqlcode < 0;
    return sqlProblem('list the invoices');
  endif;
  return fine();
end-proc;

dcl-proc inv_listNext export;
  dcl-pi *n ind;
    inv likeds(inv_t);
  end-pi;

  exec sql fetch invlist into :rec;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  inv = rec;
  return *on;
end-proc;

dcl-proc inv_listClose export;
  exec sql close invlist;
end-proc;

// ---------------------------------------------------------------
dcl-proc inv_agedOpen export;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('V');
  if not result.ok;
    return result;
  endif;

  exec sql declare agedlist cursor with hold for
    with owed as (
      select custid, total - paid as amount,
             days(current date) - days(duedate) as late
        from keel.klinv
       where paid < total)
    select c.id, c.name,
           dec(sum(case when o.late <= 0 then o.amount else 0 end), 15, 2),
           dec(sum(case when o.late between 1 and 30
                        then o.amount else 0 end), 15, 2),
           dec(sum(case when o.late between 31 and 60
                        then o.amount else 0 end), 15, 2),
           dec(sum(case when o.late > 60 then o.amount else 0 end), 15, 2),
           dec(sum(o.amount), 15, 2)
      from owed o
      join keel.klcust c on c.id = o.custid
     group by c.id, c.name
     order by c.name, c.id
     for read only
     with nc;

  exec sql close agedlist;
  exec sql open agedlist;
  if sqlcode < 0;
    return sqlProblem('add up what is owed');
  endif;
  return fine();
end-proc;

dcl-proc inv_agedNext export;
  dcl-pi *n ind;
    aged likeds(aged_t);
  end-pi;

  exec sql fetch agedlist into :old;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  aged = old;
  return *on;
end-proc;

dcl-proc inv_agedClose export;
  exec sql close agedlist;
end-proc;

/copy KEEL/QRPGLESRC,KLRSLT_C
