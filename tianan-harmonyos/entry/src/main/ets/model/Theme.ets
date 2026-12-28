// Shared by ArkUI controls and the canvas overlays. Answer ink keeps its own palette.
export function accentColor(dark: boolean): string { return dark ? '#82E3CB' : '#006F60'; }
export function selectionColor(dark: boolean): string { return dark ? '#183B35' : '#DCF4EC'; }

export function interfaceTheme(dark: boolean): CustomTheme {
  const accent = accentColor(dark);
  const pressed = dark ? '#2482E3CB' : '#1A006F60';
  return {
    colors: {
      brand: accent, fontEmphasize: accent, iconEmphasize: accent,
      backgroundEmphasize: accent, compBackgroundEmphasize: accent,
      compEmphasizeSecondary: dark ? '#3382E3CB' : '#33006F60',
      compEmphasizeTertiary: dark ? '#1A82E3CB' : '#1A006F60',
      interactiveFocus: accent, interactiveActive: accent,
      interactiveSelect: dark ? '#4082E3CB' : '#33006F60',
      interactivePressed: pressed, interactiveClick: pressed
    }
  };
}

export function iconFilter(tint: string): ColorFilter {
  const red = parseInt(tint.slice(1, 3), 16) / 255;
  const green = parseInt(tint.slice(3, 5), 16) / 255;
  const blue = parseInt(tint.slice(5, 7), 16) / 255;
  return new ColorFilter([0, 0, 0, 0, red, 0, 0, 0, 0, green, 0, 0, 0, 0, blue, 0, 0, 0, 1, 0]);
}
