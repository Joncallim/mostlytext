function nextDouble() {
  // The builder binds seedState to the exact layout-base owner at each site.
  const modulus = 2147483647;
  const initial = Math.trunc(seedState.seed) % modulus;
  const state = initial > 0 ? initial : initial < 0 ? initial + modulus : 1;
  seedState.seed = state * 48271 % modulus;
  seedState.x = seedState.seed / modulus;
  return seedState.x;
}
