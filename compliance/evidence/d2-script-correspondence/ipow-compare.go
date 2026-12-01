package main

import (
	"fmt"
	"math"
	"math/rand"
)

func main() {
	var count, differing int
	test := func(base, exp int64) {
		count++
		a, b := legacy(base, exp), ipow(base, exp)
		if a != b {
			differing++
			if differing < 12 {
				fmt.Printf("base %d exponent %d predecessor %d replacement %d\n", base, exp, a, b)
			}
		}
	}
	for base := int64(-3500); base <= 3500; base++ {
		for exp := int64(0); exp <= 70; exp++ {
			test(base, exp)
		}
	}
	rng := rand.New(rand.NewSource(79))
	for i := 0; i < 50000; i++ {
		test(rng.Int63()-math.MaxInt64/2, rng.Int63n(127))
	}
	for _, base := range []int64{math.MinInt64, math.MinInt64 + 1, math.MaxInt64, 3037000499, 2097151, 5, -2} {
		for exp := int64(0); exp <= 70; exp++ {
			test(base, exp)
		}
	}
	fmt.Printf("%d comparisons, %d differences\n", count, differing)
	if differing > 0 {
		panic("integer power differs")
	}
}
