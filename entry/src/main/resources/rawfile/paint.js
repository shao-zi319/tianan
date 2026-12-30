function paint(text,dark,size=15,tone='',medium=false){
  const root=document.getElementById('content')
  document.body.classList.toggle('dark',dark)
  root.style.fontSize=size+'px'
  root.style.color=tone
  root.style.fontWeight=medium?'500':'400'
  root.textContent=text
  renderReviewMath(root)
  return root.offsetHeight
}
