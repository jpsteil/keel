**free
// Keel: main menu of one company.  Start: command KEEL, which may ask
// for the company first, or KEELMENU in the company's library
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLMENUD workstn extdesc('KLMENUD') extfile(*extdesc)
      indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLSET_H
/copy QRPGLESRC,KLNOTE_H

dcl-pr qcmdexc extpgm('QSYS/QCMDEXC');
  command char(100) const;
  length  packed(15: 5) const;
end-pr;

dcl-ds pgm psds qualified;
  library char(10) pos(81);
end-ds;

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  change    ind pos(9);
  cancel    ind pos(12);
  badChoice ind pos(40);
  may       ind pos(51) dim(19);      // choices 1 to 15, then 20 to 23
  unread    ind pos(71);              // there are notes for you
  others    ind pos(70);              // there are other companies to go to
end-ds;

dcl-ds result  likeds(result_t);
dcl-ds company likeds(settings_t);
dcl-ds companies likeds(company_t) dim(50);
dcl-s count  int(10);
dcl-s i      int(10);
dcl-s number int(10);
dcl-s place  int(10);
dcl-s unread int(10);

dcl-pr customers extpgm('KLCUSTR') end-pr;
dcl-pr accounts  extpgm('KLACCTR') end-pr;
dcl-pr entries   extpgm('KLJRNLR') end-pr;
dcl-pr balances  extpgm('KLTRBALR') end-pr;
dcl-pr items     extpgm('KLITEMR') end-pr;
dcl-pr orders    extpgm('KLORDRR') end-pr;
dcl-pr shipments extpgm('KLSHIPR') end-pr;
dcl-pr invoices  extpgm('KLINVR') end-pr;
dcl-pr workOrders extpgm('KLWORKR') end-pr;
dcl-pr whoOwes   extpgm('KLAGER') end-pr;
dcl-pr vendors   extpgm('KLVENDR') end-pr;
dcl-pr purchases extpgm('KLPURR') end-pr;
dcl-pr receipts  extpgm('KLRCPTR') end-pr;
dcl-pr bills     extpgm('KLBILLR') end-pr;
dcl-pr weOwe     extpgm('KLOWER') end-pr;
dcl-pr users     extpgm('KLUSERR') end-pr;
dcl-pr roles     extpgm('KLROLER') end-pr;
dcl-pr settings  extpgm('KLSETR') end-pr;
dcl-pr tokens    extpgm('KLTOKR') end-pr;
dcl-pr inbox     extpgm('KLINBR') end-pr;

// The very first person to open Keel is its administrator
result = user_first();
if result.ok;
  result = user_signOn();
endif;
if not result.ok;
  MMSG = result.message;
endif;

dow *on;
  // Looked up each time, as an administrator may change what you may do
  ind.may(1) = user_can('customers.see');
  ind.may(2) = user_can('accounts.see');
  ind.may(3) = user_can('entries.see');
  ind.may(5) = user_can('items.see');
  ind.may(6) = user_can('orders.see');
  ind.may(7) = user_can('shipments.see');
  ind.may(8) = user_can('invoices.see');
  ind.may(9) = user_can('work.see');
  ind.may(11) = user_can('vendors.see');
  ind.may(12) = user_can('pos.see');
  ind.may(13) = user_can('receipts.see');
  ind.may(14) = user_can('bills.see');
  ind.may(4) = ind.may(2) and user_can('money.books');
  ind.may(10) = ind.may(8) and user_can('money.credit');
  ind.may(15) = ind.may(14) and user_can('money.cost');
  ind.may(16) = user_can('admin');
  ind.may(17) = ind.may(16);
  ind.may(18) = user_can('settings.see');
  ind.may(19) = ind.may(16);
  unread = note_unread();
  ind.unread = (unread > 0);
  MNOTES = 'Notes for you';
  if unread > 0;
    MNOTES = %trimr(MNOTES) + ' (' + %char(unread) + ' new)';
  endif;
  MUSER = user_current();
  evalr MUSER = %trimr(MUSER);
  MCOMP = '';
  if user_can('') and MMSG = '';
    result = set_get(company);
    if result.ok;
      MCOMP = company.name;
    endif;
  endif;
  // With others to go to, always say which this is
  user_companies(companies: count);
  ind.others = (count > 1);
  for i = 1 to count;
    if ind.others and companies(i).library = %trimr(pgm.library);
      MCOMP = companies(i).name;
    endif;
  endfor;
  if user_can('') and MMSG = '' and %lookup(*on: ind.may) = 0;
    MMSG = 'You have no roles yet. Ask a Keel administrator.';
    ind.badChoice = *on;
  endif;
  exfmt MENU;
  if ind.exit;
    leave;
  elseif ind.cancel or ind.change;
    tell('COMPANY');
    leave;
  endif;

  MMSG = '';
  ind.badChoice = *off;
  if %trim(CHOICE) = '';
    iter;
  endif;

  number = 0;
  if %check('0123456789': %trim(CHOICE)) = 0;
    number = %int(%trim(CHOICE));
  endif;
  place = 0;
  if number >= 1 and number <= 15;
    place = number;
  elseif number >= 20 and number <= 23;
    place = number - 4;
  endif;
  result = user_may('');
  if not result.ok;
    MMSG = result.message;
    ind.badChoice = *on;
    iter;
  elseif number = 24;
    CHOICE = '';
    inbox();
    iter;
  elseif place = 0 or not ind.may(place);
    MMSG = 'Choose a number from the list.';
    ind.badChoice = *on;
    iter;
  endif;

  CHOICE = '';
  select;
    when number = 1;
      customers();
    when number = 2;
      accounts();
    when number = 3;
      entries();
    when number = 4;
      balances();
    when number = 5;
      items();
    when number = 6;
      orders();
    when number = 7;
      shipments();
    when number = 8;
      invoices();
    when number = 9;
      workOrders();
    when number = 10;
      whoOwes();
    when number = 11;
      vendors();
    when number = 12;
      purchases();
    when number = 13;
      receipts();
    when number = 14;
      bills();
    when number = 15;
      weOwe();
    when number = 20;
      users();
    when number = 21;
      roles();
    when number = 22;
      settings();
    other;
      tokens();
  endsl;
enddo;

*inlr = *on;
return;

// ---------------------------------------------------------------
// Tell KLCOMPR, which opened this, to ask for the company again
// ---------------------------------------------------------------
dcl-proc tell;
  dcl-pi *n;
    what varchar(10) const;
  end-pi;
  dcl-s command varchar(100);

  command = 'ADDENVVAR ENVVAR(KEEL_NEXT) VALUE(' + what + ') REPLACE(*YES)';
  qcmdexc(command: %len(command));
end-proc;
