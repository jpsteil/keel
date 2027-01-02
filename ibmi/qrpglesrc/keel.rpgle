**free
// Keel: the way in.  CALL anylib/KEEL works as it is, and so does command
// KEEL with the library in the library list.  The programs find each other
// by the library list, so this adds their library while they run.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio);

// Where the programs are
dcl-ds pgm psds qualified;
  library char(10) pos(81);
end-ds;

dcl-pr qcmdexc extpgm('QSYS/QCMDEXC');
  command char(100) const;
  length  packed(15: 5) const;
end-pr;

dcl-pr companies extpgm('KLCOMPR') end-pr;

run();
*inlr = *on;
return;

// ---------------------------------------------------------------
dcl-proc run;
  dcl-s added ind inz(*on);

  monitor;
    qcmdexc('ADDLIBLE LIB(' + %trimr(pgm.library) + ') POSITION(*LAST)': 100);
  on-error;
    added = *off;                 // it was there already
  endmon;
  companies();
on-exit;
  if added;
    monitor;
      qcmdexc('RMVLIBLE LIB(' + %trimr(pgm.library) + ')': 100);
    on-error;
    endmon;
  endif;
end-proc;
