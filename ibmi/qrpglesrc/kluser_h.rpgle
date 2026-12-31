**free
// Keel: what service program KLUSERS offers: who is using Keel, and
// what they may do.  Copy KLCOMM_H first.

dcl-ds user_t qualified template;
  id        int(10);
  username  varchar(30);
  name      varchar(40);
  role      char(1);          // A=admin, U=user, V=view only
  ibmiuser  varchar(10);      // blank if they never use the 5250 screens
  active    char(1);
  changedby varchar(30);
  changed   timestamp(6);
end-ds;

// Sign on the Keel user who goes with this job's IBM i user (5250)
dcl-pr user_signOn likeds(result_t) end-pr;

// Work as a user the caller has already checked (web, REST and MCP)
dcl-pr user_actAs likeds(result_t);
  id int(10) value;
end-pr;

// May the signed-on user do this?  V=look, C=change, A=administer
dcl-pr user_may likeds(result_t);
  action char(1) value;
end-pr;

// The signed-on user's name, for changed-by columns
dcl-pr user_current varchar(30) end-pr;

// Managing users.  Only administrators may
dcl-pr user_get likeds(result_t);
  id   int(10) value;
  user likeds(user_t);
end-pr;

// Id 0 adds one.  Otherwise changed must be as it was read
dcl-pr user_save likeds(result_t);
  user likeds(user_t);
end-pr;

dcl-pr user_listOpen likeds(result_t) end-pr;

dcl-pr user_listNext ind;
  user likeds(user_t);
end-pr;

dcl-pr user_listClose end-pr;

// A new one-time code for setting a user's web password.  It works for a
// day, and any earlier code stops working.  Only administrators may
dcl-pr user_webCode likeds(result_t);
  id   int(10) value;
  code varchar(14);
end-pr;
