function decodeEntities(html) {
  // Preserve literal NUL and CR, which HTML parsing otherwise normalizes.
  return String(html).split('\u0000').map((part) => {
    if (!part.includes('&')) return part;
    entityTextDecoder ??= document.createElement('textarea');
    // Parse character references in a text-only context. No literal tag opener
    // reaches the parser, including a textarea closing tag.
    entityTextDecoder.innerHTML = part.replace(/[<\r]/g, (char) =>
      char === '<' ? '&lt;' : '&#13;'
    );
    return entityTextDecoder.textContent;
  }).join('\u0000');
}
