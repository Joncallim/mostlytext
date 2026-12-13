const MAX_SEQ_KEY_ITEMS = 20
const MAX_SEQ_KEY_LENGTH = 256

function chargeMergeWork (state) {
  state.totalMergeKeys++

  if (state.maxTotalMergeKeys !== -1 && state.totalMergeKeys > state.maxTotalMergeKeys) {
    throwError(state, 'merge keys exceeded maxTotalMergeKeys (' + state.maxTotalMergeKeys + ')')
  }
}

function mergeMappings (state, destination, source, overridableKeys) {
  if (!common.isObject(source)) {
    throwError(state, 'cannot merge mappings; the provided source object is unacceptable')
  }

  // Count the source mapping itself to bound sequences of empty mappings.
  chargeMergeWork(state)

  const sourceKeys = Object.keys(source)

  for (let index = 0, quantity = sourceKeys.length; index < quantity; index += 1) {
    const key = sourceKeys[index]

    chargeMergeWork(state)

    if (!_hasOwnProperty.call(destination, key)) {
      setProperty(destination, key, source[key])
      overridableKeys[key] = true
    }
  }
}

// Coerce a constructed key into the string identity a `{}` representation uses.
// Bound sequence key expansion through aliases. Returns null for a nested array
// element or a binary key, both of which can explode when stringified.
function normalizeKey (key) {
  if (Array.isArray(key)) {
    let result = ''

    for (let index = 0; index < key.length; index++) {
      if (index === MAX_SEQ_KEY_ITEMS || result.length === MAX_SEQ_KEY_LENGTH) return result + '...'

      let item = key[index]
      if (Array.isArray(item)) return null

      if (index > 0) result += ','
      const remaining = MAX_SEQ_KEY_LENGTH - result.length

      if (item === null || item === undefined) {
        item = ''
      } else if (typeof item === 'object') {
        const cls = _class(item)
        if (cls === '[object Object]') item = '[object Object]'
        else if (cls === '[object Uint8Array]') item = '[Binary]'
      }

      const part = String(item)
      if (part.length > remaining) return result + part.slice(0, remaining) + '...'
      result += part
    }

    return result
  }

  // Avoid calling a plain mapping's own toString property. Timestamps and
  // custom types still use their own conversion.
  if (typeof key === 'object' && key !== null) {
    const cls = _class(key)
    if (cls === '[object Object]') return '[object Object]'
    if (cls === '[object Uint8Array]') return null
  }

  return String(key)
}

function storeMappingPair (state, _result, overridableKeys, keyTag, keyNode, valueNode,
  startLine, startLineStart, startPos) {
  const normalizedKey = normalizeKey(keyNode)
  if (normalizedKey === null) {
    throwError(state, Array.isArray(keyNode)
      ? 'nested arrays are not supported inside keys'
      : 'binary keys are not supported')
  }

  keyNode = normalizedKey

  if (_result === null) {
    _result = {}
  }

  if (keyTag === 'tag:yaml.org,2002:merge') {
    if (Array.isArray(valueNode)) {
      if (valueNode.length > 100) {
        throwError(state, 'abnormal merge sequence size')
      }

      for (let index = 0, quantity = valueNode.length; index < quantity; index += 1) {
        mergeMappings(state, _result, valueNode[index], overridableKeys)
      }
    } else {
      mergeMappings(state, _result, valueNode, overridableKeys)
    }
  } else {
    if (!state.json &&
        !_hasOwnProperty.call(overridableKeys, keyNode) &&
        _hasOwnProperty.call(_result, keyNode)) {
      state.line = startLine || state.line
      state.lineStart = startLineStart || state.lineStart
      state.position = startPos || state.position
      throwError(state, 'duplicated mapping key')
    }

    setProperty(_result, keyNode, valueNode)
    delete overridableKeys[keyNode]
  }

  return _result
}
