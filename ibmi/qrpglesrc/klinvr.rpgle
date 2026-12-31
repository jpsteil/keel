**free
// Keel: invoices and payments on a 5250 screen.  Shipments are invoiced
// from KLSHIPR.  The rules and the data are in service program KLINVS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL/KEEL');

dcl-f KLINVD workstn extdesc('KEEL/KLINVD') extfile(*extdesc)
      sfile(IVSFL: rrn) indds(ind);

/copy KEEL/QRPGLESRC,KLCOMM_H
/copy KEEL/QRPGLESRC,KLUSER_H
/copy KEEL/QRPGLESRC,KLINV_H

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  toggle    ind pos(7);
  doIt      ind pos(10);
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
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds inv    likeds(inv_t);
dcl-ds result likeds(result_t);

dcl-s rrn      int(10);
dcl-s rowCount int(10);
dcl-s loaded   varchar(40);
dcl-s unpaid   ind inz(*on);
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
  exfmt IVCTL;
  message = '';
  failed = *off;

  if ind.exit or ind.cancel;
    leave;
  endif;
  if CSRRRN > 0 and CSRRRN <= rowCount;
    TOPREC = CSRRRN;
  endif;

  if ind.toggle;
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
  CTITLE = 'Keel - Invoices';
  if unpaid;
    CTITLE = 'Keel - Unpaid invoices';
  endif;

  result = inv_listOpen(loaded: unpaid);
  if not result.ok;
    if message = '';
      message = result.message;
    endif;
    failed = *on;
    return;
  endif;
  dow rowCount < MAX_ROWS and inv_listNext(inv);
    rowCount += 1;
    rrn = rowCount;
    fillRow();
    write IVSFL;
  enddo;
  inv_listClose();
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
    message = 'No invoices found.';
  endif;
end-proc;

dcl-proc fillRow;
  SERR = '';
  SOPT = '';
  SID = inv.id;
  SCUST = inv.custname;
  SDUE = %char(inv.duedate: *iso);
  STOTAL = inv.total;
  SOWED = inv.total - inv.paid;
  ind.late = (inv.paid < inv.total and inv.duedate < %date());
end-proc;

// ---------------------------------------------------------------
dcl-proc optionsAreValid;
  dcl-pi *n ind end-pi;
  dcl-s firstBad int(10) inz(0);

  for rrn = 1 to rowCount;
    chain rrn IVSFL;
    ind.badOption = (%check(' 58': SOPT) > 0);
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
    message = 'Use option 5 or 8.';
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
    showInvoice(SID: (SOPT = '8'));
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
dcl-proc showInvoice;
  dcl-pi *n;
    id     int(10) const;
    paying ind const;
  end-pi;

  result = inv_get(id: inv);
  if result.ok and paying;
    result = user_may('C');
    if result.ok and inv.paid >= inv.total;
      result.ok = *off;
      result.message = 'Invoice ' + %char(id) + ' is paid in full.';
    endif;
  endif;
  if not result.ok;
    message = result.message;
    failed = *on;
    return;
  endif;

  PTITLE = 'Keel - Invoice ' + %char(id);
  PKEYS = 'Enter=Continue   F3=Exit   F12=Cancel';
  PMSG = '';
  if paying;
    PTITLE = 'Keel - Payment for ' + %char(id);
    PKEYS = 'F3=Exit   F10=Post the payment   F12=Cancel';
    PMSG = 'Press F10 to post the payment.';
  endif;
  PCUST = inv.custname;
  PFOR = 'Order ' + %char(inv.orderid) + ', shipment '
       + %char(inv.shipid);
  PINVDATE = %char(inv.invdate: *iso);
  PDUE = %char(inv.duedate: *iso);
  PGOODS = inv.goods;
  PFREIGHT = inv.freight;
  PTAX = inv.tax;
  PTOTAL = inv.total;
  PPAID = inv.paid;
  POWED = inv.total - inv.paid;
  PAMOUNT = 0;
  if POWED <= 999999999.99;
    PAMOUNT = POWED;
  endif;
  PDATE = %char(%date(): *iso);
  PREF = '';
  PPOSTED = 'Posted ' + %char(%date(inv.posted): *iso) + ' by '
          + inv.postedby + ', journal entry ' + %char(inv.entryid);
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
      result = inv_pay(id: %date(PDATE: *iso): PAMOUNT: %trim(PREF));
      if result.ok;
        message = 'The payment for invoice ' + %char(id) + ' was posted.';
        return;
      endif;
    endif;
    PMSG = result.message;
    ind.isError   = *on;
    ind.badAmount = (result.field = 'amount');
    ind.badDate   = (result.field = 'paydate');
  enddo;
end-proc;
