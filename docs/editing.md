# Editing

The ⋮ menu of a document has **Edit text**, **Sign** and, for forms, **Fill a form**. Each opens a screen of its own. Nothing is written until **Save**. The result replaces the app's own copy. On desktop, where the app opens the user's own file, it becomes a new PDF.

## New text and replacing text

- **Cover and replace**: a tap on a line covers it with the colour of the paper and opens its words for changing. Size, weight, colour and place are taken from the old line. A wide gap, as between columns, ends a line.
- Where there is no text, as on a scan, a tap puts a box there. The user fits the box over the old words, and the size of the new text follows the box.
- **New text**: a tap sets where the text starts.
- The text can be dragged. Corners of a cover change the cover. The corner of new text changes where its lines break.
- A line that is opened but not changed is left as it was.

The old text is hidden but stays in the file, and it can still be searched and copied. The screen says so. This is not redaction, which comes in phase 5.

Pages in an old Sinhala font give wrong letters, so there the text field starts empty.

## How text is written

The method is the one from [sinhala-pdf.md](sinhala-pdf.md): HarfBuzz shapes the text, and each letter with its signs becomes one glyph of a small font inside the PDF. Flutter decides where lines break, and the file gets the same lines. Screen and file were measured to agree within 0.05 points at six sizes.

A letter that the font lacks, such as an emoji or Chinese, is named under the text field, and saving waits until it is removed. Text from right to left is not supported.

## Signatures

A signature is drawn with a finger, a pen or a mouse, then placed and resized on the page. It is saved as lines, not as a picture. It is kept on the device for next time unless the user clears the tick. It does not show whether a file was changed after signing. Certificates come later.

## Forms

The app fills in text fields, tick boxes, round buttons and lists. It uses the form's own fields, so other apps can read and change the answers. Places with the same name show the same answer.

A form's own font has no Sinhala. The field then holds the real text, and its picture in the file is drawn with the shapes of our font. An app that redraws the field when it is changed there may show Sinhala in its own way.

Not supported:

- Calculations and checks that a form does with JavaScript
- XFA forms, a format of older Adobe software, unless they also have ordinary fields
- Password, file and signature fields, and buttons
- Rich text and separate boxes for each letter, when the answer is in Sinhala

## Signed files

Changes to a file with a certificate signature are added at its end, so the signed version stays inside. Other apps will still report that the file was changed after it was signed.

## Checks

| Check | Result |
| --- | --- |
| New Sinhala and English text read back from upright and turned pages | Same letters, place, size and colour |
| Cover, new text and signature in Poppler and PDFium | Look as on the screen |
| Form with English and Sinhala answers in Poppler and PDFium | Answers shown and read back |
| Sinhala form answer, screen compared with file | At least 85% of dark points agree at six times the size. The rest are at the edges of letters |
| On a phone | Not done yet |
| Adobe Acrobat | Not done yet |
