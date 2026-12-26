# UI design

**Status:** all screens listed here were accepted by Manula on 25 December 2026, with the dark background changed to `#191919`. The library, reader, locked-file and settings screens are built. Scanning has the live camera with automatic capture, a large preview and a corner editor. The preview is an addition that Manula asked for after testing. The page editor is built, with buttons for moving pages far as well as dragging. Marking has its own screen, opened with the pencil in the reader, with Move, Highlight, Draw and Note at the bottom. It was not in the first designs. The app shows only features that work, so navigation has Library and Settings until the others are built.

Design canvas: https://claude.ai/artifact/1i2rXZxMC9zcKqTy19QvSA (private until it is shared)

## Screens

| Size | Screens |
| --- | --- |
| Phone, 390 wide | Library, reader, scan, pages, read text (OCR), edit text, export, downloads, tools, fill a form, sign (drawn), sign (certificate), settings, empty library, locked file |
| Tablet, 834 wide | Reader with page thumbnails and mark-up tools |
| Desktop, 1440 wide | Library, and editor with thumbnails and an options panel |
| Dark theme | Phone library, reader, read text and settings, and the desktop editor |

Not designed yet: redact, compare, search results, and tablet and desktop versions of forms, signing and settings. These follow the same layout rules as the screens above.

## Style

| Item | Value |
| --- | --- |
| Main colour | Deep green `#0B5D57` |
| Highlight | Yellow `#F5B82E`, used for scanning edges |
| Background | `#EEF2F1`, with white surfaces |
| Text | `#12211F`, secondary `#4B5C59` |
| Fonts | Hanken Grotesk, with the device's own Sinhala font for Sinhala, to keep the app small |
| Touch targets | At least 44 pixels |

## App icon

A page in a shirt pocket. `design/icon.svg` is the original. When it changes, change these files too:

| File | For |
| --- | --- |
| `android/app/src/main/res/drawable/ic_launcher_foreground.xml` | Android. The same shapes. The phone cuts the outer form, so everything important is inside the middle 66 of 108 units |
| `android/app/src/main/res/drawable/ic_launcher_monochrome.xml` | Themed icons on Android 13 and later, in one colour |
| `android/app/src/main/res/values/colors.xml` | The green background on Android |
| `windows/runner/resources/app_icon.ico` | Windows app and installer, in nine sizes from 16 to 256 pixels. Up to 24 pixels the thin lines are left out |

## Dark theme

| Item | Value |
| --- | --- |
| Background | `#191919`, with `#242424` surfaces and `#3D3D3D` lines |
| Main colour | `#6CC7BC`, with dark text on buttons |
| Text | `#ECECEC`, secondary `#B3B3B3` |

PDF pages stay white in the dark theme, so that colours in the document are shown correctly. The theme can be automatic, light or dark.

## Wording

OCR is called "Read text" in the interface, because many users do not know the term OCR.
