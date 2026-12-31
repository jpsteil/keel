**free
// Keel: choose a company, then open its menu.  Start: command KEEL.
// Someone with only one company goes straight to it.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLCOMPD workstn extdesc('KLCOMPD') extfile(*extdesc)
      sfile(COSFL: rrn) indds(ind) usropn;

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H

dcl-pr qcmdexc extpgm('QSYS/QCMDEXC');
  command char(100) const;
  length  packed(15: 5) const;
end-pr;

dcl-pr getenv pointer extproc('getenv');
  name pointer value options(*string);
end-pr;

dcl-ds pgm psds qualified;
  library char(10) pos(81);
end-ds;

dcl-ds ind len(99) qualified;
  exit   ind pos(3);
  cancel ind pos(12);
  sflDsp ind pos(31);
  sflClr ind pos(32);
  sflEnd ind pos(33);
end-ds;

dcl-ds result    likeds(result_t);
dcl-ds companies likeds(company_t) dim(50);
dcl-s count  int(10);
dcl-s rrn    int(10);
dcl-s chosen int(10);

// The very first person to open Keel is its administrator
result = user_first();
if result.ok;
  result = user_signOn();
endif;
if result.ok;
  result = user_companies(companies: count);
endif;

// The menu itself says what is wrong, if anything is
if not result.ok or count = 0;
  openMenu(%trimr(pgm.library));
elseif count = 1;
  openMenu(companies(1).library);
else;
  choose();
endif;

*inlr = *on;
return;

// ---------------------------------------------------------------
dcl-proc choose;
  open KLCOMPD;
  CMSG = '';
  dow *on;
    loadList();
    exfmt COCTL;
    CMSG = '';
    if ind.exit or ind.cancel;
      leave;
    endif;

    chosen = 0;
    for rrn = 1 to count;
      chain rrn COSFL;
      if COPT = '1' and chosen = 0;
        chosen = rrn;
      elseif COPT <> '';
        chosen = -1;
      endif;
    endfor;
    if chosen <= 0;
      CMSG = 'Type 1 next to one of them.';
      iter;
    endif;
    openMenu(companies(chosen).library);
    // The menu says so when they want another company. Else they are done
    if CMSG = '' and not wantsAnother();
      leave;
    endif;

    // An administrator may have changed what they may go into
    result = user_companies(companies: count);
    if not result.ok or count = 0;
      leave;
    endif;
  enddo;
  close KLCOMPD;
end-proc;

// ---------------------------------------------------------------
dcl-proc loadList;
  ind.sflDsp = *off;
  ind.sflEnd = *off;
  ind.sflClr = *on;
  write COCTL;
  ind.sflClr = *off;
  for rrn = 1 to count;
    COPT = '';
    CNAME = companies(rrn).name;
    write COSFL;
  endfor;
  ind.sflDsp = *on;
  ind.sflEnd = *on;
  write COFOOT;
end-proc;

// ---------------------------------------------------------------
// Its KEELMENU command puts its library in the library list in place of
// this one, so that only that company's programs and tables are used
// ---------------------------------------------------------------
dcl-proc openMenu;
  dcl-pi *n;
    library varchar(10) const;
  end-pi;
  dcl-s command varchar(100);

  monitor;
    command = 'ADDENVVAR ENVVAR(KEEL_NEXT) VALUE(EXIT) REPLACE(*YES)';
    qcmdexc(command: %len(command));
    command = library + '/KEELMENU';
    qcmdexc(command: %len(command));
  on-error;
    CMSG = 'That company couldn''t be opened. See the job log.';
  endmon;
end-proc;

// ---------------------------------------------------------------
dcl-proc wantsAnother;
  dcl-pi *n ind end-pi;
  dcl-s value pointer;

  value = getenv('KEEL_NEXT');
  return (value <> *null and %str(value) = 'COMPANY');
end-proc;
