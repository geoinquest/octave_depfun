## Copyright (C) 2024 - octave_depfun
## Equivalent of MATLAB's depfun for GNU Octave
##
## USAGE:
##   deps = octave_depfun(filename)
##   deps = octave_depfun(filename, 'toponly', true)
##   deps = octave_depfun(filename, 'builtin', true)
##   deps = octave_depfun(filename, 'verbose', true)
##   deps = octave_depfun(filename, 'debug',   true)
##
## OPTIONS: toponly / builtin / verbose / debug  (all default false)
##
## OUTPUT struct array fields:
##   .name / .path / .type ('user'|'builtin'|'unknown') / .depth / .callers

function deps = octave_depfun (filename, varargin)

  opts.toponly = false;
  opts.builtin = false;
  opts.verbose = false;
  opts.debug   = false;

  i = 1;
  while i <= numel(varargin)
    key = varargin{i};
    val = varargin{i+1};
    switch lower(key)
      case 'toponly'; opts.toponly = logical(val);
      case 'builtin'; opts.builtin = logical(val);
      case 'verbose';  opts.verbose = logical(val);
      case 'debug';    opts.debug   = logical(val);
      otherwise; warning('octave_depfun: unknown option "%s"', key);
    endswitch
    i += 2;
  endwhile

  ## Accept bare function names without .m extension: 'myfunc' -> 'myfunc.m'
  [~, ~, fext] = fileparts(filename);
  if isempty(fext)
    filename = [filename '.m'];
  endif

  [fdir, fbase, ~] = fileparts(filename);
  if isempty(fdir)
    ## Bare name (no directory component): exist() can return true for files on
    ## the load path even when not in pwd, causing od_abspath to build a wrong
    ## path.  Always resolve via which() first so we get a proper absolute path.
    w = which(fbase);
    [~, ~, wext] = fileparts(w);
    if ~isempty(w) && strcmpi(wext, '.m')
      filename = w;
    elseif ~exist(filename, 'file')
      error('octave_depfun: file not found: %s', filename);
    endif
  elseif ~exist(filename, 'file')
    error('octave_depfun: file not found: %s', filename);
  endif
  filename = od_abspath(filename);

  ## Octave system .m directory – used to tell system files from user files.
  ## GUARD: if this returns '' (happens on some macOS installs) we must NOT
  ## use it in strncmp, because strncmp(x,'',0) is always TRUE and would
  ## mark every user file as builtin → 0 deps.  See od_resolve() for fix.
  octave_share = '';
  try
    octave_share = octave_config_info('fcnfiledir');
  catch
  end_try_catch
  if isempty(octave_share)
    try
      octave_share = __octave_config_info__('fcnfiledir');
    catch
    end_try_catch
  endif
  if isempty(octave_share)
    w = which('fileparts');
    if ~isempty(w)
      [d, ~, ~] = fileparts(w);
      [octave_share, ~, ~] = fileparts(d);
    endif
  endif

  ## Octave system .oct directory – same guard logic as octave_share.
  octave_oct_dir = '';
  try
    octave_oct_dir = __octave_config_info__('octfiledir');
  catch
  end_try_catch

  if opts.debug
    printf('[debug] root file   : %s\n', filename);
    printf('[debug] octave_share: "%s"\n', octave_share);
    printf('[debug] octave_oct  : "%s"\n', octave_oct_dir);
    printf('[debug] pwd         : %s\n', pwd());
  endif

  state.visited    = {};
  state.dep_names  = {};
  state.dep_paths  = {};
  state.dep_types  = {};
  state.dep_depths = [];
  state.dep_callers= {};

  ## Temporarily add the root file's directory to the load path so that
  ## which() can resolve sibling user functions when called from a different pwd.
  root_dir = fileparts(filename);
  path_was_added = false;
  if ~isempty(root_dir) && ~any(strcmp(strsplit(path(), ':'), root_dir))
    addpath(root_dir);
    path_was_added = true;
    if opts.debug
      printf('[debug] addpath     : %s\n', root_dir);
    endif
  endif

  state = od_scan_file(filename, 0, '', state, opts, octave_share, octave_oct_dir);

  if path_was_added
    rmpath(root_dir);
  endif

  n = numel(state.dep_names);
  if n == 0
    deps = struct('name',{}, 'path',{}, 'type',{}, 'depth',{}, 'callers',{});
    return;
  endif

  for k = 1:n
    deps(k).name    = state.dep_names{k};
    deps(k).path    = state.dep_paths{k};
    deps(k).type    = state.dep_types{k};
    deps(k).depth   = state.dep_depths(k);
    deps(k).callers = state.dep_callers{k};
  endfor

  if opts.verbose
    printf('\n=== Dependency tree for: %s ===\n', filename);
    od_print_tree(deps, filename, 0, {});
    printf('\n=== Summary (%d dependencies) ===\n', n);
    for k = 1:n
      printf('  [%-8s] %-30s %s\n', deps(k).type, deps(k).name, deps(k).path);
    endfor
  endif

endfunction


## ============================================================
## Portable absolute-path helper.
## make_absolute_filename() misbehaves on some macOS Octave builds;
## fileattrib is more reliable.
## ============================================================
function p = od_abspath (f)
  try
    [st, info] = fileattrib(f);
    if st && isstruct(info) && isfield(info, 'Name')
      p = info.Name;
      return;
    endif
  catch
  end_try_catch
  ## Fallback: prepend pwd when path is relative
  sep = filesep();
  if numel(f) >= 1 && f(1) == '/'
    p = f;                        ## Unix absolute
  elseif numel(f) >= 3 && f(2) == ':' && any(f(3) == '/\')
    p = f;                        ## Windows absolute
  else
    p = fullfile(pwd(), f);
  endif
endfunction


## ============================================================
## Return names of all functions DEFINED inside a .m file.
## They live in the same file, so they are NOT external deps.
## ============================================================
function names = od_local_fns (content)
  ## Handle both:
  ##   function retval = name(...)
  ##   function name(...)
  ##   function name     (no args)
  toks = regexp(content, ...
    '(?m)^\s*function\s+(?:[^=\n]+=\s*)?([a-zA-Z_][a-zA-Z0-9_]*)\s*[(\n\r]', ...
    'tokens');
  names = {};
  for k = 1:numel(toks)
    nm = strtrim(toks{k}{1});
    if ~isempty(nm) && ~any(strcmp(names, nm))
      names{end+1} = nm;
    endif
  endfor
endfunction


## ============================================================
## Strip comments and string literals from source text.
##
## Uses regexprep (PCRE) — NOT a char-by-char loop.
##
## WHY NOT char-by-char:
##   In Octave, single-quoted '\n' is the two-char LITERAL backslash+n,
##   NOT a newline byte.  A loop doing  buf(j) != '\n'  never stops at
##   real newlines, so the first % blanks everything to end-of-file →
##   no tokens → 0 deps.  PCRE [^\n] inside regexprep correctly matches
##   "any character except a real newline".
##
## Order: strings first, then comments.
##   Stripping comments first can truncate a line mid-string and leave
##   an unmatched quote that confuses later substitutions.
## ============================================================
function cleaned = od_strip (content)

  ## 1. Remove double-quoted strings, handling \" escapes inside them.
  cleaned = regexprep(content, '"(?:[^"\\]|\\.)*"', '""');

  ## 2. Remove single-quoted strings  '...'
  ##    Only match ' as a string opener when NOT preceded by an identifier
  ##    character, digit, or closing bracket/paren (those are transpose).
  ##    Double-quoted pattern avoids Octave single-quote ambiguity.
  cleaned = regexprep(cleaned, "(?<![\\w\\]\\)\\}])'[^'\\n]*'", "''");

  ## 3. Remove % and # comments to end of line.
  ##    PCRE [^\n]* stops at a real newline byte — correct on all platforms.
  cleaned = regexprep(cleaned, '[%#][^\n]*', '');

endfunction


## ============================================================
## Resolve function name → {path, type}.
##
## ROOT-CAUSE FIX:
##   Old: strncmp(found, octave_share, numel(octave_share))
##   When octave_share=='' → numel==0 → always TRUE → every user
##   file mislabelled 'builtin' → filtered → 0 deps on macOS.
##   Fix: only compare when octave_share is non-empty.
## ============================================================
function [fpath, ftype] = od_resolve (name, caller_path, octave_share, octave_oct_dir, dbg)

  fpath = '<unknown>';
  ftype = 'unknown';

  ## 1. Same directory as the calling file
  caller_dir = fileparts(caller_path);
  if ~isempty(caller_dir)
    for ext = {'.m', '.oct', '.mex'}
      candidate = fullfile(caller_dir, [name, ext{1}]);
      if exist(candidate, 'file')
        fpath = od_abspath(candidate);
        ftype = 'user';
        if dbg; printf('[debug]   resolve %-25s same-dir user  -> %s\n', name, fpath); endif
        return;
      endif
    endfor
  endif

  ## 2. Octave load-path via which()
  found = which(name);
  if dbg; printf('[debug]   resolve %-25s which() -> "%s"\n', name, found); endif

  if isempty(found)
    return;  ## stays 'unknown'
  endif

  ## Detect built-in: which() returns something like "built-in function 'sin'"
  ## or simply "built-in sin" on older versions.
  if ~isempty(strfind(found, 'built-in')) || ~isempty(strfind(found, 'built_in'))
    fpath = '<builtin>';
    ftype = 'builtin';
    return;
  endif

  ## Octave 11: which() returns a relative source path like
  ## "libinterp/corefcn/data.cc" for C++ builtins.  These are not real files
  ## on disk — treat them as builtins rather than trying to open them.
  if ~exist(found, 'file')
    fpath = '<builtin>';
    ftype = 'builtin';
    return;
  endif

  ## Use fileparts to get extension – avoids false '.m' match in a dir name
  [~, ~, ext] = fileparts(found);

  if strcmpi(ext, '.m')
    fpath = found;
    ## FIXED: guard with ~isempty so strncmp is never called with n==0
    if ~isempty(octave_share) && strncmp(found, octave_share, numel(octave_share))
      ftype = 'builtin';
    else
      ftype = 'user';
    endif
    return;
  endif

  ## .oct / .mex / other compiled extension
  ## Apply same system-vs-user guard as for .m files.
  fpath = found;
  if ~isempty(octave_oct_dir) && strncmp(found, octave_oct_dir, numel(octave_oct_dir))
    ftype = 'builtin';
  else
    ftype = 'user';
  endif

endfunction


## ============================================================
## Recursively scan a .m file and accumulate dependencies
## ============================================================
function state = od_scan_file (filepath, depth, caller, state, opts, octave_share, octave_oct_dir)

  ## Don't visit the same file twice
  if any(strcmp(state.visited, filepath))
    idx = find(strcmp(state.dep_paths, filepath), 1);
    if ~isempty(idx) && ~isempty(caller) && ...
       ~any(strcmp(state.dep_callers{idx}, caller))
      state.dep_callers{idx}{end+1} = caller;
    endif
    return;
  endif
  state.visited{end+1} = filepath;

  if opts.debug; printf('[debug] scanning %s\n', filepath); endif

  fid = fopen(filepath, 'r');
  if fid == -1
    warning('octave_depfun: cannot open: %s', filepath);
    return;
  endif
  raw = fread(fid, Inf, 'uint8=>char');
  fclose(fid);
  content = raw(:)';   ## row vector

  ## Functions defined locally in this file – skip them as external deps
  local_fns = od_local_fns(content);
  if opts.debug && ~isempty(local_fns)
    printf('[debug]   local_fns: %s\n', strjoin(local_fns, ', '));
  endif

  ## Strip comments and strings before token extraction
  stripped = od_strip(content);

  ## Extract identifiers in call position: name(
  ## \b is broken in Octave 11 PCRE; use explicit negative lookbehind instead.
  toks = regexp(stripped, '(?<![a-zA-Z0-9_])([a-zA-Z_][a-zA-Z0-9_]*)\s*\(', 'tokens');
  called = {};
  for k = 1:numel(toks)
    nm = toks{k}{1};
    if ~any(strcmp(called, nm)); called{end+1} = nm; endif
  endfor

  ## Bare-word identifiers alone on a line (script-style calls)
  bare = regexp(stripped, '(?m)^\s*([a-zA-Z_][a-zA-Z0-9_]*)\s*$', 'tokens');
  for k = 1:numel(bare)
    nm = bare{k}{1};
    if ~any(strcmp(called, nm)); called{end+1} = nm; endif
  endfor

  if opts.debug
    printf('[debug]   tokens (%d): %s\n', numel(called), strjoin(called, ', '));
  endif

  keywords = {'if','else','elseif','endif','end','for','endfor','while', ...
              'endwhile','do','until','switch','case','otherwise','endswitch', ...
              'function','endfunction','return','break','continue','try', ...
              'catch','end_try_catch','unwind_protect','unwind_protect_cleanup', ...
              'end_unwind_protect','parfor','classdef','properties','methods', ...
              'events','enumeration','persistent','global','nargin','nargout', ...
              'varargin','varargout','true','false','pi','Inf','NaN','eps', ...
              'realmin','realmax','i','j','e','ans'};

  for k = 1:numel(called)
    nm = called{k};

    if any(strcmp(keywords, nm));  continue; endif
    if any(strcmp(local_fns, nm)); continue; endif

    ## Already in our list – just update callers
    if any(strcmp(state.dep_names, nm))
      idx = find(strcmp(state.dep_names, nm), 1);
      if ~isempty(caller) && ~any(strcmp(state.dep_callers{idx}, caller))
        state.dep_callers{idx}{end+1} = caller;
      endif
      continue;
    endif

    [resolved_path, ftype] = od_resolve(nm, filepath, octave_share, octave_oct_dir, opts.debug);

    if strcmp(ftype, 'builtin') && ~opts.builtin; continue; endif
    if strcmp(ftype, 'unknown') && ~opts.debug;   continue; endif

    if opts.debug
      printf('[debug]   ADD  %-25s [%s] %s\n', nm, ftype, resolved_path);
    endif

    state.dep_names{end+1}    = nm;
    state.dep_paths{end+1}    = resolved_path;
    state.dep_types{end+1}    = ftype;
    state.dep_depths(end+1)   = depth + 1;
    if isempty(caller)
      state.dep_callers{end+1} = {};
    else
      state.dep_callers{end+1} = {caller};
    endif

    [~, ~, rext] = fileparts(resolved_path);
    if ~opts.toponly && strcmp(ftype, 'user') && strcmpi(rext, '.m')
      state = od_scan_file(resolved_path, depth+1, filepath, state, opts, octave_share, octave_oct_dir);
    endif

  endfor

endfunction


## ============================================================
## Pretty-print dependency tree
## ============================================================
function od_print_tree (deps, root, depth, printed)
  indent = repmat('  ', 1, depth);
  if depth == 0; printf('%s[ROOT] %s\n', indent, root); endif
  for k = 1:numel(deps)
    if deps(k).depth == depth + 1
      if depth == 0 || any(strcmp(deps(k).callers, root))
        already = any(strcmp(printed, deps(k).name));
        printf('%s  +-- [%s] %s%s\n', indent, deps(k).type, deps(k).name, ...
               ifelse(already, ' (see above)', ''));
        if ~already
          printed{end+1} = deps(k).name;
          od_print_tree(deps, deps(k).path, depth+1, printed);
        endif
      endif
    endif
  endfor
endfunction
