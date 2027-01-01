**free
// Keel: work orders on a 5250 screen.  Only the screens are here: the
// rules and the data are in service program KLWORKS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

// With no parameters this starts at the list.  Given an item,
// it only adds one for it, and says how that went
dcl-pi *n;
  newFor int(10) const options(*nopass);
  said   varchar(76) options(*nopass);
  ok     ind options(*nopass);
  exited ind options(*nopass);
end-pi;

dcl-f KLWORKD workstn extdesc('KLWORKD') extfile(*extdesc)
      sfile(WOSFL: rrn) sfile(LNSFL: lrrn) indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLARCH_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLUNIT_H
/copy QRPGLESRC,KLITEM_H
/copy QRPGLESRC,KLWORK_H

dcl-pr pick extpgm('KLPICKR');
  kind   char(1) const;
  search varchar(40) const;
  id     int(10);
  code   varchar(20);
  about  varchar(10) const options(*nopass);
end-pr;

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  prompt    ind pos(4);
  addNew    ind pos(6);
  toggle    ind pos(7);
  doIt      ind pos(10);
  archives  ind pos(9);
  cancel    ind pos(12);
  sflDsp    ind pos(31);
  sflClr    ind pos(32);
  sflEnd    ind pos(33);
  lineDsp   ind pos(34);
  lineClr   ind pos(35);
  lineEnd   ind pos(36);
  badOption ind pos(40);
  short     ind pos(41);
  canDo     ind pos(52);
  askDate   ind pos(53);
  askMade   ind pos(54);
  isError   ind pos(61);
  bad       ind pos(70) dim(4);
  hidePrice  ind pos(91);
  hideCost   ind pos(92);
  hideCredit ind pos(93);
  hideBooks  ind pos(94);
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds work   likeds(work_t);
dcl-ds parts  likeds(part_t) dim(40);
dcl-ds result likeds(result_t);

dcl-s rrn        int(10);
dcl-s lrrn       int(10);
dcl-s rowCount   int(10);
dcl-s unfinished ind inz(*on);
dcl-s message    varchar(76);
dcl-s archived ind inz(*off);
dcl-s failed     ind;
dcl-s startFor   int(10) inz(0);

result = user_signOn();
if not result.ok;
  message = result.message;
endif;
ind.hidePrice = not user_can('money.price');
ind.hideCost = not user_can('money.cost');
ind.hideCredit = not user_can('money.credit');
ind.hideBooks = not user_can('money.books');

if %parms() >= 4;
  startFor = newFor;
  if result.ok;
    addWork();
  else;
    failed = *on;
  endif;
  said = message;
  ok = not failed;
  exited = ind.exit;
  *inlr = *on;
  return;
endif;
loadList();

dow not ind.exit;
  FMSG = message;
  ind.isError = failed;
  write FOOT;
  exfmt WOCTL;
  message = '';
  failed = *off;

  if ind.exit or ind.cancel;
    leave;
  endif;
  if CSRRRN > 0 and CSRRRN <= rowCount;
    TOPREC = CSRRRN;
  endif;

  select;
    when ind.archives;
      archived = not archived;
      TOPREC = 1;
      loadList();
    when ind.addNew;
      addWork();
      if not ind.exit;
        loadList();
      endif;
    when ind.toggle;
      unfinished = not unfinished;
      TOPREC = 1;
      loadList();
    when optionsAreValid();
      processOptions();
  endsl;
enddo;

*inlr = *on;
return;

// ---------------------------------------------------------------
dcl-proc loadList;
  ind.sflDsp = *off;
  ind.sflEnd = *off;
  ind.sflClr = *on;
  write WOCTL;
  ind.sflClr = *off;
  ind.badOption = *off;
  rowCount = 0;
  CTITLE = 'Keel - Work orders';
  if unfinished and not archived;
    CTITLE = 'Keel - Unfinished work orders';
  endif;

  archivedNote();
  result = work_listOpen(unfinished and not archived: archived);
  if not result.ok;
    if message = '';
      message = result.message;
    endif;
    failed = *on;
    return;
  endif;
  dow rowCount < MAX_ROWS and work_listNext(work);
    rowCount += 1;
    rrn = rowCount;
    SERR = '';
    SOPT = '';
    SID = work.id;
    SSKU = work.sku;
    SQTY = work.qty;
    SDUE = %char(work.duedate: *iso);
    SSTAT = statusText(work.status);
    write WOSFL;
  enddo;
  work_listClose();

  ind.sflDsp = (rowCount > 0);
  ind.sflEnd = *on;
  if TOPREC > rowCount;
    TOPREC = rowCount;
  endif;
  if TOPREC < 1;
    TOPREC = 1;
  endif;
  if rowCount = 0 and message = '';
    message = 'No work orders found.';
  endif;
end-proc;

dcl-proc statusText;
  dcl-pi *n varchar(14);
    status char(1) const;
  end-pi;

  select;
    when status = 'O';
      return 'Open';
    when status = 'I';
      return 'Parts issued';
    when status = 'D';
      return 'Done';
    other;
      return 'Cancelled';
  endsl;
end-proc;

// ---------------------------------------------------------------
dcl-proc optionsAreValid;
  dcl-pi *n ind end-pi;
  dcl-s firstBad int(10) inz(0);

  for rrn = 1 to rowCount;
    chain rrn WOSFL;
    ind.badOption = (%check(' 134567': SOPT) > 0);
    if ind.badOption and firstBad = 0;
      firstBad = rrn;
    endif;
    if ind.badOption or SERR = 'Y';
      SERR = '';
      if ind.badOption;
        SERR = 'Y';
      endif;
      update WOSFL;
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
    chain rrn WOSFL;
    if SOPT = '';
      iter;
    endif;
    didOne = *on;
    TOPREC = rrn;
    if SOPT = '1';
      showNotes('work': SID: ind.exit);
    elseif SOPT = '3';
      archiveOne('work': SID);
    else;
      showWork(SID: SOPT);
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
dcl-proc addWork;
  dcl-ds item likeds(item_t);
  dcl-s id   int(10);
  dcl-s code varchar(20);

  result = user_may('work.add');
  if not result.ok;
    message = result.message;
    failed = *on;
    return;
  endif;
  ASKU = '';
  ANAME = '';
  AQTY = 0;
  AUNIT = '';
  ADUE = %char(%date(): *iso);
  AMSG = '';
  ind.bad = *off;
  if startFor > 0;
    result = item_get(startFor: item);
    if result.ok and (item.type <> 'M' or item.active <> 'Y');
      result.ok = *off;
      result.message = 'Only an active item that is made here can have a '
                     + 'work order.';
    endif;
    if not result.ok;
      message = result.message;
      failed = *on;
      return;
    endif;
    ASKU = item.sku;
    AUNIT = item.unit;
    ANAME = item.name;
    ind.bad(2) = *on;           // on to the quantity
  endif;

  dow *on;
    exfmt ADPNL;
    if ind.exit;
      return;
    endif;
    if ind.cancel;
      message = 'Nothing was saved.';
      return;
    endif;
    AMSG = '';
    ind.bad = *off;

    if ind.prompt and AFLD = 'AUNIT';
      result = item_find(%trim(ASKU): item);
      if result.ok;
        pick('N': '': id: code: %char(item.id));
        if id > 0;
          AUNIT = code;
        endif;
        ind.bad(4) = *on;
      else;
        AMSG = result.message;
        ind.bad(1) = *on;
      endif;
      iter;
    elseif ind.prompt;
      pick('M': %trim(ASKU): id: code);
      if id > 0;
        ASKU = code;
        result = item_get(id: item);
        if result.ok;
          ANAME = item.name;
          AUNIT = item.unit;
        endif;
        ind.bad(2) = *on;       // on to the quantity
      endif;
      iter;
    endif;

    test(de) *iso ADUE;
    if %error;
      AMSG = 'Type a date as YYYY-MM-DD.';
      ind.bad(3) = *on;
      iter;
    endif;
    clear work;
    work.sku = %trim(ASKU);
    work.qty = AQTY;
    work.unit = %trim(AUNIT);
    work.duedate = %date(ADUE: *iso);
    result = work_add(work);
    if result.ok;
      message = 'Work order ' + %char(work.id) + ' was added.';
      return;
    endif;
    ANAME = work.name;
    AMSG = result.message;
    ind.bad(1) = (result.field = 'sku');
    ind.bad(2) = (result.field = 'qty');
    ind.bad(3) = (result.field = 'duedate');
    ind.bad(4) = (result.field = 'unit');
  enddo;
end-proc;

// ---------------------------------------------------------------
// One work order.  Option: 4=cancel, 5=display, 6=issue, 7=finish
// ---------------------------------------------------------------
dcl-proc showWork;
  dcl-pi *n;
    id     int(10) const;
    option char(1) const;
  end-pi;
  dcl-s count    int(10);
  dcl-s movedate date(*iso);

  result = work_get(id: work: parts: count);
  if result.ok and option <> '5';
    select;
      when option = '4';
        result = user_may('work.cancel');
      when option = '6';
        result = user_may('work.issue');
      other;
        result = user_may('work.finish');
    endsl;
    if result.ok and ((option = '7' and work.status <> 'I')
                   or (option <> '7' and work.status <> 'O'));
      result.ok = *off;
      result.message = 'Work order ' + %char(id) + ' is '
        + %lower(statusText(work.status)) + ', so that can''t be done.';
    endif;
  endif;
  if not result.ok;
    message = result.message;
    failed = *on;
    return;
  endif;

  PTITLE = 'Keel - Work order ' + %char(id);
  PMSG = '';
  select;
    when option = '4';
      PKEYS = 'F3=Exit   F10=Cancel the work order   F12=Go back';
      PMSG = 'Press F10 to cancel this work order.';
    when option = '6';
      PKEYS = 'F3=Exit   F10=Issue parts   F12=Cancel';
      PMSG = 'Press F10 to take these parts out of stock.';
    when option = '7';
      PKEYS = 'F3=Exit   F10=Finish   F12=Cancel';
      PMSG = 'Type how many were made, then press F10.';
    other;
      PKEYS = 'Enter=Continue   F3=Exit   F12=Cancel';
  endsl;
  PITEM = work.sku + '  ' + work.name;
  PQTY = work.qty;
  PUNIT = work.unit;
  PSTATUS = statusText(work.status) + ', due '
          + %char(work.duedate: *iso);
  if work.status = 'D';
    PSTATUS = 'Done, made ' + %char(work.doneqty);
    if not ind.hideCost;
      PSTATUS = %trimr(PSTATUS) + ' for ' + %char(work.cost);
    endif;
  elseif work.status = 'I' and not ind.hideCost;
    PSTATUS = %trimr(PSTATUS) + ', parts cost ' + %char(work.cost);
  endif;
  PDATE = %char(%date(): *iso);
  PMADE = work.qty;
  ind.canDo   = (option <> '5');
  ind.askDate = (option = '6' or option = '7');
  ind.askMade = (option = '7');
  ind.isError = *off;
  ind.bad     = *off;

  ind.lineDsp = *off;
  ind.lineEnd = *off;
  ind.lineClr = *on;
  write LNCTL;
  ind.lineClr = *off;
  for lrrn = 1 to count;
    LSKU = parts(lrrn).sku;
    LNAME = parts(lrrn).name;
    LNEED = parts(lrrn).need;
    LUNIT = parts(lrrn).kept;
    LONHAND = parts(lrrn).onhand;
    ind.short = (work.status = 'O'
                 and parts(lrrn).onhand < parts(lrrn).need);
    write LNSFL;
  endfor;
  ind.short = *off;
  ind.lineDsp = (count > 0);
  ind.lineEnd = *on;

  dow *on;
    write LNFOOT;
    exfmt LNCTL;
    if ind.exit;
      return;
    endif;
    if ind.cancel;
      if option <> '5';
        message = 'Nothing was changed.';
      endif;
      return;
    endif;
    if option = '5';
      return;
    endif;
    if not ind.doIt;
      iter;
    endif;

    ind.bad = *off;
    if option = '4';
      result = work_cancel(id);
      message = 'Work order ' + %char(id) + ' was cancelled.';
    else;
      test(de) *iso PDATE;
      if %error;
        result.ok = *off;
        result.field = 'movedate';
        result.message = 'Type a date as YYYY-MM-DD.';
      else;
        movedate = %date(PDATE: *iso);
        if option = '6';
          result = work_issue(id: movedate);
          message = 'The parts for work order ' + %char(id)
                  + ' were issued.';
        else;
          result = work_finish(id: PMADE: movedate);
          message = 'Work order ' + %char(id) + ' is done.';
        endif;
      endif;
    endif;
    if result.ok;
      return;
    endif;
    message = '';
    PMSG = result.message;
    ind.isError = *on;
    ind.bad(1) = (result.field = 'movedate' or result.field = 'entrydate');
    ind.bad(2) = (result.field = 'qty' and option = '7');
  enddo;
end-proc;

/copy QRPGLESRC,KLARCH_C
