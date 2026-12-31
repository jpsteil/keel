**free
// Keel: trial balance on a 5250 screen.  The balances come from service
// program KLACCTS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL/KEEL');

dcl-f KLTRBALD workstn extdesc('KEEL/KLTRBALD') extfile(*extdesc)
      sfile(TBSFL: rrn) indds(ind);

/copy KEEL/QRPGLESRC,KLCOMM_H
/copy KEEL/QRPGLESRC,KLUSER_H
/copy KEEL/QRPGLESRC,KLACCT_H

dcl-ds ind len(99) qualified;
  exit    ind pos(3);
  cancel  ind pos(12);
  sflDsp  ind pos(31);
  sflClr  ind pos(32);
  sflEnd  ind pos(33);
  isError ind pos(61);
  badDate ind pos(70);
end-ds;

dcl-ds result likeds(result_t);
dcl-s rrn int(10);

CDATE = %char(%date(): *iso);
result = user_signOn();
loadList();

dow *on;
  write FOOT;
  exfmt TBCTL;
  if ind.exit or ind.cancel;
    leave;
  endif;
  loadList();
enddo;

*inlr = *on;
return;

// ---------------------------------------------------------------
dcl-proc loadList;
  dcl-ds one likeds(balance_t);
  dcl-s debits  packed(13: 2) inz(0);
  dcl-s credits packed(13: 2) inz(0);

  ind.sflDsp = *off;
  ind.sflEnd = *off;
  ind.sflClr = *on;
  write TBCTL;
  ind.sflClr = *off;
  ind.isError = *off;
  ind.badDate = *off;
  FMSG = '';
  FDEBITS = 0;
  FCREDITS = 0;
  rrn = 0;

  test(de) *iso CDATE;
  if %error;
    FMSG = 'Type a date as YYYY-MM-DD.';
    ind.isError = *on;
    ind.badDate = *on;
    return;
  endif;

  result = acct_balOpen(%date(CDATE: *iso));
  if not result.ok;
    FMSG = result.message;
    ind.isError = *on;
    return;
  endif;

  dow acct_balNext(one);
    rrn += 1;
    SACCT = one.acctno;
    SNAME = one.name;
    SDEBIT = 0;
    SCREDIT = 0;
    if one.balance > 0;
      SDEBIT = one.balance;
    else;
      SCREDIT = -one.balance;
    endif;
    debits += SDEBIT;
    credits += SCREDIT;
    write TBSFL;
  enddo;
  acct_balClose();

  FDEBITS = debits;
  FCREDITS = credits;
  ind.sflDsp = (rrn > 0);
  ind.sflEnd = *on;
  if debits <> credits;
    FMSG = 'The totals differ. They should always match.';
    ind.isError = *on;
  elseif rrn = 0;
    FMSG = 'Nothing was posted up to this date.';
  endif;
end-proc;
