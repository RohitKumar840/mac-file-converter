#!/bin/zsh
#
# File Converter: convert files from the Finder right-click menu.
#
# Usage:
#   convert.sh FILE...               Ask which format with a dialog, then convert.
#   convert.sh --to FORMAT FILE...   Convert without a dialog (Terminal, scripts, tests).
#
# Each converted file is saved next to the original. Existing files are never
# overwritten: a number is added instead, for example "photo (1).png".
#
# Environment variables:
#   FILECONVERTER_QUIET=1     Print messages instead of showing notifications.
#   FILECONVERTER_LOG=PATH    Where to write the log.
#                             Default: ~/Library/Logs/FileConverter.log

setopt no_unset pipe_fail extended_glob

typeset -r SCRIPT_DIR=${0:A:h}
typeset -r LOG_FILE=${FILECONVERTER_LOG:-$HOME/Library/Logs/FileConverter.log}
typeset -ra FORMATS=(pdf jpg png webp heic tiff docx txt pptx)

# Input types, grouped by how they get converted.
typeset -ra IMAGE_EXTS=(jpg png webp heic heif tiff gif bmp)
typeset -ra TEXT_DOC_EXTS=(doc docx odt rtf txt html htm pages)
typeset -ra SHEET_EXTS=(xls xlsx ods csv numbers)
typeset -ra SLIDE_EXTS=(ppt pptx odp key)

# Automator runs scripts with a minimal PATH, so add Homebrew's locations.
path=(/opt/homebrew/bin /usr/local/bin $path)

# ---------------------------------------------------------------- helpers --

log() {
  mkdir -p -- "${LOG_FILE:h}" 2>/dev/null
  print -r -- "$(date '+%Y-%m-%d %H:%M:%S') $*" >>"$LOG_FILE" 2>/dev/null
}

# notify TITLE MESSAGE: show a macOS notification (or print it).
notify() {
  log "$1: $2"
  if [[ -n ${FILECONVERTER_QUIET:-} ]] || (( ! $+commands[osascript] )); then
    print -u2 -r -- "$1: $2"
    return
  fi
  osascript \
    -e 'on run argv' \
    -e 'display notification (item 2 of argv) with title "File Converter" subtitle (item 1 of argv)' \
    -e 'end run' \
    "$1" "$2" >/dev/null 2>&1
}

# run COMMAND...: run a command, sending its output to the log.
run() {
  log "\$ ${(q-)@}"
  "$@" >>"$LOG_FILE" 2>&1
}

# fail MESSAGE: used inside convert_one. Prints the reason and stops.
fail() {
  print -r -- "$*"
  exit 1
}

# normalize_ext EXT: lower-case and merge spellings (jpeg -> jpg, tif -> tiff).
normalize_ext() {
  local e=${1:l}
  case $e in
    jpeg) e=jpg ;;
    tif) e=tiff ;;
  esac
  print -r -- "$e"
}

# kind_of EXT: image, pdf, text, sheet, slides or unknown.
kind_of() {
  if (( ${IMAGE_EXTS[(Ie)$1]} )); then print image
  elif [[ $1 == pdf ]]; then print pdf
  elif (( ${TEXT_DOC_EXTS[(Ie)$1]} )); then print text
  elif (( ${SHEET_EXTS[(Ie)$1]} )); then print sheet
  elif (( ${SLIDE_EXTS[(Ie)$1]} )); then print slides
  else print unknown
  fi
}

# unique_path DIR NAME [EXT]: a path in DIR that doesn't exist yet.
unique_path() {
  local dir=$1 name=$2 ext=${3:+.$3} n=1
  local p="$dir/$name$ext"
  while [[ -e $p ]]; do
    p="$dir/$name ($n)$ext"
    (( n += 1 ))
  done
  print -r -- "$p"
}

# choose_format: ask with a dialog. Prints nothing if the user cancels.
choose_format() {
  osascript \
    -e 'on run argv' \
    -e 'set picked to choose from list argv with title "File Converter" with prompt "Convert to:" default items {item 1 of argv}' \
    -e 'if picked is false then return ""' \
    -e 'return item 1 of picked' \
    -e 'end run' \
    "${FORMATS[@]}" 2>/dev/null
}

find_soffice() {
  local c
  for c in \
    /Applications/LibreOffice.app/Contents/MacOS/soffice \
    "$HOME/Applications/LibreOffice.app/Contents/MacOS/soffice" \
    ${commands[soffice]:-} ${commands[libreoffice]:-}; do
    if [[ -x $c ]]; then
      print -r -- "$c"
      return 0
    fi
  done
  return 1
}

find_python() {
  if [[ -x $SCRIPT_DIR/venv/bin/python ]]; then
    print -r -- "$SCRIPT_DIR/venv/bin/python"
  elif (( $+commands[python3] )); then
    print -r -- "${commands[python3]}"
  else
    return 1
  fi
}

# ------------------------------------------------------------ converters --
# These run inside convert_one, so they can use $tmp and call fail.

need() {
  (( $+commands[$1] )) || fail "$1 isn't installed. Run install.sh again."
}

# image_to IN OUT: convert one image (first frame only) with ImageMagick.
image_to() {
  local in=$1 out=$2 target=${2:e}
  local -a opts=()
  # JPEG has no transparency, so put transparent areas on white.
  [[ $target == jpg ]] && opts=(-background white -alpha remove -alpha off)
  if (( $+commands[magick] )) && run magick "${in}[0]" $opts "$out"; then
    return 0
  fi
  # Fallback: macOS's built-in sips handles HEIC, JPEG, PNG and TIFF.
  if (( $+commands[sips] )) && [[ $target == (jpg|png|tiff|heic) ]]; then
    local fmt=$target
    [[ $fmt == jpg ]] && fmt=jpeg
    run sips -s format "$fmt" "$in" --out "$out" && return 0
  fi
  fail "Couldn't convert this image."
}

# office_to IN FILTER [INFILTER]: convert with headless LibreOffice.
# Prints the path of the file it made.
office_to() {
  local in=$1 filter=$2 infilter=${3:-} soffice
  soffice=$(find_soffice) || fail "LibreOffice isn't installed. Run install.sh again."
  local outdir; outdir=$(mktemp -d "$tmp/office.XXXXXX") || fail "Couldn't make a temp folder."
  # A private profile lets this work even while LibreOffice is open.
  local -a args=(--headless --norestore "-env:UserInstallation=file://$tmp/lo-profile"
                 --convert-to "$filter" --outdir "$outdir")
  [[ -n $infilter ]] && args+=("--infilter=$infilter")
  run "$soffice" $args "$in" || fail "LibreOffice couldn't convert this file."
  local -a made=("$outdir"/*(N.))
  (( $#made )) || fail "LibreOffice didn't produce a file."
  print -r -- "${made[1]}"
}

# pdf_to_pngs PDF: render every page to PNG. Prints one path per line, in order.
pdf_to_pngs() {
  need pdftoppm
  local outdir; outdir=$(mktemp -d "$tmp/pages.XXXXXX") || fail "Couldn't make a temp folder."
  run pdftoppm -r 150 -png "$1" "$outdir/page" || fail "Couldn't read the PDF."
  local -a pages=("$outdir"/page*.png(Nn))
  (( $#pages )) || fail "The PDF has no pages."
  print -rl -- $pages
}

# save_pages TARGET DIR BASE PNG...: save rendered pages next to the original.
# One page becomes one file. Several pages go into a new folder.
save_pages() {
  local target=$1 dir=$2 base=$3
  shift 3
  local -a pages=("$@") outs=()
  local p out
  for p in $pages; do
    if [[ $target == png ]]; then
      outs+=("$p")
    else
      out="${p:r}.$target"
      image_to "$p" "$out"
      outs+=("$out")
    fi
  done

  if (( $#outs == 1 )); then
    out=$(unique_path "$dir" "$base" "$target")
    mv -- "${outs[1]}" "$out" || fail "Couldn't save the file."
    print -u2 -r -- "Created: $out"
    return
  fi

  local folder; folder=$(unique_path "$dir" "$base ($target pages)")
  mkdir -p -- "$folder" || fail "Couldn't create a folder for the pages."
  local i=1
  for p in $outs; do
    mv -- "$p" "$folder/$base-$(printf '%03d' $i).$target" || fail "Couldn't save page $i."
    (( i += 1 ))
  done
  print -u2 -r -- "Created: $folder/ ($#outs pages)"
}

# pptx_from_images OUT IMAGE...: one image per slide.
pptx_from_images() {
  local out=$1 py
  shift
  py=$(find_python) || fail "Python isn't set up. Run install.sh again."
  run "$py" "$SCRIPT_DIR/make_pptx.py" -o "$out" "$@" \
    || fail "Couldn't build the slides. Run install.sh again to set up python-pptx."
}

# finish FILE DIR BASE EXT: move a finished file next to the original.
finish() {
  local out; out=$(unique_path "$2" "$3" "$4")
  mv -- "$1" "$out" || fail "Couldn't save the file."
  print -u2 -r -- "Created: $out"
}

# convert_one FILE TARGET
# Runs in a subshell so each file gets its own temp folder and clean-up.
# On failure it prints a short reason and exits non-zero.
convert_one() (
  local in=$1 target=$2
  [[ -f $in ]] || fail "not a file."
  [[ -r $in ]] || fail "can't read the file."

  local ext; ext=$(normalize_ext "${in:e}")
  local kind; kind=$(kind_of "$ext")
  local dir=${in:h} base=${in:t:r}

  [[ $kind == unknown ]] && fail "files ending in .${in:e} aren't supported."
  [[ $ext == $target ]] && fail "it's already a .$target file."

  tmp=$(mktemp -d "${TMPDIR:-/tmp}/fileconverter.XXXXXX") || fail "Couldn't make a temp folder."
  trap 'rm -rf -- "$tmp"' EXIT
  log "Converting $in ($kind) -> $target"

  local made list
  local -a pages
  case "$target:$kind" in

    pdf:image)
      need magick
      run magick "$in" "$tmp/out.pdf" || fail "Couldn't convert this image to PDF."
      finish "$tmp/out.pdf" "$dir" "$base" pdf ;;

    pdf:text|pdf:sheet|pdf:slides)
      made=$(office_to "$in" pdf) || fail "$made"
      finish "$made" "$dir" "$base" pdf ;;

    (jpg|png|webp|heic|tiff):image)
      image_to "$in" "$tmp/out.$target"
      finish "$tmp/out.$target" "$dir" "$base" "$target" ;;

    (jpg|png|webp|heic|tiff):pdf)
      list=$(pdf_to_pngs "$in") || fail "$list"
      pages=("${(@f)list}")
      save_pages "$target" "$dir" "$base" $pages ;;

    (jpg|png|webp|heic|tiff):(text|sheet|slides))
      made=$(office_to "$in" pdf) || fail "$made"
      list=$(pdf_to_pngs "$made") || fail "$list"
      pages=("${(@f)list}")
      save_pages "$target" "$dir" "$base" $pages ;;

    docx:text)
      made=$(office_to "$in" docx) || fail "$made"
      finish "$made" "$dir" "$base" docx ;;

    docx:pdf)
      # Works best for text-based PDFs. The layout may shift.
      made=$(office_to "$in" docx writer_pdf_import) || fail "$made"
      finish "$made" "$dir" "$base" docx ;;

    txt:pdf)
      need pdftotext
      run pdftotext -layout "$in" "$tmp/out.txt" || fail "Couldn't read text from the PDF."
      finish "$tmp/out.txt" "$dir" "$base" txt ;;

    txt:text)
      made=$(office_to "$in" 'txt:Text (encoded):UTF8') || fail "$made"
      finish "$made" "$dir" "$base" txt ;;

    pptx:slides)
      made=$(office_to "$in" pptx) || fail "$made"
      finish "$made" "$dir" "$base" pptx ;;

    pptx:image)
      image_to "$in" "$tmp/slide.png"
      pptx_from_images "$tmp/out.pptx" "$tmp/slide.png"
      finish "$tmp/out.pptx" "$dir" "$base" pptx ;;

    pptx:pdf)
      list=$(pdf_to_pngs "$in") || fail "$list"
      pages=("${(@f)list}")
      pptx_from_images "$tmp/out.pptx" $pages
      finish "$tmp/out.pptx" "$dir" "$base" pptx ;;

    pptx:(text|sheet))
      made=$(office_to "$in" pdf) || fail "$made"
      list=$(pdf_to_pngs "$made") || fail "$list"
      pages=("${(@f)list}")
      pptx_from_images "$tmp/out.pptx" $pages
      finish "$tmp/out.pptx" "$dir" "$base" pptx ;;

    txt:image)  fail "getting text out of an image needs OCR, which isn't supported." ;;
    docx:image) fail "images can't be converted to .docx." ;;
    *)          fail "can't convert a $kind file to .$target." ;;
  esac
)

# ------------------------------------------------------------------- main --

usage() {
  print -r -- "Usage: ${0:t} [--to FORMAT] FILE..."
  print -r -- "Formats: ${(j:, :)FORMATS}"
}

main() {
  local target="" interactive=1

  case ${1:-} in
    -h|--help) usage; return 0 ;;
    --to)
      (( $# >= 2 )) || { usage >&2; return 2 }
      target=$(normalize_ext "$2")
      interactive=0
      shift 2 ;;
  esac

  if (( $# == 0 )); then
    notify "Nothing to convert" "Select one or more files in Finder first."
    (( interactive )) && return 0 || return 2
  fi

  if [[ -z $target ]]; then
    (( $+commands[osascript] )) || { usage >&2; return 2 }
    target=$(choose_format)
    [[ -z $target ]] && return 0   # Cancel was pressed.
  fi

  if (( ! ${FORMATS[(Ie)$target]} )); then
    notify "Unknown format" "\"$target\" isn't one of: ${(j:, :)FORMATS}"
    (( interactive )) && return 0 || return 2
  fi

  local f reason ok=0
  local -a failed=()
  for f in "$@"; do
    if reason=$(convert_one "$f" "$target"); then
      (( ok += 1 ))
    else
      [[ -z $reason ]] && reason="unexpected error."
      log "FAILED $f: $reason"
      failed+=("${f:t}: $reason")
    fi
  done

  if (( $#failed )); then
    local msg=${failed[1]}
    (( $#failed > 1 )) && msg+=" (and $(( $#failed - 1 )) more)"
    notify "$#failed of $# file(s) failed" "$msg See ~/Library/Logs/FileConverter.log"
    # In Finder, a non-zero exit would add a second, vaguer error dialog.
    (( interactive )) && return 0 || return 1
  fi

  notify "Done" "Converted $ok file(s) to .$target"
  return 0
}

main "$@"
