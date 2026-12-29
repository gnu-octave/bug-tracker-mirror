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
