# octave_depfun

A static dependency analyser for GNU Octave — the equivalent of MATLAB's `depfun`.

Given any `.m` file (script or function), `octave_depfun` recursively finds every
user-defined function it calls and returns a structured list of resolved file paths,
types, call depths, and caller relationships.

## Requirements

- GNU Octave **6+** (tested on **11.1.0 / macOS**)
- No toolboxes or additional packages required

## Installation

Copy `octave_depfun.m` to your project directory or anywhere on Octave's load path.

## Usage

```octave
% Basic scan — returns user-defined deps only
deps = octave_depfun('myscript.m')

% With a bare function name (no extension needed)
deps = octave_depfun('myscript')

% Print the dependency tree to stdout
deps = octave_depfun('myscript.m', 'verbose', true)

% Top-level deps only (no recursion)
deps = octave_depfun('myscript.m', 'toponly', true)

% Include Octave built-ins in the results
deps = octave_depfun('myscript.m', 'builtin', true)

% Trace every token found during scanning (for debugging)
deps = octave_depfun('myscript.m', 'debug', true)
```

## Options

| Option | Default | Description |
|--------|---------|-------------|
| `'verbose'` | `false` | Print dependency tree and summary to stdout |
| `'toponly'` | `false` | Return only direct (top-level) dependencies, no recursion |
| `'builtin'` | `false` | Include Octave built-in functions in results |
| `'debug'`   | `false` | Print every token extracted at each scanning step |

## Output

`octave_depfun` returns a **struct array** where each element has the following fields:

| Field | Description |
|-------|-------------|
| `.name` | Function or file name |
| `.path` | Resolved absolute path, or `<builtin>` / `<unknown>` |
| `.type` | `'user'` · `'builtin'` · `'unknown'` |
| `.depth` | Recursion depth from the root file (1 = direct dep) |
| `.callers` | Cell array of absolute paths of files that call this function |

```octave
deps = octave_depfun('myscript.m', 'verbose', true);

% Access programmatically
for k = 1:numel(deps)
  if strcmp(deps(k).type, 'user')
    printf('%s  ->  %s\n', deps(k).name, deps(k).path);
  endif
endfor
```

## Example output

```
=== Dependency tree for: /path/to/myscript.m ===
[ROOT] /path/to/myscript.m
  +-- [user] process_data
    +-- [user] load_csv
    +-- [user] normalise
  +-- [user] plot_results

=== Summary (4 dependencies) ===
  [user    ] process_data   /path/to/process_data.m
  [user    ] load_csv       /path/to/load_csv.m
  [user    ] normalise      /path/to/normalise.m
  [user    ] plot_results   /path/to/plot_results.m
```

## Known limitations

- **No class/method support** — calls like `obj.method()` cannot be statically resolved
- **No dynamic calls** — `feval('funcname', ...)` and similar are invisible to static analysis
- **No `+package` support** — package-namespaced functions are not resolved

## Files

| File | Description |
|------|-------------|
| `octave_depfun.m` | Main tool |
| `demo_octave_depfun.m` | Quick usage demo |
| `diag_octave_depfun.m` | Diagnostic script — run this first if you get unexpected results on a new platform |

## Troubleshooting

If you get 0 dependencies when you expect some, run the diagnostic script from the
same directory:

```
octave diag_octave_depfun.m
```

It tests every internal step in isolation (file reading, comment stripping, token
extraction, function resolution) and prints exactly where the pipeline breaks.
This is especially useful across different Octave versions and operating systems,
as several version-specific behaviours affected this tool during development:

- **Octave 11**: `octave_config_info` was removed; `\b` word-boundary in PCRE regex returns no matches; `which()` returns `.cc` paths for built-ins instead of `"built-in function 'name'"`
- **macOS**: `octave_config_info('fcnfiledir')` can return an empty string, causing `strncmp(path, '', 0)` to always return true and misclassify all user files as built-ins

## License

MIT
