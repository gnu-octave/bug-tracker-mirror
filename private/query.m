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

## Rows of a query as a structure array, empty if there are none
function S = query (db, sql)
  T = fetch (db, sql);
  if (isempty (T))
    S = [];
    return;
  endif
  S = table2struct (T);
  if (isscalar (S) && any (structfun (@iscell, S)))
    names = fieldnames (S);
    S = cell2struct ([struct2cell(S){:}], names, 2);
  endif
endfunction
