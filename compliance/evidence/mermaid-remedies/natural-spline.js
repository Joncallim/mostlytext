function naturalControlPoints(knots) {
  const segments = knots.length - 1;
  const curvature = new Float64Array(knots.length);
  const inversePivot = new Float64Array(knots.length);

  // A natural spline has zero curvature at both ends. Matching slopes
  // at interior knots gives a symmetric tridiagonal system for the rest.
  for (let index = 1; index < segments; index++) {
    const previousStep = knots[index] - knots[index - 1];
    const nextStep = knots[index + 1] - knots[index];
    inversePivot[index] = 1 / (4 - inversePivot[index - 1]);
    curvature[index] = (6 * (nextStep - previousStep) - curvature[index - 1]) * inversePivot[index];
  }
  for (let index = segments - 1; index > 0; index--) {
    curvature[index] -= inversePivot[index] * curvature[index + 1];
  }

  // Convert each segment's endpoint derivatives to its two Bézier controls.
  const first = new Array(segments);
  const second = new Array(segments);
  for (let index = 0; index < segments; index++) {
    const step = knots[index + 1] - knots[index];
    const startCurvature = curvature[index];
    const endCurvature = curvature[index + 1];
    const startSlope = step - (2 * startCurvature + endCurvature) / 6;
    const endSlope = step + (startCurvature + 2 * endCurvature) / 6;
    first[index] = knots[index] + startSlope / 3;
    second[index] = knots[index + 1] - endSlope / 3;
  }
  return [first, second];
}
