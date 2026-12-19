;;; quarto-mode.el --- A (poly)mode for https://quarto.org -*- lexical-binding: t -*-
;;
;; Author: Carlos Scheidegger
;; Maintainer: Carlos Scheidegger
;; Copyright (C) 2022 RStudio PBC
;; Version: 0.0.5
;; Package-Requires: ((emacs "29.1") (polymode "0.2.2") (poly-markdown "0.2.2") (markdown-mode "2.3") (request "0.3.2"))
;; URL: https://github.com/quarto-dev/quarto-emacs
;; Keywords: languages, multi-modes
;;
;; ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;; This file is *NOT* part of GNU Emacs.
;;
;; This program is free software; you can redistribute it and/or
;; modify it under the terms of the GNU General Public License as
;; published by the Free Software Foundation; either version 3, or
;; (at your option) any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
;; General Public License for more details.
;;
;; You should have received a copy of the GNU General Public License
;; along with this program; see the file COPYING.  If not, write to
;; the Free Software Foundation, Inc., 51 Franklin Street, Fifth
;; Floor, Boston, MA 02110-1301, USA.
;;
;; ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;;; Commentary:
;;
;; ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;;; Code:

(require 'polymode)
(require 'markdown-mode)
(require 'poly-markdown)
(require 'shell)
(require 'mode-local)
(require 'request)

;;; Requires ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(defconst quarto-mode--docstring
  "Minor mode for editing quarto files.")

;; this package doesn't require poly-R, ess-mode, or ess-r-mode, but
;; works differently when these are available.
(if (and (require 'ess-mode nil t)
         (require 'ess-r-mode nil t)
         (require 'poly-R nil t))
;;;###autoload (autoload 'poly-quarto-mode "quarto-mode")
    (define-polymode poly-quarto-mode poly-markdown+r-mode
      "Minor mode for editing quarto files."
      :lighter " Quarto"
      :keymap nil
      :innermodes '(:inherit poly-r-markdown-inline-code-innermode))
;;;###autoload (autoload 'poly-quarto-mode "quarto-mode")
  (define-polymode poly-quarto-mode poly-markdown-mode
    "Minor mode for editing quarto files."
    :lighter " Quarto"
    :keymap nil
    :innermodes '(:inherit poly-markdown-inline-code-innermode)))

;;; Customizable variables ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(defgroup quarto nil
  "Settings for the quarto polymode."
  :group 'polymode)

(defcustom quarto-root-polymode
  (pm-polymode :name "R"
               :hostmode 'pm-host/R
               :innermodes '(pm-inner/fundamental))
  "Root polymode with R host intended to be inherited from."
  :group 'quarto
  :type 'object)

(defcustom quarto-poly-markdown-exporter
  (pm-shell-exporter :name "quarto"
		     :from
		     '(("quarto" "\\.qmd" "quarto Markdown"
			"quarto render --to=%t --output=%o"))
		     :to
		     '(("auto" . quarto-pm--shell-auto-selector)
                       ("default" . quarto-pm--shell-auto-selector)
		       ("html" "html" "html document" "html")
                       ("pdf" "pdf" "pdf document" "pdf")
                       ("word" "docx" "word document" "docx")
		       ("revealjs" "html" "revealjs presentation" "revealjs"))) ;; TODO fill this out automatically
  "Quarto Markdown exporter.
Please note that with \\='AUTO DETECT\\=' export options, output
file names are inferred by quarto from the appropriate metadata.
That is, output file names don't comply with
`polymode-exporter-output-file-format'."
  :group 'polymode-export
  :type 'object)

(polymode-register-exporter quarto-poly-markdown-exporter
			    nil poly-quarto-polymode)

(defcustom quarto-preview-display-buffer t
  "When nil, `quarto-preview' does not automatically display buffer."
  :group 'quarto
  :type 'boolean)

(defcustom quarto-preview-watch-inputs nil
  "When non-nil, `quarto-preview' rerenders when input files change on disk.
When nil, pass `--no-watch-inputs' so rerenders are only triggered
from Emacs."
  :group 'quarto
  :type 'boolean)

(defcustom quarto-preview-browser 'quarto
  "Where `quarto-preview' shows the rendered document.
The symbol `quarto' lets quarto open the system browser itself.
nil opens nothing.  A function, such as `eww' or
`xwidget-webkit-browse-url', is called with the preview URL."
  :group 'quarto
  :type '(choice (const :tag "Let quarto open the system browser" quarto)
                 (const :tag "Do not open a browser" nil)
                 (function :tag "Function called with the URL")))

(defcustom quarto-render-on-save nil
  "When non-nil, saving a file rerenders it in the running preview.
The document can also opt in with `editor: render-on-save: true'
in its front matter.  Nothing happens when no preview is running."
  :group 'quarto
  :type 'boolean)

(defcustom quarto-force-preview t
  "When t, route markdown rendering through `quarto-preview'.
This avoids producing disk output for every render command."
  :group 'quarto
  :type 'boolean)

(defcustom quarto-command (let ((cmd (executable-find "quarto")))
			    (and cmd (file-name-nondirectory cmd)))
  "Command to run quarto."
  :group 'quarto
  :type '(choice (string :tag "Shell command") (repeat (string)) function))

;;; Functions ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(defun quarto-pm--output-file-sniffer ()
  "Detect the output format from a quarto run."
  (goto-char (point-min))
  (let (files)
    (while (re-search-forward "Output created: +\\(.*\\)" nil t)
      (push (expand-file-name (match-string 1)) files))
    (reverse (delete-dups files))))

(defun quarto-pm--shell-auto-selector (action &rest _ignore)
  "Select the output format automatically from a run of quarto in a shell.

  ACTION decides which action to take, `doc`, `command` or `output-file`.

  (This is an internal function.)"
  (cl-case action
    (doc "AUTO DETECT")
    (command "quarto render %i")
    (output-file #'quarto-pm--output-file-sniffer)))

;; FIXME will this work on windows? :shrug:
(defun quarto-mode--parent-directories (file-name)
  "Produce a list of parent directories of FILE-NAME."
  (let* ((dir (file-name-directory file-name))
	 (result '()))
    (while (not (string-equal dir "/"))
      (push dir result)
      (setq dir (file-name-directory
		 (substring dir 0 -1))))
    (push "/" result)
    (reverse result)))
	    
(defun quarto-mode--buffer-in-quarto-project-p ()
  "Return the directory holding the buffer's _quarto.yml, or nil.
The search walks up from the current buffer's file looking for a
\"_quarto.yml\" project configuration."
  (locate-dominating-file buffer-file-name "_quarto.yml"))

;; A single preview process is shared by all buffers: previewing a
;; second file replaces the preview of the first one.
(defvar quarto-mode--preview-process nil
  "The running `quarto preview' process, if any.")
(defvar quarto-mode--preview-url nil
  "Parsed URL served by the running `quarto preview' process.")

(defun quarto-mode--process-line (line)
  "Process line LINE from a `quarto-preview' output."
  (let ((re-url "Browse at \\(https?://[^ \t\r\n]+\\)"))
    (cond
     ((string-match re-url line)
      (let ((url (match-string 1 line))
            (first-time (null quarto-mode--preview-url)))
        (setq quarto-mode--preview-url (url-generic-parse-url url))
        (when (and first-time (functionp quarto-preview-browser))
          ;; Leave the process filter before opening a window.
          (run-at-time 0 nil quarto-preview-browser url)))))))

(defun quarto-mode--process-filter (proc string)
  "Filter the output generated by a `quarto-preview' process.
This is a process filter operating on process PROC and input STRING."
  (with-current-buffer (get-buffer "*quarto-preview*")
    (let ((prev-lines (count-lines (point-min) (point-max))))
      (comint-output-filter proc string)
      (let* ((curr-lines (count-lines (point-min) (point-max)))
	     (this-line prev-lines))
	(save-excursion
	  (goto-char (point-min))
	  (forward-line (- this-line 1))
	  (while (<= this-line curr-lines)
	    (let ((line (buffer-substring (point)
					  (progn (forward-line 1)
						 (point)))))
	      (quarto-mode--process-line line)
	      (setq this-line (+ this-line 1)))))))))

;; we obtained this uuid ourselves on 2022-04-04
(defconst quarto-mode--quarto-preview-uuid "5E89DF46-0E7B-4604-A76A-58EC4E12A11B")

(defvar quarto-mode--preview-format nil
  "Output format requested for the running preview, or nil for the default.")

(defun quarto-mode--front-matter-bounds ()
  "Return (BEG . END) of the YAML front matter of the buffer, or nil."
  (save-excursion
    (save-restriction
      (widen)
      (goto-char (point-min))
      (when (looking-at "---[ \t]*$")
        (forward-line 1)
        (let ((beg (point)))
          (when (re-search-forward "^\\(---\\|\\.\\.\\.\\)[ \t]*$" nil t)
            (cons beg (match-beginning 0))))))))

(defun quarto-mode--front-matter-formats ()
  "Return the output formats listed under `format:' in the front matter."
  (let ((bounds (quarto-mode--front-matter-bounds))
        formats indent)
    (when bounds
      (save-excursion
        (save-restriction
          (widen)
          (goto-char (car bounds))
          (when (re-search-forward "^format:[ \t]*\\([^ \t\n#]*\\)" (cdr bounds) t)
            (if (not (string-empty-p (match-string 1)))
                (push (match-string-no-properties 1) formats)
              (forward-line 1)
              (while (< (point) (cdr bounds))
                (cond
                 ((looking-at-p "[ \t]*\\(#.*\\)?$"))
                 ((looking-at-p "[^ \t]")
                  (goto-char (cdr bounds)))
                 ((looking-at "\\([ \t]+\\)\\([[:alnum:]_.+-]+\\):")
                  (unless indent
                    (setq indent (length (match-string 1))))
                  (when (= indent (length (match-string 1)))
                    (push (match-string-no-properties 2) formats))))
                (forward-line 1)))))))
    (nreverse formats)))

(defun quarto-mode--read-format ()
  "Read an output format, offering the formats of the front matter first."
  (let* ((formats (or (quarto-mode--front-matter-formats)
                      '("html" "pdf" "docx" "revealjs" "typst")))
         (default (car formats)))
    (completing-read (format-prompt "Preview format" default)
                     formats nil nil nil nil default)))

(defun quarto-preview (&optional format)
  "Start (or restart) a quarto preview process.
The preview process automatically rerenders documents.  With a
prefix argument, prompt for the output FORMAT to preview, taken
from the front matter.

`quarto-preview` checks parent directories for a `_quarto.yml`
file.  If one is found, then `quarto-preview` previews that entire
project, this is \"project mode\"..

If not, then `quarto-preview` previews the file for the current
buffer, this is \"file mode\".

In project mode, project files aren't automatically watched in
the file system.

To control whether or not to show the display, customize
`quarto-preview-display-buffer`.  To let quarto rerender on file
changes, customize `quarto-preview-watch-inputs`.  To choose where
the document is shown, customize `quarto-preview-browser'."
  (interactive (list (when current-prefix-arg
                       (quarto-mode--read-format))))
  (when quarto-mode--preview-process
    (delete-process quarto-mode--preview-process))
  (when (get-buffer "*quarto-preview*")
    (kill-buffer "*quarto-preview*"))
  (setq quarto-mode--preview-url nil
        quarto-mode--preview-format format)
  (let* ((process
	  (let ((process-environment (cons (concat "QUARTO_RENDER_TOKEN="
						   quarto-mode--quarto-preview-uuid)
					   process-environment)))
	    (make-process :name (format "quarto-preview-%s" buffer-file-name)
			  :buffer "*quarto-preview*"
			  :command (append
				    (list quarto-command "preview" buffer-file-name)
				    (when format
				      (list "--to" format))
				    (unless quarto-preview-watch-inputs
				      '("--no-watch-inputs"))
				    (unless (eq quarto-preview-browser 'quarto)
				      '("--no-browser")))))))
    (setq quarto-mode--preview-process process)
    (with-current-buffer (process-buffer process)
      (when quarto-preview-display-buffer
	(display-buffer (current-buffer)))
      (shell-mode)
      (set-process-filter process 'quarto-mode--process-filter))))

(defvar poly-quarto-mode-map)

(defun quarto-preview-stop ()
  "Stop the running quarto preview process, if any."
  (interactive)
  (if (process-live-p quarto-mode--preview-process)
      (progn
        (delete-process quarto-mode--preview-process)
        (setq quarto-mode--preview-process nil)
        (message "Quarto preview stopped"))
    (message "No quarto preview running")))

(defun quarto-render ()
  "Render the current file with `quarto render' in a compilation buffer."
  (interactive)
  (unless buffer-file-name
    (user-error "Buffer is not visiting a file"))
  (save-buffer)
  (compile (format "%s render %s" quarto-command
                   (shell-quote-argument buffer-file-name))))

;;; Chunks ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(defcustom quarto-chunk-languages
  '("r" "python" "julia" "bash" "sql" "ojs" "mermaid" "dot")
  "Languages offered for completion by `quarto-insert-chunk'."
  :group 'quarto
  :type '(repeat string))

(defconst quarto-mode--chunk-header-re
  "^[ \t]*```+[ \t]*{\\([[:alnum:]_.+-]+\\)"
  "Regexp matching a code chunk header; group 1 is the language.")

(defun quarto-mode--chunk-language-before-point ()
  "Return the language of the closest chunk header before point, or nil."
  (save-excursion
    (when (re-search-backward quarto-mode--chunk-header-re nil t)
      (match-string-no-properties 1))))

(defun quarto-mode--in-chunk-body-p ()
  "Return non-nil when point is inside the body of a fenced code chunk.
Inline code spans do not count."
  (let ((span (pm-innermost-span)))
    (and (eq (car span) 'body)
         (save-excursion
           (goto-char (nth 1 span))
           (when (bolp)
             (forward-line -1))
           (beginning-of-line)
           (looking-at-p quarto-mode--chunk-header-re)))))

(defun quarto-insert-chunk (language)
  "Insert a LANGUAGE code chunk and move point inside it.
Inside the body of a code chunk, split that chunk at the current
line instead.  Interactively, prompt for LANGUAGE, defaulting to
the language of the previous chunk."
  (interactive
   (let ((default (or (quarto-mode--chunk-language-before-point) "r")))
     (list (completing-read (format-prompt "Chunk language" default)
                            quarto-chunk-languages nil nil nil nil default))))
  (if (quarto-mode--in-chunk-body-p)
      (progn
        (beginning-of-line)
        (insert "```\n\n```{" language "}\n"))
    (if (quarto-mode--blank-line-p)
        (delete-region (line-beginning-position) (line-end-position))
      (end-of-line)
      (insert "\n"))
    ;; Keep the chunk separated from surrounding text by blank lines.
    (unless (or (bobp) (quarto-mode--blank-line-p -1))
      (insert "\n"))
    (insert "```{" language "}\n")
    (save-excursion
      (insert "\n```")
      (cond ((eobp) (insert "\n"))
            ((not (quarto-mode--blank-line-p 1)) (insert "\n"))))))

(defun quarto-mode--blank-line-p (&optional n)
  "Return non-nil if the line N lines away from point is blank.
N defaults to 0, the current line.  Lines past the buffer end are blank."
  (save-excursion
    (or (/= 0 (forward-line (or n 0)))
        (looking-at-p "[ \t]*$"))))

;;; Outline and completion ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(defconst quarto-mode--label-re
  "^[ \t]*\\(?:#\\|//\\|--\\)|[ \t]*label:[ \t]*[\"']?\\([[:alnum:]_:-]+\\)"
  "Regexp matching a `#| label:' cell option; group 1 is the label.")

(defconst quarto-mode--attribute-id-re
  "{[^}\n]*?#\\([[:alpha:]][[:alnum:]_:-]*\\)"
  "Regexp matching an `{#id}' attribute; group 1 is the identifier.")

(defconst quarto-mode--cell-option-prefix-re
  "^[ \t]*\\(?:#\\|//\\|--\\)|[ \t]*"
  "Regexp matching the comment prefix of a cell option line, up to the option.")

(defun quarto-mode--scan-ids ()
  "Return (ID . POSITION) pairs for labels and `{#id}' attributes, in order."
  (let (ids)
    (save-excursion
      (save-restriction
        (widen)
        (dolist (re (list quarto-mode--label-re quarto-mode--attribute-id-re))
          (goto-char (point-min))
          (while (re-search-forward re nil t)
            (push (cons (match-string-no-properties 1) (match-beginning 0))
                  ids)))))
    (sort ids (lambda (a b) (< (cdr a) (cdr b))))))

(defvar-local quarto-mode--imenu-base-function nil
  "The `imenu-create-index-function' that quarto-mode extends.")

(defun quarto-mode--imenu-create-index ()
  "Return an imenu index of headings plus chunk labels and `{#id}'s."
  (let ((index (and quarto-mode--imenu-base-function
                    (funcall quarto-mode--imenu-base-function)))
        (ids (quarto-mode--scan-ids)))
    (if ids
        (append index (list (cons "Labels" ids)))
      index)))

(defvar quarto-mode--file-cache (make-hash-table :test #'equal)
  "Cache of per-file scan results, keyed by (KIND . FILE).
Values are (MTIME . RESULT).")

(defun quarto-mode--cached-file-scan (kind file scanner)
  "Return SCANNER's result on FILE, cached under KIND until FILE changes.
SCANNER is called without arguments in a buffer holding FILE."
  (let* ((key (cons kind file))
         (mtime (file-attribute-modification-time (file-attributes file)))
         (hit (gethash key quarto-mode--file-cache)))
    (if (and hit (equal (car hit) mtime))
        (cdr hit)
      (let ((result (with-temp-buffer
                      (insert-file-contents file)
                      (funcall scanner))))
        (puthash key (cons mtime result) quarto-mode--file-cache)
        result))))

(defun quarto-mode--project-files ()
  "Return the other .qmd files of the current quarto project."
  (let ((root (and buffer-file-name
                   (quarto-mode--buffer-in-quarto-project-p)))
        (self (and buffer-file-name (file-truename buffer-file-name))))
    (when root
      (seq-remove
       (lambda (f) (equal (file-truename f) self))
       (directory-files-recursively
        root "\\.qmd\\'" nil
        (lambda (dir)
          (not (string-match-p "\\`[._]\\|\\`\\(renv\\|node_modules\\)\\'"
                               (file-name-nondirectory dir)))))))))

(defun quarto-mode--crossref-ids ()
  "Return the cross-reference ids of the buffer and its quarto project."
  (delete-dups
   (append (mapcar #'car (quarto-mode--scan-ids))
           (mapcan (lambda (f)
                     (copy-sequence
                      (quarto-mode--cached-file-scan
                       'ids f (lambda () (mapcar #'car (quarto-mode--scan-ids))))))
                   (quarto-mode--project-files)))))

(defun quarto-mode--yaml-values (key beg end)
  "Return the values of top-level KEY between BEG and END.
Handle `key: value', `key: [a, b]' and a block list of `- value'."
  (save-excursion
    (goto-char beg)
    (when (re-search-forward
           (format "^%s:[ \t]*\\([^#\n]*\\)" (regexp-quote key)) end t)
      (let ((inline (string-trim (match-string-no-properties 1)))
            values)
        (cond
         ((string-prefix-p "[" inline)
          (split-string (string-trim inline "\\[" "\\]")
                        "," t "[ \t\"']+"))
         ((not (string-empty-p inline))
          (list (string-trim inline "[\"']" "[\"']")))
         (t
          (forward-line 1)
          (while (and (< (point) end)
                      (looking-at "[ \t]+-[ \t]*\\([^#\n]+\\)"))
            (push (string-trim (match-string-no-properties 1) "[\"' \t]+" "[\"' \t]+")
                  values)
            (forward-line 1))
          (nreverse values)))))))

(defun quarto-mode--bibliography-files ()
  "Return the bibliography files of the document and its quarto project."
  (let ((bounds (quarto-mode--front-matter-bounds))
        (root (and buffer-file-name
                   (quarto-mode--buffer-in-quarto-project-p)))
        files)
    (when bounds
      (save-restriction
        (widen)
        (dolist (f (quarto-mode--yaml-values "bibliography"
                                             (car bounds) (cdr bounds)))
          (push (expand-file-name f) files))))
    (when root
      (let ((config (expand-file-name "_quarto.yml" root)))
        (dolist (f (quarto-mode--cached-file-scan
                    'bibliography config
                    (lambda ()
                      (quarto-mode--yaml-values "bibliography"
                                                (point-min) (point-max)))))
          (push (expand-file-name f root) files))))
    (seq-filter #'file-readable-p (delete-dups files))))

(defun quarto-mode--bib-keys ()
  "Return the citation keys of the document's BibTeX bibliographies."
  (mapcan
   (lambda (file)
     (copy-sequence
      (quarto-mode--cached-file-scan
       'bib file
       (lambda ()
         (let (keys)
           (while (re-search-forward
                   "^[ \t]*@\\([[:alpha:]]+\\)[ \t]*[{(][ \t]*\\([^, \t\n]+\\)," nil t)
             (unless (member (downcase (match-string 1))
                             '("comment" "string" "preamble"))
               (push (match-string-no-properties 2) keys)))
           keys)))))
   (seq-filter (lambda (f) (string-match-p "\\.bib\\(tex\\)?\\'" f))
               (quarto-mode--bibliography-files))))

(defun quarto-mode--schema-directory ()
  "Return the schema directory of the quarto installation, or nil."
  (let ((exe (and (stringp quarto-command) (executable-find quarto-command))))
    (when exe
      (let ((dir (expand-file-name "../share/schema"
                                   (file-name-directory (file-truename exe)))))
        (and (file-directory-p dir) dir)))))

(defvar quarto-mode--schema-cache (make-hash-table :test #'equal)
  "Option names read from quarto schema files, keyed by file glob.")

(defun quarto-mode--schema-names (glob)
  "Return the option names declared in quarto schema files matching GLOB."
  (with-memoization (gethash glob quarto-mode--schema-cache)
    (let ((dir (quarto-mode--schema-directory)))
      (when dir
        (delete-dups
         (mapcan (lambda (file)
                   (with-temp-buffer
                     (insert-file-contents file)
                     (let (names)
                       (while (re-search-forward
                               "^- name: \\([[:alnum:]_-]+\\)" nil t)
                         (push (match-string-no-properties 1) names))
                       names)))
                 (file-expand-wildcards (expand-file-name glob dir))))))))

(defconst quarto-mode--fallback-cell-options
  '("label" "echo" "eval" "output" "include" "warning" "error" "message"
    "cache" "code-fold" "fig-cap" "fig-alt" "fig-width" "fig-height"
    "fig-align" "tbl-cap" "layout-ncol" "column")
  "Cell options offered when the quarto schema cannot be found.")

(defun quarto-mode--capf-ref ()
  "Complete cross-reference ids and citation keys after `@'."
  (unless (quarto-mode--in-chunk-body-p)
    (let ((end (point)))
      (save-excursion
        (skip-chars-backward "[:alnum:]_:.-")
        (when (and (eq (char-before) ?@)
                   (or (= (1- (point)) (point-min))
                       (memq (char-before (1- (point)))
                             '(?\s ?\t ?\n ?\[ ?\( ?\; ?-))))
          (let* ((ids (quarto-mode--crossref-ids))
                 (keys (quarto-mode--bib-keys)))
            (list (point) end (delete-dups (append ids keys))
                  :annotation-function
                  (lambda (c) (if (member c ids) " xref" " cite"))
                  :exclusive 'no)))))))

(defun quarto-mode--capf-cell-option ()
  "Complete cell option names on `#|' lines inside code chunks."
  (when (quarto-mode--in-chunk-body-p)
    (let ((end (point)))
      (save-excursion
        (skip-chars-backward "[:alnum:]-")
        (when (looking-back quarto-mode--cell-option-prefix-re
                            (line-beginning-position))
          (list (point) end
                (or (quarto-mode--schema-names "cell-*.yml")
                    quarto-mode--fallback-cell-options)
                :exclusive 'no
                :exit-function
                (lambda (_string status)
                  (when (eq status 'finished)
                    (insert ": ")))))))))

(defun quarto-mode--capf-front-matter ()
  "Complete top-level front matter keys."
  (let ((bounds (quarto-mode--front-matter-bounds))
        (end (point)))
    (when (and bounds (<= (car bounds) end (cdr bounds)))
      (save-excursion
        (skip-chars-backward "[:alnum:]_-")
        (when (bolp)
          (let ((names (quarto-mode--schema-names "document-*.yml")))
            (when names
              (list (point) end names
                    :exclusive 'no
                    :exit-function
                    (lambda (_string status)
                      (when (eq status 'finished)
                        (insert ": ")))))))))))

(defun quarto-mode--completion-at-point ()
  "Complete cross-references, citations, cell options and front matter."
  (or (quarto-mode--capf-ref)
      (quarto-mode--capf-cell-option)
      (quarto-mode--capf-front-matter)))

(defun quarto-convert ()
  "Convert the current file between .qmd and .ipynb with `quarto convert'."
  (interactive)
  (unless buffer-file-name
    (user-error "Buffer is not visiting a file"))
  (save-buffer)
  (compile (format "%s convert %s" quarto-command
                   (shell-quote-argument buffer-file-name))))

(easy-menu-define quarto-menu
  (list poly-quarto-mode-map)
  "Menu for `quarto-mode'."
  '("Quarto"
    ["Start Preview" quarto-preview t]
    ["Preview Format..." (quarto-preview (quarto-mode--read-format)) t]
    ["Stop Preview" quarto-preview-stop t]
    ["Render" quarto-render t]
    ["Convert qmd/ipynb" quarto-convert t]
    ["Render on Save" (customize-set-variable 'quarto-render-on-save
                                              (not quarto-render-on-save))
     :style toggle :selected quarto-render-on-save]
    "---"
    ["Insert Chunk" quarto-insert-chunk t]
    ["Next Chunk" polymode-next-chunk t]
    ["Previous Chunk" polymode-previous-chunk t]
    "---"
    ["Run Chunk or Region" polymode-eval-region-or-chunk t]
    ["Run Chunks Above" polymode-eval-buffer-from-beg-to-point t]
    ["Run Chunks Below" polymode-eval-buffer-from-point-to-end t]
    ["Run All Chunks" polymode-eval-buffer t]))

(defvar quarto-mode-prefix-map
  (let ((map (make-sparse-keymap)))
    (define-key map "i" #'quarto-insert-chunk)
    (define-key map "p" #'quarto-preview)
    (define-key map "P" #'quarto-preview-stop)
    (define-key map "r" #'quarto-render)
    (define-key map "c" #'quarto-convert)
    map)
  "Quarto commands bound under `polymode-prefix-key'.
It inherits polymode's own prefix map, so chunk navigation and
evaluation keys keep working.")

;; Bind our own prefix map instead of adding keys to the inherited one,
;; which is shared by every polymode.
(when polymode-prefix-key
  (let ((parent (lookup-key poly-quarto-mode-map polymode-prefix-key)))
    (when (and (keymapp parent)
               (not (eq parent quarto-mode-prefix-map)))
      (set-keymap-parent quarto-mode-prefix-map parent))
    (define-key poly-quarto-mode-map polymode-prefix-key
                quarto-mode-prefix-map)))

;;;###autoload
(add-to-list 'auto-mode-alist '("\\.qmd\\'" . poly-quarto-mode))

(cl-defun quarto-mode--preview-refresh-complete
    (&key response &allow-other-keys)
  "Refresh `quarto-preview' when the rerender RESPONSE is not 200.

This is an internal function."
  (unless (= (request-response-status-code response) 200)
    (quarto-preview quarto-mode--preview-format)))

(defun quarto-mode--preview-ready-p ()
  "Return non-nil when a preview server is running and its URL is known."
  (and (process-live-p quarto-mode--preview-process)
       quarto-mode--preview-url))

(defun quarto-mode--preview-rerender (file)
  "Ask the running preview server to rerender FILE.
Restart the preview when the server does not answer with 200."
  (let ((req (format "%s://%s:%s/%s?path=%s"
		     (url-type quarto-mode--preview-url)
		     (url-host quarto-mode--preview-url)
		     (url-port quarto-mode--preview-url)
		     quarto-mode--quarto-preview-uuid
		     (url-hexify-string file))))
    (request req :sync t
      :complete #'quarto-mode--preview-refresh-complete)))

(defun quarto-mode--maybe-preview (name)
  "Call `quarto-preview' with filename NAME when needed.
In that case it errors intentionally, to keep `markdown-command'
from finishing."
  (with-current-buffer (get-file-buffer name)
    (progn
      ;; only run these when preview is enabled
      (when quarto-force-preview
	(save-buffer)
	(cond
	 ;; no process or exited process: restart
	 ((not (process-live-p quarto-mode--preview-process))
	  (quarto-preview quarto-mode--preview-format)
	  (error "Opening %s via quarto-preview" name))
	 ((not quarto-mode--preview-url)
	  (error "Quarto preview is still starting"))
	 (t
	  (quarto-mode--preview-rerender buffer-file-name)
	  ;; this is not really an error,
	  ;; but it's the best way to signal to emacs that we're done here.
	  (error "Refreshing %s in quarto-preview" name)))))))

(defun quarto-mode--render-on-save-p ()
  "Return non-nil when the current document should rerender on save."
  (or quarto-render-on-save
      (let ((bounds (quarto-mode--front-matter-bounds)))
        (and bounds
             (save-excursion
               (save-restriction
                 (widen)
                 (goto-char (car bounds))
                 (re-search-forward "^[ \t]*render-on-save:[ \t]*true\\b"
                                    (cdr bounds) t)))))))

(defun quarto-mode--after-save ()
  "Rerender the saved quarto document in the running preview, if enabled."
  (when (and (bound-and-true-p poly-quarto-mode)
             (quarto-mode--preview-ready-p)
             (quarto-mode--render-on-save-p))
    (quarto-mode--preview-rerender
     (or buffer-file-name (buffer-file-name (buffer-base-buffer))))))

(add-hook 'after-save-hook #'quarto-mode--after-save)

(defun quarto-mode-markdown-command (begin-region end-region buf name)
  "Call quarto, typically from inside `markdown'.

Ensure quarto has rendered NAME (necessary if in a project).  If
not in a project, render the region given by BEGIN-REGION and
END-REGION, and insert the output of `quarto render' in BUF."

  ;; This handles previews (it all goes through quarto-preview instead of render)
  (quarto-mode--maybe-preview name)

  ;; This handles non-project files.
  ;; Quarto expects files to be in specific locations, so we
  ;; use make-temp-name instead of make-temp-file
  (let* ((file-directory (file-name-directory name))
	 (quarto-input-name (concat (make-temp-name file-directory) ".qmd"))
	 (quarto-output-name (concat (file-name-sans-extension quarto-input-name) ".html")))
    (write-region begin-region end-region quarto-input-name)
    (call-process quarto-command
		  nil
		  "*quarto-render-output*"
		  t
		  "render" quarto-input-name (concat "--output=" quarto-output-name) "--self-contained")
    (with-current-buffer buf
      (insert-file-contents quarto-output-name))
    (delete-file quarto-input-name)
    (delete-file quarto-output-name)))

(defvar quarto-mode-advice-installed nil)

(defun quarto-mode-default-hook ()
  "Set up the default file-local variables in quarto-mode."

  ;; This needs to happen in a hook rather than in mode-variables
  ;; because poly-mode uses other modes and we want to change their
  ;; own values

  ;; tell markdown-mode to use quarto-command for C-c C-c
  (setq-local markdown-command #'quarto-mode-markdown-command)
  (setq-local markdown-command-needs-filename t)
  (unless (eq imenu-create-index-function #'quarto-mode--imenu-create-index)
    (setq-local quarto-mode--imenu-base-function imenu-create-index-function)
    (setq-local imenu-create-index-function #'quarto-mode--imenu-create-index))
  (add-hook 'completion-at-point-functions
            #'quarto-mode--completion-at-point nil t)
  (unless quarto-mode-advice-installed
    (advice-add #'fill-paragraph :around #'quarto-mode--fill-paragraph)
    (setq quarto-mode-advice-installed t)))

(defun quarto-mode-unload-function ()
  "Pre-cleanup when `unload-feature` is called."
  (remove-hook 'after-save-hook #'quarto-mode--after-save)
  (when quarto-mode-advice-installed
    (advice-remove #'fill-paragraph #'quarto-mode--fill-paragraph)
    (setq quarto-mode-advice-installed nil)))

(add-hook 'poly-quarto-mode-hook #'quarto-mode-default-hook)

;;; Python evaluation ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(declare-function python-shell-send-region "python" (beg end &optional send-main msg))

(defun quarto-mode--eval-python-region (beg end _msg)
  "Send Python region from BEG to END to the inferior Python process."
  (python-shell-send-region beg end))

(defun quarto-mode--python-mode-hook ()
  "Set up Python code evaluation in polymode chunks."
  (when (bound-and-true-p polymode-mode)
    (setq-local polymode-eval-region-function
                #'quarto-mode--eval-python-region)))

(with-eval-after-load 'python
  (add-hook 'python-mode-hook #'quarto-mode--python-mode-hook)
  (when (boundp 'python-ts-mode-hook)
    (add-hook 'python-ts-mode-hook #'quarto-mode--python-mode-hook)))

;;; Julia evaluation ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(declare-function julia-snail-send-code-cell "julia-snail" (block-start block-end))
(declare-function julia-repl--send-string "julia-repl"
                  (string &optional no-newline no-bracketed-paste))

(defun quarto-mode--eval-julia-region (beg end _msg)
  "Send Julia region from BEG to END to the running Julia REPL.
Use julia-snail when `julia-snail-mode' is on, else julia-repl."
  (cond
   ((bound-and-true-p julia-snail-mode)
    (julia-snail-send-code-cell beg end))
   ((bound-and-true-p julia-repl-mode)
    (julia-repl--send-string (buffer-substring-no-properties beg end)))
   (t (user-error
       "Enable `julia-snail-mode' or `julia-repl-mode' to evaluate Julia"))))

(defun quarto-mode--julia-mode-hook ()
  "Set up Julia code evaluation in polymode chunks."
  (when (bound-and-true-p polymode-mode)
    (setq-local polymode-eval-region-function
                #'quarto-mode--eval-julia-region)))

(add-hook 'julia-mode-hook #'quarto-mode--julia-mode-hook)
(add-hook 'julia-ts-mode-hook #'quarto-mode--julia-mode-hook)

;;; Advice functions ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(defun quarto-mode--is-block-p ()
  "Return non-nil if thing at point is a quarto block."
  (let ((this-para (thing-at-point 'paragraph t)))
    (or (quarto-mode--is-start-of-block-p this-para)
	(quarto-mode--is-end-of-block-p this-para))))

(defun quarto-mode--is-start-of-block-p (para)
  "Return non-nil if PARA is the start of a pandoc block."
  (string-match "^::: {[^}]+}" para))

(defun quarto-mode--is-end-of-block-p (para)
  "Return non-nil if PARA is the end of a pandoc block."
  (string-match ":::$" para))

(defun quarto-mode--fill-paragraph (orig-fun &rest args)
  "Fill paragraph in quarto mode.
Overrides `fill-paragraph` which is ORIG-FUN when necessary and
passes ARGS to it."
  (cond
   ((and (boundp 'poly-quarto-mode)
	 (quarto-mode--is-block-p))
    (let* ((para (thing-at-point 'paragraph t))
	   (is-start (quarto-mode--is-start-of-block-p para))
	   (is-end (quarto-mode--is-end-of-block-p para)))
      (save-excursion
	(when is-start
	  (re-search-backward "::: *{[^}]+}")
	  (re-search-forward "::: *{[^}]+}")
	  (insert "\n"))
	(when is-end
	  (re-search-forward ":::")
	  (re-search-backward ":::")
	  (insert "\n")
	  (forward-paragraph -2))
	(apply orig-fun args)
	(when is-start
	  (delete-char 1))
	(forward-paragraph)
	(when is-end
	  (delete-char 1)))))
   (t (apply orig-fun args))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(provide 'quarto-mode)

;;; quarto-mode.el ends here
