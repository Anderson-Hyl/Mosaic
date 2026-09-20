import { defaultKeymap, history, historyKeymap } from "@codemirror/commands"
import { markdown } from "@codemirror/lang-markdown"
import { HighlightStyle, syntaxHighlighting } from "@codemirror/language"
import { Compartment, EditorState, Transaction } from "@codemirror/state"
import { EditorView, keymap } from "@codemirror/view"
import { tags } from "@lezer/highlight"

const contextChars = 32

const themeConf = new Compartment()
const highlightConf = new Compartment()

const defaultTokens = {
  paper: "#fffefa",
  ink: "#1c1c1e",
  dim: "#8e8e93",
  caret: "#1c1c1e",
  dark: false,
}

function applyDocumentChrome(tokens) {
  const root = document.documentElement
  root.style.setProperty("--paper", tokens.paper)
  root.style.setProperty("--ink", tokens.ink)
  root.style.setProperty("--dim", tokens.dim)
  root.dataset.theme = tokens.dark ? "dark" : "light"
  document.body.style.background = tokens.paper
  document.body.style.color = tokens.ink
}

function paperHighlight(tokens) {
  return HighlightStyle.define([
    { tag: tags.heading, fontWeight: "600" },
    { tag: tags.emphasis, fontStyle: "italic" },
    { tag: tags.strong, fontWeight: "600" },
    { tag: tags.processingInstruction, color: tokens.dim },
    { tag: tags.monospace, fontFamily: "ui-monospace, Menlo, monospace", fontSize: "0.92em" },
  ])
}

function paperTheme(tokens) {
  return EditorView.theme(
    {
      "&": {
        backgroundColor: tokens.paper,
        color: tokens.ink,
        height: "100%",
        fontSize: "17px",
      },
      "&.cm-focused": { outline: "none" },
      ".cm-scroller": {
        overflow: "auto",
        fontFamily: 'ui-serif, "New York", "Songti SC", "Noto Serif SC", serif',
        lineHeight: "1.7",
      },
      ".cm-content": {
        padding: "8px 0 64px",
        caretColor: tokens.caret || tokens.ink,
      },
      ".cm-line": { padding: "0" },
    },
    { dark: !!tokens.dark }
  )
}

function post(payload) {
  const handler = window.webkit?.messageHandlers?.paper
  if (handler) handler.postMessage(payload)
}

function blockRange(view, pos) {
  const doc = view.state.doc
  const line = doc.lineAt(pos)
  let from = line.from
  let to = line.to
  while (from > 0) {
    const prev = doc.lineAt(from - 1)
    if (!prev.text.trim()) break
    from = prev.from
  }
  while (to < doc.length) {
    const next = doc.lineAt(Math.min(doc.length, to + 1))
    if (next.from === from || !next.text.trim()) break
    to = next.to
    if (next.to === doc.length) break
  }
  return { from, to }
}

let applyingHostDocument = false
let hostComposing = false
let lastPostedComposing = null
let attachedNeedle = ""
let docTimer = 0
let layoutFrame = 0
let documentRevision = 0

function isComposing(view) {
  return hostComposing || view.composing
}

function setHostComposing(next) {
  hostComposing = next
}

function reportDoc(view) {
  if (isComposing(view)) return
  post({
    type: "doc",
    body: view.state.doc.toString(),
    revision: documentRevision,
    composing: false,
  })
}

function scheduleDoc(view) {
  if (isComposing(view) || applyingHostDocument) return
  if (docTimer) clearTimeout(docTimer)
  docTimer = setTimeout(() => {
    docTimer = 0
    reportDoc(view)
  }, 200)
}

function isBlank(view, range) {
  return !view.state.doc.sliceString(range.from, range.to).trim()
}

function attachedPos(view) {
  if (attachedNeedle) {
    const idx = view.state.doc.toString().indexOf(attachedNeedle)
    if (idx >= 0) return idx
  }
  const caret = view.state.selection.main.head
  const range = blockRange(view, caret)
  if (!isBlank(view, range)) return range.from
  if (range.from > 0) return blockRange(view, range.from - 1).from
  return caret
}

function isPosOnScreen(view, pos) {
  if (!view.visibleRanges.some((range) => pos >= range.from && pos <= range.to)) {
    return false
  }
  const rect = view.coordsAtPos(pos)
  if (!rect) return false
  const height = view.scrollDOM.clientHeight
  return rect.bottom > 0 && rect.top < height
}

function reportLayout(view) {
  if (isComposing(view)) return
  const sel = view.state.selection.main
  const doc = view.state.doc
  const pos = attachedPos(view)
  const rect = isPosOnScreen(view, pos) ? view.coordsAtPos(pos) : null
  let caretParagraph = null
  if (rect) {
    caretParagraph = {
      minY: rect.top,
      maxY: rect.bottom,
      index: doc.lineAt(pos).number - 1,
    }
  }
  post({
    type: "layout",
    selection: {
      from: sel.from,
      to: sel.to,
      exact: doc.sliceString(sel.from, sel.to),
      prefix: doc.sliceString(Math.max(0, sel.from - contextChars), sel.from),
      suffix: doc.sliceString(sel.to, Math.min(doc.length, sel.to + contextChars)),
      empty: sel.empty,
    },
    caretParagraph,
    revision: documentRevision,
  })
}

function scheduleLayout(view) {
  if (isComposing(view) || applyingHostDocument) return
  if (layoutFrame) return
  layoutFrame = requestAnimationFrame(() => {
    layoutFrame = 0
    reportLayout(view)
  })
}

function endComposition(view) {
  setHostComposing(false)
  if (docTimer) {
    clearTimeout(docTimer)
    docTimer = 0
  }
  requestAnimationFrame(() => {
    requestAnimationFrame(() => {
      if (isComposing(view)) return
      if (lastPostedComposing !== false) {
        lastPostedComposing = false
        post({ type: "composition", composing: false })
      }
      reportDoc(view)
      scheduleLayout(view)
    })
  })
}

applyDocumentChrome(defaultTokens)

const view = new EditorView({
  parent: document.getElementById("paper"),
  state: EditorState.create({
    doc: "",
    extensions: [
      history(),
      keymap.of([...defaultKeymap, ...historyKeymap]),
      markdown(),
      highlightConf.of(syntaxHighlighting(paperHighlight(defaultTokens))),
      EditorView.lineWrapping,
      EditorView.contentAttributes.of({
        lang: "zh-Hans",
        spellcheck: "false",
        autocapitalize: "off",
        autocorrect: "off",
      }),
      themeConf.of(paperTheme(defaultTokens)),
      EditorView.domEventHandlers({
        compositionstart() {
          setHostComposing(true)
          return false
        },
        compositionend() {
          endComposition(view)
          return false
        },
        beforeinput(event) {
          if (event.isComposing || event.inputType === "insertCompositionText") {
            setHostComposing(true)
          }
          return false
        },
        input(event) {
          if (!event.isComposing && hostComposing) endComposition(view)
          return false
        },
      }),
      EditorView.updateListener.of((update) => {
        if (update.docChanged && !applyingHostDocument) documentRevision += 1
        if (applyingHostDocument || isComposing(update.view)) return
        if (update.docChanged) scheduleDoc(update.view)
        if (
          update.docChanged ||
          update.selectionSet ||
          update.geometryChanged ||
          update.viewportChanged
        ) {
          scheduleLayout(update.view)
        }
      }),
    ],
  }),
})

view.scrollDOM.addEventListener("scroll", () => scheduleLayout(view), { passive: true })

window.writeField = {
  setTheme(tokens) {
    const next = { ...defaultTokens, ...(tokens || {}) }
    applyDocumentChrome(next)
    view.dispatch({
      effects: [
        themeConf.reconfigure(paperTheme(next)),
        highlightConf.reconfigure(syntaxHighlighting(paperHighlight(next))),
      ],
    })
  },
  setDocument(body, needle, revision) {
    attachedNeedle = needle || ""
    applyingHostDocument = true
    documentRevision = Number.isInteger(revision) ? revision : documentRevision + 1
    view.dispatch({
      changes: { from: 0, to: view.state.doc.length, insert: body ?? "" },
      annotations: Transaction.addToHistory.of(false),
    })
    if (needle) {
      const idx = view.state.doc.toString().indexOf(needle)
      if (idx >= 0) {
        view.dispatch({
          selection: { anchor: idx },
          effects: EditorView.scrollIntoView(idx, { y: "center" }),
        })
      }
    }
    applyingHostDocument = false
    view.focus()
    scheduleLayout(view)
  },
}

post({ type: "ready" })
