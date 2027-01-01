**free
// Keel: how an item's units convert, such as 12 EA in a BOX.  Called from
// KLITEMR.  The rules and the data are in service program KLUNITS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLITUND workstn extdesc('KLITUND') extfile(*extdesc)
      sfile(LNSFL: lrrn) indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLUNIT_H
/copy QRPGLESRC,KLITEM_H

dcl-pr pick extpgm('KLPICKR');
  kind   char(1) const;
  search varchar(40) const;
  id     int(10);
  code   varchar(20);
  about  varchar(10) const options(*nopass);
end-pr;

dcl-pi *n;
  itemid int(10) const;
  exited ind;
end-pi;

dcl-ds ind len(99) qualified;
  exit     ind pos(3);
  prompt   ind pos(4);
  seeAll   ind pos(8);
  cancel   ind pos(12);
  lineDsp  ind pos(34);
  lineClr  ind pos(35);
  lineEnd  ind pos(36);
  badSku   ind pos(41);
  badQty   ind pos(42);
  toQty    ind pos(44);
  toSku    ind pos(45);
  readOnly ind pos(50);
  isError  ind pos(61);
end-ds;

dcl-ds item   likeds(item_t);
dcl-ds lines  likeds(itun_t) dim(20);
dcl-ds result likeds(result_t);
dcl-s lrrn   int(10);
dcl-s count  int(10);
dcl-s rowOf  int(10) dim(20);
dcl-s chosen int(10);
dcl-s code   varchar(20);
dcl-s badRow int(10);

*inlr = *on;
exited = *off;
result = item_get(itemid: item);
if result.ok;
  PITEM = item.sku + '  ' + item.name;
  PKEPT = item.unit;
  result = itun_get(itemid: lines: count);
endif;
PMSG = result.message;
ind.isError = not result.ok;
PKEYS = 'Enter=Save   F3=Exit   F4=List   F8=All its units   F12=Cancel';
ind.readOnly = *on;
if result.ok;
  result = user_may('items.change');
  ind.readOnly = not result.ok;
endif;
if ind.readOnly;
  PKEYS = 'Enter=Continue   F3=Exit   F8=All its units   F12=Cancel';
endif;
loadLines();

dow *on;
  write LNFOOT;
  exfmt LNCTL;
  exited = ind.exit;
  if ind.exit or ind.cancel;
    leave;
  endif;
  if ind.seeAll;
    pick('N': '': chosen: code: %char(itemid));      // only to look
    iter;
  elseif ind.readOnly;
    leave;
  endif;
  PMSG = '';
  ind.isError = *off;
  if ind.prompt;
    promptUnit();
    iter;
  endif;

  if LCSRRRN > 0;
    LTOPREC = LCSRRRN;
  endif;
  badRow = 0;
  readLines();
  result = itun_save(itemid: lines: count);
  if result.ok;
    leave;
  endif;
  if %subst(result.field + '    ': 1: 4) = 'line';
    badRow = rowOf(%int(%subst(result.field: 5)));
    LTOPREC = badRow;
  endif;
  PMSG = result.message;
  ind.isError = *on;
  showLines();
enddo;
return;

// ---------------------------------------------------------------
dcl-proc loadLines;
  dcl-s rows int(10);

  ind.lineClr = *on;
  write LNCTL;
  ind.lineClr = *off;
  rows = ITUN_MAXLINES;
  if ind.readOnly;
    rows = count;
  endif;
  for lrrn = 1 to rows;
    LUQTY = 0;
    LUNIT = '';
    LSQTY = 0;
    LNAME = '';
    LKEPT = item.unit;
    if lrrn <= count;
      LUQTY = lines(lrrn).unitqty;
      LUNIT = lines(lrrn).unit;
      LSQTY = lines(lrrn).stockqty;
      LNAME = lines(lrrn).name;
    endif;
    write LNSFL;
  endfor;
  ind.lineDsp = (rows > 0);
  ind.lineEnd = *on;
  LTOPREC = 1;
end-proc;

// ---------------------------------------------------------------
dcl-proc readLines;
  clear lines;
  count = 0;
  for lrrn = 1 to ITUN_MAXLINES;
    chain lrrn LNSFL;
    if LUNIT = '' and LUQTY = 0 and LSQTY = 0;
      iter;
    endif;
    count += 1;
    rowOf(count) = lrrn;
    lines(count).unit = %trim(LUNIT);
    lines(count).unitqty = LUQTY;
    lines(count).stockqty = LSQTY;
  endfor;
end-proc;

// ---------------------------------------------------------------
dcl-proc showLines;
  dcl-s n int(10) inz(0);

  for lrrn = 1 to ITUN_MAXLINES;
    chain lrrn LNSFL;
    LNAME = '';
    if n < count and rowOf(n + 1) = lrrn;
      n += 1;
      LUNIT = lines(n).unit;
      LNAME = lines(n).name;
    endif;
    ind.badSku = (lrrn = badRow and LNAME = '');
    ind.badQty = (lrrn = badRow and LNAME <> '');
    ind.toSku = ind.badSku;
    ind.toQty = ind.badQty;
    update LNSFL;
  endfor;
  ind.badSku = *off;
  ind.badQty = *off;
  ind.toSku = *off;
  ind.toQty = *off;
end-proc;

// ---------------------------------------------------------------
dcl-proc promptUnit;
  dcl-ds one likeds(unit_t);
  dcl-s row int(10);

  row = LCSRRRN;
  if row = 0;
    PMSG = 'Put the cursor on a line, then press F4.';
    ind.isError = *on;
    return;
  endif;
  LTOPREC = row;
  pick('Q': '': chosen: code);
  if chosen = 0;
    return;
  endif;
  chain row LNSFL;
  LUNIT = code;
  result = unit_get(chosen: one);
  LNAME = one.name;
  if LSQTY = 0;
    LSQTY = 1;
  endif;
  ind.toQty = *on;
  update LNSFL;
  ind.toQty = *off;
end-proc;
