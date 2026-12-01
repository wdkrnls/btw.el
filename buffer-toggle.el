;;; buffer-toggle-window.el --- Window-local buffer toggles -*- lexical-binding: t; -*-

(defun btw--get (param)
  "Return window PARAM of the selected window."
  (window-parameter (selected-window) param))

(defun btw--set (param value)
  "Set window PARAM of the selected window to VALUE."
  (set-window-parameter (selected-window) param value))

(defun btw-most-recent-pdf (&optional prefix)
  "Toggle the selected window between its sticky buffer and the most recent PDF.
With PREFIX, force the current buffer to become the window's new sticky buffer."
  (interactive "P")
  (let ((sticky (btw--get 'btw-sticky-buffer-wp)))
    (if (or (derived-mode-p 'pdf-view-mode)
            (derived-mode-p 'doc-view-mode))
        (if (buffer-live-p sticky)
            (switch-to-buffer sticky)
          (btw--set 'btw-sticky-buffer-wp nil)
          (switch-to-buffer (other-buffer (current-buffer) t))
          (message "Sticky buffer was closed. Switched to the next available buffer."))
      (let ((found-pdf
             (catch 'match
               (dolist (buf (buffer-list))
                 (with-current-buffer buf
                   (when (or (derived-mode-p 'pdf-view-mode)
                             (derived-mode-p 'doc-view-mode))
                     (throw 'match buf)))))))
        (if found-pdf
            (progn
              (when (or prefix
                        (null sticky)
                        (not (buffer-live-p sticky)))
                (btw--set 'btw-sticky-buffer-wp (current-buffer))
                (message "Sticky buffer set to: %s" (buffer-name)))
              (switch-to-buffer found-pdf))
          (message "No PDF buffers found!"))))))

(defun btw-other-buffer (&optional prefix)
  "Toggle the selected window between the current buffer and its `other-buffer'.
With PREFIX, force the current buffer to become the window's new sticky buffer."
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

(provide 'buffer-toggle-window)
