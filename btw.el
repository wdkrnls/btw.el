;;; btw.el --- Window-local buffer toggles -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Kyle Andrews
;; Author: Kyle Andrews <kyle.c.andrews@gmail.com>
;; Keywords: convenience, files
;; Package-Requires: ((emacs "27.1"))
;; Version: 0.2.0

;;; Commentary:

;; This file is NOT part of GNU Emacs.

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.
;;
;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;; `btw' does two related things.
;;
;; 1. It toggles a single window back and forth between two buffers.  Each
;;    window remembers its pair in window parameters (`btw-toggled-buffer-wp'
;;    and `btw-last-buffer-wp'), so Emacs discards the state automatically when
;;    the window is deleted and two windows can toggle between different
;;    buffers simultaneously.  The partner may be an ordinary buffer or a PDF;
;;    `btw-last-buffer' toggles either the same way.
;;
;; 2. It saves snapshots of the current frame's window configuration: the window
;;    tree, the buffers in it, and each window's btw pairing. So, you can switch
;;    among them from a completing-read menu with live previews, or bounce
;;    between the two most recent configurations with one key press.  Saved
;;    configurations live in `btw-saved-configs' for the current Emacs session
;;    only; nothing is written to disk.
;;
;; The two features compose: a window's pair travels with the layout it
;; belongs to and is restored when the layout comes back.
;;
;; Buffer toggles:
;;
;;   C-x M-w o    toggle this window between its current buffer and partner
;;   C-x M-w p    pair with a PDF buffer, then switch (prefix: stay put)
;;   C-x M-w b    pair with a buffer you choose, then switch (prefix: stay put)
;;   C-x M-w v    visit a recently used buffer without touching the pair
;;   C-x M-w r    install a pair from this session's recorded pairs
;;                (`C-x M-w h' is a synonym)
;;   C-x M-w c    clear this window's pairing (prefix: every window)
;;
;; A prefix argument on `btw-last-buffer' reseeds the pair from
;; `other-buffer' instead of toggling.
;;
;; Saved window configurations:
;;
;;   C-x M-w C-s  save the current layout (prefix: prompt for a name)
;;       M-w S    synonym for the above
;;   C-x M-w C    choose a saved configuration with live previews
;;   C-x M-w T    switch to the most recent other configuration
;;       M-w C-o  synonym for the above
;;   C-x M-w R    rename a saved configuration
;;   C-x M-w D    delete a saved configuration
;;   C-x M-w M-d  delete every saved configuration (prefix: no prompt)
;;
;; `btw-describe-config' dumps a saved record into `*btw-config*' for
;; debugging; it has no assigned key binding by default.
;;
;; See the README.md file in the source repository for a fuller account.

;;; Code:

(require 'subr-x)

(defun btw--get (param)
  "Return window PARAM of the selected window."
  (window-parameter (selected-window) param))

(defun btw--set (param value)
  "Set window PARAM of the selected window to VALUE."
  (set-window-parameter (selected-window) param value))

(defvar btw-pair-history nil
  "Session history of `btw' pairs, most recent first.
Each entry is a cons (TOGGLED . PARTNER) of buffers.  Maintained by
`btw--pair'; consumed by `btw-restore-pair'.")

(defun btw--record-pair (toggled partner)
  "Record the pair TOGGLED and PARTNER in `btw-pair-history'.
Dead entries are dropped, and an existing entry for the same two
buffers in either order is replaced and moved to the front."
  (let (kept)
    (dolist (entry btw-pair-history)
      (let ((a (car entry)) (b (cdr entry)))
        (when (and (buffer-live-p a)
                   (buffer-live-p b)
                   (not (eq a b))
                   (not (or (and (eq a toggled) (eq b partner))
                            (and (eq a partner) (eq b toggled)))))
          (push entry kept))))
    (setq btw-pair-history (cons (cons toggled partner) kept))))

(defun btw--window-pair ()
  "Return the selected window's live pair as (TOGGLED . PARTNER), or nil."
  (let ((a (btw--get 'btw-toggled-buffer-wp))
        (b (btw--get 'btw-last-buffer-wp)))
    (and (buffer-live-p a) (buffer-live-p b) (cons a b))))

(defun btw--same-pair-p (x y)
  "Return non-nil if pairs X and Y hold the same two buffers in any order."
  (and x y
       (or (and (eq (car x) (car y)) (eq (cdr x) (cdr y)))
           (and (eq (car x) (cdr y)) (eq (cdr x) (car y))))))

(defun btw--pair (buffer)
  "Record a toggle pair of the current buffer and BUFFER for this window."
  (btw--set 'btw-toggled-buffer-wp (current-buffer))
  (btw--set 'btw-last-buffer-wp buffer)
  (btw--record-pair (current-buffer) buffer))

(defun btw--find-pdf-buffer ()
  "Return a PDF buffer to pair with, or nil.
Prefers a PDF already visible in some window; falls back to the first
PDF in `buffer-list'."
  (or (catch 'visible
        (dolist (buf (buffer-list))
          (when (and (get-buffer-window buf t)
                     (with-current-buffer buf
                       (or (derived-mode-p 'pdf-view-mode)
                           (derived-mode-p 'doc-view-mode))))
            (throw 'visible buf))))
      (catch 'match
        (dolist (buf (buffer-list))
          (with-current-buffer buf
            (when (or (derived-mode-p 'pdf-view-mode)
                      (derived-mode-p 'doc-view-mode))
              (throw 'match buf)))))))

(defvar btw-pdf-buffer-function #'btw--find-pdf-buffer
  "Function returning a PDF buffer for `btw-last-pdf-buffer' to pair with.
Called with no arguments; should return a live buffer or nil.  The
default is the global search; tests bind this to remove that search
from the picture.")

;;;###autoload
(defun btw-last-buffer (&optional prefix)
  "Toggle the selected window between the current buffer and its partner.
The partner is whatever was last recorded by `btw-last-pdf-buffer' or
`btw-pick-buffer', or -- on first use -- this buffer's `other-buffer'.

With PREFIX, re-seed the pair from the current buffer and its
`other-buffer' instead of toggling."
  (interactive "P")
  (let ((toggled (btw--get 'btw-toggled-buffer-wp))
        (last    (btw--get 'btw-last-buffer-wp)))
    (if (and (not prefix)
             (buffer-live-p toggled)
             (buffer-live-p last))
        (if (eq (current-buffer) last)
            (switch-to-buffer toggled)
          (switch-to-buffer last))
      (let ((new-last (other-buffer)))
        (btw--pair new-last)
        (message "Paired %s with %s" (buffer-name) (buffer-name new-last))
        (switch-to-buffer new-last)))))

;;;###autoload
(defun btw-last-pdf-buffer (&optional stay)
  "Pair the selected window's current buffer with the most recent PDF buffer.
Afterwards `btw-last-buffer' toggles between the two.

With prefix argument STAY, do not switch to the PDF buffer."
  (interactive "P")
  (let ((pdf (funcall btw-pdf-buffer-function)))
    (cond
     ((null pdf)
      (user-error "No PDF buffers found"))
     ((eq pdf (current-buffer))
      (user-error "Already in a PDF buffer"))
     (t
      (let ((home (current-buffer)))
        (btw--pair pdf)
        (if stay
            (message "Paired %s with %s (staying put)"
                     (buffer-name home) (buffer-name pdf))
          (switch-to-buffer pdf)
          (message "Paired %s with %s"
                   (buffer-name home) (buffer-name pdf))))))))

;;;###autoload
(defun btw-pick-buffer (stay buffer)
  "Pair the selected window's current buffer with BUFFER.
Afterwards `btw-last-buffer' toggles between the two.

BUFFER is read from the minibuffer, defaulting to this window's
remembered partner (or `other-buffer').  With prefix argument STAY, do
not switch to BUFFER; just record the pair and remain in the current
buffer."
  (interactive
   (list current-prefix-arg
         (get-buffer
          (read-buffer
           "Pair with buffer: "
           (let ((last (btw--get 'btw-last-buffer-wp)))
             (if (and (buffer-live-p last)
                      (not (eq last (current-buffer))))
                 (buffer-name last)
               (buffer-name (or (other-buffer) (current-buffer)))))
           t))))
  (cond
   ((null buffer)
    (user-error "No such buffer"))
   ((eq buffer (current-buffer))
    (user-error "Cannot pair the current buffer with itself"))
   (t
    (let ((home (current-buffer)))
      (btw--pair buffer)
      (if stay
          (message "Paired %s with %s (staying put)"
                   (buffer-name home) (buffer-name buffer))
        (switch-to-buffer buffer)
        (message "Paired %s with %s"
                 (buffer-name home) (buffer-name buffer)))))))

(defun btw--clear-window (window)
  "Clear all `btw' toggle state from WINDOW."
  (dolist (param '(btw-toggled-buffer-wp btw-last-buffer-wp))
    (set-window-parameter window param nil)))

;;;###autoload
(defun btw-clear-toggles (&optional all)
  "Clear `btw' toggle state for the selected window.
With prefix argument ALL, clear the state of every window in the
selected frame instead."
  (interactive "P")
  (if all
      (progn
        (dolist (win (window-list nil 'no-minibuffer))
          (btw--clear-window win))
        (message "Cleared btw toggles for all windows."))
    (btw--clear-window (selected-window))
    (message "Cleared btw toggles for this window.")))

(defun btw--paired-buffers ()
  "Return the live buffers of the selected window's current btw pair."
  (delq nil
        (mapcar (lambda (param)
                  (let ((buf (btw--get param)))
                    (and (buffer-live-p buf) buf)))
                '(btw-toggled-buffer-wp btw-last-buffer-wp))))

;;;###autoload
(defun btw-last-visited-buffer ()
  "Toggle between this buffer and a recently visited one in this window.
If the current buffer belongs to this window's `btw' pair, switch to the
most recently visited buffer that is not in the pair.  Otherwise switch
to the most recently visited buffer, paired or not.  The pair itself is
left untouched."
  (interactive)
  (let* ((cur    (current-buffer))
         (paired (btw--paired-buffers))
         (in-pair (memq cur paired))
         (target
          (catch 'found
            (dolist (entry (window-prev-buffers))
              (let ((buf (car entry)))
                (when (and (buffer-live-p buf)
                           (not (eq buf cur))
                           (not (and in-pair (memq buf paired))))
                  (throw 'found buf))))
            nil)))
    (unless target
      (user-error "No previously visited buffer to toggle to in this window"))
    (switch-to-buffer target)))

(defun btw--read-recorded-pair ()
  "Prompt for a previously recorded pair and return it as a cons, or nil.
Only pairs whose buffers are both live, and which are not already the
selected window's current pair, are offered."
  (let ((active (btw--window-pair))
        candidates)
    (dolist (entry btw-pair-history)
      (let ((a (car entry)) (b (cdr entry)))
        (when (and (buffer-live-p a)
                   (buffer-live-p b)
                   (not (eq a b))
                   (not (btw--same-pair-p entry active)))
          (push (cons (format "%s <-> %s" (buffer-name a) (buffer-name b))
                      entry)
                candidates))))
    (when candidates
      (cdr (assoc (completing-read "Restore pair: " candidates nil t)
                  candidates)))))

;;;###autoload
(defun btw-restore-pair (pair)
  "Install a previously recorded PAIR for the selected window.
PAIR is a cons (TOGGLED . PARTNER) chosen from the history built up
during this session.  The current buffer is left visible and is not
paired; afterwards `btw-last-buffer' toggles from here into the
restored pair."
  (interactive (list (or (btw--read-recorded-pair)
                         (user-error "No recorded pairs with live buffers"))))
  (let ((a (car pair)) (b (cdr pair)))
    (unless (and (buffer-live-p a) (buffer-live-p b))
      (user-error "Both buffers of that pair must be live"))
    (btw--set 'btw-toggled-buffer-wp a)
    (btw--set 'btw-last-buffer-wp b)
    (message "Restored pair %s <-> %s" (buffer-name a) (buffer-name b))))

;;;###autoload
(define-prefix-command 'btw-command-map nil "Btw")
(define-key btw-command-map (kbd "o") #'btw-last-buffer)
(define-key btw-command-map (kbd "p") #'btw-last-pdf-buffer)
(define-key btw-command-map (kbd "b") #'btw-pick-buffer)
(define-key btw-command-map (kbd "c") #'btw-clear-toggles)
(define-key btw-command-map (kbd "v") #'btw-last-visited-buffer)
(define-key btw-command-map (kbd "r") #'btw-restore-pair)
(define-key btw-command-map (kbd "h") #'btw-restore-pair)

;;;###autoload
(define-key global-map (kbd "C-x M-w") 'btw-command-map)

(defvar btw-repeat-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "o") #'btw-last-buffer)
    (define-key map (kbd "v") #'btw-last-visited-buffer)
    map)
  "Keymap for repeating `btw' commands with `repeat-mode'.")

(dolist (cmd '(btw-last-buffer btw-last-pdf-buffer
               btw-pick-buffer btw-last-visited-buffer))
  (put cmd 'repeat-map 'btw-repeat-map))

(defvar btw-saved-configs nil
  "Alist of saved window configurations, most recent first.
Each entry is (NAME . RECORD); see `btw--config-snapshot' for the
shape of RECORD.  Deliberately not persistent: saved layouts and the
window pairings saved with them last only for this Emacs session.")

(defvar btw-config-history nil
  "Saved configurations in order of most recent use, most recent first.
A configuration counts as used when it is switched to, or when the
frame's current layout is saved under its name.")

(defvar btw-config-current nil
  "Name of the saved configuration describing the current layout, or nil.")

(defvar btw--previewing nil
  "Non-nil while a preview is being applied from the minibuffer.")

(defun btw--main-window (&optional frame)
  "Return the window area of FRAME, excluding the minibuffer.
Window states are captured from and restored into this window, which
spans the whole frame, so restoring a state replaces the full layout
rather than nesting inside one of the user's windows.  The root window
already is that area while the minibuffer is inactive; only when the
minibuffer is active is the root split into the user area and the
minibuffer, and only then may we descend into the non-minibuffer child."
  (let ((frame (or frame (selected-frame))))
    (or (and (fboundp 'window-main-window)
             (ignore-errors (window-main-window frame)))
        (let* ((root (frame-root-window frame))
               (child (window-child root))
               found has-minibuffer)
          (while child
            (if (window-minibuffer-p child)
                (setq has-minibuffer t)
              (setq found child))
            (setq child (window-next-sibling child)))
          (if has-minibuffer (or found root) root)))))

(defun btw--tree-windows (window)
  "Return WINDOW and its descendants in tree order, skipping minibuffers.
The leaves come out in the order `window-state-put' installs windows,
so a saved state can be paired with per-window data by position."
  (let ((child (window-child window)))
    (cond
     ((window-minibuffer-p window) nil)
     (child
      (let (acc)
        (while child
          (setq acc (nconc acc (btw--tree-windows child)))
          (setq child (window-next-sibling child)))
        acc))
     (t (list window)))))

(defun btw--config-snapshot ()
  "Return a record for the selected frame: (STATE . PAIRS).
STATE is a writable window state for the frame's main window.  PAIRS
has one element per leaf window, in tree order, each either nil or a
cons (TOGGLED-NAME . LAST-NAME) naming the buffers of that window's
`btw' pair.  Names rather than buffers are stored so that a buffer
killed later merely costs its window the pairing."
  (let ((root (btw--main-window)))
    (cons (window-state-get root t)
          (mapcar (lambda (win)
                    (let ((a (window-parameter win 'btw-toggled-buffer-wp))
                          (b (window-parameter win 'btw-last-buffer-wp)))
                      (when (or (buffer-live-p a) (buffer-live-p b))
                        (cons (and (buffer-live-p a) (buffer-name a))
                              (and (buffer-live-p b) (buffer-name b))))))
                  (btw--tree-windows root)))))

(defun btw--set-window-pair (window pair)
  "Set WINDOW's `btw' parameters from PAIR, a (TOGGLED-NAME . LAST-NAME) cons.
A name whose buffer is dead becomes nil, leaving WINDOW unpaired until
the user pairs it again."
  (set-window-parameter window 'btw-toggled-buffer-wp
                        (and pair (car pair) (get-buffer (car pair))))
  (set-window-parameter window 'btw-last-buffer-wp
                        (and pair (cdr pair) (get-buffer (cdr pair)))))

(defun btw--apply-config-record (record)
  "Install RECORD (see `btw--config-snapshot') into the selected frame.
RECORD is a cons (STATE . PAIRS).  A fresh copy of STATE is put each
time: `window-state-put' destructively modifies the state it is given,
so a stored record must never be handed to it twice."
  (let* ((pairs (cdr record))
         (wanted (length pairs))
         (state (copy-tree (car record))))
    (let ((window-min-height window-safe-min-height)
          (window-min-width window-safe-min-width))
      ;; `ignore' relaxes the minimum size checks, which a preview needs
      ;; because the minibuffer shortens the area the state goes into.
      (condition-case err
          (window-state-put state (btw--main-window) 'ignore)
        (error (message "btw: restore failed: %S" err))))
    (let ((windows (btw--tree-windows (btw--main-window)))
          (rest pairs))
      (while (and windows rest)
        (btw--set-window-pair (pop windows) (pop rest)))
      ;; Windows the state did not bring back inherit parameters from the
      ;; window they replaced; clear them rather than leave stale pairs.
      (dolist (win windows)
        (btw--set-window-pair win nil))
      (let ((got (- wanted (length rest))))
        (unless (= got wanted)
          (message "btw: restored %d of %d windows" got wanted))))))

(defun btw--preview-config (record)
  "Show RECORD in the selected frame, keeping an active minibuffer selected."
  (when (and record (not btw--previewing))
    (let ((btw--previewing t)
          (mini (active-minibuffer-window)))
      (btw--apply-config-record record)
      (when (and mini (window-live-p mini)
                 (not (eq (selected-window) mini)))
        (ignore-errors (select-window mini))))))

(defun btw--current-candidate (names)
  "Return the configuration NAME currently completing, or nil.
Asks the completion UI when it exposes the choice (vertico), and
otherwise resolves the minibuffer contents against NAMES."
  (cond
   ((and (bound-and-true-p vertico-mode) (fboundp 'vertico--candidate))
    (let ((cand (ignore-errors (vertico--candidate))))
      (and (member cand names) cand)))
   (t
    (let* ((input (ignore-errors (string-trim (minibuffer-contents))))
           (matches (and input (not (string-empty-p input))
                         (all-completions input names))))
      (cond
       ((member input names) input)
       ((eql (length matches) 1) (car matches)))))))

(defun btw--largest-window ()
  "Return the largest window of the selected frame."
  (let (best area)
    (dolist (win (btw--tree-windows (btw--main-window)))
      (let ((a (* (window-total-width win) (window-total-height win))))
        (when (or (null best) (> a area))
          (setq best win area a))))
    best))

(defun btw--window-children (window)
  "Return the child windows of WINDOW, skipping any minibuffer window."
  (let (children
        (child (window-child window)))
    (while child
      (unless (window-minibuffer-p child)
        (push child children))
      (setq child (window-next-sibling child)))
    (nreverse children)))

(defun btw--side-by-side-p (children)
  "Return non-nil if CHILDREN are laid out side by side rather than stacked.
Siblings in a combination share an edge: those whose left edges match are
stacked, those whose left edges differ sit beside one another."
  (and (cdr children)
       (/= (car (window-edges (car children)))
           (car (window-edges (cadr children))))))

(defun btw--layout-art (window)
  "Return a one-line ASCII sketch of the way WINDOW is split.
Side-by-side children are joined with \"|\", stacked children with
\"-\".  A window that is not split contributes nothing."
  (let ((children (btw--window-children window)))
    (if (null children)
        ""
      (mapconcat #'btw--layout-art children
                 (if (btw--side-by-side-p children) "|" "-")))))

(defun btw--layout-descriptor ()
  "Return a short descriptor of the selected frame's window layout.
The descriptor is the number of windows followed by the sketch from
`btw--layout-art': \"2|\", \"2-\", \"3||\", \"3=\", \"3|-\" and
\"3-|\" for the layouts that fit, and the count followed by \"#\"
(e.g. \"4#\") when the sketch is longer than two characters."
  (let* ((root (btw--main-window))
         (count (length (btw--tree-windows root)))
         (art (btw--layout-art root)))
    (when (equal art "--")
      (setq art "="))
    (format "%d%s" count (if (> (length art) 2) "#" art))))

(defun btw--auto-config-name ()
  "Return a generated name: the time, the layout, and the largest buffer.
The layout substring comes from `btw--layout-descriptor'."
  (let* ((win (btw--largest-window))
         (buf (and win (buffer-name (window-buffer win)))))
    (format "%s %s %s"
            (format-time-string "%H:%M:%S")
            (btw--layout-descriptor)
            (truncate-string-to-width (or buf "frame") 24 nil nil t))))

(defun btw--uniquify-config-name (name)
  "Return NAME made unique among the saved configurations."
  (let ((candidate name) (n 1))
    (while (assoc candidate btw-saved-configs)
      (setq n (1+ n)
            candidate (format "%s (%d)" name n)))
    candidate))

(defun btw--note-config-use (name)
  "Record NAME as the most recently used configuration."
  (when name
    (setq btw-config-current name
          btw-config-history (cons name (delete name btw-config-history)))))

;;;###autoload
(defun btw-save-config (&optional name)
  "Save the selected frame's window configuration under NAME.
With a prefix argument, prompt for NAME instead of generating one from
the current time and the buffer of the largest window.  Saving under an
existing NAME replaces that configuration."
  (interactive "P")
  (when (active-minibuffer-window)
    (user-error "Finish the minibuffer before saving a configuration"))
  (let* ((name (cond ((stringp name) (string-trim name))
                     (name (string-trim
                            (read-string "Save window configuration as: "
                                         (btw--auto-config-name))))))
         (name (if (and name (not (string-empty-p name)))
                   name
                 (btw--uniquify-config-name (btw--auto-config-name))))
         (record (btw--config-snapshot))
         (cell (assoc name btw-saved-configs)))
    (if cell
        (setcdr cell record)
      (push (cons name record) btw-saved-configs))
    (btw--note-config-use name)
    (message "Saved window configuration %S" name)
    name))

(defun btw--read-config-name ()
  "Read a saved configuration name, live-previewing candidates.
Return the chosen name, or nil if the user quit.  The layout current on
entry is restored whenever the choice is not a saved configuration."
  (let ((names (mapcar #'car btw-saved-configs)))
    (unless names (user-error "No saved window configurations"))
    (let* ((orig (btw--config-snapshot))
           (minibuf nil)
           (hook (lambda ()
                   (let* ((cand (btw--current-candidate names))
                          (entry (and cand (assoc cand btw-saved-configs))))
                     (btw--preview-config
                      (if entry (cdr entry) orig))))))
      (let ((minibuffer-setup-hook
             (cons (lambda ()
                     (setq minibuf (current-buffer))
                     (add-hook 'post-command-hook hook 'append t))
                   minibuffer-setup-hook)))
        (let ((chosen (condition-case nil
                          (completing-read "Window configuration: " names nil t)
                        (quit nil))))
          (when (buffer-live-p minibuf)
            (with-current-buffer minibuf
              (remove-hook 'post-command-hook hook t)))
          (let ((entry (and chosen (assoc chosen btw-saved-configs))))
            (btw--preview-config (if entry (cdr entry) orig))
            (and entry chosen)))))))

;;;###autoload
(defun btw-switch-config ()
  "Switch to a saved window configuration chosen from the minibuffer.
Candidates are previewed live as you move through them; exiting without
a valid choice restores the layout you started from."
  (interactive)
  (let ((name (btw--read-config-name)))
    (when name
      (btw--note-config-use name)
      (message "Switched to window configuration %S" name))))

(defun btw--last-config-name ()
  "Return the most recently used configuration other than the current one."
  (catch 'found
    (dolist (name btw-config-history)
      (when (and (not (equal name btw-config-current))
                 (assoc name btw-saved-configs))
        (throw 'found name)))
    nil))

;;;###autoload
(defun btw-switch-to-last-config ()
  "Switch to the most recently used saved configuration other than this one.
Repeating the command alternates between the two most recent
configurations.  A shortcut for picking the same entry from
`btw-switch-config'."
  (interactive)
  (let* ((name (btw--last-config-name))
         (entry (and name (assoc name btw-saved-configs))))
    (unless entry
      (user-error "No earlier saved configuration to switch back to"))
    (btw--apply-config-record (cdr entry))
    (btw--note-config-use name)
    (message "Switched to window configuration %S" name)))

(defun btw--read-saved-name (prompt)
  "Read the name of a saved configuration with PROMPT."
  (let ((names (mapcar #'car btw-saved-configs)))
    (unless names (user-error "No saved window configurations"))
    (completing-read prompt names nil t)))

;;;###autoload
(defun btw-rename-config (old new)
  "Rename the saved window configuration OLD to NEW."
  (interactive
   (let ((old (btw--read-saved-name "Rename configuration: ")))
     (list old (read-string (format "Rename %S to: " old) old))))
  (let ((entry (assoc old btw-saved-configs)))
    (unless entry (user-error "No saved configuration named %S" old))
    (unless (equal old new)
      (when (assoc new btw-saved-configs)
        (user-error "A configuration named %S already exists" new))
      (setcar entry new)
      (setq btw-config-history
            (mapcar (lambda (n) (if (equal n old) new n)) btw-config-history))
      (when (equal btw-config-current old) (setq btw-config-current new))
      (message "Renamed %S to %S" old new))))

;;;###autoload
(defun btw-delete-config (name)
  "Delete the saved window configuration NAME."
  (interactive (list (btw--read-saved-name "Delete configuration: ")))
  (let ((entry (assoc name btw-saved-configs)))
    (unless entry (user-error "No saved configuration named %S" name))
    (setq btw-saved-configs (delq entry btw-saved-configs))
    (setq btw-config-history (delete name btw-config-history))
    (when (equal btw-config-current name) (setq btw-config-current nil))
    (message "Deleted window configuration %S" name)))

;;;###autoload
(defun btw-delete-all-configs (&optional all)
  "Delete every saved window configuration.
With prefix argument ALL, delete without asking for confirmation."
  (interactive "P")
  (unless btw-saved-configs
    (user-error "No saved window configurations"))
  (when (or all
            (yes-or-no-p (format "Delete all %d saved window configuration(s)? "
                                 (length btw-saved-configs))))
    (let ((n (length btw-saved-configs)))
      (setq btw-saved-configs nil
            btw-config-history nil
            btw-config-current nil)
      (message "Deleted %d window configuration(s)" n))))

(defun btw--count-key (key object)
  "Count entries whose car is KEY at any depth in OBJECT."
  (let ((n 0))
    (while (consp object)
      (when (eq (car object) key)
        (setq n (1+ n)))
      (setq n (+ n (btw--count-key key (car object))))
      (setq object (cdr object)))
    n))

(defun btw-describe-config (name)
  "Show the saved window configuration NAME in a buffer."
  (interactive (list (btw--read-saved-name "Describe configuration: ")))
  (let* ((record (cdr (assoc name btw-saved-configs)))
         (state (car record))
         (pairs (cdr record)))
    (with-current-buffer (get-buffer-create "*btw-config*")
      (erase-buffer)
      (insert (format "Name: %s\n" name))
      (insert (format "Pairings recorded: %d\n" (length pairs)))
      (insert (format "Buffer entries in state: %d\n"
                      (btw--count-key 'buffer state)))
      (insert (format "Leaf windows live now: %d\n\n"
                      (length (btw--tree-windows (btw--main-window)))))
      (insert "Pairings: ")
      (prin1 pairs (current-buffer))
      (insert "\n\n")
      (pp state (current-buffer))
      (goto-char (point-min))
      (pop-to-buffer (current-buffer)))))

(define-key btw-command-map (kbd "C-s") #'btw-save-config)
(define-key btw-command-map (kbd "S")   #'btw-save-config)
(define-key btw-command-map (kbd "C")   #'btw-switch-config)
(define-key btw-command-map (kbd "T")   #'btw-switch-to-last-config)
(define-key btw-command-map (kbd "C-o") #'btw-switch-to-last-config)
(define-key btw-command-map (kbd "R")   #'btw-rename-config)
(define-key btw-command-map (kbd "D")   #'btw-delete-config)
(define-key btw-command-map (kbd "M-d") #'btw-delete-all-configs)

(provide 'btw)
;;; btw.el ends here
