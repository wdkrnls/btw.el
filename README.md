# btw — buffer toggle window system

`btw` provides commands that toggle a window back and forth between two buffers, where **the pairing is per-window**. Other buffers can be visited by those windows, but upon executing `M-x btw-last-buffer` it once again goes back to toggling between those two buffers again.

Unlike global toggle commands, all state lives in window parameters, so two windows can each toggle between different buffers at the same time, and Emacs discards a window's state automatically when the window is deleted.

There are two independent pairs per window:

- a **sticky buffer ⇄ PDF buffer** pair, and
- a **current buffer ⇄ last buffer** pair.

Reading PDF documents is such a common task, that it is given it's own command.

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

## Commands

| Key | Command | Prefix argument |
| --- | --- | --- |
| `C-x M-w p` | `btw-last-pdf-buffer` | re-pin the sticky buffer to the current buffer |
| `C-x M-w o` | `btw-last-buffer` | re-seed the toggle pair from the current buffer |
| `C-x M-w b` | `btw-pick-buffer` | don't switch — just record the pair |
| `C-x M-w c` | `btw-clear-toggles` | clear **every** window in the frame |

### `btw-last-pdf-buffer`

Toggles the selected window between its sticky buffer and its PDF buffer.
From a non-PDF buffer it switches to a PDF; from a PDF it switches back to the
sticky buffer.  The sticky buffer is set on first use (or when the previous
sticky buffer was killed, or with a prefix argument).

The window *remembers which PDF it was toggled to*, so it returns to the same
PDF even if other PDF buffers exist or appear first in `buffer-list`.  When the
window has no remembered PDF — or that PDF is now the current buffer — the
global search runs (see [`btw-pdf-buffer-function`](#customization)).

If the sticky buffer was killed, the command falls back to `other-buffer` and
clears the stale sticky slot.

### `btw-last-buffer`

Toggles the selected window between the current buffer and its `other-buffer`.
The pair is seeded on first use (or with a prefix argument), and thereafter the
command just flips between the two, regardless of what you do in between.

### `btw-pick-buffer`

Pairs the selected window's current buffer with a buffer you choose in the
minibuffer, then switches to it.  The default value offered is this window's
remembered last buffer, falling back to `other-buffer`.

It seeds the *same* pair that `btw-last-buffer` uses, so afterwards
`btw-last-buffer` toggles between the two.  With a prefix argument it records
the pair without switching, which is handy for re-pointing the partner without
disturbing your current view.

Pairing a buffer with itself signals a `user-error` and leaves the pair alone.

### `btw-clear-toggles`

Forgets the selected window's sticky buffer, remembered PDF, and last-buffer
pair, so the next toggle re-seeds from scratch.  With a prefix argument it
clears every window in the selected frame.  (Note: the frame, not all frames.)

## Customization

### `btw-pdf-buffer-function`

A function of no arguments returning a PDF buffer to toggle to, or `nil`.
Defaults to `btw--find-pdf-buffer`, which prefers a PDF already visible in some
window and otherwise falls back to the first PDF in `buffer-list`.

It is only consulted when the window has no live remembered PDF, so most of the
time it doesn't run at all.  Rebind it if you want a different policy — for
example, to restrict the search to the current frame:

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

| Window parameter | Meaning |
| --- | --- |
| `btw-sticky-buffer-wp` | the home buffer of the PDF pair |
| `btw-pdf-buffer-wp` | the PDF this window last toggled to |
| `btw-toggled-buffer-wp` | the home buffer of the last-buffer pair |
| `btw-last-buffer-wp` | the partner of the last-buffer pair |

Both `pdf-view-mode` and `doc-view-mode` buffers count as PDFs.  Nothing is
global: two windows, two sets of parameters.

## Caveats

- `C-x M-w` sits in a namespace Emacs reserves for core commands, and is a
  near-miss for `M-w` (`kill-ring-save`).  `C-c b` or a custom prefix is the
  more conventional choice; rebind freely.
- The global PDF search is, by design, "first PDF in `buffer-list`" when no
  visible PDF exists.  A stray pdf-mode buffer anywhere is a candidate — which
  is exactly why the per-window cache exists.  Prefer
  `btw-pdf-buffer-function` if you want stricter scoping.
- Window parameters survive `set-window-buffer`, so a window repurposed for
  something unrelated keeps its old pairing until you call
  `btw-clear-toggles`.
- If you byte-compile, mind `load-prefer-newer`: a stale `btw.elc` will shadow
  an edited `btw.el`, which is a confusing way to spend an afternoon.

## Tests

`btw-tests.el` requires only `ert` (no `cl-lib`).  Run:

```
M-x ert-run-tests-interactively RET t
```

or from the command line:

```
emacs -batch -L . -l btw-tests.el -f ert-run-tests-batch-and-exit
```

The suite is split deliberately: the four `btw-find-pdf-*` tests exercise the
real global search (mocking `buffer-list`), while every other toggle test binds
`btw-pdf-buffer-function` so it can't depend on what else is open in your
Emacs.  Test helpers sweep leftover `*btw*` buffers and clear window
parameters before each test.

## License

Copyright (C) 2026 Kyle Andrews.  Distributed under the same terms as Emacs
itself.
