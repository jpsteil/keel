**free
// Keel: accounts on a 5250 screen.  Only the screens are here: the rules
// and the data are in service program KLACCTS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL/KEEL');

dcl-f KLACCTD workstn extdesc('KEEL/KLACCTD') extfile(*extdesc)
      sfile(ACSFL: rrn) indds(ind);

/copy KEEL/QRPGLESRC,KLCOMM_H
/copy KEEL/QRPGLESRC,KLUSER_H
/copy KEEL/QRPGLESRC,KLACCT_H

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  add       ind pos(6);
  cancel    ind pos(12);
  sflDsp    ind pos(31);
  sflClr    ind pos(32);
  sflEnd    ind pos(33);
  badOption ind pos(40);
  readOnly  ind pos(50);
  adding    ind pos(52);
  isError   ind pos(61);
  badField  char(4) pos(70);
  badAcct   ind pos(70);
  badName   ind pos(71);
  badType   ind pos(72);
  badActive ind pos(73);
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds account likeds(account_t);
dcl-ds result  likeds(result_t);

dcl-s rrn      int(10);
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
  exfmt ACCTL;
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
    showAccount('A': 0);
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
  write ACCTL;
  ind.sflClr = *off;
  ind.badOption = *off;
  rowCount = 0;

  result = acct_listOpen();
  if not result.ok;
    if message = '';
      message = result.message;
    endif;
    failed = *on;
    return;
  endif;

  dow rowCount < MAX_ROWS and acct_listNext(account);
    rowCount += 1;
    rrn = rowCount;
    SERR = '';
    SOPT = '';
    SACCT = account.acctno;
    SNAME = account.name;
    SACTIVE = account.active;
    select;
      when account.type = 'A';
        STYPE = 'Asset';
      when account.type = 'L';
        STYPE = 'Liability';
      when account.type = 'E';
        STYPE = 'Equity';
      when account.type = 'I';
        STYPE = 'Income';
      other;
        STYPE = 'Expense';
    endsl;
    write ACSFL;
  enddo;
  acct_listClose();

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
// Mark options that are not 2 or 5.  Nothing runs if any is wrong
// ---------------------------------------------------------------
dcl-proc optionsAreValid;
  dcl-pi *n ind end-pi;
  dcl-s firstBad int(10) inz(0);

  for rrn = 1 to rowCount;
    chain rrn ACSFL;
    ind.badOption = not (SOPT = '' or SOPT = '2' or SOPT = '5');
    if ind.badOption and firstBad = 0;
      firstBad = rrn;
    endif;
    if ind.badOption or SERR = 'Y';
      if ind.badOption;
        SERR = 'Y';
      else;
        SERR = '';
      endif;
      update ACSFL;
    endif;
  endfor;
  ind.badOption = *off;

  if firstBad > 0;
    TOPREC = firstBad;
    message = 'Use option 2 or 5.';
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
    chain rrn ACSFL;
    if SOPT = '';
      iter;
    endif;
    didOne = *on;
    TOPREC = rrn;
    if SOPT = '2';
      showAccount('C': SACCT);
    else;
      showAccount('V': SACCT);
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
dcl-proc showAccount;
  dcl-pi *n;
    mode   char(1) const;
    acctno int(10) const;
  end-pi;

  if mode <> 'V';
    result = user_may('C');
    if not result.ok;
      message = result.message;
      failed = *on;
      return;
    endif;
  endif;

  clear account;
  account.active = 'Y';
  if mode <> 'A';
    result = acct_get(acctno: account);
    if not result.ok;
      message = result.message;
      failed = *on;
      return;
    endif;
  endif;

  PACCT   = account.acctno;
  PNAME   = account.name;
  PTYPE   = account.type;
  PACTIVE = account.active;
  PCHG = %char(%date(account.changed): *iso) + ' '
       + %char(%time(account.changed): *hms)
       + ' by ' + account.changedby;
  PMSG = '';
  ind.isError  = *off;
  ind.badField = *all'0';
  ind.adding   = (mode = 'A');
  ind.readOnly = (mode = 'V');

  PKEYS = 'Enter=Save   F3=Exit   F12=Cancel';
  select;
    when mode = 'A';
      PTITLE = 'Keel - Add an account';
    when mode = 'C';
      PTITLE = 'Keel - Change an account';
    other;
      PTITLE = 'Keel - Display account';
      PKEYS = 'Enter=Continue   F3=Exit   F12=Cancel';
  endsl;

  dow *on;
    exfmt ACPNL;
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

    if mode = 'A';
      account.acctno = PACCT;
    endif;
    account.name   = PNAME;
    account.type   = PTYPE;
    account.active = PACTIVE;

    result = acct_save(account: (mode = 'A'));
    if result.ok;
      leave;
    endif;

    PMSG = result.message;
    ind.isError   = *on;
    ind.badField  = *all'0';
    ind.badAcct   = (result.field = 'acctno');
    ind.badName   = (result.field = 'name');
    ind.badType   = (result.field = 'type');
    ind.badActive = (result.field = 'active');
  enddo;

  if mode = 'A';
    message = 'Account ' + %char(account.acctno) + ' was added.';
  else;
    message = 'Account ' + %char(account.acctno) + ' was changed.';
  endif;
end-proc;
