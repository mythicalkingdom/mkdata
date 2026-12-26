#!/usr/bin/env -S python3 -I
"""The sample shop: invented data from a fixed seed, so that every copy is the same.

  tools/mkshop.py --inc src/shopdata.inc    the small part that is compiled into mkdata (for TMemSource)
  tools/mkshop.py --sql shop.sql            SQL for SQLite (M2 makes the full file from it); --full for the large one
  tools/mkshop.py --sql shop.sql --dialect pg|maria    the same for PostgreSQL or MariaDB
"""
import argparse
import datetime
import random

# A column: name, kind (i integer, s text, d date, m money, b boolean), flags, comment.
# Flags: k primary key, n not null, u unique, >table.column a declared foreign key.
SCHEMA = [
    ('regions', 'Sales regions', [
        ('id', 'i', 'kn', ''), ('name', 's', 'nu', ''), ('manager_id', 'i', '>employees.id', 'who looks after the region')]),
    ('employees', 'People who work for the shop', [
        ('id', 'i', 'kn', ''), ('name', 's', 'n', ''), ('manager_id', 'i', '>employees.id', 'empty for the owner')]),
    ('customers', 'Who buys from us', [
        ('id', 'i', 'kn', ''), ('name', 's', 'n', ''), ('region_id', 'i', '>regions.id', ''),
        ('phone', 's', '', 'office number'), ('since', 'd', '', 'first order'), ('notes', 's', '', '')]),
    ('addresses', 'Where bills and goods go', [
        ('id', 'i', 'kn', ''), ('customer_id', 'i', 'n>customers.id', ''), ('street', 's', 'n', ''), ('city', 's', 'n', '')]),
    ('orders', 'One row for each order', [
        ('id', 'i', 'kn', ''), ('ordered', 'd', 'n', ''), ('customer_id', 'i', '>customers.id', 'empty for cash sales'),
        ('total', 'm', 'n', ''), ('paid', 'b', 'n', ''), ('billing_address_id', 'i', '>addresses.id', ''),
        ('shipping_address_id', 'i', '>addresses.id', ''), ('note', 's', '', '')]),
    ('suppliers', 'Who we buy from', [
        ('id', 'i', 'kn', ''), ('code', 's', 'nu', ''), ('name', 's', 'n', '')]),
    ('products', 'What we sell', [
        ('id', 'i', 'kn', ''), ('name', 's', 'n', ''), ('supplier_code', 's', '', ''), ('price', 'm', 'n', '')]),
    ('order_lines', 'The products of an order', [
        ('id', 'i', 'kn', ''), ('order_id', 'i', 'n>orders.id', ''), ('product_id', 'i', 'n>products.id', ''),
        ('quantity', 'i', 'n', ''), ('price', 'm', 'n', 'price of one at the time')]),
    ('payments', '', [
        ('id', 'i', 'kn', ''), ('order_no', 'i', '', ''), ('paid_on', 'd', 'n', ''), ('amount', 'm', 'n', '')]),
    ('deliveries', '', [
        ('id', 'i', 'kn', ''), ('ref', 'i', '', ''), ('delivered', 'd', 'n', '')]),
    ('returns', '', [
        ('id', 'i', 'kn', ''), ('code', 's', 'n', 'why it came back'), ('returned', 'd', 'n', '')]),
    ('log', 'What the till wrote down', [
        ('at', 'd', 'n', ''), ('message', 's', 'n', '')]),
]
CHECKS = {'order_lines': ['quantity > 0'], 'products': ['price >= 0']}
TRIGGERS = {'orders': ['orders_total: after a change of order_lines, adds up the total']}
INDEXES = {'customers': ['region_id'], 'orders': ['customer_id', 'ordered'], 'addresses': ['customer_id']}
VIEW = ('stock_value', 'select s.name as supplier, count(*) as products, sum(p.price) as value '
                       'from products p join suppliers s on s.code = p.supplier_code group by s.name')

FIRST = ['Birch', 'Ames', 'Cole', 'Dunmore', 'Elder', 'Fenwick', 'Garnet', 'Hollis', 'Ibsen', 'Juniper', 'Kestrel',
         'Larkin', 'Morrow', 'Nettle', 'Orchard', 'Pemberton', 'Quill', 'Rowan', 'Sable', 'Thorne', 'Umber', 'Vale',
         'Wren', 'Yarrow']
LAST = ['Ltd', '& Sons', 'Bakery', 'Garage', 'Hardware', 'Studio', 'Farm', 'Books', 'Cafe', 'Nursery']
PEOPLE = ['Lee', 'Sam Ortiz', 'Robin Hale', 'Kim Novak', 'Alex Brandt', 'Jo Marsh', 'Max Berg', 'Ira Stone']
GOODS = ['bolt', 'hinge', 'bracket', 'washer', 'rope', 'lamp', 'brush', 'bucket', 'glue', 'tape', 'clamp', 'hook']
SIZES = ['small', 'medium', 'large', 'long', 'brass', 'steel']


def build(full):
    r = random.Random(1225)
    n_cust, n_ord = (2000, 20000) if full else (160, 700)
    t = {name: [] for name, _, _ in SCHEMA}
    day = datetime.date(2026, 12, 22)

    def date(back):
        return (day - datetime.timedelta(days=back)).isoformat()

    def money(cents):
        return '%d.%02d' % divmod(cents, 100)

    for i, name in enumerate(PEOPLE, 1):
        t['employees'].append([i, name, None if i == 1 else 1 if i < 5 else r.randint(2, 4)])
    for i, name in enumerate(['north', 'south', 'west', 'east'], 1):
        t['regions'].append([i, name, i])                 # Lee looks after the north
    used = set()
    for i in range(n_cust):
        cid = 101 + i
        name = FIRST[i % len(FIRST)] + ' ' + LAST[(i // len(FIRST) + i) % len(LAST)]
        if cid == 101:
            name = 'Ames & Sons'
        if cid == 102:
            name = 'Birch Ltd'
        base, k = name, 2
        while name in used:
            name, k = '%s %d' % (base, k), k + 1
        used.add(name)
        region = None if r.random() < 0.02 else r.choice([1, 1, 2, 2, 2, 3, 4])
        phone = None if cid == 102 or r.random() < 0.05 else '555-%04d' % r.randint(0, 9999)
        notes = 'Prefers deliveries before noon. Ring the side door, and ask for the person at the desk.' if cid == 102 else None
        t['customers'].append([cid, name, region, phone, date(r.randint(200, 2800)), notes])
    for c in t['customers']:
        for _ in range(1 + (c[0] % 5 == 0)):
            t['addresses'].append([len(t['addresses']) + 1, c[0], '%d %s Street' % (r.randint(1, 120), r.choice(FIRST)),
                                   r.choice(['Ashford', 'Brookfield', 'Clayton', 'Denby'])])
    for i, code in enumerate(['AC', 'BR', 'CD', 'DX', 'EM'], 1):
        t['suppliers'].append([i, code, FIRST[i + 8] + ' Supply'])
    for i in range(60):
        t['products'].append([i + 1, '%s %s' % (SIZES[i % 6], GOODS[(i // 6 + i) % 12]),
                              r.choice(['AC', 'BR', 'CD', 'DX', 'EM']), money(r.randint(40, 4000))])
    addr = {}
    for a in t['addresses']:
        addr.setdefault(a[1], []).append(a[0])
    buyers = [c[0] for c in t['customers'] if c[0] % 11 != 0]          # some have no orders
    first_id = 5012 - n_ord + 1
    for i in range(n_ord):
        oid = first_id + i
        back = (n_ord - 1 - i) * 900 // n_ord
        cust = None if r.random() < 0.02 else r.choice(buyers)
        if oid % 47 == 0:
            cust = 102
        if oid == 5012:
            cust = 102
        if oid == 5009:
            cust = 101
        lines = []
        for _ in range(r.choice([1, 2, 2, 3, 3, 4])):
            p = r.choice(t['products'])
            lines.append([0, oid, p[0], r.randint(1, 12), p[3]])
        total = sum(line[3] * round(float(line[4]) * 100) for line in lines)
        for line in lines:
            line[0] = len(t['order_lines']) + 1
            t['order_lines'].append(line)
        paid = back > 20 and r.random() < 0.98 or oid < 4960 and r.random() < 0.9
        bill = addr[cust][0] if cust else None
        ship = addr[cust][-1] if cust else None
        t['orders'].append([oid, date(back), cust, money(total), 1 if paid else 0, bill, ship,
                            'call first' if r.random() < 0.03 else None])
        if paid:
            no = oid if r.random() > 0.002 else oid + 100000          # a few point at no order
            t['payments'].append([len(t['payments']) + 1, no, date(max(0, back - r.randint(0, 15))), money(total)])
            t['deliveries'].append([len(t['deliveries']) + 1, oid, date(max(0, back - r.randint(0, 9)))])
    t['payments'][3][1] = 900001
    t['payments'][7][1] = 900002
    for i in range(30):
        t['returns'].append([i + 1, r.choice(['XB', 'XW', 'XL']), date(r.randint(0, 300))])   # like suppliers.code, but not it
    for i in range(12):
        t['log'].append([date(11 - i), r.choice(['till opened', 'till closed', 'drawer counted'])])
    return t


def field(v):
    return '\\N' if v is None else str(v)


def inc_lines(t):
    for name, comment, cols in SCHEMA:
        yield 'T\t%s\t%s' % (name, comment)
        for c in cols:
            yield 'C\t%s\t%s\t%s\t%s' % c
        for x in INDEXES.get(name, []):
            yield 'I\t' + x
        for x in CHECKS.get(name, []):
            yield 'K\t' + x
        for x in TRIGGERS.get(name, []):
            yield 'G\t' + x
        for row in t[name]:
            yield 'R\t' + '\t'.join(field(v) for v in row)
    # the view, with its rows already worked out
    yield 'V\t%s\t%s' % VIEW
    for c in (('supplier', 's'), ('products', 'i'), ('value', 'm')):
        yield 'C\t%s\t%s\t\t' % c
    for sid, code, sname in t['suppliers']:
        own = [p for p in t['products'] if p[2] == code]
        yield 'R\t%s\t%d\t%.2f' % (sname, len(own), sum(float(p[3]) for p in own))


def pascal(s):
    return "'" + s.replace("'", "''").replace('\t', "'#9'") + "'"


def write_inc(path, t):
    lines = [pascal(x) for x in inc_lines(t)]
    with open(path, 'w', encoding='utf-8') as f:
        f.write('{ made by tools/mkshop.py --inc; do not edit }\n')
        f.write('const\n  ShopLines: array[0..%d] of string = (\n' % (len(lines) - 1))
        f.write(',\n'.join('    ' + x for x in lines))
        f.write(');\n')


def write_sql(path, t, dialect='sqlite'):
    types = {'i': 'integer', 's': 'text', 'd': 'date', 'm': 'numeric(12,2)', 'b': 'boolean'}
    if dialect == 'maria':      # a unique or indexed text column needs a length there
        types['s'] = 'varchar(500)'
    with open(path, 'w', encoding='utf-8') as f:
        if dialect == 'maria':  # names in double quotes, and a backslash is a backslash, as in the other two
            f.write("set sql_mode = 'ANSI_QUOTES,NO_BACKSLASH_ESCAPES';\n")
        f.write('begin;\n')
        said = lambda s: "'%s'" % s.replace("'", "''")
        later = []      # a server wants the other table there first: the foreign keys are added at the end
        for name, about, cols in SCHEMA:
            defs = []
            for cname, kind, flags, comment in cols:
                flag, _, ref = flags.partition('>')
                d = '"%s" %s' % (cname, types[kind])
                d += ' primary key' if 'k' in flag else ''
                d += ' not null' if 'n' in flag else ''
                d += ' unique' if 'u' in flag else ''
                if comment and dialect == 'pg':
                    later.append('comment on column "%s"."%s" is %s;\n' % (name, cname, said(comment)))
                if comment and dialect == 'maria':
                    d += ' comment %s' % said(comment)
                if ref:
                    if dialect != 'sqlite':
                        later.append('alter table "%s" add foreign key ("%s") references "%s"("%s");\n' % ((name, cname) + tuple(ref.split('.'))))
                    else:
                        d += ' references "%s"("%s")' % tuple(ref.split('.'))
                defs.append(d)
            defs += ['check (%s)' % c for c in CHECKS.get(name, [])]
            options = ''
            if about and dialect == 'pg':
                later.append('comment on table "%s" is %s;\n' % (name, said(about)))
            if about and dialect == 'maria':
                options = ' comment %s' % said(about)
            f.write('create table "%s" (%s)%s;\n' % (name, ', '.join(defs), options))
            for x in INDEXES.get(name, []):
                f.write('create index "%s_%s" on "%s"("%s");\n' % (name, x, name, x))
            for row in t[name]:
                values = ['null' if v is None else ('true' if v else 'false') if kind == 'b' and dialect == 'pg'
                          else str(v) if isinstance(v, int) else "'%s'" % v.replace("'", "''")
                          for v, (_, kind, _, _) in zip(row, cols)]
                f.write('insert into "%s" values (%s);\n' % (name, ', '.join(values)))
        f.write(''.join(later))
        f.write('create view "%s" as %s;\ncommit;\n' % VIEW)


if __name__ == '__main__':
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--inc')
    ap.add_argument('--sql')
    ap.add_argument('--full', action='store_true')
    ap.add_argument('--dialect', choices=['sqlite', 'pg', 'maria'], default='sqlite')
    a = ap.parse_args()
    if a.inc:
        write_inc(a.inc, build(False))
    if a.sql:
        write_sql(a.sql, build(a.full), a.dialect)
