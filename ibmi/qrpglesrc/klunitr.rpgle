**free
// Keel: units of measure on a 5250 screen.  Only the screens are here: the
// rules and the data are in service program KLUNITS.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLUNITD workstn extdesc('KLUNITD') extfile(*extdesc)
      sfile(UNSFL: rrn) indds(ind);

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLARCH_H
/copy QRPGLESRC,KLNOTE_H
/copy QRPGLESRC,KLUNIT_H

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  add       ind pos(6);
  archives  ind pos(9);
  cancel    ind pos(12);
  sflDsp    ind pos(31);
  sflClr    ind pos(32);
  sflEnd    ind pos(33);
  badOption ind pos(40);
  readOnly  ind pos(50);
  showId    ind pos(51);
  isError   ind pos(61);
  bad       ind pos(70) dim(5);
end-ds;

dcl-c MAX_ROWS 9999;

dcl-ds unit   likeds(unit_t);
dcl-ds result likeds(result_t);

dcl-s rrn        int(10);
dcl-s rowCount   int(10);
dcl-s lastSearch like(CSEARCH);
dcl-s message    varchar(76);
dcl-s archived ind inz(*off);
dcl-s failed     ind;

result = user_signOn();
if not result.ok;
  message = result.message;
endif;
loadList();

dow not ind.exit;
  FMSG = message;
  ind.isError = failed;
  write FOOT;
  exfmt UNCTL;
  message = '';
  failed = *off;

  if ind.exit or ind.cancel;
    leave;
  endif;

  // Stay on the page being looked at
  if CSRRRN > 0 and CSRRRN <= rowCount;
    TOPREC = CSRRRN;
  endif;

  if ind.archives;
    archived = not archived;
    TOPREC = 1;
    loadList();
  elseif ind.add;
    showUnit('A': 0);
    if not ind.exit;
      loadList();
    endif;
  elseif CSEARCH <> lastSearch;
    TOPREC = 1;
    loadList();
  elseif optionsAreValid();
    processOptions();
  endif;
enddo;

*inlr = *on;
return;

// ---------------------------------------------------------------
dcl-proc loadList;
  ind.sflDsp = *off;
  ind.sflEnd = *off;
  ind.sflClr = *on;
  write UNCTL;
  ind.sflClr = *off;
  ind.badOption = *off;

  rowCount = 0;
  lastSearch = CSEARCH;

  archivedNote();
  result = unit_listOpen(%trim(CSEARCH): ' ': archived);
  if not result.ok;
    if message = '';
      message = result.message;
    endif;
    failed = *on;
    return;
  endif;

  dow rowCount < MAX_ROWS and unit_listNext(unit);
    rowCount += 1;
    rrn = rowCount;
    SID = unit.id;
    SERR = '';
    SOPT = '';
    SCODE = unit.code;
    SNAME = unit.name;
    SKIND = kindText(unit.kind);
    SSIZE = sizeText();
    write UNSFL;
  enddo;
  unit_listClose();

  ind.sflDsp = (rowCount > 0);
  ind.sflEnd = *on;
  if TOPREC > rowCount;
    TOPREC = rowCount;
  endif;
  if TOPREC < 1;
    TOPREC = 1;
  endif;

  if rowCount = 0 and message = '';
    message = 'No units found.';
  endif;
end-proc;

dcl-proc kindText;
  dcl-pi *n varchar(8);
    kind char(1) const;
  end-pi;

  select;
    when kind = 'C';
      return 'Count';
    when kind = 'W';
      return 'Weight';
    when kind = 'L';
      return 'Length';
    when kind = 'A';
      return 'Area';
    when kind = 'V';
      return 'Volume';
    when kind = 'T';
      return 'Time';
    other;
      return 'Pack';
  endsl;
end-proc;

// Such as 1000 grams
dcl-proc sizeText;
  dcl-pi *n varchar(20) end-pi;
  dcl-s text varchar(30);

  if unit.kind = 'P';
    return 'Set per item';
  endif;
  text = %trimr(%trimr(%char(unit.factor): '0'): '.');
  if %subst(text + ' ': 1: 1) = '.';
    text = '0' + text;
  endif;
  select;
    when unit.kind = 'W';
      text += ' g';
    when unit.kind = 'L';
      text += ' mm';
    when unit.kind = 'A';
      text += ' cm2';
    when unit.kind = 'V';
      text += ' ml';
    when unit.kind = 'T';
      text += ' min';
  endsl;
  return text;
end-proc;

// ---------------------------------------------------------------
// Mark options that are not listed.  Nothing runs if any is wrong
// ---------------------------------------------------------------
dcl-proc optionsAreValid;
  dcl-pi *n ind end-pi;
  dcl-s firstBad int(10) inz(0);

  for rrn = 1 to rowCount;
    chain rrn UNSFL;
    ind.badOption = (%check(' 235': SOPT) > 0);
    if ind.badOption and firstBad = 0;
      firstBad = rrn;
    endif;
    if ind.badOption or SERR = 'Y';
      if ind.badOption;
        SERR = 'Y';
      else;
        SERR = '';
      endif;
      update UNSFL;
    endif;
  endfor;
  ind.badOption = *off;

  if firstBad > 0;
    TOPREC = firstBad;
    message = 'Use one of the options listed.';
    failed = *on;
  endif;
  return (firstBad = 0);
end-proc;

// ---------------------------------------------------------------
// Do each option typed.  F12 or a problem stops the ones after it
// ---------------------------------------------------------------
dcl-proc processOptions;
  dcl-s didOne ind inz(*off);

  for rrn = 1 to rowCount;
    chain rrn UNSFL;
    if SOPT = '';
      iter;
    endif;
    didOne = *on;
    TOPREC = rrn;
    if SOPT = '3';
      archiveOne('units': SID);
    elseif SOPT = '2';
      showUnit('C': SID);
    else;
      showUnit('V': SID);
    endif;
    if ind.exit;
      return;
    endif;
    if ind.cancel or failed;
      leave;
    endif;
  endfor;

  if didOne;
    loadList();
  endif;
end-proc;

// ---------------------------------------------------------------
// The panel.  Mode: A=add, C=change, V=display
// ---------------------------------------------------------------
dcl-proc showUnit;
  dcl-pi *n;
    mode char(1) const;
    id   int(10) const;
  end-pi;

  if mode <> 'V';
    result = user_may('units.change');
    if mode = 'A';
      result = user_may('units.add');
    endif;
    if not result.ok;
      message = result.message;
      failed = *on;
      return;
    endif;
  endif;

  clear unit;
  unit.active = 'Y';
  if mode <> 'A';
    result = unit_get(id: unit);
    if not result.ok;
      message = result.message;
      failed = *on;
      return;
    endif;
  endif;

  PCODE   = unit.code;
  PNAME   = unit.name;
  PKIND   = unit.kind;
  PFACT   = unit.factor;
  PACTIVE = unit.active;
  PCHG = %char(%date(unit.changed): *iso) + ' '
       + %char(%time(unit.changed): *hms) + ' by ' + unit.changedby;
  PMSG = '';
  ind.isError  = *off;
  ind.bad = *off;
  ind.showId   = (mode <> 'A');
  ind.readOnly = (mode = 'V');

  PKEYS = 'Enter=Save   F3=Exit   F12=Cancel';
  select;
    when mode = 'A';
      PTITLE = 'Keel - Add a unit';
    when mode = 'C';
      PTITLE = 'Keel - Change a unit';
    other;
      PTITLE = 'Keel - Display unit';
      PKEYS = 'Enter=Continue   F3=Exit   F12=Cancel';
  endsl;

  dow *on;
    exfmt UNPNL;
    if ind.exit;
      return;
    endif;
    if ind.cancel;
      if mode <> 'V';
        message = 'Nothing was saved.';
      endif;
      return;
    endif;
    if mode = 'V';
      return;
    endif;

    unit.code   = PCODE;
    unit.name   = PNAME;
    unit.kind   = PKIND;
    unit.factor = PFACT;
    unit.active = PACTIVE;

    result = unit_save(unit);
    if result.ok;
      leave;
    endif;

    PMSG = result.message;
    ind.isError   = *on;
    ind.bad(1) = (result.field = 'code');
    ind.bad(2) = (result.field = 'name');
    ind.bad(3) = (result.field = 'kind');
    ind.bad(4) = (result.field = 'factor');
    ind.bad(5) = (result.field = 'active');
  enddo;

  message = 'Unit ' + unit.code + ' was changed.';
  if mode = 'A';
    message = 'Unit ' + unit.code + ' was added.';
  endif;
end-proc;

/copy QRPGLESRC,KLARCH_C
