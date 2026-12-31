**free
// Keel: main menu.  Start: command KEEL
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLMENUD workstn extdesc('KLMENUD') extfile(*extdesc)
      indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  cancel    ind pos(12);
  badChoice ind pos(40);
  mayLook   ind pos(51);
  isAdmin   ind pos(52);
end-ds;

dcl-ds result likeds(result_t);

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

result = user_signOn();
if not result.ok;
  MMSG = result.message;
endif;

dow *on;
  // Looked up each time, as an administrator may change what you may do
  result = user_may('A');
  ind.isAdmin = result.ok;
  result = user_may('V');
  ind.mayLook = result.ok;
  MUSER = user_current();
  evalr MUSER = %trimr(MUSER);
  exfmt MENU;
  if ind.exit or ind.cancel;
    leave;
  endif;

  MMSG = '';
  ind.badChoice = *off;

  select;
    when %trim(CHOICE) = '';
      // Nothing chosen
    when not ind.mayLook;
      MMSG = result.message;
      ind.badChoice = *on;
    when %trim(CHOICE) = '20' and ind.isAdmin;
      CHOICE = '';
      users();
    when %trim(CHOICE) = '1';
      CHOICE = '';
      customers();
    when %trim(CHOICE) = '2';
      CHOICE = '';
      accounts();
    when %trim(CHOICE) = '3';
      CHOICE = '';
      entries();
    when %trim(CHOICE) = '4';
      CHOICE = '';
      balances();
    when %trim(CHOICE) = '5';
      CHOICE = '';
      items();
    when %trim(CHOICE) = '6';
      CHOICE = '';
      orders();
    when %trim(CHOICE) = '7';
      CHOICE = '';
      shipments();
    when %trim(CHOICE) = '8';
      CHOICE = '';
      invoices();
    when %trim(CHOICE) = '9';
      CHOICE = '';
      workOrders();
    when %trim(CHOICE) = '10';
      CHOICE = '';
      whoOwes();
    when %trim(CHOICE) = '11';
      CHOICE = '';
      vendors();
    when %trim(CHOICE) = '12';
      CHOICE = '';
      purchases();
    when %trim(CHOICE) = '13';
      CHOICE = '';
      receipts();
    when %trim(CHOICE) = '14';
      CHOICE = '';
      bills();
    when %trim(CHOICE) = '15';
      CHOICE = '';
      weOwe();
    other;
      MMSG = 'Choose a number from the list.';
      ind.badChoice = *on;
  endsl;
enddo;

*inlr = *on;
return;
