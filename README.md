# btw — window-local buffer toggles and saved window configurations

`btw` does two related things:

1. It toggles a single window back and forth between two buffers.  Each
   window remembers its pair in window parameters, so Emacs discards the
   state when the window is deleted and two windows can toggle between
   different buffers simultaneously.
2. It saves snapshots of the current frame's window configuration — the
   whole tree of windows, their buffers, and each window's `btw` pairing —
   so you can switch among them with a completing-read menu and a live
   preview, or bounce between the two most recent with one key press.
   Saved configurations are ephemeral: they live for the session and are
   never written to disk.

The two features compose: each window's buffer pairing travels with the
layout it belongs to and is restored when the layout comes back, so you can
move between a full-frame reading layout and a split work layout without
re-establishing pairs by hand.

## Installation

Put `btw.el` on your `load-path` and require it:

```elisp
(require 'btw)
```

Or, with `use-package`:

```elisp
(use-package btw
  :ensure nil
  :bind-keymap ("C-x M-w" . btw-command-map))
```

The library autoloads its commands and `btw-command-map`, and installs
`C-x M-w` as the prefix.  If you prefer to choose your own prefix, delete the
`define-key global-map` form and bind `btw-command-map` yourself.

## Commands — buffer toggles

| Key | Command | Prefix argument |
| --- | --- | --- |
| `C-x M-w p` | `btw-last-pdf-buffer` | pair with the last PDF, stay put |
| `C-x M-w o` | `btw-last-buffer` | re-seed the pair from `other-buffer` |
| `C-x M-w b` | `btw-pick-buffer` | pair without switching |
| `C-x M-w c` | `btw-clear-toggles` | clear every window in the frame |
| `C-x M-w v` | `btw-last-visited-buffer` | (none) |
| `C-x M-w r`, `C-x M-w h` | `btw-restore-pair` | (none) |

### `btw-last-buffer`

Toggles the selected window between the current buffer and its partner.

On first use (or with a prefix argument) the pair is seeded from the
current buffer and `other-buffer`, and the command switches to the partner.
Thereafter it flips between the two buffers regardless of what the window
is showing when you invoke it.  It uses the same pair that
`btw-pick-buffer` and `btw-last-pdf-buffer` provision, so a pair created by
either of those can be toggled with `btw-last-buffer`.

### `btw-last-pdf-buffer`

Pairs the selected window's current buffer with the PDF returned by
`btw-pdf-buffer-function` (by default the first visible `pdf-view-mode` /
`doc-view-mode` buffer, or failing that the first one in `buffer-list`),
then switches to it.  With a prefix argument, records the pair without
switching.

Signals `user-error` if no PDF buffer is found, or if the returned PDF is
the current buffer.  Toggling afterwards is done with `btw-last-buffer`.

### `btw-pick-buffer`

Pairs the selected window's current buffer with a buffer you choose in the
minibuffer, then switches to it.  The default offered is this window's
remembered partner, falling back to `other-buffer`.

It seeds the *same* pair that `btw-last-buffer` uses, so afterwards
`btw-last-buffer` toggles between the two.  With a prefix argument it
records the pair without switching — handy for re-pointing the partner
without disturbing the current view.

Pairing a buffer with itself signals a `user-error` and leaves the pair
alone.

### `btw-clear-toggles`

Forgets the selected window's pairing — the two `btw` window parameters are
cleared, so the next toggle re-seeds from scratch.  With a prefix argument
it clears every window in the selected frame (the frame, not all frames).
This does **not** touch saved window configurations.

### `btw-last-visited-buffer`

Switches to a recently visited buffer in this window that is not in the
window's `btw` pair; if the current buffer is not in a pair, switches to
whichever previously visited buffer is available.  The pair is left
untouched.  Useful as an escape hatch for exploring adjacent buffers without
opening another window.

### `btw-restore-pair`

Installs a pair from `btw-pair-history` (the session's recorded pairs) for
the selected window.  The current buffer is left visible and is not added
to the pair; afterwards `btw-last-buffer` toggles from here into the
restored pair.

## Commands — saved window configurations

| Key | Command | Prefix argument |
| --- | --- | --- |
| `C-x M-w C-s`, `C-x M-w S` | `btw-save-config` | prompt for a name |
| `C-x M-w C` | `btw-switch-config` | (none) |
| `C-x M-w T`, `C-x M-w C-o` | `btw-switch-to-last-config` | (none) |
| `C-x M-w R` | `btw-rename-config` | (none) |
| `C-x M-w D` | `btw-delete-config` | (none) |
| `C-x M-w M-d` | `btw-delete-all-configs` | delete without confirmation |

`M-x btw-describe-config` is not bound to a key; run it to inspect a saved
record when a restore misbehaves.

### `btw-save-config`

Saves the selected frame's whole window tree, plus each window's `btw`
pairing, under a name.  With a prefix argument, prompts for the name (the
default offered is a generated one).  Without a prefix argument, generates
the name.

Saving under an existing name replaces that configuration.  The command
refuses to run while a minibuffer is active.

The generated name is `HH:MM:SS <layout> <buffer>`, where `<layout>` is a
short sketch of the window tree — the number of windows followed by the
split pattern, or `N#` when the sketch would be longer than two characters:

| Layout | Descriptor |
| --- | --- |
| 1 window | `1` |
| 2 side by side | `2\|` |
| 2 stacked | `2-` |
| 3 side by side | `3\|\|` |
| 3 stacked | `3=` |
| 3 with one split each way | `3\|-` or `3-\|` |
| anything more complicated | e.g. `4#` |

### `btw-switch-config`

Presents saved configurations in a `completing-read` menu with **live
previews**: as you move through candidates the frame's layout is replaced
by a preview of the proposed configuration.  Exiting without choosing
restores the layout you started from.

Works with vertico (asks it for the current candidate) and with vanilla
`completing-read` (matches the minibuffer text against saved names, showing
a preview as soon as the narrowed set has a single match).

### `btw-switch-to-last-config`

Switches to the most recently used saved configuration other than the
current one, so repeated invocations ping-pong between the two most recent
configurations.  A one-key shortcut for the same action `btw-switch-config`
offers.

### `btw-rename-config`, `btw-delete-config`, `btw-delete-all-configs`

Manage the saved configurations.  Rename refuses to overwrite an existing
name.  `btw-delete-all-configs` prompts before deleting every configuration
and accepts a prefix argument to skip the prompt.  Deleting the configuration
that describes the current layout does not change that layout — it merely
stops being saved.

### `btw-describe-config`

Dumps a saved configuration into `*btw-config*`: the recorded pair count,
the count of `buffer` entries in the state, the number of live leaf windows
right now, the recorded pairs, and the full window state.  Useful for
debugging a layout that fails to restore fully.

## Customization

### `btw-pdf-buffer-function`

A function of no arguments returning a PDF buffer to pair with, or `nil`.
Defaults to `btw--find-pdf-buffer`, which prefers a PDF already visible in
some window and otherwise falls back to the first PDF in `buffer-list`.

`btw-last-pdf-buffer` calls it on every invocation.  Rebind it if you want a
different policy — for example, to restrict the search to the current frame:

```elisp
(setq btw-pdf-buffer-function
      (lambda ()
        (seq-find (lambda (buf)
                    (and (get-buffer-window buf (selected-frame))
                         (with-current-buffer buf
                           (derived-mode-p 'pdf-view-mode))))
                  (buffer-list))))
```

This is primarily useful for testing purposes.

## How state is stored

### Per-window buffer pairings

| Window parameter | Meaning |
| --- | --- |
| `btw-toggled-buffer-wp` | the home buffer of the pair |
| `btw-last-buffer-wp` | the partner the command toggles to |

Both `pdf-view-mode` and `doc-view-mode` buffers count as PDFs.  Nothing is
global: two windows, two sets of parameters.  Emacs discards these when the
window is deleted.

### Saved window configurations

| Variable | Meaning |
| --- | --- |
| `btw-saved-configs` | Alist `(NAME . RECORD)`, most recent first |
| `btw-config-history` | Names of configurations, most recently used first |
| `btw-config-current` | Name of the configuration describing the current layout, if any |

A **record** is a cons `(STATE . PAIRS)`:

- `STATE` is a writable window state of the frame's *main* window (the whole
  layout, minus the minibuffer), as returned by `window-state-get` on
  `(window-main-window)`.
- `PAIRS` is a list, in tree order over the leaves of that state, of either
  `nil` or a `(TOGGLED-NAME . LAST-NAME)` cons holding that window's `btw`
  pair as **buffer names**.  Names — not buffers — are stored so that a
  buffer killed later simply drops out of its pair on restore rather than
  referencing a dead object.

`btw--apply-config-record` puts a *copy* of `STATE` into `(window-main-window)`:
`window-state-put` destructively modifies its input, so a stored record must
never be handed to it twice.  After the put, live leaf windows are walked in
tree order and given back the pair recorded at the same position; windows the
state did not bring back have their parameters cleared (rather than inheriting
stale ones from the window they replaced).

Saved configurations are **ephemeral** — they live in ordinary `defvar`
bindings and are discarded when Emacs exits.  Nothing is written to disk.

## Caveats

- `C-x M-w` sits in a namespace Emacs reserves for core commands, and is a
  near-miss for `M-w` (`kill-ring-save`).  `C-c b` or a custom prefix is the
  more conventional choice; rebind freely.
- Saved configurations are session-only.  If you want cross-session
  persistence you will need your own save/load code around `btw-saved-configs`
  (the records are `prin1`-able Lisp, but they reference buffers by name, so
  they only make sense while the buffers they describe can be brought back).
- The global PDF search is, by design, "first PDF in `buffer-list`" when no
  visible PDF exists.  A stray pdf-mode buffer anywhere is a candidate.
  Prefer `btw-pdf-buffer-function` if you want stricter scoping.
- `btw-last-pdf-buffer` does not remember which PDF it paired with: every
  invocation calls `btw-pdf-buffer-function` afresh.  If you want per-window
  PDF memory, bind a custom `btw-pdf-buffer-function` that consults a window
  parameter.
- Window parameters survive `set-window-buffer`, so a window repurposed for
  something unrelated keeps its old pairing until you call
  `btw-clear-toggles`.  A *saved* configuration carries its own pairings,
  however: restoring it replaces the parameters as part of the restore.
- Pairings recorded in a saved configuration drop silently when the buffers
  they name have been killed, but the windows themselves stay.  You will
  need to establish a new pair for those windows.
- Live previews during `completing-read` briefly install a temporary layout
  and restore the original on quit or invalid input.  If you interrupt a
  preview with `C-g` before it can restore, the frame may be left in the
  previewed state; re-run `btw-switch-config` or
  `btw-switch-to-last-config` to get back to a known configuration.
- If you byte-compile, mind `load-prefer-newer`: a stale `btw.elc` will
  shadow an edited `btw.el`, which is a confusing way to spend an afternoon.

## Tests

`btw-tests.el` requires only `ert`.  Run:

```
M-x ert-run-tests-interactively RET t
```

or from the command line:

```
emacs -batch -L . -l btw-tests.el -f ert-run-tests-batch-and-exit
```

## License

Copyright (C) 2026 Kyle Andrews.  Distributed under the same terms as Emacs
itself.
