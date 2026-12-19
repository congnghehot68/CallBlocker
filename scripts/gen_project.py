#!/usr/bin/env python3
"""Sinh project.yml (XcodeGen) với N extension chặn cuộc gọi.

Cách dùng:  python3 scripts/gen_project.py [số_extension]
Mặc định 6, phải khớp AppConfig.extensionCount trong Shared/AppConfig.swift.
"""
import sys
from pathlib import Path

N = int(sys.argv[1]) if len(sys.argv) > 1 else 6
BUNDLE = "com.congnghehot68.callblocker"
GROUP = "group.com.congnghehot68.callblocker"

out = f"""name: CallBlocker
options:
  bundleIdPrefix: com.congnghehot68
  deploymentTarget:
    iOS: "16.0"
settings:
  base:
    SWIFT_VERSION: "5.0"
    MARKETING_VERSION: "1.5"
    CURRENT_PROJECT_VERSION: "6"
    DEVELOPMENT_TEAM: ""          # Điền Team ID của bạn nếu build bằng Xcode
    CODE_SIGN_STYLE: Automatic
targets:
  CallBlocker:
    type: application
    platform: iOS
    sources: [App, Shared]
    info:
      path: App/Info.plist
      properties:
        CFBundleDisplayName: "Chặn Số"
        UILaunchScreen: {{}}
        UISupportedInterfaceOrientations: [UIInterfaceOrientationPortrait]
    entitlements:
      path: App/CallBlocker.entitlements
      properties:
        com.apple.security.application-groups:
          - {GROUP}
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: {BUNDLE}
    dependencies:
"""
for i in range(1, N + 1):
    out += f"      - target: CallBlockerExtension{i}\n        embed: true\n"

for i in range(1, N + 1):
    out += f"""
  CallBlockerExtension{i}:
    type: app-extension
    platform: iOS
    sources: [Extension, Shared]
    info:
      path: Extension/Info{i}.plist
      properties:
        CFBundleDisplayName: "Chặn Số {i}"
        CBSliceIndex: {i - 1}
        NSExtension:
          NSExtensionPointIdentifier: com.apple.callkit.call-directory
          NSExtensionPrincipalClass: "$(PRODUCT_MODULE_NAME).CallDirectoryHandler"
    entitlements:
      path: Extension/CallBlockerExtension{i}.entitlements
      properties:
        com.apple.security.application-groups:
          - {GROUP}
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: {BUNDLE}.directory{i}
        PRODUCT_NAME: CallBlockerExtension{i}
"""

Path(__file__).resolve().parent.parent.joinpath("project.yml").write_text(out, encoding="utf-8")
print(f"Đã sinh project.yml với {N} extension")
