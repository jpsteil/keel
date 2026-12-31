# Keel

A small ERP on IBM i: customers, accounting, inventory, sales, distribution, invoicing, purchasing and manufacturing. All of these are built and work on 5250 screens.

The rules for each part are in an RPG service program on IBM i, with no screens in it. Everything else calls it:

    5250 screens (KLCUSTR) ----------------------------> KLCUSTS --> table KLCUST
    web page, REST API, MCP --> SQL procedure KLCUST_SAVE --^

The web page, REST API and MCP server are one Python program that runs on your own computer and reaches IBM i through Mapepire. They read tables directly, but every change goes through the service program.

## Users

Everyone who uses Keel needs a Keel user (table KLUSER), managed from the menu by an administrator. On the 5250 screens it is found from the IBM i user. Service program KLUSERS decides what each role may do, and the other service programs ask it before they read or change anything.

## Accounting

Service program KLACCTS holds the rules for accounts, journal entries and balances. An entry must balance, is saved with its lines or not at all, and can't be changed once posted, only reversed. Entries that came from stock or invoices can't be reversed there. The 5250 screens are KLACCTR (accounts), KLJRNLR (journal entries, F4 lists accounts) and KLTRBALR (trial balance).

## Items, orders, invoices and work orders

- KLITEMS: items and stock (KLITEMR). There is one stock location, and stock is valued at average cost. Every movement of value posts a journal entry.
- KLORDRS: sales orders (KLORDRR) and shipments (KLSHIPR). An order that takes the customer over their credit limit is saved on hold, and only an administrator can release it. An order can ship in parts, and can't be changed once some of it has shipped.
- KLINVS: invoices and payments (KLINVR), and who owes what by age (KLAGER). There is one invoice for each shipment, due in 30 days. Tax is on the goods, not the freight. There are no credit notes yet.
- KLVENDS: vendors (KLVENDR), with the days we have to pay each one.
- KLPURS: purchase orders (KLPURR) and receipts (KLRCPTR). An order can be received in parts, and can't be changed once some of it has come. Goods go into stock at the order's costs, against account 2200, "Goods received, not billed".
- KLBILLS: bills and paying them (KLBILLR), and what we owe by age (KLOWER). There is one bill for each receipt, entered from KLRCPTR. It clears account 2200. Where the bill's goods differ from the order's costs, the difference goes to 5100, and freight goes to 6400, so neither changes what the stock is worth.
- KLWORKS: parts lists (KLBOMR) and work orders (KLWORKR). All of an order's parts are issued together, and their cost goes to the items made.

KLPICKR is the F4 window for customers and items that these screens share.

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

On a 5250 screen: `KEEL`, or `KEEL/KEEL` if KEEL isn't in your library list.

## Source

- `ibmi/`: copies of the RPG, screen and binder source. The members on IBM i are the originals. `.venv/bin/python -m tools.pull` copies them here.
- `sql/`: the tables and procedures.
- `keel/`: the web page, REST API and MCP server.

- `build.sh`: builds it all on IBM i.

## Build on IBM i

Copy `build.sh`, `load.sh`, `ibmi/` and `sql/` to a folder on IBM i. `sh load.sh` puts the source into the members, replacing what is there. Then run `sh build.sh` there, or `sh build.sh KLITEMS KLITEMR` for only some parts. It stops at the first failure. It makes tables that are missing, but never changes or deletes one. The journal has to be there first (see `sql/klacct.sql`), and so does binding directory KEEL. The first administrator is added by hand (see `sql/kluser.sql`), and procedure KLCUST_SAVE is made with `sql/klcust_save.sql`.

## Test

    .venv/bin/python -m pytest             # no IBM i needed
    .venv/bin/python -m tools.check_live   # adds and removes one customer on IBM i
