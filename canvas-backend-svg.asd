(defsystem "canvas-backend-svg"
  :version "0.7.0"
  :description "Pure-Lisp SVG chart backend for canvas-protocol (H4h-1)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "canvas-protocol" "0.21.0")
               (:version "html-protocol" "0.1.1")
               (:version "xml-protocol" "0.9.0")
               (:version "xml-backend-native" "0.9.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "conditions")
               (:file "format")
               (:file "ticks")
               (:file "palette")
               (:file "render")
               (:file "document")
               (:file "drawing"))
  :in-order-to ((test-op (test-op "canvas-backend-svg/tests"))))

(defsystem "canvas-backend-svg/tests"
  :depends-on ("canvas-backend-svg" (:version "rove" "0.15.1") (:version "rove-fixtures" "0.1.2"))
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "golden-test")
               (:file "scale-test")
               (:file "safety-test")
               (:file "theme-test")
               (:file "degenerate-test")
               (:file "registration-test")
               (:file "marks-test")
               (:file "kinds-test")
               (:file "document-test")
               (:file "edge-test")
               (:file "horizontal-test")
               (:file "drawing-test"))
  :perform (test-op (o c)
                    (unless (symbol-call :rove :run c)
                      (error "tests failed for ~A" (component-name c)))))

;; The drawings in a headless Chrome or Edge; not part of the test operation of the main system.
(defsystem "canvas-backend-svg/browser-tests"
  :depends-on ("canvas-backend-svg"
               (:version "browser-protocol" "0.4.4") "browser-protocol/launch"
               (:version "image-protocol" "0.4.0") (:version "image-backend-lisp" "0.1.0")
               (:version "rove" "0.15.1"))
  :pathname "tests/browser"
  :components ((:file "drawing-pixels-test"))
  :perform (test-op (o c)
                    (unless (symbol-call :rove :run c)
                      (error "tests failed for ~A" (component-name c)))))
