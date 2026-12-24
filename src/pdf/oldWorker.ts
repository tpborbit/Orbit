// pdf.js's worker for browsers without Promise.withResolvers: the gap is filled first
import '../lib/polyfills'
import 'pdfjs-dist/legacy/build/pdf.worker.min.mjs'
