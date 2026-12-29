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

## Script of the daily run: decide what to fetch.
##
## Reads run/bugs.db, or creates it, and the index pages in run/archive.
## Writes the bug numbers to fetch to run/bugs.txt, the files not to fetch to
## run/held.txt and the number of reports held to run/before.
##
## With LIMIT set, only that many reports are listed, spread evenly over all.

pkg load sqlite
addpath (pwd ());

function write (name, fmt, value)
  fid = fopen (fullfile ('run', name), 'a');
  fprintf (fid, fmt, value);
  fclose (fid);
endfunction

if (exist ('run/bugs.db', 'file'))
  db = sqlite ('run/bugs.db');
  ## Convert a database from before dependencies had the column "tracker"
  if (isempty (fetch (db, ["SELECT name FROM pragma_table_info ", ...
                           "('dependencies') WHERE name = 'tracker'"])))
    sql = regexprep (fileread ('schema.sql'), '--[^\n]*', '');
    sql = regexp (sql, 'CREATE TABLE dependencies [^;]*', 'match', 'once');
    execute (db, 'CREATE TEMP TABLE old AS SELECT * FROM dependencies');
    execute (db, 'DROP TABLE dependencies');
    execute (db, sql);
    execute (db, ["INSERT INTO dependencies (bug, tracker, depends_on) ", ...
                  "SELECT bug, 'bugs', depends_on FROM old"]);
    execute (db, 'DROP TABLE old');
  endif
else
  db = create_db ('run/bugs.db');
endif

pages = {};
for page = dir ('run/archive/*.html')'
  pages{end+1} = fileread (fullfile ('run', 'archive', page.name));
endfor
today = gmtime (time ());
[bugs, held, newest] = plan_run (db, pages, fileread ('early.txt'), ...
                                 fileread ('skipped.txt'), ...
                                 strftime ('%Y-%m-%d %H:%M:%S', today));

before = table2struct (fetch (db, 'SELECT count(*) AS n FROM bugs')).n;
if (iscell (before))
  before = before{1};
endif
close (db);
printf ("%d reports held, %d to fetch, newest mail of %s.\n", before, ...
        numel (bugs), newest);

limit = str2double (getenv ('LIMIT'));
if (limit < numel (bugs))
  bugs = bugs(round (linspace (1, numel (bugs), limit)));
endif
write ('bugs.txt', "%d\n", bugs);
write ('held.txt', "%d\n", held);
write ('before', "%d\n", before);

if (isempty (newest) || datenum (newest, 'yyyy-mm-dd') < now () - 14)
  write ('trouble', "- No mail from the bug tracker for %d days.\n", 14);
endif
