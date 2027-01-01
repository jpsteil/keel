**free
// Keel: receipts on a 5250 screen, and entering their bills.  Orders are
// received from KLPURR.  The rules and the data are in service programs
// KLPURS and KLBILLS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLRCPTD workstn extdesc('KLRCPTD') extfile(*extdesc)
      sfile(SPSFL: rrn) sfile(LNSFL: lrrn) indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLARCH_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLPUR_H
/copy QRPGLESRC,KLBILL_H

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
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
  canDo     ind pos(52);
  isError   ind pos(61);
  badRef    ind pos(70);
  badDate   ind pos(71);
  badGoods  ind pos(72);
  badFrt    ind pos(73);
  hidePrice  ind pos(91);
  hideCost   ind pos(92);
  hideCredit ind pos(93);
  hideBooks  ind pos(94);
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds rcpt   likeds(rcpt_t);
dcl-ds lines  likeds(poline_t) dim(40);
dcl-ds result likeds(result_t);

dcl-s rrn       int(10);
dcl-s lrrn      int(10);
dcl-s rowCount  int(10);
dcl-s toBill ind inz(*on);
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
  exfmt SPCTL;
  message = '';
  failed = *off;

  if ind.exit or ind.cancel;
    leave;
  endif;
  if CSRRRN > 0 and CSRRRN <= rowCount;
    TOPREC = CSRRRN;
  endif;

  if ind.archives;
    archived = not archived;
    TOPREC = 1;
    loadList();
  elseif ind.toggle;
    toBill = not toBill;
    TOPREC = 1;
    loadList();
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
  write SPCTL;
  ind.sflClr = *off;
  ind.badOption = *off;
  rowCount = 0;
  CTITLE = 'Keel - Receipts';
  if toBill and not archived;
    CTITLE = 'Keel - Receipts to bill';
  endif;

  archivedNote();
  result = rcpt_listOpen(toBill and not archived: archived);
  if not result.ok;
    if message = '';
      message = result.message;
    endif;
    failed = *on;
    return;
  endif;
  dow rowCount < MAX_ROWS and rcpt_listNext(rcpt);
    rowCount += 1;
    rrn = rowCount;
    SERR = '';
    SOPT = '';
    SID = rcpt.id;
    SDATE = %char(rcpt.rcptdate: *iso);
    SORDER = rcpt.poid;
    SVEND = rcpt.vendname;
    SINV = rcpt.billid;
    write SPSFL;
  enddo;
  rcpt_listClose();

  ind.sflDsp = (rowCount > 0);
  ind.sflEnd = *on;
  if TOPREC > rowCount;
    TOPREC = rowCount;
  endif;
  if TOPREC < 1;
    TOPREC = 1;
  endif;
  if rowCount = 0 and message = '';
    message = 'Nothing received yet. Use option 7 on a purchase order.';
    if toBill;
      message = 'Everything received has its bill. Press F7 for all.';
    endif;
  endif;
end-proc;

// ---------------------------------------------------------------
dcl-proc optionsAreValid;
  dcl-pi *n ind end-pi;
  dcl-s firstBad int(10) inz(0);

  for rrn = 1 to rowCount;
    chain rrn SPSFL;
    ind.badOption = (%check(' 1357': SOPT) > 0);
    if ind.badOption and firstBad = 0;
      firstBad = rrn;
    endif;
    if ind.badOption or SERR = 'Y';
      SERR = '';
      if ind.badOption;
        SERR = 'Y';
      endif;
      update SPSFL;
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
    chain rrn SPSFL;
    if SOPT = '';
      iter;
    endif;
    didOne = *on;
    TOPREC = rrn;
    if SOPT = '1';
      showNotes('receipts': SID: ind.exit);
    elseif SOPT = '3';
      archiveOne('receipts': SID);
    else;
      showReceipt(SID: (SOPT = '7'));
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
dcl-proc showReceipt;
  dcl-pi *n;
    id        int(10) const;
    billing   ind const;
  end-pi;
  dcl-s count int(10);
  dcl-ds bill likeds(bill_t);

  result = rcpt_get(id: rcpt: lines: count);
  if result.ok and billing;
    result = user_may('bills.add');
    if result.ok and rcpt.billid > 0;
      result.ok = *off;
      result.message = 'Receipt ' + %char(id) + ' already has bill '
                     + %char(rcpt.billid) + '.';
    endif;
  endif;
  if not result.ok;
    message = result.message;
    failed = *on;
    return;
  endif;

  PTITLE = 'Keel - Receipt ' + %char(id);
  PKEYS = 'Enter=Continue   F3=Exit   F12=Cancel';
  PMSG = '';
  if rcpt.billid > 0;
    PMSG = 'Bill ' + %char(rcpt.billid);
  endif;
  if billing;
    PTITLE = 'Keel - Bill for receipt ' + %char(id);
    PKEYS = 'F3=Exit   F10=Post the bill   F12=Cancel';
    PMSG = 'Type what is on the bill, then press F10.';
  endif;
  PVEND = rcpt.vendname;
  PRECEIVED = %char(rcpt.rcptdate: *iso) + ' for order '
            + %char(rcpt.poid) + ', by ' + rcpt.receivedby;
  if rcpt.slip <> '';
    PRECEIVED = %trimr(PRECEIVED) + ', slip ' + rcpt.slip;
  endif;
  PVALUE = rcpt.goods;
  PREF = '';
  PDATE = %char(%date(): *iso);
  PGOODS = rcpt.goods;
  PFREIGHT = 0;
  ind.canDo   = billing;
  ind.isError = *off;
  ind.badRef = *off;
  ind.badDate = *off;
  ind.badGoods = *off;
  ind.badFrt = *off;

  ind.lineDsp = *off;
  ind.lineEnd = *off;
  ind.lineClr = *on;
  write LNCTL;
  ind.lineClr = *off;
  for lrrn = 1 to count;
    LSKU = lines(lrrn).sku;
    LNAME = lines(lrrn).name;
    LQTY = lines(lrrn).qty;
    LUNIT = lines(lrrn).unit;
    LCOST = lines(lrrn).cost;
    write LNSFL;
  endfor;
  ind.lineDsp = (count > 0);
  ind.lineEnd = *on;

  dow *on;
    write LNFOOT;
    exfmt LNCTL;
    if ind.exit;
      return;
    endif;
    if ind.cancel;
      if billing;
        message = 'Nothing was posted.';
      endif;
      return;
    endif;
    if not billing;
      return;
    endif;
    if not ind.doIt;
      iter;
    endif;

    test(de) *iso PDATE;
    if %error;
      result.ok = *off;
      result.field = 'billdate';
      result.message = 'Type a date as YYYY-MM-DD.';
    else;
      clear bill;
      bill.rcptid   = id;
      bill.vendref  = PREF;
      bill.billdate = %date(PDATE: *iso);
      bill.goods    = PGOODS;
      bill.freight  = PFREIGHT;
      result = bill_post(bill);
      if result.ok;
        message = 'Bill ' + %char(bill.id) + ' was posted. It is due on '
                + %char(bill.duedate: *iso) + '.';
        return;
      endif;
    endif;
    PMSG = result.message;
    ind.isError  = *on;
    ind.badRef   = (result.field = 'vendref');
    ind.badDate  = (result.field = 'billdate');
    ind.badGoods = (result.field = 'goods');
    ind.badFrt   = (result.field = 'freight');
  enddo;
end-proc;

/copy QRPGLESRC,KLARCH_C
