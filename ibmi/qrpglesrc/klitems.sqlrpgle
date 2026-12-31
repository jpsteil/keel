**free
// Keel: items and their stock.  No screens here.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy KEEL/QRPGLESRC,KLCOMM_H
/copy KEEL/QRPGLESRC,KLUSER_H
/copy KEEL/QRPGLESRC,KLACCT_H
/copy KEEL/QRPGLESRC,KLITEM_H

dcl-ds rec likeds(item_t);
dcl-ds mov likeds(move_t);
dcl-s wanted   varchar(40);
dcl-s wantOnly char(1);

exec sql set option commit = *chg, closqlcsr = *endactgrp, datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc item_get export;
  dcl-pi *n likeds(result_t);
    id   int(10) value;
    item likeds(item_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('V');
  if not result.ok;
    return result;
  endif;

  clear rec;
  rec.id = id;
  exec sql select i.id, i.sku, i.name, i.unit, i.itemtype, i.price,
                  i.reorder, i.active, s.onhand, s.value,
                  case when s.onhand > 0
                       then dec(s.value / s.onhand, 13, 4) else 0 end,
                  i.changedby, i.changed
             into :rec
             from keel.klitem i
             join keel.klstock s on s.itemid = i.id
            where i.id = :rec.id
             with nc;
  if sqlcode = 100;
    return problem('': 'There is no item ' + %char(id) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the item');
  endif;

  item = rec;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc item_find export;
  dcl-pi *n likeds(result_t);
    sku  varchar(20) const;
    item likeds(item_t);
  end-pi;
  dcl-s code varchar(20);
  dcl-s id   int(10);

  code = %upper(%trim(sku));
  exec sql select id into :id from keel.klitem where sku = :code
             with nc;
  if sqlcode = 100;
    return problem('sku': 'There is no item ' + code + '.');
  elseif sqlcode < 0;
    return sqlProblem('find the item');
  endif;
  return item_get(id: item);
end-proc;

// ---------------------------------------------------------------
dcl-proc item_save export;
  dcl-pi *n likeds(result_t);
    item likeds(item_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('C');
  if not result.ok;
    return result;
  endif;

  rec = item;
  rec.sku       = %upper(%trim(rec.sku));
  rec.name      = %trim(rec.name);
  rec.unit      = %upper(%trim(rec.unit));
  rec.type      = %upper(rec.type);
  rec.active    = %upper(rec.active);
  rec.changedby = user_current();

  if rec.sku = '';
    return problem('sku': 'Type an item code.');
  elseif %scan(' ': rec.sku) > 0;
    return problem('sku': 'The item code can''t have spaces in it.');
  elseif rec.name = '';
    return problem('name': 'Type a name.');
  elseif rec.unit = '';
    return problem('unit': 'Type a unit, such as EA.');
  elseif rec.type <> 'B' and rec.type <> 'M';
    return problem('type': 'The type must be B or M.');
  elseif rec.price < 0;
    return problem('price': 'The price can''t be below 0.');
  elseif rec.reorder < 0;
    return problem('reorder': 'The reorder point can''t be below 0.');
  elseif rec.active <> 'Y' and rec.active <> 'N';
    return problem('active': 'Active must be Y or N.');
  endif;

  if rec.id = 0;
    exec sql select id into :rec.id from final table (
      insert into keel.klitem
             (sku, name, unit, itemtype, price, reorder, active, changedby)
      values (:rec.sku, :rec.name, :rec.unit, :rec.type, :rec.price,
              :rec.reorder, :rec.active, :rec.changedby));
    if sqlcode = 0;
      exec sql insert into keel.klstock (itemid) values (:rec.id);
    endif;
  else;
    exec sql update keel.klitem
                set sku = :rec.sku, name = :rec.name, unit = :rec.unit,
                    itemtype = :rec.type, price = :rec.price,
                    reorder = :rec.reorder, active = :rec.active,
                    changedby = :rec.changedby
              where id = :rec.id and changed = :rec.changed;
    if sqlcode = 100;
      exec sql rollback;
      return problem('': 'Someone else changed this item. '
                       + 'Open it again to see the change.');
    endif;
  endif;
  if sqlcode = -803;
    result = problem('sku': 'There is already an item ' + rec.sku + '.');
  elseif sqlcode < 0;
    result = sqlProblem('save the item');
  endif;
  if not result.ok;
    exec sql rollback;
    return result;
  endif;
  exec sql commit;
  return item_get(rec.id: item);
end-proc;

// ---------------------------------------------------------------
dcl-proc item_listOpen export;
  dcl-pi *n likeds(result_t);
    search varchar(40) const;
    only   char(1) value;
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('V');
  if not result.ok;
    return result;
  endif;
  wanted = %upper(%trim(search));
  wantOnly = only;

  exec sql declare itemlist cursor with hold for
    select i.id, i.sku, i.name, i.unit, i.itemtype, i.price,
           i.reorder, i.active, s.onhand, s.value,
           case when s.onhand > 0
                then dec(s.value / s.onhand, 13, 4) else 0 end,
           i.changedby, i.changed
      from keel.klitem i
      join keel.klstock s on s.itemid = i.id
     where (:wanted = '' or locate(:wanted, i.sku) > 0
                         or locate(:wanted, upper(i.name)) > 0)
       and (:wantOnly = ' '
         or (:wantOnly = 'A' and i.active = 'Y')
         or (:wantOnly = 'L' and i.active = 'Y'
                             and s.onhand <= i.reorder))
     order by i.sku
     for read only
     with nc;

  exec sql close itemlist;
  exec sql open itemlist;
  if sqlcode < 0;
    return sqlProblem('list the items');
  endif;
  return fine();
end-proc;

dcl-proc item_listNext export;
  dcl-pi *n ind;
    item likeds(item_t);
  end-pi;

  exec sql fetch itemlist into :rec;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  item = rec;
  return *on;
end-proc;

dcl-proc item_listClose export;
  exec sql close itemlist;
end-proc;

// ---------------------------------------------------------------
dcl-proc item_stock export;
  dcl-pi *n likeds(result_t);
    id       int(10) value;
    kind     char(1) value;
    qty      packed(13: 3) value;
    unitcost packed(13: 4) value;
    movedate date(*iso) value;
    ref      varchar(20) const;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds item   likeds(item_t);
  dcl-s value  packed(13: 2) inz(0);
  dcl-s contra int(10);

  result = item_get(id: item);
  if not result.ok;
    return result;
  elseif kind <> 'R' and kind <> 'A';
    return problem('kind': 'The kind must be R or A.');
  elseif unitcost < 0;
    return problem('unitcost': 'The cost can''t be below 0.');
  elseif kind = 'R' and qty <= 0;
    return problem('qty': 'Type how many were received.');
  elseif kind = 'A' and %trim(ref) = '';
    return problem('ref': 'Type the reason.');
  endif;

  contra = ACCT_ADJUST;
  if kind = 'R';
    contra = ACCT_UNBILLED;
  elseif unitcost = 0;
    unitcost = item.cost;
  endif;
  if qty > 0;
    monitor;
      eval(h) value = qty * unitcost;
    on-error;
      return problem('qty': 'That value is too large.');
    endmon;
  endif;

  result = item_move(id: kind: qty: value: movedate: ref: contra);
  if result.ok;
    exec sql commit;
    if sqlcode < 0;
      result = sqlProblem('finish the movement');
    endif;
  endif;
  if not result.ok;
    exec sql rollback;
  endif;
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc item_move export;
  dcl-pi *n likeds(result_t);
    id       int(10) value;
    kind     char(1) value;
    qty      packed(13: 3) value;
    value    packed(13: 2);
    movedate date(*iso) value;
    ref      varchar(20) const;
    contra   int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds entry  likeds(entry_t);
  dcl-ds lines  likeds(line_t) dim(40);
  dcl-s onhand packed(13: 3);
  dcl-s stock  packed(13: 2);
  dcl-s sku    varchar(20);

  result = user_may('C');
  if not result.ok;
    return result;
  elseif qty = 0;
    return problem('qty': 'Type a quantity.');
  elseif movedate < d'2000-01-01' or movedate > %date() + %years(1);
    return problem('movedate': 'Check the date.');
  endif;

  // Lock the item's stock until the caller is done
  exec sql update keel.klstock set onhand = onhand where itemid = :id;
  if sqlcode = 100;
    return problem('': 'There is no item ' + %char(id) + '.');
  elseif sqlcode < 0;
    return sqlProblem('lock the stock');
  endif;
  exec sql select s.onhand, s.value, i.sku into :onhand, :stock, :sku
             from keel.klstock s join keel.klitem i on i.id = s.itemid
            where s.itemid = :id;
  if sqlcode < 0;
    return sqlProblem('read the stock');
  endif;

  if qty < 0;
    if onhand = 0;
      return problem('qty': 'There is no ' + sku + ' in stock.');
    elseif onhand + qty < 0;
      return problem('qty': 'There are only ' + %char(onhand) + ' of '
                          + sku + ' in stock.');
    elseif onhand + qty = 0;
      value = -stock;           // so that no pennies are left behind
    else;
      eval(h) value = stock * qty / onhand;
    endif;
  elseif value < 0;
    return problem('': 'The value can''t be below 0.');
  endif;

  clear mov;
  if value <> 0;
    clear entry;
    clear lines;
    entry.entrydate = movedate;
    entry.source = 'STOCK';
    select;
      when kind = 'R';
        entry.descr = 'Received ' + sku;
      when kind = 'S';
        entry.descr = 'Shipped ' + sku;
      when kind = 'I';
        entry.descr = 'Used ' + sku;
      when kind = 'P';
        entry.descr = 'Produced ' + sku;
      other;
        entry.descr = 'Adjusted ' + sku;
    endsl;
    if ref <> '';
      entry.descr += ', ' + ref;
    endif;
    lines(1).acctno = ACCT_INVENTORY;
    lines(1).amount = value;
    lines(2).acctno = contra;
    lines(2).amount = -value;
    result = acct_add(entry: lines: 2);
    if not result.ok;
      return result;
    endif;
    mov.entryid = entry.id;
  endif;

  mov.itemid   = id;
  mov.movedate = movedate;
  mov.kind     = kind;
  mov.qty      = qty;
  mov.value    = value;
  mov.ref      = %trim(ref);
  mov.movedby  = user_current();
  exec sql insert into keel.klmove
                  (itemid, movedate, kind, qty, value, ref, entryid, movedby)
           values (:mov.itemid, :mov.movedate, :mov.kind, :mov.qty,
                   :mov.value, :mov.ref, nullif(:mov.entryid, 0),
                   :mov.movedby);
  if sqlcode < 0;
    return sqlProblem('save the movement');
  endif;
  exec sql update keel.klstock
              set onhand = onhand + :mov.qty, value = value + :mov.value
            where itemid = :id;
  if sqlcode < 0;
    return sqlProblem('change the stock');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc item_moveOpen export;
  dcl-pi *n likeds(result_t);
    id int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('V');
  if not result.ok;
    return result;
  endif;

  exec sql declare movelist cursor with hold for
    select id, itemid, movedate, kind, qty, value, ref,
           coalesce(entryid, 0), movedby, moved
      from keel.klmove
     where itemid = :id
     order by movedate desc, id desc
     for read only
     with nc;

  exec sql close movelist;
  exec sql open movelist;
  if sqlcode < 0;
    return sqlProblem('list the movements');
  endif;
  return fine();
end-proc;

dcl-proc item_moveNext export;
  dcl-pi *n ind;
    move likeds(move_t);
  end-pi;

  exec sql fetch movelist into :mov;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  move = mov;
  return *on;
end-proc;

dcl-proc item_moveClose export;
  exec sql close movelist;
end-proc;

/copy KEEL/QRPGLESRC,KLRSLT_C
