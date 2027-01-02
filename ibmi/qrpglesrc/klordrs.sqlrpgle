**free
// Keel: sales orders and their shipments.  No screens here.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLSET_H
/copy QRPGLESRC,KLACCT_H
/copy QRPGLESRC,KLUNIT_H
/copy QRPGLESRC,KLITEM_H
/copy QRPGLESRC,KLORDR_H

dcl-ds ord likeds(order_t);
dcl-ds lin likeds(ordline_t);
dcl-ds shp likeds(ship_t);
dcl-s wanted     varchar(40);
dcl-s wantStatus char(1);
dcl-s wantAll    char(1);
dcl-s seePrice   ind;
dcl-s wantLive   char(1);

exec sql set option commit = *chg, closqlcsr = *endactgrp, naming = *sys,
                    datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc order_get export;
  dcl-pi *n likeds(result_t);
    id    int(10) value;
    order likeds(order_t);
    lines likeds(ordline_t) dim(40);
    count int(10);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s i int(10);

  count = 0;
  result = user_may('orders.see');
  if result.ok;
    result = readOrder(id: order: lines: count);
  endif;
  if result.ok and not user_can('money.price');
    order.total = 0;
    for i = 1 to count;
      lines(i).price = 0;
    endfor;
  endif;
  return result;
end-proc;

// Without the right or the hiding, for use in here
dcl-proc readOrder;
  dcl-pi *n likeds(result_t);
    id    int(10) value;
    order likeds(order_t);
    lines likeds(ordline_t) dim(40);
    count int(10);
  end-pi;
  dcl-ds result likeds(result_t);

  count = 0;
  exec sql select o.id, o.custid, c.name, o.orderdate, o.ponumber,
                  o.status, o.taxrate,
                  coalesce((select sum(dec(round(l.qty * l.price, 2), 13, 2))
                              from klordln l
                             where l.orderid = o.id and l.active = 'Y'), 0),
                  o.changedby, o.changed
             into :ord
             from klorder o
             join klcust c on c.id = o.custid
            where o.id = :id
             with nc;
  if sqlcode = 100;
    return problem('': 'There is no order ' + %char(id) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the order');
  endif;

  exec sql declare ordlines cursor with hold for
    select l.itemid, i.sku, i.name, l.qty, l.price, l.shipped,
           l.unit, l.num, l.den
      from klordln l join klitem i on i.id = l.itemid
     where l.orderid = :id and l.active = 'Y'
     order by l.lineno
     for read only
     with nc;

  exec sql close ordlines;
  exec sql open ordlines;
  if sqlcode < 0;
    return sqlProblem('read the lines');
  endif;
  dow count < ORDER_MAXLINES;
    exec sql fetch ordlines into :lin;
    if sqlcode < 0;
      result = sqlProblem('read the lines');
      exec sql close ordlines;
      return result;
    elseif sqlcode = 100;
      leave;
    endif;
    count += 1;
    lines(count) = lin;
  enddo;
  exec sql close ordlines;

  order = ord;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc order_check export;
  dcl-pi *n likeds(result_t);
    order likeds(order_t);
    lines likeds(ordline_t) dim(40);
    count int(10) value;
  end-pi;
  dcl-ds first  likeds(result_t);
  dcl-ds result likeds(result_t);
  dcl-ds item   likeds(item_t);
  dcl-s i      int(10);
  dcl-s id     int(10);
  dcl-s name   varchar(40);
  dcl-s rate   packed(5: 3);
  dcl-s active char(1);
  dcl-s amount packed(13: 2);
  dcl-s total  packed(15: 2) inz(0);
  dcl-s stock  packed(19: 6);

  if order.id = 0;
    first = user_may('orders.add');
  else;
    first = user_may('orders.change');
  endif;
  if not first.ok;
    return first;
  elseif count < 0 or count > ORDER_MAXLINES;
    return problem('': 'An order can have up to '
                     + %char(ORDER_MAXLINES) + ' lines.');
  endif;

  order.ponumber = %trim(order.ponumber);
  order.custname = '';
  id = order.custid;
  exec sql select name, taxrate, active into :name, :rate, :active
             from klcust where id = :id
             with nc;
  if sqlcode < 0;
    return sqlProblem('check the customer');
  elseif sqlcode = 100;
    first = problem('custid': 'There is no such customer. Press F4 for '
                            + 'a list.');
  else;
    order.custname = name;
    order.taxrate = rate;
    if active <> 'Y';
      first = problem('custid': 'That customer is not active.');
    endif;
  endif;
  if first.ok and (order.orderdate < d'2000-01-01'
                or order.orderdate > %date() + %years(1));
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
      elseif lines(i).price < 0;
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
          eval(h) amount = lines(i).qty * lines(i).price;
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
  order.total = total;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc order_save export;
  dcl-pi *n likeds(result_t);
    order likeds(order_t);
    lines likeds(ordline_t) dim(40);
    count int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);

  result = order_check(order: lines: count);
  if not result.ok;
    return result;
  endif;

  ord = order;
  log_start('orders': ord.id);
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
  log_save('orders': ord.id);
  return order_get(ord.id: order: lines: count);
end-proc;

// ---------------------------------------------------------------
dcl-proc writeOrder;
  dcl-pi *n likeds(result_t);
    lines likeds(ordline_t) dim(40);
    count int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s i       int(10);
  dcl-s last    int(10) inz(0);
  dcl-s shipped int(10);

  result = creditStatus();
  if not result.ok;
    return result;
  endif;
  ord.changedby = user_current();

  if ord.id = 0;
    exec sql select id into :ord.id from final table (
      insert into klorder
             (custid, orderdate, ponumber, status, taxrate, changedby)
      values (:ord.custid, :ord.orderdate, :ord.ponumber, :ord.status,
              :ord.taxrate, :ord.changedby));
    if sqlcode < 0;
      return sqlProblem('save the order');
    endif;
  else;
    exec sql update klorder
                set custid = :ord.custid, orderdate = :ord.orderdate,
                    ponumber = :ord.ponumber, status = :ord.status,
                    taxrate = :ord.taxrate, changedby = :ord.changedby
              where id = :ord.id and changed = :ord.changed
                and status in ('O', 'H');
    if sqlcode = 100;
      return problem('': 'This order was changed, shipped or cancelled. '
                       + 'Open it again.');
    elseif sqlcode < 0;
      return sqlProblem('save the order');
    endif;
    exec sql select count(*) into :shipped from klordln
              where orderid = :ord.id and shipped > 0;
    if sqlcode < 0;
      return sqlProblem('check the shipments');
    elseif shipped > 0;
      return problem('': 'Part of this order has shipped, so it can''t '
                       + 'be changed.');
    endif;
    // The old lines stay, archived, out of the way of the new numbers
    exec sql select greatest(coalesce(max(lineno), 0), 40)
               into :last from klordln
              where orderid = :ord.id;
    if sqlcode >= 0;
      exec sql update klordln set active = 'N', lineno = lineno + :last
                where orderid = :ord.id and active = 'Y';
    endif;
    if sqlcode < 0;
      return sqlProblem('replace the lines');
    endif;
  endif;

  for i = 1 to count;
    lin = lines(i);
    exec sql insert into klordln
                    (orderid, lineno, itemid, qty, price, unit, num, den)
             values (:ord.id, :i, :lin.itemid, :lin.qty, :lin.price,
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
    with was as (select itemid, unit, sum(qty) as qty, max(price) as price
                   from klordln
                  where orderid = :ord.id and active = 'N' and lineno > :last
                  group by itemid, unit),
         now as (select itemid, unit, sum(qty) as qty, max(price) as price
                   from klordln
                  where orderid = :ord.id and active = 'Y'
                  group by itemid, unit),
         diff as (select coalesce(n.itemid, w.itemid) as itemid,
                         coalesce(n.unit, w.unit) as unit,
                         coalesce(w.qty, 0) as wasqty,
                         coalesce(n.qty, 0) as nowqty,
                         w.price as wasprice, n.price as nowprice
                    from was w full join now n
                      on n.itemid = w.itemid and n.unit = w.unit)
    select 'orders', :ord.id, 'qty',
           i.sku concat case when d.unit = i.unit then ''
                             else ' ' concat d.unit end, varchar(d.wasqty),
           varchar(d.nowqty), '', :ord.changedby,
           current timestamp - current timezone
      from diff d join klitem i on i.id = d.itemid
     where d.wasqty <> d.nowqty
    union all
    select 'orders', :ord.id, 'price',
           i.sku concat case when d.unit = i.unit then ''
                             else ' ' concat d.unit end, varchar(d.wasprice),
           varchar(d.nowprice), 'money.price', :ord.changedby,
           current timestamp - current timezone
      from diff d join klitem i on i.id = d.itemid
     where d.wasprice <> d.nowprice;
  if sqlcode < 0;
    return sqlProblem('log the change');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
// Open or on hold: what the customer owes, plus what is on order and not
// invoiced yet, plus this order, against the credit limit
// ---------------------------------------------------------------
dcl-proc creditStatus;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-s limit   packed(11: 2);
  dcl-s owed    packed(15: 2);
  dcl-s onOrder packed(15: 2);
  dcl-s thisOne packed(15: 2);

  // Lock the customer, so that two orders at once can't both squeeze in
  exec sql select creditlim into :limit from klcust
            where id = :ord.custid with rs use and keep exclusive locks;
  if sqlcode < 0;
    return sqlProblem('read the credit limit');
  endif;
  exec sql select coalesce(sum(total - paid - credited), 0) into :owed
             from klinv where custid = :ord.custid;
  if sqlcode < 0;
    return sqlProblem('add up the invoices');
  endif;
  // The casts keep the sum from growing past 31 digits
  exec sql select dec(round(coalesce(sum(
                    dec(round(dec(case when o.status = 'S' then l.shipped
                                       else l.qty end
                                  - coalesce(b.billed, 0), 13, 3)
                              * l.price, 2), 13, 2)
                    * (dec(100, 3, 0) + o.taxrate)), 0)
                  / dec(100, 3, 0), 2), 15, 2)
             into :onOrder
             from klorder o
             join klordln l on l.orderid = o.id
             left join (select sl.orderid, sl.lineno, sum(sl.qty) as billed
                          from klshipln sl
                          join klinv v on v.shipid = sl.shipid
                         group by sl.orderid, sl.lineno) b
                    on b.orderid = l.orderid and b.lineno = l.lineno
            where o.custid = :ord.custid and o.id <> :ord.id
              and l.active = 'Y' and o.status in ('O', 'S');
  if sqlcode < 0;
    return sqlProblem('add up the orders');
  endif;

  eval(h) thisOne = ord.total * (1 + ord.taxrate / 100);
  ord.status = 'O';
  if owed + onOrder + thisOne > limit;
    ord.status = 'H';
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc order_cancel export;
  dcl-pi *n likeds(result_t);
    id int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s who varchar(30);

  result = user_may('orders.cancel');
  if not result.ok;
    return result;
  endif;
  who = user_current();
  log_start('orders': id);

  // Partly shipped, it counts as shipped, and the rest is dropped
  exec sql update klorder o
              set changedby = :who,
                  status = case when
                             (select count(*) from klordln l
                               where l.orderid = o.id and l.shipped > 0) > 0
                           then 'S' else 'X' end
            where o.id = :id and o.status in ('O', 'H')
             with nc;
  if sqlcode = 100;
    return problem('': 'Only an open order, or one on hold, can be '
                     + 'cancelled.');
  elseif sqlcode < 0;
    return sqlProblem('cancel the order');
  endif;
  log_save('orders': id);
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc order_release export;
  dcl-pi *n likeds(result_t);
    id int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s who varchar(30);

  result = user_may('orders.release');
  if not result.ok;
    return result;
  endif;
  who = user_current();
  log_start('orders': id);

  exec sql update klorder set status = 'O', changedby = :who
            where id = :id and status = 'H'
             with nc;
  if sqlcode = 100;
    return problem('': 'That order is not on hold.');
  elseif sqlcode < 0;
    return sqlProblem('release the order');
  endif;
  log_save('orders': id);
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc order_listOpen export;
  dcl-pi *n likeds(result_t);
    search varchar(40) const;
    status char(1) value;
    archived ind value options(*nopass);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('orders.see');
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
  wantStatus = status;

  exec sql declare ordlist cursor with hold for
    select o.id, o.custid, c.name, o.orderdate, o.ponumber,
           o.status, o.taxrate,
           coalesce((select sum(dec(round(l.qty * l.price, 2), 13, 2))
                       from klordln l
                      where l.orderid = o.id and l.active = 'Y'), 0),
           o.changedby, o.changed
      from klorder o
      join klcust c on c.id = o.custid
     where o.active = :wantLive
       and (:wanted = '' or locate(:wanted, upper(c.name)) > 0)
       and (:wantStatus = ' ' or o.status = :wantStatus)
     order by o.id desc
     for read only
     with nc;

  exec sql close ordlist;
  exec sql open ordlist;
  if sqlcode < 0;
    return sqlProblem('list the orders');
  endif;
  return fine();
end-proc;

dcl-proc order_listNext export;
  dcl-pi *n ind;
    order likeds(order_t);
  end-pi;

  exec sql fetch ordlist into :ord;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  order = ord;
  if not seePrice;
    order.total = 0;
  endif;
  return *on;
end-proc;

dcl-proc order_listClose export;
  exec sql close ordlist;
end-proc;

// ---------------------------------------------------------------
dcl-proc ship_post export;
  dcl-pi *n likeds(result_t);
    ship likeds(ship_t);
    qtys packed(13: 3) dim(40);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('orders.ship');
  if not result.ok;
    return result;
  elseif ship.freight <> 0 and not user_can('money.price');
    return problem('freight': 'You can''t see prices, so leave this at 0.');
  elseif ship.freight < 0;
    return problem('freight': 'The freight can''t be below 0.');
  elseif ship.shipdate < d'2000-01-01'
      or ship.shipdate > %date() + %years(1);
    return problem('shipdate': 'Check the date.');
  endif;

  shp = ship;
  shp.id = 0;
  shp.carrier   = %trim(shp.carrier);
  shp.tracking  = %trim(shp.tracking);
  shp.shippedby = user_current();
  log_start('orders': shp.orderid);
  result = writeShipment(qtys);
  if result.ok;
    exec sql commit;
    if sqlcode < 0;
      result = sqlProblem('finish the shipment');
    endif;
  endif;
  if not result.ok;
    exec sql rollback;
    return result;
  endif;
  log_event('shipments': shp.id: 'added');
  log_event('orders': shp.orderid: 'shipment': %char(shp.id):
            'shipments.see');
  log_save('orders': shp.orderid);
  ship = shp;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc writeShipment;
  dcl-pi *n likeds(result_t);
    qtys packed(13: 3) dim(40);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds order  likeds(order_t);
  dcl-ds lines  likeds(ordline_t) dim(40);
  dcl-s count int(10);
  dcl-s i     int(10);
  dcl-s some  ind inz(*off);
  dcl-s left  int(10);
  dcl-s qty   packed(13: 3);
  dcl-s value packed(13: 2);
  dcl-s stock packed(13: 3);
  dcl-s who   varchar(30);

  // Lock the order first, so nobody else ships or changes it meanwhile
  who = shp.shippedby;
  exec sql update klorder set changedby = :who
            where id = :shp.orderid and status = 'O';
  if sqlcode = 100;
    return problem('': 'Only an open order can be shipped.');
  elseif sqlcode < 0;
    return sqlProblem('lock the order');
  endif;
  result = readOrder(shp.orderid: order: lines: count);
  if not result.ok;
    return result;
  endif;
  shp.custname = order.custname;

  for i = 1 to count;
    if qtys(i) < 0;
      return problem('line' + %char(i): 'A quantity can''t be below 0.');
    elseif qtys(i) > lines(i).qty - lines(i).shipped;
      return problem('line' + %char(i): 'Only '
             + %char(lines(i).qty - lines(i).shipped) + ' of '
             + lines(i).sku + ' are left to ship.');
    elseif qtys(i) > 0;
      some = *on;
    endif;
  endfor;
  if not some;
    return problem('': 'Type how many to ship.');
  endif;

  exec sql select id, shipped into :shp.id, :shp.shipped from final table (
    insert into klship
           (orderid, shipdate, carrier, tracking, freight, shippedby)
    values (:shp.orderid, :shp.shipdate, :shp.carrier, :shp.tracking,
            :shp.freight, :shp.shippedby));
  if sqlcode < 0;
    return sqlProblem('save the shipment');
  endif;

  for i = 1 to count;
    qty = qtys(i);
    if qty = 0;
      iter;
    endif;
    value = 0;
    result = inStock(lines(i): qty: stock);
    if result.ok and stock > 0;
      result = item_move(lines(i).itemid: 'S': -stock: value: shp.shipdate:
                         'Shipment ' + %char(shp.id): set_acct('COGS'));
    endif;
    if not result.ok;
      return problem('line' + %char(i): result.message);
    endif;
    value = -value;
    exec sql insert into klshipln (shipid, orderid, lineno, qty, cost,
                                   stockqty)
             values (:shp.id, :shp.orderid, :i, :qty, :value,
                     :stock);
    if sqlcode < 0;
      return sqlProblem('save the lines');
    endif;
    exec sql update klordln set shipped = shipped + :qty
              where orderid = :shp.orderid and lineno = :i;
    if sqlcode < 0;
      return sqlProblem('change the order');
    endif;
  endfor;

  exec sql select count(*) into :left from klordln
            where orderid = :shp.orderid and active = 'Y'
              and shipped < qty;
  if sqlcode < 0;
    return sqlProblem('check the order');
  elseif left = 0;
    exec sql update klorder set status = 'S'
              where id = :shp.orderid;
    if sqlcode < 0;
      return sqlProblem('close the order');
    endif;
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
// What the next qty of a line is in the item's own unit.  It is worked out
// from all that has shipped, so that the parts add up to the whole
// ---------------------------------------------------------------
dcl-proc inStock;
  dcl-pi *n likeds(result_t);
    line  likeds(ordline_t) const;
    qty   packed(13: 3) value;
    stock packed(13: 3);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s before packed(19: 6);
  dcl-s after  packed(19: 6);

  stock = 0;
  result = unit_convert(line.shipped: line.num: line.den: 3: before);
  if result.ok;
    result = unit_convert(line.shipped + qty: line.num: line.den: 3: after);
  endif;
  if result.ok;
    stock = after - before;
  endif;
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc ship_get export;
  dcl-pi *n likeds(result_t);
    id    int(10) value;
    ship  likeds(ship_t);
    lines likeds(ordline_t) dim(40);
    count int(10);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s i int(10);

  count = 0;
  result = user_may('shipments.see');
  if result.ok;
    result = readShip(id: ship: lines: count);
  endif;
  if result.ok and not user_can('money.price');
    ship.freight = 0;
    for i = 1 to count;
      lines(i).price = 0;
    endfor;
  endif;
  return result;
end-proc;

// Without the right or the hiding, for use in here
dcl-proc readShip;
  dcl-pi *n likeds(result_t);
    id    int(10) value;
    ship  likeds(ship_t);
    lines likeds(ordline_t) dim(40);
    count int(10);
  end-pi;
  dcl-ds result likeds(result_t);

  count = 0;
  exec sql select s.id, s.orderid, c.name, s.shipdate, s.carrier,
                  s.tracking, s.freight, coalesce(v.id, 0),
                  s.shippedby, s.shipped
             into :shp
             from klship s
             join klorder o on o.id = s.orderid
             join klcust c on c.id = o.custid
             left join klinv v on v.shipid = s.id
            where s.id = :id
             with nc;
  if sqlcode = 100;
    return problem('': 'There is no shipment ' + %char(id) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the shipment');
  endif;

  exec sql declare shiplines cursor with hold for
    select l.itemid, i.sku, i.name, sl.qty, l.price, l.shipped,
           l.unit, l.num, l.den
      from klshipln sl
      join klordln l on l.orderid = sl.orderid
                            and l.lineno = sl.lineno
      join klitem i on i.id = l.itemid
     where sl.shipid = :id
     order by sl.lineno
     for read only
     with nc;

  exec sql close shiplines;
  exec sql open shiplines;
  if sqlcode < 0;
    return sqlProblem('read the lines');
  endif;
  dow count < ORDER_MAXLINES;
    exec sql fetch shiplines into :lin;
    if sqlcode < 0;
      result = sqlProblem('read the lines');
      exec sql close shiplines;
      return result;
    elseif sqlcode = 100;
      leave;
    endif;
    count += 1;
    lines(count) = lin;
  enddo;
  exec sql close shiplines;

  ship = shp;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc ship_listOpen export;
  dcl-pi *n likeds(result_t);
    toInvoice ind value;
    archived ind value options(*nopass);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('shipments.see');
  if not result.ok;
    return result;
  endif;
  seePrice = user_can('money.price');
  wantLive = 'Y';
  if %parms >= 2;
    if archived;
      wantLive = 'N';
    endif;
  endif;
  wantAll = 'Y';
  if toInvoice;
    wantAll = 'N';
  endif;

  exec sql declare shiplist cursor with hold for
    select s.id, s.orderid, c.name, s.shipdate, s.carrier,
           s.tracking, s.freight, coalesce(v.id, 0),
           s.shippedby, s.shipped
      from klship s
      join klorder o on o.id = s.orderid
      join klcust c on c.id = o.custid
      left join klinv v on v.shipid = s.id
     where s.active = :wantLive
       and (:wantAll = 'Y' or v.id is null)
     order by s.id desc
     for read only
     with nc;

  exec sql close shiplist;
  exec sql open shiplist;
  if sqlcode < 0;
    return sqlProblem('list the shipments');
  endif;
  return fine();
end-proc;

dcl-proc ship_listNext export;
  dcl-pi *n ind;
    ship likeds(ship_t);
  end-pi;

  exec sql fetch shiplist into :shp;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  ship = shp;
  if not seePrice;
    ship.freight = 0;
  endif;
  return *on;
end-proc;

dcl-proc ship_listClose export;
  exec sql close shiplist;
end-proc;

/copy QRPGLESRC,KLRSLT_C
