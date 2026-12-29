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

## Usage: publish.sh get RELEASE DIR
##        publish.sh complete RELEASE DIR
##        publish.sh pack DIR
##        publish.sh put RELEASE DIR
##
## Everything that has to do with the release that holds the data: the database
## of each of the last seven days, bugs-YYYY-MM-DD.db.gz, and the original pages
## and files of every 1000 bug numbers, such as files-69000-69999.tar.gz.
##
## "get" saves the newest database as DIR/bugs.db and its day in DIR/day.  It
## exits 1 if there is none.
##
## "complete" adds to each folder in DIR/archives what the published archive of
## that name holds, except what the folder has already.
##
## "pack" makes the database and the archives in DIR/out, which must not exist,
## from DIR/bugs.db and DIR/archives.
##
## "put" publishes what is in DIR/out, the database last, and deletes the
## databases older than the last seven.
##
## GitHub cannot replace a file of a release.  A new one is uploaded as
## NAME.new, the old one is deleted, and the new one renamed.  If that is cut
## off, NAME.new stands for NAME until the next "put" finishes it.
##
## Needs gh, with GH_TOKEN and GH_REPO set.

set -euo pipefail

## A failed request in $(...) stops the script too, and never passes for an
## empty release
shopt -s inherit_errexit

usage ()
{
  echo "usage: publish.sh get|complete|put RELEASE DIR" >&2
  echo "       publish.sh pack DIR" >&2
  exit 2
}

## GitHub wants every file under 2 GiB
limit="${SIZE_LIMIT:-2040109465}"
keep=7

## The files of the release, a line for each: number, a tab, name.  One whose
## upload was cut off is not listed.
assets ()
{
  local id
  id="$(gh api "repos/$GH_REPO/releases/tags/$release" --jq .id)"
  gh api --paginate "repos/$GH_REPO/releases/$id/assets?per_page=100" \
     --jq '.[] | select (.state == "uploaded") | "\(.id)\t\(.name)"'
}

## number NAME: its number in "$list", empty if it is not there
number ()
{
  awk -F '\t' -v name="$1" '$2 == name { print $1 }' <<< "$list"
}

databases ()
{
  cut -f 2 <<< "$list" \
    | grep -E '^bugs-[0-9]{4}-[0-9]{2}-[0-9]{2}\.db\.gz$' | sort || true
}

rename_asset ()
{
  gh api --method PATCH "repos/$GH_REPO/releases/assets/$1" -f name="$2" \
     --silent
}

delete_asset ()
{
  gh api --method DELETE "repos/$GH_REPO/releases/assets/$1" --silent
}

download ()
{
  gh release download "$release" --repo "$GH_REPO" --pattern "$1" \
     --dir "$dir" --clobber
}

get ()
{
  local name
  list="$(assets)"
  name="$(databases | tail -n 1)"
  if [ -z "$name" ]
  then
    echo "::error::The release $release holds no database."
    exit 1
  fi
  mkdir -p "$dir"
  download "$name"
  gunzip -c "$dir/$name" > "$dir/bugs.db"
  rm -- "${dir:?}/${name:?}"
  name="${name#bugs-}"
  echo "${name%.db.gz}" > "$dir/day"
  echo "Database of $(cat "$dir/day")."
}

complete ()
{
  local folder name
  list="$(assets)"
  for folder in "$dir"/archives/files-*/
  do
    [ -d "$folder" ] || continue
    name="$(basename "$folder").tar.gz"
    if [ -z "$(number "$name")" ]
    then
      name="$name.new"
      [ -n "$(number "$name")" ] || continue
    fi
    download "$name"
    tar --extract --gzip --file "$dir/$name" --directory "$folder" \
        --skip-old-files
    rm -- "${dir:?}/${name:?}"
    echo "Completed $(basename "$folder")."
  done
}

pack ()
{
  local folder file size
  mkdir "$dir/out"
  for folder in "$dir"/archives/files-*/
  do
    [ -d "$folder" ] || continue
    (cd "$folder" && find . -type f -printf '%P\n' | LC_ALL=C sort) \
      | tar --create --gzip --owner=0 --group=0 \
            --file "$dir/out/$(basename "$folder").tar.gz" \
            --directory "$folder" --files-from -
  done
  gzip -c "$dir/bugs.db" > "$dir/out/bugs-$(date -u +%F).db.gz"

  for file in "$dir"/out/*
  do
    size="$(stat -c %s "$file")"
    echo "$(basename "$file"): $size bytes"
    if [ "$size" -gt "$limit" ]
    then
      echo "::error::$(basename "$file") is too large for a release."
      exit 1
    fi
  done
}

## replace FILE
replace ()
{
  local name old
  name="$(basename "$1")"
  mv -- "$1" "$1.new"
  gh release upload "$release" "$1.new" --repo "$GH_REPO" --clobber
  list="$(assets)"
  old="$(number "$name")"
  [ -z "$old" ] || delete_asset "$old"
  rename_asset "$(number "$name.new")" "$name"
  echo "Published $name."
}

put ()
{
  local id name file
  list="$(assets)"

  ## Finish what an earlier run left
  while IFS=$'\t' read -r id name
  do
    case "$name" in
      *.new)
        if [ -n "$(number "${name%.new}")" ]
        then
          delete_asset "$id"
        else
          rename_asset "$id" "${name%.new}"
        fi
        ;;
    esac
  done <<< "$list"

  for file in "$dir"/out/files-*.tar.gz "$dir"/out/bugs-*.db.gz
  do
    [ -e "$file" ] || continue
    replace "$file"
  done

  list="$(assets)"
  databases | head -n -"$keep" | while read -r name
  do
    delete_asset "$(number "$name")"
    echo "Deleted $name."
  done
}

case "${1:-}" in
  get | complete | put)
    [ $# -eq 3 ] || usage
    release="$2"
    dir="$3"
    "$1"
    ;;
  pack)
    [ $# -eq 2 ] || usage
    dir="$2"
    pack
    ;;
  *)
    usage
    ;;
esac
