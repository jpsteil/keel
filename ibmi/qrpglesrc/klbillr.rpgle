**free
// Keel: bills from vendors on a 5250 screen, and paying them.  Bills are
// entered from KLRCPTR.  The rules and the data are in service program
// KLBILLS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLBILLD workstn extdesc('KLBILLD') extfile(*extdesc)
      sfile(IVSFL: rrn) indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLARCH_H
/copy QRPGLESRC,KLNOTE_H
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
  badOption ind pos(40);
  late      ind pos(41);
  canDo     ind pos(52);
  isError   ind pos(61);
  badAmount ind pos(70);
  badDate   ind pos(71);
  hidePrice  ind pos(91);
  hideCost   ind pos(92);
  hideCredit ind pos(93);
  hideBooks  ind pos(94);
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds bill    likeds(bill_t);
dcl-ds result likeds(result_t);

dcl-s rrn      int(10);
dcl-s rowCount int(10);
dcl-s loaded   varchar(40);
dcl-s unpaid   ind inz(*on);
dcl-s message  varchar(76);
dcl-s archived ind inz(*off);
dcl-s failed   ind;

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
  exfmt IVCTL;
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
    unpaid = not unpaid;
    TOPREC = 1;
    loadList();
  elseif %trim(CSEARCH) <> loaded;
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
  write IVCTL;
  ind.sflClr = *off;
  ind.badOption = *off;
  rowCount = 0;
  loaded = %trim(CSEARCH);
  CTITLE = 'Keel - Bills';
  if unpaid and not archived;
    CTITLE = 'Keel - Unpaid bills';
  endif;

  archivedNote();
  result = bill_listOpen(loaded: unpaid and not archived: archived);
  if not result.ok;
    if message = '';
      message = result.message;
    endif;
    failed = *on;
    return;
  endif;
  dow rowCount < MAX_ROWS and bill_listNext(bill);
    rowCount += 1;
    rrn = rowCount;
    fillRow();
    write IVSFL;
  enddo;
  bill_listClose();
  ind.late = *off;

  ind.sflDsp = (rowCount > 0);
  ind.sflEnd = *on;
  if TOPREC > rowCount;
    TOPREC = rowCount;
  endif;
  if TOPREC < 1;
    TOPREC = 1;
  endif;
  if rowCount = 0 and message = '';
    message = 'No bills found.';
  endif;
end-proc;

dcl-proc fillRow;
  SERR = '';
  SOPT = '';
  SID = bill.id;
  SVEND = bill.vendname;
  SDUE = %char(bill.duedate: *iso);
  STOTAL = bill.total;
  SOWED = bill.total - bill.paid;
  ind.late = (bill.paid < bill.total and bill.duedate < %date());
end-proc;

// ---------------------------------------------------------------
dcl-proc optionsAreValid;
  dcl-pi *n ind end-pi;
  dcl-s firstBad int(10) inz(0);

  for rrn = 1 to rowCount;
    chain rrn IVSFL;
    ind.badOption = (%check(' 1358': SOPT) > 0);
    if ind.badOption and firstBad = 0;
      firstBad = rrn;
    endif;
    if ind.badOption or SERR = 'Y';
      SERR = '';
      if ind.badOption;
        SERR = 'Y';
      endif;
      ind.late = (SOWED > 0 and %date(SDUE: *iso) < %date());
      update IVSFL;
    endif;
  endfor;
  ind.badOption = *off;
  ind.late = *off;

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
    chain rrn IVSFL;
    if SOPT = '';
      iter;
    endif;
    didOne = *on;
    TOPREC = rrn;
    if SOPT = '1';
      showNotes('bills': SID: ind.exit);
    elseif SOPT = '3';
      archiveOne('bills': SID);
    else;
      showBill(SID: (SOPT = '8'));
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
dcl-proc showBill;
  dcl-pi *n;
    id     int(10) const;
    paying ind const;
  end-pi;

  result = bill_get(id: bill);
  if result.ok and paying;
    result = user_may('bills.pay');
    if result.ok and bill.paid >= bill.total;
      result.ok = *off;
      result.message = 'Bill ' + %char(id) + ' is paid in full.';
    endif;
  endif;
  if not result.ok;
    message = result.message;
    failed = *on;
    return;
  endif;

  PTITLE = 'Keel - Bill ' + %char(id);
  PKEYS = 'Enter=Continue   F3=Exit   F12=Cancel';
  PMSG = '';
  if paying;
    PTITLE = 'Keel - Pay bill ' + %char(id);
    PKEYS = 'F3=Exit   F10=Post the payment   F12=Cancel';
    PMSG = 'Press F10 to post the payment.';
  endif;
  PVEND = bill.vendname;
  PFOR = 'Their number ' + bill.vendref + ', order '
       + %char(bill.poid) + ', receipt ' + %char(bill.rcptid);
  PINVDATE = %char(bill.billdate: *iso);
  PDUE = %char(bill.duedate: *iso);
  PGOODS = bill.goods;
  PFREIGHT = bill.freight;
  PTOTAL = bill.total;
  PPAID = bill.paid;
  POWED = bill.total - bill.paid;
  PAMOUNT = 0;
  if POWED <= 999999999.99;
    PAMOUNT = POWED;
  endif;
  PDATE = %char(%date(): *iso);
  PREF = '';
  PPOSTED = 'Posted ' + %char(%date(bill.posted): *iso) + ' by '
          + bill.postedby + ', journal entry ' + %char(bill.entryid);
  ind.canDo     = paying;
  ind.isError   = *off;
  ind.badAmount = *off;
  ind.badDate   = *off;

  dow *on;
    exfmt IVPNL;
    if ind.exit;
      return;
    endif;
    if ind.cancel;
      if paying;
        message = 'Nothing was posted.';
      endif;
      return;
    endif;
    if not paying;
      return;
    endif;
    if not ind.doIt;
      iter;
    endif;

    test(de) *iso PDATE;
    if %error;
      result.ok = *off;
      result.field = 'paydate';
      result.message = 'Type a date as YYYY-MM-DD.';
    else;
      result = bill_pay(id: %date(PDATE: *iso): PAMOUNT: %trim(PREF));
      if result.ok;
        message = 'The payment for bill ' + %char(id) + ' was posted.';
        return;
      endif;
    endif;
    PMSG = result.message;
    ind.isError   = *on;
    ind.badAmount = (result.field = 'amount');
    ind.badDate   = (result.field = 'paydate');
  enddo;
end-proc;

/copy QRPGLESRC,KLARCH_C
