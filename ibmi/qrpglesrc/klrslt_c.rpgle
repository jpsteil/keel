**free
// Keel: three small procedures to build a result_t.  Copy at the end of
// a service program's source.

dcl-proc fine;
  dcl-pi *n likeds(result_t) end-pi;
  dcl-ds result likeds(result_t);

  clear result;
  result.ok = *on;
  return result;
end-proc;

dcl-proc problem;
  dcl-pi *n likeds(result_t);
    field   varchar(10) const;
    message varchar(76) const;
  end-pi;
  dcl-ds result likeds(result_t);

  result.ok = *off;
  result.field = field;
  result.message = message;
  return result;
end-proc;

dcl-proc sqlProblem;
  dcl-pi *n likeds(result_t);
    action varchar(30) const;
  end-pi;

  return problem('': 'Could not ' + action + '. SQL code '
                   + %char(sqlcode) + '.');
end-proc;
