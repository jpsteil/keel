**free
// Keel: customers on a 5250 screen.  Only the screens are here: the
// rules and the data are in service program KLCUSTS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLCUSTD workstn extdesc('KLCUSTD') extfile(*extdesc)
      sfile(CUSFL: rrn) indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLARCH_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLSET_H
/copy QRPGLESRC,KLCUST_H

dcl-pr newOrder extpgm('KLORDRR');
  newFor  int(10) const;
  message varchar(76);
  ok      ind;
  exited  ind;
end-pr;

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  add       ind pos(6);
  archives  ind pos(9);
  cancel    ind pos(12);
  sflDsp    ind pos(31);
  sflClr    ind pos(32);
  sflEnd    ind pos(33);
  badOption ind pos(40);
  readOnly  ind pos(50);
  showId    ind pos(51);
  isError   ind pos(61);
  badField  char(5) pos(70);
  badName   ind pos(70);
  badEmail  ind pos(71);
  badLimit  ind pos(72);
  badTax    ind pos(73);
  badActive ind pos(74);
  hidePrice  ind pos(91);
  hideCost   ind pos(92);
  hideCredit ind pos(93);
  hideBooks  ind pos(94);
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds cust   likeds(customer_t);
dcl-ds result likeds(result_t);
dcl-ds company likeds(settings_t);

dcl-s rrn        int(10);
dcl-s rowCount   int(10);
dcl-s lastSearch like(SRCHNM);
dcl-s message    varchar(76);
dcl-s archived ind inz(*off);
dcl-s failed     ind;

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
  exfmt CUCTL;
  message = '';
  failed = *off;

  if ind.exit or ind.cancel;
    leave;
  endif;

  // Stay on the page being looked at
  if CSRRRN > 0 and CSRRRN <= rowCount;
    TOPREC = CSRRRN;
  endif;

  if ind.archives;
    archived = not archived;
    TOPREC = 1;
    loadList();
  elseif ind.add;
    showCustomer('A': 0);
    if not ind.exit;
      loadList();
    endif;
  elseif SRCHNM <> lastSearch;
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
  write CUCTL;
  ind.sflClr = *off;
  ind.badOption = *off;

  rowCount = 0;
  lastSearch = SRCHNM;

  archivedNote();
  result = cust_listOpen(%trim(SRCHNM): archived);
  if not result.ok;
    if message = '';
      message = result.message;
    endif;
    failed = *on;
    return;
  endif;

  dow rowCount < MAX_ROWS and cust_listNext(cust);
    rowCount += 1;
    rrn = rowCount;
    SID = cust.id;
    SNUM = cust.id;
    SERR = '';
    SOPT = '';
    SNAME = cust.name;
    SCITY = cust.city;
    SPHONE = cust.phone;
    SACTIVE = cust.active;
    write CUSFL;
  enddo;
  cust_listClose();

  ind.sflDsp = (rowCount > 0);
  ind.sflEnd = *on;
  if TOPREC > rowCount;
    TOPREC = rowCount;
  endif;
  if TOPREC < 1;
    TOPREC = 1;
  endif;

  if message = '';
    if rowCount = 0 and SRCHNM = '';
      message = 'There are no customers yet. Press F6 to add one.';
    elseif rowCount = 0;
      message = 'No names contain "' + %trim(SRCHNM) + '".';
    elseif rowCount = MAX_ROWS;
      message = 'Only the first 9999 are shown. Search to see others.';
    endif;
  endif;
end-proc;

// ---------------------------------------------------------------
// Mark options that are not listed.  Nothing runs if any is wrong
// ---------------------------------------------------------------
dcl-proc optionsAreValid;
  dcl-pi *n ind end-pi;
  dcl-s firstBad int(10) inz(0);

  for rrn = 1 to rowCount;
    chain rrn CUSFL;
    ind.badOption = not (SOPT = '' or SOPT = '1' or SOPT = '3'
                         or SOPT = '2' or SOPT = '5' or SOPT = '6');
    if ind.badOption and firstBad = 0;
      firstBad = rrn;
    endif;
    if ind.badOption or SERR = 'Y';
      if ind.badOption;
        SERR = 'Y';
      else;
        SERR = '';
      endif;
      SNUM = SID;
      update CUSFL;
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
    chain rrn CUSFL;
    if SOPT = '';
      iter;
    endif;
    didOne = *on;
    TOPREC = rrn;
    if SOPT = '1';
      showNotes('customers': SID: ind.exit);
    elseif SOPT = '3';
      archiveOne('customers': SID);
    elseif SOPT = '6';
      startNew(SID);
    elseif SOPT = '2';
      showCustomer('C': SID);
    else;
      showCustomer('V': SID);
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
// A new sales order, with the customer filled in
// ---------------------------------------------------------------
dcl-proc startNew;
  dcl-pi *n;
    id int(10) const;
  end-pi;
  dcl-s ok ind;

  newOrder(id: message: ok: ind.exit);
  failed = not ok;
end-proc;

// ---------------------------------------------------------------
// The panel.  Mode: A=add, C=change, V=display
// ---------------------------------------------------------------
dcl-proc showCustomer;
  dcl-pi *n;
    mode char(1) const;
    id   int(10) const;
  end-pi;

  if mode <> 'V';
    result = user_may('customers.change');
    if mode = 'A';
      result = user_may('customers.add');
    endif;
    if not result.ok;
      message = result.message;
      failed = *on;
      return;
    endif;
  endif;

  clear cust;
  cust.active = 'Y';
  if mode = 'A';
    result = set_get(company);
    cust.creditlim = company.creditlim;
    cust.taxrate = company.taxrate;
    if ind.hideCredit;
      cust.creditlim = 0;
    endif;
  endif;
  if mode <> 'A';
    result = cust_get(id: cust);
    if not result.ok;
      message = result.message;
      failed = *on;
      return;
    endif;
  endif;

  PID     = cust.id;
  PNAME   = cust.name;
  PCONT   = cust.contact;
  PPHONE  = cust.phone;
  PEMAIL  = cust.email;
  PADDR   = cust.address;
  PCITY   = cust.city;
  PREGION = cust.region;
  PPOST   = cust.postcode;
  PLIMIT  = cust.creditlim;
  PTAX    = cust.taxrate;
  PACTIVE = cust.active;
  PCHG = %char(%date(cust.changed): *iso) + ' '
       + %char(%time(cust.changed): *hms);
  if cust.changedby <> '';
    PCHG = %trimr(PCHG) + ' by ' + cust.changedby;
  endif;
  PMSG = '';
  ind.isError  = *off;
  ind.badField = *all'0';
  ind.showId   = (mode <> 'A');
  ind.readOnly = (mode = 'V');

  PKEYS = 'Enter=Save   F3=Exit   F12=Cancel';
  select;
    when mode = 'A';
      PTITLE = 'Keel - Add a customer';
    when mode = 'C';
      PTITLE = 'Keel - Change a customer';
    other;
      PTITLE = 'Keel - Display customer';
      PKEYS = 'Enter=Continue   F3=Exit   F12=Cancel';
  endsl;

  dow *on;
    exfmt CUPNL;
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

    cust.name      = PNAME;
    cust.contact   = PCONT;
    cust.phone     = PPHONE;
    cust.email     = PEMAIL;
    cust.address   = PADDR;
    cust.city      = PCITY;
    cust.region    = PREGION;
    cust.postcode  = PPOST;
    cust.creditlim = PLIMIT;
    cust.taxrate   = PTAX;
    cust.active    = PACTIVE;

    result = cust_save(cust);
    if result.ok;
      leave;
    endif;

    PMSG = result.message;
    ind.isError   = *on;
    ind.badField  = *all'0';
    ind.badName   = (result.field = 'name');
    ind.badEmail  = (result.field = 'email');
    ind.badLimit  = (result.field = 'creditlim');
    ind.badTax    = (result.field = 'taxrate');
    ind.badActive = (result.field = 'active');
  enddo;

  if mode = 'A';
    message = cust.name + ' was added as number ' + %char(cust.id) + '.';
  else;
    message = cust.name + ' was changed.';
  endif;
end-proc;

/copy QRPGLESRC,KLARCH_C
