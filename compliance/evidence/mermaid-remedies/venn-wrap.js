function wrapVennLabels(circles, labeller) {
  return function (data) {
    const text = this;
    const label = labeller(data) || "";
    const words = label.split(/\s+/);
    const width = circles[data.sets[0]].radius || 50;
    const minimum = (label.length + words.length) / 3;
    const createSpan = () => text.ownerDocument.createElementNS(text.namespaceURI, "tspan");
    const probe = createSpan();
    text.replaceChildren(probe);

    // Measure candidate runs in one probe, then emit the final lines.
    const lines = [];
    let start = 0;
    let end = 1;
    for (; end < words.length && words[end]; end++) {
      const candidate = words.slice(start, end + 1).join(" ");
      if (candidate.length <= minimum) continue;
      probe.textContent = candidate;
      if (probe.getComputedTextLength() > width) {
        lines.push(words.slice(start, end).join(" "));
        start = end;
      }
    }
    lines.push(words.slice(start, end).join(" "));

    const x = text.getAttribute("x");
    const y = text.getAttribute("y");
    const lineHeight = 1.1;
    const baseline = 0.35 - ((lines.length - 1) * lineHeight) / 2;
    for (const [index, line] of lines.entries()) {
      const span = index === 0 ? probe : createSpan();
      span.textContent = line;
      span.setAttribute("x", x);
      span.setAttribute("y", y);
      span.setAttribute("dy", `${baseline + index * lineHeight}em`);
      if (index > 0) text.append(span);
    }
  };
}
