**free
// Keel: what service program KLARCHS offers: archiving, instead of
// deleting.  An archived record is left out of lists, but still counts in
// the stock and the books, and can be brought back.  Copy KLCOMM_H first.
//
// Kind is customers, vendors, items, moves, accounts, orders, shipments,
// invoices, credits, pos, receipts, bills, work, entries or units.

// May this be archived (or brought back) now, by this user?
dcl-pr arch_check likeds(result_t);
  kind    varchar(10) const;
  id      int(10) value;
  archive ind value;
end-pr;

// Do it
dcl-pr arch_set likeds(result_t);
  kind    varchar(10) const;
  id      int(10) value;
  archive ind value;
end-pr;
