**free
// Keel: definitions every part uses.  Copy this before the others.

// ok, or the field at fault (blank if none is) and why
dcl-ds result_t qualified template;
  ok      ind;
  field   varchar(10);
  message varchar(76);
end-ds;
