/* A página não sai do lugar quando a pessoa toca em algo. Carregar no <head>; não precisa de HTML nem de chamada.

   Um toque que muda o conteúdo (trocar o ano, um filtro, buscar) pode mexer na tela de dois jeitos:
   - o que está acima do item tocado muda de altura e empurra o item;
   - a página fica mais curta que a rolagem e o navegador puxa a tela para cima.
   Aqui o item tocado fica na mesma altura da tela, também quando a resposta do banco chega depois do toque:
   a rolagem compensa a diferença e, se faltar página, entra um espaço vazio no fim, que some conforme a
   pessoa rola para cima. Vale até ela rolar ou tocar em outra coisa.

   Isto é a rede de proteção. Bloco que troca de conteúdo no meio da página deve, antes, guardar o próprio
   espaço no CSS (ex.: a tela da urna e o registrar do Cervejômetro).

   GGC.parado.soltar() -> antes de rolar a página de propósito logo depois de um toque. */
(function () {
  const VAZIO_MAX = 0.4;   // sem o item tocado na tela, o espaço vazio ocupa no máximo 40% dela

  let toque = null;        // { y: rolagem no toque, candidatos: [{ el, topo }] }, do item tocado para fora
  let pagina = null, sobra = null, altura = 0;

  const visivel = (el) => el.isConnected && el.getClientRects().length > 0;

  function marcar(e) {
    const candidatos = [];
    for (let el = e.target; el instanceof Element && el !== document.body; el = el.parentElement) {
      // preso na tela (modal, aviso, barra fixa): não serve de referência para a rolagem
      if (/fixed|sticky/.test(getComputedStyle(el).position)) { candidatos.length = 0; break; }
      const topo = el.getBoundingClientRect().top;
      // quem está em volta só serve de referência se o começo dele aparece na tela
      if (el === e.target || topo >= 0) candidatos.push({ el, topo });
    }
    toque = { y: window.scrollY, candidatos };
  }
  const soltar = () => { toque = null; };

  function definirSobra(px) {
    px = Math.max(0, Math.ceil(px));
    if (px === altura) return;
    altura = px;
    sobra.style.height = `${px}px`;
  }
  // até onde dá para rolar sem contar o espaço vazio
  const fimReal = () => sobra.getBoundingClientRect().top + window.scrollY - window.innerHeight;

  function segurar() {
    const fim = fimReal();
    if (!toque) { definirSobra(Math.min(altura, window.scrollY - fim)); return; }
    // o item tocado pode ter sido remontado ou escondido: vale o primeiro em volta que continua na tela
    const ref = toque.candidatos.find((c) => visivel(c.el));
    let y;
    if (ref) y = window.scrollY + ref.el.getBoundingClientRect().top - ref.topo;
    else if (toque.y > fim) y = Math.min(toque.y, Math.max(0, fim) + window.innerHeight * VAZIO_MAX);
    else { definirSobra(window.scrollY - fim); return; }
    y = Math.max(0, y);
    definirSobra(y > 0 ? y - fim : 0);
    if (Math.abs(y - window.scrollY) >= 1) window.scrollTo({ top: y, behavior: 'instant' });
  }

  function iniciar() {
    pagina = document.querySelector('.pagina, .fundo');
    if (!pagina) return;
    sobra = document.createElement('div');
    sobra.setAttribute('aria-hidden', 'true');
    pagina.after(sobra);

    // na captura: marca a posição antes de a página reagir ao toque
    ['click', 'input', 'change'].forEach((ev) => document.addEventListener(ev, marcar, true));
    ['pointerdown', 'wheel', 'touchmove', 'keydown'].forEach((ev) => document.addEventListener(ev, soltar, { capture: true, passive: true }));
    // só diminui o espaço vazio, para ele nunca sumir debaixo da pessoa
    window.addEventListener('scroll', () => { if (altura) definirSobra(Math.min(altura, window.scrollY - fimReal())); }, { passive: true });
    // roda depois do layout e antes de pintar: a compensação não pisca
    new ResizeObserver(segurar).observe(pagina);
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', iniciar);
  else iniciar();

  window.GGC = Object.assign(window.GGC || {}, { parado: { soltar } });
})();
