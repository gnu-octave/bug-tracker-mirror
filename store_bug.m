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
## @deftypefn  {bug-tracker-mirror} {} store_bug (@var{db}, @var{S}, @var{fetched}, @var{filedir})
## @deftypefnx {bug-tracker-mirror} {} store_bug (@dots{}, @var{skipped})
##
## Store a bug report in the database, replacing what is held of it.
##
## @code{store_bug (@var{db}, @var{S}, @var{fetched}, @var{filedir})} stores
## the report @var{S}, as returned by @code{parse_bug}, through the open
## connection @var{db}.  @var{fetched} is the time its page was read, in UTC,
## as @qcode{'YYYY-MM-DD HH:MM:SS'}.  Its attached files are read from
## @file{@var{filedir}/@var{number}}, where @var{number} is the file's number on
## Savannah.  Its name is stored but never used as a path, since it comes from
## whoever uploaded the file.  A file that is not there is taken from the
## database, if that holds it already.
##
## @code{store_bug (@dots{}, @var{skipped})} also accepts the files numbered in
## @var{skipped} when they are neither there nor in the database.  Only what
## the page says of them is stored.
##
## The report is stored whole or not at all.
##
## @seealso{parse_bug, show_bug}
## @end deftypefn

function store_bug (db, S, fetched, filedir, skipped = [])

  ## Input validation
  if (nargin < 4)
    error ("store_bug: invalid number of input arguments.");
  endif

  ## Read every file before touching the database
  attachments = S.attachments;
  for ii = 1:numel (attachments)
    number = attachments(ii).file;
    fid = fopen (fullfile (filedir, sprintf ("%d", number)), 'r');
    if (fid < 0)
      held = query (db, sprintf (["SELECT bytes, sha256, contents, ", ...
                                  "archive FROM attachments ", ...
                                  "WHERE file = %d"], number));
      if (isempty (held) && ! any (skipped == number))
        error ("store_bug: file #%d is missing.", number);
      endif
      for name = {'bytes', 'sha256', 'contents', 'archive'}
        attachments(ii).(name{1}) = [];
        if (! isempty (held))
          attachments(ii).(name{1}) = held.(name{1});
        endif
      endfor
      continue;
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
    attachments(ii).archive = [archive_name(S.bug), '.tar.gz'];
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

%!function [db, S, files] = sample ()
%!  folder = fileparts (which ('store_bug'));
%!  files = fullfile (folder, 'fixtures', 'files');
%!  S = parse_bug (fileread (fullfile (folder, 'fixtures', 'bug69085.html')));
%!  db = create_db (':memory:');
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
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## A word is found by its stem
%! pkg load sqlite
%! [db, S, files] = sample ();
%! S.comments(1).text = 'This line crashes Octave';
%! store_bug (db, S, '2026-12-24 09:26:09', files);
%! assert_equal (count (db, "search WHERE search MATCH 'crash'"), 1);
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## An attached file that is held already need not be there
%! pkg load sqlite
%! [db, S, files] = sample ();
%! store_bug (db, S, '2026-12-24 09:26:09', files);
%! sql = 'SELECT bytes, sha256, contents, archive FROM attachments';
%! before = table2struct (fetch (db, sql));
%! store_bug (db, S, '2026-12-25 09:26:09', 'nowhere');
%! assert_equal (table2struct (fetch (db, sql)), before);
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## A skipped file is stored without its contents
%! pkg load sqlite
%! [db, S] = sample ();
%! store_bug (db, S, '2026-12-24 09:26:09', 'nowhere', S.attachments.file);
%! assert_equal (count (db, 'attachments WHERE bytes IS NULL'), 1);

%!error <store_bug: invalid number of input arguments.> store_bug (1)
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! pkg load sqlite
%! [db, S] = sample ();
%! fail ("store_bug (db, S, '', 'nowhere')", ...
%!       'store_bug: file #59382 is missing.');
