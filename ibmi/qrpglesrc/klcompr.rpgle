**free
// Keel: choose a company, then open its menu.  Program KEEL calls it.
// If there is none yet, or one isn't ready for these programs, KLSETUP is
// called first.
// There is one set of programs.  Whose data they use is up to the library
// list: the company's library is made the current one while its menu is open.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f KLCOMPD workstn extdesc('KLCOMPD') extfile(*extdesc)
      sfile(COSFL: rrn) indds(ind) usropn;

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H

dcl-pr menu extpgm('KLMENUR');
  another ind;
end-pr;

// What a company needs and doesn't have yet
dcl-pr setup extpgm('KLSETUP');
  library char(10);
  name    char(40) const;
  message char(76);
end-pr;

// Where the programs are
dcl-ds pgm psds qualified;
  library char(10) pos(81);
end-ds;

dcl-ds ind len(99) qualified;
  exit   ind pos(3);
  add    ind pos(6);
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
dcl-s another ind;
dcl-s newLib  char(10);
dcl-s why     char(76);

// A company that's in the library list already is the one they want.  The
// programs can be in a company's library too, and that alone says nothing.
// Without a list of companies, there is only the library list to go by
user_leave();                     // in case the last time ended badly
user_companies(companies: count);
if count = 0 and user_library() = '';
  newLib = '*NEW';
  setup(newLib: '': why);
  if newLib = '';
    *inlr = *on;
    return;
  endif;
  user_companies(companies: count);
endif;
if user_library() <> '' and (count < 2
                             or user_library() <> %trimr(pgm.library));
  openMenu('');
elseif count = 1;
  openMenu(companies(1).library);
else;
  another = *on;
  if count = 0;
    CMSG = 'There is no company in your library list. Add its library.';
  endif;
endif;
if another;
  choose();
endif;

user_leave();
*inlr = *on;
return;

// ---------------------------------------------------------------
// Open a company's menu.  If that can't be done, CMSG says why.  Another is
// on if it's for them to choose next
// ---------------------------------------------------------------
dcl-proc openMenu;
  dcl-pi *n;
    library varchar(10) const;
  end-pi;

  another = *on;
  newLib = library;
  if library = '';
    newLib = user_library();
  endif;
  setup(newLib: '': why);
  if why <> '';
    CMSG = why;
    return;
  endif;
  result = user_enter(library);
  if not result.ok;
    CMSG = result.message;
    return;
  endif;
  menu(another);
end-proc;

// ---------------------------------------------------------------
dcl-proc choose;
  open KLCOMPD;
  dow another;
    // There may be more of them by now
    user_companies(companies: count);
    loadList();
    exfmt COCTL;
    CMSG = '';
    if ind.exit or ind.cancel;
      leave;
    endif;

    if ind.add;
      newLib = '*MORE';
      setup(newLib: '': why);
      if newLib <> '';
        openMenu(%trimr(newLib));
      endif;
      iter;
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
    CLIB = companies(rrn).library;
    write COSFL;
  endfor;
  ind.sflDsp = (count > 0);
  ind.sflEnd = *on;
  write COFOOT;
end-proc;
