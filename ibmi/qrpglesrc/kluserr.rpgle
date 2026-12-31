**free
// Keel: users on a 5250 screen.  Only the screens are here: the rules
// and the data are in service program KLUSERS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLUSERD workstn extdesc('KLUSERD') extfile(*extdesc)
      sfile(USSFL: rrn) sfile(ROSFL: xrrn) indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  add       ind pos(6);
  cancel    ind pos(12);
  sflDsp    ind pos(31);
  sflClr    ind pos(32);
  sflEnd    ind pos(33);
  roleDsp   ind pos(34);
  roleClr   ind pos(35);
  roleEnd   ind pos(36);
  badOption ind pos(40);
  readOnly  ind pos(50);
  showId    ind pos(51);
  isError   ind pos(61);
  badField  char(5) pos(70);
  badUser   ind pos(70);
  badName   ind pos(71);
  badIbmi   ind pos(73);
  badActive ind pos(74);
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds user   likeds(user_t);
dcl-ds result likeds(result_t);

dcl-s rrn      int(10);
dcl-s xrrn     int(10);
dcl-s roleRows int(10);
dcl-s rowCount int(10);
dcl-s message  varchar(76);
dcl-s failed   ind;

result = user_signOn();
if not result.ok;
  message = result.message;
endif;
loadList();

dow not ind.exit;
  FMSG = message;
  ind.isError = failed;
  write FOOT;
  exfmt USCTL;
  message = '';
  failed = *off;

  if ind.exit or ind.cancel;
    leave;
  endif;

  // Stay on the page being looked at
  if CSRRRN > 0 and CSRRRN <= rowCount;
    TOPREC = CSRRRN;
  endif;

  if ind.add;
    showUser('A': 0);
    if not ind.exit;
      loadList();
    endif;
  elseif optionsAreValid();
    processOptions();
  endif;
enddo;

*inlr = *on;
return;

// ---------------------------------------------------------------
dcl-proc loadList;
  ind.sflDsp = *off;
  ind.sflEnd = *off;
  ind.sflClr = *on;
  write USCTL;
  ind.sflClr = *off;
  ind.badOption = *off;
  rowCount = 0;

  result = user_listOpen();
  if not result.ok;
    if message = '';
      message = result.message;
    endif;
    failed = *on;
    return;
  endif;

  dow rowCount < MAX_ROWS and user_listNext(user);
    rowCount += 1;
    rrn = rowCount;
    SID = user.id;
    SERR = '';
    SOPT = '';
    SUSER = user.username;
    SNAME = user.name;
    SIBMI = user.ibmiuser;
    SACTIVE = user.active;
    SROLE = user.roles;
    write USSFL;
  enddo;
  user_listClose();

  ind.sflDsp = (rowCount > 0);
  ind.sflEnd = *on;
  if TOPREC > rowCount;
    TOPREC = rowCount;
  endif;
  if TOPREC < 1;
    TOPREC = 1;
  endif;
end-proc;

// ---------------------------------------------------------------
// Mark options that are not 2, 5 or 7.  Nothing runs if any is wrong
// ---------------------------------------------------------------
dcl-proc optionsAreValid;
  dcl-pi *n ind end-pi;
  dcl-s firstBad int(10) inz(0);

  for rrn = 1 to rowCount;
    chain rrn USSFL;
    ind.badOption = not (SOPT = '' or SOPT = '2' or SOPT = '5'
                         or SOPT = '7');
    if ind.badOption and firstBad = 0;
      firstBad = rrn;
    endif;
    if ind.badOption or SERR = 'Y';
      if ind.badOption;
        SERR = 'Y';
      else;
        SERR = '';
      endif;
      update USSFL;
    endif;
  endfor;
  ind.badOption = *off;

  if firstBad > 0;
    TOPREC = firstBad;
    message = 'Use option 2, 5 or 7.';
    failed = *on;
  endif;
  return (firstBad = 0);
end-proc;

// ---------------------------------------------------------------
// Do each option typed.  F12 or a problem stops the ones after it
// ---------------------------------------------------------------
dcl-proc processOptions;
  dcl-s didOne ind inz(*off);

  for rrn = 1 to rowCount;
    chain rrn USSFL;
    if SOPT = '';
      iter;
    endif;
    didOne = *on;
    TOPREC = rrn;
    if SOPT = '2';
      showUser('C': SID);
    elseif SOPT = '7';
      webCode(SID: %trim(SUSER));
      leave;
    else;
      showUser('V': SID);
    endif;
    if ind.exit;
      return;
    endif;
    if ind.cancel or failed;
      leave;
    endif;
  endfor;

  if didOne;
    loadList();
  endif;
end-proc;

// ---------------------------------------------------------------
// Show a one-time code, once: only its hash is kept
// ---------------------------------------------------------------
dcl-proc webCode;
  dcl-pi *n;
    id       int(10) const;
    username varchar(30) const;
  end-pi;
  dcl-s code varchar(14);

  result = user_webCode(id: code);
  if result.ok;
    message = 'Code for ' + username + ': ' + code
            + '. It works once, within a day.';
  else;
    message = result.message;
    failed = *on;
  endif;
end-proc;

// ---------------------------------------------------------------
// The panel.  Mode: A=add, C=change, V=display
// ---------------------------------------------------------------
dcl-proc showUser;
  dcl-pi *n;
    mode char(1) const;
    id   int(10) const;
  end-pi;

  dcl-s ids   int(10) dim(50);
  dcl-s count int(10);

  clear user;
  user.active = 'Y';
  if mode = 'A';
    result = user_may('admin');
  else;
    result = user_get(id: user);
    if result.ok;
      result = user_roles(id: ids: count);
    endif;
  endif;
  if not result.ok;
    message = result.message;
    failed = *on;
    return;
  endif;

  PUSER   = user.username;
  PNAME   = user.name;
  PIBMI   = user.ibmiuser;
  PACTIVE = user.active;
  PCHG = %char(%date(user.changed): *iso) + ' '
       + %char(%time(user.changed): *hms);
  if user.changedby <> '';
    PCHG = %trimr(PCHG) + ' by ' + user.changedby;
  endif;
  PMSG = '';
  ind.isError  = *off;
  ind.badField = *all'0';
  ind.showId   = (mode <> 'A');
  ind.readOnly = (mode = 'V');

  PKEYS = 'Enter=Save   F3=Exit   F12=Cancel';
  select;
    when mode = 'A';
      PTITLE = 'Keel - Add a user';
    when mode = 'C';
      PTITLE = 'Keel - Change a user';
    other;
      PTITLE = 'Keel - Display user';
      PKEYS = 'Enter=Continue   F3=Exit   F12=Cancel';
  endsl;

  loadRoles(ids: count: mode);

  dow *on;
    write USFOOT;
    exfmt USPNL;
    if ind.exit;
      return;
    endif;
    if ind.cancel;
      if mode <> 'V';
        message = 'Nothing was saved.';
      endif;
      return;
    endif;
    if mode = 'V';
      return;
    endif;

    user.username = PUSER;
    user.name     = PNAME;
    user.ibmiuser = PIBMI;
    user.active   = PACTIVE;

    count = 0;
    clear ids;
    for xrrn = 1 to roleRows;
      chain xrrn ROSFL;
      if XSEL <> '' and count < MAX_ROLES;
        count += 1;
        ids(count) = XID;
      endif;
    endfor;
    if RCSRRRN > 0;
      RTOPREC = RCSRRRN;
    endif;
    result = user_save(user: ids: count);
    if result.ok;
      leave;
    endif;

    PMSG = result.message;
    ind.isError   = *on;
    ind.badField  = *all'0';
    ind.badUser   = (result.field = 'username');
    ind.badName   = (result.field = 'name');
    ind.badIbmi   = (result.field = 'ibmiuser');
    ind.badActive = (result.field = 'active');
  enddo;

  if mode = 'A';
    message = user.username + ' was added.';
  else;
    message = user.username + ' was changed.';
  endif;
end-proc;

// ---------------------------------------------------------------
// The roles to choose from, with an X by the ones they have
// ---------------------------------------------------------------
dcl-proc loadRoles;
  dcl-pi *n;
    ids   int(10) dim(50);
    count int(10) const;
    mode  char(1) const;
  end-pi;
  dcl-ds role likeds(role_t);
  dcl-s has ind;

  ind.roleDsp = *off;
  ind.roleEnd = *off;
  ind.roleClr = *on;
  write USPNL;
  ind.roleClr = *off;
  roleRows = 0;
  RTOPREC = 1;

  result = role_listOpen();
  if not result.ok;
    PMSG = result.message;
    ind.isError = *on;
    return;
  endif;
  dow roleRows < MAX_ROWS and role_listNext(role);
    has = count > 0 and %lookup(role.id: ids: 1: count) > 0;
    if not has and (role.active <> 'Y' or mode = 'V');
      iter;
    endif;
    roleRows += 1;
    xrrn = roleRows;
    XID = role.id;
    XNAME = role.name;
    XABOUT = role.about;
    XSEL = '';
    if has;
      XSEL = 'X';
    endif;
    write ROSFL;
  enddo;
  role_listClose();
  ind.roleDsp = (roleRows > 0);
  ind.roleEnd = *on;
end-proc;
