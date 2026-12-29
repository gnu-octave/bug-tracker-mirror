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
## @deftypefn {bug-tracker-mirror} {@var{S} =} parse_bug (@var{html})
##
## Read everything the mirror keeps from the page of a bug report.
##
## @code{@var{S} = parse_bug (@var{html})} takes the page as a character vector
## and returns a scalar structure.  Its fields are the columns of the
## @code{bugs} table in @file{schema.sql}, except @code{fetched}, followed by
## @code{comments}, @code{attachments}, @code{history} and @code{dependencies},
## each a structure array with one element per row of the table of that name.
##
## A page that is not a report of the Octave bug tracker, or that lacks
## something every report has, is an error, so that a page Savannah has changed
## is never stored half read.
##
## @seealso{store_bug, show_bug}
## @end deftypefn

function S = parse_bug (html)

  ## Input validation
  if (nargin != 1)
    error ("parse_bug: invalid number of input arguments.");
  endif
  if (! ischar (html))
    error ("parse_bug: HTML must be a character vector.");
  endif

  if (isempty (regexp (html, '<title>GNU Octave - Bugs: bug #\d+', 'once')))
    error ("parse_bug: not a report of the Octave bug tracker.");
  endif

  ## Number and title
  tok = need (html, ['<h1 class=''prior\w+''><i><a href="\?\d+">bug #(\d+)', ...
                     '</a></i>: (.*?)</h1>'], 'title');
  S.bug = str2double (tok{1});
  S.title = plain (tok{2});

  ## Submitter and time
  tok = need (html, 'Submitter:(?:&nbsp;|\s)*</td>\s*<td[^>]*>(.*?)</td>', ...
              'submitter');
  [S.submitter_name, S.submitter_login] = person (tok{1});
  tok = need (html, 'Submitted:(?:&nbsp;|\s)*</td>\s*<td[^>]*>(.*?)</td>', ...
              'submission time');
  S.submitted = isotime (tok{1});

  ## Fields with a help text
  labels = {'category', 'Category'; 'severity', 'Severity'; ...
            'priority', 'Priority'; 'item_group', 'Item Group'; ...
            'status', 'Status'; 'open_closed', 'Open/Closed'; ...
            'assigned_to', 'Assigned to'; ...
            'originator_name', 'Originator Name'; 'release', 'Release'; ...
            'operating_system', 'Operating System'; ...
            'fixed_release', 'Fixed Release'; ...
            'planned_release', 'Planned Release'};
  for ii = 1:rows (labels)
    tok = need (html, ['<span class=''preinput help''[^>]*>', labels{ii,2}, ...
                       ':</span>(?:</a>)?(?:&nbsp;|\s)*</td>\s*', ...
                       '<td[^>]*>(.*?)</td>'], labels{ii,2});
    S.(labels{ii,1}) = plain (tok{1});
  endfor
  tok = need (html, 'There (?:is|are) (\d+) votes? so far', 'votes');
  S.votes = str2double (tok{1});

  ## Comments, oldest first
  tok = regexp (html, ['<a id=''comment(\d+)''[^>]*>\s*([^,<]*),.*?</a>', ...
                       '(?:&nbsp;|\s)*<br />\s*', ...
                       '<div class=''tracker_comment''>(.*?)', ...
                       '</div>\s*</td>\s*<td class="[^"]*">(.*?)</td>'], ...
                'tokens');
  if (numel (tok) != numel (regexp (html, '<a id=''comment\d+''')))
    error ("parse_bug: a comment could not be read.");
  endif
  comments = struct ('number', {}, 'date', {}, 'author_name', {}, ...
                     'author_login', {}, 'role', {}, 'html', {}, 'text', {});
  for ii = 1:numel (tok)
    c.number = str2double (tok{ii}{1});
    c.date = isotime (tok{ii}{2});
    [c.author_name, c.author_login] = person (tok{ii}{4});
    role = regexp (tok{ii}{4}, '<img\s+alt="([^"]+)"', 'tokens', 'once');
    c.role = '';
    if (! isempty (role))
      c.role = plain (role{1});
    endif
    c.html = strtrim (tok{ii}{3});
    c.text = plain (tok{ii}{3});
    comments(ii) = c;
  endfor
  [~, order] = sort ([comments.number]);
  S.comments = comments(order);
  if (isempty (order) || S.comments(1).number != 0)
    error ("parse_bug: the original submission is missing.");
  endif

  ## Attached files
  tok = regexp (html, ['<!-- file --><a href="[^"]*file_id=(\d+)">', ...
                       'file #\d+:(.*?)</a> added by (.*?)', ...
                       '<span class="smaller">\([^<]*? - ([^<]*?)', ...
                       '(?: - (.*?))?\)</span>'], ...
                'tokens');
  if (numel (tok) != numel (strfind (html, '<!-- file -->')))
    error ("parse_bug: an attached file could not be read.");
  endif
  attachments = struct ('file', {}, 'comment', {}, 'name', {}, ...
                        'uploader', {}, 'type', {}, 'description', {});
  for ii = 1:numel (tok)
    a.file = str2double (tok{ii}{1});
    a.comment = [];
    for jj = 1:numel (S.comments)
      if (! isempty (regexp (S.comments(jj).text, ...
                             sprintf ("file #%d\\b", a.file), 'once')))
        a.comment = S.comments(jj).number;
        break;
      endif
    endfor
    a.name = plain (tok{ii}{2});
    a.uploader = plain (tok{ii}{3});
    a.type = plain (tok{ii}{4});
    a.description = '';
    if (numel (tok{ii}) > 4)
      a.description = plain (tok{ii}{5});
    endif
    attachments(ii) = a;
  endfor
  S.attachments = attachments;

  ## History.  A row without a date belongs to the change above it.
  history = struct ('date', {}, 'changed_by', {}, 'field', {}, ...
                    'old_value', {}, 'new_value', {});
  part = regexp (html, '<h2 id=''history''>.*', 'match', 'once');
  tok = regexp (part, '<tr class="boxitem[^"]*">(.*?)</tr>', 'tokens');
  for ii = 1:numel (tok)
    cells = regexp (tok{ii}{1}, '<td[^>]*>(.*?)</td>', 'tokens');
    if (numel (cells) != 6)
      error ("parse_bug: a row of the history could not be read.");
    endif
    cells = cellfun (@(x) plain (x{1}), cells, 'UniformOutput', false);
    if (isempty (cells{1}) && ii > 1)
      cells(1:2) = {history(ii-1).date, history(ii-1).changed_by};
    endif
    history(ii) = cell2struct (cells([1:4, 6]), fieldnames (history), 2);
  endfor
  tok = regexp (part, 'Follow (\d+) latest change', 'tokens', 'once');
  if (! isempty (tok) && str2double (tok{1}) != numel (history))
    error ("parse_bug: the history is incomplete.");
  endif
  S.history = history;

  ## Dependencies.  The reports that depend on this one are not kept, since each
  ## of them lists this one itself.
  S.dependencies = struct ('tracker', {}, 'depends_on', {});
  if (isempty (strfind (html, 'This item does not depend on any other items')))
    part = need (html, ['Depends on the following items</div>', ...
                        '<!-- end boxtitle -->(.*?)</div><!-- end box -->'], ...
                 'dependencies');
    tok = regexp (part{1}, ['<a href="/(bugs|patch|task|support)/', ...
                            '\?(\d+)"'], 'tokens');
    if (isempty (tok) || numel (tok) != numel (strfind (part{1}, '<a ')))
      error ("parse_bug: a dependency could not be read.");
    endif
    for ii = 1:numel (tok)
      S.dependencies(ii).tracker = tok{ii}{1};
      S.dependencies(ii).depends_on = str2double (tok{ii}{2});
    endfor
  endif

endfunction

## Tokens of the first match, or an error naming what is missing
function tok = need (html, pattern, what)
  tok = regexp (html, pattern, 'tokens', 'once');
  if (isempty (tok))
    error ("parse_bug: %s not found.", what);
  endif
endfunction

## Text of a piece of the page
function txt = plain (html)
  txt = regexprep (html, '\r', '');
  ## Savannah puts one space before the first line of a code block
  txt = regexprep (txt, '(<blockquote class=''verbatim''><p>) ', '$1');
  txt = regexprep (txt, '</?(p|blockquote)[^>]*>\n?', '');
  txt = regexprep (txt, '<br />\n?', "\n");
  txt = regexprep (txt, '<[^>]*>', '');
  txt = strrep (txt, '&nbsp;', ' ');
  txt = strrep (txt, char ([194, 160]), ' ');
  [tok, match] = regexp (txt, '&#(\d+);', 'tokens', 'match');
  for ii = 1:numel (tok)
    code = unicode2native (native2unicode (typecast (swapbytes ( ...
             uint32 (str2double (tok{ii}{1}))), 'uint8'), 'UTF-32BE'), 'UTF-8');
    txt = strrep (txt, match{ii}, char (code));
  endfor
  txt = strrep (txt, '&lt;', '<');
  txt = strrep (txt, '&gt;', '>');
  txt = strrep (txt, '&quot;', '"');
  txt = strrep (txt, '&amp;', '&');
  txt = strtrim (txt);
endfunction

## Name and login of a person; the login is empty for a visitor
function [name, login] = person (html)
  tok = regexp (html, '<a href="/users/([^"]+)">(.*?)</a>', 'tokens', 'once');
  if (isempty (tok))
    login = '';
    name = plain (html);
  else
    login = tok{1};
    name = regexprep (plain (tok{2}), '\s*<[^>]*>$', '');
  endif
endfunction

## Fri 18 Dec 2026 07:39:56 PM UTC as 2026-12-18 19:39:56
function txt = isotime (html)
  tok = regexp (plain (html), ['(\d+) (\w{3}) (\d{4}) (\d+):(\d+):(\d+) ', ...
                               '([AP])M UTC'], 'tokens', 'once');
  if (isempty (tok))
    error ("parse_bug: a time could not be read.");
  endif
  months = {'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', ...
            'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'};
  n = str2double (tok([1, 3:6]));
  hour = mod (n(3), 12) + 12 * strcmp (tok{7}, 'P');
  txt = sprintf ("%04d-%02d-%02d %02d:%02d:%02d", n(2), ...
                 find (strcmp (tok{2}, months)), n(1), hour, n(4), n(5));
endfunction

%!function html = page ()
%!  folder = fileparts (which ('parse_bug'));
%!  html = fileread (fullfile (folder, 'fixtures', 'bug69085.html'));
%!endfunction

%!test
%! S = parse_bug (page ());
%! assert_equal (S.bug, 69085);
%! assert_equal (S.title, ['classdef objects always count as false in if, ', ...
%!                         'while, && and ||']);
%! assert_equal (S.submitter_name, 'Andreas Bertsatos');
%! assert_equal (S.submitter_login, 'pr0m1th3as');
%! assert_equal (S.submitted, '2026-12-18 19:39:56');
%! assert_equal (S.category, 'Classdef');
%! assert_equal (S.status, 'Patch Submitted');
%! assert_equal (S.open_closed, 'Open');
%! assert_equal (S.originator_name, '');
%! assert_equal (S.release, '11.3.0');
%! assert_equal (S.fixed_release, 'None');
%! assert_equal (S.planned_release, '12.1.0 (current default)');
%! assert_equal (S.votes, 0);
%!test
%! S = parse_bug (page ());
%! assert_equal ([S.comments.number], [0, 1]);
%! assert_equal (S.comments(2).date, '2026-12-18 19:47:21');
%! assert_equal (S.comments(2).author_login, 'pr0m1th3as');
%! assert_equal (S.comments(2).role, 'Group Member');
%! lines = strsplit (S.comments(2).text, "\n", ...
%!                   'CollapseDelimiters', false);
%! k = find (strcmp (lines, '>> a && true'));
%! assert_equal (lines(k+1:k+6), ...
%!               {'ans = 1', ...
%!                '>> if (a), disp ("true"), else, disp ("false"), end', ...
%!                'true', '>> b && true', ...
%!                ['error: invalid conversion from no_logical object to ', ...
%!                 'logical value'], ''});
%! assert_equal (lines{end}, '(file #59382)');
%!test
%! S = parse_bug (page ());
%! assert_equal (S.attachments, ...
%!               struct ('file', 59382, 'comment', 1, ...
%!                       'name', 'classdef_logical.patch', ...
%!                       'uploader', 'pr0m1th3as', 'type', 'text/x-patch', ...
%!                       'description', ''));
%!test
%! S = parse_bug (strrep (page (), 'text/x-patch)', 'text/x-patch - A - (b))'));
%! assert_equal (S.attachments.type, 'text/x-patch');
%! assert_equal (S.attachments.description, 'A - (b)');
%!test
%! ## Savannah turns "comment #9" in a description into a link
%! link = '<i><a href="#comment9">comment&nbsp;#9</a></i>';
%! S = parse_bug (strrep (page (), 'text/x-patch)', ...
%!                        ['text/x-patch - patch of ', link, ')']));
%! assert_equal (S.attachments.type, 'text/x-patch');
%! assert_equal (S.attachments.description, 'patch of comment #9');
%!test
%! S = parse_bug (page ());
%! assert_equal (numel (S.history), 4);
%! assert_equal (S.history(2), ...
%!               struct ('date', '2026-12-18', 'changed_by', 'pr0m1th3as', ...
%!                       'field', 'Status', 'old_value', 'None', ...
%!                       'new_value', 'Patch Submitted'));
%!test
%! assert_equal (size (parse_bug (page ()).dependencies), [0, 0]);
%!test
%! list = ['<div class="box">', ...
%!         '<div class=''boxtitle''>Depends on the following items</div>', ...
%!         '<!-- end boxtitle --><div class=''prioreclosed''>', ...
%!         '<a href="/bugs/?44823" class=''block''>One</a></div>', ...
%!         '<div class=''priore''><a href="/patch/?10541">Two</a></div>', ...
%!         '</div><!-- end box -->'];
%! S = parse_bug (strrep (page (), ['<p>This item does not depend on any ', ...
%!                                  'other items.</p>'], list));
%! assert_equal ({S.dependencies.tracker}, {'bugs', 'patch'});
%! assert_equal ([S.dependencies.depends_on], [44823, 10541]);
%!test
%! html = strrep (page (), 'class=''priore''', 'class=''priorbclosed''');
%! S = parse_bug (html);
%! assert_equal (S.bug, 69085);
%!test
%! name = ['<a href="/users/pr0m1th3as">Andreas Bertsatos ', ...
%!         '&lt;pr0m1th3as&gt;</a>'];
%! html = strrep (page (), name, 'Anonymous');
%! S = parse_bug (strrep (html, 'alt="Group Member"', 'alt=""'));
%! assert_equal (S.comments(1).author_name, 'Anonymous');
%! assert_equal (S.comments(1).author_login, '');
%! assert_equal (S.comments(1).role, '');

%!error <parse_bug: invalid number of input arguments.> parse_bug ()
%!error <parse_bug: HTML must be a character vector.> parse_bug (1)
%!error <parse_bug: not a report of the Octave bug tracker.> ...
%! parse_bug ('<title>Checking your browser</title>')
%!error <parse_bug: Status not found.> ...
%! parse_bug (strrep (page (), 'Status:', 'State:'))
%!error <parse_bug: votes not found.> ...
%! parse_bug (strrep (page (), 'votes so far', ''))
%!error <parse_bug: a comment could not be read.> ...
%! parse_bug (strrep (page (), 'tracker_comment', 'comment'))
%!error <parse_bug: the original submission is missing.> ...
%! parse_bug (strrep (page (), 'id=''comment0''', ''))
%!error <parse_bug: an attached file could not be read.> ...
%! parse_bug (strrep (page (), '>file #', '>#'))
%!error <parse_bug: a row of the history could not be read.> ...
%! parse_bug (strrep (page (), '<td class="smaller" align="left">', ''))
%!error <parse_bug: the history is incomplete.> ...
%! parse_bug (strrep (page (), 'Follow 4', 'Follow 5'))
%!error <parse_bug: dependencies not found.> ...
%! parse_bug (strrep (page (), 'does not depend', 'depends'))
%!error <parse_bug: a dependency could not be read.> ...
%! parse_bug (strrep (page (), ['<p>This item does not depend on any ', ...
%!                              'other items.</p>'], ...
%!                    ['Depends on the following items</div>', ...
%!                     '<!-- end boxtitle --><a href="/news/?1">One</a>', ...
%!                     '</div><!-- end box -->']))
%!error <parse_bug: a time could not be read.> ...
%! parse_bug (strrep (page (), 'PM UTC', ''))
