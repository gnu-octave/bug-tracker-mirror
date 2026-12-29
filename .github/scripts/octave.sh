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

## Usage: octave.sh SCRIPT
##
## Run a script of this folder with the Octave image, in the current folder and
## without network, since it reads what strangers wrote.

set -euo pipefail

exec docker run --rm --network none --user "$(id -u):$(id -g)" \
     --env HOME=/tmp --env LIMIT \
     --volume "$PWD:/work" --workdir /work octave \
     octave-cli --norc --no-history ".github/scripts/$1"
