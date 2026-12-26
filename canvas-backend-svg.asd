(defsystem "canvas-backend-svg"
  :version "0.3.0"
  :description "Pure-Lisp SVG chart backend for canvas-protocol (H4h-1)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "canvas-protocol" "0.16.0")
               (:version "html-protocol" "0.1.1")
               (:version "datetime-protocol" "0.1.3"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "conditions")
               (:file "format")
               (:file "ticks")
               (:file "palette")
               (:file "render"))
  :in-order-to ((test-op (test-op "canvas-backend-svg/tests"))))

(defsystem "canvas-backend-svg/tests"
  :depends-on ("canvas-backend-svg" (:version "rove" "0.15.1") (:version "rove-fixtures" "0.1.2"))
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "golden-test")
               (:file "ticks-test")
               (:file "scale-test")
               (:file "safety-test")
               (:file "theme-test")
               (:file "degenerate-test")
               (:file "registration-test")
               (:file "marks-test")
               (:file "kinds-test"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "tests failed for ~A" (component-name c)))))
