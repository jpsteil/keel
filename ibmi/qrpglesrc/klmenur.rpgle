**free
// Keel: main menu of one company.  KLCOMPR calls it, after it has signed
// the user on there
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLMENUD workstn extdesc('KLMENUD') extfile(*extdesc)
      indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLSET_H
/copy QRPGLESRC,KLNOTE_H

dcl-pi *n;
  another ind;                        // they want the list of companies
end-pi;

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  change    ind pos(9);
  cancel    ind pos(12);
  badChoice ind pos(40);
  may       ind pos(51) dim(20);      // in the order of numbers, below
  unread    ind pos(71);              // there are notes for you
  others    ind pos(78);              // there is a list of companies
  heading   ind pos(72) dim(6);       // a system with something in it
end-ds;

dcl-ds result  likeds(result_t);
dcl-ds company likeds(settings_t);
dcl-ds companies likeds(company_t) dim(50);
dcl-s count  int(10);
dcl-s i      int(10);
dcl-s number int(10);
dcl-s place  int(10);
dcl-s system int(10);
dcl-s numbers int(10) dim(20);        // the first digit is the system
dcl-s unread int(10);

dcl-pr customers extpgm('KLCUSTR') end-pr;
dcl-pr accounts  extpgm('KLACCTR') end-pr;
dcl-pr entries   extpgm('KLJRNLR') end-pr;
dcl-pr balances  extpgm('KLTRBALR') end-pr;
dcl-pr items     extpgm('KLITEMR') end-pr;
dcl-pr units     extpgm('KLUNITR') end-pr;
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

numbers = %list(11: 12:                             // Sales
                21: 22:                             // Purchasing
                31: 32: 33:                         // Inventory
                41:                                 // Manufacturing
                51: 52: 53: 54: 55: 56: 57:         // Accounting
                61: 62: 63: 64:                     // Settings
                34);                                // Inventory again

another = *off;

dow *on;
  // Looked up each time, as an administrator may change what you may do
  ind.may(1) = user_can('orders.see');
  ind.may(2) = user_can('customers.see');
  ind.may(3) = user_can('pos.see');
  ind.may(4) = user_can('vendors.see');
  ind.may(5) = user_can('items.see');
  ind.may(6) = user_can('shipments.see');
  ind.may(7) = user_can('receipts.see');
  ind.may(8) = user_can('work.see');
  ind.may(9) = user_can('invoices.see');
  ind.may(10) = user_can('bills.see');
  ind.may(11) = user_can('entries.see');
  ind.may(12) = user_can('accounts.see');
  ind.may(13) = ind.may(9) and user_can('money.credit');
  ind.may(14) = ind.may(10) and user_can('money.cost');
  ind.may(15) = ind.may(12) and user_can('money.books');
  ind.may(16) = user_can('settings.see');
  ind.may(17) = user_can('admin');
  ind.may(18) = ind.may(17);
  ind.may(19) = ind.may(17);
  ind.may(20) = ind.may(5);
  // A system with nothing in it for you has no heading
  ind.heading = *off;
  for i = 1 to %elem(numbers);
    if ind.may(i);
      system = %div(numbers(i): 10);
      ind.heading(system) = *on;
    endif;
  endfor;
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
  ind.others = (count > 0);
  if ind.others and MCOMP = '';
    MCOMP = user_library();
  endif;
  if user_can('') and MMSG = '' and %lookup(*on: ind.may) = 0;
    MMSG = 'You have no roles yet. Ask a Keel administrator.';
    ind.badChoice = *on;
  endif;
  exfmt MENU;
  if ind.exit;
    leave;
  elseif ind.change;
    another = *on;
    leave;
  elseif ind.cancel;
    another = (count > 1);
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
  place = %lookup(number: numbers);
  result = user_may('');
  if not result.ok;
    MMSG = result.message;
    ind.badChoice = *on;
    iter;
  elseif number = 90;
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
    when number = 11;
      orders();
    when number = 12;
      customers();
    when number = 21;
      purchases();
    when number = 22;
      vendors();
    when number = 31;
      items();
    when number = 32;
      shipments();
    when number = 33;
      receipts();
    when number = 34;
      units();
    when number = 41;
      workOrders();
    when number = 51;
      invoices();
    when number = 52;
      bills();
    when number = 53;
      entries();
    when number = 54;
      accounts();
    when number = 55;
      whoOwes();
    when number = 56;
      weOwe();
    when number = 57;
      balances();
    when number = 61;
      settings();
    when number = 62;
      users();
    when number = 63;
      roles();
    other;
      tokens();
  endsl;
enddo;

*inlr = *on;
return;
