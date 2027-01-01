**free
// Keel: what one of an item is made of.  Called from KLITEMR.  The rules
// and the data are in service program KLWORKS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLBOMD workstn extdesc('KLBOMD') extfile(*extdesc)
      sfile(LNSFL: lrrn) indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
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

dcl-pi *n;
  itemid int(10) const;
end-pi;

dcl-ds ind len(99) qualified;
  exit     ind pos(3);
  prompt   ind pos(4);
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
dcl-ds parts  likeds(part_t) dim(40);
dcl-ds result likeds(result_t);
dcl-s lrrn   int(10);
dcl-s count  int(10);
dcl-s rowOf  int(10) dim(40);
dcl-s badRow int(10);

*inlr = *on;
result = item_get(itemid: item);
if result.ok;
  PITEM = item.sku + '  ' + item.name;
  result = bom_get(itemid: parts: count);
endif;
PMSG = result.message;
ind.isError = not result.ok;
PKEYS = 'Enter=Save   F3=Exit   F4=List   F12=Cancel';
if result.ok and item.type <> 'M';
  ind.readOnly = *on;
  PMSG = 'This item is bought, so it has no parts list. Change its type '
       + 'to M first.';
elseif result.ok;
  result = user_may('items.parts');
  ind.readOnly = not result.ok;
else;
  ind.readOnly = *on;
endif;
if ind.readOnly;
  PKEYS = 'Enter=Continue   F3=Exit   F12=Cancel';
endif;
loadLines();

dow *on;
  write LNFOOT;
  exfmt LNCTL;
  if ind.exit or ind.cancel or ind.readOnly;
    leave;
  endif;
  PMSG = '';
  ind.isError = *off;
  if ind.prompt;
    promptPart();
    iter;
  endif;

  if LCSRRRN > 0;
    LTOPREC = LCSRRRN;
  endif;
  badRow = 0;
  readLines();
  result = bom_save(itemid: parts: count);
  if result.ok;
    leave;
  endif;
  if %subst(result.field + '    ': 1: 4) = 'line';
    badRow = rowOf(%int(%subst(result.field: 5)));
    LTOPREC = badRow;
  endif;
  PMSG = result.message;
  ind.isError = *on;
  showLines(0);
enddo;
return;

// ---------------------------------------------------------------
dcl-proc loadLines;
  dcl-s rows int(10);

  ind.lineClr = *on;
  write LNCTL;
  ind.lineClr = *off;
  rows = WORK_MAXPARTS;
  if ind.readOnly;
    rows = count;
  endif;
  for lrrn = 1 to rows;
    LSKU = '';
    LNAME = '';
    LQTY = 0;
    LUNIT = '';
    if lrrn <= count;
      LSKU = parts(lrrn).sku;
      LNAME = parts(lrrn).name;
      LQTY = parts(lrrn).qty;
      LUNIT = parts(lrrn).unit;
    endif;
    write LNSFL;
  endfor;
  ind.lineDsp = (rows > 0);
  ind.lineEnd = *on;
  LTOPREC = 1;
end-proc;

// ---------------------------------------------------------------
dcl-proc readLines;
  clear parts;
  count = 0;
  for lrrn = 1 to WORK_MAXPARTS;
    chain lrrn LNSFL;
    if LSKU = '' and LQTY = 0;
      iter;
    endif;
    count += 1;
    rowOf(count) = lrrn;
    parts(count).sku = %trim(LSKU);
    parts(count).name = %trim(LNAME);
    parts(count).qty = LQTY;
    parts(count).unit = %trim(LUNIT);
  endfor;
end-proc;

// ---------------------------------------------------------------
dcl-proc showLines;
  dcl-pi *n;
    atQty int(10) const;
  end-pi;
  dcl-s n int(10) inz(0);

  for lrrn = 1 to WORK_MAXPARTS;
    chain lrrn LNSFL;
    LNAME = '';
    if n < count and rowOf(n + 1) = lrrn;
      n += 1;
      LSKU = parts(n).sku;
      LNAME = parts(n).name;
      LUNIT = parts(n).unit;
    endif;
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
dcl-proc promptPart;
  dcl-ds one likeds(item_t);
  dcl-s row    int(10);
  dcl-s id     int(10);
  dcl-s code   varchar(20);
  dcl-s search varchar(40);

  row = LCSRRRN;
  if row = 0;
    PMSG = 'Put the cursor on a line, then press F4.';
    ind.isError = *on;
    return;
  endif;
  LTOPREC = row;
  chain row LNSFL;
  if AFLD = 'LUNIT';
    result = item_find(%trim(LSKU): one);
    if result.ok;
      pick('N': '': id: code: %char(one.id));
    endif;
    if result.ok and id > 0;
      chain row LNSFL;
      LUNIT = code;
      update LNSFL;
    endif;
    return;
  endif;
  search = %trim(LSKU);
  pick('I': search: id: code);
  if id = 0;
    return;
  endif;
  chain row LNSFL;
  LSKU = code;
  LNAME = '';
  result = item_get(id: one);
  if result.ok;
    LNAME = one.name;
    LUNIT = one.unit;
  endif;
  update LNSFL;
  badRow = 0;
  readLines();
  showLines(row);
end-proc;
