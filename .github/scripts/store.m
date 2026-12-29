## Copyright (C) 2026 Andreas Bertsatos <abertsatos@biol.uoa.gr>
##
## This file is part of the bug-tracker-mirror repository for GNU Octave.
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

## Script of the daily run: store what was fetched into run/bugs.db.

pkg load sqlite
addpath (pwd ());

db = sqlite ('run/bugs.db');
[stored, failed, hidden] = store_run (db, 'run', fileread ('skipped.txt'));
close (db);
printf ("%d reports stored, %d failed, %d hidden from visitors.\n", ...
        numel (stored), numel (failed), numel (hidden));

if (! isempty (failed))
  fid = fopen ('run/trouble', 'a');
  fprintf (fid, "- Report not stored: bug #%d\n", failed);
  fclose (fid);
endif

## Savannah may have stopped showing reports to visitors altogether
if (isempty (stored) && ! isempty (hidden))
  fid = fopen ('run/trouble', 'a');
  fprintf (fid, "- No report stored, and %d hidden from visitors.\n", ...
           numel (hidden));
  fclose (fid);
endif
