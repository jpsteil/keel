**free
// Keel: roles, and the rights of each, on a 5250 screen.  Only the
// screens are here: the rules and the data are in service program KLUSERS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLROLED workstn extdesc('KLROLED') extfile(*extdesc)
      sfile(RLSFL: rrn) sfile(RTSFL: xrrn) indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  add       ind pos(6);
  cancel    ind pos(12);
  sflDsp    ind pos(31);
  sflClr    ind pos(32);
  sflEnd    ind pos(33);
  rightDsp  ind pos(34);
  rightClr  ind pos(35);
  rightEnd  ind pos(36);
  badOption ind pos(40);
  readOnly  ind pos(50);
  isError   ind pos(61);
  badName   ind pos(70);
  badActive ind pos(71);
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds role   likeds(role_t);
dcl-ds result likeds(result_t);

dcl-s rrn      int(10);
dcl-s xrrn     int(10);
dcl-s rowCount int(10);
dcl-s rights   int(10);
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
  exfmt RLCTL;
  message = '';
  failed = *off;

  if ind.exit or ind.cancel;
    leave;
  endif;
  if CSRRRN > 0 and CSRRRN <= rowCount;
    TOPREC = CSRRRN;
  endif;

  if ind.add;
    showRole('A': 0);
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
  write RLCTL;
  ind.sflClr = *off;
  ind.badOption = *off;
  rowCount = 0;

  result = role_listOpen();
  if not result.ok;
    if message = '';
      message = result.message;
    endif;
    failed = *on;
    return;
  endif;
  dow rowCount < MAX_ROWS and role_listNext(role);
    rowCount += 1;
    rrn = rowCount;
    SID = role.id;
    SERR = '';
    SOPT = '';
    SNAME = role.name;
    SABOUT = role.about;
    SACTIVE = role.active;
    write RLSFL;
  enddo;
  role_listClose();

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
dcl-proc optionsAreValid;
  dcl-pi *n ind end-pi;
  dcl-s firstBad int(10) inz(0);

  for rrn = 1 to rowCount;
    chain rrn RLSFL;
    ind.badOption = (%check(' 25': SOPT) > 0);
    if ind.badOption and firstBad = 0;
      firstBad = rrn;
    endif;
    if ind.badOption or SERR = 'Y';
      SERR = '';
      if ind.badOption;
        SERR = 'Y';
      endif;
      update RLSFL;
    endif;
  endfor;
  ind.badOption = *off;

  if firstBad > 0;
    TOPREC = firstBad;
    message = 'Use one of the options listed.';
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
    chain rrn RLSFL;
    if SOPT = '';
      iter;
    endif;
    didOne = *on;
    TOPREC = rrn;
    if SOPT = '2';
      showRole('C': SID);
    else;
      showRole('V': SID);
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
// The panel.  Mode: A=add, C=change, V=display
// ---------------------------------------------------------------
dcl-proc showRole;
  dcl-pi *n;
    mode char(1) const;
    id   int(10) const;
  end-pi;
  dcl-s codes varchar(20) dim(100);
  dcl-s count int(10);

  clear role;
  role.active = 'Y';
  result = user_may('admin');
  if result.ok and mode <> 'A';
    result = role_get(id: role: codes: count);
  endif;
  if result.ok and mode = 'C' and role.isadmin = 'Y';
    result.ok = *off;
    result.message = 'The administrator role always has every right, and '
                   + 'can''t be changed.';
  endif;
  if not result.ok;
    message = result.message;
    failed = *on;
    return;
  endif;

  PNAME = role.name;
  PABOUT = role.about;
  PACTIVE = role.active;
  PMSG = '';
  ind.isError   = *off;
  ind.badName   = *off;
  ind.badActive = *off;
  ind.readOnly  = (mode = 'V');
  PKEYS = 'Enter=Save   F3=Exit   F12=Cancel';
  select;
    when mode = 'A';
      PTITLE = 'Keel - Add a role';
    when mode = 'C';
      PTITLE = 'Keel - Change a role';
    other;
      PTITLE = 'Keel - Display role';
      PKEYS = 'Enter=Continue   F3=Exit   F12=Cancel';
  endsl;
  loadRights(codes: count: mode);

  dow *on;
    write RTFOOT;
    exfmt RTCTL;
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

    role.name   = PNAME;
    role.about  = PABOUT;
    role.active = PACTIVE;
    count = 0;
    clear codes;
    for xrrn = 1 to rights;
      chain xrrn RTSFL;
      if XSEL <> '';
        count += 1;
        codes(count) = %trim(XCODE);
      endif;
    endfor;
    if RCSRRRN > 0;
      RTOPREC = RCSRRRN;
    endif;
    result = role_save(role: codes: count);
    if result.ok;
      leave;
    endif;
    PMSG = result.message;
    ind.isError   = *on;
    ind.badName   = (result.field = 'name');
    ind.badActive = (result.field = 'active');
  enddo;

  message = 'Role ' + role.name + ' was saved.';
end-proc;

// ---------------------------------------------------------------
// Every right, with an X by the ones this role has
// ---------------------------------------------------------------
dcl-proc loadRights;
  dcl-pi *n;
    codes varchar(20) dim(100);
    count int(10) const;
    mode  char(1) const;
  end-pi;
  dcl-ds all likeds(right_t) dim(100);
  dcl-s total int(10);
  dcl-s i     int(10);
  dcl-s has   ind;

  ind.rightDsp = *off;
  ind.rightEnd = *off;
  ind.rightClr = *on;
  write RTCTL;
  ind.rightClr = *off;
  rights = 0;
  RTOPREC = 1;

  result = role_rights(all: total);
  if not result.ok;
    PMSG = result.message;
    ind.isError = *on;
    return;
  endif;
  for i = 1 to total;
    has = count > 0 and %lookup(all(i).code: codes: 1: count) > 0;
    if mode = 'V' and not has;
      iter;
    endif;
    rights += 1;
    xrrn = rights;
    XCODE = all(i).code;
    XAREA = all(i).area;
    XNAME = all(i).name;
    XSEL = '';
    if has;
      XSEL = 'X';
    endif;
    write RTSFL;
  endfor;
  ind.rightDsp = (rights > 0);
  ind.rightEnd = *on;
end-proc;
