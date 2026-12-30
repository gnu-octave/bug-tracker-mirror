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

## Usage: fetch.sh months FROM OUTDIR
##        fetch.sh reports BUGS HELD OUTDIR
##
## Every request the mirror makes to Savannah and to the GNU mail archive.
##
## "months" saves the index page of each month of the mail archive, from FROM
## (YYYY-MM) to the current one, as OUTDIR/archive/MONTH.html.  It exits 1 if
## one is missing, apart from the current month's, which does not exist before
## its first mail.
##
## "reports" reads bug numbers from the file BUGS, one per line, and saves each
## report as OUTDIR/bugs/NUMBER.html and its attached files, apart from those
## numbered in the file HELD, as OUTDIR/files/NUMBER.  A page is saved as it
## came, but for a <base> element after <head>, with which a browser finds its
## styles and images when it is opened from disk.  A file is never saved under
## its name, which comes from whoever uploaded it.  It stops at the third
## failure in a row, or when FETCH_MINUTES have passed, and exits 1 if anything
## failed.  Status 404 does not count towards the three, since the server that
## sends it is answering.  A report that Savannah hides from visitors, such as
## one flagged as spam, is no failure at all, and is only listed.  Status 502,
## 503 or 504 is a failure only if it comes again after a minute, and once more
## five minutes later.
##
## Only what arrived whole is saved in these places.  Anything else goes to
## OUTDIR/failed, to be read.  OUTDIR/fetched.tsv lists every request, and
## OUTDIR/failed.tsv every report that is not complete, with the reason.

set -uo pipefail

usage ()
{
  echo "usage: fetch.sh months FROM OUTDIR" >&2
  echo "       fetch.sh reports BUGS HELD OUTDIR" >&2
  exit 2
}

## The variables can be set to test the script without contacting Savannah.
savannah="${SAVANNAH_URL:-https://savannah.gnu.org}"
lists="${LISTS_URL:-https://lists.gnu.org}"
savannah_delay="${SAVANNAH_DELAY:-5}"
lists_delay="${LISTS_DELAY:-10}"
savannah_pauses="${SAVANNAH_PAUSES:-60 300}"
minutes="${FETCH_MINUTES:-270}"
summary="${GITHUB_STEP_SUMMARY:-/dev/stdout}"
agent="bug-tracker-mirror (+https://github.com/gnu-octave/bug-tracker-mirror)"

failed=0
in_a_row=0
status=""
reason=""
denied="Permission Denied"
pauses=()

## fetch KIND NUMBER FILE URL [PATTERN]
## Save URL as FILE.  Succeeds if it arrived whole, with status 200 and PATTERN
## in the contents.  Otherwise "reason" says what went wrong.  While the server
## is in trouble, try again after each of the seconds in "pauses".
fetch ()
{
  local info type size code pause part="$out/failed/$1-$2"
  for pause in "$delay" "${pauses[@]}"
  do
    sleep "$pause"
    ## curl writes no file for an empty one, which would leave the error page
    ## of the attempt before in its place
    rm -f -- "$part"
    info="$(curl --silent --show-error --location --max-redirs 5 \
                 --max-time 300 --user-agent "$agent" --output "$part" \
                 --write-out '%{http_code}|%{content_type}|%{size_download}' \
                 "$4")"
    code=$?
    IFS='|' read -r status type size <<< "$info"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u '+%F %T')" "$1" \
           "$2" "$status" "$code" "${type:--}" "$size" "$4" \
           >> "$out/fetched.tsv"
    [[ "$status" = 50[234] ]] || break
  done

  if [ "$code" -eq 0 ] && [ "$status" = 200 ] \
     && { [ -z "${5:-}" ] || grep -qE -- "$5" "$part"; }
  then
    ## curl writes no file for an empty one
    [ -e "$part" ] || : > "$part"
    mv -- "$part" "$3"
    in_a_row=0
    return 0
  fi

  in_a_row=$((in_a_row + 1))
  if [ "$code" -ne 0 ]
  then
    reason="curl error $code, status $status"
  elif [ "$status" != 200 ]
  then
    reason="status $status"
    ## Only Savannah's own page, not that of a server that blocks us
    if [ "$status" = 403 ] \
       && grep -qF '<title>GNU Octave - Bugs: Exiting with Error' "$part" \
       && grep -qF "$denied" "$part"
    then
      reason="$denied"
    fi
    if [ "$status" = 404 ] || [ "$reason" = "$denied" ]
    then
      in_a_row=0
    fi
  else
    reason="not the expected page"
  fi
  return 1
}

## fail KIND NUMBER REASON [BUG]
## BUG is the report that an attached file belongs to.
fail ()
{
  echo "- $1 $2${4:+ of bug $4}: $3" >> "$summary"
  case "$1" in
    bug) printf '%s\t%s\n' "$2" "$3" >> "$out/failed.tsv" ;;
    file) printf '%s\t%s\n' "$4" "file $2: $3" >> "$out/failed.tsv" ;;
  esac
  failed=$((failed + 1))
}

prepare ()
{
  mkdir -p "$out/archive" "$out/bugs" "$out/files" "$out/failed"
  [ -e "$out/fetched.tsv" ] \
    || printf 'time\tkind\tnumber\tstatus\tcurl\ttype\tbytes\taddress\n' \
         > "$out/fetched.tsv"
}

fetch_months ()
{
  local month="$1" now
  now="$(date -u +%Y-%m)"
  delay="$lists_delay"
  while [[ ! "$month" > "$now" ]]
  do
    if ! fetch archive "$month" "$out/archive/$month.html" \
               "$lists/archive/html/octave-bug-tracker/$month/" \
               '<title>octave-bug-tracker \(date\)</title>'
    then
      if [ "$month" = "$now" ] && [ "$status" = 404 ]
      then
        echo "- archive $month: no mail yet" >> "$summary"
      else
        fail archive "$month" "$reason"
        return
      fi
    fi
    month="$(date -u -d "$month-01 +1 month" +%Y-%m)"
  done
}

fetch_reports ()
{
  local bug page link number bugs=0 files=0
  local -A held
  while read -r number
  do
    [ -z "$number" ] || held["$number"]=1
  done < "$2"
  delay="$savannah_delay"
  read -ra pauses <<< "$savannah_pauses"

  ## Read the lists on descriptors 3 and 4, out of curl's reach
  while read -r -u 3 bug
  do
    [ -n "$bug" ] || continue
    if [ "$in_a_row" -ge 3 ]
    then
      echo "- Stopped after three failures in a row." >> "$summary"
      break
    fi
    if [ "$SECONDS" -ge $((minutes * 60)) ]
    then
      echo "- Stopped after $minutes minutes." >> "$summary"
      break
    fi

    page="$out/bugs/$bug.html"
    if ! fetch bug "$bug" "$page" "$savannah/bugs/?$bug" \
               "<title>GNU Octave - Bugs: bug #$bug"
    then
      if [ "$reason" = "$denied" ]
      then
        echo "- bug $bug: hidden from visitors" >> "$summary"
        printf '%s\t%s\n' "$bug" "$reason" >> "$out/failed.tsv"
      else
        fail bug "$bug" "$reason"
      fi
      continue
    fi
    bugs=$((bugs + 1))
    LC_ALL=C sed -i "0,/<head>/s||<head><base href=\"$savannah/\">|" "$page"

    while IFS= read -r -u 4 link
    do
      case "$link" in
        //*) link="https:$link" ;;
        /*) link="$savannah$link" ;;
      esac
      number="${link##*file_id=}"
      if [ -n "${held[$number]:-}" ] || [ -e "$out/files/$number" ]
      then
        continue
      fi
      case "$link" in
        "$savannah"/* | https://*.gnu.org/*) ;;
        *)
          fail file "$number" "unexpected address $link" "$bug"
          continue
          ;;
      esac
      if fetch file "$number" "$out/files/$number" "$link"
      then
        files=$((files + 1))
      else
        fail file "$number" "$reason" "$bug"
      fi
      [ "$in_a_row" -lt 3 ] || break
    done 4< <(grep -oE '<!-- file --><a href="[^"]*file_id=[0-9]+"' "$page" \
              | sed -e 's/.*href="//' -e 's/"$//' -e 's/&amp;/\&/g')
  done 3< "$1"

  echo "- $bugs reports and $files attached files fetched." >> "$summary"
}

case "${1:-}" in
  months)
    [ $# -eq 3 ] && [[ "$2" =~ ^[0-9]{4}-(0[1-9]|1[0-2])$ ]] || usage
    out="$3"
    prepare
    fetch_months "$2"
    ;;
  reports)
    [ $# -eq 4 ] && [ -r "$2" ] && [ -r "$3" ] || usage
    out="$4"
    prepare
    fetch_reports "$2" "$3"
    ;;
  *)
    usage
    ;;
esac

if [ "$failed" -ne 0 ]
then
  echo "::error::$failed failed; see the summary."
  exit 1
fi
