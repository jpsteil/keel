**free
// Keel: everyone's tokens for programs and AI tools, on a 5250 screen, to
// see who has one and take it back.  They are made on the web page.  The
// rules and the data are in service program KLUSERS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLTOKD workstn extdesc('KLTOKD') extfile(*extdesc)
      sfile(TKSFL: rrn) indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  takeBack  ind pos(10);
  cancel    ind pos(12);
  sflDsp    ind pos(31);
  sflClr    ind pos(32);
  sflEnd    ind pos(33);
  marked    ind pos(34);
  badOption ind pos(40);
  isError   ind pos(61);
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds token  likeds(token_t);
dcl-ds result likeds(result_t);

dcl-s rrn      int(10);
dcl-s rowCount int(10);
dcl-s chosen   int(10);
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
  exfmt TKCTL;
  message = '';
  failed = *off;

  if ind.exit or ind.cancel;
    leave;
  endif;
  if CSRRRN > 0 and CSRRRN <= rowCount;
    TOPREC = CSRRRN;
  endif;

  if not optionsAreValid();
    ind.marked = *off;
  elseif chosen = 0;
    if ind.takeBack;
      message = 'Type 4 next to a token first.';
      failed = *on;
    endif;
    ind.marked = *off;
    if not failed;
      loadList();
    endif;
  elseif ind.takeBack and ind.marked;
    takeThemBack();
    loadList();
  else;
    // It can't be undone, so it is asked twice
    ind.marked = *on;
    message = 'Press F10 to take back those marked 4. '
            + 'They stop working at once.';
  endif;
enddo;

*inlr = *on;
return;

// ---------------------------------------------------------------
dcl-proc loadList;
  ind.sflDsp = *off;
  ind.sflEnd = *off;
  ind.sflClr = *on;
  write TKCTL;
  ind.sflClr = *off;
  ind.badOption = *off;
  ind.marked = *off;
  rowCount = 0;

  result = token_listOpen();
  if not result.ok;
    if message = '';
      message = result.message;
    endif;
    failed = *on;
    return;
  endif;
  dow rowCount < MAX_ROWS and token_listNext(token);
    rowCount += 1;
    rrn = rowCount;
    SID = token.id;
    SERR = '';
    SOPT = '';
    SUSER = token.username;
    SNAME = token.name;
    SCOMP = token.company;
    SUNTIL = %char(token.expires: *iso);
    write TKSFL;
  enddo;
  token_listClose();

  ind.sflDsp = (rowCount > 0);
  ind.sflEnd = *on;
  if rowCount = 0 and message = '';
    message = 'Nobody has a token.';
  endif;
  if TOPREC > rowCount;
    TOPREC = rowCount;
  endif;
  if TOPREC < 1;
    TOPREC = 1;
  endif;
end-proc;

// ---------------------------------------------------------------
// Mark options that are not 4, and count those that are
// ---------------------------------------------------------------
dcl-proc optionsAreValid;
  dcl-pi *n ind end-pi;
  dcl-s firstBad int(10) inz(0);

  chosen = 0;
  for rrn = 1 to rowCount;
    chain rrn TKSFL;
    ind.badOption = (%check(' 4': SOPT) > 0);
    if SOPT = '4';
      chosen += 1;
    endif;
    if ind.badOption and firstBad = 0;
      firstBad = rrn;
    endif;
    if ind.badOption or SERR = 'Y';
      SERR = '';
      if ind.badOption;
        SERR = 'Y';
      endif;
      update TKSFL;
    endif;
  endfor;
  ind.badOption = *off;

  if firstBad > 0;
    TOPREC = firstBad;
    message = 'Use option 4.';
    failed = *on;
  endif;
  return (firstBad = 0);
end-proc;

// ---------------------------------------------------------------
dcl-proc takeThemBack;
  dcl-s done int(10) inz(0);

  for rrn = 1 to rowCount;
    chain rrn TKSFL;
    if SOPT = '4';
      result = token_end(SID);
      if not result.ok;
        message = result.message;
        failed = *on;
        return;
      endif;
      done += 1;
    endif;
  endfor;
  if done = 1;
    message = 'The token was taken back. It no longer works.';
  else;
    message = %char(done) + ' tokens were taken back. They no longer work.';
  endif;
end-proc;
