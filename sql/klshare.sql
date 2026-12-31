-- Keel: what every company shares: users, their web passwords, who is
-- signed in, and the list of companies.  Only for a company that isn't the
-- main one, &MAIN.  Roles, and who has which, are each company's own.
CREATE OR REPLACE ALIAS KLUSER FOR &MAIN.KLUSER;
CREATE OR REPLACE ALIAS KLWEBPW FOR &MAIN.KLWEBPW;
CREATE OR REPLACE ALIAS KLSESS FOR &MAIN.KLSESS;
CREATE OR REPLACE ALIAS KLENTER FOR &MAIN.KLENTER;
CREATE OR REPLACE ALIAS KLCOMP FOR &MAIN.KLCOMP;
