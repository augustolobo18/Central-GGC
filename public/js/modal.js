/* Modal único das telas de admin, em cima do <dialog> do navegador. Carregar no <head>.

   HTML:  <dialog class="fundo-modal" id="modal-x" aria-labelledby="..."> <div class="modal">…</div> </dialog>
          (role="alertdialog" no <dialog> para confirmações; o visual fica no css/admin.css)

   GGC.modal.abrir('modal-x', { foco: $('campo'), aoFechar: () => {...} })
   GGC.modal.fechar('modal-x')                 -> fecha e devolve o foco a quem abriu
   GGC.modal.fechar('modal-x', { foco: el })   -> fecha e põe o foco em el (quem abriu pode ter sumido)

   Fecham também: botão com data-fechar, clique no fundo (fora do card) e Esc. Seja qual for o
   jeito, aoFechar roda uma vez, logo depois do foco voltar. Com o modal aberto o resto da página
   fica inerte (o Tab não sai do modal). A página de trás não rola quando o foco volta, e o card fica
   onde abriu: se o conteúdo muda de altura (um erro, uma ajuda), ele só cresce ou encolhe embaixo. */
(function () {
  const pegar = (alvo) => (typeof alvo === 'string' ? document.getElementById(alvo) : alvo);

  function preparar(el) {
    if (el.dataset.ggcModal) return;
    el.dataset.ggcModal = '1';
    // Esc: o navegador avisa com "cancel"; fecha pelo mesmo caminho dos botões
    el.addEventListener('cancel', (e) => { e.preventDefault(); fechar(el); });
    // se mesmo assim o navegador fechar sozinho (o Chrome ignora o preventDefault num Esc repetido), arruma igual.
    // O "close" chega depois; se o modal já foi reaberto nesse meio-tempo, não é com ele.
    el.addEventListener('close', () => { if (!el.open) fechar(el); });
    el.addEventListener('click', (e) => {
      if (e.target === el || e.target.closest('[data-fechar]')) fechar(el);
    });
  }

  // prende o começo do card onde ele abriu, no centro; girou ou mudou o tamanho da tela, centraliza de novo
  function prenderTopo(el) {
    const card = el.querySelector('.modal');
    if (!card) return;
    card.style.cssText = '';
    const topo = card.offsetTop;   // não conta a animação de entrada
    const folga = parseFloat(getComputedStyle(el).paddingTop);
    card.style.cssText = `align-self:flex-start;margin-top:${topo - folga}px;max-height:calc(100% - ${topo - folga}px)`;
  }
  window.addEventListener('resize', () => abertos.forEach((_, el) => prenderTopo(el)));

  const abertos = new Map();   // dialog -> { volta, aoFechar }

  function abrir(alvo, { foco = null, aoFechar = null } = {}) {
    const el = pegar(alvo);
    preparar(el);
    if (!abertos.has(el)) {
      abertos.set(el, { volta: document.activeElement, aoFechar });
      el.showModal();
      prenderTopo(el);
    } else {
      abertos.get(el).aoFechar = aoFechar;
    }
    if (foco) foco.focus({ preventScroll: true });
  }

  function fechar(alvo, { foco = null } = {}) {
    const el = pegar(alvo);
    const info = abertos.get(el);
    if (!info) return;
    abertos.delete(el);
    if (el.open) el.close();
    const volta = foco || info.volta;
    if (volta && document.contains(volta)) volta.focus({ preventScroll: true });
    if (info.aoFechar) info.aoFechar();
  }

  window.GGC = Object.assign(window.GGC || {}, { modal: { abrir, fechar } });
})();
