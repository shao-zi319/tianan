// Intentionally use syntax that an older Android System WebView can still parse.
(function(){
  var root=document.getElementById('app')
  var modules=typeof Drawing==='object'&&typeof Shore==='object'&&typeof admin==='function'&&
    typeof paperUpload==='function'&&typeof InkEditor==='function'&&typeof answerPanel==='function'&&
    typeof renderReviewMath==='function'&&typeof Native!=='undefined'
  if(modules&&(root.getAttribute('data-page')||document.body.classList.contains('busy')))return
  root.innerHTML='<section class="card"><h2>首页加载失败</h2>'+
    '<p>请重试。如果仍然无法打开，请更新 Android 系统 WebView 并重新启动题岸。</p>'+
    '<button type="button" class="wide primary" id="retryStartup">重试</button></section>'
  document.getElementById('retryStartup').onclick=function(){location.reload()}
})()
