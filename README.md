# canvas-backend-svg

Deterministic, accessible inline SVG for the [canvas-protocol](https://github.com/egao1980/canvas-protocol) chart model (slice H4h-1). Pure Lisp: no JS, no CFFI.

```lisp
(asdf:load-system "canvas-backend-svg")   ; registers itself as canvas:*chart-backend*
(canvas:to-html
 (canvas:make-chart :line :title "Temps"
                    :series (list (canvas:make-series "a" '((0 . 0) (5 . 10) (10 . 5))))))
;; => "<figure data-chart=\"line\"><svg id=\"chart-temps\" viewBox=\"0 0 640 360\" role=\"img\" …"
```

- Every kind of canvas-protocol 0.16.0: `:line`, `:bar` (grouped, categorical), `:scatter`, `:histogram` (equal-width bins), and since 0.3.0 `:stacked-bar`, `:box` (quartiles, whiskers, outliers) and `:heatmap` (its colour scale as the legend). `canvas:make-chart-grid` puts charts side by side with common axes.
- Per-series marks (0.2.0, canvas-protocol 0.6.0): each series is drawn by its `:mark` (`:line`, `:scatter`, `:step`, `:area`; NIL = the chart kind). A scatter can carry a fit `:line`; a `:histogram` chart bins its NIL-mark series and draws `:line` / `:area` / … series as overlays (points outside the bins' range dropped). Line-like series without markers (`:markers nil`, or `:auto` above `canvas:*auto-markers-limit*` = 100 points) are one `<polyline>` with a `<title>` naming the series, no `<circle>`s. Legend swatches follow the mark: rect (bars), circle (scatter), line ± marker (line, step), shaded rect + line (area).

```lisp
(canvas:make-chart :scatter
  :series (list (canvas:make-series "obs" observations)
                (canvas:make-series "fit" fit-points :mark :line :markers nil)))
(canvas:make-chart :histogram :bins 20
  :series (list (canvas:make-series "values" samples)
                (canvas:make-series "density" density-points :mark :line)))
```
- Scales: linear with Heckbert nice ticks (`nice-ticks`), base-10 log (`log-ticks`), time on calendar units in UTC (`time-ticks`). The tick and label functions are canvas-protocol's, exported again under the same names (0.3.0).
- Long category names (0.4.0): when one is wider than its band, the labels of the x axis are tilted by 45 degrees and the plot gives them room; what still does not fit ends in `…` with the whole name as a tooltip. With very narrow bands every k-th label is shown.
- Text is 12 pixels at the chart's own size and shrinks with the picture. Give a chart in a narrow column that column's width (`:width 320`).
- Byte-deterministic output: exact rational arithmetic, integer coordinates, and fixed label formatting (`format-tick`, `format-number`).
- Accessible: `role="img"`, `aria-labelledby` pointing at `<title>` and `<desc>`, and a `<title>` tooltip on every mark.
- Themeable: no colour literals but the cells of a heat map, whose colours are its data. Marks use `currentColor` and each series carries `data-series="n"`. `palette-css` gives the Okabe–Ito rules a theme includes.
- CSP-clean (`canvas:csp-violations` is empty) and survives `canvas:freeze`.

Design: [cl-stack/docs/capabilities/canvas.md § H4h-1](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/canvas.md). The rules live in the header comments of `src/*.lisp`.

## License

MIT — see [LICENSE](LICENSE).
