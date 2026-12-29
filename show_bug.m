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
## @deftypefn  {bug-tracker-mirror} {} show_bug (@var{db}, @var{bug})
## @deftypefnx {bug-tracker-mirror} {@var{txt} =} show_bug (@var{db}, @var{bug})
##
## Display a bug report from the database.
##
## @code{show_bug (@var{db}, @var{bug})} displays report number @var{bug} from
## the open connection @var{db}: its fields, every comment with the oldest
## first, the attached files and the history.
##
## @code{@var{txt} = show_bug (@var{db}, @var{bug})} returns the same as a
## character vector.
##
## @seealso{parse_bug, store_bug}
## @end deftypefn

function txt = show_bug (db, bug)

  ## Input validation
  if (nargin != 2)
    error ("show_bug: invalid number of input arguments.");
  endif

  S = query (db, sprintf ("SELECT * FROM bugs WHERE bug = %d", bug));
  if (isempty (S))
    error ("show_bug: bug #%d is not in the database.", bug);
  endif
  out = {sprintf("bug #%d: %s", bug, S.title), ...
         sprintf("https://savannah.gnu.org/bugs/?%d", bug), ''};

  labels = {'Submitter', 'submitter_name'; 'Login', 'submitter_login'; ...
            'Submitted', 'submitted'; 'Votes', 'votes'; ...
            'Category', 'category'; 'Severity', 'severity'; ...
            'Priority', 'priority'; 'Item Group', 'item_group'; ...
            'Status', 'status'; 'Open/Closed', 'open_closed'; ...
            'Assigned to', 'assigned_to'; ...
            'Originator Name', 'originator_name'; 'Release', 'release'; ...
            'Operating System', 'operating_system'; ...
            'Fixed Release', 'fixed_release'; ...
            'Planned Release', 'planned_release'};
  for ii = 1:rows (labels)
    out{end+1} = sprintf ("%-17s %s", [labels{ii,1}, ':'], ...
                          num2str (S.(labels{ii,2})));
  endfor

  C = query (db, sprintf (["SELECT * FROM comments WHERE bug = %d ", ...
                           "ORDER BY number"], bug));
  for ii = 1:numel (C)
    who = C(ii).author_name;
    if (! isempty (C(ii).author_login))
      who = sprintf ("%s (%s)", who, C(ii).author_login);
    endif
    if (! isempty (C(ii).role))
      who = sprintf ("%s, %s", who, C(ii).role);
    endif
    out{end+1} = sprintf ("\n#%d  %s  %s\n", C(ii).number, C(ii).date, who);
    txt = regexprep (["\n", C(ii).text], '\n([^\n])', "\n    $1");
    out{end+1} = txt(2:end);
  endfor

  A = query (db, sprintf (["SELECT file, name, uploader, type, bytes, ", ...
                           "description FROM attachments WHERE bug = %d ", ...
                           "ORDER BY file"], bug));
  if (! isempty (A))
    out{end+1} = sprintf ("\nAttached files");
  endif
  for ii = 1:numel (A)
    bytes = 'not mirrored';
    if (! isempty (A(ii).bytes))
      bytes = sprintf ("%d bytes", A(ii).bytes);
    endif
    out{end+1} = sprintf ("    file #%d: %s, %s, %s, added by %s", ...
                          A(ii).file, A(ii).name, bytes, A(ii).type, ...
                          A(ii).uploader);
    if (! isempty (A(ii).description))
      out{end+1} = ["        ", A(ii).description];
    endif
  endfor

  D = query (db, sprintf (["SELECT tracker, depends_on FROM dependencies ", ...
                           "WHERE bug = %d"], bug));
  if (! isempty (D))
    items = cell (1, numel (D));
    for ii = 1:numel (D)
      items{ii} = sprintf ("%s #%d", D(ii).tracker, D(ii).depends_on);
    endfor
    items = strrep (items, 'bugs #', 'bug #');
    out{end+1} = sprintf ("\nDepends on %s", strjoin (items, ', '));
  endif

  H = query (db, sprintf (["SELECT * FROM history WHERE bug = %d ", ...
                           "ORDER BY position DESC"], bug));
  if (! isempty (H))
    out{end+1} = sprintf ("\nHistory");
  endif
  for ii = 1:numel (H)
    out{end+1} = sprintf ("    %s  %s  %s: %s -> %s", H(ii).date, ...
                          H(ii).changed_by, H(ii).field, H(ii).old_value, ...
                          H(ii).new_value);
  endfor

  out = [strjoin(out, "\n"), "\n"];
  if (nargout > 0)
    txt = out;
  else
    printf ("%s", out);
  endif

endfunction

%!testif ; ! isempty (pkg ("list", "sqlite"))
%! pkg load sqlite
%! folder = fileparts (which ('show_bug'));
%! db = create_db (':memory:');
%! S = parse_bug (fileread (fullfile (folder, 'fixtures', 'bug69085.html')));
%! store_bug (db, S, '2026-12-24 09:26:09', ...
%!            fullfile (folder, 'fixtures', 'files'));
%! txt = strsplit (show_bug (db, 69085), "\n");
%! assert_equal (txt{1}, ['bug #69085: classdef objects always count as ', ...
%!                        'false in if, while, && and ||']);
%! assert_equal (any (strcmp (txt, ['    file #59382: ', ...
%!               'classdef_logical.patch, 11881 bytes, text/x-patch, ', ...
%!               'added by pr0m1th3as'])), true);
%! assert_equal (any (strcmp (txt, '    >> logical (a)')), true);
%! assert_equal (txt{end-1}, ['    2026-12-18  pr0m1th3as  Attached File: ', ...
%!                            '- -> Added classdef_logical.patch, #59382']);
%! fail ('show_bug (db, 1)', 'show_bug: bug #1 is not in the database.');
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! pkg load sqlite
%! folder = fileparts (which ('show_bug'));
%! db = create_db (':memory:');
%! S = parse_bug (fileread (fullfile (folder, 'fixtures', 'bug69085.html')));
%! S.dependencies = struct ('tracker', {'bugs', 'patch'}, ...
%!                          'depends_on', {44823, 10541});
%! store_bug (db, S, '2026-12-24 09:26:09', ...
%!            fullfile (folder, 'fixtures', 'files'));
%! txt = strsplit (show_bug (db, 69085), "\n");
%! assert_equal (any (strcmp (txt, 'Depends on bug #44823, patch #10541')), ...
%!               true);
%!testif ; ! isempty (pkg ("list", "sqlite"))
%! pkg load sqlite
%! folder = fileparts (which ('show_bug'));
%! db = create_db (':memory:');
%! S = parse_bug (fileread (fullfile (folder, 'fixtures', 'bug69085.html')));
%! store_bug (db, S, '2026-12-24 09:26:09', 'nowhere', 59382);
%! txt = strsplit (show_bug (db, 69085), "\n");
%! assert_equal (any (strcmp (txt, ['    file #59382: ', ...
%!               'classdef_logical.patch, not mirrored, text/x-patch, ', ...
%!               'added by pr0m1th3as'])), true);

%!error <show_bug: invalid number of input arguments.> show_bug (1)
