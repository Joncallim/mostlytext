hsl2rgb: s(({h, s: saturation, l}, channel) => {
  if (!saturation) return l * 2.55;
  const offset = channel === "r" ? 1 / 3 : channel === "g" ? 0 : channel === "b" ? -1 / 3 : undefined;
  if (offset === undefined) return undefined;
  const lightness = l / 100;
  const spread = 2 * Math.min(lightness, 1 - lightness) * (saturation / 100);
  const darkest = lightness - spread / 2;
  const turn = h / 360 + offset;
  const wrapped = turn + Number(turn < 0) - Number(turn > 1);
  const phase = 6 * wrapped;
  const ramp = Number.isNaN(phase) ? 0 : Math.min(phase, 1, Math.max(4 - phase, 0));
  return 255 * (darkest + spread * ramp);
}, "hsl2rgb"),
rgb2hsl: s(({r, g, b}, channel) => {
  const colors = [r, g, b];
  const brightest = Math.max(...colors);
  const darkest = Math.min(...colors);
  const midpoint = (brightest + darkest) / 2;
  if (channel === "l") return midpoint / 2.55;
  if (brightest === darkest) return 0;
  const spread = brightest - darkest;
  if (channel === "s") {
    const distanceFromBlack = brightest + darkest;
    const distanceFromWhite = (255 - brightest) + (255 - darkest);
    return 100 * (spread / Math.min(distanceFromBlack, distanceFromWhite));
  }
  const sector = colors.indexOf(brightest);
  if (sector < 0) return -1;
  const angle = 60 * (2 * sector + (colors[(sector + 1) % 3] - colors[(sector + 2) % 3]) / spread);
  return angle < 0 ? angle + 360 : angle;
}, "rgb2hsl")
