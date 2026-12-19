(function(){
  var mb=document.getElementById('menuBtn'), dr=document.getElementById('drawer'),
      ov=document.getElementById('ov'), cb=document.getElementById('closeBtn');
  if(!mb||!dr) return;
  function open(){ dr.classList.add('open'); if(ov) ov.classList.add('on'); mb.setAttribute('aria-expanded','true'); }
  function close(){ dr.classList.remove('open'); if(ov) ov.classList.remove('on'); mb.setAttribute('aria-expanded','false'); }
  mb.addEventListener('click', function(e){ e.stopPropagation(); dr.classList.contains('open')?close():open(); });
  if(ov) ov.addEventListener('click', close);
  if(cb) cb.addEventListener('click', close);
  document.addEventListener('keydown', function(e){ if(e.key==='Escape') close(); });
})();
