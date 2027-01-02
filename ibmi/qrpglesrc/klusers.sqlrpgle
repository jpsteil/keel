**free
// Keel: who is using it, and what they may do.  No screens here.
// Whose data this is depends on the library list: see KLCOMPR
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H

// The signed-on user, 0 if nobody is.  Shared by every Keel program in
// the same activation group
dcl-s meId     int(10) inz(0);
dcl-s meName   varchar(30);
dcl-s meActive char(1);

// Looked up once after each user_signOn or user_enter
dcl-s meLibrary varchar(10);
// The current library to put back.  Blank if it wasn't changed
dcl-s wasLibrary varchar(10);

dcl-pr qcmdexc extpgm('QSYS/QCMDEXC');
  command char(100) const;
  length  packed(15: 5) const;
end-pr;

dcl-ds rec likeds(user_t);
dcl-ds rol likeds(role_t);
dcl-ds rgt likeds(right_t);
dcl-ds cmp likeds(company_t);
dcl-ds tok likeds(token_t);

exec sql set option commit = *none, closqlcsr = *endactgrp, naming = *sys,
                    datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc user_signOn export;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-s ibmi varchar(18);

  meId = 0;
  meLibrary = '';
  exec sql values user into :ibmi;
  if sqlcode < 0;
    return sqlProblem('see who you are');
  endif;

  exec sql select id into :meId from kluser
            where ibmiuser = :ibmi and active = 'Y';
  if sqlcode < 0;
    meId = 0;
    return sqlProblem('look up your Keel user');
  elseif sqlcode = 100;
    meId = 0;
    return problem('': ibmi + ' has no active Keel user. '
                     + 'Ask a Keel administrator.');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc user_actAs export;
  dcl-pi *n likeds(result_t);
    id int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);

  meId = id;
  result = user_may('');
  if not result.ok;
    meId = 0;
  endif;
  return result;
end-proc;

// ---------------------------------------------------------------
// KLFIRST can hold only one row, so only one person can be first
// ---------------------------------------------------------------
dcl-proc user_first export;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-s ibmi   varchar(18);
  dcl-s name   varchar(30);
  dcl-s users  int(10);
  dcl-s failed int(10);

  exec sql select count(*) into :users from kluser;
  if sqlcode < 0;
    return sqlProblem('look for users');
  elseif users > 0;
    return fine();
  endif;

  exec sql values user into :ibmi;
  if sqlcode < 0;
    return sqlProblem('see who you are');
  endif;
  name = %lower(ibmi);
  exec sql insert into klfirst (id, username) values (1, :name);
  if sqlcode < 0;
    return problem('': 'Someone else is setting up Keel. Try again soon.');
  endif;

  exec sql insert into kluser (username, name, ibmiuser, changedby)
           values (:name, :ibmi, :ibmi, :name);
  if sqlcode = 0;
    exec sql insert into kluserrl (userid, roleid)
             select u.id, r.id from kluser u, klrole r
              where u.username = :name and r.isadmin = 'Y';
  endif;
  if sqlcode <> 0;
    failed = sqlcode;
    exec sql delete from kluser where username = :name;
    exec sql delete from klfirst;
    return problem('': 'Could not add you as the administrator. SQL code '
                     + %char(failed) + '.');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
// Looked up every time, so that taking a right away works at once
// ---------------------------------------------------------------
dcl-proc user_may export;
  dcl-pi *n likeds(result_t);
    right varchar(20) const;
  end-pi;
  dcl-s code varchar(20);
  dcl-s has  int(10);
  dcl-s name varchar(40);

  if meId = 0;
    return problem('': 'Sign on to Keel first.');
  endif;

  code = right;
  exec sql select u.username, u.active,
                  (select count(*) from klmay m
                    where m.userid = u.id and m.code = :code)
             into :meName, :meActive, :has
             from kluser u where u.id = :meId;
  if sqlcode < 0;
    return sqlProblem('check what you may do');
  elseif sqlcode = 100 or meActive <> 'Y';
    return problem('': 'Your Keel user is no longer active.');
  elseif code = '' or has > 0;
    return fine();
  endif;

  exec sql select lower(left(name, 1)) concat substr(name, 2)
             into :name from klright where code = :code;
  if sqlcode <> 0;
    name = code;
  endif;
  return problem('': 'Your roles don''t let you ' + name + '.');
end-proc;

dcl-proc user_can export;
  dcl-pi *n ind;
    right varchar(20) const;
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may(right);
  return result.ok;
end-proc;

// ---------------------------------------------------------------
dcl-proc user_current export;
  dcl-pi *n varchar(30) end-pi;

  if meId = 0;
    return '';
  endif;
  return meName;
end-proc;

// ---------------------------------------------------------------
// Every company there is.  Who may go in is up to each: user_signOn
// ---------------------------------------------------------------
dcl-proc user_companies export;
  dcl-pi *n likeds(result_t);
    companies likeds(company_t) dim(50);
    count     int(10);
  end-pi;

  count = 0;
  exec sql declare mycomps cursor for
    select c.id, c.library, coalesce(nullif(c.name, ''), c.library)
      from klcomp c
     where c.active = 'Y'
     order by c.id
     for read only;
  exec sql close mycomps;
  exec sql open mycomps;
  if sqlcode < 0;
    return sqlProblem('list the companies');
  endif;
  dow count < MAX_COMPANIES;
    exec sql fetch mycomps into :cmp;
    if sqlcode <> 0;
      leave;
    endif;
    count += 1;
    companies(count) = cmp;
  enddo;
  exec sql close mycomps;
  return fine();
end-proc;

// ---------------------------------------------------------------
// The first library in the list with a company's settings in it
// ---------------------------------------------------------------
dcl-proc user_library export;
  dcl-pi *n varchar(10) end-pi;
  dcl-s library varchar(10);

  if meLibrary <> '';
    return meLibrary;
  endif;
  exec sql select l.system_schema_name into :library
             from qsys2.library_list_info l
             join qsys2.systables t
               on t.system_table_schema = l.system_schema_name
              and t.system_table_name = 'KLSET'
            order by l.ordinal_position
            fetch first 1 row only;
  if sqlcode <> 0;
    return '';
  endif;
  meLibrary = %trimr(library);
  return meLibrary;
end-proc;

// ---------------------------------------------------------------
dcl-proc user_enter export;
  dcl-pi *n likeds(result_t);
    library varchar(10) const;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s command varchar(100);

  meId = 0;
  meLibrary = '';
  if library <> '';
    if wasLibrary = '';
      exec sql select system_schema_name into :wasLibrary
                 from qsys2.library_list_info where type = 'CURRENT'
                fetch first 1 row only;
      if sqlcode <> 0;
        wasLibrary = '*CRTDFT';
      endif;
      wasLibrary = %trimr(wasLibrary);
    endif;
    command = 'CHGCURLIB CURLIB(' + library + ')';
    monitor;
      qcmdexc(command: %len(command));
    on-error;
      return problem('': 'Library ' + library + ' can''t be used. '
                       + 'Is it on this system?');
    endmon;
    if user_library() <> library;
      return problem('': 'There is no company in library ' + library + '.');
    endif;
  endif;

  // The very first person in a company is its administrator
  result = user_first();
  if result.ok;
    result = user_signOn();
  endif;
  return result;
end-proc;

// ---------------------------------------------------------------
dcl-proc user_leave export;
  dcl-s command varchar(100);

  meId = 0;
  meLibrary = '';
  if wasLibrary <> '';
    command = 'CHGCURLIB CURLIB(' + wasLibrary + ')';
    wasLibrary = '';
    monitor;
      qcmdexc(command: %len(command));
    on-error;
      // It was deleted meanwhile
    endmon;
  endif;
end-proc;

// ---------------------------------------------------------------
dcl-proc user_get export;
  dcl-pi *n likeds(result_t);
    id   int(10) value;
    user likeds(user_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('admin');
  if not result.ok;
    return result;
  endif;

  clear rec;
  rec.id = id;
  exec sql select u.id, u.username, u.name, coalesce(u.ibmiuser, ''),
                  u.active, u.changedby, u.changed,
                  coalesce((select cast(left(listagg(r.name, ', ')
                                    within group (order by r.id), 60)
                                    as varchar(60))
                              from kluserrl x join klrole r on r.id = x.roleid
                             where x.userid = u.id), '')
             into :rec
             from kluser u where u.id = :rec.id;
  if sqlcode = 100;
    return problem('': 'There is no user ' + %char(id) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the user');
  endif;

  user = rec;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc user_save export;
  dcl-pi *n likeds(result_t);
    user    likeds(user_t);
    roleIds int(10) dim(50);
    count   int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s i    int(10);
  dcl-s id   int(10);

  result = user_may('admin');
  if not result.ok;
    return result;
  endif;

  rec = user;
  rec.username  = %lower(%trim(rec.username));
  rec.name      = %trim(rec.name);
  rec.ibmiuser  = %upper(%trim(rec.ibmiuser));
  rec.active    = %upper(rec.active);
  rec.changedby = meName;

  result = check(roleIds: count);
  if not result.ok;
    return result;
  endif;

  if rec.id = 0;
    exec sql select id into :rec.id from final table (
      insert into kluser
             (username, name, ibmiuser, active, changedby)
      values (:rec.username, :rec.name,
              nullif(:rec.ibmiuser, ''), :rec.active, :rec.changedby));
  else;
    exec sql update kluser
                set username = :rec.username, name = :rec.name,
                    ibmiuser = nullif(:rec.ibmiuser, ''),
                    active = :rec.active, changedby = :rec.changedby
              where id = :rec.id and changed = :rec.changed;
    if sqlcode = 100;
      return problem('': 'Someone else changed this user. '
                       + 'Open it again to see the change.');
    endif;
  endif;
  if sqlcode = -803;
    return problem('': 'That user name or IBM i user is already taken.');
  elseif sqlcode < 0;
    return sqlProblem('save the user');
  endif;

  // Anything that goes wrong here leaves them with less, not more
  exec sql delete from kluserrl where userid = :rec.id;
  for i = 1 to count;
    id = roleIds(i);
    if sqlcode >= 0;
      exec sql insert into kluserrl (userid, roleid) values (:rec.id, :id);
    endif;
  endfor;
  if sqlcode < 0;
    return sqlProblem('save their roles');
  endif;
  // It fails for those who just gave up being an administrator. It is saved
  user.id = rec.id;
  user_get(rec.id: user);
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc check;
  dcl-pi *n likeds(result_t);
    roleIds int(10) dim(50);
    count   int(10) value;
  end-pi;
  dcl-s others  int(10);
  dcl-s i       int(10);
  dcl-s id      int(10);
  dcl-s one     char(1);
  dcl-s isAdmin ind inz(*off);

  if rec.username = '';
    return problem('username': 'Type a user name.');
  elseif %check('abcdefghijklmnopqrstuvwxyz0123456789._-': rec.username) > 0;
    return problem('username': 'Use only letters, digits, dots, dashes '
                             + 'and underscores.');
  elseif rec.name = '';
    return problem('name': 'Type a name.');
  elseif rec.active <> 'Y' and rec.active <> 'N';
    return problem('active': 'Active must be Y or N.');
  endif;

  exec sql select count(*) into :others from kluser
            where username = :rec.username and id <> :rec.id;
  if sqlcode < 0;
    return sqlProblem('check the user name');
  elseif others > 0;
    return problem('username': 'Someone already has that user name.');
  endif;

  if rec.ibmiuser <> '';
    exec sql select count(*) into :others from kluser
              where ibmiuser = :rec.ibmiuser and id <> :rec.id;
    if sqlcode < 0;
      return sqlProblem('check the IBM i user');
    elseif others > 0;
      return problem('ibmiuser': 'Another Keel user has that IBM i user.');
    endif;
  endif;

  if count < 1 or count > MAX_ROLES;
    return problem('roles': 'Choose at least one role.');
  endif;
  for i = 1 to count;
    id = roleIds(i);
    if %lookup(id: roleIds: 1: i) < i;
      return problem('roles': 'A role is there twice.');
    endif;
    exec sql select isadmin into :one from klrole
              where id = :id
                and (active = 'Y' or exists (
                      select 1 from kluserrl
                       where userid = :rec.id and roleid = :id));
    if sqlcode < 0;
      return sqlProblem('check the roles');
    elseif sqlcode = 100;
      return problem('roles': 'There is no active role ' + %char(id) + '.');
    elseif one = 'Y';
      isAdmin = *on;
    endif;
  endfor;

  // Never let the last way in to user administration be closed
  if not isAdmin or rec.active <> 'Y' or rec.ibmiuser = '';
    exec sql select count(*) into :others
               from kluser u join klmay m on m.userid = u.id
              where m.code = 'admin' and u.ibmiuser is not null
                and u.id <> :rec.id;
    if sqlcode < 0;
      return sqlProblem('check the administrators');
    elseif others = 0;
      return problem('roles': 'Keel needs an active administrator '
                           + 'with an IBM i user.');
    endif;
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc user_listOpen export;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('admin');
  if not result.ok;
    return result;
  endif;

  exec sql declare userlist cursor for
    select u.id, u.username, u.name, coalesce(u.ibmiuser, ''), u.active,
           u.changedby, u.changed,
           coalesce((select cast(left(listagg(r.name, ', ')
                             within group (order by r.id), 60)
                             as varchar(60))
                       from kluserrl x join klrole r on r.id = x.roleid
                      where x.userid = u.id), '')
      from kluser u
     order by u.username
     for read only;

  exec sql close userlist;
  exec sql open userlist;
  if sqlcode < 0;
    return sqlProblem('list the users');
  endif;
  return fine();
end-proc;

dcl-proc user_listNext export;
  dcl-pi *n ind;
    user likeds(user_t);
  end-pi;

  exec sql fetch userlist into :rec;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  user = rec;
  return *on;
end-proc;

dcl-proc user_listClose export;
  exec sql close userlist;
end-proc;

// ---------------------------------------------------------------
dcl-proc user_roles export;
  dcl-pi *n likeds(result_t);
    id      int(10) value;
    roleIds int(10) dim(50);
    count   int(10);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s one int(10);

  count = 0;
  clear roleIds;
  result = user_may('admin');
  if not result.ok;
    return result;
  endif;

  exec sql declare theirs cursor for
    select roleid from kluserrl where userid = :id
     order by roleid
     for read only;
  exec sql close theirs;
  exec sql open theirs;
  if sqlcode < 0;
    return sqlProblem('read their roles');
  endif;
  dow count < MAX_ROLES;
    exec sql fetch theirs into :one;
    if sqlcode <> 0;
      leave;
    endif;
    count += 1;
    roleIds(count) = one;
  enddo;
  exec sql close theirs;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc role_get export;
  dcl-pi *n likeds(result_t);
    id    int(10) value;
    role  likeds(role_t);
    codes varchar(20) dim(100);
    count int(10);
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s one varchar(20);

  count = 0;
  clear codes;
  result = user_may('admin');
  if not result.ok;
    return result;
  endif;

  exec sql select id, name, about, isadmin, active, changedby, changed
             into :rol from klrole where id = :id;
  if sqlcode = 100;
    return problem('': 'There is no role ' + %char(id) + '.');
  elseif sqlcode < 0;
    return sqlProblem('read the role');
  endif;
  role = rol;

  exec sql declare itsrights cursor for
    select g.code from klright g
     where g.code <> 'admin' and (:rol.isadmin = 'Y' or exists (
           select 1 from klrolert t
            where t.roleid = :rol.id and t.code = g.code))
     order by g.seq
     for read only;
  exec sql close itsrights;
  exec sql open itsrights;
  if sqlcode < 0;
    return sqlProblem('read its rights');
  endif;
  dow count < MAX_RIGHTS;
    exec sql fetch itsrights into :one;
    if sqlcode <> 0;
      leave;
    endif;
    count += 1;
    codes(count) = one;
  enddo;
  exec sql close itsrights;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc role_save export;
  dcl-pi *n likeds(result_t);
    role  likeds(role_t);
    codes varchar(20) dim(100);
    count int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);
  dcl-s i     int(10);
  dcl-s found int(10);
  dcl-s one   varchar(20);
  dcl-s was   char(1);

  result = user_may('admin');
  if not result.ok;
    return result;
  endif;

  rol = role;
  rol.name      = %trim(rol.name);
  rol.about     = %trim(rol.about);
  rol.active    = %upper(rol.active);
  rol.isadmin   = 'N';
  rol.changedby = meName;
  if rol.name = '';
    return problem('name': 'Type a name.');
  elseif rol.active <> 'Y' and rol.active <> 'N';
    return problem('active': 'Active must be Y or N.');
  elseif count < 0 or count > MAX_RIGHTS;
    return problem('rights': 'That is too many rights.');
  endif;
  exec sql select count(*) into :found from klrole
            where upper(name) = upper(:rol.name) and id <> :rol.id;
  if sqlcode < 0;
    return sqlProblem('check the name');
  elseif found > 0;
    return problem('name': 'There is already a role with that name.');
  endif;
  for i = 1 to count;
    one = codes(i);
    exec sql select count(*) into :found from klright
              where code = :one and code <> 'admin';
    if sqlcode < 0;
      return sqlProblem('check the rights');
    elseif found = 0;
      return problem('rights': 'A role can''t have the right ' + one + '.');
    endif;
  endfor;

  if rol.id = 0;
    exec sql select id into :rol.id from final table (
      insert into klrole (name, about, active, changedby)
      values (:rol.name, :rol.about, :rol.active, :rol.changedby));
  else;
    exec sql select isadmin into :was from klrole where id = :rol.id;
    if sqlcode = 100;
      return problem('': 'There is no role ' + %char(rol.id) + '.');
    elseif sqlcode = 0 and was = 'Y';
      return problem('': 'The administrator role always has every right, '
                       + 'and can''t be changed.');
    endif;
    exec sql update klrole
                set name = :rol.name, about = :rol.about,
                    active = :rol.active, changedby = :rol.changedby
              where id = :rol.id and changed = :rol.changed;
    if sqlcode = 100;
      return problem('': 'Someone else changed this role. '
                       + 'Open it again to see the change.');
    endif;
  endif;
  if sqlcode < 0;
    return sqlProblem('save the role');
  endif;

  // Anything that goes wrong here leaves it with less, not more
  exec sql delete from klrolert where roleid = :rol.id;
  for i = 1 to count;
    one = codes(i);
    if sqlcode >= 0 or sqlcode = -803;      // -803: it's there twice
      exec sql insert into klrolert (roleid, code) values (:rol.id, :one);
    endif;
  endfor;
  if sqlcode < 0 and sqlcode <> -803;
    return sqlProblem('save its rights');
  endif;
  dou found = 0;
    exec sql insert into klrolert (roleid, code)
             select distinct t.roleid, n.needs
               from klrolert t join klrtneed n on n.code = t.code
              where t.roleid = :rol.id and not exists (
                    select 1 from klrolert x
                     where x.roleid = t.roleid and x.code = n.needs);
    found = sqlerrd(3);
    if sqlcode < 0;
      return sqlProblem('add the rights it needs');
    elseif sqlcode = 100;
      found = 0;
    endif;
  enddo;

  role = rol;
  return role_get(rol.id: role: codes: count);
end-proc;

// ---------------------------------------------------------------
dcl-proc role_listOpen export;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('admin');
  if not result.ok;
    return result;
  endif;
  exec sql declare rolelist cursor for
    select id, name, about, isadmin, active, changedby, changed
      from klrole
     order by isadmin desc, active desc, upper(name)
     for read only;
  exec sql close rolelist;
  exec sql open rolelist;
  if sqlcode < 0;
    return sqlProblem('list the roles');
  endif;
  return fine();
end-proc;

dcl-proc role_listNext export;
  dcl-pi *n ind;
    role likeds(role_t);
  end-pi;

  exec sql fetch rolelist into :rol;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  role = rol;
  return *on;
end-proc;

dcl-proc role_listClose export;
  exec sql close rolelist;
end-proc;

// ---------------------------------------------------------------
dcl-proc role_rights export;
  dcl-pi *n likeds(result_t);
    rights likeds(right_t) dim(100);
    count  int(10);
  end-pi;
  dcl-ds result likeds(result_t);

  count = 0;
  result = user_may('admin');
  if not result.ok;
    return result;
  endif;
  exec sql declare allrights cursor for
    select code, area, name from klright where code <> 'admin'
     order by seq
     for read only;
  exec sql close allrights;
  exec sql open allrights;
  if sqlcode < 0;
    return sqlProblem('list the rights');
  endif;
  dow count < MAX_RIGHTS;
    exec sql fetch allrights into :rgt;
    if sqlcode <> 0;
      leave;
    endif;
    count += 1;
    rights(count) = rgt;
  enddo;
  exec sql close allrights;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc user_webCode export;
  dcl-pi *n likeds(result_t);
    id   int(10) value;
    code varchar(14);
  end-pi;
  dcl-pr randomBytes extproc('Qc3GenPRNs');
    data   char(12);
    length int(10) const;
    type   char(1) const;     // 0=real random numbers
    parity char(1) const;     // 0=leave the parity bits alone
    error  char(8);
  end-pr;
  // No I, L, O, U, 0 or 1, which are easily mistaken
  dcl-c LETTERS '23456789ABCDEFGHJKMNPQRSTVWXYZ';
  dcl-ds result likeds(result_t);
  dcl-ds random;
    bytes char(12);
    byte  uns(3) dim(12) overlay(bytes);
  end-ds;
  dcl-ds failed;
    provided  int(10) inz(8);
    available int(10) inz(0);
  end-ds;
  dcl-s plain varchar(12);
  dcl-s i     int(10);

  code = '';
  result = user_get(id: rec);
  if not result.ok;
    return result;
  elseif rec.active <> 'Y';
    return problem('': 'That user is not active.');
  endif;

  dow %len(plain) < 12;
    randomBytes(bytes: %size(bytes): '0': '0': failed);
    if available > 0;
      return problem('': 'Could not make a code.');
    endif;
    for i = 1 to 12;
      // Leave out the last few values, so every letter is as likely
      if byte(i) < 240 and %len(plain) < 12;
        plain += %subst(LETTERS: %rem(byte(i): %len(LETTERS)) + 1: 1);
      endif;
    endfor;
  enddo;

  exec sql merge into klwebpw p
           using (values :rec.id) as u (id) on p.userid = u.id
            when matched then update
                 set codehash = hex(hash_sha256(
                       cast(:plain as varchar(12) ccsid 1208))),
                     codeuntil = current timestamp + 1 day,
                     fails = 0, lockuntil = null
            when not matched then insert (userid, codehash, codeuntil)
                 values (u.id, hex(hash_sha256(
                       cast(:plain as varchar(12) ccsid 1208))),
                     current timestamp + 1 day);
  if sqlcode < 0;
    return sqlProblem('save the code');
  endif;

  code = %subst(plain: 1: 4) + '-' + %subst(plain: 5: 4) + '-'
       + %subst(plain: 9: 4);
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc token_listOpen export;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('admin');
  if not result.ok;
    return result;
  endif;
  exec sql declare toklist cursor for
    select s.id, u.username, s.name,
           date(s.created), date(s.expires)
      from klsess s
      join kluser u on u.id = s.userid
     where s.kind = 'T' and s.expires > current timestamp
     order by u.username, s.id
     for read only;
  exec sql close toklist;
  exec sql open toklist;
  if sqlcode < 0;
    return sqlProblem('list the tokens');
  endif;
  return fine();
end-proc;

dcl-proc token_listNext export;
  dcl-pi *n ind;
    token likeds(token_t);
  end-pi;

  exec sql fetch toklist into :tok;
  if sqlcode < 0 or sqlcode = 100;
    return *off;
  endif;
  token = tok;
  return *on;
end-proc;

dcl-proc token_listClose export;
  exec sql close toklist;
end-proc;

// ---------------------------------------------------------------
dcl-proc token_end export;
  dcl-pi *n likeds(result_t);
    id int(10) value;
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('admin');
  if not result.ok;
    return result;
  endif;
  exec sql delete from klsess s
            where s.id = :id and s.kind = 'T';
  if sqlcode < 0;
    return sqlProblem('take back the token');
  elseif sqlcode = 100;
    return problem('': 'That token isn''t there any more.');
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc fine;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds result likeds(result_t);

  clear result;
  result.ok = *on;
  return result;
end-proc;

dcl-proc problem;
  dcl-pi *n likeds(result_t);
    field   varchar(10) const;
    message varchar(76) const;
  end-pi;
  dcl-ds result likeds(result_t);

  result.ok = *off;
  result.field = field;
  result.message = message;
  return result;
end-proc;

dcl-proc sqlProblem;
  dcl-pi *n likeds(result_t);
    action varchar(30) const;
  end-pi;

  return problem('': 'Could not ' + action + '. SQL code '
                   + %char(sqlcode) + '.');
end-proc;
