# Decisions

Newest first. An entry is never rewritten. A later entry replaces it.

| Date | Decision | Reason or note |
| --- | --- | --- |
| 2026-12-26 | The app looks for a newer release each time it is opened. Replaces once a day | Manula asked for it. Coming back to a running app counts as opening it, with a pause of 10 minutes between checks, because Android often keeps apps running |
| 2026-12-26 | The app icon is a page in a yellow shirt pocket on the app's green. On Android it is drawn as shapes, not pictures | Manula asked for an icon in place of Flutter's. It shows the name, and uses the app's own colours. Android 8 and later need no picture files |
| 2026-12-26 | Settings has a part about the developer, with the name Manula and links to the GitHub profile and the source code. It has no email address | Manula asked for the part. Only details that are already public are shown |
| 2026-12-26 | The small Sinhala model also learns from lines drawn in modern fonts, with English words and wrong spellings. This version replaces the one of 25 December | Manula's scanned office document had more errors than with Tesseract. They fell from 4.4% to 1.2%, and scans and photographs got better too. See [ocr.md](ocr.md#modern-office-print) |
| 2026-12-26 | Table cells are read one by one, and words that the model is unsure of are underlined | Cells ran together, and until now only lines that differed a lot from Tesseract's reading were marked |
| 2026-12-25 | The automatic tests get the language files with Git, not from GitHub's plain file address | That address answered with error 503 twice in one evening and stopped a release |
| 2026-12-25 | The app looks for a newer release once a day and offers to install it. This can be turned off. Replaces using the internet for optional downloads only | Manula asked for updates from the repository's releases on Android and Windows. No document data is sent |
| 2026-12-25 | Every pull request that changes the app raises its version, and merging into `main` publishes a release | Manula asked for it, because the app looks for updates. `pubspec.yaml` is the only place that holds the version, and a check enforces it |
| 2026-12-25 | The app reads a small `update.json` from the newest release, not GitHub's programming interface | That interface allows 60 requests an hour for each internet address, and mobile networks share addresses between many phones |
| 2026-12-25 | Windows gets an Inno Setup installer for the current user, which also installs updates. Replaces the folder of files | A running program cannot replace its own files. Manula suggested Inno Setup |
| 2026-12-25 | Android builds are signed with a permanent key kept in the repository's secrets. Replaces the test key | Android installs an update only if its key is the same. The test key could be read by any pull request build. Apps signed with it must be removed once |
| 2026-12-25 | Tesseract's rule for throwing away dirty rows is set back to its older, milder value | The new value lost whole Sinhala lines without a sign |
| 2026-12-25 | Our own Sinhala model runs on a small engine of our own, not on ONNX Runtime | The model needs only two kinds of step. The app stays light, and the answers are the same |
| 2026-12-25 | While our Sinhala model is tested, the user adds its file by hand. It is in no commit and no build | Manula has not decided to publish it. The normal signed app can be used for the test |
| 2026-12-25 | Word files have two layouts, exact and easy to edit. Exact is the first choice | Manula wants exports to look the same as the PDF. No single layout can both match every line and be easy to edit |
| 2026-12-25 | Our own code writes the Word, Excel, HTML and Markdown files | It controls the place of every line, writes one page at a time and works without the internet |
| 2026-12-25 | Office fonts replace fonts in the PDF, and only our Sinhala font is put inside files | Fonts in a PDF are usually cut down and may not be copied. Letter spacing makes up for the difference in width |
| 2026-12-25 | A diagram with labels becomes one picture in the easy layout | Its labels drifted away from its shapes in a test file |
| 2026-12-25 | Text that cannot be read reliably is exported as a picture | A right picture is better than wrong letters |
| 2026-12-25 | In Excel only clear numbers become numbers. Dates and numbers with a leading zero stay text | A changed date or phone number is worse than one that is text |
| 2026-12-25 | "Export" replaces "Save a copy" in the menu | Saving the whole PDF is now one of its formats |
| 2026-12-25 | The small Sinhala model will be published after a good test on a phone | Manula left the choice to Claude. It makes far fewer errors than Tesseract. A published file cannot be taken back, so the phone test comes first |
| 2026-12-25 | The small Sinhala model was trained a third time, without one more book. This replaces the second model | A fuller check found "Non-commercial distribution" in that book. The error stayed the same. See [ocr.md](ocr.md#rights-to-the-training-data) |
| 2026-12-25 | Tesseract 5.4 and later is used with `textord_noise_normratio` set to 6 | With the default, real Sinhala lines are lost without a sign. See [ocr.md](ocr.md#settings-for-tesseract) |
| 2026-12-25 | The small Sinhala model was trained again without the books marked "Non-commercial distribution" | The error stayed the same: 1.5% on scans, 3.9% on simulated photographs. Its use in the app is not decided yet |
| 2026-12-25 | The first small Sinhala model is for measuring only and is not published | Ten of its training books are printed with "Non-commercial distribution". A version without them is trained next. See [ocr.md](ocr.md#our-own-small-model) |
| 2026-12-25 | New text uses one font, Noto Sans Sinhala, in its version with Latin letters. The hinting is left out | It has both scripts, so mixed lines look even. The usual version lacks £, €, • and accented letters. Hinting is only for small old screens and would nearly double the size |
| 2026-12-25 | Text is shaped by HarfBuzz through our own small library in `native/text/`. Replaces harfbuzz_ffi | 0.3 MB instead of 3.3 MB on Linux, because it has only the few functions that are needed |
| 2026-12-25 | Replacing text covers the old text with the colour of the paper. The app says that the old text stays in the file | True text editing comes in phase 5. A cover is not redaction, and people must not mistake it for that |
| 2026-12-25 | Form answers are written into the form's own fields, so the form can be changed again. Sinhala answers also get a drawing of their letters | A form's own font has no Sinhala, and PDFium does not shape it. The field still holds the real text |
| 2026-12-25 | A drawn signature is saved as lines on the page. It is kept on the device for next time only if the user leaves the tick on | Lines stay sharp at every size. Android backup is off, so the kept signature does not leave the device |
| 2026-12-25 | The repository becomes public now, and language files are downloaded from its `downloads` branch. Replaces the use of Tesseract's own repository | Chosen by Manula. We control the files, and models that we train later can go there too |
| 2026-12-25 | Pages in old Sinhala fonts are read from their picture, not converted letter by letter | Reading works for every old font. A conversion table is needed for each family |
| 2026-12-25 | The app has the internet permission from phase 2. Only `lib/downloads/` uses it | Allowed by Manula. Needed for the optional language files |
| 2026-12-25 | Language files come from Tesseract's own GitHub repository at a fixed commit until Manula decides where to keep them | Our repository is private, so phones cannot download from it. Each file is checked against its SHA-256 value |
| 2026-12-25 | The app builds Tesseract itself, from `native/ocr/`. Replaces the plan to use Tesseract4Android | One small library for Android, Windows and Linux, without the old engine and image formats |
| 2026-12-25 | The text reader is behind one small interface | A trained or larger model can replace Tesseract later |
| 2026-12-25 | Page light is evened out before reading | Tesseract missed half of a shaded test photo without it |
| 2026-12-25 | Read text is saved as invisible text with one code for each letter cluster | Same method as new Sinhala text, which passed in Chrome, Firefox and Acrobat |
| 2026-12-25 | Pages that already have text are left as they are | Reading them again would put every word in the file twice |
| 2026-12-25 | Highlights, drawings and notes are saved as standard PDF annotations, on a screen of their own | Other PDF apps can show, edit and remove them. A separate screen keeps drawing apart from scrolling and text selection |
| 2026-12-25 | With a marking tool chosen, one finger marks and two fingers move or zoom the page | One finger cannot do both, and this is how other apps work |
| 2026-12-25 | Saving marks replaces the app's own copy of the document. On desktop, where the app opens the user's own file, it makes a new PDF instead | A user's own file is never changed |
| 2026-12-25 | Marks are added at the end of a signed file. Other files are written afresh | Existing signatures cover the earlier part, and removed marks do not stay hidden in other files |
| 2026-12-25 | The edge search also prefers clearer lines | On a wooden table a faint line in the wood just outside the page was sometimes chosen. Results on the generated photos stay the same, 136 and 134 of 150. On pictures without a page it now draws an edge on 25 of 50, still never certain |
| 2026-12-25 | On Android, photos are taken inside the app with a live view and automatic capture. Replaces opening the phone's camera app | Manula asked for it after testing on a phone. The app now needs the camera permission, and asks for it when the camera is first opened |
| 2026-12-25 | The camera uses a small part written in Kotlin on Google's CameraX, not the `camera` Flutter package | At full photo size the package also streams full-size frames, which is too much for a Samsung A30. It also adds microphone and storage permissions |
| 2026-12-25 | A photo is taken automatically only when the page is certain and still for about a second | On 50 test pictures without a page the search drew an edge on 24, but was certain on none. The button always works |
| 2026-12-25 | Page edges are found from straight lines. Replaces the search by brightness alone | On a phone the old search found one page and then no more. On 150 generated photos with varied tables and light it was right on 60, and the new one on 136. On 150 others, not used for tuning, it was right on 134. Real photos are still to be checked |
| 2026-12-25 | A page can have its own style, set in a large preview | Manula asked to see the result large before saving |
| 2026-12-25 | The page editor always saves a new PDF and never changes the original | A mistake cannot damage the user's file |
| 2026-12-25 | Page changes call PDFium directly, not through pdfrx | pdfrx 3.8.2 saves the wrong pages when pages of an open file are reordered or removed. `test/pdf_pages_test.dart` covers this |
| 2026-12-25 | When pages are left out, the rest are copied to a fresh file | Deleted pages could stay hidden inside a changed copy. The fresh file has no bookmarks, form logic or password, and the app says so for locked files |
| 2026-12-25 | Page edges, straightening and clean-up are written in Dart. Replaces OpenCV for this | It works on every platform and adds no native library to the app |
| 2026-12-25 | The first scanner opens the phone's own camera app. The live view with automatic capture in the design comes later | No camera permission is needed, photos have full quality, and it can be tested first |
| 2026-12-25 | A scan in progress is saved after every change | Android may close the app while the camera is open |
| 2026-12-25 | Phase 1 app started, with the library and viewer first | The remaining screens were accepted: "looks good" |
| 2026-12-25 | Dark theme background is `#191919`, with neutral greys | Chosen by Manula. Replaces the green-black in the first dark design |
| 2026-12-25 | On phones the library keeps its own copy of each opened PDF. On desktop it opens the original file | Android gives the app only a temporary file, so recent files would stop opening |
| 2026-12-25 | Android backup is turned off for the app | Backup would send the copied documents to the user's Google account |
| 2026-12-25 | The internet permission is added only when optional downloads are built | The first version has no use for it |
| 2026-12-25 | The reader uses pdfrx's viewer widget directly | A wrapper would repeat its whole interface. Reading file details still goes through `lib/engine/` |
| 2026-12-25 | Android and Windows builds are made by GitHub Actions | Every change is built for both, and test files can be downloaded from the run |
| 2026-12-25 | New Sinhala text is embedded with one glyph per letter cluster, shaped by HarfBuzz and written by PDFium | Displays, copies and searches correctly in Chrome, Firefox and Adobe Acrobat, checked by Manula. See [sinhala-pdf.md](sinhala-pdf.md) |
| 2026-12-25 | First UI design and updated plan accepted | Manula: "looks good continue work" |
| 2026-12-25 | UI is designed and reviewed before app screens are built | Requested by Manula |
| 2026-12-25 | The interface is responsive. Windows and web are evaluated as targets | Result: Windows from phase 1, web after phase 2 |
| 2026-12-25 | The app may use the internet, for optional downloads from a public GitHub repository | Keeps the base app small. Documents stay on the device |
| 2026-12-25 | DOCX and XLSX exports must look like the PDF, not contain text only | Exact layout is the default mode |
| 2026-12-25 | English menus now, built so that any language can be added | |
| 2026-12-25 | Certificate signatures are in scope, in a later phase | Planned for phase 5 |
| 2026-12-25 | OCR may use any suitable model, from Hugging Face or elsewhere | Each model's licence is checked first |
| 2026-12-25 | Manula checks Sinhala text for the OCR test where needed | Used for pages with no public corrected text |
| 2026-12-25 | All documentation is kept in this repository and updated with the work | |
| 2026-12-25 | MIT licence | Chosen by Manula |
| 2026-12-25 | Name: PocketFolio | Google Play has similar names, and no trademark check was made |
| 2026-12-25 | Flutter, with Android released first. Android 8 or later, which may be raised for a feature | |
| 2026-12-25 | First editing versions add text and cover-and-replace. True text editing comes in phase 5 | |
| 2026-12-25 | OCR covers printed text from scans and photographs | Handwriting is taken as out of scope |
| 2026-12-25 | OCR test pages come from public sources first | Manula supplies pages if those fall short |
| 2026-12-25 | PDFium instead of MuPDF | MuPDF is AGPL or paid, which does not fit an MIT app |
