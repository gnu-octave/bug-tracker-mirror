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
## @deftypefn {bug-tracker-mirror} {} check_db (@var{db}, @var{folder}, @var{atleast})
##
## Check the database before it is published.
##
## @code{check_db (@var{db}, @var{folder}, @var{atleast})} is an error that
## names everything wrong with the open database @var{db}, unless
##
## @itemize
## @item SQLite finds it intact,
## @item the search index agrees with the text,
## @item it holds at least @var{atleast} reports, the number in the database
## before it, and
## @item every folder in @var{folder}, each with the whole contents of the
## archive it is named after, holds the page of every report and every attached
## file that the database says is in it, unchanged.
## @end itemize
##
## @seealso{store_run}
## @end deftypefn

function check_db (db, folder, atleast)

  ## Input validation
  if (nargin != 3)
    error ("check_db: invalid number of input arguments.");
  endif

  wrong = {};
  S = query (db, 'SELECT * FROM pragma_integrity_check');
  if (! strcmp (S(1).integrity_check, 'ok'))
    wrong{end+1} = sprintf ("SQLite: %s", S(1).integrity_check);
  endif

  try
    execute (db, ["INSERT INTO search (search, rank) ", ...
                  "VALUES ('integrity-check', 1)"]);
  catch
    wrong{end+1} = 'the search index does not agree with the text';
  end_try_catch

  S = query (db, 'SELECT count(*) AS n FROM bugs');
  if (S.n < atleast)
    wrong{end+1} = sprintf ("%d reports, fewer than the %d before", S.n, ...
                            atleast);
  endif

  archives = dir (fullfile (folder, 'files-*'));
  for ii = 1:numel (archives)
    name = archives(ii).name;
    range = sscanf (name, 'files-%d-%d');
    S = query (db, sprintf (["SELECT bug FROM bugs ", ...
                             "WHERE bug BETWEEN %d AND %d"], range));
    for jj = 1:numel (S)
      page = fullfile (folder, name, 'pages', sprintf ("%d.html", S(jj).bug));
      if (! exist (page, 'file'))
        wrong{end+1} = sprintf ("the page of bug #%d is not in %s", ...
                                S(jj).bug, name);
      endif
    endfor
    S = query (db, sprintf (["SELECT file, sha256 FROM attachments ", ...
                             "WHERE archive = '%s.tar.gz'"], name));
    for jj = 1:numel (S)
      file = fullfile (folder, name, 'files', sprintf ("%d", S(jj).file));
      if (! exist (file, 'file'))
        wrong{end+1} = sprintf ("file #%d is not in %s", S(jj).file, name);
      elseif (! strcmp (sha256 (file), S(jj).sha256))
        wrong{end+1} = sprintf ("file #%d in %s has changed", S(jj).file, name);
      endif
    endfor
  endfor

  if (! isempty (wrong))
    error ("check_db: %s.", strjoin (wrong, '; '));
  endif

endfunction

## Read as bytes, since fileread may convert those above 127
function out = sha256 (file)
  fid = fopen (file, 'r');
  out = hash ('sha256', char (fread (fid, Inf, '*uint8')'));
  fclose (fid);
endfunction

%!function [db, folder] = stored_sample ()
%!  from = fullfile (fileparts (which ('check_db')), 'fixtures');
%!  db = create_db (':memory:');
%!  S = parse_bug (fileread (fullfile (from, 'bug69085.html')));
%!  store_bug (db, S, '2026-12-24 09:26:09', fullfile (from, 'files'));
%!  folder = tempname ();
%!  target = fullfile (folder, 'files-69000-69999');
%!  mkdir (fullfile (target, 'pages'));
%!  mkdir (fullfile (target, 'files'));
%!  copyfile (fullfile (from, 'bug69085.html'), ...
%!            fullfile (target, 'pages', '69085.html'));
%!  copyfile (fullfile (from, 'files', '59382'), fullfile (target, 'files'));
%!endfunction
%!function remove (folder)
%!  confirm_recursive_rmdir (false, 'local');
%!  rmdir (folder, 's');
%!endfunction

%!testif ; ! isempty (pkg ("list", "sqlite"))
%! pkg load sqlite
%! [db, folder] = stored_sample ();
%! unwind_protect
%!   check_db (db, folder, 1);
%! unwind_protect_cleanup
%!   remove (folder);
%! end_unwind_protect
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## Reports have gone missing
%! pkg load sqlite
%! [db, folder] = stored_sample ();
%! unwind_protect
%!   fail ('check_db (db, folder, 2)', ...
%!         'check_db: 1 reports, fewer than the 2 before.');
%! unwind_protect_cleanup
%!   remove (folder);
%! end_unwind_protect
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## A text changed without the search index
%! pkg load sqlite
%! [db, folder] = stored_sample ();
%! unwind_protect
%!   execute (db, "UPDATE comments SET text = 'aardvark'");
%!   fail ('check_db (db, folder, 1)', ...
%!         'check_db: the search index does not agree with the text.');
%! unwind_protect_cleanup
%!   remove (folder);
%! end_unwind_protect
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## An archive without its page and its file
%! pkg load sqlite
%! [db, folder] = stored_sample ();
%! unwind_protect
%!   delete (fullfile (folder, 'files-69000-69999', 'pages', '69085.html'));
%!   delete (fullfile (folder, 'files-69000-69999', 'files', '59382'));
%!   fail ('check_db (db, folder, 1)', ...
%!         ['check_db: the page of bug #69085 is not in ', ...
%!          'files-69000-69999; file #59382 is not in files-69000-69999.']);
%! unwind_protect_cleanup
%!   remove (folder);
%! end_unwind_protect
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## A file that has changed
%! pkg load sqlite
%! [db, folder] = stored_sample ();
%! unwind_protect
%!   file = fullfile (folder, 'files-69000-69999', 'files', '59382');
%!   fid = fopen (file, 'a');
%!   fputs (fid, 'x');
%!   fclose (fid);
%!   fail ('check_db (db, folder, 1)', ...
%!         'check_db: file #59382 in files-69000-69999 has changed.');
%! unwind_protect_cleanup
%!   remove (folder);
%! end_unwind_protect

%!testif ; ! isempty (pkg ("list", "sqlite"))
%! ## A file with every byte there is
%! pkg load sqlite
%! [db, folder] = stored_sample ();
%! unwind_protect
%!   files = fullfile (folder, 'files-69000-69999', 'files');
%!   fid = fopen (fullfile (files, '59382'), 'w');
%!   fwrite (fid, 0:255);
%!   fclose (fid);
%!   from = fullfile (fileparts (which ('check_db')), 'fixtures');
%!   S = parse_bug (fileread (fullfile (from, 'bug69085.html')));
%!   store_bug (db, S, '2026-12-24 09:26:09', files);
%!   check_db (db, folder, 1);
%! unwind_protect_cleanup
%!   remove (folder);
%! end_unwind_protect

%!error <check_db: invalid number of input arguments.> check_db (1)
