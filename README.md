# File Converter for macOS

Convert files from the Finder right-click menu. Select one or more files, choose
**Quick Actions → Convert File**, pick a format, and the converted files appear
next to the originals.

[![CI](https://github.com/RohitKumar840/mac-file-converter/actions/workflows/ci.yml/badge.svg)](https://github.com/RohitKumar840/mac-file-converter/actions/workflows/ci.yml)
![macOS](https://img.shields.io/badge/platform-macOS-lightgrey)
![License: MIT](https://img.shields.io/badge/license-MIT-blue)

<!-- Tip: record a short screen capture of the right-click menu, save it as
     docs/demo.gif, and replace this comment with: ![Demo](docs/demo.gif) -->

## Features

- **Works from Finder.** A native Quick Action, so there's no app to open.
- **Batch conversion.** Select many files at once; each one is converted.
- **Never overwrites.** If `photo.png` already exists, you get `photo (1).png`.
- **Multi-page PDFs.** Each page becomes its own image, saved in a folder.
- **Images and PDFs to PowerPoint.** One page or image per slide, scaled to fit
  a 16:9 slide and centred.
- **Clear errors.** A notification tells you which file failed and why, and the
  full details go to a log file.
- **One-command install.** `install.sh` installs the tools, sets up Python and
  creates the Quick Action for you. No Automator clicking.
- **Also works in Terminal:** `convert.sh --to png file.pdf`.

## Supported conversions

| From ↓ / To → | pdf | jpg · png · webp · heic · tiff | docx | txt | pptx |
|---|:-:|:-:|:-:|:-:|:-:|
| **Images** (jpg, png, webp, heic, tiff, gif, bmp) | ✅ | ✅ | – | – | ✅ |
| **PDF** | – | ✅ one image per page | ✅ ¹ | ✅ | ✅ one slide per page |
| **Documents** (doc, docx, odt, rtf, txt, html, pages) | ✅ | ✅ one image per page | ✅ | ✅ | ✅ one slide per page |
| **Spreadsheets** (xls, xlsx, ods, csv, numbers) | ✅ | ✅ one image per page | – | – | ✅ one slide per page |
| **Presentations** (ppt, pptx, odp, key) | ✅ | ✅ one image per slide | – | – | ✅ |

¹ Works best on PDFs that contain real text. The layout may shift.
Getting text out of an image or scanned PDF needs OCR, which isn't supported yet.

## How it works

```
Finder ─► Quick Action ("Convert File.workflow")
            └─► convert.sh ─┬─► ImageMagick      images
                            ├─► Poppler          PDF → images, PDF → text
                            ├─► LibreOffice      documents, spreadsheets, slides (headless)
                            └─► make_pptx.py     images → PowerPoint (python-pptx + Pillow)
```

| File | What it does |
|---|---|
| `src/convert.sh` | Shows the format picker, sends each file to the right tool, handles errors and notifications. |
| `src/make_pptx.py` | Builds a .pptx with one image per slide. |
| `scripts/build_workflow.sh` | Generates the Automator Quick Action bundle. |
| `install.sh` / `uninstall.sh` | Set up and remove everything. |
| `tests/` | Unit tests for the Python and the Quick Action, plus an end-to-end conversion test. |

## Requirements

- macOS 13 Ventura or newer (older versions may work but aren't tested)
- [Homebrew](https://brew.sh)
- About 1 GB of free space (mostly LibreOffice)

## Install

Open **Terminal** and run:

```bash
git clone https://github.com/RohitKumar840/mac-file-converter.git
cd mac-file-converter
bash install.sh
```

The installer:

1. Installs ImageMagick, Poppler and Python with Homebrew, and LibreOffice if
   you don't have it.
2. Copies the scripts to `~/Library/Application Support/FileConverter`.
3. Creates a Python virtual environment there with python-pptx and Pillow.
4. Creates the **Convert File** Quick Action in `~/Library/Services`.

Already have the Homebrew tools? Use `bash install.sh --skip-brew`.

## Usage

### In Finder

1. Select one or more files.
2. Right-click and choose **Quick Actions → Convert File**
   (on some macOS versions: **Services → Convert File**).
3. Pick a format and click **OK**.

The new files are saved in the same folder. You get a notification when it's done.

### In Terminal

```bash
CONVERT="$HOME/Library/Application Support/FileConverter/convert.sh"
"$CONVERT" --to png report.pdf          # report (png pages)/report-001.png, ...
"$CONVERT" --to pdf *.jpg               # one PDF per image
"$CONVERT" --to pptx slides.pdf         # slides.pptx
```

## Uninstall

```bash
bash uninstall.sh
```

This removes the Quick Action and the installed scripts. Homebrew packages are
left in place because other apps may use them; the script prints the commands
to remove them too.

## Troubleshooting

**"Convert File" isn't in the right-click menu.**
Open **System Settings → Keyboard → Keyboard Shortcuts → Services** (on newer
macOS also check **System Settings → General → Login Items & Extensions →
Finder**) and tick **Convert File**. Then restart Finder: hold **Option**,
right-click the Finder icon in the Dock and choose **Relaunch**.

**Nothing happens, or no notification appears.**
Check the log: `open ~/Library/Logs/FileConverter.log`. If the log is empty,
notifications may be turned off. Look in **System Settings → Notifications**
for *Script Editor* or *Automator* and allow them.

**"LibreOffice isn't installed" or "pdftoppm isn't installed".**
Run `bash install.sh` again. Poppler is a Homebrew *formula*
(`brew install poppler`), not a cask, so `brew install --cask poppler` fails.

**pip says "externally-managed-environment".**
Newer Homebrew Python blocks installing packages system-wide. `install.sh`
avoids this by using its own virtual environment. Don't run `pip install`
yourself; run `bash install.sh` again instead.

**The script breaks after editing it in TextEdit.**
TextEdit can swap straight quotes (`"`) for curly ones (`“ ”`), which breaks
shell scripts. Edit code in a code editor such as VS Code, or turn off
**TextEdit → Settings → Smart quotes** and use **Format → Make Plain Text**.

**macOS asks for permission to access a folder.**
Click **OK**. The Quick Action needs to read the file and save the result
next to it.

**HEIC or WebP conversion fails.**
Run `magick -list format | grep -iE 'heic|webp'`. If either is missing, run
`brew reinstall imagemagick`.

## Development

```bash
python3 -m venv src/venv && src/venv/bin/pip install -r requirements.txt
src/venv/bin/python -m unittest discover tests  # unit tests
zsh tests/smoke_test.sh                         # end-to-end conversions (needs the Homebrew tools)
```

GitHub Actions runs the linters and unit tests on Ubuntu, and the end-to-end
conversion tests on a macOS runner, on every push.

## License

[MIT](LICENSE)
