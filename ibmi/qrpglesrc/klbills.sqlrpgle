**free
// Keel: bills from vendors, and paying them.  No screens here.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy KEEL/QRPGLESRC,KLCOMM_H
/copy KEEL/QRPGLESRC,KLUSER_H
/copy KEEL/QRPGLESRC,KLACCT_H
/copy KEEL/QRPGLESRC,KLBILL_H

dcl-ds rec likeds(bill_t);
dcl-ds old likeds(aged_t);
dcl-s wanted  varchar(40);
dcl-s wantAll char(1);

exec sql set option commit = *chg, closqlcsr = *endactgrp, datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc bill_get export;
  dcl-pi *n likeds(result_t);
    id  int(10) value;
    bill likeds(bill_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('V');
  if not result.ok;
    return result;
  endif;

  exec sql select v.id, v.vendid, c.name, v.rcptid, s.poid, v.vendref,
                  v.billdate, v.duedate, v.goods, v.freight, v.total, v.paid,
                  coalesce(v.entryid, 0), v.postedby, v.posted
             into :rec
             from keel.klbill v
             join keel.klvend c on c.id = v.vendid
             join keel.klrcpt s on s.id = v.rcptid
            where v.id = :id
             with nc;
  if sqlcode = 100;
    return problem('': 'There is no bill ' + %char(id) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the bill');
  endif;

  bill = rec;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc bill_post export;
  dcl-pi *n likeds(result_t);
    bill likeds(bill_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('C');
  if not result.ok;
    return result;
  endif;

  rec = bill;
  rec.id = 0;
  rec.vendref  = %trim(rec.vendref);
  rec.postedby = user_current();
  if rec.vendref = '';
    return problem('vendref': 'Type the number on the vendor''s bill.');
  elseif rec.billdate < d'2000-01-01'
      or rec.billdate > %date() + %years(1);
    return problem('billdate': 'Check the date.');
  elseif rec.goods < 0;
    return problem('goods': 'The amount can''t be below 0.');
  elseif rec.freight < 0;
    return problem('freight': 'The freight can''t be below 0.');
  elseif rec.goods + rec.freight = 0;
    return problem('goods': 'Type what the bill is for.');
  elseif rec.goods + rec.freight > 999999999.99;
    return problem('goods': 'That amount is too large.');
  endif;

  result = writeBill();
  if result.ok;
    exec sql commit;
    if sqlcode < 0;
      result = sqlProblem('finish the bill');
    endif;
  endif;
  if not result.ok;
    exec sql rollback;
    return result;
  endif;
  bill = rec;
  return fine();
end-proc;

// ---------------------------------------------------------------
// The goods were put in stock at the order's costs, against account
// ACCT_UNBILLED.  This clears that, and what the bill has over or under
// goes to ACCT_PRICEDIFF
// ---------------------------------------------------------------
dcl-proc writeBill;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds entry  likeds(entry_t);
  dcl-ds lines  likeds(line_t) dim(40);
  dcl-s count    int(10) inz(0);
  dcl-s terms    int(10);
  dcl-s taken    int(10);
  dcl-s expected packed(13: 2);

  exec sql select o.vendid, c.name, c.terms, s.poid,
                  coalesce((select sum(sl.cost) from keel.klrcptln sl
                             where sl.rcptid = s.id), 0)
             into :rec.vendid, :rec.vendname, :terms, :rec.poid, :expected
             from keel.klrcpt s
             join keel.klpo o on o.id = s.poid
             join keel.klvend c on c.id = o.vendid
            where s.id = :rec.rcptid;
  if sqlcode = 100;
    return problem('': 'There is no receipt ' + %char(rec.rcptid) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the receipt');
  endif;
  exec sql select count(*) into :taken from keel.klbill
            where vendid = :rec.vendid and vendref = :rec.vendref;
  if sqlcode < 0;
    return sqlProblem('check the bill number');
  elseif taken > 0;
    return problem('vendref': 'Bill ' + rec.vendref + ' from this vendor '
                            + 'is already here.');
  endif;
  rec.duedate = rec.billdate + %days(terms);
  rec.total = rec.goods + rec.freight;

  exec sql select id into :rec.id from final table (
    insert into keel.klbill
           (vendid, rcptid, vendref, billdate, duedate, goods, freight,
            total, postedby)
    values (:rec.vendid, :rec.rcptid, :rec.vendref, :rec.billdate,
            :rec.duedate, :rec.goods, :rec.freight, :rec.total,
            :rec.postedby));
  if sqlcode = -803;
    return problem('': 'Receipt ' + %char(rec.rcptid)
                     + ' already has a bill.');
  elseif sqlcode < 0;
    return sqlProblem('save the bill');
  endif;

  clear entry;
  clear lines;
  entry.entrydate = rec.billdate;
  entry.descr = 'Bill ' + %char(rec.id) + ', ' + rec.vendref;
  entry.source = 'BILL';
  addLine(lines: count: ACCT_UNBILLED: expected);
  addLine(lines: count: ACCT_PRICEDIFF: rec.goods - expected);
  addLine(lines: count: ACCT_FREIGHTIN: rec.freight);
  addLine(lines: count: ACCT_PAYABLE: -rec.total);
  result = acct_add(entry: lines: count);
  if not result.ok;
    if result.field = 'entrydate';
      result.field = 'billdate';
    endif;
    return result;
  endif;
  rec.entryid = entry.id;
  exec sql update keel.klbill set entryid = :rec.entryid
            where id = :rec.id;
  if sqlcode < 0;
    return sqlProblem('finish the bill');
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
dcl-proc bill_pay export;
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
  dcl-ds bill    likeds(bill_t);
  dcl-ds entry  likeds(entry_t);
  dcl-ds lines  likeds(line_t) dim(40);
  dcl-s who  varchar(30);
  dcl-s note varchar(20);

  // Only up to what is owed, even if two people pay it at once
  exec sql update keel.klbill set paid = paid + :amount
            where id = :id and paid + :amount <= total;
  if sqlcode < 0;
    return sqlProblem('pay the bill');
  elseif sqlcode = 100;
    result = bill_get(id: bill);
    if result.ok;
      result = problem('amount': 'Only ' + %char(bill.total - bill.paid)
                               + ' is still owed.');
    endif;
    return result;
  endif;
  result = bill_get(id: bill);
  if not result.ok;
    return result;
  elseif paydate < bill.billdate;
    return problem('paydate': 'The date can''t be before the bill''s.');
  endif;

  note = %trim(ref);
  clear entry;
  clear lines;
  entry.entrydate = paydate;
  entry.descr = 'Paid bill ' + %char(id);
  if note <> '';
    entry.descr += ', ' + note;
  endif;
  entry.source = 'BILL';
  lines(1).acctno = ACCT_PAYABLE;
  lines(1).amount = amount;
  lines(2).acctno = ACCT_CASH;
  lines(2).amount = -amount;
  result = acct_add(entry: lines: 2);
  if not result.ok;
    if result.field = 'entrydate';
      result.field = 'paydate';
    endif;
    return result;
  endif;

  who = user_current();
  exec sql insert into keel.klvpay
                  (billid, paydate, amount, ref, entryid, postedby)
           values (:id, :paydate, :amount, :note, :entry.id, :who);
  if sqlcode < 0;
    return sqlProblem('save the payment');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc bill_listOpen export;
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

  exec sql declare billlist cursor with hold for
    select v.id, v.vendid, c.name, v.rcptid, s.poid, v.vendref,
           v.billdate, v.duedate, v.goods, v.freight, v.total, v.paid,
           coalesce(v.entryid, 0), v.postedby, v.posted
      from keel.klbill v
      join keel.klvend c on c.id = v.vendid
      join keel.klrcpt s on s.id = v.rcptid
     where (:wanted = '' or locate(:wanted, upper(c.name)) > 0)
       and (:wantAll = 'Y' or v.paid < v.total)
     order by v.id desc
     for read only
     with nc;

  exec sql close billlist;
  exec sql open billlist;
  if sqlcode < 0;
    return sqlProblem('list the bills');
  endif;
  return fine();
end-proc;

dcl-proc bill_listNext export;
  dcl-pi *n ind;
    bill likeds(bill_t);
  end-pi;

  exec sql fetch billlist into :rec;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  bill = rec;
  return *on;
end-proc;

dcl-proc bill_listClose export;
  exec sql close billlist;
end-proc;

// ---------------------------------------------------------------
dcl-proc bill_agedOpen export;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('V');
  if not result.ok;
    return result;
  endif;

  exec sql declare oldbills cursor with hold for
    with owed as (
      select vendid, total - paid as amount,
             days(current date) - days(duedate) as late
        from keel.klbill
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
      join keel.klvend c on c.id = o.vendid
     group by c.id, c.name
     order by c.name, c.id
     for read only
     with nc;

  exec sql close oldbills;
  exec sql open oldbills;
  if sqlcode < 0;
    return sqlProblem('add up what is owed');
  endif;
  return fine();
end-proc;

dcl-proc bill_agedNext export;
  dcl-pi *n ind;
    aged likeds(aged_t);
  end-pi;

  exec sql fetch oldbills into :old;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  aged = old;
  return *on;
end-proc;

dcl-proc bill_agedClose export;
  exec sql close oldbills;
end-proc;

/copy KEEL/QRPGLESRC,KLRSLT_C
