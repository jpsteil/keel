**free
// Keel: units of measure, and how they convert.  No screens here.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLARCH_H
/copy QRPGLESRC,KLUNIT_H

dcl-ds rec likeds(unit_t);
dcl-ds own likeds(itun_t);
dcl-ds use likeds(use_t);
dcl-s wanted   varchar(40);
dcl-s wantKind char(1);
dcl-s wantLive char(1);

exec sql set option commit = *chg, closqlcsr = *endactgrp, naming = *sys,
                    datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc unit_get export;
  dcl-pi *n likeds(result_t);
    id   int(10) value;
    unit likeds(unit_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('items.see');
  if not result.ok;
    return result;
  endif;
  exec sql select id, code, name, kind, factor, active, changedby, changed
             into :rec
             from klunit where id = :id
             with nc;
  if sqlcode = 100;
    return problem('': 'There is no unit ' + %char(id) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the unit');
  endif;
  unit = rec;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc unit_check export;
  dcl-pi *n likeds(result_t);
    code varchar(6);
  end-pi;
  dcl-s active char(1);
  dcl-s this   varchar(6);

  code = %upper(%trim(code));
  this = code;
  exec sql select active into :active from klunit where code = :this
             with nc;
  if sqlcode = 100;
    return problem('unit': 'There is no unit ' + this
                         + '. Press F4 for a list.');
  elseif sqlcode < 0;
    return sqlProblem('find the unit');
  elseif active <> 'Y';
    return problem('unit': 'Unit ' + this + ' is not active.');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc unit_save export;
  dcl-pi *n likeds(result_t);
    unit likeds(unit_t);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-ds was    likeds(unit_t);

  if unit.id = 0;
    result = user_may('units.add');
  else;
    result = user_may('units.change');
  endif;
  if not result.ok;
    return result;
  endif;

  clear was;
  if unit.id <> 0;
    result = unit_get(unit.id: was);
    if not result.ok;
      return result;
    endif;
  endif;
  rec = unit;
  rec.code      = %upper(%trim(rec.code));
  rec.name      = %trim(rec.name);
  rec.kind      = %upper(rec.kind);
  rec.active    = %upper(rec.active);
  rec.changedby = user_current();

  if rec.code = '';
    return problem('code': 'Type a code, such as DOZ.');
  elseif %scan(' ': rec.code) > 0;
    return problem('code': 'The code can''t have spaces in it.');
  elseif rec.name = '';
    return problem('name': 'Type a name.');
  elseif %scan(rec.kind: 'CWLAVTP') = 0;
    return problem('kind': 'The kind must be C, W, L, A, V, T or P.');
  elseif rec.kind = 'P' and rec.factor <> 0;
    return problem('factor': 'A pack has no size here. Each item says '
                           + 'what is in its packs.');
  elseif rec.kind <> 'P' and rec.factor <= 0;
    return problem('factor': 'Type a size above 0.');
  elseif rec.active <> 'Y' and rec.active <> 'N';
    return problem('active': 'Active must be Y or N.');
  endif;

  if rec.id <> 0 and was.active <> rec.active;
    result = arch_check('units': rec.id: (rec.active = 'N'));
    if not result.ok;
      return result;
    endif;
  endif;
  if rec.id <> 0 and (was.code <> rec.code or was.kind <> rec.kind);
    result = inUse(was.code);
    if not result.ok;
      result.field = 'code';
      if was.code = rec.code;
        result.field = 'kind';
      endif;
      return result;
    endif;
  endif;

  if rec.id = 0;
    exec sql select id into :rec.id from final table (
      insert into klunit (code, name, kind, factor, active, changedby)
      values (:rec.code, :rec.name, :rec.kind, :rec.factor, :rec.active,
              :rec.changedby));
  else;
    exec sql update klunit
                set code = :rec.code, name = :rec.name, kind = :rec.kind,
                    factor = :rec.factor, active = :rec.active,
                    changedby = :rec.changedby
              where id = :rec.id and changed = :rec.changed;
  endif;
  if sqlcode = 100;
    result = problem('': 'Someone else changed this unit. '
                       + 'Open it again to see the change.');
  elseif sqlcode = -803;
    result = problem('code': 'There is already a unit ' + rec.code + '.');
  elseif sqlcode < 0;
    result = sqlProblem('save the unit');
  endif;
  if not result.ok;
    exec sql rollback;
    return result;
  endif;
  exec sql commit;
  return unit_get(rec.id: unit);
end-proc;

// ---------------------------------------------------------------
// Not ok if any item, parts list or order has this unit
// ---------------------------------------------------------------
dcl-proc inUse;
  dcl-pi *n likeds(result_t);
    code varchar(6) const;
  end-pi;
  dcl-s this  varchar(6);
  dcl-s times int(10);

  this = code;
  exec sql select count(*) into :times from (
             select 1 as n from klitem
              where unit = :this or sellunit = :this or buyunit = :this
             union all select 1 from klitunit where unit = :this
             union all select 1 from klbom where unit = :this
             union all select 1 from klordln where unit = :this
             union all select 1 from klpoln where unit = :this) as x
             with nc;
  if sqlcode < 0;
    return sqlProblem('see where the unit is used');
  elseif times > 0;
    return problem('': this + ' is in use, so its code and kind stay '
                     + 'as they are.');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc unit_listOpen export;
  dcl-pi *n likeds(result_t);
    search   varchar(40) const;
    kind     char(1) value;
    archived ind value options(*nopass);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('items.see');
  if not result.ok;
    return result;
  endif;
  wantLive = 'Y';
  if %parms >= 3;
    if archived;
      wantLive = 'N';
    endif;
  endif;
  wanted = %upper(%trim(search));
  wantKind = kind;

  exec sql declare unitlist cursor with hold for
    select id, code, name, kind, factor, active, changedby, changed
      from klunit
     where active = :wantLive
       and (:wantKind = ' ' or kind = :wantKind)
       and (:wanted = '' or locate(:wanted, code) > 0
                         or locate(:wanted, upper(name)) > 0)
     order by locate(kind, 'CWLAVTP'), factor, code
     for read only
     with nc;

  exec sql close unitlist;
  exec sql open unitlist;
  if sqlcode < 0;
    return sqlProblem('list the units');
  endif;
  return fine();
end-proc;

dcl-proc unit_listNext export;
  dcl-pi *n ind;
    unit likeds(unit_t);
  end-pi;

  exec sql fetch unitlist into :rec;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  unit = rec;
  return *on;
end-proc;

dcl-proc unit_listClose export;
  exec sql close unitlist;
end-proc;

// ---------------------------------------------------------------
dcl-proc unit_factor export;
  dcl-pi *n likeds(result_t);
    itemid int(10) value;
    unit   varchar(6);
    num    packed(31: 14);
    den    packed(31: 14);
  end-pi;
  dcl-s sku varchar(20);

  unit = %upper(%trim(unit));
  use.unit = unit;
  exec sql select unit, name, num, den, how into :use
             from klitemun
            where itemid = :itemid
              and ((:use.unit = '' and how = 'S') or unit = :use.unit)
            order by how desc
            fetch first 1 row only
             with nc;
  if sqlcode = 100;
    exec sql select sku into :sku from klitem where id = :itemid
               with nc;
    return problem('unit': sku + ' can''t be counted in ' + unit
                         + '. F4 shows its units.');
  elseif sqlcode < 0;
    return sqlProblem('convert the unit');
  endif;
  unit = use.unit;
  num = use.num;
  den = use.den;
  return fine();
end-proc;

// ---------------------------------------------------------------
// Done in SQL, whose DECFLOAT keeps 34 digits all the way
// ---------------------------------------------------------------
dcl-proc unit_convert export;
  dcl-pi *n likeds(result_t);
    amount packed(19: 6) value;
    num    packed(31: 14) value;
    den    packed(31: 14) value;
    places int(10) value;
    answer packed(19: 6);
  end-pi;
  dcl-s got packed(19: 6);

  answer = 0;
  exec sql values dec(round(decfloat(:amount) * decfloat(:num)
                            / decfloat(:den), :places), 19, 6)
             into :got;
  if sqlcode < 0;
    return problem('': 'That is too much to convert.');
  endif;
  answer = got;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc itun_get export;
  dcl-pi *n likeds(result_t);
    itemid int(10) value;
    lines  likeds(itun_t) dim(20);
    count  int(10);
  end-pi;
  dcl-ds result likeds(result_t);

  count = 0;
  result = user_may('items.see');
  if not result.ok;
    return result;
  endif;

  exec sql declare ownlist cursor with hold for
    select x.unit, u.name, x.unitqty, x.stockqty
      from klitunit x join klunit u on u.code = x.unit
     where x.itemid = :itemid and x.active = 'Y'
     order by decfloat(x.stockqty) / x.unitqty, x.unit
     for read only
     with nc;

  exec sql close ownlist;
  exec sql open ownlist;
  if sqlcode < 0;
    return sqlProblem('read the conversions');
  endif;
  dow count < ITUN_MAXLINES;
    exec sql fetch ownlist into :own;
    if sqlcode < 0;
      result = sqlProblem('read the conversions');
      exec sql close ownlist;
      return result;
    elseif sqlcode = 100;
      leave;
    endif;
    count += 1;
    lines(count) = own;
  enddo;
  exec sql close ownlist;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc itun_save export;
  dcl-pi *n likeds(result_t);
    itemid int(10) value;
    lines  likeds(itun_t) dim(20);
    count  int(10) value;
  end-pi;
  dcl-ds first  likeds(result_t);
  dcl-ds result likeds(result_t);
  dcl-s kept  varchar(6);
  dcl-s kind  char(1);
  dcl-s kinds char(1) dim(20);
  dcl-s itsKind char(1);
  dcl-s i     int(10);
  dcl-s j     int(10);

  result = user_may('items.change');
  if not result.ok;
    return result;
  elseif count < 0 or count > ITUN_MAXLINES;
    return problem('': 'An item can have up to '
                     + %char(ITUN_MAXLINES) + ' conversions.');
  endif;
  exec sql select i.unit, coalesce(u.kind, 'P') into :kept, :kind
             from klitem i left join klunit u on u.code = i.unit
            where i.id = :itemid
             with nc;
  if sqlcode = 100;
    return problem('': 'There is no item ' + %char(itemid) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the item');
  endif;

  first = fine();
  for i = 1 to count;
    lines(i).name = '';
    result = unit_check(lines(i).unit);
    own = lines(i);
    if result.ok;
      exec sql select name, kind into :own.name, :itsKind
                 from klunit where code = :own.unit
                 with nc;
      if sqlcode < 0;
        return sqlProblem('read the unit');
      endif;
      kinds(i) = itsKind;
      lines(i).name = own.name;
      if own.unit = kept;
        result = problem('': 'The item is kept in ' + kept + ' itself.');
      elseif kinds(i) <> 'P' and kinds(i) = kind;
        result = problem('': own.unit + ' and ' + kept
                           + ' convert by themselves.');
      elseif own.unitqty <= 0 or own.stockqty <= 0;
        result = problem('': 'Type both quantities, above 0.');
      endif;
      for j = 1 to i - 1;
        if result.ok and lines(j).unit = own.unit;
          result = problem('': own.unit + ' is on the list twice.');
        elseif result.ok and kinds(i) <> 'P' and kinds(j) = kinds(i);
          result = problem('': own.unit + ' converts by itself, through '
                             + lines(j).unit + '.');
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

  result = writeOwn(itemid: lines: count);
  if result.ok;
    exec sql commit;
    if sqlcode < 0;
      result = sqlProblem('finish the conversions');
    endif;
  endif;
  if not result.ok;
    exec sql rollback;
    return result;
  endif;
  log_event('items': itemid: 'units');
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc writeOwn;
  dcl-pi *n likeds(result_t);
    itemid int(10) value;
    lines  likeds(itun_t) dim(20);
    count  int(10) value;
  end-pi;
  dcl-s i    int(10);
  dcl-s lost varchar(6);

  // Lock the item, so that two people can't mix their lists together
  exec sql update klstock set onhand = onhand
            where itemid = :itemid;
  if sqlcode < 0;
    return sqlProblem('lock the item');
  endif;
  // The old ones stay, archived
  exec sql update klitunit set active = 'N' where itemid = :itemid;
  if sqlcode < 0;
    return sqlProblem('replace the conversions');
  endif;
  for i = 1 to count;
    own = lines(i);
    exec sql merge into klitunit x
             using (values (:itemid, :own.unit, :own.unitqty,
                            :own.stockqty))
                   as n (itemid, unit, unitqty, stockqty)
                on x.itemid = n.itemid and x.unit = n.unit
              when matched then update set unitqty = n.unitqty,
                   stockqty = n.stockqty, active = 'Y'
              when not matched then insert (itemid, unit, unitqty, stockqty)
                   values (n.itemid, n.unit, n.unitqty, n.stockqty);
    if sqlcode < 0;
      return sqlProblem('save the conversions');
    endif;
  endfor;

  // Where the item is used in a unit it can no longer be counted in
  exec sql select x.unit into :lost from (
             select sellunit as unit from klitem where id = :itemid
             union select buyunit from klitem where id = :itemid
             union select unit from klbom
                    where partid = :itemid and active = 'Y') as x
            where x.unit <> '' and not exists (
                  select 1 from klitemun v
                   where v.itemid = :itemid and v.unit = x.unit)
            fetch first 1 row only;
  if sqlcode < 0;
    return sqlProblem('check the conversions');
  elseif sqlcode = 0;
    return problem('': 'The item or a parts list still uses ' + lost
                     + ', so keep a way to convert it.');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc itun_listOpen export;
  dcl-pi *n likeds(result_t);
    itemid int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('items.see');
  if not result.ok;
    return result;
  endif;

  exec sql declare uselist cursor with hold for
    select unit, name, num, den, how
      from klitemun
     where itemid = :itemid
     order by case when how = 'S' then 0 else 1 end,
              decfloat(num) / den, unit
     for read only
     with nc;

  exec sql close uselist;
  exec sql open uselist;
  if sqlcode < 0;
    return sqlProblem('list the units');
  endif;
  return fine();
end-proc;

dcl-proc itun_listNext export;
  dcl-pi *n ind;
    one likeds(use_t);
  end-pi;

  exec sql fetch uselist into :use;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  one = use;
  return *on;
end-proc;

dcl-proc itun_listClose export;
  exec sql close uselist;
end-proc;

/copy QRPGLESRC,KLRSLT_C
