#!/bin/zsh
#
# End-to-end test: runs convert.sh --to on sample files and checks the results.
# Needs ImageMagick and Poppler. LibreOffice tests run only if it's installed.
#
# Usage: zsh tests/smoke_test.sh

setopt no_unset pipe_fail

ROOT=${0:A:h:h}
CONVERT=$ROOT/src/convert.sh
WORK=$(mktemp -d "${TMPDIR:-/tmp}/fc-smoke.XXXXXX")
trap 'rm -rf -- "$WORK"' EXIT

export FILECONVERTER_QUIET=1
export FILECONVERTER_LOG=$WORK/test.log

passed=0 failed=0 skipped=0

ok()   { print -r -- "  ok    $1"; (( passed += 1 )) }
bad()  { print -r -- "  FAIL  $1"; (( failed += 1 )) }
skip() { print -r -- "  skip  $1"; (( skipped += 1 )) }

# expect NAME FILE-THAT-SHOULD-EXIST -- convert.sh args...
expect() {
  local name=$1 want=$2
  shift 3
  if "$CONVERT" "$@" 2>>"$WORK/stderr.log" && [[ -s $want ]]; then ok "$name"; else bad "$name"; fi
}

# expect_fail NAME -- convert.sh args...
expect_fail() {
  local name=$1
  shift 2
  if "$CONVERT" "$@" 2>>"$WORK/stderr.log"; then bad "$name (should have failed)"; else ok "$name"; fi
}

# A tiny two-page PDF with real text. Poppler repairs the missing xref table.
make_pdf() {
  cat >"$1" <<'PDF'
%PDF-1.4
1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj
2 0 obj << /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >> endobj
3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 300 200] /Contents 5 0 R /Resources << /Font << /F1 7 0 R >> >> >> endobj
4 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 300 200] /Contents 6 0 R /Resources << /Font << /F1 7 0 R >> >> >> endobj
5 0 obj << /Length 44 >> stream
BT /F1 24 Tf 40 100 Td (Hello page one) Tj ET
endstream endobj
6 0 obj << /Length 44 >> stream
BT /F1 24 Tf 40 100 Td (Hello page two) Tj ET
endstream endobj
7 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj
trailer << /Root 1 0 R >>
%%EOF
PDF
}

print "Making sample files in $WORK"
cd "$WORK"
magick -size 320x200 xc:skyblue -fill white -draw 'circle 160,100 160,40' 'photo one.png' || exit 1
magick -size 64x64 xc:none -fill red -draw 'rectangle 8,8 56,56' alpha.png
make_pdf doc.pdf
print -r -- "Hello from a text file." > notes.txt
print -r -- "not a real format" > thing.xyz

print "\nImages"
expect "png -> jpg"           'photo one.jpg'  -- --to jpg 'photo one.png'
expect "png -> jpg again"     'photo one (1).jpg' -- --to jpg 'photo one.png'
expect "png (alpha) -> jpg"   alpha.jpg        -- --to jpeg alpha.png
expect "png -> tiff"          'photo one.tiff' -- --to tiff 'photo one.png'
expect "png -> pdf"           'photo one.pdf'  -- --to pdf 'photo one.png'
expect "jpg -> png"           'photo one (1).png' -- --to png 'photo one.jpg'
if magick -list format 2>/dev/null | grep -qi '^ *WEBP'; then
  expect "png -> webp"        'photo one.webp' -- --to webp 'photo one.png'
else
  skip "png -> webp (this ImageMagick has no WebP support)"
fi
expect "png -> pptx"          'photo one.pptx' -- --to pptx 'photo one.png'

print "\nPDF"
expect "pdf (2 pages) -> png" 'doc (png pages)/doc-002.png' -- --to png doc.pdf
expect "pdf (2 pages) -> jpg" 'doc (jpg pages)/doc-001.jpg' -- --to jpg doc.pdf
expect "pdf -> txt"           doc.txt          -- --to txt doc.pdf
if grep -q "Hello page two" doc.txt 2>/dev/null; then ok "pdf -> txt has the text"; else bad "pdf -> txt has the text"; fi
expect "pdf -> pptx"          doc.pptx         -- --to pptx doc.pdf

print "\nErrors"
expect_fail "same format is refused"     -- --to png 'photo one.png'
expect_fail "unknown input is refused"   -- --to pdf thing.xyz
expect_fail "missing file is refused"    -- --to pdf nope.png
expect_fail "image -> txt is refused"    -- --to txt 'photo one.png'
expect_fail "unknown target is refused"  -- --to bmp 'photo one.png'
if grep -q "already a .png" "$FILECONVERTER_LOG"; then ok "log explains failures"; else bad "log explains failures"; fi

print "\nLibreOffice"
if [[ -x /Applications/LibreOffice.app/Contents/MacOS/soffice ]] || (( $+commands[soffice] )); then
  expect "txt -> pdf"   notes.pdf  -- --to pdf notes.txt
  expect "txt -> docx"  notes.docx -- --to docx notes.txt
  mv notes.txt notes-orig.txt
  expect "docx -> txt"  notes.txt  -- --to txt notes.docx
  expect "docx -> png"  notes.png  -- --to png notes.docx
  expect "docx -> pptx" notes.pptx -- --to pptx notes.docx
  expect "pdf -> docx"  doc.docx   -- --to docx doc.pdf
else
  skip "LibreOffice isn't installed"
fi

print "\n$passed passed, $failed failed, $skipped skipped"
if (( failed )); then
  print "\n--- log ---"; cat "$FILECONVERTER_LOG"
  print "\n--- stderr ---"; cat "$WORK/stderr.log"
  exit 1
fi
