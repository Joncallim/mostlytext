#!/usr/bin/env python3
"""Recheck scoped operation and copied-docstring probes in the Heap port."""

import argparse
import hashlib
import json
from pathlib import Path
import re

HEAP_COMPARE = {
    'heappush': (
        ('heap.append(item)', '_siftdown(heap, 0, len(heap)-1)'),
        ('array.push(item)', '_siftdown(array, 0, array.length - 1, cmp)')),
    'heappop': (
        ('lastelt = heap.pop()', 'returnitem = heap[0]', 'heap[0] = lastelt', '_siftup(heap, 0)'),
        ('lastelt = array.pop()', 'returnitem = array[0]', 'array[0] = lastelt', '_siftup(array, 0, cmp)')),
    'heapreplace': (
        ('returnitem = heap[0]', 'heap[0] = item', '_siftup(heap, 0)', 'return returnitem'),
        ('returnitem = array[0]', 'array[0] = item', '_siftup(array, 0, cmp)', '\n  returnitem')),
    'heappushpop': (
        ('if heap and cmp_lt(heap[0], item):', 'item, heap[0] = heap[0], item', '_siftup(heap, 0)'),
        ('if array.length and cmp(array[0], item) < 0', '[item, array[0]] = [array[0], item]', '_siftup(array, 0, cmp)')),
    'heapify': (
        ('reversed(xrange(n//2))', '_siftup(x, i)'),
        ('[0...floor(array.length / 2)].reverse()', '_siftup(array, i, cmp)')),
    '_siftdown': (
        ('newitem = heap[pos]', 'while pos > startpos:', 'parentpos = (pos - 1) >> 1',
         'parent = heap[parentpos]', 'heap[pos] = parent', 'pos = parentpos', 'heap[pos] = newitem'),
        ('newitem = array[pos]', 'while pos > startpos', 'parentpos = (pos - 1) >> 1',
         'parent = array[parentpos]', 'array[pos] = parent', 'pos = parentpos', 'array[pos] = newitem')),
    '_siftup': (
        ('endpos = len(heap)', 'startpos = pos', 'newitem = heap[pos]', 'childpos = 2*pos + 1',
         'rightpos = childpos + 1', 'heap[pos] = heap[childpos]', 'pos = childpos', 'heap[pos] = newitem',
         '_siftdown(heap, startpos, pos)'),
        ('endpos = array.length', 'startpos = pos', 'newitem = array[pos]', 'childpos = 2 * pos + 1',
         'rightpos = childpos + 1', 'array[pos] = array[childpos]', 'pos = childpos', 'array[pos] = newitem',
         '_siftdown(array, startpos, pos, cmp)')),
}
BISECT_COMPARE = (
    ('if lo < 0:', 'while lo < hi:', 'mid = (lo+hi)//2', 'if x < a[mid]:', 'hi = mid', 'lo = mid+1'),
    ('if lo < 0', 'while lo < hi', 'mid = floor((lo + hi) / 2)', 'if cmp(x, a[mid]) < 0',
     'hi = mid', 'lo = mid + 1'),
)
DOC_TEXT = 'Insert item x in list a, and keep it sorted assuming a is sorted.'


def sequences(body, probes):
    start = 0
    for value in probes:
        position = body.find(value, start)
        if position < 0:
            raise ValueError(f"Missing ordered probe {value!r} in {body.splitlines()[0]}")
        start = position + len(value)


def definition(text, name, python):
    head = r'^def '+name+r'\(' if python else r'^'+name+r' = '
    match = re.search(head+r'.*\n(?:^[ \t].*\n|^\n)+', text, re.M)
    if not match:
        raise ValueError('Source definition changed: ' + name)
    return match[0]


def main():
    p = argparse.ArgumentParser(description=__doc__)
    for name in ('coffee','heapq','bisect'):
        p.add_argument(name,type=Path)
    args = p.parse_args()
    coffee,heapq,bisect = [getattr(args,name).read_bytes() for name in ('coffee','heapq','bisect')]
    co,he,bi = coffee.decode(),heapq.decode('latin-1'),bisect.decode()
    results = []
    for name,(original,translated) in HEAP_COMPARE.items():
        sequences(definition(he,name,True), original)
        sequences(definition(co,name,False), translated)
        results.append(name)
    for body,name,is_python,probes in ((bi,'insort_right',True,BISECT_COMPARE[0]),
                                        (co,'insort',False,BISECT_COMPARE[1])):
        sequences(definition(body,name,is_python),probes)
        if DOC_TEXT not in body:
            raise ValueError('Insort docstring lineage probe differs')
    print(json.dumps({'input_sha256':{name:hashlib.sha256(value).hexdigest()
          for name,value in {'coffee':coffee,'heapq':heapq,'bisect':bisect}.items()},
          'ordered_heapq_probes':results,'bisect_probe':'insort_right','sharedDocstring':True},indent=2))


if __name__=='__main__':
    main()
