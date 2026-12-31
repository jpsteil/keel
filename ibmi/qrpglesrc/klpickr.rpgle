**free
// Keel: choose a customer, vendor or item in a window.  Kind C=customers,
// V=vendors, I=items, M=items made here, U=people who may see About, such
// as orders.  Search is what was typed so
// far.  Id comes back as 0 if nothing was chosen.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLPICKD workstn extdesc('KLPICKD') extfile(*extdesc)
      sfile(PKSFL: rrn) indds(ind) usropn;

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLCUST_H
/copy QRPGLESRC,KLVEND_H
/copy QRPGLESRC,KLITEM_H
/copy QRPGLESRC,KLNOTE_H

dcl-pi *n;
  kind   char(1) const;
  search varchar(40) const;
  id     int(10);
  code   varchar(20);
  about  varchar(10) const options(*nopass);
end-pi;

dcl-ds ind len(99) qualified;
  exit   ind pos(3);
  cancel ind pos(12);
  sflDsp ind pos(31);
  sflClr ind pos(32);
  sflEnd ind pos(33);
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds result likeds(result_t);
dcl-ds cust   likeds(customer_t);
dcl-ds vend   likeds(vendor_t);
dcl-ds item   likeds(item_t);
dcl-s userId   int(10);
dcl-s userName varchar(30);
dcl-s fullName varchar(40);
dcl-s rrn    int(10);
dcl-s rows   int(10);
dcl-s loaded varchar(40);

id = 0;
code = '';
open KLPICKD;
KTITLE = 'Choose an item';
if kind = 'C';
  KTITLE = 'Choose a customer';
elseif kind = 'V';
  KTITLE = 'Choose a vendor';
elseif kind = 'U';
  KTITLE = 'Choose who to tell';
endif;
KSEARCH = search;
loadList();
if rows = 0 and KSEARCH <> '';
  KSEARCH = '';
  loadList();
endif;

dow *on;
  write PKWIN;
  exfmt PKCTL;
  if ind.exit or ind.cancel;
    leave;
  endif;
  KMSG = '';
  if %trim(KSEARCH) <> loaded;
    loadList();
    iter;
  endif;
  for rrn = 1 to rows;
    chain rrn PKSFL;
    if KOPT = '1';
      id = KID;
      code = %trim(KCODE);
      leave;
    elseif KOPT <> '';
      TOPREC = rrn;
      leave;
    endif;
  endfor;
  if id > 0;
    leave;
  endif;
  KMSG = 'Type 1 next to one of them.';
enddo;

close KLPICKD;
*inlr = *on;
return;

// ---------------------------------------------------------------
dcl-proc loadList;
  dcl-s more ind;

  write PKWIN;
  ind.sflDsp = *off;
  ind.sflEnd = *off;
  ind.sflClr = *on;
  write PKCTL;
  ind.sflClr = *off;
  rows = 0;
  TOPREC = 1;
  loaded = %trim(KSEARCH);

  if kind = 'C';
    result = cust_listOpen(loaded);
  elseif kind = 'V';
    result = vend_listOpen(loaded);
  elseif kind = 'U';
    result = note_peopleOpen(about: loaded);
  else;
    result = item_listOpen(loaded: ' ');
  endif;
  if not result.ok;
    KMSG = result.message;
    return;
  endif;

  dow rows < MAX_ROWS;
    if kind = 'C';
      more = cust_listNext(cust);
    elseif kind = 'V';
      more = vend_listNext(vend);
    elseif kind = 'U';
      more = note_peopleNext(userId: userName: fullName);
    else;
      more = item_listNext(item);
    endif;
    if not more;
      leave;
    endif;
    if kind = 'C' and cust.active <> 'Y'
        or kind = 'V' and vend.active <> 'Y'
        or kind = 'M' and item.type <> 'M';
      iter;
    endif;
    rows += 1;
    rrn = rows;
    KOPT = '';
    if kind = 'C';
      KID = cust.id;
      KCODE = %char(cust.id);
      KNAME = cust.name;
    elseif kind = 'V';
      KID = vend.id;
      KCODE = %char(vend.id);
      KNAME = vend.name;
    elseif kind = 'U';
      KID = userId;
      KCODE = userName;
      KNAME = fullName;
    else;
      KID = item.id;
      KCODE = item.sku;
      KNAME = item.name;
    endif;
    write PKSFL;
  enddo;
  if kind = 'C';
    cust_listClose();
  elseif kind = 'V';
    vend_listClose();
  elseif kind = 'U';
    note_peopleClose();
  else;
    item_listClose();
  endif;

  ind.sflDsp = (rows > 0);
  ind.sflEnd = *on;
  if rows = 0;
    KMSG = 'Nothing found.';
  endif;
end-proc;
