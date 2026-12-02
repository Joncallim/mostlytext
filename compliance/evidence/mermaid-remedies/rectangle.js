function intersectRectangle(rect, point, allowCenter) {
  const dx = point.x - rect.x;
  const dy = point.y - rect.y;
  const halfWidth = rect.width / 2;
  const halfHeight = rect.height / 2;
  if (allowCenter && dx === 0 && (dy === 0 || halfWidth === 0)) {
    return {x: rect.x + halfWidth, y: rect.y};
  }
  if (!allowCenter && !dx && !dy) {
    throw new Error('Not possible to find intersection inside of the rectangle');
  }
  const xTime = dx === 0 ? Infinity : halfWidth / Math.abs(dx);
  const yTime = dy === 0 ? Infinity : halfHeight / Math.abs(dy);
  if (xTime <= yTime) {
    return {x: rect.x + Math.sign(dx) * halfWidth, y: rect.y + xTime * dy};
  }
  return {x: rect.x + yTime * dx, y: rect.y + Math.sign(dy) * halfHeight};
}
