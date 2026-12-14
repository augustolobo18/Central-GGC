/* Telas de acesso (login e nova senha). Carregar no fim do <body>, antes do script da página:
     <script src="js/acesso.js?v=1"></script>
   GGC.acesso.erro(msg, ok): mostra o aviso #erro (vermelho, ou verde com ok = true); msg vazia esconde.
   O botão #olho mostra ou esconde as senhas (#senha e #confirmar) sozinho. */
(function () {
  const $ = (id) => document.getElementById(id);
  window.GGC = window.GGC || {};

  GGC.acesso = {
    erro(msg, ok = false) {
      $('erro-texto').textContent = msg;
      $('erro').classList.toggle('ok', ok);
      $('erro').hidden = !msg;
    },
  };

  $('olho').addEventListener('click', () => {
    const mostrar = $('olho').getAttribute('aria-pressed') !== 'true';
    $('olho').setAttribute('aria-pressed', String(mostrar));
    $('olho').setAttribute('aria-label', mostrar ? 'Esconder senha' : 'Mostrar senha');
    ['senha', 'confirmar'].forEach((id) => { $(id).type = mostrar ? 'text' : 'password'; });
  });
})();
