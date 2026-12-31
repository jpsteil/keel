# Keel

A small ERP on IBM i: customers, accounting, inventory, sales, distribution, invoicing and manufacturing. Users, customers and accounting are built so far.

The rules for each part are in an RPG service program on IBM i, with no screens in it. Everything else calls it:

    5250 screens (KLCUSTR) ----------------------------> KLCUSTS --> table KLCUST
    web page, REST API, MCP --> SQL procedure KLCUST_SAVE --^

The web page, REST API and MCP server are one Python program that runs on your own computer and reaches IBM i through Mapepire. They read tables directly, but every change goes through the service program.

## Users

Everyone who uses Keel needs a Keel user (table KLUSER), managed from the menu by an administrator. On the 5250 screens it is found from the IBM i user. Service program KLUSERS decides what each role may do, and the other service programs ask it before they read or change anything.

## Accounting

Service program KLACCTS holds the rules for accounts, journal entries and balances. An entry must balance, is saved with its lines or not at all, and can't be changed once posted, only reversed. The 5250 screens are KLACCTR (accounts), KLJRNLR (journal entries, F4 lists accounts) and KLTRBALR (trial balance).

## The web part is being replaced

The Python program described below was written to run on your own computer, before Keel had users. It can no longer save customers, because KLCUST_SAVE now needs a Keel user. It will be rewritten in Node.js to run on IBM i, with a sign-in page.

## Set up

    python3 -m venv .venv
    .venv/bin/pip install -r requirements.txt
    cp .env.example .env

Then fill in your user and password in `.env`. Git ignores that file.

## Run

    .venv/bin/python -m keel

- Web page: http://127.0.0.1:8410
- REST API, with a page to try it: http://127.0.0.1:8410/docs
- MCP: http://127.0.0.1:8410/mcp

It answers on this computer only and has no sign-on of its own: whoever uses this computer works as the user in `.env`. Add a sign-on before letting other computers reach it.

To use it from Claude Code, while Keel is running:

    claude mcp add --transport http --scope user keel http://127.0.0.1:8410/mcp

On a 5250 screen: `CALL KEEL/KLMENUR`

## Source

- `ibmi/`: copies of the RPG, screen and binder source. The members on IBM i are the originals. `.venv/bin/python -m tools.pull` copies them here.
- `sql/`: the tables and procedures.
- `keel/`: the web page, REST API and MCP server.

Compile display files with `CHRID(*JOBCCSID)`, or `@` is wrong on a US terminal. After changing KLCUSTS, compile the module, then run CRTSRVPGM with `EXPORT(*SRCFILE) SRCFILE(KEEL/QCLSRC) SRCMBR(KLCUSTS) BNDSRVPGM((KEEL/KLUSERS))`. KLACCTS is built the same way, with its module compiled `COMMIT(*CHG)`. KLUSERS is too, without BNDSRVPGM. All three are in binding directory KEEL.

## Test

    .venv/bin/python -m pytest             # no IBM i needed
    .venv/bin/python -m tools.check_live   # adds and removes one customer on IBM i
