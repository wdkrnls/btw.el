;;; btw.el --- Window-local buffer toggles -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Kyle Andrews
;; Author: Kyle Andrews <kyle.c.andrews@gmail.com>
;; Keywords: convenience, files
;; Package-Requires: ((emacs "27.1"))
;; Version: 0.1.0

;;; Commentary:

;; Window-local toggles between two buffers.  Unlike global buffer toggle
;; commands, all state lives in window parameters (`btw-sticky-buffer-wp',
;; `btw-toggled-buffer-wp', `btw-other-buffer-wp', `btw-pdf-buffer-wp'), so
;; each window keeps its own pair and Emacs discards the state automatically
;; when a window is deleted.
;;
;;   C-x M-w p   toggle between this window's sticky buffer and its PDF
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
  "Function returning a PDF buffer for `btw-most-recent-pdf' to toggle to.
Called with no arguments; should return a live buffer or nil.  The
default is the global search; tests bind this to remove that search
from the picture.")

;;;###autoload
(defun btw-most-recent-pdf (&optional prefix)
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
(defun btw-other-buffer (&optional prefix)
  "Toggle the selected window between the current buffer and its `other-buffer'.
With PREFIX, reset this window's toggle pair from the current buffer."
  (interactive "P")
  (let ((toggled (btw--get 'btw-toggled-buffer-wp))
        (other   (btw--get 'btw-other-buffer-wp)))
    (if (and (not prefix)
             (buffer-live-p toggled)
             (buffer-live-p other))
        (if (eq (current-buffer) other)
            (switch-to-buffer toggled)
          (switch-to-buffer other))
      (let ((new-other (other-buffer)))
        (btw--set 'btw-toggled-buffer-wp (current-buffer))
        (btw--set 'btw-other-buffer-wp new-other)
        (message "Toggled buffer set to: %s and other buffer set to: %s"
                 (buffer-name) (buffer-name new-other))
        (switch-to-buffer new-other)))))

;;;###autoload
(defvar btw-command-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "p") #'btw-most-recent-pdf)
    (define-key map (kbd "o") #'btw-other-buffer)
    map)
  "Keymap for `btw' commands.")

;;;###autoload
(define-key global-map (kbd "C-x M-w") 'btw-command-map)

(provide 'btw)
;;; btw.el ends here
