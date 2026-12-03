var F3,Mge=F(()=>{
  "use strict";
  const queuesByEntry = new WeakMap();

  F3 = class {
    static { s(this, "List"); }

    constructor() {
      this.entries = new Set();
      this.pending = this.entries.values();
    }

    enqueue(entry) {
      queuesByEntry.get(entry)?.entries.delete(entry);
      this.entries.add(entry);
      queuesByEntry.set(entry, this);
    }

    dequeue() {
      // Do not advance an empty iterator. Refilled buckets append new entries.
      if (this.entries.size === 0) {
        return undefined;
      }

      const entry = this.pending.next().value;
      this.entries.delete(entry);
      queuesByEntry.delete(entry);
      return entry;
    }

    toString() {
      return "[" + Array.from(this.entries, entry => JSON.stringify(entry)).join(", ") + "]";
    }
  };
});
