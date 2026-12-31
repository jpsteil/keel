**free
// Keel: who is using it, and what they may do.  No screens here.
ctl-opt nomain option(*srcstmt: *nodebugio);

/copy KEEL/QRPGLESRC,KLCOMM_H
/copy KEEL/QRPGLESRC,KLUSER_H

// The signed-on user, 0 if nobody is.  Shared by every Keel program in
// the same activation group
dcl-s meId     int(10) inz(0);
dcl-s meName   varchar(30);
dcl-s meRole   char(1);
dcl-s meActive char(1);

dcl-ds rec likeds(user_t);

exec sql set option commit = *none, closqlcsr = *endactgrp, datfmt = *iso;

// ---------------------------------------------------------------
dcl-proc user_signOn export;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-s ibmi varchar(18);

  meId = 0;
  exec sql values user into :ibmi;
  if sqlcode < 0;
    return sqlProblem('see who you are');
  endif;

  exec sql select id into :meId from keel.kluser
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
  result = user_may('V');
  if not result.ok;
    meId = 0;
  endif;
  return result;
end-proc;

// ---------------------------------------------------------------
// Looked up every time, so that taking a role away works at once
// ---------------------------------------------------------------
dcl-proc user_may export;
  dcl-pi *n likeds(result_t);
    action char(1) value;
  end-pi;

  if meId = 0;
    return problem('': 'Sign on to Keel first.');
  endif;

  exec sql select username, role, active into :meName, :meRole, :meActive
             from keel.kluser where id = :meId;
  if sqlcode < 0;
    return sqlProblem('check what you may do');
  elseif sqlcode = 100 or meActive <> 'Y';
    return problem('': 'Your Keel user is no longer active.');
  endif;

  select;
    when action = 'V';
      return fine();
    when action = 'C' and (meRole = 'A' or meRole = 'U');
      return fine();
    when action = 'C';
      return problem('': 'You may look, but not change anything.');
    when action = 'A' and meRole = 'A';
      return fine();
    other;
      return problem('': 'Only a Keel administrator may do this.');
  endsl;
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
dcl-proc user_get export;
  dcl-pi *n likeds(result_t);
    id   int(10) value;
    user likeds(user_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('A');
  if not result.ok;
    return result;
  endif;

  clear rec;
  rec.id = id;
  exec sql select id, username, name, role, coalesce(ibmiuser, ''),
                  active, changedby, changed
             into :rec
             from keel.kluser where id = :rec.id;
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
    user likeds(user_t);
  end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('A');
  if not result.ok;
    return result;
  endif;

  rec = user;
  rec.username  = %lower(%trim(rec.username));
  rec.name      = %trim(rec.name);
  rec.role      = %upper(rec.role);
  rec.ibmiuser  = %upper(%trim(rec.ibmiuser));
  rec.active    = %upper(rec.active);
  rec.changedby = meName;

  result = check();
  if not result.ok;
    return result;
  endif;

  if rec.id = 0;
    exec sql select id into :rec.id from final table (
      insert into keel.kluser
             (username, name, role, ibmiuser, active, changedby)
      values (:rec.username, :rec.name, :rec.role,
              nullif(:rec.ibmiuser, ''), :rec.active, :rec.changedby));
  else;
    exec sql update keel.kluser
                set username = :rec.username, name = :rec.name,
                    role = :rec.role, ibmiuser = nullif(:rec.ibmiuser, ''),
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

  user = rec;
  exec sql select changed into :rec.changed
             from keel.kluser where id = :rec.id;
  user.changed = rec.changed;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc check;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-s others int(10);

  if rec.username = '';
    return problem('username': 'Type a user name.');
  elseif %check('abcdefghijklmnopqrstuvwxyz0123456789._-': rec.username) > 0;
    return problem('username': 'Use only letters, digits, dots, dashes '
                             + 'and underscores.');
  elseif rec.name = '';
    return problem('name': 'Type a name.');
  elseif rec.role <> 'A' and rec.role <> 'U' and rec.role <> 'V';
    return problem('role': 'The role must be A, U or V.');
  elseif rec.active <> 'Y' and rec.active <> 'N';
    return problem('active': 'Active must be Y or N.');
  endif;

  exec sql select count(*) into :others from keel.kluser
            where username = :rec.username and id <> :rec.id;
  if sqlcode < 0;
    return sqlProblem('check the user name');
  elseif others > 0;
    return problem('username': 'Someone already has that user name.');
  endif;

  if rec.ibmiuser <> '';
    exec sql select count(*) into :others from keel.kluser
              where ibmiuser = :rec.ibmiuser and id <> :rec.id;
    if sqlcode < 0;
      return sqlProblem('check the IBM i user');
    elseif others > 0;
      return problem('ibmiuser': 'Another Keel user has that IBM i user.');
    endif;
  endif;

  // Never let the last way in to user administration be closed
  if rec.role <> 'A' or rec.active <> 'Y' or rec.ibmiuser = '';
    exec sql select count(*) into :others from keel.kluser
              where role = 'A' and active = 'Y' and ibmiuser is not null
                and id <> :rec.id;
    if sqlcode < 0;
      return sqlProblem('check the administrators');
    elseif others = 0;
      return problem('role': 'Keel needs an active administrator '
                           + 'with an IBM i user.');
    endif;
  endif;
  return fine();
end-proc;

// ---------------------------------------------------------------
dcl-proc user_listOpen export;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds result likeds(result_t);

  result = user_may('A');
  if not result.ok;
    return result;
  endif;

  exec sql declare userlist cursor for
    select id, username, name, role, coalesce(ibmiuser, ''), active,
           changedby, changed
      from keel.kluser
     order by username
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
