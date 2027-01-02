# Keel

A small ERP on IBM i: customers, accounting, inventory, sales, distribution, invoicing, purchasing and manufacturing. All of these are built and work on 5250 screens.

The rules for each part are in an RPG service program on IBM i, with no screens in it. Everything else calls it:

    5250 screens (KLCUSTR) -------------------------------------------> KLCUSTS --> table KLCUST
    web page --> REST API, MCP server (Node.js) --> procedure KLAPI --^

It all runs on IBM i, the web server too. The web page does everything through the REST API. The API reads tables directly, but every change goes through the service programs, as the Keel user who asked for it. The MCP server runs the API's own routes, so the same rules apply there.

## Install from a save file

Each [release](https://github.com/jpsteil/keel/releases) has a file `keel.savf` with the programs and what they need to set up a company. No compiler is needed. It is for IBM i 7.4 or later.

Copy it to your home folder on IBM i in binary, for example with `scp keel.savf YOUR_USER@YOUR_SYSTEM:`. Then on a 5250 command line:

    CRTLIB LIB(KEEL)
    CPYFRMSTMF FROMSTMF('keel.savf') TOMBR('/QSYS.LIB/KEEL.LIB/KEELSAVF.FILE') MBROPT(*REPLACE)
    RSTOBJ OBJ(*ALL) SAVLIB(JSTEIL1) DEV(*SAVF) SAVF(KEEL/KEELSAVF) MBROPT(*ALL) ALWOBJDIF(*ALL) RSTLIB(KEEL)
    CALL KEEL/KEEL

JSTEIL1 is the library it was saved from, and stays as it is. KEEL can be any name. RSTOBJ needs authority that programmers often don't have, so an administrator may have to do that step. `DLTF KEEL/KEELSAVF` afterwards frees its space.

When there is no company yet, `KEEL` asks for a name and a library, makes what is missing there, and opens the menu with you as the administrator. The library can be the one with the programs, or an empty one, which F6 makes if you may.

For a new version, restore over the old one in the same way, without CRTLIB, while nobody has Keel open and its web server is stopped. The next time someone opens a company, `KEEL` brings its tables up to date first. Whoever does that needs authority to change the tables. Data is never replaced.

Keel doesn't give other IBM i users authority to its programs and tables. On a system where new objects are closed to the public, do that yourself before others use the 5250 screens.

The web page isn't in the save file: copy `web/` from the release's source and see "Web page and REST API".

To make a save file of your own, run `sh savf.sh` where Keel is built. It says which library it was saved from, to put in SAVLIB. For an older release of IBM i than that system's, put `KEEL_RLS=V7R4M0` in `keel.env` and build everything first.

## Users and roles

Everyone who uses Keel needs a Keel user (table KLUSER), managed from the menu by an administrator. On the 5250 screens it is found from the IBM i user. The first person to open a company with the `KEEL` command becomes its administrator. That works only there, and only once.

What someone may do comes from their roles. A person can have several, and what they allow adds up. A role is a list of rights (table KLRIGHT), such as seeing, adding, changing and archiving for each kind of record, with more for things like shipping, taking payments and releasing credit holds. There are nine roles to start with, and an administrator can change them or make others: Administrator, User, View only, Sales, Purchasing, Purchasing manager, Warehouse, Production and Accounting. The administrator role always has every right.

Four rights are for amounts: prices and sales, costs and purchases, credit limits and who owes what, and the books. Someone without one still sees the records, but not those amounts, and can't set them either.

Service program KLUSERS decides what each user may do, through the view KLMAY, and the other service programs ask it before they read or change anything. The REST API names the rights each route takes, and takes hidden amounts out of every answer. The MCP server runs the same routes. A change of roles works at once, for tokens too.

On the web, people sign in with their Keel user name and a web password of their own. An administrator makes a code for them (option 7 on the users screen, or a button on the web), and with it they set the password themselves. The code works once, within a day. Only scrambled forms (scrypt for passwords, SHA-256 for codes, sessions and tokens) are kept, in KLWEBPW and KLSESS. Five wrong tries lock the user for 15 minutes.

## Companies and libraries

There is one set of programs, in a library of any name. Each company has a library of its own, also of any name, with all that is its own: customers, stock and books, and also its users, roles, web passwords and tokens. Nothing in a program says which library anything is in. The library list decides whose data is used: the first library in it that has a company is the one.

`KEEL` on a 5250 screen asks which company, if there is more than one, and F9 on the menu goes to the list of them. It makes the company's library the job's current library, and puts back the one there was when you leave. If a company's library is in your library list already, `KEEL` opens that one without asking.

The list of companies is table KLCOMP, in the library with the programs. Only the company's library is in it, and its name. It says nothing about who may go in: that is up to each company, which looks the user up in its own. Someone who works in two companies is a user in both.

On the web page, signing in tries every company, and lets you into those where your password is right. With more than one there is a list at the top of the menu. A token is for one company only.

`KEEL` asks for the first one. To add another, press F9 on the menu and then F6, and type its name and library. The library must be empty, and F6 makes it if you may. You become the new company's administrator. Anyone with the IBM i authority for it can add one.

Without the screens, make an empty library, then in the build folder on IBM i:

    sh company.sh OTHERLIB "Company name"

Program KLSETUP does the work for both. After a new version of Keel, `KEEL` calls it for each company as it is opened. If only the web page is used, run `sh company.sh` for each library instead. It adds what is new, and nothing in the tables is replaced.

To move Keel or a company to another library or system, save and restore it under any name. If a company's library has a new name, change it in the list:

    UPDATE KEEL.KLCOMP SET LIBRARY = 'NEWLIB' WHERE LIBRARY = 'OLDLIB'

The 5250 screens then work at once. For the web page, if the programs' library has a new name, open `KEEL` once first: it makes the SQL procedures again, which still name the old one.

## Archiving

Nothing is deleted. Archiving a record (option 3 on the lists, or a button on the web) takes it out of the lists, but it still counts in stock and the books. It can be brought back: F9 on the 5250 lists, or "Archived" on the web, shows what was archived. Unfinished business can't be archived, such as an open order or an unpaid invoice. Service program KLARCHS holds these rules. Lines taken off an order or a parts list are kept too.

## Notes

Every record has notes: customers, vendors, items, orders of all kinds, shipments, receipts, invoices, bills, accounts and journal entries. A note can tell other users about it. They find it in Keel, under the bell on the web page or "Notes for you" on the 5250 menu, and no mail is sent. Only people who may see the record can be told.

With the notes is a log of what was changed on the record: each field with its old and new value, lines of orders, and what came of it, such as a shipment or a payment. Changes to amounts are shown only to those who may see them. What people type in a note is shown to everyone who may see the record, so an amount typed there isn't hidden.

On the web page notes are under each form, and typing @ chooses who to tell. On the 5250 lists they are option 1 (KLNOTER). The API has them at `/notes` under each record, and AI tools have `notes`, `add_note`, `people` and `notes_for_me`. Writing takes the right "Write notes". A note can be removed by who wrote it, or by an administrator. Service program KLNOTES holds the rules, and the others log through it as they save.

## Company settings

Service program KLSETS (screen KLSETR, and a page on the web) keeps the company's name and address, how many days invoices are due in, what new customers and vendors start with, and the accounts Keel posts to by itself. The company's library is shown, but can't be changed there. AI tools can look at these but not change them.

## Accounting

Service program KLACCTS holds the rules for accounts, journal entries and balances. An entry must balance, is saved with its lines or not at all, and can't be changed once posted, only reversed. Entries that came from stock or invoices can't be reversed there. The 5250 screens are KLACCTR (accounts), KLJRNLR (journal entries, F4 lists accounts) and KLTRBALR (trial balance).

## Items, orders, invoices and work orders

- KLITEMS: items and stock (KLITEMR). There is one stock location, and stock is valued at average cost. Every movement of value posts a journal entry.
- KLORDRS: sales orders (KLORDRR) and shipments (KLSHIPR). An order that takes the customer over their credit limit is saved on hold, and it takes the right to release it. An order can ship in parts, and can't be changed once some of it has shipped. Option 8 prints a picking list (KLPKLR), without prices. The web has one too.
- KLINVS: invoices and payments (KLINVR), and who owes what by age (KLAGER). There is one invoice for each shipment. Tax is on the goods, not the freight. A credit note takes back part of an invoice, or voids all of it and can put the goods back in stock. It comes off what is still owed first, and the rest is refunded. Goods credited go to 4100. The shipment of a voided invoice can't be invoiced again.
- KLVENDS: vendors (KLVENDR), with the days we have to pay each one.
- KLPURS: purchase orders (KLPURR) and receipts (KLRCPTR). An order can be received in parts, and can't be changed once some of it has come. Goods go into stock at the order's costs, against account 2200, "Goods received, not billed".
- KLBILLS: bills and paying them (KLBILLR), and what we owe by age (KLOWER). There is one bill for each receipt, entered from KLRCPTR. It clears account 2200. Where the bill's goods differ from the order's costs, the difference goes to 5100, and freight goes to 6400, so neither changes what the stock is worth.
- KLWORKS: parts lists (KLBOMR) and work orders (KLWORKR). All of an order's parts are issued together, and their cost goes to the items made.

An order can be started from who or what it is for, and then has that filled in. On 5250 it is option 6 on the customers and vendors, and option W on the items for a work order. On the web it is New on the list of one customer's, vendor's or item's orders.

KLPICKR is the F4 window for customers, items and units that these screens share.

## Units of measure

An item is kept in one unit, and its stock, price, cost and reorder point are in that. Everything else can be typed in any unit it converts to: lines of sales and purchase orders, goods received or counted, parts lists, and how many to make. Keel converts as it goes into or out of stock.

There are two ways to convert:

- By kind. Units that count, weigh or measure the same thing convert by themselves, such as 12 EA in a DOZ or 12 IN in a FT. The size of each is on the list of units (table KLUNIT, screen KLUNITR, or Units of measure under Inventory). It starts with the usual ones, US and metric.
- By item. What is in a box differs, so each item says it: 1 BOX is 12 EA. The same goes for a unit of another kind, such as 1 ROLL is 50 FT, or 3 KG is 10 EA. Once 1 ROLL is 50 FT, the item can be had in inches and yards too. These are in KLITUNIT, on screen KLITUNR (option U on the items) or Change units on an item on the web.

An item can also say what it is usually sold and bought in, which new order lines then start with. The price or cost on a line is for its own unit: it is filled in from the item's and converted when the unit changes. Prices have 2 decimals and costs 4, so for a very small unit check what was filled in.

An order line keeps the conversion it was saved with, so putting 10 in a box from now on changes no order. Parts of a line always add up to the whole in stock: twelve single ones shipped from a dozen take out exactly one. The unit an item is kept in can't be changed once anything was counted in it, and a unit that active items use can't be archived.

Service program KLUNITS holds these rules, and view KLITEMUN has every unit of every item. The API has `/units`, `/items/{id}/units` and `/items/{id}/convert`, and AI tools have `item_units`, `convert`, `set_item_units`, `add_unit` and `change_unit`. Seeing units takes the right to see items.

## Web page and REST API

On IBM i, in the folder that `web/` was copied to:

    npm install          # the first time: idb-connector, to reach Db2
    sh keel.sh start     # or stop, or status

It listens on 127.0.0.1 port 8410 inside IBM i only, because it has no encryption of its own. Reach it from your computer through an SSH tunnel, which stays open while you work:

    ssh -N -L 8410:127.0.0.1:8410 -p 2222 YOUR_USER@pub400.com

Then open http://127.0.0.1:8410. It doesn't start by itself after IBM i restarts: have a job schedule entry run `sh keel.sh start` if your system lets you add one. It does nothing if Keel is running already.

Click your name and choose Theme for other colours: Keel's own, or the ones Halyard has. The choice is kept in the browser. The colours are in `web/public/themes.css`.

The page opens on its apps: Sales, Purchasing, Inventory, Manufacturing, Accounting and Settings. Each has its menus along the top. The 5250 menu has the same groups on one screen, and the first digit of a choice is its group: 11 is Sales orders, 21 is Purchase orders. All lists work the same way, and so do all forms:

- Type in the search box to search one field. The right arrow on a customer or vendor shows the ones that match. The arrow at its end has filters, groups inside groups, custom filters, and searches to save, one of which can open by itself. Saved searches are yours alone, in the company where you saved them. Searches are done by Db2 over everything, and are in the page's address, so they can be bookmarked.
- Click a heading to sort. Tick rows to archive or export them.
- A form has its actions and status at the top, buttons for what goes with it, and tabs. A list in a tab with more than ten lines shows ten at a time, with its own search box. Change it in place: Save and Discard come up when something is changed.

Settings are environment variables, or lines in a file `keel.env` in the same folder: KEEL_LIB (the library with Keel's programs, KEEL if left out), KEEL_PORT, KEEL_HOST (the address to listen on) and KEEL_NAMES (other host names to answer to, with commas between). Before letting it listen on anything but 127.0.0.1, put a web server with HTTPS in front of it.

The API is described at http://127.0.0.1:8410/api/openapi.json. A program signs in with a token, made on the web page under your name, and can do what you can:

    curl -H "Authorization: Bearer $KEEL_TOKEN" http://127.0.0.1:8410/api/customers

Administrators can see who has a token, and take one back, on the web page and on a 5250 screen (KLTOKR). They see those for their own company. Tokens are made on the web page only.

## MCP, for AI tools

The same server answers at http://127.0.0.1:8410/mcp, through the same tunnel. Make a token on the web page (click your name, or Tokens in the menu) and choose its company, then for Claude Code:

    claude mcp add --transport http --scope user keel http://127.0.0.1:8410/mcp --header "Authorization: Bearer YOUR_TOKEN"

The tool works as you, with your roles: it is offered only what you may do, and amounts you may not see are left out. `overview`, `find`, `get`, `notes` and `settings` look things up, and each change has a tool of its own. Users, roles, web password codes and tokens can't be reached this way. It speaks protocol 2026-07-28 and the ones back to 2025-03-26, and is in `web/mcp.js`.

## 5250

The library with the programs must be in your library list. Then it is `KEEL`:

    ADDLIBLE LIB(KEEL)
    KEEL

`CALL KEEL/KEEL` does the same without the library list.

## Source

- `ibmi/`: the RPG, screen and binder source.
- `sql/`: the tables and procedures.
- `web/`: the web server, REST API and MCP server, with the page itself in `web/public/`. There, `views.js` describes the apps, menus and lists, `notes.js` has the notes and the bell, and `web/lists.js` does the searching.
- `load.sh` and `build.sh`: put the source into members and build the programs on IBM i.
- `company.sh`: add a company, or bring its tables up to date, without the 5250 screens. `savf.sh`: save Keel, to install it elsewhere. `common.sh` is what the scripts share.

## Build on IBM i

The programs go in a library called KEEL. To use another, put `KEEL_LIB=MYLIB` in a file `keel.env` next to `build.sh`, and in the web server's folder too. No source names a library.

Make the library, and copy the `.sh` files, `ibmi/` and `sql/` to a folder on IBM i. `sh load.sh` makes the source files if they aren't there, and puts the source into the members, replacing what is there. Then run `sh build.sh` there, or `sh build.sh KLITEMS KLITEMR` for only some parts. It stops at the first failure.

Then run `KEEL` yourself, before anyone else does: it asks for the first company, makes its tables, and you become its administrator.

## Test

On IBM i, in the web folder:

    KEEL_LIB=MYLIB node test/live.js

This tries the whole API and MCP server against the real tables and programs, on port 8411. It works in the first company in the list. If there is a second one, it also checks that the two stay apart. It removes the users and roles it makes, and puts the settings back, but its orders, invoices, bills and entries stay, with "API TEST" as their reference.
