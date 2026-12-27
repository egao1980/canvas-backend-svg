(in-package #:canvas-backend-svg)

;;; The SVG chart backend (H4h-1). Locked design: cl-stack/docs/capabilities/canvas.md
;;; § H4h-1. Rules below are the contract; the golden strings in
;;; tests/golden-test.lisp are worked examples of every rule.
;;;
;;; ---------------------------------------------------------------- building
;;; Output is html-protocol nodes (stack-html), never strings: html-protocol
;;; 0.1.1 escapes every text node (& < >) and attribute value (& " <) when it
;;; serializes, so escaping happens by construction and nothing here escapes by
;;; hand. Elements are made with CANVAS:EL (keyword tag, attribute plist: the
;;; CSP refusals of canvas-protocol apply) -- except the <svg> root, made with
;;; STACK-HTML:MAKE-HTML-ELEMENT and an attribute alist, because EL lowercases
;;; attribute names and "viewBox" must keep its case. xml-protocol is not used:
;;; canvas trees, CSP-VIOLATIONS and FREEZE all work on html-protocol nodes, and
;;; inline SVG in HTML is parsed by the HTML parser.
;;; Attribute values: integers as integers (EL prints ~D), strings as strings.
;;; Output order = the order written below. No generated ids, no hash tables,
;;; no timestamps: same chart + same :id -> byte-identical TO-HTML.
;;;
;;; ---------------------------------------------------------------- entry
;;; RENDER-CHART (backend svg-backend) chart &key id -> <figure> node.
;;;   1. CANVAS:VALIDATE-CHART (INVALID-CHART propagates).
;;;   2. ID: a string [A-Za-z][A-Za-z0-9_-]*, else CANVAS-ERROR; default
;;;      (CHART-ID chart).
;;;   3. Every series COLOR (when non-NIL) must be "#" + 3 or 6 hex digits, or
;;;      1-20 lowercase ASCII letters (a CSS colour name); else
;;;      CANVAS:INVALID-CHART :field :series.
;;;
;;; CHART-ID chart -> "chart-" + slug of the title; slug: the title
;;;   downcased, each run of characters other than ASCII [a-z0-9] replaced by
;;;   one "-", "-" trimmed from both ends, cut to 32 characters, "-" trimmed
;;;   again. No title or an empty slug -> the kind's name ("line" "bar"
;;;   "scatter" "histogram"). Title "Sales" -> "chart-sales";
;;;   "<script>alert(1)</script>" -> "chart-script-alert-1-script".
;;;
;;; ---------------------------------------------------------------- tree
;;; <figure data-chart="KIND">                       KIND = kind name, lowercase
;;;   <svg id="ID" viewBox="0 0 W H" role="img" aria-labelledby="ID-title ID-desc"
;;;        fill="currentColor" font-family="sans-serif" font-size="12">
;;;     <title id="ID-title">TITLE</title>
;;;     <desc id="ID-desc">DESC</desc>
;;;     X-AXIS group, Y-AXIS group, one SERIES group per series (chart order),
;;;     LEGEND group when shown
;;;   </svg>
;;;   <figcaption>TITLE</figcaption>                 only when the chart has a title
;;; </figure>
;;; No width/height attributes: the viewBox makes the SVG scale to its
;;; container (the themes' "figure[data-chart] svg { max-width: 100%; height:
;;; auto }"). W, H = CHART-WIDTH / CHART-HEIGHT.
;;; TITLE = the chart title, else the kind's label: "Line chart" "Bar chart"
;;;   "Scatter chart" "Histogram".
;;; DESC = the chart description, else
;;;   (format nil "~A of ~D series: ~{~A~^, ~}." label n items), item =
;;;   (format nil "~A (~D ~A~:P)" name count noun count) -- noun by the
;;;   series' effective mark: "point" for line/scatter/step/area, "bar" for
;;;   bar, "value" for histogram; count = the number of points of that
;;;   series: "Line chart of 1 series: a (3 points)."
;;;
;;; ---------------------------------------------------------------- layout
;;; Margins: left 56 (72 with a y-axis label), right 16, top 16 (40 with a
;;; legend), bottom 40 (56 with an x-axis label). Plot box: X0 = left,
;;; X1 = W - right, YB (bottom) = H - bottom, YT (top) = top; when X1 <= X0,
;;; X1 = X0 + 1; when YB <= YT, YB = YT + 1.
;;; Position of a value: clamp it into the domain [d0, d1], then
;;;   linear/time: t = (v - d0) / (d1 - d0) exactly;
;;;   log: t = (lg v - lg d0) / (lg d1 - lg d0), lg x = the exact integer k when
;;;        x is exactly 10^k, else (/ (log (float x 1d0)) (log 10d0));
;;;   x = X0 + t (X1 - X0), y = YB - t (YB - YT); printed coordinates are
;;;   ROUNDED: (floor (+ p 1/2)). Integers only -- no float ever reaches the
;;;   output.
;;; Domains and ticks: ticks.lisp ("How the renderer builds an axis domain").
;;;   Values per kind -- line/scatter: x = the cars, y = the cdrs; bar: y = the
;;;   cdrs plus 0 (x is categorical); histogram: x = all values of all series
;;;   (exact domain, see below), y = the bin counts plus 0. For :log, 0 is not
;;;   added; bars and histogram bars then start at d0.
;;; Labels: an axis FORMAT (function of one value -> string, or a FORMAT
;;;   control string applied to the value; a function result that is not a
;;;   string -> CANVAS-ERROR) wins everywhere a value of that axis is printed
;;;   (tick labels and tooltips). Otherwise tick labels: automatic linear ticks
;;;   FORMAT-TICK value step; explicit TICKS FORMAT-NUMBER; :log FORMAT-LOG-TICK;
;;;   :time FORMAT-TIME-TICK value unit (explicit ticks on a :time axis:
;;;   FORMAT-TIME). Tooltip values: FORMAT-NUMBER, :time FORMAT-TIME.
;;;
;;; X-AXIS <g> (no attributes):
;;;   <line x1=X0 y1=YB x2=X1 y2=YB stroke="currentColor"></line>
;;;   per tick at x = P: <line x1=P y1=YB x2=P y2=YB+6 stroke="currentColor"></line>
;;;                      <text x=P y=YB+20 text-anchor="middle">LABEL</text>
;;;   label (when the axis has one): <text x=round((X0+X1)/2) y=H-12 text-anchor="middle">…</text>
;;;   0.4.0 (#2), tilted labels: on a chart with bands (bar, stacked bar, box,
;;;   heat map) where some category is wider than its band (7 pixels a character,
;;;   more than BW - 4), every label is
;;;     <text transform="translate(P,YB+14) rotate(-45)" text-anchor="end">LABEL</text>
;;;   A tilted character takes 5 pixels down and 5 to the left. The bottom margin
;;;   is 23 + 5 (longest label), 45 + 5 (…) with an x-axis label, never less than
;;;   the usual 40 / 56. A label has at most max(4, floor(2 H / 25)) characters
;;;   (two fifths of the height) and at most max(4, floor(P / 5)) (the room to its
;;;   left); a longer one is cut, ends in "…" and has <title>CATEGORY</title>.
;;;   With bands under 17 pixels only every k-th band has a label, k =
;;;   ceiling(17 ncat / (X1 - X0)), from the first; each band keeps its tick.
;;; Y-AXIS <g>:
;;;   <line x1=X0 y1=YB x2=X0 y2=YT stroke="currentColor"></line>
;;;   per tick at y = P: <line x1=X0-6 y1=P x2=X0 y2=P stroke="currentColor"></line>
;;;                      <text x=X0-9 y=P+4 text-anchor="end">LABEL</text>
;;;   label: <text transform="translate(16,CY) rotate(-90)" text-anchor="middle">…</text>,
;;;          CY = round((YB+YT)/2)
;;; Ticks are emitted in ascending value order.
;;;
;;; SERIES <g data-series="N"> (N per palette.lisp), then color="C" when the
;;; series has a COLOR. Marks inside, in point order; each mark has exactly one
;;; child, <title>TIP</title>. TIP = the series' label for that point when the
;;; series has LABELS, else the default below.
;;; 0.2.0: each series is drawn by its effective mark
;;; (CANVAS:SERIES-EFFECTIVE-MARK: its :mark, else the chart kind). On :line
;;; and :scatter charts any of :line :scatter :step :area mixes freely.
;;; MARKERS = CANVAS:SERIES-MARKERS-P (:auto -> on up to
;;; CANVAS:*AUTO-MARKERS-LIMIT* points), forced on below 2 points (no line).
;;;   line:    <polyline points="x,y x,y …" fill="none" stroke="currentColor"
;;;            stroke-width="2"></polyline> (only with 2 or more points), then
;;;            with MARKERS per point <circle cx cy r="3" fill="currentColor">.
;;;            Without MARKERS the polyline is the only mark and carries
;;;            <title>NAME</title>; with them it has no title. Default TIP "X, Y".
;;;   step:    as line, the polyline going step-after: x,y of each point, then
;;;            the next point's x at this y, …, ending at the last point.
;;;   area:    <polygon points="X0,B x,y … Xn,B" fill="currentColor"
;;;            fill-opacity="0.25" stroke="none"></polygon> (B = round(pos(base)),
;;;            base as for bars; 2 or more points; no title), then as line.
;;;   scatter: per point <circle cx cy r="4" fill="currentColor">. TIP "X, Y".
;;;            MARKERS does not apply: the circles are the mark.
;;;   bar:     categories = the distinct point strings (STRING=) in first-seen
;;;            order over all series. Band c: width BW = (X1 - X0) / ncat,
;;;            start X0 + c BW; the group of bars is inset BW/10 on each side,
;;;            each series s (chart order) gets an equal share
;;;            w = (8 BW / 10) / nseries: left = X0 + c BW + BW/10 + s w,
;;;            right = left + w (both rounded separately; width = right - left).
;;;            Value y: top = round(pos(max(v, base))), bottom =
;;;            round(pos(min(v, base))), base = 0 clamped into the domain (d0
;;;            for :log); height = bottom - top.
;;;            <rect x y width height fill="currentColor">. A series without
;;;            a category draws nothing there; a repeated category draws each.
;;;            TIP "CATEGORY, Y". The x axis is categorical: one tick per band
;;;            at round(X0 + c BW + BW/2), label = the category string as is
;;;            (the x-axis FORMAT and TICKS are ignored).
;;;   histogram: domain [lo, hi] = the axis MIN / MAX, else the min / max of
;;;            all values (exact, not niced); lo = hi -> [lo - 1/2, lo + 1/2];
;;;            no values -> [0, 1]. B = CHART-BINS equal-width bins, edge
;;;            k = lo + k (hi - lo) / B (exact). A value v in [lo, hi] goes to
;;;            bin min(B - 1, floor((v - lo) B / (hi - lo))); values outside
;;;            are not counted. Counts per series. Bin k, series s of n: from
;;;            edge k + s (width / n) to edge k + (s + 1)(width / n), through
;;;            the x scale, rounded; every bin is drawn, also with count 0.
;;;            <rect x y width height fill="currentColor">.
;;;            TIP "A to B: COUNT" (A, B the bin's edges). Series LABELS are
;;;            ignored for histograms. X ticks: as for a linear axis, from
;;;            NICE-TICKS on [lo, hi], those within [lo, hi]; explicit TICKS win.
;;;            0.2.0: only series with mark NIL are binned (lo/hi, counts and
;;;            the share n count those). Series with a :line :scatter :step
;;;            :area mark are overlays of (x . y) points on the same x scale
;;;            and y axis (their y values join the y domain); points with x
;;;            outside [lo, hi] are dropped. No binned series: [lo, hi] from
;;;            the overlays' x values.
;;;
;;; LEGEND, shown when CHART-LEGEND is T, or :AUTO with more than one series:
;;;   <g> with, per series, starting at cx = X0, a SWATCH by effective mark;
;;;   every swatch element starts with data-series="N" [color="C"] (TAG):
;;;     bar, histogram: <rect TAG x=cx y="6" width="10" height="10" fill="currentColor"></rect>
;;;     scatter: <circle TAG cx=cx+5 cy="11" r="4" fill="currentColor"></circle>
;;;     line, step: <line TAG x1=cx y1="11" x2=cx+10 y2="11" stroke="currentColor" stroke-width="2"></line>
;;;         then with MARKERS <circle TAG cx=cx+5 cy="11" r="3" fill="currentColor"></circle>
;;;     area: <rect TAG x=cx y="6" width="10" height="10" fill="currentColor" fill-opacity="0.25"></rect>
;;;         <line TAG x1=cx y1="6" x2=cx+10 y2="6" stroke="currentColor" stroke-width="2"></line>
;;;     then <text x=cx+14 y="16">NAME</text>
;;;   next cx = cx + 14 + 7 (length NAME) + 16.
;;;
;;; ---------------------------------------------------------------- safety
;;; Never emitted: <script>, <style>, <foreignObject>, <a>, <image>, <use>,
;;; any href / xlink:href, any style attribute, on* / hx-* attributes, any URL
;;; (no xmlns either: inline SVG in HTML needs none). CANVAS:CSP-VIOLATIONS of
;;; every output is NIL, and CANVAS:FREEZE keeps the chart (FREEZE lowercases
;;; attribute names, which the HTML parser undoes for inline SVG;
;;; egao1980/canvas-protocol#3).
;;;
;;; ---------------------------------------------------------------- registration
;;; Loading this system makes *SVG-BACKEND* CANVAS:*CHART-BACKEND* unless
;;; another backend is already there, so (canvas:render chart) and
;;; CANVAS:CHART-NODE draw SVG with no further setup.

;;; ---------------------------------------------------------------- 0.3.0
;;; The kinds of canvas-protocol 0.16.0 (#9). Categories as for :bar.
;;;   stacked-bar: a <rect> of the inner 8/10 of the band from the FROM to the TO of
;;;     CANVAS:CHART-STACKS. TIP "CATEGORY, VALUE" (the value, not the sum).
;;;   box: per point a <g> with the <title>, whisker, cap, whisker, cap, box and median from
;;;     CANVAS:BOX-SUMMARY, then a <circle r="3"> an outlier with its own TIP "CATEGORY, Y".
;;;     Boxes share a band as bars do, each 8/10 of its share.
;;;     TIP "CATEGORY: median M, box Q1 to Q3, whiskers LOW to HIGH".
;;;   heatmap: a <rect fill="#RRGGBB"> a cell, the one colour literal of this backend: it is
;;;     data (CANVAS:CHART-COLOR-SCALE). TIP "X, Y: VALUE", VALUE by the colour axis' FORMAT.
;;;     The first y category is at the top; the left margin grows to 17 + 7 a character of the
;;;     longest (+ 16 with a label). LEGEND (:auto = shown): label, low end, ten swatches, high end.

;;; ---------------------------------------------------------------- 0.6.0
;;; These rules are added to the ones above; a chart whose labels fit and that
;;; asks for nothing new has the bytes it had.
;;; EDGES (#13). A text is about 13/2 pixels a character wide.
;;;   A level x label that an edge of the picture would cut is drawn against
;;;   that edge: x=2 with text-anchor "start", or x=W-2 with "end".
;;;   Values at the ticks of the y axis that are wider than their room (from
;;;   the edge, or from 20 with a y-axis label, to X0-9) move X0 to
;;;   9 + 7 (longest) + 2, or + 20 with a label; W/2 at most.
;;; HORIZONTAL BARS (canvas-protocol#80): the x axis has the values, the y axis
;;;   the categories in bands from YT down, a series below the one before.
;;;   X0 = 17 + 7 (longest name), + 16 with a y-axis label; 56 or 72 at least.
;;;   A name of more than (2/5 W) / 7 characters is cut with an ellipsis, all
;;;   of it in a <title> of its <text>.
;;; VALUE LABELS: a <g> after the series, a <text> a CANVAS:CHART-BAR-LABELS
;;;   entry, 4 from the end of its bar. The value axis leaves room for them in
;;;   the plot. None is drawn when they would lie on each other: rows less than
;;;   12 high, columns narrower than the longest, or more than half of the plot
;;;   taken.
;;; VALUE LINES: a <g> before the axes, a <line> with stroke-opacity 0.15 at
;;;   each tick of the value axis.

(defclass svg-backend (canvas:chart-backend) ()
  (:documentation "Pure-Lisp inline SVG chart backend."))

(defun make-svg-backend ()
  (make-instance 'svg-backend))

(defvar *svg-backend* (make-svg-backend)
  "The shared SVG backend instance (stateless).")

(unless canvas:*chart-backend*
  (setf canvas:*chart-backend* *svg-backend*))

;;; ---------------------------------------------------------------- ids, colours

(defun %ascii-letter-p (c) (or (char<= #\a c #\z) (char<= #\A c #\Z)))
(defun %ascii-digit-p (c) (char<= #\0 c #\9))
(defun %hex-digit-p (c) (or (%ascii-digit-p c) (char<= #\a c #\f) (char<= #\A c #\F)))

(defun %id-p (id)
  "ID matches [A-Za-z][A-Za-z0-9_-]*."
  (and (stringp id)
       (plusp (length id))
       (%ascii-letter-p (char id 0))
       (every (lambda (c) (or (%ascii-letter-p c) (%ascii-digit-p c) (find c "_-"))) id)))

(defparameter +colour-forms+
  (list (lambda (c)                     ; #rgb or #rrggbb
          (and (member (length c) '(4 7))
               (char= (char c 0) #\#)
               (every #'%hex-digit-p (subseq c 1))))
        (lambda (c)                     ; a CSS colour name
          (and (<= 1 (length c) 20)
               (every (lambda (ch) (char<= #\a ch #\z)) c))))
  "The accepted shapes of a series COLOR, one predicate each.")

(defun %colour-p (c)
  (and (stringp c) (find-if (lambda (p) (funcall p c)) +colour-forms+) t))

(defun %kind-name (kind)
  (string-downcase (symbol-name kind)))

(defun %slug (title)
  "Runs of characters other than ASCII [a-z0-9] -> one \"-\", trimmed, cut to
32 characters, trimmed again."
  (let ((s (with-output-to-string (out)
             (let ((gap nil) (any nil))
               (loop for ch across (string-downcase title)
                     do (if (or (char<= #\a ch #\z) (%ascii-digit-p ch))
                            (progn (when (and gap any) (write-char #\- out))
                                   (write-char ch out)
                                   (setf gap nil any t))
                            (setf gap t)))))))
    (string-trim "-" (subseq s 0 (min 32 (length s))))))

(defun chart-id (chart)
  (let* ((title (canvas:chart-title chart))
         (slug (if (stringp title) (%slug title) "")))
    (concatenate 'string "chart-"
                 (if (plusp (length slug)) slug (%kind-name (canvas:chart-kind chart))))))

;;; ---------------------------------------------------------------- axes

(defstruct (%ax (:constructor %make-ax (scale d0 d1 px0 px1 &optional ticks tip)))
  "One axis: SCALE (:linear :log :time, or :band for bar x), domain [D0, D1],
pixel ends PX0 (at D0) and PX1 (at D1), TICKS as (pixel . label) pairs in
ascending value order, TIP the value printer for tooltips."
  scale d0 d1 px0 px1 ticks tip)

(defun %round (r)
  (values (floor (+ r 1/2))))

(defun %lg (x)
  (or (%power-of-ten x) (/ (log (float x 1d0)) (log 10d0))))

(defun %pos (ax v)
  "The rounded pixel of the value V on AX (clamped into the domain)."
  (let* ((d0 (%ax-d0 ax))
         (d1 (%ax-d1 ax))
         (v (max d0 (min d1 (%rat v))))
         (u (if (eq (%ax-scale ax) :log)
                (/ (- (%lg v) (%lg d0)) (- (%lg d1) (%lg d0)))
                (/ (- v d0) (- d1 d0))))
         (p (+ (%ax-px0 ax) (* u (- (%ax-px1 ax) (%ax-px0 ax))))))
    (%round (rational p))))

(defun %axis-printer (axis default)
  "The printer of AXIS values: its FORMAT when given, else DEFAULT."
  (let ((f (canvas:axis-format axis)))
    (typecase f
      (null default)
      (string (lambda (v) (format nil f v)))
      (t (lambda (v)
           (let ((r (funcall f v)))
             (if (stringp r)
                 r
                 (error 'canvas:canvas-error
                        :message (format nil "axis format returned ~S, not a string" r)))))))))

(defun %make-axis (axis scale values px0 px1 &key exact)
  "Domain, ticks and printers of AXIS for VALUES, drawn from PX0 to PX1. Tick
labels are made here, so a bad axis FORMAT signals before any mark is built."
  (multiple-value-bind (d0 d1 auto labeller)
      (%axis-domain scale values (canvas:axis-min axis) (canvas:axis-max axis) :exact exact)
    (let* ((explicit (canvas:axis-ticks axis))
           (inside (lambda (v) (<= d0 v d1)))
           (ticks (remove-if-not inside
                                 (if explicit
                                     (sort (remove-duplicates (mapcar #'%rat explicit) :test #'=)
                                           #'<)
                                     auto)))
           (ticks (if (and (eq scale :log) (null explicit) (null ticks))
                      (list d0 d1)
                      ticks))
           (default-tip (if (eq scale :time) #'format-time #'format-number))
           (label (%axis-printer axis (if explicit default-tip labeller)))
           (ax (%make-ax scale d0 d1 px0 px1 nil (%axis-printer axis default-tip))))
      (setf (%ax-ticks ax)
            (mapcar (lambda (v) (cons (%pos ax v) (funcall label v))) ticks))
      ax)))

(defun %tilt-limit (categories band h)
  "NIL when every category fits level in its BAND, else the most characters a
tilted label may have in a chart H high (see the header, X-AXIS)."
  (when (loop for category in categories
                thereis (> (* 7 (length category)) (- band 4)))
    (max 4 (floor (* 2 h) 25))))

(defun %tilted-label (p yb text limit)
  "TEXT under a band's tick at P, rising to the right, cut to LIMIT characters
and to the room left of P."
  (let* ((limit (min limit (max 4 (floor p 5))))
         (cut (> (length text) limit)))
    (canvas:el :text (list :transform (format nil "translate(~D,~D) rotate(-45)" p (+ yb 14))
                           :text-anchor "end")
               (if cut (concatenate 'string (subseq text 0 (1- limit)) "…") text)
               (when cut (canvas:el :title nil text)))))

(defun %text-width (text)
  "About how wide TEXT is: 13/2 pixels a character, what digits need. Where room is made for a
text it is 7 pixels a character."
  (* 13/2 (length text)))

(defun %level-label (p yb text w)
  "TEXT centred under the tick at P or, where an edge of the picture would cut it, against that
edge. One that is wider than the picture stays centred."
  (let* ((width (%text-width text))
         (half (/ width 2)))
    (multiple-value-bind (x anchor)
        (cond ((> width (- w 4)) (values p "middle"))
              ((> (+ p half) w) (values (- w 2) "end"))
              ((minusp (- p half)) (values 2 "start"))
              (t (values p "middle")))
      (canvas:el :text (list :x x :y (+ yb 20) :text-anchor anchor) text))))

(defun %cut (text limit)
  "TEXT, or its start and an ellipsis when it has more than LIMIT characters."
  (if (> (length text) limit)
      (concatenate 'string (subseq text 0 (max 0 (1- limit))) "…")
      text))

(defun %x-axis-group (ax x0 x1 yb label w h &optional tilt)
  "The x axis from X0 to X1 along YB, in a chart of W by H."
  (let* ((ticks (%ax-ticks ax))
         ;; tilted lines of text need 17 pixels of band each
         (every (if tilt (max 1 (ceiling (* 17 (length ticks)) (- x1 x0))) 1)))
    (canvas:el :g nil
               (canvas:el :line (list :x1 x0 :y1 yb :x2 x1 :y2 yb :stroke "currentColor"))
               (loop for (p . text) in ticks
                     for i from 0
                     collect (canvas:el :line (list :x1 p :y1 yb :x2 p :y2 (+ yb 6)
                                                    :stroke "currentColor"))
                     when (zerop (mod i every))
                       collect (if tilt
                                   (%tilted-label p yb text tilt)
                                   (%level-label p yb text w)))
               (when label
                 (canvas:el :text (list :x (%round (/ (+ x0 x1) 2)) :y (- h 12)
                                        :text-anchor "middle")
                            label)))))

(defun %y-axis-group (ax x0 yb yt label limit)
  "The y axis at X0 from YB to YT. A tick's text longer than LIMIT is cut, with all of it as the
tooltip."
  (canvas:el :g nil
             (canvas:el :line (list :x1 x0 :y1 yb :x2 x0 :y2 yt :stroke "currentColor"))
             (loop for (p . text) in (%ax-ticks ax)
                   for cut = (if limit (%cut text limit) text)
                   collect (canvas:el :line (list :x1 (- x0 6) :y1 p :x2 x0 :y2 p
                                                  :stroke "currentColor"))
                   collect (canvas:el :text (list :x (- x0 9) :y (+ p 4) :text-anchor "end")
                                      cut
                                      (unless (eq cut text) (canvas:el :title nil text))))
             (when label
               (canvas:el :text (list :transform (format nil "translate(16,~D) rotate(-90)"
                                                         (%round (/ (+ yb yt) 2)))
                                      :text-anchor "middle")
                          label))))

;;; ---------------------------------------------------------------- marks

(defun %points (series)
  (coerce (canvas:series-points series) 'list))

(defun %tip (series i default)
  "The tooltip of point I: the series' label when it has LABELS, else DEFAULT
\(a function of no arguments)."
  (let ((labels (canvas:series-labels series)))
    (if labels (elt labels i) (funcall default))))

(defun %titled (tag attrs tip)
  (canvas:el tag attrs (canvas:el :title nil tip)))

(defun %xy-tip (ax ay x y)
  (lambda ()
    (concatenate 'string (funcall (%ax-tip ax) (%rat x)) ", " (funcall (%ax-tip ay) (%rat y)))))

(defun %indexed-points (series keep)
  "(i x . y) for each point of SERIES whose x satisfies KEEP (NIL = all)."
  (loop for (x . y) in (%points series)
        for i from 0
        when (or (null keep) (funcall keep x))
          collect (list* i x y)))

(defun %pixel-string (pixels)
  (format nil "~{~D,~D~^ ~}" (loop for (x . y) in pixels collect x collect y)))

(defun %step-pixels (pixels)
  "Step-after: each pixel, then the next one's x at this y."
  (loop for (p next) on pixels
        collect p
        when next collect (cons (car next) (cdr p))))

(defun %markers-p (series indexed)
  (or (canvas:series-markers-p series) (null (cdr indexed))))

(defun %line-marks (series mark ax ay &optional keep)
  "MARK one of :line :step :area (see the SERIES rules)."
  (let* ((indexed (%indexed-points series keep))
         (pixels (loop for (nil x . y) in indexed collect (cons (%pos ax x) (%pos ay y))))
         (markers (%markers-p series indexed))
         (path (if (eq mark :step) (%step-pixels pixels) pixels))
         (line-attrs (list :points (%pixel-string path)
                           :fill "none" :stroke "currentColor" :stroke-width 2)))
    (append
     (when (and (eq mark :area) (cdr pixels))
       (let ((b (%pos ay (%base ay))))
         (list (canvas:el :polygon
                          (list :points (%pixel-string
                                         (append (list (cons (car (first pixels)) b))
                                                 pixels
                                                 (list (cons (car (car (last pixels))) b))))
                                :fill "currentColor" :fill-opacity "0.25" :stroke "none")))))
     (when (cdr pixels)
       (list (if markers
                 (canvas:el :polyline line-attrs)
                 (%titled :polyline line-attrs (canvas:series-name series)))))
     (when markers
       (loop for (i x . y) in indexed
             for (px . py) in pixels
             collect (%titled :circle (list :cx px :cy py :r 3 :fill "currentColor")
                              (%tip series i (%xy-tip ax ay x y))))))))

(defun %scatter-marks (series ax ay &optional keep)
  (loop for (i x . y) in (%indexed-points series keep)
        collect (%titled :circle (list :cx (%pos ax x) :cy (%pos ay y) :r 4 :fill "currentColor")
                         (%tip series i (%xy-tip ax ay x y)))))

(defun %xy-marks (series mark ax ay &optional keep)
  (ecase mark
    (:scatter (%scatter-marks series ax ay keep))
    ((:line :step :area) (%line-marks series mark ax ay keep))))

(defun %base (ay)
  "The value bars grow from: 0 clamped into the domain (d0 for :log)."
  (if (eq (%ax-scale ay) :log)
      (%ax-d0 ay)
      (max (%ax-d0 ay) (min (%ax-d1 ay) 0))))

(defun %bar-rect (left right v ay tip &optional (base (%base ay)))
  (let ((top (%pos ay (max v base)))
        (bottom (%pos ay (min v base))))
    (%titled :rect (list :x left :y top :width (- right left) :height (- bottom top)
                         :fill "currentColor")
             tip)))

(defun %horizontal-p (chart)
  (eq :horizontal (canvas:chart-orientation chart)))

(defun %bar-along (chart from to v axis tip &optional (base (%base axis)))
  "The bar of a category of CHART between the pixels FROM and TO, from BASE to V on the value AXIS."
  (if (%horizontal-p chart)
      (let ((left (%pos axis (min v base))))
        (%titled :rect (list :x left :y from :width (- (%pos axis (max v base)) left)
                             :height (- to from) :fill "currentColor")
                 tip))
      (%bar-rect from to v axis tip base)))

(defun %category-tip (category value ay)
  (lambda ()
    (concatenate 'string category ", " (funcall (%ax-tip ay) (%rat value)))))

(defun %bar-marks (chart series si cats start band axis)
  (let ((share (/ (* 8/10 band) (length (canvas:chart-series chart)))))
    (loop for (cat . v) in (%points series)
          for i from 0
          for c = (position cat cats :test #'string=)
          collect (let ((from (+ start (* c band) (/ band 10) (* si share))))
                    (%bar-along chart (%round from) (%round (+ from share)) (%rat v) axis
                                (%tip series i (%category-tip cat v axis)))))))

(defun %stack-marks (chart series stack cats start band axis)
  "The bars of SERIES, whose entry in CANVAS:CHART-STACKS is STACK."
  (loop for (cat low high) in stack
        for (nil . v) in (%points series)
        for i from 0
        for from = (+ start (* (position cat cats :test #'string=) band) (/ band 10))
        collect (%bar-along chart (%round from) (%round (+ from (* 8/10 band))) high axis
                            (%tip series i (%category-tip cat v axis)) low)))

(defun %bars-side-by-side (chart)
  "The number of bars that CHART has beside each other in a category."
  (if (eq :bar (canvas:chart-kind chart)) (length (canvas:chart-series chart)) 1))

(defun %bar-categories (chart)
  (multiple-value-bind (x y) (canvas:chart-categories chart) (or x y)))

(defun %value-label-rooms (chart entries x0 x1 yb yt)
  "-> (values entries low high): what of ENTRIES (CANVAS:CHART-BAR-LABELS) is drawn, all or, where
they would lie on each other, none; and the room they need in the plot box beyond the low and
the high end of the value axis."
  (if (null entries)
      (values '() 0 0)
      (let* ((horizontal (%horizontal-p chart))
             (across (if horizontal (- yb yt) (- x1 x0)))
             (along (if horizontal (- x1 x0) (- yb yt)))
             (band (/ across (length (%bar-categories chart))))
             (n (%bars-side-by-side chart))
             (pitch (if (= 1 n) band (/ (* 8/10 band) n)))
             (negative (remove-if-not #'minusp entries :key #'third))
             (positive (remove-if #'minusp entries :key #'third)))
        (flet ((longest (entries)
                 (reduce #'max entries :key (lambda (entry) (length (fourth entry))) :initial-value 0)))
          (let ((high (if horizontal
                          ;; the margin of 16 at the right is for the labels too
                          (max 0 (- (* 7 (longest positive)) 10))
                          16))
                (low (cond ((null negative) 0)
                           (horizontal (+ 6 (* 7 (longest negative))))
                           (t 16))))
            (if (and (<= (if horizontal 12 (+ 2 (* 13/2 (longest entries)))) pitch)
                     (<= (+ low high) (/ along 2)))
                (values entries low high)
                (values '() 0 0)))))))

(defun %value-labels (chart entries axis start band)
  "The texts of ENTRIES at the ends of the bars, whose categories begin at START, BAND apart."
  (let ((cats (%bar-categories chart))
        (share (/ (* 8/10 band) (%bars-side-by-side chart))))
    (canvas:el :g nil
               (loop for (index cat value text) in entries
                     for middle = (%round (+ start (* band (+ 1/10 (position cat cats :test #'string=)))
                                             (* share (+ (or index 0) 1/2))))
                     for end = (%pos axis value)
                     for low = (minusp value)
                     collect (canvas:el :text
                                        (if (%horizontal-p chart)
                                            (list :x (if low (- end 4) (+ end 4)) :y (+ middle 4)
                                                  :text-anchor (if low "end" "start"))
                                            (list :x middle :y (if low (+ end 13) (- end 4))
                                                  :text-anchor "middle"))
                                        text)))))

(defun %value-lines (chart ax ay x0 x1 yb yt)
  "A faint line through the plot at each tick of the value axis."
  (canvas:el :g nil
             (loop for (p) in (%ax-ticks (if (%horizontal-p chart) ax ay))
                   collect (canvas:el :line
                                      (append (if (%horizontal-p chart)
                                                  (list :x1 p :y1 yt :x2 p :y2 yb)
                                                  (list :x1 x0 :y1 p :x2 x1 :y2 p))
                                              (list :stroke "currentColor" :stroke-opacity "0.15"))))))

(defun %box-tip (category summary ay)
  (destructuring-bind (&key low q1 median q3 high &allow-other-keys) summary
    (let ((printer (%ax-tip ay)))
      (lambda ()
        (format nil "~A: median ~A, box ~A to ~A, whiskers ~A to ~A" category
                (funcall printer median) (funcall printer q1) (funcall printer q3)
                (funcall printer low) (funcall printer high))))))

(defun %box-mark (summary left right ay tip)
  "One box from LEFT to RIGHT: a <g> with the tooltip, so that every line of it answers."
  (destructuring-bind (&key low q1 median q3 high &allow-other-keys) summary
    (let ((middle (%round (/ (+ left right) 2)))
          (cap (%round (/ (- right left) 4))))
      (flet ((y (value) (%pos ay value))
             (line (x1 y1 x2 y2 width)
               (canvas:el :line (list :x1 x1 :y1 y1 :x2 x2 :y2 y2
                                      :stroke "currentColor" :stroke-width width))))
        (canvas:el :g nil
                   (canvas:el :title nil tip)
                   (line middle (y low) middle (y q1) 1)
                   (line (+ left cap) (y low) (- right cap) (y low) 1)
                   (line middle (y q3) middle (y high) 1)
                   (line (+ left cap) (y high) (- right cap) (y high) 1)
                   (canvas:el :rect (list :x left :y (y q3) :width (- right left)
                                          :height (- (y q1) (y q3))
                                          :fill "currentColor" :fill-opacity "0.25"
                                          :stroke "currentColor"))
                   (line left (y median) right (y median) 2))))))

(defun %box-marks (series si nseries cats x0 bw ay)
  (let ((share (/ (* 8/10 bw) nseries)))
    (loop for (cat . samples) in (%points series)
          for i from 0
          for start = (+ x0 (* (position cat cats :test #'string=) bw) (/ bw 10) (* si share))
          for left = (%round (+ start (/ share 10)))
          for right = (%round (+ start (* 9/10 share)))
          for summary = (canvas:box-summary samples)
          collect (%box-mark summary left right ay (%tip series i (%box-tip cat summary ay)))
          append (loop for value in (getf summary :outliers)
                       collect (%titled :circle (list :cx (%round (/ (+ left right) 2))
                                                      :cy (%pos ay value) :r 3
                                                      :fill "currentColor")
                                        (funcall (%category-tip cat value ay)))))))

(defun %cell-printer (chart)
  "The printer of a heat map's values."
  (%axis-printer (canvas:chart-color-axis chart) #'format-number))

(defun %cell-marks (chart series x-cats y-cats x0 bw yt bh)
  (let ((color (canvas:chart-color-scale chart))
        (printer (%cell-printer chart)))
    (loop for ((x . y) . v) in (%points series)
          for i from 0
          for left = (+ x0 (* (position x x-cats :test #'string=) bw))
          for top = (+ yt (* (position y y-cats :test #'string=) bh))
          for tip = (concatenate 'string x ", " y ": " (funcall printer (%rat v)))
          collect (%titled :rect (list :x (%round left) :y (%round top)
                                       :width (- (%round (+ left bw)) (%round left))
                                       :height (- (%round (+ top bh)) (%round top))
                                       :fill (funcall color v))
                           (%tip series i (constantly tip))))))

(defun %bin-counts (values lo hi bins)
  "A list of BINS counts of VALUES over [LO, HI]; values outside are not counted."
  (let ((counts (make-array bins :initial-element 0)))
    (dolist (v values (coerce counts 'list))
      (let ((v (%rat v)))
        (when (<= lo v hi)
          (incf (aref counts (min (1- bins) (floor (* (- v lo) bins) (- hi lo))))))))))

(defun %histogram-marks (counts si nseries bins ax ay)
  (let* ((lo (%ax-d0 ax))
         (width (/ (- (%ax-d1 ax) lo) bins))
         (share (/ width nseries)))
    (loop for count in counts
          for k from 0
          collect (let* ((a (+ lo (* k width)))
                         (b (+ a width))
                         (left (+ a (* si share))))
                    (%bar-rect (%pos ax left) (%pos ax (+ left share)) count ay
                               (concatenate 'string (funcall (%ax-tip ax) a) " to "
                                            (funcall (%ax-tip ax) b) ": "
                                            (format nil "~D" count)))))))

(defun %series-group (series index marks)
  (canvas:el :g (list :data-series (1+ (mod index (length canvas:*chart-palette*)))
                      :color (canvas:series-color series))
             marks))

(defun %swatch (series mark index cx)
  "The legend swatch elements of SERIES; each carries data-series (and color)."
  (let ((tag (list :data-series (1+ (mod index (length canvas:*chart-palette*)))
                   :color (canvas:series-color series))))
    (flet ((el (name attrs) (canvas:el name (append tag attrs))))
      (ecase mark
        ((:bar :stacked-bar :histogram)
         (list (el :rect (list :x cx :y 6 :width 10 :height 10 :fill "currentColor"))))
        (:box
         (list (el :rect (list :x cx :y 6 :width 10 :height 10 :fill "currentColor"
                               :fill-opacity "0.25" :stroke "currentColor"))))
        (:scatter
         (list (el :circle (list :cx (+ cx 5) :cy 11 :r 4 :fill "currentColor"))))
        ((:line :step)
         (list* (el :line (list :x1 cx :y1 11 :x2 (+ cx 10) :y2 11
                                :stroke "currentColor" :stroke-width 2))
                (when (or (canvas:series-markers-p series) (null (cdr (%points series))))
                  (list (el :circle (list :cx (+ cx 5) :cy 11 :r 3 :fill "currentColor"))))))
        (:area
         (list (el :rect (list :x cx :y 6 :width 10 :height 10
                               :fill "currentColor" :fill-opacity "0.25"))
               (el :line (list :x1 cx :y1 6 :x2 (+ cx 10) :y2 6
                               :stroke "currentColor" :stroke-width 2))))))))

(defun %legend (kind all-series x0)
  (let ((cx x0))
    (canvas:el :g nil
               (loop for s in all-series
                     for i from 0
                     for name = (canvas:series-name s)
                     append (%swatch s (canvas:series-effective-mark s kind) i cx)
                     collect (canvas:el :text (list :x (+ cx 14) :y 16) name)
                     do (incf cx (+ 14 (* 7 (length name)) 16))))))

(defun %color-legend (chart x0)
  "The scale of a heat map's colours: its label, the low end, ten colours, the high end."
  (multiple-value-bind (color low high) (canvas:chart-color-scale chart)
    (let ((label (canvas:axis-label (canvas:chart-color-axis chart)))
          (printer (%cell-printer chart))
          (cx x0))
      (flet ((text (string)
               (prog1 (canvas:el :text (list :x cx :y 16) string)
                 (incf cx (+ (* 7 (length string)) 6)))))
        (canvas:el :g nil
                   (when label (text label))
                   (text (funcall printer low))
                   (loop for step below 10
                         for value = (+ low (* (/ step 9) (- high low)))
                         collect (canvas:el :rect (list :x cx :y 6 :width 10 :height 10
                                                        :fill (funcall color value)))
                         do (incf cx 10))
                   (progn (incf cx 6)
                     (text (funcall printer high))))))))

;;; ---------------------------------------------------------------- tree

(defparameter +kind-texts+
  '((:line "Line chart")
    (:bar "Bar chart")
    (:scatter "Scatter chart")
    (:histogram "Histogram")
    (:stacked-bar "Stacked bar chart")
    (:box "Box plot")
    (:heatmap "Heat map"))
  "kind -> (default title).")

(defun %noun (mark count)
  "What COUNT points of a series with MARK are called."
  (destructuring-bind (one many)
      (ecase mark
        ((:line :scatter :step :area) '("point" "points"))
        ((:bar :stacked-bar) '("bar" "bars"))
        (:histogram '("value" "values"))
        (:box '("box" "boxes"))
        (:heatmap '("cell" "cells")))
    (if (= count 1) one many)))

(defun %description (chart label)
  (or (canvas:chart-description chart)
      (let ((series (canvas:chart-series chart))
            (kind (canvas:chart-kind chart)))
        (format nil "~A of ~D series: ~{~A~^, ~}." label (length series)
                (loop for s in series
                      for n = (length (canvas:series-points s))
                      collect (format nil "~A (~D ~A)" (canvas:series-name s) n
                                      (%noun (canvas:series-effective-mark s kind) n)))))))

(defun %legend-p (chart)
  (let ((legend (canvas:chart-legend chart)))
    (or (eq legend t)
        (and (eq legend :auto)
             (or (eq :heatmap (canvas:chart-kind chart)) (cdr (canvas:chart-series chart)))
             t))))

(defun %series-values (series key)
  (loop for s in series nconc (mapcar key (%points s))))

(defun %band-axis (categories p0 p1)
  "-> (values axis band): a categorical axis from P0 to P1 and the length of a category's band."
  (let ((band (/ (- p1 p0) (max 1 (length categories)))))
    (values (%make-ax :band 0 1 p0 p1
                      (loop for category in categories
                            for c from 0
                            collect (cons (%round (+ p0 (* c band) (/ band 2))) category)))
            band)))

(defun %bar-axes (chart values x0 x1 yb yt)
  "-> (values x-axis y-axis value-axis start band) of the bars CHART for VALUES, the first category
of horizontal bars at the top."
  (let* ((axis (canvas:chart-value-axis chart))
         (scale (canvas:axis-scale axis))
         (values (if (eq scale :log) values (append values (list 0))))
         (cats (%bar-categories chart)))
    (if (%horizontal-p chart)
        (let ((ax (%make-axis axis scale values x0 x1)))
          (multiple-value-bind (ay band) (%band-axis cats yt yb)
            (values ax ay ax yt band)))
        (let ((ay (%make-axis axis scale values yb yt)))
          (multiple-value-bind (ax band) (%band-axis cats x0 x1)
            (values ax ay ay x0 band))))))

(defun %plot (chart x0 x1 yb yt)
  "-> (values x-axis y-axis series-groups) for CHART in the plot box."
  (let* ((kind (canvas:chart-kind chart))
         (series (canvas:chart-series chart))
         (xa (canvas:chart-x-axis chart))
         (ya (canvas:chart-y-axis chart))
         (y-scale (canvas:axis-scale ya))
         (zero (if (eq y-scale :log) '() (list 0))))
    (ecase kind
      ((:line :scatter)
       (let ((ax (%make-axis xa (canvas:axis-scale xa) (%series-values series #'car) x0 x1))
             (ay (%make-axis ya y-scale (%series-values series #'cdr) yb yt)))
         (values ax ay
                 (loop for s in series for i from 0
                       collect (%series-group s i (%xy-marks s (canvas:series-effective-mark s kind)
                                                             ax ay))))))
      (:bar
       (multiple-value-bind (ax ay axis start band)
           (%bar-axes chart (%series-values series #'cdr) x0 x1 yb yt)
         (values ax ay
                 (loop with cats = (%bar-categories chart)
                       for s in series for i from 0
                       collect (%series-group s i (%bar-marks chart s i cats start band axis))))))
      (:stacked-bar
       (let ((stacks (canvas:chart-stacks chart)))
         (multiple-value-bind (ax ay axis start band)
             (%bar-axes chart (loop for stack in stacks append (mapcar #'third stack)) x0 x1 yb yt)
           (values ax ay
                   (loop with cats = (%bar-categories chart)
                         for s in series for stack in stacks for i from 0
                         collect (%series-group s i (%stack-marks chart s stack cats start band axis)))))))
      (:box
       (let ((cats (canvas:chart-categories chart))
             (ay (%make-axis ya y-scale
                             (loop for s in series
                                   append (loop for (nil . samples) in (%points s)
                                                append (coerce samples 'list)))
                             yb yt))
             (n (length series)))
         (multiple-value-bind (ax bw) (%band-axis cats x0 x1)
           (values ax ay
                   (loop for s in series for i from 0
                         collect (%series-group s i (%box-marks s i n cats x0 bw ay)))))))
      (:heatmap
       (multiple-value-bind (x-cats y-cats) (canvas:chart-categories chart)
         (multiple-value-bind (ax bw) (%band-axis x-cats x0 x1)
           (multiple-value-bind (ay bh) (%band-axis y-cats yt yb)
             (values ax ay
                     (loop for s in series for i from 0
                           collect (%series-group
                                    s i (%cell-marks chart s x-cats y-cats x0 bw yt bh))))))))
      (:histogram
       (let* ((bins (canvas:chart-bins chart))
              (binned (remove-if #'canvas:series-mark series))
              (overlays (remove-if-not #'canvas:series-mark series))
              (ax (%make-axis xa :linear (if binned
                                             (%series-values binned #'identity)
                                             (%series-values overlays #'car))
                              x0 x1 :exact t))
              (counts (loop for s in binned
                            collect (%bin-counts (%points s) (%ax-d0 ax) (%ax-d1 ax) bins)))
              (inside (lambda (x) (<= (%ax-d0 ax) (%rat x) (%ax-d1 ax))))
              (ys (append (reduce #'append counts)
                          (loop for s in overlays
                                nconc (loop for (x . y) in (%points s)
                                            when (funcall inside x) collect y))))
              (ay (%make-axis ya y-scale
                              (append (if (eq y-scale :log) (remove-if-not #'plusp ys) ys)
                                      zero)
                              yb yt))
              (n (length binned)))
         (values ax ay
                 (loop for s in series for i from 0
                       collect (%series-group
                                s i
                                (let ((si (position s binned)))
                                  (if si
                                      (%histogram-marks (nth si counts) si n bins ax ay)
                                      (%xy-marks s (canvas:series-mark s) ax ay inside)))))))))))

(defun %name-limit (chart)
  "The most characters a name at the left of horizontal bars has: two fifths of the width. NIL for
another chart."
  (when (%horizontal-p chart)
    (max 1 (floor (* 2/5 (canvas:chart-width chart)) 7))))

(defun %left-margin (chart)
  "The room left of the plot: more when the categories at the left are long."
  (let* ((label (canvas:axis-label (canvas:chart-y-axis chart)))
         (margin (if label 72 56))
         (limit (%name-limit chart)))
    (if (or limit (eq :heatmap (canvas:chart-kind chart)))
        (loop for category in (nth-value 1 (canvas:chart-categories chart))
              for n = (length category)
              do (setf margin (max margin (+ 17 (if label 16 0) (* 7 (if limit (min limit n) n)))))
              finally (return margin))
        margin)))

(defun %tick-margin (chart ay x0)
  "X0, or more when the values at the ticks of AY need it: half the width at most."
  (if (eq :band (%ax-scale ay))
      x0
      (let ((n (reduce #'max (%ax-ticks ay) :key (lambda (tick) (length (cdr tick)))
                                            :initial-value 0))
            (label (if (canvas:axis-label (canvas:chart-y-axis chart)) 20 0)))
        (if (<= (* 13/2 n) (- x0 9 label))
            x0
            (max x0 (min (floor (canvas:chart-width chart) 2)
                         (+ 9 (max 2 label) (* 7 n))))))))

(defun %bottom-margin (categories tilt label)
  "The room below the plot: more for tilted category labels, 5 pixels each character."
  (if tilt
      (max (if label 56 40)
           (+ (if label 45 23)
              (* 5 (min tilt (reduce #'max categories :key #'length :initial-value 0)))))
      (if label 56 40)))

(defun %figure (chart id)
  (let* ((kind (canvas:chart-kind chart))
         (texts (rest (assoc kind +kind-texts+)))
         (title (or (canvas:chart-title chart) (first texts)))
         (w (canvas:chart-width chart))
         (h (canvas:chart-height chart))
         (horizontal (%horizontal-p chart))
         (x-label (canvas:axis-label (canvas:chart-x-axis chart)))
         (y-label (canvas:axis-label (canvas:chart-y-axis chart)))
         (legendp (%legend-p chart))
         (yt (if legendp 40 16))
         (bar-labels (when (canvas:chart-value-labels chart) (canvas:chart-bar-labels chart)))
         (bands (when (member kind '(:bar :stacked-bar :box :heatmap))
                  (values (canvas:chart-categories chart)))))
    (labels ((draw (x0)
               (let* ((x1 (max (- w 16) (1+ x0)))
                      (tilt (%tilt-limit bands (/ (- x1 x0) (max 1 (length bands))) h))
                      (yb (max (- h (%bottom-margin bands tilt x-label)) (1+ yt))))
                 (multiple-value-bind (entries low high)
                     (%value-label-rooms chart bar-labels x0 x1 yb yt)
                   (multiple-value-bind (ax ay groups)
                       (if horizontal
                           (%plot chart (+ x0 low) (- x1 high) yb yt)
                           (%plot chart x0 x1 (- yb low) (+ yt high)))
                     (let ((needed (%tick-margin chart ay x0)))
                       (if (< x0 needed)
                           (draw needed)
                           (parts x0 x1 yb tilt entries ax ay groups)))))))
             (parts (x0 x1 yb tilt entries ax ay groups)
               (list (when (canvas:chart-value-lines chart)
                       (%value-lines chart ax ay x0 x1 yb yt))
                     (%x-axis-group ax x0 x1 yb x-label w h tilt)
                     (%y-axis-group ay x0 yb yt y-label (%name-limit chart))
                     groups
                     (when entries
                       (let ((n (length (%bar-categories chart))))
                         (if horizontal
                             (%value-labels chart entries ax yt (/ (- yb yt) n))
                             (%value-labels chart entries ay x0 (/ (- x1 x0) n)))))
                     (when legendp (if (eq kind :heatmap)
                                       (%color-legend chart x0)
                                       (%legend kind (canvas:chart-series chart) x0))))))
      (canvas:el :figure (list :data-chart (%kind-name kind))
                 (stack-html:make-html-element
                  "svg"
                  :attributes (list (cons "id" id)
                                    (cons "viewBox" (format nil "0 0 ~D ~D" w h))
                                    (cons "role" "img")
                                    (cons "aria-labelledby"
                                          (concatenate 'string id "-title " id "-desc"))
                                    (cons "fill" "currentColor")
                                    (cons "font-family" "sans-serif")
                                    (cons "font-size" "12"))
                  :children (canvas:render
                             (list* (canvas:el :title (list :id (concatenate 'string id "-title"))
                                               title)
                                    (canvas:el :desc (list :id (concatenate 'string id "-desc"))
                                               (%description chart (first texts)))
                                    (draw (%left-margin chart)))))
                 (when (canvas:chart-title chart)
                   (canvas:el :figcaption nil (canvas:chart-title chart)))))))

;;; ---------------------------------------------------------------- entry

(defmethod canvas:chart-backend-capabilities ((backend svg-backend))
  '(:horizontal-bars :value-labels :value-lines))

(defmethod canvas:render-chart ((backend svg-backend) chart &key id)
  (canvas:validate-chart chart)
  (let ((id (or id (chart-id chart))))
    (unless (%id-p id)
      (error 'canvas:canvas-error :message (format nil "invalid chart id ~S" id)))
    (dolist (s (canvas:chart-series chart))
      (let ((c (canvas:series-color s)))
        (when (and c (not (%colour-p c)))
          (error 'canvas:invalid-chart
                 :field :series
                 :reason (format nil "series ~S: colour ~S is not #rgb, #rrggbb or a lowercase name"
                                 (canvas:series-name s) c)))))
    (%figure chart id)))
