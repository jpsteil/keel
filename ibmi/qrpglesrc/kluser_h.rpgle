**free
// Keel: what service program KLUSERS offers: who is using Keel, and
// what they may do.  Copy KLCOMM_H first.

dcl-ds user_t qualified template;
  id        int(10);
  username  varchar(30);
  name      varchar(40);
  ibmiuser  varchar(10);      // blank if they never use the 5250 screens
  active    char(1);
  changedby varchar(30);
  changed   timestamp(6);
  roles     varchar(60);      // the names of their roles, filled in
end-ds;

dcl-c MAX_COMPANIES 50;

dcl-ds company_t qualified template;
  id      int(10);
  library varchar(10);
  name    varchar(40);        // 'Main company' or its library, if none
end-ds;

dcl-c MAX_ROLES  50;
dcl-c MAX_RIGHTS 100;

dcl-ds role_t qualified template;
  id        int(10);
  name      varchar(30);
  about     varchar(60);
  isadmin   char(1);          // Y=has every right, and can't be changed
  active    char(1);
  changedby varchar(30);
  changed   timestamp(6);
end-ds;

dcl-ds right_t qualified template;
  code varchar(20);           // such as customers.see
  area varchar(20);
  name varchar(40);
end-ds;

// Sign on the Keel user who goes with this job's IBM i user (5250)
dcl-pr user_signOn likeds(result_t) end-pr;

// Work as a user the caller has already checked (web, REST and MCP)
dcl-pr user_actAs likeds(result_t);
  id int(10) value;
end-pr;

// The very first person to open Keel becomes its administrator.  Only for
// command KEEL.  Does nothing once there is a user
dcl-pr user_first likeds(result_t) end-pr;

// Does the signed-on user have this right?  The rights are in table
// KLRIGHT.  Blank only checks that someone is signed on.  Check the right
// for what was asked for, not for what that does along the way: item_move
// and acct_add leave it to their callers
dcl-pr user_may likeds(result_t);
  right varchar(20) const;
end-pr;

// The same, for yes or no.  Rights that start with money. are for seeing
// amounts: without them, give back 0
dcl-pr user_can ind;
  right varchar(20) const;
end-pr;

// The signed-on user's name, for changed-by columns
dcl-pr user_current varchar(30) end-pr;

// The companies this user may go into, the main one first
dcl-pr user_companies likeds(result_t);
  companies likeds(company_t) dim(50);
  count     int(10);
end-pr;

// Managing users.  Only administrators may.  Companies share the users, so
// only the main company's administrators add and change them, or make
// codes.  In another company, user_save only changes the roles there
dcl-pr user_get likeds(result_t);
  id   int(10) value;
  user likeds(user_t);
end-pr;

// Id 0 adds one.  Otherwise changed must be as it was read
dcl-pr user_save likeds(result_t);
  user    likeds(user_t);
  roleIds int(10) dim(50);
  count   int(10) value;
end-pr;

dcl-pr user_roles likeds(result_t);
  id      int(10) value;
  roleIds int(10) dim(50);
  count   int(10);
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

// Roles.  Only administrators may
dcl-pr role_get likeds(result_t);
  id    int(10) value;
  role  likeds(role_t);
  codes varchar(20) dim(100);
  count int(10);
end-pr;

// Id 0 adds one.  Rights that the ones given are no use without are added
dcl-pr role_save likeds(result_t);
  role  likeds(role_t);
  codes varchar(20) dim(100);
  count int(10) value;
end-pr;

dcl-pr role_listOpen likeds(result_t) end-pr;

dcl-pr role_listNext ind;
  role likeds(role_t);
end-pr;

dcl-pr role_listClose end-pr;

// Every right that can be given to a role
dcl-pr role_rights likeds(result_t);
  rights likeds(right_t) dim(100);
  count  int(10);
end-pr;

// Everyone's tokens for programs and AI tools, those that still work.
// Only administrators may.  In the main company they are every company's,
// and in another one, only those for that company
dcl-ds token_t qualified template;
  id       int(10);
  username varchar(30);
  name     varchar(40);       // what it is for
  company  varchar(40);
  made     date;
  expires  date;
end-ds;

dcl-pr token_listOpen likeds(result_t) end-pr;

dcl-pr token_listNext ind;
  token likeds(token_t);
end-pr;

dcl-pr token_listClose end-pr;

// Take one back.  It stops working at once, for good
dcl-pr token_end likeds(result_t);
  id int(10) value;
end-pr;
