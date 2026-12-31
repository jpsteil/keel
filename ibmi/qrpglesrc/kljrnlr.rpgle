**free
// Keel: journal entries on a 5250 screen.  Only the screens are here:
// the rules and the data are in service program KLACCTS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLJRNLD workstn extdesc('KLJRNLD') extfile(*extdesc)
      sfile(JESFL: rrn) sfile(LNSFL: lrrn) sfile(PKSFL: krrn) indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLARCH_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLACCT_H

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  prompt    ind pos(4);
  add       ind pos(6);
  postIt    ind pos(10);
  archives  ind pos(9);
  cancel    ind pos(12);
  sflDsp    ind pos(31);
  sflClr    ind pos(32);
  sflEnd    ind pos(33);
  lineDsp   ind pos(34);
  lineClr   ind pos(35);
  lineEnd   ind pos(36);
  pickDsp   ind pos(37);
  pickClr   ind pos(38);
  pickEnd   ind pos(39);
  badOption ind pos(40);
  badAcct   ind pos(41);
  badAmount ind pos(42);
  toDebit   ind pos(44);
  toAcct    ind pos(45);
  readOnly  ind pos(50);
  canPost   ind pos(52);      // F10 works, and the date can be typed
  isError   ind pos(61);
  badDate   ind pos(70);
  badDescr  ind pos(71);
  hidePrice  ind pos(91);
  hideCost   ind pos(92);
  hideCredit ind pos(93);
  hideBooks  ind pos(94);
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds entry  likeds(entry_t);
dcl-ds lines  likeds(line_t) dim(40);
dcl-ds result likeds(result_t);

dcl-s rrn       int(10);
dcl-s lrrn      int(10);
dcl-s krrn      int(10);
dcl-s rowCount  int(10);
dcl-s lineCount int(10);          // lines in the entry
dcl-s rowOf     int(10) dim(40);  // the row each of them is on
dcl-s badRow    int(10);
dcl-s badWhy    varchar(76);
dcl-s message   varchar(76);
dcl-s archived ind inz(*off);
dcl-s failed    ind;

result = user_signOn();
if not result.ok;
  message = result.message;
endif;
ind.hidePrice = not user_can('money.price');
ind.hideCost = not user_can('money.cost');
ind.hideCredit = not user_can('money.credit');
ind.hideBooks = not user_can('money.books');
loadList();

dow not ind.exit;
  FMSG = message;
  ind.isError = failed;
  write FOOT;
  exfmt JECTL;
  message = '';
  failed = *off;

  if ind.exit or ind.cancel;
    leave;
  endif;

  // Stay on the page being looked at
  if CSRRRN > 0 and CSRRRN <= rowCount;
    TOPREC = CSRRRN;
  endif;

  if ind.archives;
    archived = not archived;
    TOPREC = 1;
    loadList();
  elseif ind.add;
    showEntry('A': 0);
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
  write JECTL;
  ind.sflClr = *off;
  ind.badOption = *off;
  rowCount = 0;

  archivedNote();
  result = acct_entryOpen(archived);
  if not result.ok;
    if message = '';
      message = result.message;
    endif;
    failed = *on;
    return;
  endif;

  dow rowCount < MAX_ROWS and acct_entryNext(entry);
    rowCount += 1;
    rrn = rowCount;
    SERR = '';
    SOPT = '';
    SID = entry.id;
    SDATE = %char(entry.entrydate: *iso);
    SDESCR = entry.descr;
    STOTAL = entry.total;
    SREV = '';
    if entry.reverses > 0 or entry.reversedby > 0;
      SREV = 'R';
    endif;
    write JESFL;
  enddo;
  acct_entryClose();

  ind.sflDsp = (rowCount > 0);
  ind.sflEnd = *on;
  if TOPREC > rowCount;
    TOPREC = rowCount;
  endif;
  if TOPREC < 1;
    TOPREC = 1;
  endif;
  if rowCount = 0 and message = '';
    message = 'There are no entries yet. Press F6 to add one.';
  endif;
end-proc;

// ---------------------------------------------------------------
// Mark options that are not 5 or 8.  Nothing runs if any is wrong
// ---------------------------------------------------------------
dcl-proc optionsAreValid;
  dcl-pi *n ind end-pi;
  dcl-s firstBad int(10) inz(0);

  for rrn = 1 to rowCount;
    chain rrn JESFL;
    ind.badOption = not (SOPT = '' or SOPT = '1' or SOPT = '3'
                         or SOPT = '5' or SOPT = '8');
    if ind.badOption and firstBad = 0;
      firstBad = rrn;
    endif;
    if ind.badOption or SERR = 'Y';
      if ind.badOption;
        SERR = 'Y';
      else;
        SERR = '';
      endif;
      update JESFL;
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
    chain rrn JESFL;
    if SOPT = '';
      iter;
    endif;
    didOne = *on;
    TOPREC = rrn;
    if SOPT = '1';
      showNotes('entries': SID: ind.exit);
    elseif SOPT = '3';
      archiveOne('entries': SID);
    elseif SOPT = '8';
      showEntry('R': SID);
    else;
      showEntry('V': SID);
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
// One entry.  Mode: A=add, R=reverse, V=display
// ---------------------------------------------------------------
dcl-proc showEntry;
  dcl-pi *n;
    mode char(1) const;
    id   int(10) const;
  end-pi;
  dcl-s newId int(10);

  if mode <> 'V';
    result = user_may('entries.reverse');
    if mode = 'A';
      result = user_may('entries.add');
    endif;
    if not result.ok;
      message = result.message;
      failed = *on;
      return;
    endif;
  endif;

  clear entry;
  clear lines;
  lineCount = 0;
  PINFO1 = '';
  PINFO2 = '';
  if mode = 'A';
    entry.entrydate = %date();
    PTITLE = 'Keel - Add a journal entry';
    PKEYS = 'Enter=Check   F3=Exit   F4=Accounts   F10=Post   '
          + 'F12=Cancel';
  else;
    result = acct_entryGet(id: entry: lines: lineCount);
    if not result.ok;
      message = result.message;
      failed = *on;
      return;
    endif;
    PINFO1 = 'Posted ' + %char(%date(entry.posted): *iso) + ' '
           + %char(%time(entry.posted): *hms) + ' by ' + entry.postedby;
    if entry.reversedby > 0;
      PINFO2 = 'Reversed by entry ' + %char(entry.reversedby);
    elseif entry.reverses > 0;
      PINFO2 = 'Reverses entry ' + %char(entry.reverses);
    endif;
  endif;
  if mode = 'V';
    PTITLE = 'Keel - Entry ' + %char(id);
    PKEYS = 'Enter=Continue   F3=Exit   F12=Cancel';
  elseif mode = 'R';
    if entry.reversedby > 0 or entry.reverses > 0;
      message = 'Entry ' + %char(id) + ' can''t be reversed: it is '
              + 'already reversed, or is a reversal.';
      failed = *on;
      return;
    endif;
    PTITLE = 'Keel - Reverse entry ' + %char(id);
    PKEYS = 'F3=Exit   F10=Reverse   F12=Cancel';
    PINFO2 = 'Type the date for the reversal, then press F10.';
  endif;

  PDATE  = %char(entry.entrydate: *iso);
  if mode = 'R';
    PDATE = %char(%date(): *iso);
  endif;
  PDESCR = entry.descr;
  PMSG = '';
  ind.isError   = *off;
  ind.badDate   = *off;
  ind.badDescr  = *off;
  ind.readOnly  = (mode <> 'A');
  ind.canPost   = (mode <> 'V');
  loadLines(mode);

  dow *on;
    write LNFOOT;
    exfmt LNCTL;
    if ind.exit;
      return;
    endif;
    if ind.cancel;
      if mode <> 'V';
        message = 'Nothing was posted.';
      endif;
      return;
    endif;
    if mode = 'V';
      return;
    endif;

    if mode = 'A' and ind.prompt;
      promptAccount();
      iter;
    endif;

    if LCSRRRN > 0;
      LTOPREC = LCSRRRN;
    endif;
    ind.badDate  = *off;
    ind.badDescr = *off;
    badRow = 0;
    badWhy = '';
    clear result;
    result.ok = *on;

    test(de) *iso PDATE;
    if %error;
      result.ok = *off;
      result.field = 'entrydate';
      result.message = 'Type a date as YYYY-MM-DD.';
    else;
      entry.entrydate = %date(PDATE: *iso);
    endif;

    if mode = 'R';
      if result.ok and ind.postIt;
        result = acct_reverse(id: entry.entrydate: newId);
        if result.ok;
          message = 'Entry ' + %char(newId) + ' now reverses entry '
                  + %char(id) + '.';
          return;
        endif;
      endif;
    else;
      readLines();
      entry.descr = PDESCR;
      if badRow > 0 or not result.ok;
        acct_check(entry: lines: lineCount);   // only for the names
      endif;
      if badRow > 0 and result.ok;
        result.ok = *off;
        result.message = badWhy;
      elseif result.ok and ind.postIt;
        result = acct_post(entry: lines: lineCount);
        if result.ok;
          message = 'Entry ' + %char(entry.id) + ' was posted.';
          return;
        endif;
      elseif result.ok;
        result = acct_check(entry: lines: lineCount);
      endif;
      if %subst(result.field + '    ': 1: 4) = 'line';
        badRow = rowOf(%int(%subst(result.field: 5)));
      endif;
      showNames();
    endif;

    ind.badDate  = (result.field = 'entrydate');
    ind.badDescr = (result.field = 'descr');
    ind.isError  = not result.ok;
    PMSG = result.message;
    if result.ok and mode = 'A';
      PMSG = 'The entry balances. Press F10 to post it.';
    elseif result.ok;
      PMSG = 'Press F10 to reverse the entry.';
    endif;
    if badRow > 0;
      LTOPREC = badRow;
    endif;
  enddo;
end-proc;

// ---------------------------------------------------------------
// F4: choose the account for the line the cursor is on
// ---------------------------------------------------------------
dcl-proc promptAccount;
  dcl-ds picked likeds(account_t);
  dcl-s row   int(10);
  dcl-s found ind;

  ind.badDate  = *off;
  ind.badDescr = *off;
  ind.isError  = *off;
  PMSG = '';
  row = LCSRRRN;
  if row = 0;
    PMSG = 'Put the cursor on a line, then press F4.';
    ind.isError = *on;
    return;
  endif;

  chain row LNSFL;
  found = pickAccount(LACCT: picked);

  for lrrn = 1 to ACCT_MAXLINES;
    chain lrrn LNSFL;
    if lrrn = row and found;
      LACCT = picked.acctno;
      LNAME = picked.name;
    endif;
    ind.toDebit = (lrrn = row and found);
    ind.toAcct  = (lrrn = row and not found);
    update LNSFL;
  endfor;
  ind.toDebit = *off;
  ind.toAcct = *off;
  LTOPREC = row;
  readLines();
end-proc;

// ---------------------------------------------------------------
// The window of active accounts, starting near the number typed.
// Off if none was chosen
// ---------------------------------------------------------------
dcl-proc pickAccount;
  dcl-pi *n ind;
    near   int(10) value;
    picked likeds(account_t);
  end-pi;
  dcl-ds one likeds(account_t);
  dcl-s rows int(10) inz(0);
  dcl-s top  int(10) inz(0);

  // Part of a number will do: 61 starts the list at 6100
  dow near > 0 and near < 1000;
    near *= 10;
  enddo;

  KMSG = '';
  result = acct_listOpen();
  if not result.ok;
    PMSG = result.message;
    ind.isError = *on;
    return *off;
  endif;

  write PKWIN;
  ind.pickDsp = *off;
  ind.pickEnd = *off;
  ind.pickClr = *on;
  write PKCTL;
  ind.pickClr = *off;

  dow acct_listNext(one);
    if one.active <> 'Y';
      iter;
    endif;
    rows += 1;
    krrn = rows;
    KOPT = '';
    KACCT = one.acctno;
    KNAME = one.name;
    write PKSFL;
    if top = 0 and one.acctno >= near;
      top = rows;
    endif;
  enddo;
  acct_listClose();
  if rows = 0;
    PMSG = 'There are no active accounts.';
    ind.isError = *on;
    return *off;
  endif;
  if top = 0;
    top = rows;
  endif;
  KTOPREC = top;
  ind.pickDsp = *on;
  ind.pickEnd = *on;

  dow *on;
    write PKWIN;
    exfmt PKCTL;
    if ind.exit or ind.cancel;
      // Either key only closes the window
      ind.exit = *off;
      ind.cancel = *off;
      return *off;
    endif;
    for krrn = 1 to rows;
      chain krrn PKSFL;
      if KOPT = '1';
        clear picked;
        picked.acctno = KACCT;
        picked.name = KNAME;
        return *on;
      elseif KOPT <> '';
        KTOPREC = krrn;
        leave;
      endif;
    endfor;
    KMSG = 'Type 1 next to an account.';
  enddo;
end-proc;

// ---------------------------------------------------------------
// Fill the rows: the entry's own lines, or 40 empty ones to type in
// ---------------------------------------------------------------
dcl-proc loadLines;
  dcl-pi *n;
    mode char(1) const;
  end-pi;
  dcl-s rows int(10);

  ind.lineDsp = *off;
  ind.lineEnd = *off;
  ind.lineClr = *on;
  write LNCTL;
  ind.lineClr = *off;
  ind.badAcct = *off;
  ind.badAmount = *off;
  PDEBITS = 0;
  PCREDITS = 0;

  rows = lineCount;
  if mode = 'A';
    rows = ACCT_MAXLINES;
  endif;
  for lrrn = 1 to rows;
    LACCT = 0;
    LNAME = '';
    LDEBIT = 0;
    LCREDIT = 0;
    if lrrn <= lineCount;
      LACCT = lines(lrrn).acctno;
      LNAME = lines(lrrn).name;
      if lines(lrrn).amount > 0;
        LDEBIT = lines(lrrn).amount;
      else;
        LCREDIT = -lines(lrrn).amount;
      endif;
      PDEBITS += LDEBIT;
      PCREDITS += LCREDIT;
    endif;
    write LNSFL;
  endfor;
  ind.lineDsp = (rows > 0);
  ind.lineEnd = *on;
  LTOPREC = 1;
end-proc;

// ---------------------------------------------------------------
// Take the rows typed in, leaving out empty ones, and add them up
// ---------------------------------------------------------------
dcl-proc readLines;
  dcl-s debits  packed(15: 2) inz(0);
  dcl-s credits packed(15: 2) inz(0);

  clear lines;
  lineCount = 0;
  for lrrn = 1 to ACCT_MAXLINES;
    chain lrrn LNSFL;
    if LACCT = 0 and LDEBIT = 0 and LCREDIT = 0;
      iter;
    endif;
    lineCount += 1;
    rowOf(lineCount) = lrrn;
    lines(lineCount).acctno = LACCT;
    lines(lineCount).amount = LDEBIT - LCREDIT;
    debits += LDEBIT;
    credits += LCREDIT;
    if badRow = 0;
      if LDEBIT <> 0 and LCREDIT <> 0;
        badRow = lrrn;
        badWhy = 'Type a debit or a credit, not both.';
      elseif LDEBIT < 0 or LCREDIT < 0;
        badRow = lrrn;
        badWhy = 'Type amounts without a minus sign.';
      endif;
    endif;
  endfor;

  if debits > 999999999.99 or credits > 999999999.99;
    PDEBITS = 999999999.99;
    PCREDITS = 999999999.99;
    if badRow = 0;
      badRow = 1;
      badWhy = 'The total is too large for this screen.';
    endif;
  else;
    PDEBITS = debits;
    PCREDITS = credits;
  endif;
end-proc;

// ---------------------------------------------------------------
// Show the account names, and mark the row at fault
// ---------------------------------------------------------------
dcl-proc showNames;
  dcl-s n int(10) inz(0);

  for lrrn = 1 to ACCT_MAXLINES;
    chain lrrn LNSFL;
    LNAME = '';
    if n < lineCount and rowOf(n + 1) = lrrn;
      n += 1;
      LNAME = lines(n).name;
    endif;
    ind.badAcct = (lrrn = badRow and LNAME = '');
    ind.badAmount = (lrrn = badRow and LNAME <> '');
    ind.toAcct = ind.badAcct;
    ind.toDebit = ind.badAmount;
    update LNSFL;
  endfor;
  ind.badAcct = *off;
  ind.badAmount = *off;
  ind.toAcct = *off;
  ind.toDebit = *off;
end-proc;

/copy QRPGLESRC,KLARCH_C
