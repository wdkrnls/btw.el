;;; btw.el --- Window-local buffer toggles -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Kyle Andrews
;; Author: Kyle Andrews <kyle.c.andrews@gmail.com>
;; Keywords: convenience, files
;; Package-Requires: ((emacs "27.1"))
;; Version: 0.1.1

;;; Commentary:

;; Window-local toggles between two buffers.  Each window remembers a single
;; pair -- the buffer it was on and the buffer it toggled to -- in the window
;; parameters `btw-toggled-buffer-wp' and `btw-last-buffer-wp', so Emacs
;; discards the state automatically when a window is deleted.  The partner may
;; be an ordinary buffer or a PDF; `btw-last-buffer' toggles either the same
;; way.
;;
;;   C-x M-w o   toggle between this window's buffer and its partner
;;   C-x M-w p   pair with the most recent PDF buffer, then switch
;;   C-x M-w b   pair with a buffer you choose, then switch
;;   C-x M-w c   clear this window's toggle state (prefix: all windows)
;;
;; The two pairing commands accept a prefix argument meaning "don't switch,
;; just record the pair".

;;; Code:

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

(provide 'btw)
;;; btw.el ends here
