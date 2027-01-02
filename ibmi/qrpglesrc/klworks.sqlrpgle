**free
// Keel: parts lists and work orders.  No screens here.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLSET_H
/copy QRPGLESRC,KLACCT_H
/copy QRPGLESRC,KLUNIT_H
/copy QRPGLESRC,KLITEM_H
/copy QRPGLESRC,KLWORK_H

dcl-ds rec likeds(work_t);
dcl-ds prt likeds(part_t);
dcl-s wantAll char(1);
dcl-s seeCost ind;
dcl-s wantLive char(1);

exec sql set option commit = *chg, closqlcsr = *endactgrp, naming = *sys,
                    datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc bom_get export;
  dcl-pi *n likeds(result_t);
    itemid int(10) value;
    parts  likeds(part_t) dim(40);
    count  int(10);
  end-pi;
  dcl-ds result likeds(result_t);

  count = 0;
  result = user_may('items.see');
  if not result.ok;
    return result;
  endif;

  exec sql declare bomlines cursor with hold for
    select b.partid, i.sku, i.name, b.qty, dec(0, 13, 3), s.onhand,
           b.unit, i.unit
      from klbom b
      join klitem i on i.id = b.partid
      join klstock s on s.itemid = b.partid
     where b.itemid = :itemid and b.active = 'Y'
     order by i.sku
     for read only
     with nc;

  exec sql close bomlines;
  exec sql open bomlines;
  if sqlcode < 0;
    return sqlProblem('read the parts list');
  endif;
  dow count < WORK_MAXPARTS;
    exec sql fetch bomlines into :prt;
    if sqlcode < 0;
      result = sqlProblem('read the parts list');
      exec sql close bomlines;
      return result;
    elseif sqlcode = 100;
      leave;
    endif;
    count += 1;
    parts(count) = prt;
  enddo;
  exec sql close bomlines;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc bom_save export;
  dcl-pi *n likeds(result_t);
    itemid int(10) value;
    parts  likeds(part_t) dim(40);
    count  int(10) value;
  end-pi;
  dcl-ds first  likeds(result_t);
  dcl-ds result likeds(result_t);
  dcl-ds item   likeds(item_t);
  dcl-s num packed(31: 14);
  dcl-s den packed(31: 14);
  dcl-s i int(10);
  dcl-s j int(10);

  result = user_may('items.parts');
  if not result.ok;
    return result;
  elseif count < 0 or count > WORK_MAXPARTS;
    return problem('': 'A parts list can have up to '
                     + %char(WORK_MAXPARTS) + ' parts.');
  endif;
  result = item_get(itemid: item);
  if not result.ok;
    return result;
  elseif item.type <> 'M';
    return problem('': item.sku + ' is bought, so it has no parts list.');
  endif;

  first = fine();
  for i = 1 to count;
    parts(i).name = '';
    result = item_find(parts(i).sku: item);
    if result.ok;
      parts(i).itemid = item.id;
      parts(i).sku = item.sku;
      parts(i).name = item.name;
      if item.id = itemid;
        result = problem('': 'An item can''t be a part of itself.');
      elseif item.active <> 'Y';
        result = problem('': 'Item ' + item.sku + ' is not active.');
      elseif parts(i).qty <= 0;
        result = problem('': 'Type a quantity above 0.');
      else;
        result = unit_factor(item.id: parts(i).unit: num: den);
      endif;
      parts(i).kept = item.unit;
      for j = 1 to i - 1;
        if result.ok and parts(j).itemid = item.id;
          result = problem('': item.sku + ' is on the list twice.');
        endif;
      endfor;
    endif;
    if not result.ok and first.ok;
      first = problem('line' + %char(i): result.message);
    endif;
  endfor;
  if not first.ok;
    return first;
  endif;

  result = writeBom(itemid: parts: count);
  if result.ok;
    exec sql commit;
    if sqlcode < 0;
      result = sqlProblem('finish the parts list');
    endif;
  endif;
  if not result.ok;
    exec sql rollback;
    return result;
  endif;
  log_event('items': itemid: 'parts');
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc writeBom;
  dcl-pi *n likeds(result_t);
    itemid int(10) value;
    parts  likeds(part_t) dim(40);
    count  int(10) value;
  end-pi;
  dcl-s i     int(10);
  dcl-s loops int(10);

  // Lock the item, so that two people can't mix their lists together
  exec sql update klstock set onhand = onhand
            where itemid = :itemid;
  if sqlcode < 0;
    return sqlProblem('lock the item');
  endif;
  // The old parts stay, archived
  exec sql update klbom set active = 'N' where itemid = :itemid;
  if sqlcode < 0;
    return sqlProblem('replace the parts list');
  endif;
  for i = 1 to count;
    prt = parts(i);
    exec sql merge into klbom b
             using (values (:itemid, :prt.itemid, :prt.qty, :prt.unit))
                   as n (itemid, partid, qty, unit)
                on b.itemid = n.itemid and b.partid = n.partid
              when matched then update set qty = n.qty, unit = n.unit,
                                           active = 'Y'
              when not matched then insert (itemid, partid, qty, unit)
                   values (n.itemid, n.partid, n.qty, n.unit);
    if sqlcode < 0;
      return sqlProblem('save the parts');
    endif;
  endfor;

  // Follow the parts of the parts, to see if they lead back here
  exec sql with parts_of (partid, depth) as (
             select partid, 1 from klbom
              where itemid = :itemid and active = 'Y'
             union all
             select b.partid, p.depth + 1
               from parts_of p, klbom b
              where b.itemid = p.partid and b.active = 'Y'
                and p.depth < 20
                and p.partid <> :itemid)
           select count(*) into :loops from parts_of
            where partid = :itemid or depth >= 20;
  if sqlcode < 0;
    return sqlProblem('check the parts list');
  elseif loops > 0;
    return problem('': 'One of these parts is itself made from this item, '
                     + 'at some level.');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc work_get export;
  dcl-pi *n likeds(result_t);
    id    int(10) value;
    work  likeds(work_t);
    parts likeds(part_t) dim(40);
    count int(10);
  end-pi;
  dcl-ds result likeds(result_t);

  count = 0;
  result = user_may('work.see');
  if result.ok;
    result = readWork(id: work: parts: count);
  endif;
  if result.ok and not user_can('money.cost');
    work.cost = 0;
  endif;
  return result;
end-proc;

// Without the right or the hiding, for use in here
dcl-proc readWork;
  dcl-pi *n likeds(result_t);
    id    int(10) value;
    work  likeds(work_t);
    parts likeds(part_t) dim(40);
    count int(10);
  end-pi;
  dcl-ds result likeds(result_t);

  count = 0;
  exec sql select w.id, w.itemid, i.sku, i.name, w.qty, w.duedate,
                  w.status, w.doneqty, w.cost, w.changedby, w.changed,
                  i.unit
             into :rec
             from klwork w
             join klitem i on i.id = w.itemid
            where w.id = :id
             with nc;
  if sqlcode = 100;
    return problem('': 'There is no work order ' + %char(id) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the work order');
  endif;

  exec sql declare workparts cursor with hold for
    select p.partid, i.sku, i.name, dec(0, 11, 4), p.need, s.onhand,
           i.unit, i.unit
      from klworkpt p
      join klitem i on i.id = p.partid
      join klstock s on s.itemid = p.partid
     where p.workid = :id
     order by i.sku
     for read only
     with nc;

  exec sql close workparts;
  exec sql open workparts;
  if sqlcode < 0;
    return sqlProblem('read the parts');
  endif;
  dow count < WORK_MAXPARTS;
    exec sql fetch workparts into :prt;
    if sqlcode < 0;
      result = sqlProblem('read the parts');
      exec sql close workparts;
      return result;
    elseif sqlcode = 100;
      leave;
    endif;
    count += 1;
    parts(count) = prt;
  enddo;
  exec sql close workparts;

  work = rec;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc work_add export;
  dcl-pi *n likeds(result_t);
    work likeds(work_t);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds item   likeds(item_t);
  dcl-s num   packed(31: 14);
  dcl-s den   packed(31: 14);
  dcl-s exact packed(19: 6);
  dcl-s made int(10);

  result = user_may('work.add');
  if not result.ok;
    return result;
  endif;
  result = item_find(work.sku: item);
  if not result.ok;
    return result;
  endif;
  work.itemid = item.id;
  work.sku = item.sku;
  work.name = item.name;
  if item.type <> 'M' or item.active <> 'Y';
    return problem('sku': 'Choose an active item that is made here.');
  elseif work.qty <= 0;
    return problem('qty': 'Type a quantity above 0.');
  elseif work.duedate < d'2000-01-01';
    return problem('duedate': 'Check the date.');
  endif;
  result = unit_factor(item.id: work.unit: num: den);
  if result.ok;
    result = unit_convert(work.qty: num: den: 3: exact);
  endif;
  if result.ok and (exact = 0 or exact > 9999999999.999);
    result = problem('qty': 'That doesn''t come to a quantity in '
                          + item.unit + '.');
  endif;
  if not result.ok;
    return result;
  endif;
  work.qty = exact;
  work.unit = item.unit;

  rec = work;
  rec.changedby = user_current();
  exec sql select id into :rec.id from final table (
    insert into klwork (itemid, qty, duedate, changedby)
    values (:rec.itemid, :rec.qty, :rec.duedate, :rec.changedby));
  if sqlcode < 0;
    result = sqlProblem('save the work order');
  else;
    exec sql insert into klworkpt (workid, partid, need)
             select :rec.id, b.partid,
                    dec(round(decfloat(b.qty) * :rec.qty * v.num / v.den,
                              3), 13, 3)
               from klbom b
               left join klitemun v on v.itemid = b.partid
                                   and v.unit = b.unit
              where b.itemid = :rec.itemid and b.active = 'Y';
    made = sqlerrd(3);
    if sqlcode < 0;
      result = sqlProblem('copy the parts list');
    elseif sqlcode = 100 or made = 0;
      result = problem('sku': item.sku + ' has no parts list yet.');
    endif;
  endif;
  if result.ok;
    exec sql commit;
    if sqlcode < 0;
      result = sqlProblem('finish the work order');
    endif;
  endif;
  if not result.ok;
    exec sql rollback;
    return result;
  endif;
  work.id = rec.id;
  log_event('work': rec.id: 'added');
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc work_issue export;
  dcl-pi *n likeds(result_t);
    id       int(10) value;
    movedate date(*iso) value;
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('work.issue');
  if not result.ok;
    return result;
  endif;
  log_start('work': id);
  result = issueParts(id: movedate);
  if result.ok;
    exec sql commit;
    if sqlcode < 0;
      result = sqlProblem('finish issuing');
    endif;
  endif;
  if not result.ok;
    exec sql rollback;
    return result;
  endif;
  log_save('work': id);
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc issueParts;
  dcl-pi *n likeds(result_t);
    id       int(10) value;
    movedate date(*iso) value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds work   likeds(work_t);
  dcl-ds parts  likeds(part_t) dim(40);
  dcl-s count int(10);
  dcl-s i     int(10);
  dcl-s value packed(13: 2);
  dcl-s cost  packed(13: 2) inz(0);
  dcl-s who   varchar(30);

  who = user_current();
  exec sql update klwork set status = 'I', changedby = :who
            where id = :id and status = 'O';
  if sqlcode = 100;
    return problem('': 'Parts can only be issued to an open work order.');
  elseif sqlcode < 0;
    return sqlProblem('lock the work order');
  endif;
  result = readWork(id: work: parts: count);
  if not result.ok;
    return result;
  endif;

  for i = 1 to count;
    if parts(i).need = 0;
      iter;                   // too little to count
    endif;
    value = 0;
    result = item_move(parts(i).itemid: 'I': -parts(i).need: value:
                       movedate: 'Work order ' + %char(id): set_acct('WIP'));
    if not result.ok;
      return result;
    endif;
    cost -= value;
  endfor;
  exec sql update klwork set cost = :cost where id = :id;
  if sqlcode < 0;
    return sqlProblem('save the cost');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc work_finish export;
  dcl-pi *n likeds(result_t);
    id       int(10) value;
    qty      packed(13: 3) value;
    movedate date(*iso) value;
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('work.finish');
  if not result.ok;
    return result;
  elseif qty <= 0;
    return problem('qty': 'Type how many were made.');
  endif;
  log_start('work': id);
  result = finishWork(id: qty: movedate);
  if result.ok;
    exec sql commit;
    if sqlcode < 0;
      result = sqlProblem('finish the work order');
    endif;
  endif;
  if not result.ok;
    exec sql rollback;
    return result;
  endif;
  log_save('work': id);
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc finishWork;
  dcl-pi *n likeds(result_t);
    id       int(10) value;
    qty      packed(13: 3) value;
    movedate date(*iso) value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds work   likeds(work_t);
  dcl-ds parts  likeds(part_t) dim(40);
  dcl-s count int(10);
  dcl-s value packed(13: 2);
  dcl-s who   varchar(30);

  who = user_current();
  exec sql update klwork
              set status = 'D', doneqty = :qty, changedby = :who
            where id = :id and status = 'I';
  if sqlcode = 100;
    return problem('': 'Issue the parts first. A work order can only be '
                     + 'finished once.');
  elseif sqlcode < 0;
    return sqlProblem('lock the work order');
  endif;
  result = readWork(id: work: parts: count);
  if not result.ok;
    return result;
  endif;
  value = work.cost;
  return item_move(work.itemid: 'P': qty: value: movedate:
                   'Work order ' + %char(id): set_acct('WIP'));
end-proc;

// ---------------------------------------------------------------
dcl-proc work_cancel export;
  dcl-pi *n likeds(result_t);
    id int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s who varchar(30);

  result = user_may('work.cancel');
  if not result.ok;
    return result;
  endif;
  who = user_current();
  log_start('work': id);
  exec sql update klwork set status = 'X', changedby = :who
            where id = :id and status = 'O'
             with nc;
  if sqlcode = 100;
    return problem('': 'Only an open work order can be cancelled.');
  elseif sqlcode < 0;
    return sqlProblem('cancel the work order');
  endif;
  log_save('work': id);
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc work_listOpen export;
  dcl-pi *n likeds(result_t);
    unfinished ind value;
    archived ind value options(*nopass);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('work.see');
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
  if unfinished;
    wantAll = 'N';
  endif;

  exec sql declare worklist cursor with hold for
    select w.id, w.itemid, i.sku, i.name, w.qty, w.duedate,
           w.status, w.doneqty, w.cost, w.changedby, w.changed
      from klwork w
      join klitem i on i.id = w.itemid
     where w.active = :wantLive
       and (:wantAll = 'Y' or w.status in ('O', 'I'))
     order by w.id desc
     for read only
     with nc;

  exec sql close worklist;
  exec sql open worklist;
  if sqlcode < 0;
    return sqlProblem('list the work orders');
  endif;
  return fine();
end-proc;

dcl-proc work_listNext export;
  dcl-pi *n ind;
    work likeds(work_t);
  end-pi;

  exec sql fetch worklist into :rec;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  work = rec;
  if not seeCost;
    work.cost = 0;
  endif;
  return *on;
end-proc;

dcl-proc work_listClose export;
  exec sql close worklist;
end-proc;

/copy QRPGLESRC,KLRSLT_C
