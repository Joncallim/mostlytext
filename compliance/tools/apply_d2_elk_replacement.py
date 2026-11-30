#!/usr/bin/env python3
"""Apply the verified ELK worker and matching loader changes to pinned D2 source."""

import argparse
import gzip
import hashlib
from pathlib import Path

EVIDENCE = Path('compliance/evidence/d2-elk-replacement')
RAW_HASH = '9cfdc0f2318b646b7e37f7bb96c961ceacf57e882b85ee9489bdaf52b6417469'
WORKER_HASH = 'a0365d9d1e37bbbaa42226a012d91eea38ecc64bdcbeda1b67275e4ba948c394'
WORKER = 'd2layouts/d2elklayout/elk.js'
SETUP = 'd2layouts/d2elklayout/setup.js'
LOADER_DIR = 'd2js/js/src/'
BEFORE = b'typeof globalThis.ELK === "undefined"'
AFTER = b'typeof globalThis.elkLayoutSync === "undefined"'
INPUTS = {
    WORKER: 'a297b92da4a257b95c129cc1d8cfb379e2c89bcd4442af90ac06fdd2b1e220b4',
    SETUP: 'f61eed4769932305445578c29a3e45d5f1232c1baca63b39a81101743d702aab',
    LOADER_DIR + 'worker.browser.js': '6ff9b2e4adb6bc9fd8b9e88a3e2c9c0ba143ae5d426960c34ce62fdb3f6aaf25',
    LOADER_DIR + 'worker.js': 'fbca78c96c05cf0197e14f2db2fad3806ef4c3b2a1b60c57496dcdc3c25cc13e',
    LOADER_DIR + 'worker.node.js': 'fbca78c96c05cf0197e14f2db2fad3806ef4c3b2a1b60c57496dcdc3c25cc13e',
}
PREFIX = b'''// Controlled ELK worker generated from Java source under EPL-2.0.
(function (root) {
  "use strict";
  // Expose the pinned worker's CommonJS fake-worker path in each D2 realm.
  var window = root;
  var self;
  var module = { exports: {} };
  var exports = module.exports;
'''
SETUP_BYTES = b'// The controlled ELK adapter registers its layout algorithms synchronously.\n'


def sha(body):
    return hashlib.sha256(body).hexdigest()


def assemble_worker(evidence, compiled=None):
    if compiled is None:
        with gzip.open(evidence / 'elk-worker.js.gz', 'rb') as packed:
            compiled = packed.read(1_509_334)
    if len(compiled) != 1_509_333 or sha(compiled) != RAW_HASH:
        raise ValueError('Unexpected compiled ELK worker bytes')
    wrapped = PREFIX + compiled + b'\n' + (evidence / 'sync-adapter.js').read_bytes()
    if sha(wrapped) != WORKER_HASH:
        raise ValueError('Unexpected ELK worker adapter')
    return wrapped


def replacements(evidence, read_file):
    changes = {}
    for name, expected in INPUTS.items():
        body = read_file(name)
        if sha(body) != expected:
            raise ValueError('Unexpected pinned D2 ELK source: ' + name)
        if name.startswith(LOADER_DIR):
            if body.count(BEFORE) != 1:
                raise ValueError('Expected one historical ELK load guard: ' + name)
            changes[name] = body.replace(BEFORE, AFTER)
    changes[WORKER] = assemble_worker(evidence)
    changes[SETUP] = SETUP_BYTES
    return changes


def apply(evidence, source):
    source = source.resolve(strict=True)

    def read_file(name):
        path = source / name
        if path.resolve(strict=True) != path or not path.is_file():
            raise ValueError('ELK input is not an ordinary source member: ' + name)
        return path.read_bytes()

    for name, body in replacements(evidence, read_file).items():
        (source / name).write_bytes(body)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('--evidence', required=True, type=Path)
    args = parser.parse_args()
    apply(args.evidence, args.source)
