function uniqueGanttSections(labels) {
  const seen = new Set();
  return labels.filter((label) => {
    // Preserve the grouping of prototype-named sections in the old renderer.
    if (label === '__proto__') return true;
    if (seen.has(label)) return false;
    seen.add(label);
    return true;
  });
}
