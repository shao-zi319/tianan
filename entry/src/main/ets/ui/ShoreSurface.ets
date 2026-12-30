import { deviceInfo } from '@kit.BasicServicesKit';
import { uiMaterial } from '@kit.ArkUI';

// The original rail, cards and answer controls share the same material and fallback.
export class TabletSurface implements AttributeModifier<CommonAttribute> {
  private native: boolean;
  private material: uiMaterial.ImmersiveMaterial | undefined;
  private dark: boolean;
  private active: boolean;
  private tinted: boolean;

  constructor(native: boolean, material: uiMaterial.ImmersiveMaterial | undefined,
    dark: boolean, active: boolean, tinted: boolean) {
    this.native = native;
    this.material = material;
    this.dark = dark;
    this.active = active;
    this.tinted = tinted;
  }

  applyNormalAttribute(node: CommonAttribute): void {
    // Keep edges readable on flat backgrounds and renderers without dynamic highlights.
    if (this.native) {
      if (deviceInfo.apiAvailable('26.0.0')) {
        node.systemMaterial(this.material);
      }
    } else {
      node.backgroundBlurStyle(this.active ? BlurStyle.COMPONENT_THIN : BlurStyle.NONE,
        {colorMode: this.dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT});
    }
    const tint = this.tinted ? (this.dark ? '#5036BDA5' : '#35139680') :
      (this.dark ? '#CE212C2C' : '#CFFFFFFF');
    node.backgroundColor(this.active ? tint : Color.Transparent)
      .shadow({radius: this.active ? 14 : 0, color: this.dark ? '#40000000' : '#190A5248', offsetY: 3});
  }
}

export function nativeSurfaceAvailable(): boolean {
  if (deviceInfo.apiAvailable('26.0.0')) {
    try { return uiMaterial.isImmersiveMaterialSupported(); } catch (_) {}
  }
  return false;
}

export function shoreGlass(dark: boolean, motion: boolean, interact: boolean = true): uiMaterial.ImmersiveMaterial | undefined {
    if (!nativeSurfaceAvailable()) return undefined;
    if (deviceInfo.apiAvailable('26.0.0')) {
      return new uiMaterial.ImmersiveMaterial({
        style: uiMaterial.ImmersiveStyle.THIN, applyShadow: true,
        interactive: interact && motion,
        lightEffect: !motion ? null : {color: dark ? '#ADFFEB' : '#FFFFFF'}
      });
    }
    return undefined;
  }
export function shoreThumb(dark: boolean, motion: boolean): uiMaterial.ImmersiveMaterial | undefined {
    if (!nativeSurfaceAvailable()) return undefined;
    if (deviceInfo.apiAvailable('26.0.0')) {
      return new uiMaterial.ImmersiveMaterial({
        style: uiMaterial.ImmersiveStyle.REGULAR,
        materialColor: dark ? '#4546C9AC' : '#3610B99A',
        applyShadow: true, interactive: motion,
        lightEffect: !motion ? null : {color: dark ? '#AAFFE7' : '#FFFFFF'}
      });
    }
    return undefined;
  }

export function shoreSurface(dark: boolean, motion: boolean, interactive: boolean = true,
  tinted: boolean = false, active: boolean = true): TabletSurface {
  const native = nativeSurfaceAvailable();
  const material = native && active ? (tinted ? shoreThumb(dark, motion) : shoreGlass(dark, motion, interactive)) : undefined;
  return new TabletSurface(native, material, dark, active, tinted);
}
