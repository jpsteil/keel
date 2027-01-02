**free
// Keel: notes on records, telling people about them, and the log of what
// was changed.  No screens here.  The other service programs fill the
// log through here, as they save.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLNOTE_H

dcl-c KINDS ' customers vendors items accounts entries orders shipments +
invoices pos receipts bills work ';

dcl-s  text varchar(6000) ccsid(*utf8);
dcl-ds nte  likeds(note_t);
dcl-ds inb  likeds(inbox_t);

// A record's fields before it was saved, and after
dcl-ds field_t qualified template;
  field varchar(12);
  val   varchar(60);
  needs varchar(20);
end-ds;
dcl-c  MAX_FIELDS 20;
dcl-ds before likeds(field_t) dim(20);
dcl-ds after  likeds(field_t) dim(20);
dcl-ds fld    likeds(field_t);
dcl-s  beforeCount int(10) inz(0);

exec sql set option commit = *chg, closqlcsr = *endactgrp, naming = *sys,
                    datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc maySee;
  dcl-pi *n likeds(result_t);
    kind varchar(10) const;
  end-pi;

  if kind = '' or %scan(' ' + kind + ' ': KINDS) = 0;
    return problem('': 'There are no notes on ' + kind + '.');
  endif;
  return user_may(kind + '.see');
end-proc;

dcl-proc myId;
  dcl-pi *n int(10) end-pi;
  dcl-s me varchar(30);
  dcl-s id int(10);

  me = user_current();
  exec sql select id into :id from kluser where username = :me with nc;
  if sqlcode <> 0;
    return 0;
  endif;
  return id;
end-proc;

// ---------------------------------------------------------------
dcl-proc note_title export;
  dcl-pi *n likeds(result_t);
    kind  varchar(10) const;
    recid int(10) value;
    title varchar(80);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s what varchar(10);
  dcl-s name varchar(80);

  title = '';
  result = maySee(kind);
  if not result.ok;
    return result;
  endif;
  what = kind;
  exec sql select title into :name from kltitle
            where kind = :what and recid = :recid with nc;
  if sqlcode < 0;
    return sqlProblem('look it up');
  elseif sqlcode = 100;
    return problem('': 'There is no such record.');
  endif;
  title = name;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc note_add export;
  dcl-pi *n likeds(result_t);
    kind  varchar(10) const;
    recid int(10) value;
    body  varchar(6000) ccsid(*utf8) const;
    names varchar(30) dim(20) const;
    count int(10) value;
    newId int(10);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s title varchar(80);
  dcl-s what  varchar(10);
  dcl-s right varchar(20);
  dcl-s who   varchar(30);
  dcl-s name  varchar(30);
  dcl-s me    int(10);
  dcl-s id    int(10);
  dcl-s one   int(10);
  dcl-s may   int(10);
  dcl-s ids   int(10) dim(20);
  dcl-s told  int(10) inz(0);
  dcl-s i     int(10);

  newId = 0;
  result = note_title(kind: recid: title);
  if result.ok;
    result = user_may('notes.write');
  endif;
  if not result.ok;
    return result;
  endif;
  text = %trim(body);
  if %len(text) = 0;
    return problem('text': 'Type the note first.');
  endif;
  what = kind;
  right = kind + '.see';
  who = user_current();
  me = myId();

  for i = 1 to count;
    name = %trim(names(i));
    if name = '';
      iter;
    endif;
    exec sql select u.id, (select count(*) from klmay m
                            where m.userid = u.id and m.code = :right)
               into :one, :may
               from kluser u
              where lower(u.username) = lower(:name) and u.active = 'Y'
               with nc;
    if sqlcode < 0;
      return sqlProblem('look up who to tell');
    elseif sqlcode = 100;
      return problem('tell': 'There is no active user ' + name + '.');
    elseif may = 0;
      return problem('tell': name + ' may not see this record.');
    endif;
    if told = 0 or %lookup(one: ids: 1: told) = 0;
      told += 1;
      ids(told) = one;
    endif;
  endfor;

  exec sql select id into :id from final table (
             insert into klnote (kind, recid, body, userid, whoby, wrote)
             values (:what, :recid, :text, :me, :who,
                     current timestamp - current timezone));
  for i = 1 to told;
    if sqlcode < 0;
      leave;
    endif;
    one = ids(i);
    exec sql insert into klnoteto (noteid, userid) values (:id, :one);
  endfor;
  if sqlcode >= 0;
    exec sql commit;
  endif;
  if sqlcode < 0;
    result = sqlProblem('save the note');
    exec sql rollback;
    return result;
  endif;
  newId = id;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc note_remove export;
  dcl-pi *n likeds(result_t);
    id int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s who   varchar(30);
  dcl-s me    int(10);
  dcl-s admin char(1) inz('N');

  result = user_may('notes.write');
  if not result.ok;
    return result;
  endif;
  who = user_current();
  me = myId();
  if user_can('admin');
    admin = 'Y';
  endif;
  exec sql update klnote
              set active = 'N', archby = :who,
                  archived = current timestamp
            where id = :id and active = 'Y'
              and (userid = :me or :admin = 'Y')
             with nc;
  if sqlcode < 0;
    return sqlProblem('remove the note');
  elseif sqlcode = 100;
    return problem('': 'Only who wrote a note, or an administrator, '
                     + 'can remove it.');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc note_seen export;
  dcl-pi *n likeds(result_t);
    id int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s me int(10);

  result = user_may('');
  if not result.ok;
    return result;
  endif;
  me = myId();
  exec sql update klnoteto set seen = current timestamp
            where userid = :me and seen is null
              and (:id = 0 or noteid = :id)
             with nc;
  if sqlcode < 0;
    return sqlProblem('mark it as seen');
  endif;
  return fine();
end-proc;

dcl-proc note_unread export;
  dcl-pi *n int(10) end-pi;
  dcl-ds result likeds(result_t);
  dcl-s me    int(10);
  dcl-s count int(10);

  result = user_may('');
  if not result.ok;
    return 0;
  endif;
  me = myId();
  exec sql select count(*) into :count from klinbox
            where userid = :me and seen = 'N' with nc;
  if sqlcode < 0;
    return 0;
  endif;
  return count;
end-proc;

// ---------------------------------------------------------------
dcl-proc note_listOpen export;
  dcl-pi *n likeds(result_t);
    kind    varchar(10) const;
    recid   int(10) value;
    changes ind value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s what varchar(10) static;
  dcl-s rec  int(10) static;
  dcl-s me   int(10) static;
  dcl-s log  char(1) static;

  exec sql declare notelist cursor for
    select f.type, f.id, f.name,
           timestamp(f.wrote + current timezone, 0),
           cast(f.tells as varchar(400)),
           case f.type when 'N' then f.body else f.says end
      from klfeed f
     where f.kind = :what and f.recid = :rec
       and (f.type = 'N' or :log = 'Y')
       and (f.needs = '' or exists (select 1 from klmay m
             where m.userid = :me and m.code = f.needs))
     order by f.wrote desc, f.type, f.id desc
     for read only with nc;

  result = maySee(kind);
  if not result.ok;
    return result;
  endif;
  what = kind;
  rec = recid;
  me = myId();
  log = 'N';
  if changes;
    log = 'Y';
  endif;
  exec sql close notelist;
  exec sql open notelist;
  if sqlcode < 0;
    return sqlProblem('list the notes');
  endif;
  return fine();
end-proc;

dcl-proc note_listNext export;
  dcl-pi *n ind;
    note likeds(note_t);
  end-pi;

  exec sql fetch notelist into :nte;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  note = nte;
  return *on;
end-proc;

dcl-proc note_listClose export;
  exec sql close notelist;
end-proc;

// ---------------------------------------------------------------
dcl-proc note_inboxOpen export;
  dcl-pi *n likeds(result_t);
    all ind value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s me   int(10) static;
  dcl-s seen char(1) static;

  exec sql declare inbox cursor for
    select i.id, i.kind, i.recid, i.name,
           timestamp(i.wrote + current timezone, 0), i.seen,
           coalesce((select t.title from kltitle t
                      where t.kind = i.kind and t.recid = i.recid), '')
      from klinbox i
     where i.userid = :me and (i.seen = 'N' or :seen = 'Y')
     order by i.id desc
     for read only with nc;

  result = user_may('');
  if not result.ok;
    return result;
  endif;
  me = myId();
  seen = 'N';
  if all;
    seen = 'Y';
  endif;
  exec sql close inbox;
  exec sql open inbox;
  if sqlcode < 0;
    return sqlProblem('list your notes');
  endif;
  return fine();
end-proc;

dcl-proc note_inboxNext export;
  dcl-pi *n ind;
    one likeds(inbox_t);
  end-pi;

  exec sql fetch inbox into :inb;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  one = inb;
  return *on;
end-proc;

dcl-proc note_inboxClose export;
  exec sql close inbox;
end-proc;

// ---------------------------------------------------------------
dcl-proc note_peopleOpen export;
  dcl-pi *n likeds(result_t);
    kind   varchar(10) const;
    search varchar(40) const;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s right varchar(20) static;
  dcl-s like  varchar(40) static;

  exec sql declare people cursor for
    select u.id, u.username, u.name
      from kluser u join klmay m on m.userid = u.id and m.code = :right
     where u.active = 'Y'
       and (:like = '' or locate(upper(:like), upper(u.name)) > 0
                       or locate(upper(:like), upper(u.username)) > 0)
     order by upper(u.name), u.id
     for read only with nc;

  result = maySee(kind);
  if result.ok;
    result = user_may('notes.write');
  endif;
  if not result.ok;
    return result;
  endif;
  right = kind + '.see';
  like = %trim(search);
  exec sql close people;
  exec sql open people;
  if sqlcode < 0;
    return sqlProblem('list who can be told');
  endif;
  return fine();
end-proc;

dcl-proc note_peopleNext export;
  dcl-pi *n ind;
    id       int(10);
    username varchar(30);
    name     varchar(40);
  end-pi;
  dcl-s i int(10);
  dcl-s u varchar(30);
  dcl-s n varchar(40);

  exec sql fetch people into :i, :u, :n;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  id = i;
  username = u;
  name = n;
  return *on;
end-proc;

dcl-proc note_peopleClose export;
  exec sql close people;
end-proc;

// ---------------------------------------------------------------
dcl-proc readFields;
  dcl-pi *n int(10);
    kind   varchar(10) const;
    recid  int(10) value;
    fields likeds(field_t) dim(20);
  end-pi;
  dcl-s what  varchar(10) static;
  dcl-s rec   int(10) static;
  dcl-s count int(10) inz(0);

  // With hold, as the caller may commit
  exec sql declare fieldlist cursor with hold for
    select field, val, needs from klfields
     where kind = :what and recid = :rec
     order by seq
     for read only with nc;

  clear fields;
  what = kind;
  rec = recid;
  exec sql close fieldlist;
  exec sql open fieldlist;
  if sqlcode < 0;
    return 0;
  endif;
  dow count < MAX_FIELDS;
    exec sql fetch fieldlist into :fld;
    if sqlcode < 0 or sqlcode = 100;
      leave;
    endif;
    count += 1;
    fields(count) = fld;
  enddo;
  exec sql close fieldlist;
  return count;
end-proc;

dcl-proc log_start export;
  dcl-pi *n;
    kind  varchar(10) const;
    recid int(10) value;
  end-pi;

  beforeCount = 0;
  if recid <> 0;
    beforeCount = readFields(kind: recid: before);
  endif;
end-proc;

dcl-proc log_save export;
  dcl-pi *n;
    kind  varchar(10) const;
    recid int(10) value;
  end-pi;
  dcl-s count int(10);
  dcl-s i     int(10);

  if beforeCount = 0;
    log_event(kind: recid: 'added');
    return;
  endif;
  count = readFields(kind: recid: after);
  if count <> beforeCount;
    return;
  endif;
  for i = 1 to count;
    if after(i).val = before(i).val;
      iter;
    elseif after(i).field = 'active' and after(i).val = 'N';
      log_event(kind: recid: 'archived');
    elseif after(i).field = 'active';
      log_event(kind: recid: 'restored');
    else;
      writeLog(kind: recid: after(i).field: before(i).val: after(i).val:
               after(i).needs);
    endif;
  endfor;
  beforeCount = 0;
end-proc;

dcl-proc log_event export;
  dcl-pi *n;
    kind  varchar(10) const;
    recid int(10) value;
    what  varchar(12) const;
    value varchar(60) const options(*nopass);
    needs varchar(20) const options(*nopass);
  end-pi;
  dcl-s val  varchar(60);
  dcl-s need varchar(20);

  if %parms >= %parmnum(value);
    val = value;
  endif;
  if %parms >= %parmnum(needs);
    need = needs;
  endif;
  writeLog(kind: recid: what: '': val: need);
end-proc;

dcl-proc writeLog;
  dcl-pi *n;
    kind   varchar(10) const;
    recid  int(10) value;
    field  varchar(12) const;
    oldval varchar(60) const;
    newval varchar(60) const;
    needs  varchar(20) const;
  end-pi;
  dcl-s k   varchar(10);
  dcl-s f   varchar(12);
  dcl-s o   varchar(60);
  dcl-s n   varchar(60);
  dcl-s r   varchar(20);
  dcl-s who varchar(30);

  k = kind;
  f = field;
  o = oldval;
  n = newval;
  r = needs;
  who = user_current();
  exec sql insert into kllog (kind, recid, field, oldval, newval, needs,
                              whoby, logged)
           values (:k, :recid, :f, :o, :n, :r, :who,
                   current timestamp - current timezone)
             with nc;
end-proc;

/copy QRPGLESRC,KLRSLT_C
