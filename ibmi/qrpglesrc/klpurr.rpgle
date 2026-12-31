**free
// Keel: purchase orders on a 5250 screen, and receiving them.  Only the
// screens are here: the rules and the data are in service program
// KLPURS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

// With no parameters this starts at the list.  Given a vendor,
// it only adds one for it, and says how that went
dcl-pi *n;
  newFor int(10) const options(*nopass);
  said   varchar(76) options(*nopass);
  ok     ind options(*nopass);
  exited ind options(*nopass);
end-pi;

dcl-f KLPURD workstn extdesc('KLPURD') extfile(*extdesc)
      sfile(ORSFL: rrn) sfile(LNSFL: lrrn) sfile(SHSFL: hrrn) indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLARCH_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLITEM_H
/copy QRPGLESRC,KLPUR_H

dcl-pr pick extpgm('KLPICKR');
  kind   char(1) const;
  search varchar(40) const;
  id     int(10);
  code   varchar(20);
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
  rcptDsp   ind pos(37);
  rcptClr   ind pos(38);
  rcptEnd   ind pos(39);
  badOption ind pos(40);
  badSku    ind pos(41);
  badQty    ind pos(42);
  badRcpt   ind pos(43);
  toQty     ind pos(44);
  toSku     ind pos(45);
  readOnly  ind pos(50);
  canDo     ind pos(52);
  isError   ind pos(61);
  badVend   ind pos(70);
  badDate   ind pos(71);
  badRcDate ind pos(72);
  hidePrice  ind pos(91);
  hideCost   ind pos(92);
  hideCredit ind pos(93);
  hideBooks  ind pos(94);
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds order  likeds(po_t);
dcl-ds lines  likeds(poline_t) dim(40);
dcl-ds result likeds(result_t);

dcl-s rrn       int(10);
dcl-s lrrn      int(10);
dcl-s hrrn      int(10);
dcl-s rowCount  int(10);
dcl-s lineCount int(10);
dcl-s rowOf     int(10) dim(40);
dcl-s badRow    int(10);
dcl-s loaded    varchar(40);
dcl-s only      char(1) inz(' ');
dcl-s message   varchar(76);
dcl-s archived ind inz(*off);
dcl-s failed    ind;
dcl-s startFor  int(10) inz(0);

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
    showOrder('A': 0);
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
  exfmt ORCTL;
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
      showOrder('A': 0);
      if not ind.exit;
        loadList();
      endif;
    when ind.toggle;
      if only = 'O';
        only = ' ';
      else;
        only = 'O';
      endif;
      TOPREC = 1;
      loadList();
    when %trim(CSEARCH) <> loaded;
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
  write ORCTL;
  ind.sflClr = *off;
  ind.badOption = *off;
  rowCount = 0;
  loaded = %trim(CSEARCH);
  CTITLE = 'Keel - Purchase orders';
  if only = 'O';
    CTITLE = 'Keel - Open purchase orders';
  endif;

  archivedNote();
  result = po_listOpen(loaded: only: archived);
  if not result.ok;
    if message = '';
      message = result.message;
    endif;
    failed = *on;
    return;
  endif;
  dow rowCount < MAX_ROWS and po_listNext(order);
    rowCount += 1;
    rrn = rowCount;
    SERR = '';
    SOPT = '';
    SID = order.id;
    SDATE = %char(order.orderdate: *iso);
    SVEND = order.vendname;
    STOTAL = order.total;
    SSTAT = statusText(order.status);
    write ORSFL;
  enddo;
  po_listClose();

  ind.sflDsp = (rowCount > 0);
  ind.sflEnd = *on;
  if TOPREC > rowCount;
    TOPREC = rowCount;
  endif;
  if TOPREC < 1;
    TOPREC = 1;
  endif;
  if rowCount = 0 and message = '';
    message = 'No orders found.';
  endif;
end-proc;

dcl-proc statusText;
  dcl-pi *n varchar(9);
    status char(1) const;
  end-pi;

  select;
    when status = 'O';
      return 'Open';
    when status = 'R';
      return 'Received';
    other;
      return 'Cancelled';
  endsl;
end-proc;

// ---------------------------------------------------------------
dcl-proc optionsAreValid;
  dcl-pi *n ind end-pi;
  dcl-s firstBad int(10) inz(0);

  for rrn = 1 to rowCount;
    chain rrn ORSFL;
    ind.badOption = (%check(' 123457': SOPT) > 0);
    if ind.badOption and firstBad = 0;
      firstBad = rrn;
    endif;
    if ind.badOption or SERR = 'Y';
      SERR = '';
      if ind.badOption;
        SERR = 'Y';
      endif;
      update ORSFL;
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
    chain rrn ORSFL;
    if SOPT = '';
      iter;
    endif;
    didOne = *on;
    TOPREC = rrn;
    select;
      when SOPT = '1';
        showNotes('pos': SID: ind.exit);
      when SOPT = '3';
        archiveOne('pos': SID);
      when SOPT = '2';
        showOrder('C': SID);
      when SOPT = '4';
        showOrder('X': SID);
      when SOPT = '5';
        showOrder('V': SID);
      other;
        receiveOrder(SID);
    endsl;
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
dcl-proc fail;
  dcl-pi *n;
    why varchar(76) const;
  end-pi;

  message = why;
  failed = *on;
end-proc;

// ---------------------------------------------------------------
// One order.  Mode: A=add, C=change, V=display, X=cancel
// ---------------------------------------------------------------
dcl-proc showOrder;
  dcl-pi *n;
    mode char(1) const;
    id   int(10) const;
  end-pi;
  dcl-s typing ind;

  typing = (mode = 'A' or mode = 'C');
  select;
    when mode = 'A';
      result = user_may('pos.add');
    when mode = 'C';
      result = user_may('pos.change');
    when mode = 'X';
      result = user_may('pos.cancel');
    other;
      result = user_may('pos.see');
  endsl;
  if not result.ok;
    fail(result.message);
    return;
  endif;

  clear order;
  clear lines;
  lineCount = 0;
  PINFO = '';
  if mode = 'A';
    order.orderdate = %date();
    if startFor > 0;
      order.vendid = startFor;
      result = po_check(order: lines: lineCount);       // for the name
      if result.field = 'vendid';
        fail(result.message);
        return;
      endif;
    endif;
  else;
    result = po_get(id: order: lines: lineCount);
    if not result.ok;
      fail(result.message);
      return;
    endif;
    PINFO = statusText(order.status) + ', last changed '
          + %char(%date(order.changed): *iso) + ' by ' + order.changedby;
  endif;
  if mode = 'C' and order.status <> 'O';
    fail('Only an open order can be changed.');
    return;
  endif;

  PMSG = '';
  select;
    when mode = 'A';
      PTITLE = 'Keel - Add an order';
    when mode = 'C';
      PTITLE = 'Keel - Change order ' + %char(id);
    when mode = 'X';
      PTITLE = 'Keel - Cancel order ' + %char(id);
      PKEYS = 'F3=Exit   F10=Cancel the order   F12=Go back';
      PMSG = 'Press F10 to cancel what has not come yet.';
    other;
      PTITLE = 'Keel - Order ' + %char(id);
      PKEYS = 'Enter=Continue   F3=Exit   F12=Cancel';
  endsl;
  if typing;
    PKEYS = 'Enter=Check   F3=Exit   F4=List   F10=Save   F12=Cancel';
  endif;

  PVEND   = order.vendid;
  PVENDNM = order.vendname;
  PDATE   = %char(order.orderdate: *iso);
  PPO     = order.vendref;
  PTOTAL  = order.total;
  ind.isError  = *off;
  ind.badVend  = *off;
  ind.badDate  = *off;
  ind.readOnly = not typing;
  ind.canDo    = (mode <> 'V');
  loadLines(typing);

  dow *on;
    write LNFOOT;
    exfmt LNCTL;
    if ind.exit;
      return;
    endif;
    if ind.cancel;
      if mode <> 'V';
        message = 'Nothing was changed.';
      endif;
      return;
    endif;
    if mode = 'V';
      return;
    endif;

    if not typing;
      if not ind.doIt;
        iter;
      endif;
      result = po_cancel(id);
      message = 'Order ' + %char(id) + ' was cancelled.';
      if not result.ok;
        fail(result.message);
      endif;
      return;
    endif;

    ind.badVend = *off;
    ind.badDate = *off;
    ind.isError = *off;
    PMSG = '';
    if ind.prompt;
      promptField();
      iter;
    endif;
    if LCSRRRN > 0;
      LTOPREC = LCSRRRN;
    endif;

    badRow = 0;
    readLines();
    order.vendid = PVEND;
    order.vendref = PPO;
    order.total = 0;
    test(de) *iso PDATE;
    if %error;
      result = po_check(order: lines: lineCount);   // for the names
      result.ok = *off;
      result.field = 'orderdate';
      result.message = 'Type a date as YYYY-MM-DD.';
    else;
      order.orderdate = %date(PDATE: *iso);
      if ind.doIt;
        result = po_save(order: lines: lineCount);
        if result.ok;
          message = 'Order ' + %char(order.id) + ' was saved.';
          return;
        endif;
      else;
        result = po_check(order: lines: lineCount);
      endif;
    endif;

    if %subst(result.field + '    ': 1: 4) = 'line';
      badRow = rowOf(%int(%subst(result.field: 5)));
      LTOPREC = badRow;
    endif;
    PVENDNM = order.vendname;
    PTOTAL = order.total;
    ind.badVend = (result.field = 'vendid');
    ind.badDate = (result.field = 'orderdate');
    ind.isError = not result.ok;
    PMSG = result.message;
    if result.ok;
      PMSG = 'Press F10 to save the order.';
    endif;
    showLines(0);
  enddo;
end-proc;

// ---------------------------------------------------------------
// Fill the rows: the order's lines, and when typing, empty ones up to 40
// ---------------------------------------------------------------
dcl-proc loadLines;
  dcl-pi *n;
    typing ind const;
  end-pi;
  dcl-s rows int(10);

  ind.lineDsp = *off;
  ind.lineEnd = *off;
  ind.lineClr = *on;
  write LNCTL;
  ind.lineClr = *off;
  ind.badSku = *off;
  ind.badQty = *off;
  ind.toSku = *off;
  ind.toQty = *off;

  rows = lineCount;
  if typing;
    rows = PO_MAXLINES;
  endif;
  for lrrn = 1 to rows;
    LSKU = '';
    LNAME = '';
    LQTY = 0;
    LCOST = 0;
    if lrrn <= lineCount;
      LSKU = lines(lrrn).sku;
      LNAME = lines(lrrn).name;
      LQTY = lines(lrrn).qty;
      LCOST = lines(lrrn).cost;
    endif;
    LWAS = LSKU;
    LWASPR = LCOST;
    write LNSFL;
  endfor;
  ind.lineDsp = (rows > 0);
  ind.lineEnd = *on;
  LTOPREC = 1;
end-proc;

// ---------------------------------------------------------------
// Take the rows typed in, leaving out empty ones.  A new or changed item
// gets its average cost, unless a cost was typed too
// ---------------------------------------------------------------
dcl-proc readLines;
  dcl-ds item  likeds(item_t);
  dcl-ds found likeds(result_t);

  clear lines;
  lineCount = 0;
  for lrrn = 1 to PO_MAXLINES;
    chain lrrn LNSFL;
    if LSKU = '' and LQTY = 0;
      iter;
    endif;
    lineCount += 1;
    rowOf(lineCount) = lrrn;
    lines(lineCount).sku = %trim(LSKU);
    lines(lineCount).qty = LQTY;
    lines(lineCount).cost = LCOST;
    if LSKU <> LWAS and LCOST = LWASPR and LSKU <> '';
      found = item_find(%trim(LSKU): item);
      if found.ok and item.cost <= 99999.9999;
        lines(lineCount).cost = item.cost;
      endif;
    endif;
  endfor;
end-proc;

// ---------------------------------------------------------------
// Show what was found out about each row, and mark the one at fault.
// After F4, put the cursor on the quantity of row atQty
// ---------------------------------------------------------------
dcl-proc showLines;
  dcl-pi *n;
    atQty int(10) const;
  end-pi;
  dcl-s n int(10) inz(0);

  for lrrn = 1 to PO_MAXLINES;
    chain lrrn LNSFL;
    LNAME = '';
    if n < lineCount and rowOf(n + 1) = lrrn;
      n += 1;
      LSKU = lines(n).sku;
      LNAME = lines(n).name;
      LCOST = lines(n).cost;
    else;
      LCOST = 0;
    endif;
    LWAS = LSKU;
    LWASPR = LCOST;
    ind.badSku = (lrrn = badRow and LNAME = '');
    ind.badQty = (lrrn = badRow and LNAME <> '');
    ind.toSku = ind.badSku;
    ind.toQty = (ind.badQty or lrrn = atQty);
    update LNSFL;
  endfor;
  ind.badSku = *off;
  ind.badQty = *off;
  ind.toSku = *off;
  ind.toQty = *off;
end-proc;

// ---------------------------------------------------------------
// F4: a list of items on a line, or of vendors anywhere else
// ---------------------------------------------------------------
dcl-proc promptField;
  dcl-s row    int(10);
  dcl-s id     int(10);
  dcl-s code   varchar(20);
  dcl-s search varchar(40);

  row = LCSRRRN;
  if row = 0;
    pick('V': '': id: code);
    if id > 0;
      PVEND = id;
    endif;
  else;
    LTOPREC = row;
    chain row LNSFL;
    search = %trim(LSKU);
    pick('I': search: id: code);
    chain row LNSFL;
    if id > 0;
      LSKU = code;
      LCOST = 0;
      LWAS = '';
      LWASPR = 0;
      update LNSFL;
    endif;
  endif;

  badRow = 0;
  readLines();
  order.vendid = PVEND;
  result = po_check(order: lines: lineCount);       // for the names
  PVENDNM = order.vendname;
  if id > 0;
    showLines(row);
  else;
    showLines(0);
  endif;
end-proc;

// ---------------------------------------------------------------
dcl-proc receiveOrder;
  dcl-pi *n;
    id int(10) const;
  end-pi;
  dcl-ds rcpt likeds(rcpt_t);
  dcl-s qtys packed(13: 3) dim(40);

  result = user_may('pos.receive');
  if result.ok;
    result = po_get(id: order: lines: lineCount);
  endif;
  if not result.ok;
    fail(result.message);
    return;
  elseif order.status <> 'O';
    fail('Only an open order can be received.');
    return;
  endif;

  HTITLE = 'Keel - Receive order ' + %char(id);
  HVENDNM = order.vendname;
  HDATE = %char(%date(): *iso);
  HSLIP = '';
  HMSG = 'Change what differs, then press F10 to receive.';
  ind.isError = *off;
  ind.badRcDate = *off;
  ind.badRcpt = *off;

  ind.rcptDsp = *off;
  ind.rcptEnd = *off;
  ind.rcptClr = *on;
  write SHCTL;
  ind.rcptClr = *off;
  for hrrn = 1 to lineCount;
    HSKU = lines(hrrn).sku;
    HNAME = lines(hrrn).name;
    HLEFT = lines(hrrn).qty - lines(hrrn).received;
    HQTY = HLEFT;
    write SHSFL;
  endfor;
  ind.rcptDsp = *on;
  ind.rcptEnd = *on;
  HTOPREC = 1;

  dow *on;
    write SHFOOT;
    exfmt SHCTL;
    if ind.exit;
      return;
    endif;
    if ind.cancel;
      message = 'Nothing was received.';
      return;
    endif;
    if not ind.doIt;
      iter;
    endif;

    clear qtys;
    for hrrn = 1 to lineCount;
      chain hrrn SHSFL;
      qtys(hrrn) = HQTY;
    endfor;
    test(de) *iso HDATE;
    if %error;
      result.ok = *off;
      result.field = 'rcptdate';
      result.message = 'Type a date as YYYY-MM-DD.';
    else;
      clear rcpt;
      rcpt.poid     = id;
      rcpt.rcptdate = %date(HDATE: *iso);
      rcpt.slip     = HSLIP;
      result = rcpt_post(rcpt: qtys);
      if result.ok;
        message = 'Receipt ' + %char(rcpt.id) + ' was made. Its bill can '
                + 'be entered from Receipts.';
        return;
      endif;
    endif;

    HMSG = result.message;
    ind.isError   = *on;
    ind.badRcDate = (result.field = 'rcptdate');
    badRow = 0;
    if %subst(result.field + '    ': 1: 4) = 'line';
      badRow = %int(%subst(result.field: 5));
      HTOPREC = badRow;
    endif;
    for hrrn = 1 to lineCount;
      chain hrrn SHSFL;
      ind.badRcpt = (hrrn = badRow);
      update SHSFL;
    endfor;
    ind.badRcpt = *off;
  enddo;
end-proc;

/copy QRPGLESRC,KLARCH_C
