## diag_octave_depfun.m
## Run this from the same directory as octave_depfun.m and demo_octave_depfun.m
## It prints exactly what each internal step produces so we can see where 0-deps comes from.

printf('=== OCTAVE / SYSTEM INFO ===\n');
printf('Octave version : %s\n', version());
printf('pwd            : %s\n', pwd());
printf('this file      : %s\n', which('diag_octave_depfun'));

printf('\n=== STEP 1: octave_config_info ===\n');
octave_share = '';
try
  octave_share = octave_config_info('fcnfiledir');
  printf('fcnfiledir = "%s"  (len=%d)\n', octave_share, numel(octave_share));
catch e
  printf('octave_config_info FAILED: %s\n', e.message);
end_try_catch

printf('\n=== STEP 2: fileattrib on demo file ===\n');
f = 'demo_octave_depfun.m';
[st, info] = fileattrib(f);
printf('fileattrib status = %d\n', st);
if st
  printf('info.Name = "%s"\n', info.Name);
else
  printf('fileattrib FAILED — does demo_octave_depfun.m exist in pwd?\n');
  printf('exist check: %d\n', exist(f, 'file'));
endif

printf('\n=== STEP 3: which() output format ===\n');
for nm = {'printf', 'numel', 'sum', 'sin', 'zeros'}
  w = which(nm{1});
  printf('which(%-10s) = "%s"\n', nm{1}, w);
endfor

printf('\n=== STEP 4: read demo file ===\n');
fid = fopen('demo_octave_depfun.m', 'r');
if fid == -1
  printf('ERROR: cannot open demo_octave_depfun.m\n');
else
  raw = fread(fid, Inf, 'uint8=>char');
  fclose(fid);
  content = raw(:)';
  printf('Read %d bytes OK\n', numel(content));
endif

printf('\n=== STEP 5: od_local_fns on demo ===\n');
toks = regexp(content, ...
  '(?m)^\s*function\s+(?:[^=\n]+=\s*)?([a-zA-Z_][a-zA-Z0-9_]*)\s*[(\n\r]', ...
  'tokens');
printf('Local function tokens found: %d\n', numel(toks));
for k = 1:numel(toks)
  printf('  local fn: "%s"\n', toks{k}{1});
endfor

printf('\n=== STEP 6: od_strip on demo ===\n');
## Inline the three regexprep steps
stripped = regexprep(content, '"(?:[^"\\]|\\.)*"', '""');
printf('After step1 (dq strings): %d chars\n', numel(stripped));

stripped = regexprep(stripped, "(?<![\\w\\]\\)\\}])'[^'\\n]*'", "''");
printf('After step2 (sq strings): %d chars\n', numel(stripped));

stripped = regexprep(stripped, '[%#][^\n]*', '');
printf('After step3 (comments)  : %d chars\n', numel(stripped));

## Show first 400 chars of stripped
printf('Stripped content (first 400 chars):\n---\n%s\n---\n', stripped(1:min(400,end)));

printf('\n=== STEP 7: token extraction on stripped demo ===\n');
call_toks = regexp(stripped, '(?<![a-zA-Z0-9_])([a-zA-Z_][a-zA-Z0-9_]*)\s*\(', 'tokens');
printf('Call-position tokens (%d):\n', numel(call_toks));
for k = 1:numel(call_toks)
  printf('  "%s"\n', call_toks{k}{1});
endfor

printf('\n=== STEP 8: od_resolve for each token ===\n');
demo_abs = '';
[st2, info2] = fileattrib('demo_octave_depfun.m');
if st2; demo_abs = info2.Name; else; demo_abs = fullfile(pwd(), 'demo_octave_depfun.m'); endif
caller_dir = fileparts(demo_abs);

keywords = {'if','else','elseif','endif','end','for','endfor','while', ...
  'endwhile','do','until','switch','case','otherwise','endswitch', ...
  'function','endfunction','return','break','continue','try','catch', ...
  'end_try_catch','persistent','global','nargin','nargout', ...
  'varargin','varargout','true','false','pi','Inf','NaN','eps', ...
  'realmin','realmax','i','j','e','ans'};

local_fns = {};
for k = 1:numel(toks); local_fns{end+1} = toks{k}{1}; endfor

unique_toks = {};
for k = 1:numel(call_toks)
  nm = call_toks{k}{1};
  if ~any(strcmp(unique_toks, nm)); unique_toks{end+1} = nm; endif
endfor

for k = 1:numel(unique_toks)
  nm = unique_toks{k};
  if any(strcmp(keywords, nm)); continue; endif

  ## same-dir check
  candidate = fullfile(caller_dir, [nm '.m']);
  if exist(candidate, 'file')
    printf('  %-25s -> USER  (same-dir)  %s\n', nm, candidate);
    continue;
  endif

  ## which()
  found = which(nm);
  if isempty(found)
    printf('  %-25s -> UNKNOWN  (not found by which)\n', nm);
  elseif ~isempty(strfind(found, 'built-in')) || ~isempty(strfind(found, 'built_in'))
    printf('  %-25s -> BUILTIN  "%s"\n', nm, found);
  else
    [~,~,ext] = fileparts(found);
    if strcmpi(ext, '.m')
      if ~isempty(octave_share) && strncmp(found, octave_share, numel(octave_share))
        printf('  %-25s -> BUILTIN  (system .m)  %s\n', nm, found);
      else
        printf('  %-25s -> USER     (load-path)  %s\n', nm, found);
      endif
    else
      printf('  %-25s -> BUILTIN  (compiled)  %s\n', nm, found);
    endif
  endif
endfor

printf('\n=== DONE — paste all output above into your bug report ===\n');
