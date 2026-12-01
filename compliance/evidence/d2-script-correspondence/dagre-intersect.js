/**
 * Follow the ray from the box centre to the first crossed slab boundary.
 * Place the hit exactly on that boundary, including zero-area boxes.
 */
function intersectRect(rect, sample) {
  const dx = sample.x - rect.x;
  const dy = sample.y - rect.y;
  if (dx === 0 && dy === 0) {
    throw new Error('Not possible to find intersection inside of the rectangle');
  }
  const halfWidth = rect.width / 2;
  const halfHeight = rect.height / 2;
  const xTime = dx === 0 ? Infinity : halfWidth / Math.abs(dx);
  const yTime = dy === 0 ? Infinity : halfHeight / Math.abs(dy);
  if (xTime <= yTime) {
    return {x: rect.x + Math.sign(dx) * halfWidth, y: rect.y + xTime * dy};
  }
  return {x: rect.x + yTime * dx, y: rect.y + Math.sign(dy) * halfHeight};
}
