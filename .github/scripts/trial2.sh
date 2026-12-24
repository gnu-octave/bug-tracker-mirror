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

## Usage: trial2.sh OUTDIR
##
## Fetch 20 random bug reports and their attached files.  The months of the
## mail archive are split into 20 periods; from each, one month is drawn at
## random, and from its index one bug number.  The mail archive names Octave's
## bugs only, whereas Savannah numbers the bugs of all its projects together.
##
## OUTDIR receives archive/MONTH.html, bugs/NUMBER.html, files/NUMBER and
## fetched.tsv, which lists every request.  An attached file is saved under its
## number and never under its name, which comes from whoever uploaded it.
## Exits 1 if anything failed, and stops at the third failure.

set -uo pipefail

out="${1:?usage: trial2.sh OUTDIR}"

## The variables can be set to test the script without contacting Savannah.
savannah="${SAVANNAH_URL:-https://savannah.gnu.org}"
lists="${LISTS_URL:-https://lists.gnu.org}"
savannah_delay="${SAVANNAH_DELAY:-5}"
lists_delay="${LISTS_DELAY:-10}"
summary="${GITHUB_STEP_SUMMARY:-/dev/stdout}"
periods=20

mkdir -p "$out/archive" "$out/bugs" "$out/files"
printf 'time\tkind\tnumber\tstatus\ttype\tbytes\taddress\n' > "$out/fetched.tsv"
failed=0
bugs=0
files=0

finish ()
{
  {
    echo "$bugs bug reports and $files attached files fetched, $failed failed."
    echo
    echo '```'
    column -t -s "$(printf '\t')" "$out/fetched.tsv"
    echo '```'
  } >> "$summary"
  if [ "$failed" -ne 0 ]
  then
    echo "::error::$failed failed; see the summary."
    exit 1
  fi
  exit 0
}

## fetch KIND NUMBER FILE URL [PATTERN]
## Save URL as FILE.  Succeeds on status 200, with PATTERN in the contents.
fetch ()
{
  local info status type size
  info="$(curl --silent --show-error --location --max-redirs 5 \
               --max-time 300 --output "$3" \
               --write-out '%{http_code}|%{content_type}|%{size_download}' \
               "$4")"
  IFS='|' read -r status type size <<< "$info"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u '+%F %T')" "$1" "$2" \
         "$status" "${type:--}" "$size" "$4" >> "$out/fetched.tsv"
  echo "$1 $2: status $status, $size bytes"

  if [ "$status" = 200 ] \
     && { [ -z "${5:-}" ] || grep -qE -- "$5" "$3"; }
  then
    return 0
  fi
  echo "$1 $2: FAILED"
  failed=$((failed + 1))
  if [ "$failed" -ge 3 ]
  then
    echo "Third failure, stopping."
    finish
  fi
  return 1
}

## Every month from 2010-04, when the archive begins, to the last whole one
months=()
month=2010-04
now="$(date -u +%Y-%m)"
while [ "$month" != "$now" ]
do
  months+=("$month")
  month="$(date -u -d "$month-01 +1 month" +%Y-%m)"
done
total=${#months[@]}

seen=" "
for ((period = 0; period < periods; period++))
do
  first=$((period * total / periods))
  last=$(((period + 1) * total / periods - 1))
  month="${months[$(shuf -i "$first-$last" -n 1)]}"

  page="$out/archive/$month.html"
  sleep "$lists_delay"
  fetch archive "$month" "$page" \
        "$lists/archive/html/octave-bug-tracker/$month/" \
        '\[bug #[0-9]+\]' || continue

  bug=""
  for candidate in $(grep -oE '\[bug #[0-9]+\]' "$page" | tr -dc '0-9\n' \
                     | sort -u | shuf)
  do
    case "$seen" in
      *" $candidate "*) ;;
      *) bug="$candidate"; break ;;
    esac
  done
  if [ -z "$bug" ]
  then
    echo "$month: every bug already drawn"
    continue
  fi
  seen="$seen$bug "

  page="$out/bugs/$bug.html"
  sleep "$savannah_delay"
  fetch bug "$bug" "$page" "$savannah/bugs/?$bug" \
        "<title>GNU Octave - Bugs: bug #$bug" || continue
  bugs=$((bugs + 1))

  ## Read the list on file descriptor 3, out of curl's reach
  while IFS= read -r -u 3 link
  do
    case "$link" in
      //*) link="https:$link" ;;
      /*) link="$savannah$link" ;;
    esac
    number="${link##*file_id=}"
    case "$link" in
      "$savannah"/* | https://*.gnu.org/*) ;;
      *)
        echo "file $number: FAILED, unexpected address $link"
        failed=$((failed + 1))
        continue
        ;;
    esac
    sleep "$savannah_delay"
    fetch file "$number" "$out/files/$number" "$link" \
      && files=$((files + 1))
  done 3< <(grep -oE '<!-- file --><a href="[^"]*file_id=[0-9]+"' "$page" \
            | sed -e 's/.*href="//' -e 's/"$//' -e 's/&amp;/\&/g')
done

finish
