**free
// Keel: what service program KLNOTES offers: notes on records, telling
// people about them, and the log of what was changed.  Copy KLCOMM_H
// first.
//
// Kind is customers, vendors, items, accounts, entries, orders, shipments,
// invoices, pos, receipts, bills or work.  Whoever may see a record may
// read its notes.  Changes to amounts they may not see are left out.

// What the record is called.  Not ok if it isn't there, or not for them
dcl-pr note_title likeds(result_t);
  kind  varchar(10) const;
  recid int(10) value;
  title varchar(80);
end-pr;

// Names are the user names of those to tell, blank ones are skipped.
// They must be able to see the record too.  Nothing is sent: they find it
// in Keel
dcl-pr note_add likeds(result_t);
  kind  varchar(10) const;
  recid int(10) value;
  body  varchar(6000) ccsid(*utf8) const;
  names varchar(30) dim(20) const;
  count int(10) value;
  newId int(10);
end-pr;

// Only who wrote it, or an administrator, may
dcl-pr note_remove likeds(result_t);
  id int(10) value;
end-pr;

// They have seen it.  Id 0 is for all of theirs
dcl-pr note_seen likeds(result_t);
  id int(10) value;
end-pr;

// How many they were told about and haven't seen
dcl-pr note_unread int(10) end-pr;

dcl-ds note_t qualified template;
  type  char(1);              // N=note, C=change
  id    int(10);
  name  varchar(40);          // who by
  wrote timestamp(0);         // in this system's time zone
  tells varchar(400);
  body  varchar(6000);        // or what was changed
end-ds;

// Newest first.  Changes=*off leaves out the log
dcl-pr note_listOpen likeds(result_t);
  kind    varchar(10) const;
  recid   int(10) value;
  changes ind value;
end-pr;

dcl-pr note_listNext ind;
  note likeds(note_t);
end-pr;

dcl-pr note_listClose end-pr;

dcl-ds inbox_t qualified template;
  id    int(10);
  kind  varchar(10);
  recid int(10);
  name  varchar(40);
  wrote timestamp(0);
  seen  char(1);
  title varchar(80);
end-ds;

// What they were told about, newest first
dcl-pr note_inboxOpen likeds(result_t);
  all ind value;              // *off is only what they haven't seen
end-pr;

dcl-pr note_inboxNext ind;
  one likeds(inbox_t);
end-pr;

dcl-pr note_inboxClose end-pr;

// Who can be told about records of a kind
dcl-pr note_peopleOpen likeds(result_t);
  kind   varchar(10) const;
  search varchar(40) const;
end-pr;

dcl-pr note_peopleNext ind;
  id       int(10);
  username varchar(30);
  name     varchar(40);
end-pr;

dcl-pr note_peopleClose end-pr;

// The log, for the service programs.  Call log_start before saving a
// record, with id 0 for a new one, and log_save once it is saved for good,
// to log what is different.  They don't take part in the caller's
// transaction, and nothing is undone if they fail
dcl-pr log_start;
  kind  varchar(10) const;
  recid int(10) value;
end-pr;

dcl-pr log_save;
  kind  varchar(10) const;
  recid int(10) value;
end-pr;

// Something that happened, such as 'shipment' with its number.  Needs is
// the right to see it, if it takes more than the record's
dcl-pr log_event;
  kind  varchar(10) const;
  recid int(10) value;
  what  varchar(12) const;
  value varchar(60) const options(*nopass);
  needs varchar(20) const options(*nopass);
end-pr;

// The screen with a record's notes, option 1 on every list.  Left comes
// back on if they pressed F3
dcl-pr showNotes extpgm('KLNOTER');
  kind  varchar(10) const;
  recid int(10) const;
  left  ind;
end-pr;
