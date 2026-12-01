# Easy Peasy IPTV Player app icon

On 1 December 2026 the owner selected the Classic TV concept: an ivory rounded television with two small feet and a play opening over a deep green background. This replaces the previous C-wheel mark. The name is a metaphor for simplicity; do not add peas, pods or leaf imagery.

`App/AppIcon.icon` is the authoritative Icon Composer document and is included in the Harbor target's Resources phase. Harbor uses `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`. The project generator preserves this reference. Xcode compiles the document into the app icon for iPhone and iPad. The obsolete asset-catalog icon has been removed so there is one icon source.

Open `App/AppIcon.icon` in Apple's Icon Composer to edit the native gradient background, foreground material and appearance variants. The mark is one ivory vector layer with native shadow and edge effects. Translucency is disabled to preserve the cream foreground. Its filled paths and play opening remain readable in automatic dark and tinted appearances. Do not bake rounded app-tile corners into the source artwork; Xcode applies its platform mask.

`classic-tv.svg` is the editable vector source. After changing it, replace the `classic-tv` image in Icon Composer so the embedded `Assets/classic-tv.svg` stays in sync. The foreground was imported and saved in Icon Composer; exports use its bundled `ictool` through the existing script.

Export previews from the saved document with Xcode's Icon Composer tool:

```sh
swift Scripts/generate-icon.swift Design/AppIcon/preview-default.png Default 27
swift Scripts/generate-icon.swift Design/AppIcon/preview-dark.png Dark 27
swift Scripts/generate-icon.swift Design/AppIcon/preview-tinted.png TintedDark 27
```

The PNG files are previews, not app icon inputs. Xcode applies the icon mask and generates required sizes from the `.icon` document during the build.

Validation on 1 December 2026: the saved document was reopened in Icon Composer and its small-size preview strip inspected. Default, Dark and TintedDark previews were exported and visually checked. The embedded vector matches the editable source. Xcode 27.2 Debug (iOS Simulator) and Release (generic iOS, signing disabled) builds both passed with the `.icon` as the only app-icon input. Both reported the existing App Intents extraction notice; no icon warnings or app-source compiler warnings were reported. Build logs are outside the checkout under `/Volumes/Predator_Storage_1TB/Development/HarborBuilds/2026-12-01/classic-tv-icon/`. No physical-device installation or App Store upload was performed for this icon change.
