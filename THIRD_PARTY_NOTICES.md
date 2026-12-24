# Third-party fonts

The MIT license covers Key Cosplay’s original code, documentation and artwork, including Jade 09b. The three font files below each have their own copyright notice and SIL Open Font License 1.1. Keep the notices with the fonts when redistributing the project or app.

| Font | Bundled file | Copyright and license | Reserved name |
| --- | --- | --- | --- |
| Hubot Sans 2.000, variable Latin subset | `HubotSans-Variable.woff2` | Hubot Sans Project Authors, 2021. See `HubotSans-OFL.txt`. | Hubot |
| Mona Sans 2.000, variable | `MonaSans-Variable.ttf` | Mona Sans Project Authors, 2022. See `MonaSans-OFL.txt`. | Mona |
| Source Code Pro 2.030, Medium | `SourceCodePro-Medium.ttf` | Adobe Systems Incorporated, 2010 and 2012. See `SourceCodePro-OFL.txt`. | Source |

The font files and full notices are in `Resources/Fonts/` in the source tree and `Contents/Resources/Fonts/` in the app bundle. The copies are bundled without editing their internal names or converting the files. The Hubot Sans web font is the Latin standard normal file from `@fontsource-variable/hubot-sans` 5.2.8. Its subset was already present in that distribution.

The app reads its bundled fonts directly. It doesn't install fonts or fetch them from a service.
