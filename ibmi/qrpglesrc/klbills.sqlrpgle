**free
// Keel: bills from vendors, and paying them.  No screens here.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLSET_H
/copy QRPGLESRC,KLACCT_H
/copy QRPGLESRC,KLBILL_H

dcl-ds rec likeds(bill_t);
dcl-ds old likeds(due_t);
dcl-s wanted  varchar(40);
dcl-s wantAll char(1);
dcl-s seeCost ind;
dcl-s wantLive char(1);

exec sql set option commit = *chg, closqlcsr = *endactgrp, naming = *sys,
                    datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc bill_get export;
  dcl-pi *n likeds(result_t);
    id  int(10) value;
    bill likeds(bill_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('bills.see');
  if result.ok;
    result = readBill(id: bill);
  endif;
  if result.ok and not user_can('money.cost');
    hideBill(bill);
  endif;
  return result;
end-proc;

// Without the right or the hiding, for use in here
dcl-proc readBill;
  dcl-pi *n likeds(result_t);
    id  int(10) value;
    bill likeds(bill_t);
  end-pi;

  exec sql select v.id, v.vendid, c.name, v.rcptid, s.poid, v.vendref,
                  v.billdate, v.duedate, v.goods, v.freight, v.total, v.paid,
                  coalesce(v.entryid, 0), v.postedby, v.posted
             into :rec
             from klbill v
             join klvend c on c.id = v.vendid
             join klrcpt s on s.id = v.rcptid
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

dcl-proc hideBill;
  dcl-pi *n;
    bill likeds(bill_t);
  end-pi;

  bill.goods = 0;
  bill.freight = 0;
  bill.total = 0;
  bill.paid = 0;
end-proc;

// ---------------------------------------------------------------
dcl-proc bill_post export;
  dcl-pi *n likeds(result_t);
    bill likeds(bill_t);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s  poid int(10);

  result = user_may('bills.add');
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
  log_event('bills': rec.id: 'added');
  log_event('receipts': rec.rcptid: 'bill': %char(rec.id): 'bills.see');
  exec sql select poid into :poid from klrcpt where id = :rec.rcptid
             with nc;
  if sqlcode = 0;
    log_event('pos': poid: 'bill': %char(rec.id): 'bills.see');
  endif;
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
                  coalesce((select sum(sl.cost) from klrcptln sl
                             where sl.rcptid = s.id), 0)
             into :rec.vendid, :rec.vendname, :terms, :rec.poid, :expected
             from klrcpt s
             join klpo o on o.id = s.poid
             join klvend c on c.id = o.vendid
            where s.id = :rec.rcptid;
  if sqlcode = 100;
    return problem('': 'There is no receipt ' + %char(rec.rcptid) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the receipt');
  endif;
  exec sql select count(*) into :taken from klbill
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
    insert into klbill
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
  addLine(lines: count: set_acct('UNBILLED'): expected);
  addLine(lines: count: set_acct('PRICEDIFF'): rec.goods - expected);
  addLine(lines: count: set_acct('FREIGHTIN'): rec.freight);
  addLine(lines: count: set_acct('PAYABLE'): -rec.total);
  result = acct_add(entry: lines: count);
  if not result.ok;
    if result.field = 'entrydate';
      result.field = 'billdate';
    endif;
    return result;
  endif;
  rec.entryid = entry.id;
  exec sql update klbill set entryid = :rec.entryid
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

  result = user_may('bills.pay');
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
    return result;
  endif;
  log_event('bills': id: 'payment': ref);
  log_event('bills': id: 'amount': %char(amount): 'money.cost');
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
  exec sql update klbill set paid = paid + :amount
            where id = :id and paid + :amount <= total;
  if sqlcode < 0;
    return sqlProblem('pay the bill');
  elseif sqlcode = 100;
    result = readBill(id: bill);
    if result.ok;
      result = problem('amount': 'Only ' + %char(bill.total - bill.paid)
                               + ' is still owed.');
    endif;
    return result;
  endif;
  result = readBill(id: bill);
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
  lines(1).acctno = set_acct('PAYABLE');
  lines(1).amount = amount;
  lines(2).acctno = set_acct('CASH');
  lines(2).amount = -amount;
  result = acct_add(entry: lines: 2);
  if not result.ok;
    if result.field = 'entrydate';
      result.field = 'paydate';
    endif;
    return result;
  endif;

  who = user_current();
  exec sql insert into klvpay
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
    archived ind value options(*nopass);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('bills.see');
  if not result.ok;
    return result;
  endif;
  seeCost = user_can('money.cost');
  wantLive = 'Y';
  if %parms >= 3;
    if archived;
      wantLive = 'N';
    endif;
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
      from klbill v
      join klvend c on c.id = v.vendid
      join klrcpt s on s.id = v.rcptid
     where v.active = :wantLive
       and (:wanted = '' or locate(:wanted, upper(c.name)) > 0)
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
  if not seeCost;
    hideBill(bill);
  endif;
  return *on;
end-proc;

dcl-proc bill_listClose export;
  exec sql close billlist;
end-proc;

// ---------------------------------------------------------------
dcl-proc bill_agedOpen export;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('bills.see');
  if result.ok;
    result = user_may('money.cost');
  endif;
  if not result.ok;
    return result;
  endif;

  exec sql declare oldbills cursor with hold for
    with owed as (
      select vendid, total - paid as amount,
             days(current date) - days(duedate) as late
        from klbill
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
      join klvend c on c.id = o.vendid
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
    aged likeds(due_t);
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

/copy QRPGLESRC,KLRSLT_C
