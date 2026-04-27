## demo_octave_depfun.m
## Quick demo of octave_depfun usage
##
## Run this from the same directory as octave_depfun.m

## ---- Basic usage ----
## Analyze THIS script's own dependencies
deps = octave_depfun('demo_octave_depfun.m', 'verbose', true);

printf('\n--- Found %d dependencies ---\n', numel(deps));

## ---- Analyze a specific file ----
## Uncomment and point at your own .m file:
# deps = octave_depfun('/path/to/your/script.m', 'verbose', true);

## ---- Top-level only (like depfun with no recursion) ----
# deps = octave_depfun('myscript.m', 'toponly', true, 'verbose', true);

## ---- Include Octave built-ins ----
# deps = octave_depfun('myscript.m', 'builtin', true, 'verbose', true);

## ---- Access results programmatically ----
if numel(deps) > 0
  printf('\nUser-defined dependencies:\n');
  for k = 1:numel(deps)
    if strcmp(deps(k).type, 'user')
      printf('  %s  ->  %s\n', deps(k).name, deps(k).path);
    endif
  endfor
endif

## ---- Dummy helper functions used in this demo ----
function y = square (x)
  y = x .^ 2;
endfunction

function y = cube (x)
  y = square(x) .* x;
endfunction

## Call them so they appear as dependencies
a = square(3);
b = cube(2);
