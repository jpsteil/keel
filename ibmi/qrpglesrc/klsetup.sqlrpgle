**free
// Keel: make what a company needs in its library, where it isn't there yet.
// Nothing that is there is replaced, and no data is deleted.
//   KLSETUP *NEW           ask for the first company on a screen, and make it
//   KLSETUP *MORE          the same for one more
//   KLSETUP library        bring one up to date, after a new version of Keel
//   KLSETUP library name   make one, or finish one that stopped part way
// The statements are in QSQLSRC, in the library with the programs, and come
// along when that is saved and restored.  company.sh calls this too.
// KEELBUILD, a data area with the programs, says which build they are.
// KEELDONE in a company's library says which build it was made ready for, and
// KEELVIEWS which views it has.
ctl-opt main(klsetup) dftactgrp(*no) actgrp('KEEL')
        option(*srcstmt: *nodebugio);

dcl-f KLSETUPD workstn extdesc('KLSETUPD') extfile(*extdesc)
      indds(ind) usropn;

/copy QRPGLESRC,KLCOMM_H

dcl-ds pgm psds qualified;
  library char(10) pos(81);
end-ds;

dcl-ds ind len(99) qualified;
  exit   ind pos(3);
  make   ind pos(6);
  cancel ind pos(12);
  more   ind pos(41);             // there are others already
end-ds;

dcl-pr qcmdexc extpgm('QSYS/QCMDEXC');
  command char(600) const options(*varsize);
  length  packed(15: 5) const;
end-pr;

dcl-pr sendMessage extpgm('QSYS/QMHSNDPM');
  id       char(7)   const;
  file     char(20)  const;
  data     char(200) const options(*varsize);
  length   int(10)   const;
  type     char(10)  const;
  stack    char(10)  const;
  counter  int(10)   const;
  key      char(4);
  error    char(8)   const;
end-pr;

dcl-c STEPS 21;

dcl-s main varchar(10);           // the library with the programs
dcl-s step int(10);
dcl-s where char(21);             // which data area found is
dcl-s found char(30) dtaara(where);

exec sql set option commit = *none, closqlcsr = *endactgrp, naming = *sys,
                    datfmt = *iso;

// ---------------------------------------------------------------
// Why it couldn't be done comes back in message, blank if it was.  Without
// that parameter it ends with an escape message instead.  A new company's
// library comes back in library
// ---------------------------------------------------------------
dcl-proc klsetup;
  dcl-pi *n;
    library char(10);
    name    char(40) const options(*nopass);
    message char(76) options(*nopass);
  end-pi;
  dcl-s text varchar(40);
  dcl-s lib  varchar(10);
  dcl-s why  varchar(76);
  dcl-s key  char(4);

  main = %trimr(pgm.library);
  step = 0;
  if %parms >= 2;
    text = %trim(name);
  endif;
  lib = %upper(%trim(library));

  if lib = '*NEW' or lib = '*MORE';
    why = ask(lib: lib = '*MORE');
    library = lib;
  elseif text = '' and isReady(lib);
    procedures();
  else;
    why = makeReady(lib: text);
  endif;

  if %parms >= 3;
    message = why;
  elseif why <> '';
    why = %trimr(why: '.');        // the message adds its own
    sendMessage('CPF9898': 'QCPFMSG   *LIBL': why: %len(why): '*ESCAPE':
                '*CTLBDY': 1: key: x'0000000000000000');
  endif;
end-proc;

// ---------------------------------------------------------------
// Which company to make.  Library comes back blank if they left
// ---------------------------------------------------------------
dcl-proc ask;
  dcl-pi *n varchar(76);
    library varchar(10);
    more    ind const;
  end-pi;
  dcl-s why  varchar(76);
  dcl-s lib  varchar(10);

  open KLSETUPD;
  ind.more = more;
  SLIB = '';
  if not more;
    SLIB = main;
  endif;
  SNAME = '';
  SMSG = '';
  dou why = '' and lib <> '';
    exfmt SETUP;
    SMSG = '';
    lib = '';
    why = '';
    if ind.exit or ind.cancel;
      leave;
    endif;
    lib = %upper(%trim(SLIB));
    SLIB = lib;
    if lib = '';
      why = 'Type the library for its data.';
    elseif not validName(lib);
      why = 'That isn''t the name of a library.';
    elseif isListed(lib);
      why = 'Library ' + lib + ' has a company already. Use another.';
    elseif %trim(SNAME) = '' and not there(lib: 'KLSET': '*FILE');
      why = 'Give the company a name.';
    elseif not there('QSYS': lib: '*LIB');
      if not ind.make;
        why = 'There is no library ' + lib + '. Press F6 to make it.';
      elseif not command('CRTLIB LIB(' + lib + ') TEXT(''Keel: company'')');
        why = 'Library ' + lib + ' can''t be made. Do you have authority?';
      endif;
    endif;
    if why = '';
      why = makeReady(lib: %trim(SNAME));
    endif;
    SMSG = why;
  enddo;
  close KLSETUPD;
  library = lib;
  return why;
end-proc;

// ---------------------------------------------------------------
// Is it on the list of companies, and finished
// ---------------------------------------------------------------
dcl-proc isListed;
  dcl-pi *n ind;
    lib varchar(10) const;
  end-pi;
  dcl-s stmt varchar(200);
  dcl-s id   varchar(10);
  dcl-s n    int(10);

  id = lib;
  stmt = 'select count(*) from ' + main + '/KLCOMP '
       + 'where LIBRARY = ? and ACTIVE = ''Y''';
  exec sql prepare islisted from :stmt;
  if sqlcode < 0;
    return *off;                  // there is no list yet
  endif;
  exec sql declare listed cursor for islisted;
  exec sql open listed using :id;
  exec sql fetch listed into :n;
  exec sql close listed;
  return n > 0;
end-proc;

// ---------------------------------------------------------------
dcl-proc makeReady;
  dcl-pi *n varchar(76);
    lib  varchar(10) const;
    name varchar(40) const;
  end-pi;
  dcl-s why  varchar(76);
  dcl-s stmt varchar(500);
  dcl-s n    int(10);
  dcl-s text varchar(40);
  dcl-s id   varchar(10);

  if not validName(lib);
    return 'That isn''t the name of a library.';
  elseif not there('QSYS': lib: '*LIB');
    return 'There is no library ' + lib + '. Make it first.';
  elseif not there(main: 'QSQLSRC': '*FILE');
    return 'QSQLSRC isn''t in ' + main + '. Restore all of Keel again.';
  endif;

  // With the journal there it is one of ours, perhaps one that stopped part
  // of the way, and it goes on
  if not there(lib: 'QSQJRN': '*JRN');
    if name = '' and not there(lib: 'KLSET': '*FILE');
      return 'Give the company a name.';
    endif;
    if lib <> main and not there(lib: 'KLSET': '*FILE');
      // Db2's own catalog views are in every library made with SQL
      id = lib;
      exec sql select count(*) into :n
                 from table(qsys2.object_statistics(:id, '*ALL')) x
                where not (objname like 'SYS%' and objattribute = 'LF');
      if sqlcode < 0 or n > 0;
        return 'Library ' + lib + ' isn''t empty. Keel leaves it alone.';
      endif;
    endif;
    if not there(lib: 'KLRCV0001': '*JRNRCV')
       and not command('CRTJRNRCV JRNRCV(' + lib + '/KLRCV0001) '
                       + 'THRESHOLD(20000) TEXT(''Keel: journal receiver'')')
       or not command('CRTJRN JRN(' + lib + '/QSQJRN) JRNRCV(' + lib
                      + '/KLRCV0001) MNGRCV(*SYSTEM) DLTRCV(*YES) '
                      + 'TEXT(''Keel: journal'')');
      return 'Can''t make a journal in ' + lib + '. See DSPJOBLOG.';
    endif;
  elseif name = '' and not there(lib: 'KLSET': '*FILE');
    return 'Give the company a name.';
  endif;

  // The list of companies.  Nobody can choose it before it's finished
  why = tables(main: 'KLCOMP': 'KLCOMP');
  if why <> '';
    return why;
  endif;
  id = lib;
  stmt = 'insert into ' + main + '/KLCOMP (LIBRARY, ACTIVE) '
       + 'select L, ''N'' from (values cast(? as varchar(10))) as N (L) '
       + 'where L not in (select LIBRARY from ' + main + '/KLCOMP)';
  exec sql prepare addcomp from :stmt;
  exec sql execute addcomp using :id;
  if sqlcode < 0;
    return sqlProblem('add it to the list of companies');
  endif;

  // klrole, klarch, klset, klcred and klunit also add columns to older
  // tables, once.  After those come the views and the list of rights
  why = all(lib);
  if why <> '';
    return why;
  endif;

  text = name;
  stmt = 'update ' + lib + '/KLSET set NAME = cast(? as varchar(40)) '
       + 'where NAME = ''''';
  exec sql prepare setname from :stmt;
  exec sql execute setname using :text;
  if sqlcode < 0;
    return sqlProblem('name the company');
  endif;
  stmt = 'update ' + main + '/KLCOMP set ACTIVE = ''Y'', NAME = '
       + 'coalesce((select NAME from ' + lib + '/KLSET), '''') '
       + 'where LIBRARY = ?';
  exec sql prepare opened from :stmt;
  exec sql execute opened using :id;
  if sqlcode < 0;
    return sqlProblem('open the company');
  endif;

  stamp(lib: 'KEELDONE': built(main: 'KEELBUILD'));
  procedures();
  return '';
end-proc;

// ---------------------------------------------------------------
dcl-proc all;
  dcl-pi *n varchar(76);
    lib varchar(10) const;
  end-pi;
  dcl-s why varchar(76);
  dcl-s sum varchar(30);
  dcl-s i   int(10);
  dcl-ds list dim(16) qualified;
    script varchar(10);
    last   varchar(10);           // the last thing it makes
  end-ds;

  list(1).script = 'KLCUST';
  list(1).last = 'KLCUST';
  list(2).script = 'KLUSER';
  list(2).last = 'KLUSER';
  list(3).script = 'KLACCT';
  list(3).last = 'KLLINE';
  list(4).script = 'KLWEB';
  list(4).last = 'KLSESS';
  list(5).script = 'KLFAV';
  list(5).last = 'KLFAV';
  list(6).script = 'KLITEM';
  list(6).last = 'KLMOVE';
  list(7).script = 'KLORDER';
  list(7).last = 'KLSHIPLN';
  list(8).script = 'KLINV';
  list(8).last = 'KLPAY';
  list(9).script = 'KLWORK';
  list(9).last = 'KLWORKPT';
  list(10).script = 'KLPUR';
  list(10).last = 'KLVPAY';
  list(11).script = 'KLROLE';
  list(11).last = 'KLFIRST';
  list(12).script = 'KLARCH';
  list(12).last = 'KLORDERX1';
  list(13).script = 'KLSET';
  list(13).last = 'KLSETACX1';
  list(14).script = 'KLCRED';
  list(14).last = 'KLCREDX1';
  list(15).script = 'KLNOTE';
  list(15).last = 'KLLOGX1';
  list(16).script = 'KLUNIT';
  list(16).last = 'KLITUNITX1';

  for i = 1 to %elem(list);
    why = tables(lib: list(i).script: list(i).last);
    if why <> '';
      return why;
    endif;
  endfor;

  // A view can't be replaced while anyone uses it, so leave them alone when
  // they are the same as last time
  sum = sumOf('KLRIGHTS') + sumOf('KLNOTEV') + sumOf('KLUNITV');
  if %len(sum) = 30 and built(lib: 'KEELVIEWS') = sum;
    return '';
  endif;
  if script(lib: 'KLRIGHTS') <> '' or script(lib: 'KLNOTEV') <> ''
     or script(lib: 'KLUNITV') <> '';
    return 'Can''t update ' + lib + ': is Keel open elsewhere, '
         + 'or its web server running?';
  endif;
  if %len(sum) = 30;
    stamp(lib: 'KEELVIEWS': sum);
  endif;
  return '';
end-proc;

// ---------------------------------------------------------------
// Ten characters that change when a member of QSQLSRC does.  Blank if they
// can't be had
// ---------------------------------------------------------------
dcl-proc sumOf;
  dcl-pi *n varchar(10);
    member varchar(10) const;
  end-pi;
  dcl-s stmt varchar(500);
  dcl-s sum  varchar(10);

  stmt = 'create or replace alias QTEMP/KLFROM for ' + main + '/QSQLSRC('
       + member + ')';
  exec sql execute immediate :stmt;
  if sqlcode < 0;
    return '';
  endif;
  stmt = 'select cast(left(hex(hash_md5(listagg(cast('
       + 'hex(hash_md5(SRCDTA)) as varchar(16000)), '''') '
       + 'within group (order by SRCSEQ))), 10) as varchar(10)) '
       + 'from QTEMP/KLFROM';
  exec sql prepare summing from :stmt;
  if sqlcode < 0;
    return '';
  endif;
  exec sql declare sums cursor for summing;
  exec sql open sums;
  exec sql fetch sums into :sum;
  if sqlcode <> 0;
    sum = '';
  endif;
  exec sql close sums;
  exec sql drop alias QTEMP/KLFROM;
  return sum;
end-proc;

// ---------------------------------------------------------------
// The SQL procedures for the web name the library they are in, so they are
// made again when that, or the build, isn't what it was.  The 5250 screens
// do without them, so nobody is kept out if it fails
// ---------------------------------------------------------------
dcl-proc procedures;
  dcl-s now varchar(30);

  now = main + ' ' + built(main: 'KEELBUILD');
  if built(main: 'KEELHOME') = now;
    return;
  endif;
  if script(main: 'KLAPI') = '' and script(main: 'KLCUSTSV') = '';
    stamp(main: 'KEELHOME': now);
  endif;
end-proc;

// ---------------------------------------------------------------
dcl-proc isReady;
  dcl-pi *n ind;
    lib varchar(10) const;
  end-pi;
  dcl-s build varchar(30);

  build = built(main: 'KEELBUILD');
  return build = '' or built(lib: 'KEELDONE') = build;
end-proc;

// ---------------------------------------------------------------
// What a data area says, blank if there is none
// ---------------------------------------------------------------
dcl-proc built;
  dcl-pi *n varchar(30);
    lib  varchar(10) const;
    area varchar(10) const;
  end-pi;

  where = lib + '/' + area;
  monitor;
    in found;
  on-error;
    return '';
  endmon;
  return %trimr(found);
end-proc;

// ---------------------------------------------------------------
dcl-proc stamp;
  dcl-pi *n;
    lib   varchar(10) const;
    area  varchar(10) const;
    value varchar(30) const;
  end-pi;

  if value = '';
    return;
  endif;
  if not there(lib: area: '*DTAARA');
    command('CRTDTAARA DTAARA(' + lib + '/' + area + ') TYPE(*CHAR) LEN(30) '
            + 'TEXT(''Keel: which build this is ready for'')');
  endif;
  command('CHGDTAARA DTAARA(' + lib + '/' + area + ' *ALL) VALUE('''
          + value + ''')');
end-proc;

// ---------------------------------------------------------------
// Run a script, unless the last thing it makes is there
// ---------------------------------------------------------------
dcl-proc tables;
  dcl-pi *n varchar(76);
    lib    varchar(10) const;
    member varchar(10) const;
    last   varchar(10) const;
  end-pi;

  if there(lib: last: '*FILE');
    step += 1;
    return '';
  endif;
  return script(lib: member);
end-proc;

// ---------------------------------------------------------------
// Run the statements in a member of QSQLSRC, with lib in place of &LIB
// ---------------------------------------------------------------
dcl-proc script;
  dcl-pi *n varchar(76);
    lib    varchar(10) const;
    member varchar(10) const;
  end-pi;
  dcl-s stmt varchar(500);

  step += 1;
  status('Setting up Keel in ' + lib + ', step ' + %char(step) + ' of '
         + %char(STEPS) + '...');
  if there('QTEMP': 'KLREADY': '*FILE');
    command('DLTF FILE(QTEMP/KLREADY)');
  endif;
  if not command('CRTSRCPF FILE(QTEMP/KLREADY) RCDLEN(292) MBR(KLREADY)');
    return 'Can''t make a work file in QTEMP. See DSPJOBLOG.';
  endif;
  stmt = 'create or replace alias QTEMP/KLFROM for ' + main + '/QSQLSRC('
       + member + ')';
  exec sql execute immediate :stmt;
  if sqlcode < 0;
    return sqlProblem('find ' + member + ' in QSQLSRC');
  endif;
  stmt = 'insert into QTEMP/KLREADY (SRCSEQ, SRCDAT, SRCDTA) '
       + 'select SRCSEQ, 0, replace(SRCDTA, ''&LIB'', ''' + lib + ''') '
       + 'from QTEMP/KLFROM order by SRCSEQ';
  exec sql execute immediate :stmt;
  if sqlcode < 0 or sqlcode = 100;
    return sqlProblem('read ' + member + ' in QSQLSRC');
  endif;
  exec sql drop alias QTEMP/KLFROM;
  // Without MARGINS it reads only 80 columns, and says nothing
  if not command('RUNSQLSTM SRCFILE(QTEMP/KLREADY) SRCMBR(KLREADY) '
                 + 'COMMIT(*NONE) NAMING(*SQL) MARGINS(280) '
                 + 'DFTRDBCOL(' + lib + ')');
    return 'Setting up ' + lib + ' stopped at ' + member
         + '. See DSPJOBLOG.';
  endif;
  return '';
end-proc;

// ---------------------------------------------------------------
dcl-proc there;
  dcl-pi *n ind;
    lib  varchar(10) const;
    name varchar(10) const;
    type varchar(10) const;
  end-pi;

  return command('CHKOBJ OBJ(' + lib + '/' + name + ') OBJTYPE(' + type
                 + ')');
end-proc;

// ---------------------------------------------------------------
dcl-proc command;
  dcl-pi *n ind;
    text varchar(600) const;
  end-pi;

  monitor;
    qcmdexc(text: %len(text));
  on-error;
    return *off;
  endmon;
  return *on;
end-proc;

// ---------------------------------------------------------------
dcl-proc validName;
  dcl-pi *n ind;
    lib varchar(10) const;
  end-pi;
  dcl-c FIRST 'ABCDEFGHIJKLMNOPQRSTUVWXYZ$#@';

  return lib <> '' and %check(FIRST: %subst(lib: 1: 1)) = 0
         and %check(FIRST + '0123456789_': lib) = 0;
end-proc;

// ---------------------------------------------------------------
dcl-proc status;
  dcl-pi *n;
    text varchar(76) const;
  end-pi;
  dcl-s key char(4);

  sendMessage('CPF9898': 'QCPFMSG   *LIBL': text: %len(text): '*STATUS':
              '*EXT': 0: key: x'0000000000000000');
end-proc;

// ---------------------------------------------------------------
dcl-proc sqlProblem;
  dcl-pi *n varchar(76);
    what varchar(50) const;
  end-pi;

  return 'Can''t ' + what + '. SQLCODE ' + %char(sqlcode) + '.';
end-proc;
