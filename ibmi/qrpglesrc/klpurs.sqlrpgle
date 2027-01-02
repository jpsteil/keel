**free
// Keel: purchase orders and their receipts.  No screens here.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLSET_H
/copy QRPGLESRC,KLACCT_H
/copy QRPGLESRC,KLUNIT_H
/copy QRPGLESRC,KLITEM_H
/copy QRPGLESRC,KLPUR_H

dcl-ds ord likeds(po_t);
dcl-ds lin likeds(poline_t);
dcl-ds shp likeds(rcpt_t);
dcl-s wanted     varchar(40);
dcl-s wantStatus char(1);
dcl-s wantAll    char(1);
dcl-s seeCost    ind;
dcl-s wantLive   char(1);

exec sql set option commit = *chg, closqlcsr = *endactgrp, naming = *sys,
                    datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc po_get export;
  dcl-pi *n likeds(result_t);
    id    int(10) value;
    po    likeds(po_t);
    lines likeds(poline_t) dim(40);
    count int(10);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s i int(10);

  count = 0;
  result = user_may('pos.see');
  if result.ok;
    result = readPo(id: po: lines: count);
  endif;
  if result.ok and not user_can('money.cost');
    po.total = 0;
    for i = 1 to count;
      lines(i).cost = 0;
    endfor;
  endif;
  return result;
end-proc;

// Without the right or the hiding, for use in here
dcl-proc readPo;
  dcl-pi *n likeds(result_t);
    id    int(10) value;
    po    likeds(po_t);
    lines likeds(poline_t) dim(40);
    count int(10);
  end-pi;
  dcl-ds result likeds(result_t);

  count = 0;
  exec sql select o.id, o.vendid, c.name, o.orderdate, o.vendref,
                  o.status,
                  coalesce((select sum(dec(round(l.qty * l.cost, 2), 13, 2))
                              from klpoln l
                             where l.poid = o.id and l.active = 'Y'), 0),
                  o.changedby, o.changed
             into :ord
             from klpo o
             join klvend c on c.id = o.vendid
            where o.id = :id
             with nc;
  if sqlcode = 100;
    return problem('': 'There is no order ' + %char(id) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the order');
  endif;

  exec sql declare polines cursor with hold for
    select l.itemid, i.sku, i.name, l.qty, l.cost, l.received,
           l.unit, l.num, l.den
      from klpoln l join klitem i on i.id = l.itemid
     where l.poid = :id and l.active = 'Y'
     order by l.lineno
     for read only
     with nc;

  exec sql close polines;
  exec sql open polines;
  if sqlcode < 0;
    return sqlProblem('read the lines');
  endif;
  dow count < PO_MAXLINES;
    exec sql fetch polines into :lin;
    if sqlcode < 0;
      result = sqlProblem('read the lines');
      exec sql close polines;
      return result;
    elseif sqlcode = 100;
      leave;
    endif;
    count += 1;
    lines(count) = lin;
  enddo;
  exec sql close polines;

  po = ord;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc po_check export;
  dcl-pi *n likeds(result_t);
    po    likeds(po_t);
    lines likeds(poline_t) dim(40);
    count int(10) value;
  end-pi;
  dcl-ds first  likeds(result_t);
  dcl-ds result likeds(result_t);
  dcl-ds item   likeds(item_t);
  dcl-s i      int(10);
  dcl-s id     int(10);
  dcl-s name   varchar(40);
  dcl-s active char(1);
  dcl-s amount packed(13: 2);
  dcl-s total  packed(15: 2) inz(0);
  dcl-s stock  packed(19: 6);

  if po.id = 0;
    first = user_may('pos.add');
  else;
    first = user_may('pos.change');
  endif;
  if not first.ok;
    return first;
  elseif count < 0 or count > PO_MAXLINES;
    return problem('': 'An order can have up to '
                     + %char(PO_MAXLINES) + ' lines.');
  endif;

  po.vendref = %trim(po.vendref);
  po.vendname = '';
  id = po.vendid;
  exec sql select name, active into :name, :active
             from klvend where id = :id
             with nc;
  if sqlcode < 0;
    return sqlProblem('check the vendor');
  elseif sqlcode = 100;
    first = problem('vendid': 'There is no such vendor. Press F4 for '
                            + 'a list.');
  else;
    po.vendname = name;
    if active <> 'Y';
      first = problem('vendid': 'That vendor is not active.');
    endif;
  endif;
  if first.ok and (po.orderdate < d'2000-01-01'
                or po.orderdate > %date() + %years(1));
    first = problem('orderdate': 'Check the date.');
  endif;

  for i = 1 to count;
    lines(i).name = '';
    result = item_find(lines(i).sku: item);
    if result.ok;
      lines(i).itemid = item.id;
      lines(i).sku = item.sku;
      lines(i).name = item.name;
      if item.active <> 'Y';
        result = problem('': 'Item ' + item.sku + ' is not active.');
      elseif lines(i).qty <= 0;
        result = problem('': 'Type a quantity above 0.');
      elseif lines(i).cost < 0;
        result = problem('': 'The %s can''t be below 0.');
      else;
        result = unit_factor(item.id: lines(i).unit: lines(i).num:
                             lines(i).den);
        if result.ok;
          result = unit_convert(lines(i).qty: lines(i).num: lines(i).den:
                                3: stock);
        endif;
        if result.ok and stock = 0;
          result = problem('': 'That is too little to count in '
                             + item.unit + '.');
        elseif result.ok and stock > 9999999999.999;
          result = problem('': 'That quantity is too large.');
        endif;
      endif;
      if result.ok;
        monitor;
          eval(h) amount = lines(i).qty * lines(i).cost;
          total += amount;
        on-error;
          result = problem('': 'That line''s total is too large.');
        endmon;
      endif;
    endif;
    if not result.ok and first.ok;
      first = problem('line' + %char(i): result.message);
    endif;
  endfor;

  if not first.ok;
    return first;
  elseif count = 0;
    return problem('': 'An order needs at least one line.');
  elseif total > 999999999.99;
    return problem('': 'The total is too large.');
  endif;
  po.total = total;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc po_save export;
  dcl-pi *n likeds(result_t);
    po    likeds(po_t);
    lines likeds(poline_t) dim(40);
    count int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);

  result = po_check(po: lines: count);
  if not result.ok;
    return result;
  endif;

  ord = po;
  log_start('pos': ord.id);
  result = writeOrder(lines: count);
  if result.ok;
    exec sql commit;
    if sqlcode < 0;
      result = sqlProblem('finish the order');
    endif;
  endif;
  if not result.ok;
    exec sql rollback;
    return result;
  endif;
  log_save('pos': ord.id);
  return po_get(ord.id: po: lines: count);
end-proc;

// ---------------------------------------------------------------
dcl-proc writeOrder;
  dcl-pi *n likeds(result_t);
    lines likeds(poline_t) dim(40);
    count int(10) value;
  end-pi;
  dcl-s i       int(10);
  dcl-s last    int(10) inz(0);
  dcl-s received int(10);

  ord.changedby = user_current();

  if ord.id = 0;
    exec sql select id into :ord.id from final table (
      insert into klpo
             (vendid, orderdate, vendref, changedby)
      values (:ord.vendid, :ord.orderdate, :ord.vendref, :ord.changedby));
    if sqlcode < 0;
      return sqlProblem('save the order');
    endif;
  else;
    exec sql update klpo
                set vendid = :ord.vendid, orderdate = :ord.orderdate,
                    vendref = :ord.vendref, changedby = :ord.changedby
              where id = :ord.id and changed = :ord.changed
                and status = 'O';
    if sqlcode = 100;
      return problem('': 'This order was changed, received or cancelled. '
                       + 'Open it again.');
    elseif sqlcode < 0;
      return sqlProblem('save the order');
    endif;
    exec sql select count(*) into :received from klpoln
              where poid = :ord.id and received > 0;
    if sqlcode < 0;
      return sqlProblem('check the receipts');
    elseif received > 0;
      return problem('': 'Part of this order has been received, '
                       + 'so it can''t be changed.');
    endif;
    // The old lines stay, archived, out of the way of the new numbers
    exec sql select greatest(coalesce(max(lineno), 0), 40)
               into :last from klpoln
              where poid = :ord.id;
    if sqlcode >= 0;
      exec sql update klpoln set active = 'N', lineno = lineno + :last
                where poid = :ord.id and active = 'Y';
    endif;
    if sqlcode < 0;
      return sqlProblem('replace the lines');
    endif;
  endif;

  for i = 1 to count;
    lin = lines(i);
    exec sql insert into klpoln
                    (poid, lineno, itemid, qty, cost, unit, num, den)
             values (:ord.id, :i, :lin.itemid, :lin.qty, :lin.cost,
                     :lin.unit, :lin.num, :lin.den);
    if sqlcode < 0;
      return sqlProblem('save the lines');
    endif;
  endfor;
  if last > 0;
    return logLines(last);
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
// What changed in the lines, for the log.  The ones just replaced have
// numbers above last.  An item's lines in one unit count as one
// ---------------------------------------------------------------
dcl-proc logLines;
  dcl-pi *n likeds(result_t);
    last int(10) value;
  end-pi;

  exec sql
    insert into kllog (kind, recid, field, about, oldval, newval, needs,
                       whoby, logged)
    with was as (select itemid, unit, sum(qty) as qty, max(cost) as cost
                   from klpoln
                  where poid = :ord.id and active = 'N' and lineno > :last
                  group by itemid, unit),
         now as (select itemid, unit, sum(qty) as qty, max(cost) as cost
                   from klpoln
                  where poid = :ord.id and active = 'Y'
                  group by itemid, unit),
         diff as (select coalesce(n.itemid, w.itemid) as itemid,
                         coalesce(n.unit, w.unit) as unit,
                         coalesce(w.qty, 0) as wasqty,
                         coalesce(n.qty, 0) as nowqty,
                         w.cost as wascost, n.cost as nowcost
                    from was w full join now n
                      on n.itemid = w.itemid and n.unit = w.unit)
    select 'pos', :ord.id, 'qty',
           i.sku concat case when d.unit = i.unit then ''
                             else ' ' concat d.unit end, varchar(d.wasqty),
           varchar(d.nowqty), '', :ord.changedby,
           current timestamp - current timezone
      from diff d join klitem i on i.id = d.itemid
     where d.wasqty <> d.nowqty
    union all
    select 'pos', :ord.id, 'cost',
           i.sku concat case when d.unit = i.unit then ''
                             else ' ' concat d.unit end, varchar(d.wascost),
           varchar(d.nowcost), 'money.cost', :ord.changedby,
           current timestamp - current timezone
      from diff d join klitem i on i.id = d.itemid
     where d.wascost <> d.nowcost;
  if sqlcode < 0;
    return sqlProblem('log the change');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc po_cancel export;
  dcl-pi *n likeds(result_t);
    id int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s who varchar(30);

  result = user_may('pos.cancel');
  if not result.ok;
    return result;
  endif;
  who = user_current();
  log_start('pos': id);

  // Partly received, it counts as received, and the rest is dropped
  exec sql update klpo o
              set changedby = :who,
                  status = case when
                             (select count(*) from klpoln l
                               where l.poid = o.id and l.received > 0) > 0
                           then 'R' else 'X' end
            where o.id = :id and o.status = 'O'
             with nc;
  if sqlcode = 100;
    return problem('': 'Only an open order can be cancelled.');
  elseif sqlcode < 0;
    return sqlProblem('cancel the order');
  endif;
  log_save('pos': id);
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc po_listOpen export;
  dcl-pi *n likeds(result_t);
    search varchar(40) const;
    status char(1) value;
    archived ind value options(*nopass);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('pos.see');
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
  wantStatus = status;

  exec sql declare polist cursor with hold for
    select o.id, o.vendid, c.name, o.orderdate, o.vendref,
           o.status,
           coalesce((select sum(dec(round(l.qty * l.cost, 2), 13, 2))
                       from klpoln l
                      where l.poid = o.id and l.active = 'Y'), 0),
           o.changedby, o.changed
      from klpo o
      join klvend c on c.id = o.vendid
     where o.active = :wantLive
       and (:wanted = '' or locate(:wanted, upper(c.name)) > 0)
       and (:wantStatus = ' ' or o.status = :wantStatus)
     order by o.id desc
     for read only
     with nc;

  exec sql close polist;
  exec sql open polist;
  if sqlcode < 0;
    return sqlProblem('list the orders');
  endif;
  return fine();
end-proc;

dcl-proc po_listNext export;
  dcl-pi *n ind;
    po    likeds(po_t);
  end-pi;

  exec sql fetch polist into :ord;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  po = ord;
  if not seeCost;
    po.total = 0;
  endif;
  return *on;
end-proc;

dcl-proc po_listClose export;
  exec sql close polist;
end-proc;

// ---------------------------------------------------------------
dcl-proc rcpt_post export;
  dcl-pi *n likeds(result_t);
    rcpt likeds(rcpt_t);
    qtys packed(13: 3) dim(40);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('pos.receive');
  if not result.ok;
    return result;
  elseif rcpt.rcptdate < d'2000-01-01'
      or rcpt.rcptdate > %date() + %years(1);
    return problem('rcptdate': 'Check the date.');
  endif;

  shp = rcpt;
  shp.id = 0;
  shp.slip = %trim(shp.slip);
  shp.receivedby = user_current();
  log_start('pos': shp.poid);
  result = writeReceipt(qtys);
  if result.ok;
    exec sql commit;
    if sqlcode < 0;
      result = sqlProblem('finish the receipt');
    endif;
  endif;
  if not result.ok;
    exec sql rollback;
    return result;
  endif;
  log_event('receipts': shp.id: 'added');
  log_event('pos': shp.poid: 'receipt': %char(shp.id): 'receipts.see');
  log_save('pos': shp.poid);
  rcpt = shp;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc writeReceipt;
  dcl-pi *n likeds(result_t);
    qtys packed(13: 3) dim(40);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds po     likeds(po_t);
  dcl-ds lines  likeds(poline_t) dim(40);
  dcl-s count int(10);
  dcl-s i     int(10);
  dcl-s some  ind inz(*off);
  dcl-s left  int(10);
  dcl-s qty   packed(13: 3);
  dcl-s value packed(13: 2);
  dcl-s stock packed(13: 3);
  dcl-s who   varchar(30);

  // Lock the order first, so nobody else receives or changes it meanwhile
  who = shp.receivedby;
  exec sql update klpo set changedby = :who
            where id = :shp.poid and status = 'O';
  if sqlcode = 100;
    return problem('': 'Only an open order can be received.');
  elseif sqlcode < 0;
    return sqlProblem('lock the order');
  endif;
  result = readPo(shp.poid: po: lines: count);
  if not result.ok;
    return result;
  endif;
  shp.vendname = po.vendname;

  for i = 1 to count;
    if qtys(i) < 0;
      return problem('line' + %char(i): 'A quantity can''t be below 0.');
    elseif qtys(i) > lines(i).qty - lines(i).received;
      return problem('line' + %char(i): 'Only '
             + %char(lines(i).qty - lines(i).received) + ' of '
             + lines(i).sku + ' are left to receive.');
    elseif qtys(i) > 0;
      some = *on;
    endif;
  endfor;
  if not some;
    return problem('': 'Type how many were received.');
  endif;

  exec sql select id, received into :shp.id, :shp.received from final table (
    insert into klrcpt
           (poid, rcptdate, slip, receivedby)
    values (:shp.poid, :shp.rcptdate, :shp.slip, :shp.receivedby));
  if sqlcode < 0;
    return sqlProblem('save the receipt');
  endif;

  for i = 1 to count;
    qty = qtys(i);
    if qty = 0;
      iter;
    endif;
    monitor;
      eval(h) value = qty * lines(i).cost;
    on-error;
      return problem('line' + %char(i): 'That value is too large.');
    endmon;
    result = inStock(lines(i): qty: stock);
    if result.ok and stock = 0;
      result = problem('': 'That is too little to count in stock.');
    endif;
    if not result.ok;
      return problem('line' + %char(i): result.message);
    endif;
    result = item_move(lines(i).itemid: 'R': stock: value: shp.rcptdate:
                       'Receipt ' + %char(shp.id): set_acct('UNBILLED'));
    if not result.ok;
      return problem('line' + %char(i): result.message);
    endif;
    exec sql insert into klrcptln (rcptid, poid, lineno, qty, cost,
                                   stockqty)
             values (:shp.id, :shp.poid, :i, :qty, :value,
                     :stock);
    if sqlcode < 0;
      return sqlProblem('save the lines');
    endif;
    exec sql update klpoln set received = received + :qty
              where poid = :shp.poid and lineno = :i;
    if sqlcode < 0;
      return sqlProblem('change the order');
    endif;
  endfor;

  exec sql select count(*) into :left from klpoln
            where poid = :shp.poid and active = 'Y'
              and received < qty;
  if sqlcode < 0;
    return sqlProblem('check the order');
  elseif left = 0;
    exec sql update klpo set status = 'R'
              where id = :shp.poid;
    if sqlcode < 0;
      return sqlProblem('close the order');
    endif;
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
// What the next qty of a line is in the item's own unit.  It is worked out
// from all that has come, so that the parts add up to the whole
// ---------------------------------------------------------------
dcl-proc inStock;
  dcl-pi *n likeds(result_t);
    line  likeds(poline_t) const;
    qty   packed(13: 3) value;
    stock packed(13: 3);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s before packed(19: 6);
  dcl-s after  packed(19: 6);

  stock = 0;
  result = unit_convert(line.received: line.num: line.den: 3: before);
  if result.ok;
    result = unit_convert(line.received + qty: line.num: line.den: 3: after);
  endif;
  if result.ok;
    stock = after - before;
  endif;
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc rcpt_get export;
  dcl-pi *n likeds(result_t);
    id    int(10) value;
    rcpt  likeds(rcpt_t);
    lines likeds(poline_t) dim(40);
    count int(10);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s i int(10);

  count = 0;
  result = user_may('receipts.see');
  if result.ok;
    result = readRcpt(id: rcpt: lines: count);
  endif;
  if result.ok and not user_can('money.cost');
    rcpt.goods = 0;
    for i = 1 to count;
      lines(i).cost = 0;
    endfor;
  endif;
  return result;
end-proc;

// Without the right or the hiding, for use in here
dcl-proc readRcpt;
  dcl-pi *n likeds(result_t);
    id    int(10) value;
    rcpt  likeds(rcpt_t);
    lines likeds(poline_t) dim(40);
    count int(10);
  end-pi;
  dcl-ds result likeds(result_t);

  count = 0;
  exec sql select s.id, s.poid, c.name, s.rcptdate, s.slip,
                  coalesce((select sum(sl.cost) from klrcptln sl
                            where sl.rcptid = s.id), 0),
                  coalesce(v.id, 0), s.receivedby, s.received
             into :shp
             from klrcpt s
             join klpo o on o.id = s.poid
             join klvend c on c.id = o.vendid
             left join klbill v on v.rcptid = s.id
            where s.id = :id
             with nc;
  if sqlcode = 100;
    return problem('': 'There is no receipt ' + %char(id) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the receipt');
  endif;

  exec sql declare rcptlines cursor with hold for
    select l.itemid, i.sku, i.name, sl.qty, l.cost, l.received,
           l.unit, l.num, l.den
      from klrcptln sl
      join klpoln l on l.poid = sl.poid
                            and l.lineno = sl.lineno
      join klitem i on i.id = l.itemid
     where sl.rcptid = :id
     order by sl.lineno
     for read only
     with nc;

  exec sql close rcptlines;
  exec sql open rcptlines;
  if sqlcode < 0;
    return sqlProblem('read the lines');
  endif;
  dow count < PO_MAXLINES;
    exec sql fetch rcptlines into :lin;
    if sqlcode < 0;
      result = sqlProblem('read the lines');
      exec sql close rcptlines;
      return result;
    elseif sqlcode = 100;
      leave;
    endif;
    count += 1;
    lines(count) = lin;
  enddo;
  exec sql close rcptlines;

  rcpt = shp;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc rcpt_listOpen export;
  dcl-pi *n likeds(result_t);
    toBill ind value;
    archived ind value options(*nopass);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('receipts.see');
  if not result.ok;
    return result;
  endif;
  seeCost = user_can('money.cost');
  wantLive = 'Y';
  if %parms >= 2;
    if archived;
      wantLive = 'N';
    endif;
  endif;
  wantAll = 'Y';
  if toBill;
    wantAll = 'N';
  endif;

  exec sql declare rcptlist cursor with hold for
    select s.id, s.poid, c.name, s.rcptdate, s.slip,
           coalesce((select sum(sl.cost) from klrcptln sl
                     where sl.rcptid = s.id), 0),
           coalesce(v.id, 0), s.receivedby, s.received
      from klrcpt s
      join klpo o on o.id = s.poid
      join klvend c on c.id = o.vendid
      left join klbill v on v.rcptid = s.id
     where s.active = :wantLive
       and (:wantAll = 'Y' or v.id is null)
     order by s.id desc
     for read only
     with nc;

  exec sql close rcptlist;
  exec sql open rcptlist;
  if sqlcode < 0;
    return sqlProblem('list the receipts');
  endif;
  return fine();
end-proc;

dcl-proc rcpt_listNext export;
  dcl-pi *n ind;
    rcpt likeds(rcpt_t);
  end-pi;

  exec sql fetch rcptlist into :shp;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  rcpt = shp;
  if not seeCost;
    rcpt.goods = 0;
  endif;
  return *on;
end-proc;

dcl-proc rcpt_listClose export;
  exec sql close rcptlist;
end-proc;

/copy QRPGLESRC,KLRSLT_C
