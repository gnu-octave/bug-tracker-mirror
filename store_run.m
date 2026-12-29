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
## @deftypefn {bug-tracker-mirror} {[@var{stored}, @var{failed}, @var{hidden}] =} store_run (@var{db}, @var{folder}, @var{skipped})
##
## Store the bug reports that were fetched.
##
## @code{@var{stored} = store_run (@var{db}, @var{folder}, @var{skipped})}
## stores every page in @file{@var{folder}/bugs}, with its attached files in
## @file{@var{folder}/files}, through the open connection @var{db}, and returns
## the bug numbers stored.  @var{skipped} is the text of @file{skipped.txt}.
## A page counts as fetched when its file was last written.
##
## A report that is stored leaves the table @code{pending}.  Its page and files
## are moved to @file{@var{folder}/archives}, into a folder named after the
## archive they belong to.
##
## @var{failed} has the numbers of the reports that could not be stored.  What
## the database holds of them does not change, and they stay in @code{pending}
## with the reason.  It includes the reports in @file{@var{folder}/failed.tsv},
## which @file{fetch.sh} writes.
##
## @var{hidden} has the numbers of the reports that Savannah hides from
## visitors, such as one flagged as spam.  They stay in @code{pending} as well,
## since they may be shown again, but are not in @var{failed}.
##
## The database is compacted at the end.
##
## @seealso{plan_run, store_bug, check_db}
## @end deftypefn

function [stored, failed, hidden] = store_run (db, folder, skipped)

  ## Input validation
  if (nargin != 3)
    error ("store_run: invalid number of input arguments.");
  endif
  if (! isfolder (fullfile (folder, 'bugs')))
    error ("store_run: no folder 'bugs' in FOLDER.");
  endif

  files = fullfile (folder, 'files');
  skippedFiles = read_skipped (skipped, 'file');

  ## Reports that did not arrive whole
  bad = zeros (0, 1);
  reasons = cell (0, 1);
  list = fullfile (folder, 'failed.tsv');
  if (exist (list, 'file'))
    tok = regexp (fileread (list), '^(\d+)\t([^\n]*)$', 'tokens', ...
                  'lineanchors');
    tok = vertcat (tok{:});
    bad = str2double (tok(:,1));
    reasons = tok(:,2);
  endif

  pages = dir (fullfile (folder, 'bugs', '*.html'));
  stored = zeros (0, 1);
  for ii = 1:numel (pages)
    bug = sscanf (pages(ii).name, '%d.html');
    page = fullfile (folder, 'bugs', pages(ii).name);
    try
      S = parse_bug (fileread (page));
      if (S.bug != bug)
        error ("store_run: the page is that of bug #%d.", S.bug);
      endif
      fetched = strftime ('%Y-%m-%d %H:%M:%S', gmtime (stat (page).mtime));
      store_bug (db, S, fetched, files, skippedFiles);
    catch err
      bad(end+1,1) = bug;
      reasons{end+1,1} = err.message;
      continue;
    end_try_catch
    stored(end+1,1) = bug;
    execute (db, sprintf ("DELETE FROM pending WHERE bug = %d", bug));

    ## Page and files go where their archive is made
    target = fullfile (folder, 'archives', archive_name (bug));
    move (page, fullfile (target, 'pages'));
    for jj = 1:numel (S.attachments)
      name = fullfile (files, sprintf ("%d", S.attachments(jj).file));
      if (exist (name, 'file'))
        move (name, fullfile (target, 'files'));
      endif
    endfor
  endfor
  stored = sort (stored);

  failed = setdiff (bad, stored);
  failed = failed(:);
  for ii = 1:numel (failed)
    reason = strjoin (reasons(bad == failed(ii))', '; ');
    execute (db, sprintf (["INSERT INTO pending (bug, since, reason) ", ...
                           "VALUES (%d, datetime ('now'), %s) ", ...
                           "ON CONFLICT (bug) DO UPDATE ", ...
                           "SET reason = excluded.reason"], ...
                          failed(ii), quote (reason)));
  endfor

  hidden = intersect (failed, bad(strcmp (reasons, 'Permission Denied')));
  hidden = hidden(:);
  failed = setdiff (failed, hidden);
  failed = failed(:);

  execute (db, "INSERT INTO search (search) VALUES ('optimize')");
  execute (db, 'VACUUM');

endfunction

function move (name, target)
  if (! isfolder (target))
    mkdir (target);
  endif
  [ok, msg] = movefile (name, target, 'f');
  if (! ok)
    error ("store_run: cannot move '%s': %s", name, msg);
  endif
endfunction

%!function folder = fetched_sample ()
%!  ## The sample report, as fetch.sh leaves it
%!  from = fullfile (fileparts (which ('store_run')), 'fixtures');
%!  folder = tempname ();
%!  mkdir (fullfile (folder, 'bugs'));
%!  mkdir (fullfile (folder, 'files'));
%!  copyfile (fullfile (from, 'bug69085.html'), ...
%!            fullfile (folder, 'bugs', '69085.html'));
%!  copyfile (fullfile (from, 'files', '59382'), fullfile (folder, 'files'));
%!endfunction
%!function put (folder, name, txt)
%!  fid = fopen (fullfile (folder, name), 'w');
%!  fputs (fid, txt);
%!  fclose (fid);
%!endfunction
%!function remove (folder)
%!  confirm_recursive_rmdir (false, 'local');
%!  rmdir (folder, 's');
%!endfunction
%!function S = waiting (db)
%!  S = table2struct (fetch (db, 'SELECT * FROM pending'));
%!endfunction

%!testif ; ! isempty (pkg ("list", "sqlite"))
%! pkg load sqlite
%! db = create_db (':memory:');
%! execute (db, "INSERT INTO pending VALUES (69085, '2026-12-01', 'why')");
%! folder = fetched_sample ();
%! unwind_protect
%!   [stored, failed] = store_run (db, folder, '');
%!   assert_equal (stored, 69085);
%!   assert_equal (failed, zeros (0, 1));
%!   assert_equal (isempty (fetch (db, 'SELECT * FROM pending')), true);
%!   target = fullfile (folder, 'archives', 'files-69000-69999');
%!   assert_equal (exist (fullfile (target, 'pages', '69085.html')), 2);
%!   assert_equal (exist (fullfile (target, 'files', '59382')), 2);
%!   assert_equal (exist (fullfile (folder, 'bugs', '69085.html')), 0);
%! unwind_protect_cleanup
%!   remove (folder);
%! end_unwind_protect
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## A file that did not arrive; the report keeps its place in the queue
%! pkg load sqlite
%! db = create_db (':memory:');
%! execute (db, ["INSERT INTO pending (bug, since) ", ...
%!               "VALUES (69085, '2026-12-01')"]);
%! folder = fetched_sample ();
%! unwind_protect
%!   delete (fullfile (folder, 'files', '59382'));
%!   put (folder, 'failed.tsv', "69085\tfile 59382: status 404\n");
%!   [stored, failed] = store_run (db, folder, '');
%!   assert_equal (stored, zeros (0, 1));
%!   assert_equal (failed, 69085);
%!   S = waiting (db);
%!   assert_equal (S.since{1}, '2026-12-01');
%!   assert_equal (S.reason{1}, ['file 59382: status 404; ', ...
%!                               'store_bug: file #59382 is missing.']);
%!   assert_equal (exist (fullfile (folder, 'bugs', '69085.html')), 2);
%! unwind_protect_cleanup
%!   remove (folder);
%! end_unwind_protect
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## The same file, once it is in skipped.txt
%! pkg load sqlite
%! folder = fetched_sample ();
%! unwind_protect
%!   delete (fullfile (folder, 'files', '59382'));
%!   [stored, failed] = store_run (create_db (':memory:'), folder, ...
%!                                 'file 59382 deleted');
%!   assert_equal (stored, 69085);
%!   assert_equal (failed, zeros (0, 1));
%! unwind_protect_cleanup
%!   remove (folder);
%! end_unwind_protect
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## A page that did not arrive, one that is refused and one of another bug
%! pkg load sqlite
%! db = create_db (':memory:');
%! folder = fetched_sample ();
%! unwind_protect
%!   movefile (fullfile (folder, 'bugs', '69085.html'), ...
%!             fullfile (folder, 'bugs', '7.html'));
%!   put (folder, fullfile ('bugs', '8.html'), 'Wait');
%!   put (folder, 'failed.tsv', "9\tstatus 503\n");
%!   [stored, failed] = store_run (db, folder, '');
%!   assert_equal (stored, zeros (0, 1));
%!   assert_equal (failed, [7; 8; 9]);
%!   reasons = {waiting(db).reason}{1}(:);
%!   assert_equal (reasons, {'store_run: the page is that of bug #69085.'; ...
%!                 'parse_bug: not a report of the Octave bug tracker.'; ...
%!                 'status 503'});
%! unwind_protect_cleanup
%!   remove (folder);
%! end_unwind_protect

%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## A report that is hidden from visitors waits, but has not failed
%! pkg load sqlite
%! db = create_db (':memory:');
%! folder = fetched_sample ();
%! unwind_protect
%!   put (folder, 'failed.tsv', "8\tPermission Denied\n9\tstatus 503\n");
%!   [stored, failed, hidden] = store_run (db, folder, '');
%!   assert_equal (stored, 69085);
%!   assert_equal (failed, 9);
%!   assert_equal (hidden, 8);
%!   assert_equal ({waiting(db).reason}{1}(:), ...
%!                 {'Permission Denied'; 'status 503'});
%! unwind_protect_cleanup
%!   remove (folder);
%! end_unwind_protect
%!error <store_run: invalid number of input arguments.> store_run (1)
%!error <store_run: no folder 'bugs' in FOLDER.> store_run (1, 'nowhere', '')
