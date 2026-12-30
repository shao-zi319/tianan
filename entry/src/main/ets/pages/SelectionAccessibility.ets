import { deviceInfo } from '@kit.BasicServicesKit';

export class SelectionAccessibility implements AttributeModifier<CommonAttribute> {
  private label: string;
  private selected: boolean;

  constructor(label: string, selected: boolean) {
    this.label = label;
    this.selected = selected;
  }

  applyNormalAttribute(node: CommonAttribute): void {
    if (deviceInfo.sdkApiVersion >= 13) {
      node.accessibilityText(this.label);
      node.accessibilitySelected(this.selected);
    } else {
      node.accessibilityText(this.label + (this.selected ? '，已选中' : ''));
    }
  }
}
