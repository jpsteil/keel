**free
// Keel: shipments on a 5250 screen, and invoicing them.  Orders are
// shipped from KLORDRR.  The rules and the data are in service programs
// KLORDRS and KLINVS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLSHIPD workstn extdesc('KLSHIPD') extfile(*extdesc)
      sfile(SPSFL: rrn) sfile(LNSFL: lrrn) indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLARCH_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLORDR_H
/copy QRPGLESRC,KLINV_H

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
  badDate   ind pos(70);
  hidePrice  ind pos(91);
  hideCost   ind pos(92);
  hideCredit ind pos(93);
  hideBooks  ind pos(94);
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds ship   likeds(ship_t);
dcl-ds lines  likeds(ordline_t) dim(40);
dcl-ds result likeds(result_t);

dcl-s rrn       int(10);
dcl-s lrrn      int(10);
dcl-s rowCount  int(10);
dcl-s toInvoice ind inz(*on);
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
    toInvoice = not toInvoice;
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
  CTITLE = 'Keel - Shipments';
  if toInvoice and not archived;
    CTITLE = 'Keel - Shipments to invoice';
  endif;

  archivedNote();
  result = ship_listOpen(toInvoice and not archived: archived);
  if not result.ok;
    if message = '';
      message = result.message;
    endif;
    failed = *on;
    return;
  endif;
  dow rowCount < MAX_ROWS and ship_listNext(ship);
    rowCount += 1;
    rrn = rowCount;
    SERR = '';
    SOPT = '';
    SID = ship.id;
    SDATE = %char(ship.shipdate: *iso);
    SORDER = ship.orderid;
    SCUST = ship.custname;
    SINV = ship.invoiceid;
    write SPSFL;
  enddo;
  ship_listClose();

  ind.sflDsp = (rowCount > 0);
  ind.sflEnd = *on;
  if TOPREC > rowCount;
    TOPREC = rowCount;
  endif;
  if TOPREC < 1;
    TOPREC = 1;
  endif;
  if rowCount = 0 and message = '';
    message = 'There are no shipments. Ship an order with option 7 there.';
    if toInvoice;
      message = 'Everything shipped has been invoiced. Press F7 for all.';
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
      showNotes('shipments': SID: ind.exit);
    elseif SOPT = '3';
      archiveOne('shipments': SID);
    else;
      showShipment(SID: (SOPT = '7'));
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
dcl-proc showShipment;
  dcl-pi *n;
    id        int(10) const;
    invoicing ind const;
  end-pi;
  dcl-s count int(10);
  dcl-s newId int(10);

  result = ship_get(id: ship: lines: count);
  if result.ok and invoicing;
    result = user_may('invoices.add');
    if result.ok and ship.invoiceid > 0;
      result.ok = *off;
      result.message = 'Shipment ' + %char(id) + ' already has invoice '
                     + %char(ship.invoiceid) + '.';
    endif;
  endif;
  if not result.ok;
    message = result.message;
    failed = *on;
    return;
  endif;

  PTITLE = 'Keel - Shipment ' + %char(id);
  PKEYS = 'Enter=Continue   F3=Exit   F12=Cancel';
  PMSG = '';
  if ship.invoiceid > 0;
    PMSG = 'Invoice ' + %char(ship.invoiceid);
  endif;
  if invoicing;
    PTITLE = 'Keel - Invoice shipment ' + %char(id);
    PKEYS = 'F3=Exit   F10=Invoice   F12=Cancel';
    PMSG = 'Press F10 to post the invoice.';
  endif;
  PCUST = ship.custname;
  PSHIPPED = %char(ship.shipdate: *iso) + ' for order '
           + %char(ship.orderid) + ', by ' + ship.shippedby;
  PCARRIER = ship.carrier;
  PTRACK = ship.tracking;
  PFREIGHT = ship.freight;
  PDATE = %char(%date(): *iso);
  ind.canDo   = invoicing;
  ind.isError = *off;
  ind.badDate = *off;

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
    LPRICE = lines(lrrn).price;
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
      if invoicing;
        message = 'Nothing was invoiced.';
      endif;
      return;
    endif;
    if not invoicing;
      return;
    endif;
    if not ind.doIt;
      iter;
    endif;

    test(de) *iso PDATE;
    if %error;
      result.ok = *off;
      result.message = 'Type a date as YYYY-MM-DD.';
    else;
      result = inv_post(id: %date(PDATE: *iso): newId);
      if result.ok;
        message = 'Invoice ' + %char(newId) + ' was posted.';
        return;
      endif;
    endif;
    PMSG = result.message;
    ind.isError = *on;
    ind.badDate = *on;
  enddo;
end-proc;

/copy QRPGLESRC,KLARCH_C
