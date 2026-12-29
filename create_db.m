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

## -*- texinfo -*-
## @deftypefn {bug-tracker-mirror} {@var{db} =} create_db (@var{file})
##
## Create an empty database.
##
## @code{@var{db} = create_db (@var{file})} creates the SQLite database
## @var{file} with the tables in @file{schema.sql} and returns the connection to
## it.  With @qcode{':memory:'} it is kept in memory only.
##
## @seealso{store_run, plan_run}
## @end deftypefn

function db = create_db (file)

  ## Input validation
  if (nargin != 1)
    error ("create_db: invalid number of input arguments.");
  endif
  if (exist (file, 'file'))
    error ("create_db: '%s' exists already.", file);
  endif

  sql = fileread (fullfile (fileparts (mfilename ('fullpath')), 'schema.sql'));
  sql = strtrim (regexprep (sql, '--[^\n]*', ''));
  db = sqlite (file, 'create');
  for cmd = strsplit (sql, ';')(1:end-1)
    execute (db, cmd{1});
  endfor

endfunction

%!testif ; ! isempty (pkg ("list", "sqlite"))
%! pkg load sqlite
%! T = fetch (create_db (':memory:'), 'SELECT * FROM bugs');
%! assert_equal (isempty (T), true);

%!error <create_db: invalid number of input arguments.> create_db ()
%!error <create_db: '.*create_db.m' exists already.> ...
%! create_db (which ('create_db'))
