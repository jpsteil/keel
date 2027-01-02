**free
// Keel: items and their stock.  No screens here.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLARCH_H
/copy QRPGLESRC,KLSET_H
/copy QRPGLESRC,KLACCT_H
/copy QRPGLESRC,KLUNIT_H
/copy QRPGLESRC,KLITEM_H

dcl-ds rec likeds(item_t);
dcl-ds mov likeds(move_t);
dcl-s wanted   varchar(40);
dcl-s wantOnly char(1);
dcl-s seePrice ind;
dcl-s seeCost  ind;
dcl-s wantLive char(1);

exec sql set option commit = *chg, closqlcsr = *endactgrp, naming = *sys,
                    datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc item_get export;
  dcl-pi *n likeds(result_t);
    id   int(10) value;
    item likeds(item_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('items.see');
  if result.ok;
    result = readItem(id: item);
  endif;
  if result.ok and not user_can('money.price');
    item.price = 0;
  endif;
  if result.ok and not user_can('money.cost');
    item.value = 0;
    item.cost = 0;
  endif;
  return result;
end-proc;

// Without the right or the hiding, for use in here
dcl-proc readItem;
  dcl-pi *n likeds(result_t);
    id   int(10) value;
    item likeds(item_t);
  end-pi;

  clear rec;
  rec.id = id;
  exec sql select i.id, i.sku, i.name, i.unit, i.itemtype, i.price,
                  i.reorder, i.active, s.onhand, s.value,
                  case when s.onhand > 0
                       then dec(s.value / s.onhand, 13, 4) else 0 end,
                  i.changedby, i.changed, i.sellunit, i.buyunit
             into :rec
             from klitem i
             join klstock s on s.itemid = i.id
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
  exec sql select id into :id from klitem where sku = :code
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
  dcl-s was char(1);
  dcl-s keep char(1) inz('N');

  if item.id = 0;
    result = user_may('items.add');
  else;
    result = user_may('items.change');
  endif;
  if not result.ok;
    return result;
  endif;

  rec = item;
  rec.sku       = %upper(%trim(rec.sku));
  rec.name      = %trim(rec.name);
  rec.unit      = %upper(%trim(rec.unit));
  rec.sellunit  = %upper(%trim(rec.sellunit));
  rec.buyunit   = %upper(%trim(rec.buyunit));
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

  if rec.sellunit = rec.unit;
    rec.sellunit = '';
  endif;
  if rec.buyunit = rec.unit;
    rec.buyunit = '';
  endif;
  result = checkUnit();
  if not result.ok;
    return result;
  endif;

  // Making one inactive is archiving it, which is a right of its own
  if rec.id <> 0;
    exec sql select active into :was from klitem where id = :rec.id
               with nc;
    if sqlcode = 0 and was <> rec.active;
      result = arch_check('items': rec.id: (rec.active = 'N'));
      if not result.ok;
        return result;
      endif;
    endif;
  endif;
  // The price stays as it is if they can't see it
  if not user_can('money.price');
    keep = 'Y';
    rec.price = 0;
  endif;

  log_start('items': rec.id);
  if rec.id = 0;
    exec sql select id into :rec.id from final table (
      insert into klitem
             (sku, name, unit, itemtype, price, reorder, active, changedby,
              sellunit, buyunit)
      values (:rec.sku, :rec.name, :rec.unit, :rec.type, :rec.price,
              :rec.reorder, :rec.active, :rec.changedby, :rec.sellunit,
              :rec.buyunit));
    if sqlcode = 0;
      exec sql insert into klstock (itemid) values (:rec.id);
    endif;
  else;
    exec sql update klitem
                set sku = :rec.sku, name = :rec.name, unit = :rec.unit,
                    itemtype = :rec.type,
                    price = case when :keep = 'Y' then price
                                 else :rec.price end,
                    reorder = :rec.reorder, active = :rec.active,
                    changedby = :rec.changedby,
                    sellunit = :rec.sellunit, buyunit = :rec.buyunit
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
  else;
    result = checkUse();
  endif;
  if not result.ok;
    exec sql rollback;
    return result;
  endif;
  exec sql commit;
  log_save('items': rec.id);
  return item_get(rec.id: item);
end-proc;

// ---------------------------------------------------------------
// The unit must be on the list, and stays once anything was counted in it
// ---------------------------------------------------------------
dcl-proc checkUnit;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-s was   varchar(6);
  dcl-s times int(10);

  if rec.id <> 0;
    exec sql select unit into :was from klitem where id = :rec.id
               with nc;
    if sqlcode < 0;
      return sqlProblem('read the item');
    elseif sqlcode = 0 and was = rec.unit;
      return fine();
    endif;
    exec sql select count(*) into :times from (
               select 1 as n from klmove where itemid = :rec.id
               union all select 1 from klordln where itemid = :rec.id
               union all select 1 from klpoln where itemid = :rec.id
               union all select 1 from klwork where itemid = :rec.id
               union all select 1 from klworkpt where partid = :rec.id
               union all select 1 from klbom
                          where partid = :rec.id and active = 'Y'
               union all select 1 from klitunit
                          where itemid = :rec.id and active = 'Y') as x
               with nc;
    if sqlcode < 0;
      return sqlProblem('see where the item is used');
    elseif times > 0;
      return problem('unit': 'This item is already counted in ' + was
                           + ', so its unit stays.');
    endif;
  endif;
  return unit_check(rec.unit);
end-proc;

// ---------------------------------------------------------------
// It must be possible to convert what it is sold and bought in
// ---------------------------------------------------------------
dcl-proc checkUse;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds result likeds(result_t);
  dcl-s num packed(31: 14);
  dcl-s den packed(31: 14);

  result = unit_factor(rec.id: rec.sellunit: num: den);
  if not result.ok;
    result.field = 'sellunit';
    return result;
  endif;
  result = unit_factor(rec.id: rec.buyunit: num: den);
  if not result.ok;
    result.field = 'buyunit';
  endif;
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc item_listOpen export;
  dcl-pi *n likeds(result_t);
    search varchar(40) const;
    only   char(1) value;
    archived ind value options(*nopass);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('items.see');
  if not result.ok;
    return result;
  endif;
  seePrice = user_can('money.price');
  seeCost = user_can('money.cost');
  wantLive = 'Y';
  if %parms >= 3;
    if archived;
      wantLive = 'N';
    endif;
  endif;
  wanted = %upper(%trim(search));
  wantOnly = only;

  exec sql declare itemlist cursor with hold for
    select i.id, i.sku, i.name, i.unit, i.itemtype, i.price,
           i.reorder, i.active, s.onhand, s.value,
           case when s.onhand > 0
                then dec(s.value / s.onhand, 13, 4) else 0 end,
           i.changedby, i.changed, i.sellunit, i.buyunit
      from klitem i
      join klstock s on s.itemid = i.id
     where i.active = :wantLive
       and (:wanted = '' or locate(:wanted, i.sku) > 0
                         or locate(:wanted, upper(i.name)) > 0)
       and (:wantOnly = ' ' or s.onhand <= i.reorder)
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
  if not seePrice;
    item.price = 0;
  endif;
  if not seeCost;
    item.value = 0;
    item.cost = 0;
  endif;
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
    unit     varchar(6) const options(*nopass);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds item   likeds(item_t);
  dcl-s used   varchar(6) inz('');
  dcl-s num    packed(31: 14);
  dcl-s den    packed(31: 14);
  dcl-s exact  packed(19: 6);
  dcl-s stock  packed(13: 3);
  dcl-s value  packed(13: 2) inz(0);
  dcl-s contra int(10);

  result = user_may('items.stock');
  if result.ok;
    result = readItem(id: item);
  endif;
  if not result.ok;
    return result;
  elseif unitcost <> 0 and not user_can('money.cost');
    return problem('unitcost': 'You can''t see costs, so leave this at 0.');
  elseif kind <> 'R' and kind <> 'A';
    return problem('kind': 'The kind must be R or A.');
  elseif unitcost < 0;
    return problem('unitcost': 'The cost can''t be below 0.');
  elseif kind = 'R' and qty <= 0;
    return problem('qty': 'Type how many were received.');
  elseif kind = 'A' and %trim(ref) = '';
    return problem('ref': 'Type the reason.');
  endif;

  if %parms >= 7;
    used = unit;
  endif;
  result = unit_factor(id: used: num: den);
  if result.ok;
    result = unit_convert(qty: num: den: 3: exact);
  endif;
  if result.ok and qty <> 0 and exact = 0;
    result = problem('qty': 'That is too little to count in '
                          + item.unit + '.');
  endif;
  if not result.ok;
    return result;
  endif;

  contra = set_acct('ADJUST');
  if kind = 'R';
    contra = set_acct('UNBILLED');
  endif;
  if qty <> 0;
    monitor;
      stock = exact;
      if qty < 0;
        value = 0;
      elseif unitcost = 0 and (kind = 'A' or not user_can('money.cost'));
        eval(h) value = stock * item.cost;
      else;
        eval(h) value = qty * unitcost;
      endif;
    on-error;
      return problem('qty': 'That value is too large.');
    endmon;
  endif;

  result = item_move(id: kind: stock: value: movedate: ref: contra);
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
  dcl-s unit   varchar(6);

  result = user_may('');
  if not result.ok;
    return result;
  elseif qty = 0;
    return problem('qty': 'Type a quantity.');
  elseif movedate < d'2000-01-01' or movedate > %date() + %years(1);
    return problem('movedate': 'Check the date.');
  endif;

  // Lock the item's stock until the caller is done
  exec sql update klstock set onhand = onhand where itemid = :id;
  if sqlcode = 100;
    return problem('': 'There is no item ' + %char(id) + '.');
  elseif sqlcode < 0;
    return sqlProblem('lock the stock');
  endif;
  exec sql select s.onhand, s.value, i.sku, i.unit
             into :onhand, :stock, :sku, :unit
             from klstock s join klitem i on i.id = s.itemid
            where s.itemid = :id;
  if sqlcode < 0;
    return sqlProblem('read the stock');
  endif;

  if qty < 0;
    if onhand = 0;
      return problem('qty': 'There is no ' + sku + ' in stock.');
    elseif onhand + qty < 0;
      return problem('qty': 'There are only ' + %char(onhand) + ' ' + unit
                          + ' of ' + sku + ' in stock.');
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
        if qty > 0;
          entry.descr = 'Returned ' + sku;
        endif;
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
    lines(1).acctno = set_acct('INVENTORY');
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
  exec sql insert into klmove
                  (itemid, movedate, kind, qty, value, ref, entryid, movedby)
           values (:mov.itemid, :mov.movedate, :mov.kind, :mov.qty,
                   :mov.value, :mov.ref, nullif(:mov.entryid, 0),
                   :mov.movedby);
  if sqlcode < 0;
    return sqlProblem('save the movement');
  endif;
  exec sql update klstock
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

  result = user_may('items.see');
  if not result.ok;
    return result;
  endif;
  seeCost = user_can('money.cost');

  exec sql declare movelist cursor with hold for
    select id, itemid, movedate, kind, qty, value, ref,
           coalesce(entryid, 0), movedby, moved
      from klmove
     where itemid = :id and active = 'Y'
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
  if not seeCost;
    move.value = 0;
  endif;
  return *on;
end-proc;

dcl-proc item_moveClose export;
  exec sql close movelist;
end-proc;

/copy QRPGLESRC,KLRSLT_C
