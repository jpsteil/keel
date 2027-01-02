**free
// Keel: invoices and payments.  No screens here.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLSET_H
/copy QRPGLESRC,KLACCT_H
/copy QRPGLESRC,KLITEM_H
/copy QRPGLESRC,KLINV_H

dcl-ds rec likeds(inv_t);
dcl-ds old likeds(aged_t);
dcl-ds crd likeds(credit_t);
dcl-s wanted  varchar(40);
dcl-s wantAll char(1);
dcl-s seePrice ind;
dcl-s wantLive char(1);

exec sql set option commit = *chg, closqlcsr = *endactgrp, naming = *sys,
                    datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc inv_get export;
  dcl-pi *n likeds(result_t);
    id  int(10) value;
    inv likeds(inv_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('invoices.see');
  if result.ok;
    result = readInv(id: inv);
  endif;
  if result.ok and not user_can('money.price');
    hideInv(inv);
  endif;
  return result;
end-proc;

// Without the right or the hiding, for use in here
dcl-proc readInv;
  dcl-pi *n likeds(result_t);
    id  int(10) value;
    inv likeds(inv_t);
  end-pi;

  exec sql select v.id, v.custid, c.name, v.shipid, s.orderid, v.invdate,
                  v.duedate, v.goods, v.freight, v.tax, v.total, v.paid,
                  v.credited,
                  coalesce(v.entryid, 0), v.postedby, v.posted
             into :rec
             from klinv v
             join klcust c on c.id = v.custid
             join klship s on s.id = v.shipid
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

dcl-proc hideInv;
  dcl-pi *n;
    inv likeds(inv_t);
  end-pi;

  inv.goods = 0;
  inv.freight = 0;
  inv.tax = 0;
  inv.total = 0;
  inv.paid = 0;
  inv.credited = 0;
end-proc;

// ---------------------------------------------------------------
dcl-proc inv_post export;
  dcl-pi *n likeds(result_t);
    shipid  int(10) value;
    invdate date(*iso) value;
    newId   int(10);
  end-pi;
  dcl-ds result  likeds(result_t);
  dcl-ds company likeds(settings_t);
  dcl-s  orderid int(10);

  newId = 0;
  result = user_may('invoices.add');
  if not result.ok;
    return result;
  elseif invdate < d'2000-01-01' or invdate > %date() + %years(1);
    return problem('invdate': 'Check the date.');
  endif;

  result = set_get(company);
  if not result.ok;
    return result;
  endif;

  clear rec;
  rec.shipid   = shipid;
  rec.invdate  = invdate;
  rec.duedate  = invdate + %days(company.invdays);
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
  log_event('invoices': newId: 'added');
  log_event('shipments': shipid: 'invoice': %char(newId): 'invoices.see');
  exec sql select orderid into :orderid from klship where id = :shipid
             with nc;
  if sqlcode = 0;
    log_event('orders': orderid: 'invoice': %char(newId): 'invoices.see');
  endif;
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
                              from klshipln sl
                              join klordln l
                                on l.orderid = sl.orderid
                               and l.lineno = sl.lineno
                             where sl.shipid = s.id), 0),
                  s.shipdate
             into :rec.custid, :rate, :rec.freight, :rec.orderid,
                  :rec.goods, :shipdate
             from klship s
             join klorder o on o.id = s.orderid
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
    insert into klinv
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
  addLine(lines: count: set_acct('RECEIVABLE'): rec.total);
  addLine(lines: count: set_acct('SALES'): -rec.goods);
  addLine(lines: count: set_acct('FREIGHT'): -rec.freight);
  addLine(lines: count: set_acct('TAX'): -rec.tax);
  result = acct_add(entry: lines: count);
  if not result.ok;
    return result;
  endif;
  rec.entryid = entry.id;
  exec sql update klinv set entryid = :rec.entryid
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

  result = user_may('invoices.pay');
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
  log_event('invoices': id: 'payment': ref);
  log_event('invoices': id: 'amount': %char(amount): 'money.price');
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
  exec sql update klinv set paid = paid + :amount
            where id = :id and
              paid + credited + :amount <= total;
  if sqlcode < 0;
    return sqlProblem('pay the invoice');
  elseif sqlcode = 100;
    result = readInv(id: inv);
    if result.ok;
      result = problem('amount': 'Only ' + %char(inv.total - inv.paid - inv.credited)
                               + ' is still owed.');
    endif;
    return result;
  endif;
  result = readInv(id: inv);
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
  lines(1).acctno = set_acct('CASH');
  lines(1).amount = amount;
  lines(2).acctno = set_acct('RECEIVABLE');
  lines(2).amount = -amount;
  result = acct_add(entry: lines: 2);
  if not result.ok;
    if result.field = 'entrydate';
      result.field = 'paydate';
    endif;
    return result;
  endif;

  who = user_current();
  exec sql insert into klpay
                  (invid, paydate, amount, ref, entryid, postedby)
           values (:id, :paydate, :amount, :note, :entry.id, :who);
  if sqlcode < 0;
    return sqlProblem('save the payment');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
// Take back an invoice, or part of it.  First off what is still owed, and
// the rest is paid back
// ---------------------------------------------------------------
dcl-proc inv_credit export;
  dcl-pi *n likeds(result_t);
    credit likeds(credit_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('invoices.credit');
  if not result.ok;
    return result;
  endif;

  crd = credit;
  crd.id = 0;
  crd.kind = %upper(crd.kind);
  crd.restock = %upper(crd.restock);
  crd.reason = %trim(crd.reason);
  crd.postedby = user_current();
  if crd.kind <> 'V' and crd.kind <> 'C';
    return problem('kind': 'The kind must be V or C.');
  elseif crd.reason = '';
    return problem('reason': 'Type the reason.');
  elseif crd.creddate < d'2000-01-01'
      or crd.creddate > %date() + %years(1);
    return problem('creddate': 'Check the date.');
  elseif crd.restock <> 'Y' and crd.restock <> 'N';
    return problem('restock': 'Goods back in stock must be Y or N.');
  elseif crd.restock = 'Y' and crd.kind = 'C';
    return problem('restock': 'Only a whole invoice can put its goods back. '
                            + 'Count them in instead.');
  elseif crd.kind = 'V' and (crd.goods <> 0 or crd.freight <> 0);
    return problem('goods': 'V voids all of it, so leave the amounts at 0. '
                          + 'Use C for a part.');
  elseif crd.kind = 'C' and crd.goods < 0;
    return problem('goods': 'The amount can''t be below 0.');
  elseif crd.kind = 'C' and crd.freight < 0;
    return problem('freight': 'The freight can''t be below 0.');
  elseif crd.kind = 'C' and crd.goods = 0 and crd.freight = 0;
    return problem('goods': 'Type how much to credit.');
  endif;

  result = writeCredit();
  if result.ok;
    exec sql commit;
    if sqlcode < 0;
      result = sqlProblem('finish the credit note');
    endif;
  endif;
  if not result.ok;
    exec sql rollback;
    return result;
  endif;
  credit = crd;
  log_event('invoices': crd.invid: 'credit': %char(crd.id));
  log_event('invoices': crd.invid: 'credited': %char(crd.total):
            'money.price');
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc writeCredit;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds inv    likeds(inv_t);
  dcl-ds entry  likeds(entry_t);
  dcl-ds lines  likeds(line_t) dim(40);
  dcl-s count    int(10) inz(0);
  dcl-s goods    packed(13: 2);     // credited before this
  dcl-s freight  packed(13: 2);
  dcl-s tax      packed(13: 2);
  dcl-s owed     packed(13: 2);

  // Lock it, so nobody pays or credits it meanwhile
  exec sql update klinv set credited = credited where id = :crd.invid;
  if sqlcode < 0;
    return sqlProblem('lock the invoice');
  endif;
  result = readInv(crd.invid: inv);
  if not result.ok;
    return result;
  elseif crd.creddate < inv.invdate;
    return problem('creddate': 'The date can''t be before the invoice''s.');
  endif;
  exec sql select coalesce(sum(goods), 0), coalesce(sum(freight), 0),
                  coalesce(sum(tax), 0)
             into :goods, :freight, :tax
             from klcred where invid = :crd.invid;
  if sqlcode < 0;
    return sqlProblem('read the credit notes');
  endif;

  if crd.kind = 'V';
    if inv.credited > 0;
      return problem('': 'Part of this invoice is credited already. '
                       + 'Credit the rest instead.');
    elseif inv.total = 0;
      return problem('': 'There is nothing on this invoice to void.');
    endif;
    crd.goods   = inv.goods;
    crd.freight = inv.freight;
    crd.tax     = inv.tax;
  else;
    if crd.goods > inv.goods - goods;
      return problem('goods': 'Only ' + %char(inv.goods - goods)
                            + ' of goods is left to credit.');
    elseif crd.freight > inv.freight - freight;
      return problem('freight': 'Only ' + %char(inv.freight - freight)
                              + ' of freight is left to credit.');
    endif;
    // The last of the goods takes the last of the tax, to the penny
    if crd.goods = inv.goods - goods;
      crd.tax = inv.tax - tax;
    else;
      eval(h) crd.tax = inv.tax * crd.goods / inv.goods;
      if crd.tax > inv.tax - tax;
        crd.tax = inv.tax - tax;
      endif;
    endif;
  endif;
  crd.total = crd.goods + crd.freight + crd.tax;
  owed = inv.total - inv.paid - inv.credited;
  crd.refund = 0;
  if crd.total > owed;
    crd.refund = crd.total - owed;
  endif;

  exec sql update klinv set credited = credited + :crd.total,
                            paid = paid - :crd.refund
            where id = :crd.invid;
  if sqlcode < 0;
    return sqlProblem('credit the invoice');
  endif;
  exec sql select id, posted into :crd.id, :crd.posted from final table (
    insert into klcred
           (invid, kind, creddate, reason, goods, freight, tax, total,
            refund, restock, postedby)
    values (:crd.invid, :crd.kind, :crd.creddate, :crd.reason, :crd.goods,
            :crd.freight, :crd.tax, :crd.total, :crd.refund, :crd.restock,
            :crd.postedby));
  if sqlcode < 0;
    return sqlProblem('save the credit note');
  endif;

  clear entry;
  clear lines;
  entry.entrydate = crd.creddate;
  entry.descr = 'Credit note ' + %char(crd.id) + ', invoice '
              + %char(crd.invid);
  entry.source = 'INVOICE';
  addLine(lines: count: set_acct('RETURNS'): crd.goods);
  addLine(lines: count: set_acct('FREIGHT'): crd.freight);
  addLine(lines: count: set_acct('TAX'): crd.tax);
  addLine(lines: count: set_acct('RECEIVABLE'): crd.refund - crd.total);
  addLine(lines: count: set_acct('CASH'): -crd.refund);
  result = acct_add(entry: lines: count);
  if not result.ok;
    if result.field = 'entrydate';
      result.field = 'creddate';
    endif;
    return result;
  endif;
  crd.entryid = entry.id;
  exec sql update klcred set entryid = :crd.entryid where id = :crd.id;
  if sqlcode < 0;
    return sqlProblem('finish the credit note');
  endif;
  if crd.restock = 'Y';
    return putBack(inv.shipid);
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
// The goods go back in at what they cost when they left
// ---------------------------------------------------------------
dcl-proc putBack;
  dcl-pi *n likeds(result_t);
    shipid int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds back qualified dim(40);
    itemid int(10);
    qty    packed(13: 3);
    value  packed(13: 2);
  end-ds;
  dcl-ds one likeds(back);
  dcl-s count int(10) inz(0);
  dcl-s i     int(10);

  exec sql declare backlist cursor for
    select l.itemid, s.stockqty, s.cost
      from klshipln s
      join klordln l on l.orderid = s.orderid and l.lineno = s.lineno
     where s.shipid = :shipid and s.stockqty > 0
     order by s.lineno
     for read only;
  exec sql open backlist;
  if sqlcode < 0;
    return sqlProblem('read what was shipped');
  endif;
  dow count < 40;
    exec sql fetch backlist into :one;
    if sqlcode <> 0;
      leave;
    endif;
    count += 1;
    back(count) = one;
  enddo;
  exec sql close backlist;

  for i = 1 to count;
    result = item_move(back(i).itemid: 'S': back(i).qty: back(i).value:
                       crd.creddate: 'Credit note ' + %char(crd.id):
                       set_acct('COGS'));
    if not result.ok;
      return result;
    endif;
  endfor;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc inv_credits export;
  dcl-pi *n likeds(result_t);
    invid   int(10) value;
    credits likeds(credit_t) dim(20);
    count   int(10);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s see ind;

  count = 0;
  result = user_may('invoices.see');
  if not result.ok;
    return result;
  endif;
  see = user_can('money.price');

  exec sql declare credlist cursor with hold for
    select id, invid, kind, creddate, reason, goods, freight, tax, total,
           refund, restock, coalesce(entryid, 0), postedby, posted
      from klcred where invid = :invid
     order by id
     for read only
     with nc;
  exec sql close credlist;
  exec sql open credlist;
  if sqlcode < 0;
    return sqlProblem('read the credit notes');
  endif;
  dow count < 20;
    exec sql fetch credlist into :crd;
    if sqlcode <> 0;
      leave;
    endif;
    if not see;
      crd.goods = 0;
      crd.freight = 0;
      crd.tax = 0;
      crd.total = 0;
      crd.refund = 0;
    endif;
    count += 1;
    credits(count) = crd;
  enddo;
  exec sql close credlist;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc inv_listOpen export;
  dcl-pi *n likeds(result_t);
    search varchar(40) const;
    unpaid ind value;
    archived ind value options(*nopass);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('invoices.see');
  if not result.ok;
    return result;
  endif;
  seePrice = user_can('money.price');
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

  exec sql declare invlist cursor with hold for
    select v.id, v.custid, c.name, v.shipid, s.orderid, v.invdate,
           v.duedate, v.goods, v.freight, v.tax, v.total, v.paid,
                  v.credited,
           coalesce(v.entryid, 0), v.postedby, v.posted
      from klinv v
      join klcust c on c.id = v.custid
      join klship s on s.id = v.shipid
     where v.active = :wantLive
       and (:wanted = '' or locate(:wanted, upper(c.name)) > 0)
       and (:wantAll = 'Y' or v.paid + v.credited < v.total)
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
  if not seePrice;
    hideInv(inv);
  endif;
  return *on;
end-proc;

dcl-proc inv_listClose export;
  exec sql close invlist;
end-proc;

// ---------------------------------------------------------------
dcl-proc inv_agedOpen export;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('invoices.see');
  if result.ok;
    result = user_may('money.credit');
  endif;
  if not result.ok;
    return result;
  endif;

  exec sql declare agedlist cursor with hold for
    with owed as (
      select custid, total - paid - credited as amount,
             days(current date) - days(duedate) as late
        from klinv
       where paid + credited < total)
    select c.id, c.name,
           dec(sum(case when o.late <= 0 then o.amount else 0 end), 15, 2),
           dec(sum(case when o.late between 1 and 30
                        then o.amount else 0 end), 15, 2),
           dec(sum(case when o.late between 31 and 60
                        then o.amount else 0 end), 15, 2),
           dec(sum(case when o.late > 60 then o.amount else 0 end), 15, 2),
           dec(sum(o.amount), 15, 2)
      from owed o
      join klcust c on c.id = o.custid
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

/copy QRPGLESRC,KLRSLT_C
