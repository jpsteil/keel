**free
// Keel: the notes someone was told about, on a 5250 screen.  The rules and
// the data are in service program KLNOTES.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLINBD workstn extdesc('KLINBD') extfile(*extdesc)
      sfile(IBSFL: rrn) indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLNOTE_H

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  toggle    ind pos(7);
  allSeen   ind pos(10);
  cancel    ind pos(12);
  sflDsp    ind pos(31);
  sflClr    ind pos(32);
  sflEnd    ind pos(33);
  badOption ind pos(40);
  isError   ind pos(61);
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds one    likeds(inbox_t);
dcl-ds result likeds(result_t);

dcl-s rrn      int(10);
dcl-s rowCount int(10);
dcl-s all      ind inz(*off);
dcl-s message  varchar(76);
dcl-s failed   ind;

result = user_signOn();
if not result.ok;
  message = result.message;
endif;
loadList();

dow not ind.exit;
  FMSG = message;
  ind.isError = failed;
  write FOOT;
  exfmt IBCTL;
  message = '';
  failed = *off;

  if ind.exit or ind.cancel;
    leave;
  endif;
  if CSRRRN > 0 and CSRRRN <= rowCount;
    TOPREC = CSRRRN;
  endif;

  if ind.toggle;
    all = not all;
    TOPREC = 1;
    loadList();
  elseif ind.allSeen;
    result = note_seen(0);
    message = 'All of them are marked as seen.';
    if not result.ok;
      message = result.message;
      failed = *on;
    endif;
    loadList();
  elseif optionsAreValid();
    openThem();
    loadList();
  endif;
enddo;

*inlr = *on;
return;

// ---------------------------------------------------------------
dcl-proc loadList;
  ind.sflDsp = *off;
  ind.sflEnd = *off;
  ind.sflClr = *on;
  write IBCTL;
  ind.sflClr = *off;
  ind.badOption = *off;
  rowCount = 0;

  result = note_inboxOpen(all);
  if not result.ok;
    if message = '';
      message = result.message;
    endif;
    failed = *on;
    return;
  endif;
  dow rowCount < MAX_ROWS and note_inboxNext(one);
    rowCount += 1;
    rrn = rowCount;
    SID = one.id;
    SREC = one.recid;
    SKIND = one.kind;
    SERR = '';
    SOPT = '';
    SNEW = '';
    if one.seen = 'N';
      SNEW = 'new';
    endif;
    SWROTE = %char(%date(one.wrote): *iso) + ' '
           + %subst(%char(%time(one.wrote): *iso): 1: 2) + ':'
           + %subst(%char(%time(one.wrote): *iso): 4: 2);
    SNAME = one.name;
    STITLE = one.title;
    write IBSFL;
  enddo;
  note_inboxClose();

  ind.sflDsp = (rowCount > 0);
  ind.sflEnd = *on;
  if rowCount = 0 and message = '' and all;
    message = 'Nobody has told you about a note yet.';
  elseif rowCount = 0 and message = '';
    message = 'There is nothing new. Press F7 to see older ones.';
  endif;
  if TOPREC > rowCount;
    TOPREC = rowCount;
  endif;
  if TOPREC < 1;
    TOPREC = 1;
  endif;
end-proc;

// ---------------------------------------------------------------
dcl-proc optionsAreValid;
  dcl-pi *n ind end-pi;
  dcl-s firstBad int(10) inz(0);

  for rrn = 1 to rowCount;
    chain rrn IBSFL;
    ind.badOption = (%check(' 5': SOPT) > 0);
    if ind.badOption and firstBad = 0;
      firstBad = rrn;
    endif;
    if ind.badOption or SERR = 'Y';
      SERR = '';
      if ind.badOption;
        SERR = 'Y';
      endif;
      update IBSFL;
    endif;
  endfor;
  ind.badOption = *off;

  if firstBad > 0;
    TOPREC = firstBad;
    message = 'Use option 5.';
    failed = *on;
  endif;
  return (firstBad = 0);
end-proc;

// ---------------------------------------------------------------
dcl-proc openThem;
  for rrn = 1 to rowCount;
    chain rrn IBSFL;
    if SOPT <> '5';
      iter;
    endif;
    showNotes(%trim(SKIND): SREC: ind.exit);
    result = note_seen(SID);
    if ind.exit;
      return;
    endif;
  endfor;
end-proc;
