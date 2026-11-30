function hslRgbChannels(hue, saturation, lightness) {
  const spread = 2 * Math.min(lightness, 1 - lightness) * saturation;
  const darkest = lightness - spread / 2;
  if (!Number.isFinite(hue)) {
    const gray = Math.round(255 * darkest);
    return [gray, gray, gray];
  }
  const sector = hue * 6;
  return [2, 0, 4].map((offset) => {
    const phase = (sector + offset) % 6;
    const wave = Math.max(0, Math.min(phase, 4 - phase, 1));
    return Math.round(255 * (darkest + spread * wave));
  });
}
