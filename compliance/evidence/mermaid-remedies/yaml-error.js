class YAMLException extends Error {
  constructor(reason, mark) {
    super(formatError({ reason, mark }, false));
    this.name = 'YAMLException';
    this.reason = reason;
    this.mark = mark;
    Object.defineProperty(this, 'message', { enumerable: true });
    if (typeof this.stack !== 'string') this.stack = '';
  }

  toString(compact) {
    return `${this.name}: ${formatError(this, compact)}`;
  }
}
