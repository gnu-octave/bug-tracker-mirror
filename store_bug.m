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
## @deftypefn {bug-tracker-mirror} {} store_bug (@var{db}, @var{S}, @var{fetched}, @var{filedir})
##
## Store a bug report in the database, replacing what is held of it.
##
## @code{store_bug (@var{db}, @var{S}, @var{fetched}, @var{filedir})} stores
## the report @var{S}, as returned by @code{parse_bug}, through the open
## connection @var{db}.  @var{fetched} is the time its page was read, in UTC,
## as @qcode{'YYYY-MM-DD HH:MM:SS'}.  Its attached files are read from
## @file{@var{filedir}/@var{number}}, where @var{number} is the file's number on
## Savannah.  Its name is stored but never used as a path, since it comes from
## whoever uploaded the file.
##
## The report is stored whole or not at all.
##
## @seealso{parse_bug, show_bug}
## @end deftypefn

function store_bug (db, S, fetched, filedir)

  ## Input validation
  if (nargin != 4)
    error ("store_bug: invalid number of input arguments.");
  endif

  ## Read every file before touching the database
  attachments = S.attachments;
  for ii = 1:numel (attachments)
    fid = fopen (fullfile (filedir, sprintf ("%d", attachments(ii).file)), 'r');
    if (fid < 0)
      error ("store_bug: file #%d is missing.", attachments(ii).file);
    endif
    bytes = fread (fid, Inf, '*uint8')';
    fclose (fid);
    attachments(ii).bytes = numel (bytes);
    attachments(ii).sha256 = hash ('sha256', char (bytes));
    ## A file without a zero byte is taken to be text
    attachments(ii).contents = [];
    if (all (bytes))
      attachments(ii).contents = char (bytes);
    endif
    first = 1000 * floor (S.bug / 1000);
    attachments(ii).archive = sprintf ("files-%d-%d.tar.gz", first, ...
                                       first + 999);
  endfor

  lists = {'comments', 'attachments', 'history', 'dependencies'};
  main = rmfield (S, lists);
  main.fetched = fetched;

  ## The index holds no text of its own, so its words are taken out while the
  ## tables still hold the old text, and put in once they hold the new one
  sql = {sprintf(["INSERT INTO search (search, rowid, bug, source, text) ", ...
                  "SELECT 'delete', id, bug, source, text FROM texts ", ...
                  "WHERE bug = %d"], S.bug)};
  for name = [lists, {'bugs'}]
    sql{end+1} = sprintf ("DELETE FROM %s WHERE bug = %d", name{1}, S.bug);
  endfor
  sql{end+1} = insert ('bugs', main);
  for ii = 1:numel (S.comments)
    sql{end+1} = insert ('comments', S.comments(ii), S.bug);
  endfor
  for ii = 1:numel (attachments)
    sql{end+1} = insert ('attachments', attachments(ii), S.bug);
  endfor
  for ii = 1:numel (S.history)
    row = S.history(ii);
    row.position = ii;
    sql{end+1} = insert ('history', row, S.bug);
  endfor
  for ii = 1:numel (S.dependencies)
    sql{end+1} = insert ('dependencies', S.dependencies(ii), S.bug);
  endfor
  sql{end+1} = sprintf (["INSERT INTO search (rowid, bug, source, text) ", ...
                         "SELECT id, bug, source, text FROM texts ", ...
                         "WHERE bug = %d"], S.bug);

  execute (db, 'SAVEPOINT store_bug');
  try
    for ii = 1:numel (sql)
      execute (db, sql{ii});
    endfor
  catch err
    execute (db, 'ROLLBACK TO store_bug');
    execute (db, 'RELEASE store_bug');
    rethrow (err);
  end_try_catch
  execute (db, 'RELEASE store_bug');

endfunction

function sql = insert (name, row, bug)
  if (nargin == 3)
    row.bug = bug;
  endif
  values = cellfun (@quote, struct2cell (row), 'UniformOutput', false);
  sql = sprintf ("INSERT INTO %s (%s) VALUES (%s)", name, ...
                 strjoin (fieldnames (row)', ', '), strjoin (values', ', '));
endfunction

## The sqlite package cannot bind values, and its sqlwrite does not double
## the quotes in them.
function txt = quote (value)
  if (ischar (value))
    txt = ['''', strrep(value, '''', ''''''), ''''];
  elseif (isempty (value))
    txt = 'NULL';
  else
    txt = sprintf ("%d", value);
  endif
endfunction

%!function [db, S, files] = sample ()
%!  folder = fileparts (which ('store_bug'));
%!  files = fullfile (folder, 'fixtures', 'files');
%!  S = parse_bug (fileread (fullfile (folder, 'fixtures', 'bug69085.html')));
%!  db = sqlite (':memory:', 'create');
%!  sql = fileread (fullfile (folder, 'schema.sql'));
%!  sql = regexprep (sql, '--[^\n]*', '');
%!  for cmd = strsplit (strtrim (sql), ';')(1:end-1)
%!    execute (db, cmd{1});
%!  endfor
%!endfunction
%!function out = count (db, name)
%!  T = fetch (db, ['SELECT count(*) AS n FROM ', name]);
%!  out = double (table2struct (T).n{1});
%!endfunction

%!testif ; ! isempty (pkg ("list", "sqlite"))
%! pkg load sqlite
%! [db, S, files] = sample ();
%! store_bug (db, S, '2026-12-24 09:26:09', files);
%! store_bug (db, S, '2026-12-24 09:26:09', files);
%! assert_equal (count (db, 'bugs'), 1);
%! assert_equal (count (db, 'comments'), 2);
%! assert_equal (count (db, 'attachments'), 1);
%! assert_equal (count (db, 'history'), 4);
%! assert_equal (count (db, 'search'), 4);
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! pkg load sqlite
%! [db, S, files] = sample ();
%! S.title = 'it''s; "quoted" -- α';
%! store_bug (db, S, '2026-12-24 09:26:09', files);
%! T = table2struct (fetch (db, 'SELECT title FROM bugs'));
%! assert_equal (T.title{1}, S.title);
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## A changed report leaves no old words in the index
%! pkg load sqlite
%! [db, S, files] = sample ();
%! store_bug (db, S, '2026-12-24 09:26:09', files);
%! assert_equal (count (db, "search WHERE search MATCH 'possible'"), 1);
%! S.comments(1).text = 'aardvark';
%! store_bug (db, S, '2026-12-25 09:26:09', files);
%! assert_equal (count (db, "search WHERE search MATCH 'possible'"), 0);
%! assert_equal (count (db, "search WHERE search MATCH 'aardvark'"), 1);
%! execute (db, ["INSERT INTO search (search, rank) ", ...
%!               "VALUES ('integrity-check', 1)"]);

%!error <store_bug: invalid number of input arguments.> store_bug (1)
%!error <store_bug: file #5 is missing.> ...
%! store_bug (1, struct ('attachments', struct ('file', 5, 'name', 'none')), ...
%!            '', 'nowhere')
