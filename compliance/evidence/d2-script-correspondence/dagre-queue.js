5:[function(require,module,exports){
"use strict";

const queuesByEntry = new WeakMap();

module.exports = class List {
  constructor() {
    this.entries = new Set();
    this.pending = this.entries.values();
  }

  enqueue(entry) {
    const previous = queuesByEntry.get(entry);
    if (previous) previous.entries.delete(entry);
    this.entries.add(entry);
    queuesByEntry.set(entry, this);
  }

  dequeue() {
    if (this.entries.size === 0) return undefined;
    const entry = this.pending.next().value;
    this.entries.delete(entry);
    queuesByEntry.delete(entry);
    return entry;
  }

  toString() {
    return "[" + Array.from(this.entries, entry =>
      JSON.stringify(entry, (key, value) => key === "_next" || key === "_prev" ? undefined : value)
    ).join(", ") + "]";
  }
};
},{}],
