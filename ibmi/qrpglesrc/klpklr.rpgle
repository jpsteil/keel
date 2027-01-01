**free
// Keel: print an order's picking list: what is left to ship, and how much
// is in stock.  It has no prices.  Called from the order screens.
ctl-opt dftactgrp(*no) actgrp('KEEL') option(*srcstmt: *nodebugio)
        bnddir('KEEL');

dcl-f QSYSPRT printer(132) usropn;

/copy QRPGLESRC,KLCOMM_H
/copy QRPGLESRC,KLUSER_H
/copy QRPGLESRC,KLSET_H
/copy QRPGLESRC,KLITEM_H
/copy QRPGLESRC,KLORDR_H

dcl-pi *n;
  id      int(10) const;
  message varchar(76);
  ok      ind;
end-pi;

dcl-ds prtline len(132) qualified;
  text char(132);
end-ds;
dcl-ds order   likeds(order_t);
dcl-ds lines   likeds(ordline_t) dim(40);
dcl-ds item    likeds(item_t);
dcl-ds company likeds(settings_t);
dcl-ds result  likeds(result_t);
dcl-s count int(10);
dcl-s i     int(10);
dcl-s left  packed(13: 3);
dcl-s dashes char(114) inz(*all'-');

*inlr = *on;
ok = *off;
result = order_get(id: order: lines: count);
if result.ok;
  result = set_get(company);
endif;
if result.ok and order.status <> 'O';
  result.ok = *off;
  result.message = 'Only an open order can be picked.';
endif;
if not result.ok;
  message = result.message;
  return;
endif;

open QSYSPRT;
print(company.name);
print('PICKING LIST FOR ORDER ' + %char(id));
print('');
print('Customer:     ' + order.custname);
print('Ordered:      ' + %char(order.orderdate: *iso));
if order.ponumber <> '';
  print('Their number: ' + order.ponumber);
endif;
print('Printed:      ' + %char(%date(): *iso) + ' by ' + user_current());
print('');
row('Item': 'Name': 'To pick': 'In stock': 'Picked');
print(dashes);
for i = 1 to count;
  left = lines(i).qty - lines(i).shipped;
  if left <= 0;
    iter;
  endif;
  result = item_get(lines(i).itemid: item);
  row(lines(i).sku: lines(i).name: %char(left) + ' ' + lines(i).unit:
      %char(item.onhand) + ' ' + item.unit: '________');
  print('');
endfor;
close QSYSPRT;

ok = *on;
message = 'The picking list for order ' + %char(id)
        + ' is in your output queue.';
return;

// ---------------------------------------------------------------
dcl-proc print;
  dcl-pi *n;
    text varchar(132) const;
  end-pi;

  prtline.text = text;
  write QSYSPRT prtline;
end-proc;

dcl-proc row;
  dcl-pi *n;
    sku    varchar(20) const;
    name   varchar(40) const;
    pick   varchar(24) const;
    stock  varchar(24) const;
    picked varchar(10) const;
  end-pi;
  dcl-s a char(22);
  dcl-s b char(42);
  dcl-s c char(22);
  dcl-s d char(18);

  a = sku;
  b = name;
  evalr c = pick;
  evalr d = stock;
  print(a + b + c + d + '    ' + picked);
end-proc;
