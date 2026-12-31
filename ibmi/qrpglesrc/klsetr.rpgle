**free
// Keel: company settings on a 5250 screen.  Only the screen is here: the
// rules and the data are in service program KLSETS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLSETD workstn extdesc('KLSETD') extfile(*extdesc)
      sfile(SASFL: rrn) indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLSET_H

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  cancel    ind pos(12);
  sflDsp    ind pos(31);
  sflClr    ind pos(32);
  sflEnd    ind pos(33);
  badAcct   ind pos(41);
  readOnly  ind pos(50);
  isError   ind pos(61);
  bad       ind pos(70) dim(6);
end-ds;

dcl-ds set    likeds(settings_t);
dcl-ds accts  likeds(setacct_t) dim(20);
dcl-ds result likeds(result_t);
dcl-s rrn    int(10);
dcl-s count  int(10);
dcl-s badRow int(10);

*inlr = *on;
result = user_signOn();
if result.ok;
  result = set_accts(accts: count);
endif;
if result.ok;
  result = set_get(set);
endif;
PMSG = result.message;
ind.isError = not result.ok;
ind.readOnly = not result.ok or not user_can('settings.change');
PKEYS = 'Enter=Save   F3=Exit   F12=Cancel';
if ind.readOnly;
  PKEYS = 'Enter=Continue   F3=Exit   F12=Cancel';
endif;

PNAME   = set.name;
PADDR   = set.address;
PCITY   = set.city;
PREGION = set.region;
PPOST   = set.postcode;
PPHONE  = set.phone;
PEMAIL  = set.email;
PTAXNO  = set.taxno;
PDAYS   = set.invdays;
PTERMS  = set.terms;
PTAX    = set.taxrate;
PLIMIT  = set.creditlim;
PLIB    = set.library;
loadAccounts();

dow *on;
  write SAFOOT;
  exfmt SACTL;
  if ind.exit or ind.cancel or ind.readOnly;
    leave;
  endif;

  set.name      = PNAME;
  set.address   = PADDR;
  set.city      = PCITY;
  set.region    = PREGION;
  set.postcode  = PPOST;
  set.phone     = PPHONE;
  set.email     = PEMAIL;
  set.taxno     = PTAXNO;
  set.invdays   = PDAYS;
  set.terms     = PTERMS;
  set.taxrate   = PTAX;
  set.creditlim = PLIMIT;
  for rrn = 1 to count;
    chain rrn SASFL;
    accts(rrn).acctno = XACCT;
  endfor;

  result = set_save(set: accts: count);
  badRow = 0;
  if %subst(result.field + '    ': 1: 4) = 'line';
    badRow = %int(%subst(result.field: 5));
    TOPREC = badRow;
  elseif CSRRRN > 0;
    TOPREC = CSRRRN;
  endif;
  ind.isError = not result.ok;
  ind.bad(1) = (result.field = 'name');
  ind.bad(2) = (result.field = 'email');
  ind.bad(3) = (result.field = 'invdays');
  ind.bad(4) = (result.field = 'terms');
  ind.bad(5) = (result.field = 'taxrate');
  ind.bad(6) = (result.field = 'creditlim');
  PMSG = result.message;
  if result.ok;
    PMSG = 'The settings were saved.';
    result = set_accts(accts: count);        // for the names
    loadAccounts();
  else;
    for rrn = 1 to count;
      chain rrn SASFL;
      ind.badAcct = (rrn = badRow);
      update SASFL;
    endfor;
    ind.badAcct = *off;
  endif;
enddo;
return;

// ---------------------------------------------------------------
dcl-proc loadAccounts;
  ind.sflDsp = *off;
  ind.sflEnd = *off;
  ind.sflClr = *on;
  write SACTL;
  ind.sflClr = *off;
  for rrn = 1 to count;
    XCODE = accts(rrn).code;
    XNAME = accts(rrn).name;
    XACCT = accts(rrn).acctno;
    XANAME = accts(rrn).acctname;
    write SASFL;
  endfor;
  ind.sflDsp = (count > 0);
  ind.sflEnd = *on;
  TOPREC = 1;
end-proc;
