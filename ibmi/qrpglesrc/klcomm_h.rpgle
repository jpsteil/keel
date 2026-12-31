**free
// Keel: definitions every part uses.  Copy this before the others.

// ok, or the field at fault (blank if none is) and why
dcl-ds result_t qualified template;
  ok      ind;
  field   varchar(10);
  message varchar(76);
end-ds;

// In every list, archived=*on lists only what is archived.  Without it,
// only what isn't.  Amounts that someone may not see come back as 0
