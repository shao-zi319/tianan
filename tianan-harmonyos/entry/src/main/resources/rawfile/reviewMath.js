// Shared by ArkWeb and Android. Only lex Markdown; never insert source HTML.
const renderReviewMath = (() => {
  // Consume TeX before Markdown can interpret its backslashes, stars or subscripts.
  function formula(src) {
    const env = /^\\begin\{(equation\*?|align\*?|gather\*?|alignat\*?|CD)\}/.exec(src)
    const left = env ? env[0] : /^(?:\$\$?|\\[([])/.exec(src)?.[0]
    if (!left) return
    const right = env ? '\\end{' + env[1] + '}' : left === '\\(' ? '\\)' : left === '\\[' ? '\\]' : left
    let end = left.length
    while (end < src.length && !src.startsWith(right, end)) {
      if (left === '$' && src[end] === '\n') return
      end += src[end] === '\\' ? 2 : 1
    }
    if (end >= src.length || end === left.length) return
    // "价格 $5 和 $10，$x$" has two prices followed by one formula.
    if (left === '$' && /^\$\d/.test(src) &&
        (/\d/.test(src[end + 1]) || /[，。；、：]/.test(src[end - 1]))) return
    const raw = src.slice(0, end + right.length)
    return {type:'formula', raw, text:env ? raw : src.slice(left.length, end),
      display:left !== '$' && left !== '\\('}
  }

  const parser = window.marked && new marked.Marked({gfm:true, breaks:true, extensions:[
    {name:'formula', level:'inline', start:src => src.search(/\$|\\(?:[([]|begin\{)/), tokenizer:formula},
    {name:'displayFormula', level:'block',
      start:src => src.search(/\n(?:\$\$|\\\[|\\begin\{)/),
      tokenizer(src) {
        if (!/^(?:\$\$|\\\[|\\begin\{)/.test(src)) return
        const token = formula(src)
        if (token && /^[ \t]*(?:\n|$)/.test(src.slice(token.raw.length))) return token
      }},
    {name:'emphasisColor', level:'inline', start:src => src.search(/==|<(?:span|font|mark|u|sub|sup)\b/i),
      tokenizer(src) {
        const highlight = /^==([^\n]+?)==/.exec(src)
        const simple = /^<(mark|u|sup|sub)>(.+?)<\/\1>/i.exec(src)
        const span = /^<span\s+style\s*=\s*["']\s*color\s*:\s*([#\w]+)\s*;?\s*["']\s*>(.+?)<\/span>/i.exec(src)
        const font = /^<font\s+color\s*=\s*["']?([#\w]+)["']?\s*>(.+?)<\/font>/i.exec(src)
        const match = highlight || simple || span || font
        if (!match) return
        const color = span || font ? match[1] : ''
        if (color && !/^(?:#[a-f\d]{3}(?:[a-f\d]{3})?|[a-z]{1,24})$/i.test(color)) return
        return {type:'emphasisColor', raw:match[0], color,
          tag:highlight ? 'mark' : simple ? simple[1].toLowerCase() : 'span',
          tokens:this.lexer.inlineTokens(highlight ? highlight[1] : match[2])}
      }}
  ]})

  function child(parent, tag, className) {
    const node = document.createElement(tag)
    if (className) node.className = className
    parent.append(node)
    return node
  }

  function tableRow(group, cells, tag) {
    const row = child(group, 'tr')
    for (const cell of cells) {
      const node = child(row, tag)
      if (cell.align) node.style.textAlign = cell.align
      draw(node, cell.tokens)
    }
  }

  function draw(parent, tokens) {
    for (const t of tokens) {
      switch (t.type) {
        case 'space': break
        case 'br': case 'hr': child(parent, t.type); break
        case 'heading': draw(child(parent, 'h' + t.depth), t.tokens); break
        case 'paragraph': draw(child(parent, 'p'), t.tokens); break
        case 'strong': case 'em': case 'del': case 'blockquote':
          draw(child(parent, t.type), t.tokens)
          break
        case 'emphasisColor': {
          const node = child(parent, t.tag)
          if (t.color) node.style.color = t.color
          draw(node, t.tokens)
          break
        }
        case 'formula': {
          const node = child(parent, 'span')
          try {
            katex.render(t.text, node, {displayMode:t.display, trust:false, throwOnError:true,
              maxExpand:500, maxSize:20, strict:'ignore'})
          } catch (_) { node.textContent = t.raw }
          break
        }
        case 'table': {
          const table = child(child(parent, 'div', 'md-table'), 'table')
          tableRow(child(table, 'thead'), t.header, 'th')
          const body = child(table, 'tbody')
          for (const cells of t.rows) tableRow(body, cells, 'td')
          break
        }
        case 'list': {
          const list = child(parent, t.ordered ? 'ol' : 'ul')
          if (t.ordered) list.start = t.start
          for (const item of t.items) draw(child(list, 'li'), item.tokens)
          break
        }
        case 'code': case 'codespan':
          child(t.type === 'code' ? child(parent, 'pre') : parent, 'code').textContent = t.text
          break
        case 'checkbox': parent.append(t.checked ? '☑ ' : '☐ '); break
        case 'link': case 'text':
          if (t.tokens) draw(parent, t.tokens)
          else parent.append(t.text)
          break
        case 'image': parent.append(t.text); break
        default: parent.append(t.text ?? t.raw)
      }
    }
  }

  return function render(root) {
    const source = root.textContent
    root.classList.remove('md-ready')
    try {
      const fragment = document.createDocumentFragment()
      draw(fragment, parser.lexer(source))
      root.replaceChildren(fragment)
      root.classList.add('md-ready')
    } catch (_) { root.textContent = source }
  }
})()
