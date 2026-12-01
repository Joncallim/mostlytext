package geo

import (
	"math"
	"testing"
)

func TestCubicLineIntersections(t *testing.T) {
	x := []float64{0, 1, 2, 3}
	cases := []struct {
		name      string
		y, lx, ly []float64
		want      []float64
	}{
		{"three crossings", []float64{-8, 14, -14, 8}, []float64{0, 3}, []float64{0, 0}, []float64{0.6, 1.5, 2.4}},
		{"double root", []float64{3, -1, -1, 3}, []float64{0, 3}, []float64{0, 0}, []float64{1.5}},
		{"segment excludes first two intersections", []float64{-8, 14, -14, 8}, []float64{2, 3}, []float64{0, 0}, []float64{2.4}},
		{"reverse segment", []float64{-8, 14, -14, 8}, []float64{3, 0}, []float64{0, 0}, []float64{0.6, 1.5, 2.4}},
		{"vertical segment", []float64{1, 1, 2, 2}, []float64{2, 2}, []float64{0, 3}, []float64{2}},
		{"endpoint", []float64{0, 1, 2, 3}, []float64{0, 3}, []float64{0, 0}, []float64{0}},
		{"parallel", []float64{1, 1, 1, 1}, []float64{0, 3}, []float64{0, 0}, nil},
		{"coincident", []float64{0, 0, 0, 0}, []float64{0, 3}, []float64{0, 0}, nil},
		{"diagonal coincident", []float64{0, 3, 6, 9}, []float64{0, 3}, []float64{0, 9}, nil},
		{"zero-length segment", []float64{1, 1, 2, 2}, []float64{1, 1}, []float64{1, 1}, nil},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			result := ComputeIntersections(x, tc.y, tc.lx, tc.ly)
			if len(result) != len(tc.want) {
				t.Fatalf("got %d intersections, want %d: %v", len(result), len(tc.want), result)
			}
			for i, want := range tc.want {
				if math.IsNaN(result[i].X) || math.Abs(result[i].X-want) > 1e-8 {
					t.Errorf("x[%d] = %v, want %v", i, result[i].X, want)
				}
			}
		})
	}
}
