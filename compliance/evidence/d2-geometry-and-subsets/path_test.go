package svg

import (
	"math"
	"testing"

	"oss.terrastruct.com/d2/lib/geo"
)

func TestBezierCurveSegment(t *testing.T) {
	points := []*geo.Point{geo.NewPoint(-2, 1), geo.NewPoint(5, 8), geo.NewPoint(0, -3), geo.NewPoint(4, 2)}
	original := geo.NewBezierCurve(points)
	for _, bounds := range [][2]float64{{0, 1}, {0, .5}, {.5, 1}, {.125, .875}, {.625, .625}, {0, 0}} {
		start, end := bounds[0], bounds[1]
		a, b, c, d := BezierCurveSegment(points[0], points[1], points[2], points[3], start, end)
		segment := geo.NewBezierCurve([]*geo.Point{&a, &b, &c, &d})
		for _, fraction := range []float64{0, .2, .5, .8, 1} {
			actual := segment.At(fraction)
			expected := original.At(start + fraction*(end-start))
			if math.Hypot(actual.X-expected.X, actual.Y-expected.Y) > 1e-11 {
				t.Errorf("bounds %v fraction %v: got %+v, want %+v", bounds, fraction, actual, expected)
			}
		}
	}
}
