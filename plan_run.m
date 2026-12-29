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
## @deftypefn {bug-tracker-mirror} {[@var{bugs}, @var{held}, @var{newest}] =} plan_run (@var{db}, @var{pages}, @var{early}, @var{skipped}, @var{now})
##
## Decide which bug reports to fetch.
##
## @code{@var{bugs} = plan_run (@var{db}, @var{pages}, @var{early},
## @var{skipped}, @var{now})} brings the table @code{pending} up to date through
## the open connection @var{db} and returns the bug numbers in it, newest first.
## @var{pages} is a cell array of character vectors with the index pages of the
## mail archive.  @var{early} is the text of @file{early.txt}, @var{skipped}
## that of @file{skipped.txt}, and @var{now} the time in UTC, as
## @qcode{'YYYY-MM-DD HH:MM:SS'}.
##
## A report is added to the table if it is
##
## @itemize
## @item named in @var{pages} or @var{early} and not in the database,
## @item named in @var{pages} on the day before it was last fetched, or later.
## The pages give the time of a mail without its time zone, hence the day
## before, or
## @item one of the 50 fetched longest ago, unless 500 are waiting already.
## This finds the changes that send no mail.
## @end itemize
##
## A report that waits already keeps its place and its reason, and one in
## @var{skipped} is taken out.
##
## @var{held} has the numbers of the attached files that need not be fetched,
## being in the database or in @var{skipped}.  @var{newest} is the day of the
## newest mail, as @qcode{'YYYY-MM-DD'}, empty if there is none.
##
## @seealso{store_run}
## @end deftypefn

function [bugs, held, newest] = plan_run (db, pages, early, skipped, now)

  ## Input validation
  if (nargin != 5)
    error ("plan_run: invalid number of input arguments.");
  endif
  if (! iscellstr (pages))
    error ("plan_run: PAGES must be a cell array of character vectors.");
  endif

  ## Every report named in a mail, with the day of the last one
  named = zeros (0, 2);
  for ii = 1:numel (pages)
    named = [named; read_index(pages{ii})];
  endfor
  named = sortrows (named);
  last = [diff(named(:,1)) != 0; true(rows (named) > 0, 1)];
  newest = '';
  if (! isempty (named))
    newest = datestr (max (named(:,2)), 'yyyy-mm-dd');
  endif
  named = named(last,:);

  skippedBugs = read_skipped (skipped, 'bug');
  skippedFiles = read_skipped (skipped, 'file');

  execute (db, 'SAVEPOINT plan_run');
  try
    execute (db, 'CREATE TEMP TABLE mail (bug INTEGER PRIMARY KEY, day TEXT)');
    if (! isempty (named))
      days = cellstr (datestr (named(:,2), 'yyyy-mm-dd'));
      values = [num2cell(named(:,1)), days]';
      sql = sprintf (",(%d,'%s')", values{:});
      execute (db, ['INSERT INTO mail VALUES ', sql(2:end)]);
    endif
    tok = regexp (early, '^\d+', 'match', 'lineanchors');
    if (! isempty (tok))
      sql = sprintf (",(%s,'')", tok{:});
      execute (db, ['INSERT OR IGNORE INTO mail VALUES ', sql(2:end)]);
    endif
    execute (db, sprintf (["INSERT OR IGNORE INTO pending (bug, since) ", ...
                           "SELECT mail.bug, '%s' FROM mail ", ...
                           "LEFT JOIN bugs ON bugs.bug = mail.bug ", ...
                           "WHERE bugs.bug IS NULL ", ...
                           "OR day >= date (fetched, '-1 day')"], now));
    execute (db, 'DROP TABLE mail');
    execute (db, sprintf (["INSERT OR IGNORE INTO pending (bug, since) ", ...
                           "SELECT bug, '%s' FROM bugs ", ...
                           "WHERE (SELECT count(*) FROM pending) < 500 ", ...
                           "ORDER BY fetched, bug LIMIT 50"], now));
    if (! isempty (skippedBugs))
      execute (db, ['DELETE FROM pending WHERE bug IN (', ...
                    strjoin(cellstr (num2str (skippedBugs)), ','), ')']);
    endif
  catch err
    execute (db, 'ROLLBACK TO plan_run');
    execute (db, 'RELEASE plan_run');
    rethrow (err);
  end_try_catch
  execute (db, 'RELEASE plan_run');

  bugs = flipud (numbers (db, 'bug', 'pending'));
  held = union (numbers (db, 'file', 'attachments'), skippedFiles, 'rows');

endfunction

## Bug number and day of every mail on an index page
function out = read_index (html)
  if (isempty (strfind (html, '<title>octave-bug-tracker (date)</title>')))
    error ("plan_run: not an index page of the mail archive.");
  endif
  [day, parts] = regexp (html, '<li><strong>(\w+ \d+, \d{4})</strong>', ...
                         'tokens', 'split');
  mail = ['<a name="\d+" href="msg\d+\.html">', ...
          '\[Octave-bug-tracker\] \[bug #(\d+)\]'];
  out = zeros (0, 2);
  for ii = 1:numel (day)
    tok = regexp (parts{ii+1}, mail, 'tokens');
    if (! isempty (tok))
      bug = str2double ([tok{:}]');
      out = [out; bug, repmat(datenum (day{ii}{1}, 'mmmm dd, yyyy'), ...
                              numel (bug), 1)];
    endif
  endfor
  ## A page with mails but no report means that its form has changed
  if (isempty (out) && ! isempty (regexp (html, 'href="msg\d+', 'once')))
    error ("plan_run: no bug report on an index page of the mail archive.");
  endif
endfunction

## A column of whole numbers, sorted.  Read as one text, which is much faster
## than a row for each.
function out = numbers (db, column, name)
  S = query (db, sprintf ("SELECT group_concat(%s) AS list FROM %s", ...
                          column, name));
  out = zeros (0, 1);
  if (! isempty (S.list))
    out = sort (sscanf (S.list, '%d,'));
  endif
endfunction

%!function hold_bug (db, bug, fetched)
%!  execute (db, sprintf (["INSERT INTO bugs (bug, title, fetched) ", ...
%!                         "VALUES (%d, 'title', '%s')"], bug, fetched));
%!endfunction
%!function html = page (varargin)
%!  html = '<title>octave-bug-tracker (date)</title>';
%!  for ii = 1:2:numel (varargin)
%!    html = [html, ...
%!            sprintf("<li><strong>%s</strong>\n<ul>\n", varargin{ii}), ...
%!            sprintf(["<li><a name=\"00001\" href=\"msg00001.html\">", ...
%!                     "[Octave-bug-tracker] [bug #%d] see [bug #1]</a>\n"], ...
%!                    varargin{ii+1})];
%!  endfor
%!endfunction

%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## Reports that are not held, newest first
%! pkg load sqlite
%! html = page ('December 29, 2026', [69155, 48807], ...
%!              'December 3, 2026', 69155);
%! [bugs, held, newest] = plan_run (create_db (':memory:'), {html}, '', '', ...
%!                                  '2026-12-29 03:17:00');
%! assert_equal (bugs, [69155; 48807]);
%! assert_equal (held, zeros (0, 1));
%! assert_equal (newest, '2026-12-29');
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## A mail the day before the report was fetched, and one two days before
%! pkg load sqlite
%! db = create_db (':memory:');
%! hold_bug (db, 10, '2026-12-20 03:20:00');
%! hold_bug (db, 20, '2026-12-20 03:20:00');
%! for bug = 101:160
%!   hold_bug (db, bug, '2026-12-01 03:20:00');
%! endfor
%! html = page ('December 19, 2026', 10, 'December 18, 2026', 20);
%! bugs = plan_run (db, {html}, '', '', '2026-12-29 03:17:00');
%! assert_equal (bugs, [150:-1:101, 10]');
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## No old reports are added while 500 are waiting
%! pkg load sqlite
%! db = create_db (':memory:');
%! hold_bug (db, 10, '2026-12-01 03:20:00');
%! html = page ('December 19, 2026', 1001:1500);
%! bugs = plan_run (db, {html}, '', '', '2026-12-29 03:17:00');
%! assert_equal (bugs, (1500:-1:1001)');
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## A report that waits already keeps its time and its reason
%! pkg load sqlite
%! db = create_db (':memory:');
%! execute (db, ["INSERT INTO pending VALUES ", ...
%!               "(10, '2026-12-01 03:17:00', 'why')"]);
%! html = page ('December 19, 2026', 10);
%! plan_run (db, {html}, '', '', '2026-12-29 03:17:00');
%! S = table2struct (fetch (db, 'SELECT * FROM pending'));
%! assert_equal (S.since{1}, '2026-12-01 03:17:00');
%! assert_equal (S.reason{1}, 'why');
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## Skipped reports and files, and files already held
%! pkg load sqlite
%! db = create_db (':memory:');
%! execute (db, "INSERT INTO attachments (file, bug, name) VALUES (7, 1, 'a')");
%! html = page ('December 19, 2026', [10, 20]);
%! skipped = "# bug 20 is fine\nbug 10 private\nfile 5 gone\n";
%! [bugs, held] = plan_run (db, {html}, '', skipped, '2026-12-29 03:17:00');
%! assert_equal (bugs, 20);
%! assert_equal (held, [5; 7]);
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## Reports older than the mail archive, one of them held, one in a mail
%! pkg load sqlite
%! db = create_db (':memory:');
%! hold_bug (db, 5, '2026-12-01 03:20:00');
%! html = page ('December 19, 2026', [7, 1001:1500]);
%! early = "# from 2009\n5\n6\n7\n";
%! bugs = plan_run (db, {html}, early, '', '2026-12-29 03:17:00');
%! assert_equal (bugs, [1500:-1:1001, 7, 6]');
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## A month without mail
%! pkg load sqlite
%! [bugs, ~, newest] = plan_run (create_db (':memory:'), {page()}, '', '', ...
%!                               '2026-12-29 03:17:00');
%! assert_equal (bugs, zeros (0, 1));
%! assert_equal (newest, '');

%!error <plan_run: invalid number of input arguments.> plan_run (1)
%!error <plan_run: PAGES must be a cell array of character vectors.> ...
%! plan_run (1, 'page', '', '', '')
%!error <plan_run: not an index page of the mail archive.> ...
%! plan_run (1, {'<title>Wait</title>'}, '', '', '')
%!error <plan_run: no bug report on an index page of the mail archive.> ...
%! plan_run (1, {['<title>octave-bug-tracker (date)</title>', ...
%!                '<a href="msg00001.html">']}, '', '', '')
