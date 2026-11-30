function cubicChordError(points, offset) {
  const start = points[offset];
  const end = points[offset + 3];
  let bound = 0;
  for (let step = 1; step <= 2; step++) {
    const mix = step / 3;
    const chordX = (1 - mix) * start[0] + mix * end[0];
    const chordY = (1 - mix) * start[1] + mix * end[1];
    const x = points[offset + step][0] - chordX;
    const y = points[offset + step][1] - chordY;
    bound = Math.max(bound, x * x + y * y);
  }
  return 9 * bound;
}
