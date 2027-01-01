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
/copy QRPGLESRC,KLUNIT_H
/copy QRPGLESRC,KLITEM_H

dcl-pr partsList extpgm('KLBOMR');
  itemid int(10) const;
end-pr;

dcl-pr unitsOf extpgm('KLITUNR');
  itemid int(10) const;
  exited ind;
end-pr;

dcl-pr pick extpgm('KLPICKR');
  kind   char(1) const;
  search varchar(40) const;
  id     int(10);
  code   varchar(20);
  about  varchar(10) const options(*nopass);
end-pr;

dcl-pr newWork extpgm('KLWORKR');
  newFor  int(10) const;
  message varchar(76);
  ok      ind;
  exited  ind;
end-pr;

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  prompt    ind pos(4);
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
  bad       ind pos(70) dim(9);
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
    ind.badOption = (%check(' 12356789WwUu': SOPT) > 0);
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
      when SOPT = 'U' or SOPT = 'u';
        unitsOf(SID: ind.exit);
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
  PSELL   = item.sellunit;
  PBUY    = item.buyunit;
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

  PKEYS = 'Enter=Save   F3=Exit   F4=Units   F12=Cancel';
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
    if ind.prompt;
      promptUnit(id);
      iter;
    endif;

    item.sku     = %trim(PSKU);
    item.name    = %trim(PNAME);
    item.unit    = %trim(PUNIT);
    item.sellunit = %trim(PSELL);
    item.buyunit = %trim(PBUY);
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
    ind.bad(8) = (result.field = 'sellunit');
    ind.bad(9) = (result.field = 'buyunit');
  enddo;

  message = 'Item ' + item.sku + ' was changed.';
  if mode = 'A';
    message = 'Item ' + item.sku + ' was added.';
  endif;
end-proc;

// ---------------------------------------------------------------
// F4: any unit, or for what it is sold and bought in, one that converts
// ---------------------------------------------------------------
dcl-proc promptUnit;
  dcl-pi *n;
    id int(10) const;
  end-pi;
  dcl-s chosen int(10);
  dcl-s code   varchar(20);

  PMSG = '';
  ind.isError = *off;
  ind.bad = *off;
  if (AFLD = 'PSELL' or AFLD = 'PBUY') and id > 0;
    pick('N': '': chosen: code: %char(id));
  else;
    pick('Q': '': chosen: code);
  endif;
  if chosen = 0;
    return;
  endif;
  if AFLD = 'PSELL';
    PSELL = code;
    ind.bad(8) = *on;
  elseif AFLD = 'PBUY';
    PBUY = code;
    ind.bad(9) = *on;
  else;
    PUNIT = code;
    ind.bad(3) = *on;
  endif;
end-proc;

// ---------------------------------------------------------------
// What the stock unit's cost is for one of another unit
// ---------------------------------------------------------------
dcl-proc costIn;
  dcl-pi *n packed(9: 4);
    unit varchar(6) const;
  end-pi;
  dcl-ds done likeds(result_t);
  dcl-s code varchar(6);
  dcl-s num  packed(31: 14);
  dcl-s den  packed(31: 14);
  dcl-s answer packed(19: 6);

  code = unit;
  done = unit_factor(item.id: code: num: den);
  if done.ok;
    done = unit_convert(item.cost: num: den: 4: answer);
  endif;
  if not done.ok or answer > 99999.9999;
    return 0;
  endif;
  return answer;
end-proc;

// ---------------------------------------------------------------
// Kind R=receive bought goods, A=type in what was counted
// ---------------------------------------------------------------
dcl-proc changeStock;
  dcl-pi *n;
    kind char(1) const;
    id   int(10) const;
  end-pi;
  dcl-s qty  packed(13: 3);
  dcl-s was  varchar(6);
  dcl-s cost packed(9: 4);
  dcl-s unit varchar(6);
  dcl-s num  packed(31: 14);
  dcl-s den  packed(31: 14);
  dcl-s answer packed(19: 6);
  dcl-s id2  int(10);
  dcl-s code varchar(20);

  if not mayDo('items.stock') or not readItem(id);
    return;
  endif;
  TITEM = item.sku + '  ' + item.name;
  TDATE = %char(%date(): *iso);
  TREF = '';
  TMSG = '';
  TKEPT = item.unit;
  TUNIT = item.unit;
  if kind = 'R' and item.buyunit <> '';
    TUNIT = item.buyunit;
  endif;
  was = %trim(TUNIT);
  cost = costIn(was);             // 0 when they can't see costs
  TCOST = cost;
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
    TMSG = '';

    if ind.prompt;
      pick('N': '': id2: code: %char(id));
      if id2 > 0;
        TUNIT = code;
      endif;
      ind.bad(1) = *on;         // on to the quantity
    endif;
    unit = %trim(TUNIT);
    result = unit_factor(id: unit: num: den);
    if not result.ok;
      TMSG = result.message;
      ind.bad(1) = *off;
      ind.bad(5) = *on;
      iter;
    endif;
    TUNIT = unit;
    if unit <> was;
      // The cost shown was for the other unit
      if TCOST = cost;
        cost = costIn(unit);
        TCOST = cost;
      endif;
      was = unit;
      TMSG = 'The quantity and cost are for ' + unit
           + ' now. Press Enter to save.';
      ind.bad(1) = *on;
      iter;
    elseif ind.prompt;
      iter;
    endif;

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
      // What was counted, in the unit it is kept in
      result = unit_convert(TQTY: num: den: 3: answer);
      if not result.ok or answer > 9999999999.999;
        TMSG = 'That is too much to convert.';
        ind.bad(1) = *on;
        iter;
      endif;
      qty = answer - item.onhand;
      if qty = 0;
        message = 'The count matches, so nothing was changed.';
        return;
      endif;
    endif;

    if kind = 'A';
      // The difference is in its own unit, so the cost must be too
      answer = TCOST;
      if TCOST = cost;
        answer = item.cost;
      elseif TCOST <> 0;
        result = unit_convert(TCOST: den: num: 4: answer);
      endif;
      result = item_stock(id: kind: qty: answer: %date(TDATE: *iso):
                          %trim(TREF));
    else;
      result = item_stock(id: kind: qty: TCOST: %date(TDATE: *iso):
                          %trim(TREF): unit);
    endif;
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
