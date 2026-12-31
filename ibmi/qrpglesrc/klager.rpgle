**free
// Keel: who owes what, by how late it is, on a 5250 screen.  The amounts
// come from service program KLINVS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL/KEEL');

dcl-f KLAGED workstn extdesc('KEEL/KLAGED') extfile(*extdesc)
      sfile(AGSFL: rrn) indds(ind);

/copy KEEL/QRPGLESRC,KLCOMM_H
/copy KEEL/QRPGLESRC,KLUSER_H
/copy KEEL/QRPGLESRC,KLINV_H

dcl-ds ind len(99) qualified;
  exit    ind pos(3);
  cancel  ind pos(12);
  sflDsp  ind pos(31);
  sflClr  ind pos(32);
  sflEnd  ind pos(33);
  isError ind pos(61);
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds result likeds(result_t);
dcl-s rrn int(10);

result = user_signOn();
dou ind.exit or ind.cancel;
  loadList();
  write FOOT;
  exfmt AGCTL;
enddo;

*inlr = *on;
return;

// ---------------------------------------------------------------
dcl-proc loadList;
  dcl-ds one likeds(aged_t);
  dcl-s total packed(15: 2) inz(0);

  ind.sflDsp = *off;
  ind.sflEnd = *off;
  ind.sflClr = *on;
  write AGCTL;
  ind.sflClr = *off;
  ind.isError = *off;
  FMSG = '';
  FTOTAL = 0;
  rrn = 0;

  result = inv_agedOpen();
  if not result.ok;
    FMSG = result.message;
    ind.isError = *on;
    return;
  endif;

  dow rrn < MAX_ROWS and inv_agedNext(one);
    rrn += 1;
    SNAME = one.custname;
    eval(h) SNOTDUE = one.notdue;
    eval(h) STO30 = one.to30;
    eval(h) STO60 = one.to60;
    eval(h) SOVER60 = one.over60;
    eval(h) STOTAL = one.total;
    total += one.total;
    write AGSFL;
  enddo;
  inv_agedClose();

  FTOTAL = total;
  ind.sflDsp = (rrn > 0);
  ind.sflEnd = *on;
  if rrn = 0;
    FMSG = 'Nobody owes anything.';
  endif;
end-proc;
