**free
// Keel: the one way in for the web page and REST API.  SQL procedure
// KLAPI calls api_do with the Keel user, what to do, and a JSON object.
// It hands over to the same service programs as the 5250 screens, so the
// rules are the same.  The caller has checked who the user is, and that
// each value has the right type and length.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy KEEL/QRPGLESRC,KLCOMM_H
/copy KEEL/QRPGLESRC,KLUSER_H
/copy KEEL/QRPGLESRC,KLCUST_H
/copy KEEL/QRPGLESRC,KLACCT_H
/copy KEEL/QRPGLESRC,KLITEM_H
/copy KEEL/QRPGLESRC,KLORDR_H
/copy KEEL/QRPGLESRC,KLINV_H
/copy KEEL/QRPGLESRC,KLWORK_H
/copy KEEL/QRPGLESRC,KLVEND_H
/copy KEEL/QRPGLESRC,KLPUR_H
/copy KEEL/QRPGLESRC,KLBILL_H

dcl-c MAX_LINES 40;

dcl-s js    varchar(16000);
dcl-s madeId int(10);

// What orders, payments and the like send.  Each uses only some of it
dcl-ds req qualified;
  id       int(10);
  party    int(10);           // the customer or vendor
  day      date(*iso);
  ref      varchar(20);
  sku      varchar(20);
  kind     char(1);
  qty      packed(13: 3);
  unitcost packed(13: 4);
  amount   packed(13: 2);     // or what a bill's goods come to
  freight  packed(9: 2);
  carrier  varchar(20);
  tracking varchar(30);
  descr    varchar(50);
  changed  timestamp(6);
end-ds;

// Their lines.  Code is an item or an account, and amount a price, a
// cost, or a debit (above 0) or credit
dcl-ds rows qualified dim(40);
  code   varchar(20);
  qty    packed(13: 4);
  amount packed(15: 4);
end-ds;
dcl-ds row   likeds(rows);
dcl-s rowCount int(10);

exec sql set option commit = *chg, closqlcsr = *endactgrp, datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc api_do export;
  dcl-pi *n;
    userId  int(10) const;
    action  varchar(20) const;
    body    varchar(16000) const;
    newId   int(10);
    ok      char(1);
    field   varchar(10);
    message varchar(76);
  end-pi;
  dcl-ds result likeds(result_t);

  js = body;
  madeId = 0;
  result = user_actAs(userId);
  if result.ok;
    monitor;
      result = doIt(action);
    on-error;
      exec sql rollback;
      result = problem('': 'Something went wrong in Keel, so nothing '
                         + 'was saved.');
    endmon;
  endif;

  newId = madeId;
  ok = 'N';
  if result.ok;
    ok = 'Y';
  endif;
  field = result.field;
  message = result.message;
end-proc;

// ---------------------------------------------------------------
dcl-proc doIt;
  dcl-pi *n likeds(result_t);
    action varchar(20) const;
  end-pi;
  dcl-ds result likeds(result_t);

  // These have a shape of their own
  select;
    when action = 'cust.save';
      return custSave();
    when action = 'vend.save';
      return vendSave();
    when action = 'item.save';
      return itemSave();
    when action = 'user.save';
      return userSave();
    when action = 'acct.add';
      return acctSave(*on);
    when action = 'acct.save';
      return acctSave(*off);
  endsl;

  result = readRequest();
  if not result.ok;
    return result;
  endif;
  madeId = req.id;

  select;
    when action = 'user.code';
      return userCode();
    when action = 'item.stock';
      return item_stock(req.id: req.kind: req.qty: req.unitcost: req.day:
                        req.ref);
    when action = 'bom.save';
      return bomSave();
    when action = 'entry.post';
      return entryPost();
    when action = 'entry.reverse';
      return acct_reverse(req.id: req.day: madeId);
    when action = 'order.save';
      return orderSave();
    when action = 'order.cancel';
      return order_cancel(req.id);
    when action = 'order.release';
      return order_release(req.id);
    when action = 'ship.post';
      return shipPost();
    when action = 'inv.post';
      return inv_post(req.id: req.day: madeId);
    when action = 'inv.pay';
      return inv_pay(req.id: req.day: req.amount: req.ref);
    when action = 'po.save';
      return poSave();
    when action = 'po.cancel';
      return po_cancel(req.id);
    when action = 'rcpt.post';
      return rcptPost();
    when action = 'bill.post';
      return billPost();
    when action = 'bill.pay';
      return bill_pay(req.id: req.day: req.amount: req.ref);
    when action = 'work.add';
      return workAdd();
    when action = 'work.issue';
      return work_issue(req.id: req.day);
    when action = 'work.finish';
      return work_finish(req.id: req.qty: req.day);
    when action = 'work.cancel';
      return work_cancel(req.id);
    other;
      return problem('': 'Keel has no action called ' + action + '.');
  endsl;
end-proc;

// ---------------------------------------------------------------
// Fill req and rows from the JSON.  What isn't there is blank or 0
// ---------------------------------------------------------------
dcl-proc readRequest;
  dcl-pi *n likeds(result_t) end-pi;

  exec sql
    select coalesce(t.id, 0), coalesce(t.party, 0),
           date(coalesce(t.day, '0001-01-01')), coalesce(t.ref, ''),
           coalesce(t.sku, ''), coalesce(t.kind, ''), coalesce(t.qty, 0),
           coalesce(t.unitcost, 0), coalesce(t.amount, 0),
           coalesce(t.freight, 0), coalesce(t.carrier, ''),
           coalesce(t.tracking, ''), coalesce(t.descr, ''),
           timestamp(coalesce(t.changed, '0001-01-01-00.00.00.000000'))
      into :req
      from json_table(:js, 'lax $' columns(
             id       integer       path 'lax $.id',
             party    integer       path 'lax $.party',
             day      varchar(10)   path 'lax $.date',
             ref      varchar(20)   path 'lax $.ref',
             sku      varchar(20)   path 'lax $.sku',
             kind     char(1)       path 'lax $.kind',
             qty      decimal(13,3) path 'lax $.qty',
             unitcost decimal(13,4) path 'lax $.unitcost',
             amount   decimal(13,2) path 'lax $.amount',
             freight  decimal(9,2)  path 'lax $.freight',
             carrier  varchar(20)   path 'lax $.carrier',
             tracking varchar(30)   path 'lax $.tracking',
             descr    varchar(50)   path 'lax $.descr',
             changed  varchar(26)   path 'lax $.changed')) as t;
  if sqlcode <> 0;
    return sqlProblem('read the request');
  endif;

  exec sql declare linelist cursor for
    select coalesce(t.code, ''), coalesce(t.qty, 0), coalesce(t.amount, 0)
      from json_table(:js, 'lax $.lines[*]' columns(
             n      for ordinality,
             code   varchar(20)   path 'lax $.code',
             qty    decimal(13,4) path 'lax $.qty',
             amount decimal(15,4) path 'lax $.amount')) as t
     order by t.n
     for read only;

  clear rows;
  rowCount = 0;
  exec sql close linelist;
  exec sql open linelist;
  if sqlcode < 0;
    return sqlProblem('read the lines');
  endif;
  dow *on;
    exec sql fetch linelist into :row;
    if sqlcode < 0;
      exec sql close linelist;
      return problem('': 'Could not read the lines.');
    elseif sqlcode = 100;
      leave;
    elseif rowCount = MAX_LINES;
      exec sql close linelist;
      return problem('': 'There can be up to 40 lines.');
    endif;
    rowCount += 1;
    rows(rowCount) = row;
  enddo;
  exec sql close linelist;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc custSave;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds one    likeds(customer_t);
  dcl-ds result likeds(result_t);

  exec sql
    select t.id, t.name, t.contact, t.phone, t.email, t.address, t.city,
           t.region, t.postcode, t.creditlim, t.taxrate, t.active,
           timestamp(t.changed), ''
      into :one
      from json_table(:js, 'lax $' columns(
             id        integer       path 'lax $.id',
             name      varchar(40)   path 'lax $.name',
             contact   varchar(40)   path 'lax $.contact',
             phone     varchar(20)   path 'lax $.phone',
             email     varchar(60)   path 'lax $.email',
             address   varchar(40)   path 'lax $.address',
             city      varchar(30)   path 'lax $.city',
             region    varchar(20)   path 'lax $.region',
             postcode  varchar(12)   path 'lax $.postcode',
             creditlim decimal(11,2) path 'lax $.creditlim',
             taxrate   decimal(5,3)  path 'lax $.taxrate',
             active    char(1)       path 'lax $.active',
             changed   varchar(26)   path 'lax $.changed')) as t;
  if sqlcode <> 0;
    return sqlProblem('read the customer');
  endif;
  result = cust_save(one);
  madeId = one.id;
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc vendSave;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds one    likeds(vendor_t);
  dcl-ds result likeds(result_t);

  exec sql
    select t.id, t.name, t.contact, t.phone, t.email, t.address, t.city,
           t.region, t.postcode, t.terms, t.active, timestamp(t.changed),
           ''
      into :one
      from json_table(:js, 'lax $' columns(
             id        integer       path 'lax $.id',
             name      varchar(40)   path 'lax $.name',
             contact   varchar(40)   path 'lax $.contact',
             phone     varchar(20)   path 'lax $.phone',
             email     varchar(60)   path 'lax $.email',
             address   varchar(40)   path 'lax $.address',
             city      varchar(30)   path 'lax $.city',
             region    varchar(20)   path 'lax $.region',
             postcode  varchar(12)   path 'lax $.postcode',
             terms     integer       path 'lax $.terms',
             active    char(1)       path 'lax $.active',
             changed   varchar(26)   path 'lax $.changed')) as t;
  if sqlcode <> 0;
    return sqlProblem('read the vendor');
  endif;
  result = vend_save(one);
  madeId = one.id;
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc itemSave;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds one    likeds(item_t);
  dcl-ds result likeds(result_t);

  // Stock and its value are left out: only movements change them
  clear one;
  exec sql
    select t.id, t.sku, t.name, t.unit, t.kind, t.price, t.reorder,
           t.active, timestamp(t.changed)
      into :one.id, :one.sku, :one.name, :one.unit, :one.type,
           :one.price, :one.reorder, :one.active, :one.changed
      from json_table(:js, 'lax $' columns(
             id        integer       path 'lax $.id',
             sku       varchar(20)   path 'lax $.sku',
             name      varchar(40)   path 'lax $.name',
             unit      varchar(6)    path 'lax $.unit',
             kind      char(1)       path 'lax $.type',
             price     decimal(11,2) path 'lax $.price',
             reorder   decimal(13,3) path 'lax $.reorder',
             active    char(1)       path 'lax $.active',
             changed   varchar(26)   path 'lax $.changed')) as t;
  if sqlcode <> 0;
    return sqlProblem('read the item');
  endif;
  result = item_save(one);
  madeId = one.id;
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc userSave;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds one    likeds(user_t);
  dcl-ds result likeds(result_t);

  exec sql
    select t.id, t.username, t.name, t.role, t.ibmiuser, t.active, '',
           timestamp(t.changed)
      into :one
      from json_table(:js, 'lax $' columns(
             id        integer       path 'lax $.id',
             username  varchar(30)   path 'lax $.username',
             name      varchar(40)   path 'lax $.name',
             role      char(1)       path 'lax $.role',
             ibmiuser  varchar(10)   path 'lax $.ibmiuser',
             active    char(1)       path 'lax $.active',
             changed   varchar(26)   path 'lax $.changed')) as t;
  if sqlcode <> 0;
    return sqlProblem('read the user');
  endif;
  result = user_save(one);
  madeId = one.id;
  return result;
end-proc;

// The code comes back as the message
dcl-proc userCode;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds result likeds(result_t);
  dcl-s code varchar(14);

  result = user_webCode(req.id: code);
  if result.ok;
    result.message = code;
  endif;
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc acctSave;
  dcl-pi *n likeds(result_t);
    isNew ind value;
  end-pi;
  dcl-ds one    likeds(account_t);
  dcl-ds result likeds(result_t);

  exec sql
    select t.acctno, t.name, t.kind, t.active, '', timestamp(t.changed)
      into :one
      from json_table(:js, 'lax $' columns(
             acctno    integer       path 'lax $.acctno',
             name      varchar(40)   path 'lax $.name',
             kind      char(1)       path 'lax $.type',
             active    char(1)       path 'lax $.active',
             changed   varchar(26)   path 'lax $.changed')) as t;
  if sqlcode <> 0;
    return sqlProblem('read the account');
  endif;
  result = acct_save(one: isNew);
  madeId = one.acctno;
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc entryPost;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds entry  likeds(entry_t);
  dcl-ds lines  likeds(line_t) dim(40);
  dcl-ds result likeds(result_t);
  dcl-s i int(10);

  clear entry;
  clear lines;
  entry.entrydate = req.day;
  entry.descr = req.descr;
  entry.source = 'MANUAL';
  for i = 1 to rowCount;
    lines(i).acctno = %int(rows(i).code);
    lines(i).amount = rows(i).amount;
  endfor;
  result = acct_post(entry: lines: rowCount);
  madeId = entry.id;
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc bomSave;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds parts likeds(part_t) dim(40);
  dcl-s i int(10);

  clear parts;
  for i = 1 to rowCount;
    parts(i).sku = rows(i).code;
    parts(i).qty = rows(i).qty;
  endfor;
  return bom_save(req.id: parts: rowCount);
end-proc;

// ---------------------------------------------------------------
dcl-proc orderSave;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds order  likeds(order_t);
  dcl-ds lines  likeds(ordline_t) dim(40);
  dcl-ds result likeds(result_t);
  dcl-s i int(10);

  clear order;
  clear lines;
  order.id = req.id;
  order.custid = req.party;
  order.orderdate = req.day;
  order.ponumber = req.ref;
  order.changed = req.changed;
  for i = 1 to rowCount;
    lines(i).sku = rows(i).code;
    lines(i).qty = rows(i).qty;
    lines(i).price = rows(i).amount;
  endfor;
  result = order_save(order: lines: rowCount);
  madeId = order.id;
  return result;
end-proc;

// The lines are the order's, in the same order
dcl-proc shipPost;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds ship   likeds(ship_t);
  dcl-ds result likeds(result_t);
  dcl-s qtys packed(13: 3) dim(40);
  dcl-s i int(10);

  clear ship;
  ship.orderid = req.id;
  ship.shipdate = req.day;
  ship.carrier = req.carrier;
  ship.tracking = req.tracking;
  ship.freight = req.freight;
  for i = 1 to rowCount;
    qtys(i) = rows(i).qty;
  endfor;
  result = ship_post(ship: qtys);
  madeId = ship.id;
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc poSave;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds po     likeds(po_t);
  dcl-ds lines  likeds(poline_t) dim(40);
  dcl-ds result likeds(result_t);
  dcl-s i int(10);

  clear po;
  clear lines;
  po.id = req.id;
  po.vendid = req.party;
  po.orderdate = req.day;
  po.vendref = req.ref;
  po.changed = req.changed;
  for i = 1 to rowCount;
    lines(i).sku = rows(i).code;
    lines(i).qty = rows(i).qty;
    lines(i).cost = rows(i).amount;
  endfor;
  result = po_save(po: lines: rowCount);
  madeId = po.id;
  return result;
end-proc;

dcl-proc rcptPost;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds rcpt   likeds(rcpt_t);
  dcl-ds result likeds(result_t);
  dcl-s qtys packed(13: 3) dim(40);
  dcl-s i int(10);

  clear rcpt;
  rcpt.poid = req.id;
  rcpt.rcptdate = req.day;
  rcpt.slip = req.ref;
  for i = 1 to rowCount;
    qtys(i) = rows(i).qty;
  endfor;
  result = rcpt_post(rcpt: qtys);
  madeId = rcpt.id;
  return result;
end-proc;

dcl-proc billPost;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds bill   likeds(bill_t);
  dcl-ds result likeds(result_t);

  clear bill;
  bill.rcptid = req.id;
  bill.vendref = req.ref;
  bill.billdate = req.day;
  bill.goods = req.amount;
  bill.freight = req.freight;
  result = bill_post(bill);
  madeId = bill.id;
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc workAdd;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds work   likeds(work_t);
  dcl-ds result likeds(result_t);

  clear work;
  work.sku = req.sku;
  work.qty = req.qty;
  work.duedate = req.day;
  result = work_add(work);
  madeId = work.id;
  return result;
end-proc;

/copy KEEL/QRPGLESRC,KLRSLT_C
