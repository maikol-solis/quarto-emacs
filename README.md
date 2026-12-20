# An emacs mode for quarto

`Quarto-mode` is an emacs mode for editing [quarto](https://quarto.org) documents.

## Installing

`quarto-mode` is available on MELPA. From emacs,

```
M-x package-refresh-contents
M-x package-install
  quarto-mode
```

### Using `quarto-mode`

Add this to your `.emacs` or `~/.emacs.d/init.el` file:

```elisp
;; load the library
(require 'quarto-mode)
```

The `quarto-mode` package will associate a quarto [polymode](https://github.com/polymode/polymode) to `.qmd` files.
That means that there isn't an actual `quarto-mode` mode. 
If you want to associate other files to the quarto polymode, you should use `poly-quarto-mode`, such as:

```elisp
;; Note that the following is not necessary to run quarto-mode in .qmd files! It's merely illustrating
;; how to associate different extensions to the mode.
(add-to-list 'auto-mode-alist '("\\.Rmd\\'" . poly-quarto-mode))

;; Or, with use-package:
(use-package quarto-mode
  :mode (("\\.Rmd" . poly-quarto-mode))
  )
```

### Dependencies

Quarto-mode requires Emacs 29.1 or later and the following packages:

- `(polymode "0.2.2")`
- `(poly-markdown "0.2.2")`
- `(markdown-mode "2.3")`
- `(request "0.3.2")`

### quarto-mode + ESS

If you have [ESS](https://ess.r-project.org/), `quarto-mode` will use it. Otherwise, it won't. Specifically, `quarto-mode` does not depend on ESS (or R), which means that if you want to use those features, you have to install ESS separately.

# Features

- `M-x quarto-preview`. Start a `quarto preview` server. If the current buffer has an associated file that exists in a quarto project, the command will preview the entire project. Otherwise, it will preview the specific file.
- Integration with poly-markdown's compilation. The default poly-markdown configuration runs plain `pandoc` on the document; `quarto-mode` uses `quarto render`.
- `C-u M-x quarto-preview` prompts for the output format (taken from the `format:` keys of the front matter) and previews it with `--to`.
- `quarto-preview-browser` chooses where the preview opens: the system browser (`quarto`, the default), nowhere (`nil`), or any function called with the URL, such as `eww` or `xwidget-webkit-browse-url`.
- Render on save: with `quarto-render-on-save`, or `editor: render-on-save: true` in the front matter, saving rerenders the document in the running preview.
- `M-x quarto-render` renders the current file in a compilation buffer; `M-x quarto-convert` converts between `.qmd` and `.ipynb`; `M-x quarto-preview-stop` stops the preview server.
- `M-x imenu` lists headings plus chunk labels (`#| label:`) and `{#id}` attributes.
- Completion (`completion-at-point`, so it works with corfu/company):
  - after `@`: cross-reference ids of the document and of the other files of its quarto project, and citation keys from the `bibliography:` BibTeX files (front matter and `_quarto.yml`);
  - after `#| ` in a code chunk: cell options, read from the schema of your quarto installation;
  - at the start of a front matter line: document options, from the same schema.
- `M-x quarto-insert-chunk` inserts a code chunk, prompting for its language (default: the previous chunk's). Inside a chunk it splits the chunk at the current line.
- Code evaluation in chunks: R through ESS, Python through `python.el`, and Julia through [julia-snail](https://github.com/gcv/julia-snail) or [julia-repl](https://github.com/tpapp/julia-repl), whichever minor mode is active.

## Key bindings

Quarto commands live under polymode's prefix (`M-n` by default, see `polymode-prefix-key`) next to polymode's own chunk commands. They are also in the *Quarto* menu.

| Key           | Command                                  |
|---------------|------------------------------------------|
| `M-n i`       | `quarto-insert-chunk`                    |
| `M-n p`       | `quarto-preview`                         |
| `M-n P`       | `quarto-preview-stop`                    |
| `M-n r`       | `quarto-render`                          |
| `M-n c`       | `quarto-convert`                         |
| `M-n C-n`     | next chunk (polymode)                    |
| `M-n C-p`     | previous chunk (polymode)                |
| `M-n v v`     | run chunk or region (polymode)           |
| `M-n v u`     | run chunks above point (polymode)        |
| `M-n v d`     | run chunks below point (polymode)        |
| `M-n v b`     | run all chunks (polymode)                |

## Customization

All options are in the `quarto` customization group (`M-x customize-group RET quarto`).

| Option                          | Default    | Effect                                                                                     |
|---------------------------------|------------|--------------------------------------------------------------------------------------------|
| `quarto-command`                | `quarto`   | Command used to run quarto.                                                                |
| `quarto-preview-browser`        | `quarto`   | Where the preview opens: system browser (`quarto`), nowhere (`nil`), or a function of the URL. |
| `quarto-preview-display-buffer` | `t`        | Show the preview process buffer when the preview starts.                                   |
| `quarto-preview-watch-inputs`   | `nil`      | When nil, pass `--no-watch-inputs`, so only Emacs triggers rerenders.                      |
| `quarto-render-on-save`         | `nil`      | Rerender in the running preview on save (also `editor: render-on-save: true`).             |
| `quarto-force-preview`          | `t`        | Route markdown-mode's render commands through `quarto preview`.                            |
| `quarto-chunk-languages`        | `r`, `python`, `julia`, … | Languages offered by `quarto-insert-chunk`.                                 |

## Differences in behavior between quarto-mode and markdown-mode

* `C-c C-c *` behavior

  `quarto-mode` uses features specific to quarto that make it behave
  differently from what `markdown-mode` users might expect. By
  default, `quarto-mode` uses `quarto preview`, which works through a
  custom web server, and does not produce disk output upon
  preview. `quarto preview` is significantly faster than rerendering
  entire files in interactive mode, so we encourage you to use it.
  
  However, if you wish to not use `quarto preview` and instead depend
  on the typical rendering mode of previewing, you can restore the
  standard `markdown-mode` behavior by changing the
  `quarto-force-preview` customization variable.
