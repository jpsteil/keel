**free
// Keel: archiving, instead of deleting.  No screens here.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLARCH_H

dcl-ds what_t qualified template;
  right varchar(20);
  table varchar(10);
  key   varchar(6);
  own   ind;                  // it has CHANGEDBY, and no ARCHBY
end-ds;

exec sql set option commit = *none, closqlcsr = *endactgrp, datfmt = *iso,
                    dyndftcol = *yes;

// ---------------------------------------------------------------
dcl-proc whatIs;
  dcl-pi *n likeds(what_t);
    kind varchar(10) const;
  end-pi;
  dcl-ds what likeds(what_t);

  clear what;
  what.key = 'ID';
  select;
    when kind = 'customers';
      what.right = 'customers.archive';
      what.table = 'KLCUST';
      what.own = *on;
    when kind = 'vendors';
      what.right = 'vendors.archive';
      what.table = 'KLVEND';
      what.own = *on;
    when kind = 'items';
      what.right = 'items.archive';
      what.table = 'KLITEM';
      what.own = *on;
    when kind = 'accounts';
      what.right = 'accounts.archive';
      what.table = 'KLACCT';
      what.key = 'ACCTNO';
      what.own = *on;
    when kind = 'moves';
      what.right = 'items.archive';
      what.table = 'KLMOVE';
    when kind = 'orders';
      what.right = 'orders.archive';
      what.table = 'KLORDER';
    when kind = 'shipments';
      what.right = 'shipments.archive';
      what.table = 'KLSHIP';
    when kind = 'invoices';
      what.right = 'invoices.archive';
      what.table = 'KLINV';
    when kind = 'credits';
      what.right = 'invoices.archive';
      what.table = 'KLCRED';
    when kind = 'pos';
      what.right = 'pos.archive';
      what.table = 'KLPO';
    when kind = 'receipts';
      what.right = 'receipts.archive';
      what.table = 'KLRCPT';
    when kind = 'bills';
      what.right = 'bills.archive';
      what.table = 'KLBILL';
    when kind = 'work';
      what.right = 'work.archive';
      what.table = 'KLWORK';
    when kind = 'entries';
      what.right = 'entries.archive';
      what.table = 'KLENTRY';
    when kind = 'units';
      what.right = 'units.archive';
      what.table = 'KLUNIT';
      what.own = *on;
  endsl;
  return what;
end-proc;

// ---------------------------------------------------------------
dcl-proc arch_check export;
  dcl-pi *n likeds(result_t);
    kind    varchar(10) const;
    id      int(10) value;
    archive ind value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds what   likeds(what_t);

  what = whatIs(kind);
  if what.table = '';
    return problem('': 'Keel can''t archive ' + kind + '.');
  endif;
  result = user_may(what.right);
  if not result.ok or not archive;
    return result;
  endif;
  return unfinished(kind: id);
end-proc;

// ---------------------------------------------------------------
// Only what is over and done with can be archived
// ---------------------------------------------------------------
dcl-proc unfinished;
  dcl-pi *n likeds(result_t);
    kind varchar(10) const;
    id   int(10) value;
  end-pi;
  dcl-s left int(10);

  select;
    when kind = 'customers';
      exec sql select count(*) into :left
               from klorder where custid = :id and status in ('O', 'H');
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This customer still has open orders.');
      endif;
      exec sql select count(*) into :left
               from klship s join klorder o on o.id = s.orderid
                left join klinv v on v.shipid = s.id
              where o.custid = :id and v.id is null;
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This customer has shipments that aren''t invoiced yet.');
      endif;
      exec sql select count(*) into :left
               from klinv where custid = :id
                and paid + credited < total;
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This customer still has unpaid invoices.');
      endif;
    when kind = 'vendors';
      exec sql select count(*) into :left
               from klpo where vendid = :id and status = 'O';
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This vendor still has open orders.');
      endif;
      exec sql select count(*) into :left
               from klrcpt s join klpo o on o.id = s.poid
                left join klbill v on v.rcptid = s.id
              where o.vendid = :id and v.id is null;
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This vendor has receipts without a bill.');
      endif;
      exec sql select count(*) into :left
               from klbill where vendid = :id and paid < total;
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This vendor still has unpaid bills.');
      endif;
    when kind = 'items';
      exec sql select count(*) into :left
               from klstock where itemid = :id and onhand > 0;
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'There is still some of this item in stock.');
      endif;
      exec sql select count(*) into :left
               from klordln l join klorder o on o.id = l.orderid
              where l.itemid = :id and l.active = 'Y'
                and o.status in ('O', 'H');
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This item is still on open sales orders.');
      endif;
      exec sql select count(*) into :left
               from klpoln l join klpo o on o.id = l.poid
              where l.itemid = :id and l.active = 'Y' and o.status = 'O';
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This item is still on open purchase orders.');
      endif;
      exec sql select count(*) into :left
               from klwork w where w.status in ('O', 'I')
                and (w.itemid = :id or exists (
                     select 1 from klworkpt p
                      where p.workid = w.id and p.partid = :id));
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This item is still on unfinished work orders.');
      endif;
      exec sql select count(*) into :left
               from klbom b join klitem i on i.id = b.itemid
              where b.partid = :id and b.active = 'Y' and i.active = 'Y';
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This item is still on a parts list.');
      endif;
    when kind = 'accounts';
      exec sql select count(*) into :left
               from klsetac where acctno = :id;
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'Keel itself posts to this account: see company settings.');
      endif;
    when kind = 'orders';
      exec sql select count(*) into :left
               from klorder where id = :id and status in ('O', 'H');
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This order is still open. Ship or cancel it first.');
      endif;
      exec sql select count(*) into :left
               from klship s left join klinv v on v.shipid = s.id
              where s.orderid = :id and v.id is null;
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'A shipment of this order isn''t invoiced yet.');
      endif;
    when kind = 'shipments';
      exec sql select count(*) into :left
               from klship s left join klinv v on v.shipid = s.id
              where s.id = :id and v.id is null;
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This shipment isn''t invoiced yet.');
      endif;
    when kind = 'invoices';
      exec sql select count(*) into :left
               from klinv where id = :id and paid + credited < total;
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This invoice isn''t paid yet.');
      endif;
    when kind = 'pos';
      exec sql select count(*) into :left
               from klpo where id = :id and status = 'O';
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This order is still open. Receive or cancel it first.');
      endif;
      exec sql select count(*) into :left
               from klrcpt s left join klbill v on v.rcptid = s.id
              where s.poid = :id and v.id is null;
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'A receipt of this order has no bill yet.');
      endif;
    when kind = 'receipts';
      exec sql select count(*) into :left
               from klrcpt s left join klbill v on v.rcptid = s.id
              where s.id = :id and v.id is null;
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This receipt has no bill yet.');
      endif;
    when kind = 'bills';
      exec sql select count(*) into :left
               from klbill where id = :id and paid < total;
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This bill isn''t paid yet.');
      endif;
    when kind = 'work';
      exec sql select count(*) into :left
               from klwork where id = :id and status in ('O', 'I');
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'This work order isn''t finished yet.');
      endif;
    when kind = 'units';
      exec sql select count(*) into :left
               from klunit u cross join klitem i
              where u.id = :id and i.active = 'Y'
                and (u.code in (i.unit, i.sellunit, i.buyunit)
                 or exists (select 1 from klitunit x where x.itemid = i.id
                               and x.unit = u.code and x.active = 'Y')
                 or exists (select 1 from klbom b where b.partid = i.id
                               and b.unit = u.code and b.active = 'Y'));
      if sqlcode < 0;
        return sqlProblem('check for unfinished business');
      elseif left > 0;
        return problem('': 'There are still items that use this unit.');
      endif;
  endsl;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc arch_set export;
  dcl-pi *n likeds(result_t);
    kind    varchar(10) const;
    id      int(10) value;
    archive ind value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds what   likeds(what_t);
  dcl-s stmt   varchar(300);
  dcl-s who    varchar(30);
  dcl-s active char(1) inz('Y');

  result = arch_check(kind: id: archive);
  if not result.ok;
    return result;
  endif;
  what = whatIs(kind);
  who = user_current();
  if archive;
    active = 'N';
  endif;

  // The names in this come from whatIs, never from outside
  stmt = 'update ' + what.table + ' set active = ?, ';
  if what.own;
    stmt += 'changedby = ?';
  else;
    stmt += 'archby = ?, archived = current timestamp';
  endif;
  stmt += ' where ' + what.key + ' = ? and active <> ?';
  exec sql prepare archiveit from :stmt;
  if sqlcode < 0;
    return sqlProblem('prepare that');
  endif;
  exec sql execute archiveit using :active, :who, :id, :active;
  if sqlcode < 0;
    return sqlProblem('do that');
  elseif sqlcode = 100;
    if archive;
      return problem('': 'That is archived already, or isn''t there.');
    endif;
    return problem('': 'That isn''t archived, or isn''t there.');
  endif;

  // What belongs to it goes along
  if kind = 'invoices';
    exec sql update klpay set active = :active, archby = :who,
                              archived = current timestamp
              where invid = :id;
    if sqlcode >= 0;
      exec sql update klcred set active = :active, archby = :who,
                                 archived = current timestamp
                where invid = :id;
    endif;
  elseif kind = 'bills';
    exec sql update klvpay set active = :active, archby = :who,
                               archived = current timestamp
              where billid = :id;
  endif;
  if sqlcode < 0;
    return sqlProblem('do that for its payments');
  endif;
  if kind <> 'moves' and kind <> 'credits' and kind <> 'units';
    if archive;
      log_event(kind: id: 'archived');
    else;
      log_event(kind: id: 'restored');
    endif;
  endif;
  return fine();
end-proc;

/copy QRPGLESRC,KLRSLT_C
