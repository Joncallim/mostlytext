class Namespace {
  endGroup() {
    if (this.undefStack.length === 0) {
      throw new ParseError('Unbalanced namespace destruction: attempt to pop global namespace; please report this as a bug');
    }
    const undefs = this.undefStack.pop();
    for (const key of Object.keys(undefs)) {
      if (undefs[key] == null) delete this.current[key];
      else this.current[key] = undefs[key];
    }
  }

  endGroups() {
    while (this.undefStack.length > 0) this.endGroup();
  }

  has(name) {
    return Object.prototype.hasOwnProperty.call(this.current, name) ||
      Object.prototype.hasOwnProperty.call(this.builtins, name);
  }

  get(name) {
    if (Object.prototype.hasOwnProperty.call(this.current, name)) return this.current[name];
    if (Object.prototype.hasOwnProperty.call(this.builtins, name)) return this.builtins[name];
    return undefined;
  }

  set(name, value, global = false) {
    if (global) {
      for (let i = 0; i < this.undefStack.length; i++) delete this.undefStack[i][name];
      if (this.undefStack.length > 0) this.undefStack[this.undefStack.length - 1][name] = value;
    } else {
      const top = this.undefStack[this.undefStack.length - 1];
      if (top && !Object.prototype.hasOwnProperty.call(top, name)) {
        top[name] = Object.prototype.hasOwnProperty.call(this.current, name) ? this.current[name] : undefined;
      }
    }
    if (value == null) delete this.current[name];
    else this.current[name] = value;
  }
}
