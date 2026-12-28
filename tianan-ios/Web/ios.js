'use strict'
;(() => {
  if (window.Native) return
  const send = message => window.webkit.messageHandlers.tianan.postMessage(message)
  const local = (op, key, value = '') =>
    window.prompt('tianan.local', JSON.stringify([op, String(key), String(value)]))
  window.Native = Object.freeze({
    save: (key, value) => local('save', key, value) === '1',
    read: key => local('read', key) || '',
    hash: text => local('hash', text),
    hashImage: data => local('hashImage', data),
    saveStudy: (key, value) => local('saveStudy', key, value) === '1',
    loadStudy: key => local('loadStudy', key) || '',
    deleteImage: digest => local('deleteImage', digest),
    systemDark: () => matchMedia('(prefers-color-scheme: dark)').matches,
    setAppearance: dark => send({op:'appearance', dark}),
    exportPaper: markdown => send({op:'exportPaper',markdown}),
    cancelAI: id => send({op:'cancel', id}),
    request: (id, path, key, body, ai) => send({op:'request', id, path, key:key || '', body:body || '{}', ai})
  })
})()
