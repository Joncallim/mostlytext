function drawPreparedCorner(context, corner) {
  if (corner.radius > 0) {
    context.arc(corner.cx, corner.cy, corner.radius,
      corner.startAngle, corner.endAngle, corner.counterClockwise);
  } else {
    context.lineTo(corner.cx, corner.cy);
  }
}

function prepareCorner(previous, vertex, following, radiusLimit, trueRadius = true) {
  const { x, y } = vertex;
  const sharp = {
    cx: x, cy: y, radius: 0, startX: x, startY: y, stopX: x, stopY: y,
    startAngle: undefined, endAngle: undefined, counterClockwise: undefined,
  };
  const requested = vertex.radius === undefined ? radiusLimit : vertex.radius;
  if (!(radiusLimit > 0 && requested > 0 && Number.isFinite(requested))) return sharp;

  const incomingX = previous.x - x;
  const incomingY = previous.y - y;
  const outgoingX = following.x - x;
  const outgoingY = following.y - y;
  const before = Math.hypot(incomingX, incomingY);
  const after = Math.hypot(outgoingX, outgoingY);
  if (!(before > 0 && after > 0 && Number.isFinite(before) && Number.isFinite(after))) {
    return sharp;
  }

  const ax = incomingX / before;
  const ay = incomingY / before;
  const bx = outgoingX / after;
  const by = outgoingY / after;
  const orientation = ax * by - ay * bx;
  if (Math.abs(orientation) < 1e-6) return sharp;

  // The two unit vectors bound the angle at the vertex. The half-angle
  // gives the right triangle from the vertex to either tangent point.
  const cosine = Math.max(-1, Math.min(1, ax * bx + ay * by));
  const sineHalf = Math.sqrt((1 - cosine) / 2);
  const cosineHalf = Math.sqrt((1 + cosine) / 2);
  const tangentHalf = sineHalf / cosineHalf;
  const run = Math.min(before / 2, after / 2, trueRadius ? requested / tangentHalf : requested);
  const radius = run * tangentHalf;
  if (!(radius > 0 && Number.isFinite(radius))) return sharp;

  const bisectorX = ax + bx;
  const bisectorY = ay + by;
  const centerFactor = radius / (2 * cosineHalf * sineHalf);
  const cx = x + bisectorX * centerFactor;
  const cy = y + bisectorY * centerFactor;
  if (!Number.isFinite(cx) || !Number.isFinite(cy)) return sharp;

  const startX = x + run * ax;
  const startY = y + run * ay;
  const stopX = x + run * bx;
  const stopY = y + run * by;
  return {
    cx, cy, radius, startX, startY, stopX, stopY,
    startAngle: Math.atan2(startY - cy, startX - cx),
    endAngle: Math.atan2(stopY - cy, stopX - cx),
    counterClockwise: orientation > 0,
  };
}
