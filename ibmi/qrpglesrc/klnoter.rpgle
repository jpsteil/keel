**free
// Keel: the notes on one record, with what was changed on it, on a 5250
// screen.  Option 1 on every list opens this.  The rules and the data are
// in service program KLNOTES.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLNOTED workstn extdesc('KLNOTED') extfile(*extdesc)
      sfile(NTSFL: rrn) indds(ind) usropn;

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLNOTE_H

dcl-pi *n;
  kind  varchar(10) const;
  recid int(10) const;
  left  ind;
end-pi;

dcl-pr pick extpgm('KLPICKR');
  which  char(1) const;
  search varchar(40) const;
  id     int(10);
  code   varchar(20);
  about  varchar(10) const;
end-pr;

dcl-ds ind len(99) qualified;
  exit      ind pos(3);
  prompt    ind pos(4);
  newNote   ind pos(6);
  changes   ind pos(9);
  cancel    ind pos(12);
  sflDsp    ind pos(31);
  sflClr    ind pos(32);
  sflEnd    ind pos(33);
  badOption ind pos(40);
  noOption  ind pos(41);
  heading   ind pos(42);
  change    ind pos(43);
  mayWrite  ind pos(50);
  isError   ind pos(61);
  cursor    ind pos(70) dim(4);       // the note, then who to tell
end-ds;

dcl-c MAX_ROWS 5000;
dcl-c WIDTH    72;

dcl-ds note   likeds(note_t);
dcl-ds result likeds(result_t);

dcl-s rrn         int(10);
dcl-s rowCount    int(10);
dcl-s withChanges ind inz(*on);
dcl-s title       varchar(80);
dcl-s message     varchar(76);
dcl-s failed      ind;

left = *off;
open KLNOTED;
result = note_title(kind: recid: title);
if not result.ok;
  message = result.message;
  failed = *on;
endif;
NTITLE = title;
ind.mayWrite = result.ok and user_can('notes.write');
loadList();

dow *on;
  FMSG = message;
  ind.isError = failed;
  write FOOT;
  exfmt NTCTL;
  message = '';
  failed = *off;

  if ind.exit;
    left = *on;
    leave;
  elseif ind.cancel;
    leave;
  endif;
  if CSRRRN > 0 and CSRRRN <= rowCount;
    TOPREC = CSRRRN;
  endif;

  if ind.changes;
    withChanges = not withChanges;
    TOPREC = 1;
    loadList();
  elseif ind.newNote;
    writeNote();
    if ind.exit;
      left = *on;
      leave;
    endif;
    TOPREC = 1;
    loadList();
  elseif optionsAreValid();
    removeThem();
    loadList();
  endif;
enddo;

close KLNOTED;
*inlr = *on;
return;

// ---------------------------------------------------------------
dcl-proc loadList;
  ind.sflDsp = *off;
  ind.sflEnd = *off;
  ind.sflClr = *on;
  write NTCTL;
  ind.sflClr = *off;
  ind.badOption = *off;
  rowCount = 0;

  result = note_listOpen(kind: recid: withChanges);
  if not result.ok;
    if message = '';
      message = result.message;
    endif;
    failed = *on;
    return;
  endif;
  dow rowCount < MAX_ROWS and note_listNext(note);
    if note.type = 'N';
      addLine(when() + note.name + told(): 'H');
      addText('  ': note.body: 'N');
    else;
      addText('': when() + note.name + ': ' + note.body: 'C');
    endif;
  enddo;
  note_listClose();

  ind.sflDsp = (rowCount > 0);
  ind.sflEnd = *on;
  if rowCount = 0 and message = '';
    message = 'There are no notes yet.';
  endif;
  if TOPREC > rowCount;
    TOPREC = rowCount;
  endif;
  if TOPREC < 1;
    TOPREC = 1;
  endif;
end-proc;

dcl-proc when;
  dcl-pi *n varchar(18) end-pi;

  return %char(%date(note.wrote): *iso) + ' '
       + %subst(%char(%time(note.wrote): *iso): 1: 2) + ':'
       + %subst(%char(%time(note.wrote): *iso): 4: 2) + '  ';
end-proc;

dcl-proc told;
  dcl-pi *n varchar(410) end-pi;

  if note.tells = '';
    return '';
  endif;
  return ', told ' + note.tells;
end-proc;

// ---------------------------------------------------------------
// One line of the list.  Type: H=a note's first, N=the rest, C=a change
// ---------------------------------------------------------------
dcl-proc addLine;
  dcl-pi *n;
    line varchar(500) const;
    type char(1) const;
  end-pi;

  rowCount += 1;
  rrn = rowCount;
  SID = note.id;
  SERR = '';
  SHEAD = '';
  if type = 'H';
    SHEAD = 'Y';
  endif;
  SOPT = '';
  STEXT = line;
  setLook(type);
  write NTSFL;
end-proc;

dcl-proc setLook;
  dcl-pi *n;
    type char(1) const;
  end-pi;

  ind.heading = (type = 'H');
  ind.change = (type = 'C');
  ind.noOption = (type <> 'H' or not ind.mayWrite);
end-proc;

// ---------------------------------------------------------------
// Text of any length, over as many lines as it takes
// ---------------------------------------------------------------
dcl-proc addText;
  dcl-pi *n;
    indent varchar(4) const;
    body   varchar(6100) const;
    type   char(1) const;
  end-pi;
  dcl-c NEWLINE x'25';
  dcl-s rest varchar(6100);
  dcl-s line varchar(6100);
  dcl-s i    int(10);
  dcl-s cut  int(10);

  rest = body;
  dow %len(rest) > 0;
    i = %scan(NEWLINE: rest);
    if i > 0;
      line = %subst(rest: 1: i - 1);
      if i = %len(rest);
        rest = '';
      else;
        rest = %subst(rest: i + 1);
      endif;
    else;
      line = rest;
      rest = '';
    endif;
    // Nothing that would upset the screen
    for i = 1 to %len(line);
      if %subst(line: i: 1) < ' ';
        %subst(line: i: 1) = ' ';
      endif;
    endfor;
    line = %trimr(line);
    dow %len(line) > WIDTH;
      cut = WIDTH + 1;
      dow cut > 1 and %subst(line: cut: 1) <> ' ';
        cut -= 1;
      enddo;
      if cut <= 1;
        cut = WIDTH;
      endif;
      addLine(indent + %subst(line: 1: cut): type);
      if cut >= %len(line);
        line = '';
      else;
        line = %triml(%subst(line: cut + 1));
      endif;
    enddo;
    addLine(indent + line: type);
  enddo;
end-proc;

// ---------------------------------------------------------------
dcl-proc optionsAreValid;
  dcl-pi *n ind end-pi;
  dcl-s firstBad int(10) inz(0);

  for rrn = 1 to rowCount;
    chain rrn NTSFL;
    if SHEAD <> 'Y';
      iter;
    endif;
    ind.badOption = (%check(' 4': SOPT) > 0);
    if ind.badOption and firstBad = 0;
      firstBad = rrn;
    endif;
    if ind.badOption or SERR = 'Y';
      SERR = '';
      if ind.badOption;
        SERR = 'Y';
      endif;
      setLook('H');
      update NTSFL;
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

dcl-proc removeThem;
  dcl-s done int(10) inz(0);

  for rrn = 1 to rowCount;
    chain rrn NTSFL;
    if SHEAD <> 'Y' or SOPT <> '4';
      iter;
    endif;
    result = note_remove(SID);
    if not result.ok;
      message = result.message;
      failed = *on;
      return;
    endif;
    done += 1;
  endfor;
  if done > 0;
    message = 'The note was removed.';
  endif;
end-proc;

// ---------------------------------------------------------------
dcl-proc writeNote;
  dcl-s body  varchar(6000);
  dcl-s names varchar(30) dim(20);
  dcl-s id    int(10);
  dcl-s at    int(10);
  dcl-s code  varchar(20);
  dcl-s i     int(10);

  WTITLE = title;
  WMSG = '';
  clear W1;
  clear W2;
  clear W3;
  clear W4;
  clear W5;
  clear W6;
  clear W7;
  clear W8;
  clear U1;
  clear U2;
  clear U3;
  ind.cursor = *off;
  ind.cursor(1) = *on;

  dow *on;
    exfmt NWPNL;
    if ind.exit;
      return;
    elseif ind.cancel;
      message = 'Nothing was saved.';
      return;
    endif;
    WMSG = '';
    ind.cursor = *off;
    names(1) = %trim(U1);
    names(2) = %trim(U2);
    names(3) = %trim(U3);

    if ind.prompt;
      // The one the cursor is on, or else the first blank one
      at = %scan(%subst(CFLD: 1: 2): 'U1U2U3');
      if at > 0;
        at = %div(at: 2) + 1;
      endif;
      if at = 0;
        at = %lookup('': names: 1: 3);
      endif;
      if at = 0;
        at = 3;
      endif;
      pick('U': names(at): id: code: kind);
      if id > 0;
        names(at) = nameOf(id);
        U1 = names(1);
        U2 = names(2);
        U3 = names(3);
      endif;
      ind.cursor(at + 1) = *on;
      iter;
    endif;

    body = '';
    addTo(body: W1);
    addTo(body: W2);
    addTo(body: W3);
    addTo(body: W4);
    addTo(body: W5);
    addTo(body: W6);
    addTo(body: W7);
    addTo(body: W8);
    body = %trim(body: x'4025');          // no blank lines around it
    result = note_add(kind: recid: body: names: 3: id);
    if result.ok;
      message = 'The note was saved.';
      return;
    endif;
    WMSG = result.message;
    i = 1;
    if result.field = 'tell';
      i = 2;
    endif;
    ind.cursor(i) = *on;
  enddo;
end-proc;

// A line that is nearly full goes on in the next one.  A short one ends
dcl-proc addTo;
  dcl-pi *n;
    body varchar(6000);
    line char(76) const;
  end-pi;
  dcl-c NEWLINE x'25';
  dcl-s last int(10) static;

  if body = '';
    last = 0;
  elseif last > 55 and line <> '';
    body += ' ';
  else;
    body += NEWLINE;
  endif;
  body += %trimr(line);
  last = %len(%trimr(line));
end-proc;

dcl-proc nameOf;
  dcl-pi *n varchar(30);
    wanted int(10) const;
  end-pi;
  dcl-s id       int(10);
  dcl-s username varchar(30);
  dcl-s name     varchar(40);
  dcl-s found    varchar(30);

  result = note_peopleOpen(kind: '');
  dow result.ok and found = '' and note_peopleNext(id: username: name);
    if id = wanted;
      found = username;
    endif;
  enddo;
  note_peopleClose();
  return found;
end-proc;
