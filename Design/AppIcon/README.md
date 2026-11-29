# Harbor app icon

The approved mark is the green C-shaped wheel with one left spoke and a play cutout in the hub. Keep the single-spoke geometry; the second-spoke explorations were rejected.

`App/AppIcon.icon` is the authoritative Icon Composer document and is included in the Harbor target's Resources phase. Both Harbor and HarborCarPlay use `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`. The project generator preserves this reference. Xcode compiles the document into the app icon, including earlier appearance generations; it takes precedence over the original asset-catalog icon.

Open `App/AppIcon.icon` in Icon Composer to edit its green background, foreground material, and appearance variants. The mark is one foreground layer over the native gradient background. Its rim uses filled outlines so automatic dark and tinted recoloring preserves the open C and play cutout.

`wheel-play.svg` is the editable vector source. After changing it, replace the `wheel-play` image in Icon Composer so the embedded `Assets/wheel-play.svg` stays in sync.

Export previews from the saved document with Xcode's Icon Composer tool:

```sh
swift Scripts/generate-icon.swift Design/AppIcon/preview-default.png Default 27
swift Scripts/generate-icon.swift Design/AppIcon/preview-dark.png Dark 27
```

The PNG files are previews, not app icon inputs. Xcode applies the icon mask and generates required sizes from the `.icon` document during the build.
