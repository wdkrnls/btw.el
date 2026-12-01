;;; btw.el --- Window-local buffer toggles -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Kyle Andrews
;; Author: Kyle Andrews <kyle.c.andrews@gmail.com>
;; Keywords: convenience, files
;; Package-Requires: ((emacs "27.1"))
;; Version: 0.1.0

;;; Commentary:

;; Window-local toggles between two buffers.  Unlike global buffer toggle
;; commands, all state lives in window parameters (`btw-sticky-buffer-wp',
;; `btw-toggled-buffer-wp', `btw-last-buffer-wp', `btw-pdf-buffer-wp'), so
;; each window keeps its own pair and Emacs discards the state automatically
;; when a window is deleted.
;;
;;   C-x M-w d   toggle between this window's sticky buffer and its PDF document
;;               (prefix arg re-pins the sticky buffer)
;;   C-x M-w o   toggle between this window's buffer and its `other-buffer'
;;               (prefix arg re-seeds the toggle pair)

;;; Code:

(defun btw--get (param)
  "Return window PARAM of the selected window."
  (window-parameter (selected-window) param))

(defun btw--set (param value)
  "Set window PARAM of the selected window to VALUE."
  (set-window-parameter (selected-window) param value))

(defun btw--find-pdf-buffer ()
  "Return a PDF buffer to toggle to, or nil.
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
  "Function returning a PDF buffer for `btw-last-pdf-buffer' to toggle to.
Called with no arguments; should return a live buffer or nil.  The
default is the global search; tests bind this to remove that search
from the picture.")

;;;###autoload
(defun btw-last-pdf-buffer (&optional prefix)
  "Toggle the selected window between its sticky buffer and its PDF.
The window remembers which PDF it was last toggled to; with PREFIX, force
the current buffer to become the window's new sticky buffer."
  (interactive "P")
  (let ((sticky (btw--get 'btw-sticky-buffer-wp))
        (pdf    (btw--get 'btw-pdf-buffer-wp)))
    (if (or (derived-mode-p 'pdf-view-mode)
            (derived-mode-p 'doc-view-mode))
        (if (buffer-live-p sticky)
            (switch-to-buffer sticky)
          (btw--set 'btw-sticky-buffer-wp nil)
          (switch-to-buffer (other-buffer (current-buffer) t))
          (message "Sticky buffer was closed. Switched to the next available buffer."))
      (let ((target (if (and (buffer-live-p pdf)
                             (not (eq pdf (current-buffer))))
                        pdf
                      (funcall btw-pdf-buffer-function))))
        (if target
            (progn
              (when (or prefix
                        (null sticky)
                        (not (buffer-live-p sticky)))
                (btw--set 'btw-sticky-buffer-wp (current-buffer))
                (message "Sticky buffer set to: %s" (buffer-name)))
              (btw--set 'btw-pdf-buffer-wp target)
              (switch-to-buffer target))
          (message "No PDF buffers found!"))))))

;;;###autoload
(defun btw-last-buffer (&optional prefix)
  "Toggle the selected window between the current buffer and its `other-buffer'.
With PREFIX, reset this window's toggle pair from the current buffer."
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
        (btw--set 'btw-toggled-buffer-wp (current-buffer))
        (btw--set 'btw-last-buffer-wp new-last)
        (message "Toggled buffer set to: %s and last buffer set to: %s"
                 (buffer-name) (buffer-name new-last))
        (switch-to-buffer new-last)))))

;;;###autoload
(defun btw-pick-buffer (stay buffer)
  "Pair the selected window's current buffer with BUFFER.
BUFFER is read from the minibuffer, defaulting to this window's
remembered last buffer (or `other-buffer').  This seeds the same pair
that `btw-last-buffer' toggles, so that command then switches between
the two buffers.

With prefix argument STAY, do not switch to BUFFER; just record the
pair and remain in the current buffer."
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
      (btw--set 'btw-toggled-buffer-wp home)
      (btw--set 'btw-last-buffer-wp buffer)
      (if stay
          (message "Paired %s with %s (staying put)"
                   (buffer-name home) (buffer-name buffer))
        (switch-to-buffer buffer)
        (message "Paired %s with %s"
                 (buffer-name home) (buffer-name buffer)))))))

(defun btw--clear-window (window)
  "Clear all `btw' toggle state from WINDOW."
  (dolist (param '(btw-sticky-buffer-wp btw-toggled-buffer-wp
                   btw-last-buffer-wp btw-pdf-buffer-wp))
    (set-window-parameter window param nil)))

;;;###autoload
(defun btw-clear-toggles (&optional all)
  "Clear `btw' toggle state for the selected window.
With prefix argument ALL (\\[universal-argument]), clear the state of
every window in the selected frame instead."
  (interactive "P")
  (if all
      (progn
        (dolist (win (window-list nil 'no-minibuffer))
          (btw--clear-window win))
        (message "Cleared btw toggles for all windows."))
    (btw--clear-window (selected-window))
    (message "Cleared btw toggles for this window.")))

;;;###autoload
(defvar btw-command-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "d") #'btw-last-pdf-buffer)
    (define-key map (kbd "o") #'btw-last-buffer)
    (define-key map (kbd "p") #'btw-pick-buffer)
    (define-key map (kbd "c") #'btw-clear-toggles)
    map)
  "Keymap for `btw' commands.")

;;;###autoload
(define-key global-map (kbd "C-x M-w") 'btw-command-map)

(provide 'btw)
;;; btw.el ends here
