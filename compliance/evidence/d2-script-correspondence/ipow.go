package goja

import (
	"math"
	"math/bits"
)

// ipow returns zero for nonrepresentable powers so pow can use its float path.
func ipow(base, exp int64) int64 {
	if exp == 0 {
		return 1
	}
	if exp == 1 || base == 1 || base == 0 {
		return base
	}
	if base == -1 {
		if exp%2 == 0 {
			return 1
		}
		return -1
	}
	if exp < 0 || exp >= 63 || base == math.MinInt64 {
		return 0
	}
	negative := base < 0 && exp%2 != 0
	if base < 0 {
		base = -base
	}
	factor, output := uint64(base), uint64(1)
	for {
		if exp%2 != 0 {
			high, low := bits.Mul64(output, factor)
			if high != 0 || low > math.MaxInt64 {
				return 0
			}
			output = low
		}
		exp /= 2
		if exp == 0 {
			break
		}
		high, low := bits.Mul64(factor, factor)
		if high != 0 || low > math.MaxInt64 {
			return 0
		}
		factor = low
	}
	if negative {
		return -int64(output)
	}
	return int64(output)
}
