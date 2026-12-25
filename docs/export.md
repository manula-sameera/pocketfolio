# Exporting

The export screen makes Word, Excel, image, HTML, Markdown and PDF files from all pages, one page or some pages. Everything happens on the device.

## Formats

| Format | What it makes |
| --- | --- |
| Word, exact layout | Every line is a text box at its place in the PDF. Pictures and shapes stay where they are. Looks like the PDF, and suits small changes |
| Word, easy to edit | Real paragraphs, headings, lists, tables and columns. Line breaks can move |
| Excel | One sheet for each page. Table cells become cells with their borders, colours and merged areas. Numbers become numbers, with the look they had |
| Images | JPEG or PNG at 200 dots per inch. More than one page gives a zip file |
| HTML | One file with its pictures inside, in the exact or the easy layout |
| Markdown | Plain text with headings, lists and tables. With pictures it is a zip file |
| PDF | The same file for all pages, or a new PDF with some of them |

## How it works

1. `lib/engine/page_reader.dart` reads one page at a time: lines of text with font, size, colour and place, shapes, and pictures. Marks and form answers are included. What cannot be described simply, such as a gradient, is drawn as a picture.
2. `lib/export/page_tables.dart` finds tables, from drawn lines or from text that lines up.
3. `lib/export/page_flow.dart` finds columns, paragraphs, headings, lists and diagrams for the easy layout. A diagram with its labels becomes one picture, so that its parts stay together.
4. A writer for each format puts the page in the file before the next page is read.

Font sizes stay the same. `export_fonts.dart` picks an Office font of the same kind and sets the space between letters so that each line is as wide as in the PDF. Sinhala text uses Noto Sans Sinhala, which goes inside the Word or HTML file. Excel files cannot hold fonts, so Sinhala uses Nirmala UI there, which is part of Windows.

## Check against the original

Sixteen PDFs were exported, opened in LibreOffice and compared with the original as pictures. The number is the correlation between the two slightly blurred pages: 1 is the same. At most six pages of each file count.

| Pages | Word, exact layout | Excel |
| --- | --- | --- |
| Letters and reports in Arial, Calibri and Times | 0.99 to 1.00 | 0.86 to 0.95 |
| Invoice with a table | 0.99 | 0.94 |
| Sinhala page | 0.94, in another Sinhala font | 0.94 |
| Filled form | 1.00 | Not compared, its page size is not a paper size |
| Leaflet with a coloured background | 1.00 | 0.21, because the background is left out |
| Scans with read text | 0.98 to 1.00 | Not compared, only the text is exported |
| Research paper with two columns | 0.94 to 0.97 | 0.59 to 0.78 |
| Paper whose main font does not say which letters it has | 0.93 to 0.97 | 0.78 to 0.96 |
| Arabic page | 0.89 | Not compared |
| Pages with colours, transparency and turned pages | 0.99 to 1.00 | 0.98 for the one compared |

The easy layout is not meant to match line by line, so it was checked by eye and by its number of pages. Fourteen of the sixteen files kept their number of pages. The research paper grew from 14 to 19, and the Arabic page from 1 to 2.

A 300-page report took about 4 seconds as Word or Excel, 8 as HTML and 85 as images on the test computer. A phone is slower.

**Not checked yet:** Microsoft Word and Excel, and the speed on a phone.

## Limits

- Text from a scan can be edited only if the text was read first, with **Read text**. In the exact layout a scan stays a picture.
- Text stays a picture if its font does not say which letters it has, if it is in an old Sinhala font, if it runs from right to left, or if it is turned.
- A full page in the easy layout can run on to an extra page.
- Excel and the easy layout leave out a background that covers the page. White text on it becomes black.
- Dates stay text in Excel, because a day and a month can be mistaken for each other. So do numbers with a leading zero, such as phone numbers.
- If a PDF does not allow copying, only the whole PDF can be saved.
- On Windows the finished file is held in memory while it is saved. On Android it is not.
