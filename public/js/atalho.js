/* Registrar cerveja por um atalho na tela inicial do celular, sem abrir o site: o botão embaixo do ranking e o
   popup com a chave e as instruções. Só o Cervejômetro usa. O visual fica em css/atalho.css.

     const atalho = GGC.atalho();   // depois do GGC.contador(): monta o botão no fim do card e o popup
     atalho.mostrar();              // quando o painel chega: antes disso o botão desceria com o ranking

   - Cada aparelho vê só o seu: iPhone (app Atalhos), Android (app HTTP Shortcuts) ou nada (computador e o resto).
   - O atalho chama cerveja_pelo_atalho() direto no Supabase, com a chave da pessoa. A chave só soma uma
     cerveja por vez para o dono dela; não lê nem muda mais nada. É a mesma nos dois sistemas.
   - O banco guarda só o hash: a chave aparece inteira uma vez, logo depois de gerada.
   - Com chave ativa, gerar outra e desativar pedem um segundo toque, porque param o atalho que já existe.
   - iPhone: com LINK_ATALHO (link do iCloud de um atalho pronto, que pergunta a chave ao instalar), o popup
     mostra o botão de instalar no lugar do passo a passo.
   - Android: atalho-android.json é o atalho pronto, igual para todo mundo; o app importa pelo link e pede a
     chave no primeiro toque. O endereço e a apikey ficam repetidos lá: mudou o config.js, mude os dois.
   - Carregar antes: config.js, supabase.js, util.js, auth.js e aviso.js. */
(function () {
  const LINK_ATALHO = '';

  const { SUPABASE_URL, SUPABASE_ANON_KEY } = window.GGC_CONFIG;
  const copiavel = (rotulo, valor) => `<span class="atalho-copiar"><code>${GGC.esc(valor)}</code><button type="button" class="btn btn-sec" data-copiar="${GGC.esc(valor)}" aria-label="Copiar ${rotulo}">Copiar</button></span>`;

  const PASSOS_IPHONE = `
    <h3>Como montar o atalho</h3>
    <ol>
      <li>No app <b>Atalhos</b>, toque em <b>+</b> e adicione a ação <b>Obter Conteúdo do URL</b>. No URL, cole:
        ${copiavel('o endereço', `${SUPABASE_URL}/rest/v1/rpc/cerveja_pelo_atalho`)}</li>
      <li>Toque em <b>Mostrar Mais</b> e troque o método para <b>POST</b>.</li>
      <li>Em <b>Cabeçalhos</b>, adicione <b>apikey</b> com este valor, igual para todo mundo:
        ${copiavel('o valor de apikey', SUPABASE_ANON_KEY)}</li>
      <li>Em <b>Pedir Corpo</b>, deixe <b>JSON</b> e adicione um campo de texto <b>p_chave</b> com a sua chave.</li>
      <li>Adicione <b>Obter Valor do Dicionário</b> e peça a chave <b>mensagem</b>.</li>
      <li>Adicione <b>Mostrar Notificação</b> com esse valor. Depois é só pôr o atalho na Tela de Início.</li>
    </ol>`;
  const INSTALAR_IPHONE = `
    <p>Gere e copie a sua chave, toque em instalar e cole a chave quando o app Atalhos pedir.</p>
    <a class="btn btn-pri atalho-link" href="${GGC.esc(LINK_ATALHO)}" target="_blank" rel="noopener">Instalar atalho</a>`;

  // intent: abre o app já na importação; sem o app instalado, o navegador vai para a Play Store
  const APP_ANDROID = 'ch.rmy.android.http_shortcuts';
  const LOJA = `https://play.google.com/store/apps/details?id=${APP_ANDROID}`;
  const IMPORTAR = `intent://import?url=${encodeURIComponent(new URL('atalho-android.json', location.href))}#Intent;scheme=http-shortcuts;package=${APP_ANDROID};S.browser_fallback_url=${encodeURIComponent(LOJA)};end`;
  const PASSOS_ANDROID = `
    <h3>Como pôr o atalho no celular</h3>
    <ol>
      <li>Gere e copie a sua chave aqui em cima.</li>
      <li>Instale o <b>HTTP Shortcuts</b>, app gratuito que cria o atalho.
        <a class="btn btn-sec atalho-link" href="${GGC.esc(LOJA)}" target="_blank" rel="noopener">Instalar o app</a></li>
      <li>Traga o atalho <b>Cerveja</b> para o app e confirme a importação.
        <a class="btn btn-sec atalho-link" href="${GGC.esc(IMPORTAR)}">Adicionar o atalho</a></li>
      <li>No app, segure o dedo em <b>Cerveja</b> e escolha <b>Adicionar na tela inicial</b>.</li>
      <li>No primeiro toque, cole a sua chave. O atalho guarda para os próximos.</li>
    </ol>`;

  // aparelho de quem está vendo; null = sem atalho, e o botão nem entra na página
  const ua = navigator.userAgent;
  const aparelho = /Android/.test(ua) ? { nome: 'Android', instrucoes: PASSOS_ANDROID }
    : /iPhone/.test(ua) ? { nome: 'iPhone', instrucoes: LINK_ATALHO ? INSTALAR_IPHONE : PASSOS_IPHONE }
    : null;

  const html = ({ nome, instrucoes }) => `
<dialog class="popup popup-atalho" id="popup-atalho" aria-labelledby="atalho-titulo">
  <h2 id="atalho-titulo">Registrar pelo ${nome}</h2>
  <div class="atalho-rola">
    <p>Um toque no atalho registra 1 cerveja para você, sem abrir o site.</p>
    <div class="atalho-chave">
      <code id="atalho-chave" aria-live="polite"></code>
      <p class="dica" id="atalho-nota"></p>
      <div class="atalho-botoes">
        <button type="button" class="btn btn-sec" id="atalho-desativar">Desativar</button>
        <button type="button" class="btn btn-pri" id="atalho-gerar">Gerar chave</button>
      </div>
    </div>
    ${instrucoes}
  </div>
  <form method="dialog" class="popup-acoes"><button class="btn btn-sec">Fechar</button></form>
</dialog>`;

  function atalho() {
    if (!aparelho) return { mostrar() {} };
    document.querySelector('.vidro').insertAdjacentHTML('beforeend',
      `<button type="button" class="btn-vidro btn-atalho espera" id="btn-atalho" aria-haspopup="dialog">Registrar pelo ${aparelho.nome}</button>`);
    document.body.insertAdjacentHTML('beforeend', html(aparelho));
    const $ = (id) => document.getElementById(id);
    const popup = $('popup-atalho');

    let situacao = { ativa: false };
    let chave = null;        // só existe entre gerar e fechar o popup
    let confirmando = null;  // 'gerar' ou 'desativar' esperando o segundo toque
    let ocupado = false;

    const dia = (d) => new Date(d).toLocaleDateString('pt-BR', { timeZone: 'America/Sao_Paulo' });

    function render() {
      const { ativa } = situacao;
      $('atalho-chave').textContent = chave || (ativa ? 'ggc_••••••••' : 'Nenhuma chave ainda');
      $('atalho-nota').textContent = confirmando ? 'O atalho que usa a chave atual vai parar de funcionar.'
        : chave ? 'Copie agora: ela não aparece de novo. Não passe para ninguém.'
        : ativa ? `Criada em ${dia(situacao.criado_em)}. ${situacao.usado_em ? `Último uso em ${dia(situacao.usado_em)}.` : 'Ainda não foi usada.'}`
        : 'A chave diz ao atalho quem é você. Ela só serve para somar cerveja na sua conta.';
      $('atalho-gerar').textContent = confirmando === 'gerar' ? 'Confirmar' : chave ? 'Copiar' : ativa ? 'Gerar outra' : 'Gerar chave';
      $('atalho-desativar').textContent = confirmando === 'desativar' ? 'Confirmar' : 'Desativar';
      $('atalho-desativar').classList.toggle('oculto', !ativa);
      $('atalho-gerar').disabled = $('atalho-desativar').disabled = ocupado;
    }

    async function chamar(funcao) {
      const { data, error } = await sb.rpc(funcao);
      if (error) throw error;
      return data;
    }

    // trava os botões enquanto o banco responde
    async function fazer(acao, erro) {
      if (ocupado) return;
      ocupado = true;
      confirmando = null;
      render();
      try {
        await acao();
      } catch (e) {
        console.error(e);
        avisar(GGC.msgErro(e, erro), { erro: true });
      } finally {
        ocupado = false;
        render();
      }
    }

    // o popup fica numa camada acima da página: o aviso precisa entrar nele para aparecer
    function avisar(msg, opcoes) {
      GGC.avisar(msg, opcoes);
      if (popup.open) popup.appendChild(document.querySelector('.ggc-aviso'));
    }

    async function copiar(texto) {
      try {
        await navigator.clipboard.writeText(texto);
        avisar('Copiado.');
      } catch (e) {
        console.error(e);
        avisar('Não deu para copiar. Segure o dedo no texto e copie.', { erro: true });
      }
    }

    $('btn-atalho').addEventListener('click', () => {
      if (ocupado) return;
      $('btn-atalho').disabled = true;
      // abre já com a situação certa, para o conteúdo não trocar na frente da pessoa
      fazer(async () => {
        situacao = await chamar('cervejas_atalho_situacao');
        popup.showModal();
        popup.querySelector('.atalho-rola').scrollTop = 0;
      }, 'Não deu para abrir. Confira a internet e tente de novo.').finally(() => { $('btn-atalho').disabled = false; });
    });

    $('atalho-gerar').addEventListener('click', () => {
      if (chave && confirmando !== 'gerar') { confirmando = null; render(); copiar(chave); return; }
      if (situacao.ativa && confirmando !== 'gerar') { confirmando = 'gerar'; render(); return; }
      fazer(async () => {
        chave = await chamar('cervejas_atalho_gerar');
        situacao = { ativa: true, criado_em: new Date(), usado_em: null };
      }, 'Não deu para gerar a chave. Confira a internet e tente de novo.');
    });

    $('atalho-desativar').addEventListener('click', () => {
      if (confirmando !== 'desativar') { confirmando = 'desativar'; render(); return; }
      fazer(async () => {
        await chamar('cervejas_atalho_revogar');
        chave = null;
        situacao = { ativa: false };
        avisar('Chave desativada.');
      }, 'Não deu para desativar. Confira a internet e tente de novo.');
    });

    popup.addEventListener('click', (e) => {
      const b = e.target.closest('[data-copiar]');
      if (b) copiar(b.dataset.copiar);
    });
    popup.addEventListener('close', () => { chave = null; confirmando = null; GGC.esconderAviso(); });

    return { mostrar: () => $('btn-atalho').classList.remove('espera') };
  }

  window.GGC = Object.assign(window.GGC || {}, { atalho });
})();
