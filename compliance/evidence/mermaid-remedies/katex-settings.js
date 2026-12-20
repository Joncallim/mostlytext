function getDefaultValue(schema) {
  if (Object.prototype.hasOwnProperty.call(schema, 'default') && schema.default !== undefined) {
    return schema.default;
  }
  const type = Array.isArray(schema.type) ? schema.type[0] : schema.type;
  return getImplicitDefault(type);
}

function applySetting(target, prop, options, schema) {
  const optionValue = Object.prototype.hasOwnProperty.call(options, prop) ? options[prop] : undefined;
  const processor = Object.prototype.hasOwnProperty.call(schema, 'processor') ? schema.processor : undefined;
  target[prop] = optionValue !== undefined
    ? (processor ? processor(optionValue) : optionValue)
    : getDefaultValue(schema);
}
