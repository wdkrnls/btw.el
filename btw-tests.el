;;; btw-tests.el --- ERT tests for btw.el  -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Kyle Andrews
;; Author: Kyle Andrews <kyle.c.andrews@gmail.com>
;; Keywords: convenience, files

;;; Commentary:

;; ERT tests for buffer-toggle-window (btw.el).  No cl-lib: mocking is
;; done with plain `fset' + `unwind-protect'.  The four `btw-find-pdf-*'
;; tests exercise the real global search; every other toggle test binds
;; `btw-pdf-buffer-function' so it cannot depend on what else is open.

;;; Code:

(require 'ert)
(require 'btw)

;;; Helpers: isolation --------------------------------------------------

(defun btw-test--kill-strays ()
  "Kill leftover *btw* buffers, clearing the modified flag first.
Without the flag clear, `kill-buffer' can decline to kill a modified
buffer, leaving a zombie that the PDF finder will happily return."
  (dolist (buf (buffer-list))
    (when (string-prefix-p "*btw" (buffer-name buf))
      (with-current-buffer buf (set-buffer-modified-p nil))
      (ignore-errors (kill-buffer buf)))))

(defun btw-test--reset-window ()
  "Clear btw window parameters on the selected window."
  (dolist (p '(btw-toggled-buffer-wp btw-last-buffer-wp))
    (set-window-parameter (selected-window) p nil)))

(defmacro btw-test-with-window (&rest body)
  "Run BODY in a single, selected window, restoring the layout afterwards.
Sweeps stray buffers and clears btw window parameters first."
  (declare (indent 0) (debug body))
  `(save-window-excursion
     (btw-test--kill-strays)
     (delete-other-windows)
     (btw-test--reset-window)
     ,@body))

;;; Helpers: buffers ----------------------------------------------------

(defun btw-test-buffer (name)
  "Return a fresh `fundamental-mode' buffer named NAME."
  (let ((buf (generate-new-buffer name)))
    (with-current-buffer buf (fundamental-mode))
    buf))

;; No pdf-tools stub: `btw.el' only tests `derived-mode-p', which reads
;; `major-mode'.  Set the symbol directly instead of invoking the real
;; `pdf-view-mode' (which wants a file-visiting buffer).
(defun btw-test-pdf-buffer ()
  "Return a fresh buffer whose `major-mode' is `pdf-view-mode'."
  (let ((buf (generate-new-buffer "*btw-pdf*")))
    (with-current-buffer buf
      (setq major-mode 'pdf-view-mode
            mode-name "PDF"))
    buf))

(defun btw-test-doc-buffer ()
  "Return a fresh buffer whose `major-mode' is `doc-view-mode'."
  (let ((buf (generate-new-buffer "*btw-doc*")))
    (with-current-buffer buf
      (setq major-mode 'doc-view-mode
            mode-name "DocView"))
    buf))

;;; Helpers: mocking ----------------------------------------------------

(defmacro btw-test--with-buffer-list (buffers &rest body)
  "Evaluate BODY with `buffer-list' temporarily returning BUFFERS.
BUFFERS is a form evaluating to a list of buffers."
  (declare (indent 1) (debug (form body)))
  `(let ((btw-test--orig (symbol-function 'buffer-list)))
     (unwind-protect
         (progn
           (fset 'buffer-list (lambda (&optional _frame) ,buffers))
           ,@body)
       (fset 'buffer-list btw-test--orig))))

(defmacro btw-test--with-pdf-finder (buffer &rest body)
  "Evaluate BODY with `btw-pdf-buffer-function' returning BUFFER."
  (declare (indent 1) (debug (form body)))
  `(let ((btw-pdf-buffer-function (lambda () ,buffer)))
     ,@body))

(defmacro btw-test--with-read-buffer (fn &rest body)
  "Evaluate BODY with `read-buffer' replaced by FN.
FN is a form evaluating to a function called with `read-buffer' args."
  (declare (indent 1) (debug (form body)))
  `(let ((btw-test--orig (symbol-function 'read-buffer)))
     (unwind-protect
         (progn (fset 'read-buffer ,fn) ,@body)
       (fset 'read-buffer btw-test--orig))))

;;; btw--get / btw--set -------------------------------------------------

(ert-deftest btw-get-set-are-window-local ()
  (save-window-excursion
    (delete-other-windows)
    (let* ((w1 (selected-window))
           (w2 (split-window w1)))
      (with-selected-window w1 (btw--set 'btw-test-wp 1))
      (with-selected-window w2 (btw--set 'btw-test-wp 2))
      (should (equal (window-parameter w1 'btw-test-wp) 1))
      (should (equal (window-parameter w2 'btw-test-wp) 2))
      (with-selected-window w1 (should (equal (btw--get 'btw-test-wp) 1))))))

;;; btw--find-pdf-buffer (real search) ---------------------------------

(ert-deftest btw-find-pdf-prefers-visible ()
  (save-window-excursion
    (delete-other-windows)
    (btw-test--kill-strays)
    (let* ((hidden (btw-test-pdf-buffer))
           (shown  (btw-test-pdf-buffer))
           (w2 (split-window (selected-window))))
      (unwind-protect
          (progn
            (set-window-buffer w2 shown)
            (btw-test--with-buffer-list (list hidden shown)
              (should (eq (btw--find-pdf-buffer) shown))))
        (kill-buffer hidden)
        (kill-buffer shown)))))

(ert-deftest btw-find-pdf-falls-back-to-first ()
  (save-window-excursion
    (delete-other-windows)
    (btw-test--kill-strays)
    (let ((a (btw-test-pdf-buffer))
          (b (btw-test-pdf-buffer)))
      (unwind-protect
          (btw-test--with-buffer-list (list a b)
            (should (eq (btw--find-pdf-buffer) a)))
        (kill-buffer a)
        (kill-buffer b)))))

(ert-deftest btw-find-pdf-matches-doc-view ()
  (save-window-excursion
    (delete-other-windows)
    (btw-test--kill-strays)
    (let ((doc (btw-test-doc-buffer)))
      (unwind-protect
          (btw-test--with-buffer-list (list doc)
            (should (eq (btw--find-pdf-buffer) doc)))
        (kill-buffer doc)))))

(ert-deftest btw-find-pdf-none ()
  (save-window-excursion
    (delete-other-windows)
    (btw-test--kill-strays)
    (let ((a (btw-test-buffer "*btw-a*")))
      (unwind-protect
          (btw-test--with-buffer-list (list a)
            (should-not (btw--find-pdf-buffer)))
        (kill-buffer a)))))

;;; btw-last-pdf-buffer -------------------------------------------------

(ert-deftest btw-pdf-pairs-and-switches ()
  (btw-test-with-window
    (let ((home (btw-test-buffer "*btw-home*"))
          (pdf  (btw-test-pdf-buffer))
          (win  (selected-window)))
      (unwind-protect
          (btw-test--with-pdf-finder pdf
            (switch-to-buffer home)
            (btw-last-pdf-buffer)
            (should (eq (window-buffer win) pdf))
            (should (eq (window-parameter win 'btw-toggled-buffer-wp) home))
            (should (eq (window-parameter win 'btw-last-buffer-wp) pdf)))
        (kill-buffer home)
        (kill-buffer pdf)))))

(ert-deftest btw-last-buffer-toggles-a-pdf-pair ()
  (btw-test-with-window
    (let ((home (btw-test-buffer "*btw-home*"))
          (pdf  (btw-test-pdf-buffer))
          (win  (selected-window)))
      (unwind-protect
          (btw-test--with-pdf-finder pdf
            (switch-to-buffer home)
            (btw-last-pdf-buffer)          ; pair, now in pdf
            (btw-last-buffer)
            (should (eq (window-buffer win) home))
            (btw-last-buffer)
            (should (eq (window-buffer win) pdf)))
        (kill-buffer home)
        (kill-buffer pdf)))))

(ert-deftest btw-last-pdf-buffer-prefix-stays ()
  (btw-test-with-window
    (let ((home (btw-test-buffer "*btw-home*"))
          (pdf  (btw-test-pdf-buffer))
          (win  (selected-window)))
      (unwind-protect
          (btw-test--with-pdf-finder pdf
            (switch-to-buffer home)
            (btw-last-pdf-buffer '(4))
            (should (eq (window-buffer win) home))
            (should (eq (window-parameter win 'btw-last-buffer-wp) pdf))
            (btw-last-buffer)
            (should (eq (window-buffer win) pdf)))
        (kill-buffer home)
        (kill-buffer pdf)))))

(ert-deftest btw-last-pdf-buffer-none-found ()
  (btw-test-with-window
    (let ((home (btw-test-buffer "*btw-home*"))
          (win  (selected-window)))
      (unwind-protect
          (btw-test--with-pdf-finder nil
            (switch-to-buffer home)
            (should-error (btw-last-pdf-buffer) :type 'user-error)
            (should (eq (window-buffer win) home))
            (should-not (window-parameter win 'btw-last-buffer-wp)))
        (kill-buffer home)))))

;;; btw-last-buffer -----------------------------------------------------

(ert-deftest btw-last-buffer-seeds-and-switches ()
  (btw-test-with-window
    (let ((a   (btw-test-buffer "*btw-a*"))
          (win (selected-window)))
      (unwind-protect
          (progn
            (switch-to-buffer a)
            (btw-last-buffer)
            (let ((b (window-buffer win)))
              (should-not (eq b a))
              (should (eq (window-parameter win 'btw-toggled-buffer-wp) a))
              (should (eq (window-parameter win 'btw-last-buffer-wp) b))
              (btw-last-buffer)
              (should (eq (window-buffer win) a))
              (btw-last-buffer)
              (should (eq (window-buffer win) b))))
        (kill-buffer a)))))

(ert-deftest btw-last-buffer-prefix-reseeds ()
  (btw-test-with-window
    (let ((a   (btw-test-buffer "*btw-a*"))
          (win (selected-window)))
      (unwind-protect
          (progn
            (switch-to-buffer a)
            (btw-last-buffer)              ; seed from a
            (switch-to-buffer a)           ; manual detour back
            (btw-last-buffer '(4))         ; prefix: re-seed from a
            (should (eq (window-parameter win 'btw-toggled-buffer-wp) a))
            (should (buffer-live-p (window-parameter win 'btw-last-buffer-wp))))
        (kill-buffer a)))))

;;; btw-pick-buffer -----------------------------------------------------

(ert-deftest btw-pick-buffer-pairs-and-switches ()
  (btw-test-with-window
    (let ((home  (btw-test-buffer "*btw-home*"))
          (other (btw-test-buffer "*btw-other*"))
          (win   (selected-window)))
      (unwind-protect
          (progn
            (switch-to-buffer home)
            (btw-pick-buffer nil other)
            (should (eq (window-buffer win) other))
            (should (eq (window-parameter win 'btw-toggled-buffer-wp) home))
            (should (eq (window-parameter win 'btw-last-buffer-wp) other))
            (btw-last-buffer)
            (should (eq (window-buffer win) home))
            (btw-last-buffer)
            (should (eq (window-buffer win) other)))
        (kill-buffer home)
        (kill-buffer other)))))

(ert-deftest btw-pick-buffer-prefix-sets-pair-without-switching ()
  (btw-test-with-window
    (let ((home  (btw-test-buffer "*btw-home*"))
          (other (btw-test-buffer "*btw-other*"))
          (win   (selected-window)))
      (unwind-protect
          (progn
            (switch-to-buffer home)
            (btw-pick-buffer '(4) other)
            (should (eq (window-buffer win) home))   ; stayed put
            (should (eq (window-parameter win 'btw-toggled-buffer-wp) home))
            (should (eq (window-parameter win 'btw-last-buffer-wp) other))
            ;; pair is live: btw-last-buffer now jumps to the partner
            (btw-last-buffer)
            (should (eq (window-buffer win) other)))
        (kill-buffer home)
        (kill-buffer other)))))

(ert-deftest btw-pick-buffer-rejects-current-buffer ()
  (btw-test-with-window
    (let ((home (btw-test-buffer "*btw-home*")))
      (unwind-protect
          (progn
            (switch-to-buffer home)
            (should-error (btw-pick-buffer nil home) :type 'user-error)
            (should-not (window-parameter (selected-window)
                                          'btw-toggled-buffer-wp)))
        (kill-buffer home)))))

(ert-deftest btw-pick-buffer-default-is-remembered-last ()
  (btw-test-with-window
    (let ((home (btw-test-buffer "*btw-home*"))
          (last (btw-test-buffer "*btw-last*"))
          (win  (selected-window)))
      (unwind-protect
          (progn
            (switch-to-buffer home)
            (btw-pick-buffer nil last)      ; pair home <-> last
            (btw-last-buffer)               ; back to home
            (should (eq (window-buffer win) home))
            ;; interactive call: the prompt should offer `last' as default
            (btw-test--with-read-buffer
             (lambda (_prompt &optional default &rest _)
               (should (equal default (buffer-name last)))
               (buffer-name last))
             (call-interactively #'btw-pick-buffer))
            (should (eq (window-buffer win) last)))
        (kill-buffer home)
        (kill-buffer last)))))

;;; btw-clear-toggles ---------------------------------------------------

(ert-deftest btw-clear-toggles-wipes-selected-window ()
  (btw-test-with-window
    (let ((home (btw-test-buffer "*btw-home*"))
          (pdf  (btw-test-pdf-buffer))
          (win  (selected-window)))
      (unwind-protect
          (btw-test--with-pdf-finder pdf
            (switch-to-buffer home)
            (btw-last-buffer)              ; seed toggled/last pair
            (btw-last-pdf-buffer)          ; re-pair with pdf
            (btw-clear-toggles)
            (dolist (p '(btw-toggled-buffer-wp btw-last-buffer-wp))
              (should-not (window-parameter win p))))
        (kill-buffer home)
        (kill-buffer pdf)))))

(ert-deftest btw-clear-toggles-only-affects-selected-window ()
  (save-window-excursion
    (delete-other-windows)
    (btw-test--kill-strays)
    (let* ((w1 (selected-window))
           (a  (btw-test-buffer "*btw-a*"))
           (b  (btw-test-buffer "*btw-b*"))
           (w2 (split-window w1)))
      (unwind-protect
          (progn
            (with-selected-window w1 (switch-to-buffer a) (btw-last-buffer))
            (with-selected-window w2 (switch-to-buffer b) (btw-last-buffer))
            (with-selected-window w1 (btw-clear-toggles))
            (should-not (window-parameter w1 'btw-toggled-buffer-wp))
            (should (eq (window-parameter w2 'btw-toggled-buffer-wp) b)))
        (kill-buffer a)
        (kill-buffer b)))))

(ert-deftest btw-clear-toggles-prefix-clears-all-windows ()
  (save-window-excursion
    (delete-other-windows)
    (btw-test--kill-strays)
    (let* ((w1 (selected-window))
           (a  (btw-test-buffer "*btw-a*"))
           (b  (btw-test-buffer "*btw-b*"))
           (w2 (split-window w1)))
      (unwind-protect
          (progn
            (with-selected-window w1 (switch-to-buffer a) (btw-last-buffer))
            (with-selected-window w2 (switch-to-buffer b) (btw-last-buffer))
            (btw-clear-toggles '(4))
            (dolist (win (list w1 w2))
              (dolist (p '(btw-toggled-buffer-wp btw-last-buffer-wp))
                (should-not (window-parameter win p)))))
        (kill-buffer a)
        (kill-buffer b)))))

;;; Window-locality -----------------------------------------------------

(ert-deftest btw-commands-are-window-local ()
  (save-window-excursion
    (delete-other-windows)
    (let* ((w1 (selected-window))
           (a  (btw-test-buffer "*btw-a*"))
           (b  (btw-test-buffer "*btw-b*"))
           (w2 (split-window w1)))
      (unwind-protect
          (progn
            (with-selected-window w1
              (switch-to-buffer a)
              (btw-last-buffer))
            (with-selected-window w2
              (switch-to-buffer b)
              (btw-last-buffer))
            (should (eq (window-parameter w1 'btw-toggled-buffer-wp) a))
            (should (eq (window-parameter w2 'btw-toggled-buffer-wp) b))
            (should-not (eq (window-parameter w1 'btw-last-buffer-wp)
                            (window-parameter w2 'btw-last-buffer-wp))))
        (kill-buffer a)
        (kill-buffer b)))))

;;; Keymap --------------------------------------------------------------

(ert-deftest btw-command-map-is-a-keymap ()
  (should (keymapp (indirect-function 'btw-command-map))))

(ert-deftest btw-command-map-bindings ()
  (should (eq (lookup-key btw-command-map (kbd "o")) #'btw-last-buffer))
  (should (eq (lookup-key btw-command-map (kbd "p")) #'btw-last-pdf-buffer))
  (should (eq (lookup-key btw-command-map (kbd "b")) #'btw-pick-buffer))
  (should (eq (lookup-key btw-command-map (kbd "c")) #'btw-clear-toggles)))

(provide 'btw-tests)
;;; btw-tests.el ends here
