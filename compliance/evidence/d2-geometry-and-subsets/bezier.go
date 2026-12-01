package geo

import (
	"math"
	"sort"
)

const PRECISION = 0.0001

type BezierCurve struct {
	control []Point
}

func NewBezierCurve(points []*Point) *BezierCurve {
	control := make([]Point, len(points))
	for i, point := range points {
		control[i] = *point
	}
	return &BezierCurve{control: control}
}

func (curve BezierCurve) Intersections(segment Segment) []*Point {
	control := curve.control
	return ComputeIntersections(
		[]float64{control[0].X, control[1].X, control[2].X, control[3].X},
		[]float64{control[0].Y, control[1].Y, control[2].Y, control[3].Y},
		[]float64{segment.Start.X, segment.End.X}, []float64{segment.Start.Y, segment.End.Y},
	)
}

// At evaluates the curve by repeated interpolation between adjacent controls.
func (curve BezierCurve) At(t float64) *Point {
	var small [4]Point
	work := small[:]
	if len(curve.control) > len(work) {
		work = make([]Point, len(curve.control))
	}
	work = work[:len(curve.control)]
	copy(work, curve.control)
	for n := len(work) - 1; n > 0; n-- {
		for i := 0; i < n; i++ {
			work[i].X = blend(work[i].X, work[i+1].X, t)
			work[i].Y = blend(work[i].Y, work[i+1].Y, t)
		}
	}
	return NewPoint(work[0].X, work[0].Y)
}

func blend(start, end, t float64) float64 {
	return (1-t)*start + t*end
}

func evaluateCubic(control []float64, t float64) float64 {
	a := blend(control[0], control[1], t)
	b := blend(control[1], control[2], t)
	c := blend(control[2], control[3], t)
	return blend(blend(a, b, t), blend(b, c, t), t)
}

// ComputeIntersections returns the distinct intersections in curve order.
// A coincident curve or zero-length line has no isolated crossings.
func ComputeIntersections(px, py, lx, ly []float64) []*Point {
	results := make([]*Point, 0)
	dx, dy := lx[1]-lx[0], ly[1]-ly[0]
	length := math.Hypot(dx, dy)
	if length == 0 || math.IsInf(length, 0) || math.IsNaN(length) {
		return results
	}
	x, y := dx/length, dy/length
	// Apply one exact binary scale to the line components. Dividing each
	// by the rounded length can turn exact collinearity into false crossings.
	_, exponent := math.Frexp(length)
	normalX, normalY := math.Ldexp(dx, -exponent), math.Ldexp(dy, -exponent)
	var distance [4]float64
	scale := 0.0
	for i := range distance {
		distance[i] = (py[i]-ly[0])*normalX - (px[i]-lx[0])*normalY
		scale = math.Max(scale, math.Abs(distance[i]))
	}
	if scale == 0 || math.IsInf(scale, 0) || math.IsNaN(scale) {
		return results
	}
	for i := range distance {
		distance[i] /= scale
	}

	// Projecting a Bézier curve onto the line normal produces a scalar cubic.
	// Its derivative has Bernstein coefficients proportional to adjacent differences.
	// Between derivative roots the signed distance is monotone, so bisection
	// finds each crossing and testing the boundaries also catches tangencies.
	d0, d1, d2 := distance[1]-distance[0], distance[2]-distance[1], distance[3]-distance[2]
	breaks := []float64{0, 1}
	for _, root := range quadraticRoots(d0-2*d1+d2, 2*(d1-d0), d0) {
		if root > 0 && root < 1 {
			breaks = append(breaks, root)
		}
	}
	sort.Float64s(breaks)

	appendIntersection := func(t float64) {
		px, py := evaluateCubic(px, t), evaluateCubic(py, t)
		u := ((px-lx[0])*x + (py-ly[0])*y) / length
		if u >= -PRECISION && u <= 1+PRECISION {
			results = append(results, NewPoint(px, py))
		}
	}
	const zeroTolerance = 4e-15
	previous, previousDistance := 0.0, distance[0]
	if math.Abs(previousDistance) <= zeroTolerance {
		appendIntersection(0)
	}
	for _, next := range breaks[1:] {
		nextDistance := evaluateCubic(distance[:], next)
		if math.Abs(nextDistance) <= zeroTolerance {
			appendIntersection(next)
		} else if math.Abs(previousDistance) > zeroTolerance && math.Signbit(previousDistance) != math.Signbit(nextDistance) {
			lo, hi := previous, next
			for range 50 {
				mid := lo + (hi-lo)/2
				value := evaluateCubic(distance[:], mid)
				if math.Signbit(value) == math.Signbit(previousDistance) {
					lo = mid
				} else {
					hi = mid
				}
			}
			appendIntersection(lo + (hi-lo)/2)
		}
		previous, previousDistance = next, nextDistance
	}
	return results
}

func quadraticRoots(a, b, c float64) []float64 {
	if a == 0 {
		if b == 0 {
			return nil
		}
		return []float64{-c / b}
	}
	discriminant := b*b - 4*a*c
	if discriminant < 0 {
		return nil
	}
	if discriminant == 0 {
		return []float64{-b / (2 * a)}
	}
	// Use the larger numerator directly and obtain the other root via
	// the product of the roots. This avoids subtracting near-equal terms.
	q := -0.5 * (b + math.Copysign(math.Sqrt(discriminant), b))
	return []float64{q / a, c / q}
}
