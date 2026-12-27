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
- Horizontal bars (0.6.0, canvas-protocol 0.19.0): `:orientation :horizontal` for `:bar` and `:stacked-bar`. A name longer than two fifths of the width ends in `…` with the whole name as a tooltip. `:value-labels t` writes values at the ends of bars, `:value-lines t` draws lines at the values.
- No tick label is cut at the edge of the picture (0.6.0): a date at the right end moves inwards, wide values at the left push the plot to the right. A chart whose labels fit has the same bytes as before.
- Text is 12 pixels at the chart's own size and shrinks with the picture. Give a chart in a narrow column that column's width (`:width 320`).
- Byte-deterministic output: exact rational arithmetic, integer coordinates, and fixed label formatting (`format-tick`, `format-number`).
- Accessible: `role="img"`, `aria-labelledby` pointing at `<title>` and `<desc>`, and a `<title>` tooltip on every mark.
- Themeable: no colour literals but the cells of a heat map, whose colours are its data. Marks use `currentColor` and each series carries `data-series="n"`. `palette-css` gives the Okabe–Ito rules a theme includes.
- CSP-clean (`canvas:csp-violations` is empty) and survives `canvas:freeze`.

## A chart as one SVG file

`chart-document` (0.5.0) gives the same picture as the text of a file that needs no page: for a markdown post, a README, a mail, an `<img>`.

```lisp
(with-open-file (out "sales.svg" :direction :output :if-exists :supersede :external-format :utf-8)
  (write-string (canvas-backend-svg:chart-document
                 (canvas:make-chart :bar :title "Sales"
                                    :series (list (canvas:make-series "2026" '(("Q1" . 3) ("Q2" . 5))))))
                out))
```

- `:scheme` is `:light`, `:dark` or `:both` (the default): light, and dark for a reader who prefers it. In an `<img>` that is the reader's setting, not a switch on your page. `:light` and `:dark` have no `<style>` at all, and a program without CSS shows `:both` in light.
- `:theme` (default `canvas:*default-theme*`, see `canvas:derive-theme`) gives the surface, the text colour and the font. Series have `canvas:*chart-palette*` and `canvas:*chart-palette-dark*`, or their own `:color`, the same in both schemes.
- The title is drawn above the chart, in as many lines as it needs, so the file is higher than `:height` (32 pixels for one line). Title and description are there for screen readers as on a page; in an `<img>` write the `alt` too.
- No script, no link, no reference to another file; the font is named, not embedded. Text is written by xml-protocol; a character that XML cannot hold becomes U+FFFD.
- The same arguments give the same text. `render-chart` is unchanged. For a `canvas:make-chart-grid`, write one file a chart.

Design: [cl-stack/docs/capabilities/canvas.md § H4h-1](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/canvas.md). The rules live in the header comments of `src/*.lisp`.

## License

MIT — see [LICENSE](LICENSE).
