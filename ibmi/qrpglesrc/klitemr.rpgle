**free
// Keel: items and stock on a 5250 screen.  Only the screens are here:
// the rules and the data are in service program KLITEMS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLITEMD workstn extdesc('KLITEMD') extfile(*extdesc)
      sfile(ITSFL: rrn) sfile(MVSFL: mrrn) indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLARCH_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLITEM_H

dcl-pr partsList extpgm('KLBOMR');
  itemid int(10) const;
end-pr;

dcl-pr newWork extpgm('KLWORKR');
  newFor  int(10) const;
  message varchar(76);
  ok      ind;
  exited  ind;
end-pr;

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  addNew    ind pos(6);
  toggle    ind pos(7);
  archives  ind pos(9);
  cancel    ind pos(12);
  sflDsp    ind pos(31);
  sflClr    ind pos(32);
  sflEnd    ind pos(33);
  moveDsp   ind pos(34);
  moveClr   ind pos(35);
  moveEnd   ind pos(36);
  badOption ind pos(40);
  readOnly  ind pos(50);
  showStock ind pos(51);
  isError   ind pos(61);
  bad       ind pos(70) dim(7);
  hidePrice  ind pos(91);
  hideCost   ind pos(92);
  hideCredit ind pos(93);
  hideBooks  ind pos(94);
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds item   likeds(item_t);
dcl-ds result likeds(result_t);

dcl-s rrn      int(10);
dcl-s mrrn     int(10);
dcl-s rowCount int(10);
dcl-s loaded   varchar(40);
dcl-s only     char(1) inz(' ');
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
  exfmt ITCTL;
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
      showItem('A': 0);
      if not ind.exit;
        loadList();
      endif;
    when ind.toggle;
      if only = 'L';
        only = ' ';
      else;
        only = 'L';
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
  write ITCTL;
  ind.sflClr = *off;
  ind.badOption = *off;
  rowCount = 0;
  loaded = %trim(CSEARCH);
  CTITLE = 'Keel - Items and stock';
  if only = 'L';
    CTITLE = 'Keel - Items low on stock';
  endif;

  archivedNote();
  result = item_listOpen(loaded: only: archived);
  if not result.ok;
    if message = '';
      message = result.message;
    endif;
    failed = *on;
    return;
  endif;
  dow rowCount < MAX_ROWS and item_listNext(item);
    rowCount += 1;
    rrn = rowCount;
    SID = item.id;
    SERR = '';
    SOPT = '';
    SSKU = item.sku;
    SNAME = item.name;
    SONHAND = item.onhand;
    SUNIT = item.unit;
    SACTIVE = item.active;
    SLOW = '';
    if item.active = 'Y' and item.onhand <= item.reorder;
      SLOW = 'Low';
    endif;
    write ITSFL;
  enddo;
  item_listClose();

  ind.sflDsp = (rowCount > 0);
  ind.sflEnd = *on;
  if TOPREC > rowCount;
    TOPREC = rowCount;
  endif;
  if TOPREC < 1;
    TOPREC = 1;
  endif;
  if rowCount = 0 and message = '';
    message = 'No items found.';
  endif;
end-proc;

// ---------------------------------------------------------------
dcl-proc optionsAreValid;
  dcl-pi *n ind end-pi;
  dcl-s firstBad int(10) inz(0);

  for rrn = 1 to rowCount;
    chain rrn ITSFL;
    ind.badOption = (%check(' 12356789Ww': SOPT) > 0);
    if ind.badOption and firstBad = 0;
      firstBad = rrn;
    endif;
    if ind.badOption or SERR = 'Y';
      SERR = '';
      if ind.badOption;
        SERR = 'Y';
      endif;
      update ITSFL;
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
    chain rrn ITSFL;
    if SOPT = '';
      iter;
    endif;
    didOne = *on;
    TOPREC = rrn;
    select;
      when SOPT = '1';
        showNotes('items': SID: ind.exit);
      when SOPT = '3';
        archiveOne('items': SID);
      when SOPT = '2';
        showItem('C': SID);
      when SOPT = '5';
        showItem('V': SID);
      when SOPT = '6';
        changeStock('R': SID);
      when SOPT = '7';
        changeStock('A': SID);
      when SOPT = '8';
        showMoves(SID);
      when SOPT = 'W' or SOPT = 'w';
        startNew(SID);
      other;
        partsList(SID);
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
// A new work order, with the item filled in
// ---------------------------------------------------------------
dcl-proc startNew;
  dcl-pi *n;
    id int(10) const;
  end-pi;
  dcl-s ok ind;

  newWork(id: message: ok: ind.exit);
  failed = not ok;
end-proc;

// ---------------------------------------------------------------
dcl-proc readItem;
  dcl-pi *n ind;
    id int(10) const;
  end-pi;

  result = item_get(id: item);
  if not result.ok;
    message = result.message;
    failed = *on;
  endif;
  return result.ok;
end-proc;

dcl-proc mayDo;
  dcl-pi *n ind;
    right varchar(20) const;
  end-pi;

  result = user_may(right);
  if not result.ok;
    message = result.message;
    failed = *on;
  endif;
  return result.ok;
end-proc;

// ---------------------------------------------------------------
// The item panel.  Mode: A=add, C=change, V=display
// ---------------------------------------------------------------
dcl-proc showItem;
  dcl-pi *n;
    mode char(1) const;
    id   int(10) const;
  end-pi;

  if mode = 'A' and not mayDo('items.add')
      or mode = 'C' and not mayDo('items.change');
    return;
  endif;
  clear item;
  item.unit = 'EA';
  item.type = 'B';
  item.active = 'Y';
  if mode <> 'A' and not readItem(id);
    return;
  endif;

  PSKU    = item.sku;
  PNAME   = item.name;
  PUNIT   = item.unit;
  PTYPE   = item.type;
  PPRICE  = item.price;
  PREORD  = item.reorder;
  PACTIVE = item.active;
  PONHAND = item.onhand;
  PVALUE  = item.value;
  PCOST   = item.cost;
  PCHG = %char(%date(item.changed): *iso) + ' '
       + %char(%time(item.changed): *hms) + ' by ' + item.changedby;
  PMSG = '';
  ind.isError   = *off;
  ind.bad       = *off;
  ind.showStock = (mode <> 'A');
  ind.readOnly  = (mode = 'V');

  PKEYS = 'Enter=Save   F3=Exit   F12=Cancel';
  select;
    when mode = 'A';
      PTITLE = 'Keel - Add an item';
    when mode = 'C';
      PTITLE = 'Keel - Change an item';
    other;
      PTITLE = 'Keel - Display item';
      PKEYS = 'Enter=Continue   F3=Exit   F12=Cancel';
  endsl;

  dow *on;
    exfmt ITPNL;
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

    item.sku     = %trim(PSKU);
    item.name    = %trim(PNAME);
    item.unit    = %trim(PUNIT);
    item.type    = PTYPE;
    item.price   = PPRICE;
    item.reorder = PREORD;
    item.active  = PACTIVE;
    result = item_save(item);
    if result.ok;
      leave;
    endif;

    PMSG = result.message;
    ind.isError = *on;
    ind.bad(1) = (result.field = 'sku');
    ind.bad(2) = (result.field = 'name');
    ind.bad(3) = (result.field = 'unit');
    ind.bad(4) = (result.field = 'type');
    ind.bad(5) = (result.field = 'price');
    ind.bad(6) = (result.field = 'reorder');
    ind.bad(7) = (result.field = 'active');
  enddo;

  message = 'Item ' + item.sku + ' was changed.';
  if mode = 'A';
    message = 'Item ' + item.sku + ' was added.';
  endif;
end-proc;

// ---------------------------------------------------------------
// Kind R=receive bought goods, A=type in what was counted
// ---------------------------------------------------------------
dcl-proc changeStock;
  dcl-pi *n;
    kind char(1) const;
    id   int(10) const;
  end-pi;
  dcl-s qty packed(13: 3);

  if not mayDo('items.stock') or not readItem(id);
    return;
  endif;
  TITEM = item.sku + '  ' + item.name;
  TDATE = %char(%date(): *iso);
  TREF = '';
  TMSG = '';
  TCOST = item.cost;              // 0 when they can't see costs
  ind.bad = *off;
  if kind = 'R';
    TTITLE  = 'Keel - Receive goods';
    TLABEL  = 'Received  . .';
    TREFLBL = 'Reference . .';
    THINT   = 'What one of them cost';
    TQTY    = 0;
  else;
    TTITLE  = 'Keel - Count stock';
    TLABEL  = 'Counted . . .';
    TREFLBL = 'Reason  . . .';
    THINT   = 'Used only if there are more';
    TQTY    = item.onhand;
  endif;

  dow *on;
    TONHAND = item.onhand;
    exfmt STPNL;
    if ind.exit;
      return;
    endif;
    if ind.cancel;
      message = 'Nothing was saved.';
      return;
    endif;
    ind.bad = *off;

    test(de) *iso TDATE;
    if %error;
      TMSG = 'Type a date as YYYY-MM-DD.';
      ind.bad(3) = *on;
      iter;
    endif;

    // Someone may have moved some since this screen was shown
    qty = TQTY;
    if kind = 'A';
      if not readItem(id);
        return;
      endif;
      if item.onhand <> TONHAND;
        TMSG = 'The stock changed while you were here. Check the count.';
        ind.bad(1) = *on;
        iter;
      endif;
      qty = TQTY - item.onhand;
      if qty = 0;
        message = 'The count matches, so nothing was changed.';
        return;
      endif;
    endif;

    result = item_stock(id: kind: qty: TCOST: %date(TDATE: *iso):
                        %trim(TREF));
    if result.ok;
      leave;
    endif;
    TMSG = result.message;
    ind.bad(1) = (result.field = 'qty');
    ind.bad(2) = (result.field = 'unitcost');
    ind.bad(3) = (result.field = 'movedate' or result.field = 'entrydate');
    ind.bad(4) = (result.field = 'ref');
  enddo;

  if readItem(id);
    message = 'There are now ' + %char(item.onhand) + ' ' + item.unit
            + ' of ' + item.sku + ' in stock.';
  endif;
end-proc;

// ---------------------------------------------------------------
dcl-proc showMoves;
  dcl-pi *n;
    id int(10) const;
  end-pi;
  dcl-ds move likeds(move_t);

  if not readItem(id);
    return;
  endif;
  MITEM = item.sku + '  ' + item.name;
  MMSG = '';
  ind.moveDsp = *off;
  ind.moveEnd = *off;
  ind.moveClr = *on;
  write MVCTL;
  ind.moveClr = *off;
  mrrn = 0;

  result = item_moveOpen(id);
  if not result.ok;
    message = result.message;
    failed = *on;
    return;
  endif;
  dow mrrn < MAX_ROWS and item_moveNext(move);
    mrrn += 1;
    MDATE = %char(move.movedate: *iso);
    select;
      when move.kind = 'R';
        MKIND = 'Received';
      when move.kind = 'S';
        MKIND = 'Shipped';
        if move.qty > 0;
          MKIND = 'Returned';
        endif;
      when move.kind = 'A';
        MKIND = 'Counted';
      when move.kind = 'I';
        MKIND = 'Used';
      other;
        MKIND = 'Produced';
    endsl;
    MQTY = move.qty;
    MVALUE = move.value;
    MREF = move.ref;
    MENTRY = move.entryid;
    write MVSFL;
  enddo;
  item_moveClose();
  ind.moveDsp = (mrrn > 0);
  ind.moveEnd = *on;
  if mrrn = 0;
    MMSG = 'Nothing has moved yet.';
  endif;

  write MVFOOT;
  exfmt MVCTL;
end-proc;

/copy QRPGLESRC,KLARCH_C
