/// Layout rules shared by the PDF print view and its offscreen canvas.
/// These rules are composed before validation and only for a PDF target.
enum PDFCanvasStylesheet {
    static let css = """
    html { scrollbar-width: none !important; }
    /* A diagram that fits on one page must occupy one line box. WebKit
       may split a regular block even when break-inside is set to avoid. */
    .md-derived-block {
      display: inline-block;
      width: 100%;
      vertical-align: top;
      break-inside: avoid;
      page-break-inside: avoid;
    }
    .md-derived-block > svg { display: block; }
    .md-d2-print-viewport { max-width: 100%; }
    .md-d2-print-viewport > svg {
      display: block;
      width: 100%;
      height: auto;
    }
    """
}
