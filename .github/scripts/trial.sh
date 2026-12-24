#!/usr/bin/env bash
## Copyright (C) 2026 Andreas Bertsatos <abertsatos@biol.uoa.gr>
##
## This program is free software; you can redistribute it and/or modify it under
## the terms of the GNU General Public License as published by the Free Software
## Foundation; either version 3 of the License, or (at your option) any later
## version.
##
## This program is distributed in the hope that it will be useful, but WITHOUT
## ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
## FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public License for more
## details.
##
## You should have received a copy of the GNU General Public License along with
## this program; if not, see <http://www.gnu.org/licenses/>.

## Usage: trial.sh OUTDIR
##
## Fetch one bug page, one attachment and one month of the mail archive, and
## check that each is what was asked for.  An anti-bot page is often sent with
## status 200, so the status alone proves nothing: the contents are checked too.
## Exits 1 if any check fails.

set -uo pipefail

out="${1:?usage: trial.sh OUTDIR}"

## Bug #69085 and its attached patch.
bug=69085
file_id=59382
month=2026-11

## The variables can be set to test the script without contacting Savannah.
savannah="${SAVANNAH_URL:-https://savannah.gnu.org}"
lists="${LISTS_URL:-https://lists.gnu.org}"
delay="${DELAY:-10}"
summary="${GITHUB_STEP_SUMMARY:-/dev/stdout}"

mkdir -p "$out"
failed=0

## fetch LABEL FILE URL PATTERN
## Save URL as FILE, and pass only on status 200 with PATTERN in the contents.
fetch ()
{
  local label="$1" file="$out/$2" url="$3" pattern="$4"
  local info status type size final result

  info="$(curl --silent --show-error --location --max-redirs 5 \
               --max-time 60 --max-filesize 10000000 \
               --dump-header "$file.headers" --output "$file" \
               --write-out '%{http_code}|%{content_type}|%{size_download}|%{url_effective}' \
               "$url")"
  IFS='|' read -r status type size final <<< "$info"

  if [ "$status" != 200 ]
  then
    result="FAILED: status $status"
  elif ! grep -qE -- "$pattern" "$file"
  then
    result="FAILED: not the expected contents"
  else
    result="ok"
  fi
  [ "$result" = ok ] || failed=1

  echo "| $label | $result | $status | $type | $size | $final |" >> "$summary"
  [ "$summary" = /dev/stdout ] || echo "$label: $result ($status, $type, $size bytes) $final"
}

{
  echo "| Page | Result | Status | Type | Bytes | Address |"
  echo "|---|---|---|---|---|---|"
} >> "$summary"

fetch "Bug page" bug.html "$savannah/bugs/?$bug" "bug #$bug"

## Take the attachment's address from the page, as the crawler will have to.
link="$(grep -oE "href=\"[^\"]*file_id=$file_id\"" "$out/bug.html" 2> /dev/null \
        | head -n 1 | sed -e 's/^href="//' -e 's/"$//' -e 's/&amp;/\&/g')"
case "$link" in
  //*) link="https:$link" ;;
  /*) link="$savannah$link" ;;
esac

case "$link" in
  "$savannah"/* | https://*.gnu.org/*)
    sleep "$delay"
    fetch "Attachment" attachment.patch "$link" "octave_classdef::is_true"
    ;;
  *)
    echo "| Attachment | FAILED: no usable link on the bug page | | | | $link |" \
      >> "$summary"
    failed=1
    ;;
esac

sleep "$delay"
fetch "Mail archive" archive.html \
      "$lists/archive/html/octave-bug-tracker/$month/" "bug #[0-9]+"

if [ "$failed" -ne 0 ]
then
  echo "::error::At least one page did not come back as expected; see the summary."
fi
exit "$failed"
