/* Aviso flutuante único (o "toast" embaixo da tela). Carregar no <head>; não precisa de HTML na página.

   GGC.avisar('Palpite salvo.')                              -> aviso de sucesso (some em 2,8s)
   GGC.avisar('Não deu para salvar.', { erro: true })        -> aviso de erro (some em 4,5s); também aceita avisar(msg, true)
   GGC.avisar('Conta removida.', { desfazer: () => {...} })  -> com botão "Desfazer" (some em 5s)
   GGC.esconderAviso()

   O visual acompanha a página: nas telas de admin (com [data-ambiente="admin"], ex.: o topo) é o
   tom do botão escuro do admin; nas telas azuis, o marinho.
   Com um modal de js/modal.js aberto, o aviso entra nele: o modal fica numa camada acima de tudo
   (z-index não passa por cima) e um erro ao salvar precisa aparecer por cima do formulário. */
(function () {
  const CSS = `
    .ggc-aviso{position:fixed;left:50%;bottom:calc(24px + env(safe-area-inset-bottom,0px));transform:translateX(-50%);z-index:9990;
      box-sizing:border-box;max-width:calc(100% - 32px);padding:12px 18px;border-radius:12px;background:#0B2A4A;color:#fff;
      display:inline-flex;align-items:center;gap:10px;font-family:inherit;font-size:14px;font-weight:700;line-height:1.35;
      box-shadow:0 12px 30px rgba(4,20,40,.3)}
    .ggc-aviso[hidden]{display:none}
    .ggc-aviso.tema-admin{background:var(--btn-escuro);color:var(--btn-escuro-texto);font-weight:600}
    html[data-tema="escuro"] .ggc-aviso.tema-admin .ggc-aviso-desfazer{background:rgba(0,0,0,.08);color:inherit}
    .ggc-aviso.com-acao{padding:8px 8px 8px 18px}
    .ggc-aviso svg{flex:0 0 auto;width:18px;height:18px}
    .ggc-aviso-desfazer{flex:0 0 auto;min-height:36px;padding:0 14px;border:0;border-radius:8px;background:rgba(255,255,255,.14);color:#fff;
      font:inherit;font-weight:700;cursor:pointer}
    .ggc-aviso-desfazer:hover{background:rgba(255,255,255,.24)}
    .ggc-aviso-desfazer:focus-visible{outline:3px solid #fff;outline-offset:2px}`;
  const OK = '<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="#4CD07D" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12l5 5L20 7"/></svg>';
  const ERRO = '<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="#FF8A80" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"><path d="M12 8v5"/><path d="M12 17h.01"/><circle cx="12" cy="12" r="9"/></svg>';

  let caixa = null, texto, icone, botao, timer, acao = null;

  function montar() {
    if (caixa) return;
    const s = document.createElement('style');
    s.id = 'ggc-aviso-css';
    s.textContent = CSS;
    document.head.appendChild(s);
    caixa = document.createElement('div');
    caixa.className = 'ggc-aviso';
    caixa.setAttribute('role', 'status');
    caixa.setAttribute('aria-live', 'polite');
    caixa.hidden = true;
    caixa.innerHTML = '<span class="ggc-aviso-icone"></span><span class="ggc-aviso-texto"></span><button type="button" class="ggc-aviso-desfazer" hidden>Desfazer</button>';
    icone = caixa.querySelector('.ggc-aviso-icone');
    texto = caixa.querySelector('.ggc-aviso-texto');
    botao = caixa.querySelector('.ggc-aviso-desfazer');
    icone.style.display = 'contents';
    botao.addEventListener('click', () => {
      const f = acao;
      esconderAviso();
      if (f) f();
    });
    document.body.appendChild(caixa);
  }

  function esconderAviso() {
    clearTimeout(timer);
    acao = null;
    if (caixa) caixa.hidden = true;
  }

  function avisar(msg, opcoes = {}) {
    if (typeof opcoes === 'boolean') opcoes = { erro: opcoes };
    const { erro = false, desfazer = null } = opcoes;
    montar();
    clearTimeout(timer);
    acao = desfazer;
    caixa.classList.toggle('tema-admin', !!document.querySelector('[data-ambiente="admin"]'));
    caixa.classList.toggle('com-acao', !!desfazer);
    caixa.setAttribute('role', erro ? 'alert' : 'status');
    icone.innerHTML = erro ? ERRO : OK;
    texto.textContent = msg;
    botao.hidden = !desfazer;
    const pai = document.querySelector('dialog.fundo-modal[open]') || document.body;
    if (caixa.parentNode !== pai) pai.appendChild(caixa);
    caixa.hidden = false;
    timer = setTimeout(esconderAviso, desfazer ? 5000 : erro ? 4500 : 2800);
  }

  window.GGC = Object.assign(window.GGC || {}, { avisar, esconderAviso });
})();
