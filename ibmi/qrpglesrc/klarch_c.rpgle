**free
// Keel: option 3 on a list, to archive a record or bring it back.  Copy
// this at the end of a screen program that has archived, result, message
// and failed, and copies KLARCH_H.

dcl-proc archiveOne;
  dcl-pi *n;
    kind varchar(10) const;
    id   int(10) value;
  end-pi;

  result = arch_set(kind: id: not archived);
  if not result.ok;
    message = result.message;
    failed = *on;
  elseif archived;
    message = 'It was brought back. Press F9 to see it.';
  else;
    message = 'It was archived. Press F9 to see archived ones.';
  endif;
end-proc;

// What the archived list says when it opens
dcl-proc archivedNote;
  if archived and message = '';
    message = 'These are archived. Use option 3 to bring one back.';
  endif;
end-proc;
