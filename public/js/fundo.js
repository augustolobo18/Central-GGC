/* Fundo de água das telas azuis (o azul com as manchas de cor que se mexem). Cores em css/tema.css. Carregar no <head>:
     <script src="js/fundo.js?v=3"></script>
   Não precisa de HTML na página: o fundo entra sozinho como primeiro elemento do <body>, preso na
   tela (não rola junto com a página) e atrás de todo o conteúdo. Com "reduzir movimento" ligado no
   aparelho, as manchas ficam paradas.
   Tudo se mexe só com transform, que o navegador move sem repintar a tela: as duas ondas de cor são
   camadas 60% maiores que a tela que deslizam (o mesmo desenho de antes, quando o fundo animava
   background-position e repintava a tela inteira a cada quadro), e a borda suave da mancha 1 é um
   degradê, não filter: blur. */
(function () {
  const CSS = `
    .ggc-fundo{position:fixed;inset:0;overflow:hidden;z-index:-1;pointer-events:none;background:var(--agua-base)}
    .ggc-fundo .agua{position:absolute;inset:0;background-color:var(--agua-base)}
    .ggc-fundo .agua::before,.ggc-fundo .agua::after{content:"";position:absolute;left:0;top:0;width:160%;height:160%}
    .ggc-fundo .agua::before{background:radial-gradient(circle at 80% 85%,var(--agua-2) 0,transparent 50%);animation:ggc-onda2 18s ease-in-out infinite}
    .ggc-fundo .agua::after{background:radial-gradient(circle at 20% 20%,var(--agua-1) 0,transparent 45%);animation:ggc-onda1 18s ease-in-out infinite}
    .ggc-fundo .mancha{position:absolute;border-radius:50%}
    .ggc-fundo .m1{width:520px;height:520px;left:8%;top:6%;background:radial-gradient(closest-side,var(--mancha-1) 93%,transparent);opacity:var(--mancha-o1);animation:ggc-deriva1 16s ease-in-out infinite}
    .ggc-fundo .m2{width:380px;height:380px;right:14%;top:18%;background:var(--mancha-2);opacity:var(--mancha-o2);animation:ggc-deriva2 19s ease-in-out infinite}
    .ggc-fundo .m3{width:460px;height:460px;left:34%;bottom:-12%;background:var(--mancha-3);opacity:var(--mancha-o3);animation:ggc-deriva3 22s ease-in-out infinite}
    .ggc-fundo .m4{width:300px;height:300px;right:4%;bottom:4%;background:var(--mancha-4);opacity:var(--mancha-o4);animation:ggc-deriva1 16s ease-in-out infinite}
    @keyframes ggc-deriva1{0%,100%{transform:translate(0,0) scale(1)}50%{transform:translate(80px,-60px) scale(1.15)}}
    @keyframes ggc-deriva2{0%,100%{transform:translate(0,0) scale(1)}50%{transform:translate(-90px,70px) scale(.9)}}
    @keyframes ggc-deriva3{0%,100%{transform:translate(0,0)}50%{transform:translate(50px,90px)}}
    /* background-position X% numa imagem 160% da tela = deslocar a camada -0,6 tela * X%
       (37,5% e 18,75% do tamanho da própria camada) */
    @keyframes ggc-onda1{0%,100%{transform:translate(0,0)}50%{transform:translate(-37.5%,-18.75%)}}
    @keyframes ggc-onda2{0%,100%{transform:translate(-37.5%,-37.5%)}50%{transform:translate(0,-18.75%)}}
    @media (prefers-reduced-motion: reduce){.ggc-fundo .agua::before,.ggc-fundo .agua::after,.ggc-fundo .mancha{animation:none}}`;

  const s = document.createElement('style');
  s.id = 'ggc-fundo-css';
  s.textContent = CSS;
  document.head.appendChild(s);

  const fundo = document.createElement('div');
  fundo.className = 'ggc-fundo';
  fundo.setAttribute('aria-hidden', 'true');
  fundo.innerHTML = '<div class="agua"></div><div class="mancha m1"></div><div class="mancha m2"></div><div class="mancha m3"></div><div class="mancha m4"></div>';

  // entra assim que o <body> existir (antes da primeira pintura do conteúdo)
  function por() {
    if (!document.body) return false;
    document.body.prepend(fundo);
    return true;
  }
  if (!por()) {
    const obs = new MutationObserver(() => { if (por()) obs.disconnect(); });
    obs.observe(document.documentElement, { childList: true });
  }
})();
