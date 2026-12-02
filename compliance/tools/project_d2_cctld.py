#!/usr/bin/env python3
"""Rebuild D2's Go locale country-code flags from pinned Wikidata labels."""

import argparse
from ast import literal_eval
from gzip import decompress
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
import re
from zipfile import ZipFile

TABLE_MEMBER = 'golang.org/x/text@v0.22.0/internal/language/tables.go'
CCTLD_BIT = 0x02


def read_labels(snapshot):
    if snapshot['schema'] != 1 or snapshot['data_licence'] != 'CC0-1.0':
        raise ValueError('Unexpected country-code source snapshot')
    labels = {}
    for row in snapshot['items']:
        label, item = row['label'], row['item']
        if (not re.fullmatch(r'\.[a-z]{2}', label) or label[1:] in labels
                or not re.fullmatch(r'Q[1-9][0-9]*', item) or row['revision'] <= 0):
            raise ValueError('Invalid or duplicate country-code source row')
        labels[label[1:]] = item
    exclusions = snapshot['excluded_from_compatibility_snapshot']
    if not exclusions.keys() <= labels.keys() or not all(exclusions.values()):
        raise ValueError('Invalid historical compatibility exclusions')
    return labels.keys() - exclusions.keys()


def verify_query(snapshot, response):
    raw = decompress(response)
    if sha256(raw).hexdigest() != snapshot['query_response_sha256']:
        raise ValueError('Country-code query response digest differs')
    rows = json.loads(raw)['results']['bindings']
    observed = {(row['label']['value'], row['domain']['value'].rsplit('/', 1)[-1]) for row in rows}
    expected = {(row['label'], row['item']) for row in snapshot['items']}
    if observed != expected:
        raise ValueError('Pinned country-code labels differ from the query capture')


def project(module_zip, snapshot):
    """Replace only ccTLD bits. Preserve Go's ordering and unrelated fields."""
    with ZipFile(BytesIO(module_zip)) as archive:
        original = archive.read(TABLE_MEMBER)
    source = original.decode('utf-8')
    labels = read_labels(snapshot)

    region_index = re.search(r'^const regionISO tag\.Index = (.*?)\n\n', source, re.M | re.S)
    region_offset = re.search(r'^const isoRegionOffset = (\d+)$', source, re.M)
    table = re.search(r'^var regionTypes = \[(\d+)\]uint8\{(.*?)\n\}', source, re.M | re.S)
    if region_index is None or region_offset is None or table is None:
        raise ValueError('Go country-code declarations were not found')
    packed = ''.join(literal_eval(literal) for literal in
                     re.findall(r'"(?:[^"\\]|\\.)*"', region_index[1]))
    if len(packed) % 4 or packed[-4:] != '\xff' * 4:
        raise ValueError('Unexpected Go country-code index')
    regions = [packed[index:index + 2].lower() for index in range(0, len(packed) - 4, 4)]
    offset = int(region_offset[1])
    if len(regions) + offset != int(table[1]) or not labels <= set(regions):
        raise ValueError('Country-code labels do not fit the Go table')

    values = iter([False] * offset + [region in labels for region in regions])
    # Entry-range comments are part of the emitted source, not table values.
    fields = list(re.finditer(r'//[^\n]*|0x[0-9a-f]{2}', table[2]))
    if sum(field[0].startswith('0x') for field in fields) != int(table[1]):
        raise ValueError('Unexpected Go region table value count')

    def update(match):
        if match[0].startswith('//'):
            return match[0]
        old_value = int(match[0], 16)
        return f'0x{(old_value & ~CCTLD_BIT) | (CCTLD_BIT if next(values) else 0):02x}'

    new_table = re.sub(r'//[^\n]*|0x[0-9a-f]{2}', update, table[2])
    projected = source[:table.start(2)] + new_table + source[table.end(2):]
    return original, projected.encode('utf-8')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('go_module_zip', type=Path)
    parser.add_argument('snapshot', type=Path)
    parser.add_argument('--output', type=Path)
    parser.add_argument('--generator-fixture', type=Path)
    args = parser.parse_args()
    snapshot = json.loads(args.snapshot.read_bytes())
    verify_query(snapshot, args.snapshot.with_name(snapshot['query_response_file']).read_bytes())
    original, projected = project(args.go_module_zip.read_bytes(), snapshot)
    if projected != original:
        raise SystemExit('Projected country-code table differs from the pinned Go table.')
    if args.output:
        with args.output.open('xb') as handle:
            handle.write(projected)
    if args.generator_fixture:
        labels = sorted(read_labels(snapshot))
        with args.generator_fixture.open('x', encoding='ascii') as handle:
            for label in labels:
                handle.write(f'<a href="/domains/root/db/{label}.html">{label}</a>\n')
    print('Exact Go table reproduced from the CC0 country-code labels.')


if __name__ == '__main__':
    main()
