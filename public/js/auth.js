/* Sessão, guarda de página por role e saída. Requer js/supabase.js (window.sb).
   O body fica oculto até a guarda liberar (evita piscar conteúdo de quem não pode ver).
   Com a conta guardada no aparelho, a guarda libera sem esperar o banco (ver lerContaGuardada).
   Isso é só UX: quem barra de verdade é o RLS / as funções do banco. */
(function () {
  const LOGIN = 'login.html';
  const MENU = 'menu.html';   // Menu Principal da Central GGC: todo mundo cai aqui depois do login

  const estiloOculto = document.createElement('style');
  estiloOculto.id = 'ggc-oculto';
  estiloOculto.textContent = 'body{visibility:hidden}';
  document.head.appendChild(estiloOculto);

  function liberarPagina() {
    const e = document.getElementById('ggc-oculto');
    if (e) e.remove();
  }

  // Entrada do GGC Awards por papel (usada pelo awards.html e quando a página do Awards não é da role)
  function destinoPorRole(role) {
    return role === 'admin' || role === 'dev' ? 'admin-menu.html' : 'inicio.html';
  }

  // Visão de votante do dev: o dev pode navegar como votante com a própria conta.
  // É só a tela: o banco continua tratando a conta como dev (votos, sugestões etc. são de verdade).
  // Guarda o id da conta, pra não vazar para outra conta que logar no mesmo aparelho.
  const CHAVE_VISAO = 'ggc-visao-votante';
  let visaoAtiva = false;
  const lerVisao = () => { try { return localStorage.getItem(CHAVE_VISAO); } catch (e) { return null; } };
  function gravarVisao(contaId) {
    try {
      if (contaId) localStorage.setItem(CHAVE_VISAO, contaId);
      else localStorage.removeItem(CHAVE_VISAO);
    } catch (e) { console.error(e); }
  }
  const visaoVotante = () => visaoAtiva;

  // Conta guardada no aparelho (localStorage 'ggc-conta', com o id do usuário do login): a página
  // abre na hora, sem esperar o banco, e a conta é conferida em segundo plano. Se o papel mudou ou a
  // conta sumiu, a página recarrega e a guarda decide de novo. Limpa ao Sair.
  const CHAVE_CONTA = 'ggc-conta';
  function lerContaGuardada(uid) {
    try {
      const g = JSON.parse(localStorage.getItem(CHAVE_CONTA));
      return g && g.uid === uid ? g.conta : null;
    } catch (e) { return null; }
  }
  function guardarConta(uid, conta) {
    try {
      if (uid && conta) localStorage.setItem(CHAVE_CONTA, JSON.stringify({ uid, conta }));
      else localStorage.removeItem(CHAVE_CONTA);
    } catch (e) { /* modo privado: segue sem guardar */ }
  }
  async function buscarConta(uid) {
    const { data, error } = await sb.from('contas')
      .select('id, nome, apelido, numero, foto_url, role')
      .eq('user_id', uid)
      .maybeSingle();
    if (error) throw error;
    return data || null;
  }
  // conta como as páginas usam: com roleReal e, na visão de votante do dev, role 'votante'
  function contaDaTela(bruta) {
    if (!bruta) return null;
    const conta = { ...bruta, roleReal: bruta.role };
    visaoAtiva = conta.role === 'dev' && lerVisao() === conta.id;
    if (visaoAtiva) conta.role = 'votante';
    return conta;
  }
  function conferirConta(uid, guardada) {
    buscarConta(uid).then((atual) => {
      if (JSON.stringify(atual) === JSON.stringify(guardada)) return;
      guardarConta(uid, atual);
      if (!atual || atual.role !== guardada.role) { location.reload(); return; }
      // mudou só nome, apelido ou foto: atualiza o topo (depois de exigirSessao preencher a versão guardada)
      const aplicar = () => { if (window.GGC.topo) window.GGC.topo.preencher(contaDaTela(atual)); };
      if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', () => setTimeout(aplicar), { once: true });
      else aplicar();
    }).catch((e) => console.error(e));
  }

  // -> { user, conta: {id, nome, apelido, numero, role, roleReal} | null } | null (sem sessão)
  // Com a visão de votante ligada, conta.role vem 'votante' e conta.roleReal continua 'dev'.
  // fresca: true ignora a conta guardada e consulta o banco (usado logo depois do login).
  async function sessaoAtual({ fresca = false } = {}) {
    const { data: { session } } = await sb.auth.getSession();
    if (!session) { guardarConta(null); return null; }
    const uid = session.user.id;
    const guardada = fresca ? null : lerContaGuardada(uid);
    if (guardada) {
      conferirConta(uid, guardada);
      return { user: session.user, conta: contaDaTela(guardada) };
    }
    const conta = await buscarConta(uid);
    guardarConta(uid, conta);
    return { user: session.user, conta: contaDaTela(conta) };
  }

  const nunca = () => new Promise(() => {});

  // Sem sessão -> login; role fora de `roles` -> `fora` (se veio) ou a tela da role no Awards.
  // Devolve a sessão quando libera.
  async function exigirSessao({ roles, fora } = {}) {
    let s = null;
    try { s = await sessaoAtual(); } catch (e) { console.error(e); }
    if (!s) { location.replace(LOGIN); return nunca(); }
    if (!s.conta) {
      await sb.auth.signOut();
      location.replace(LOGIN + '?erro=sem_conta');
      return nunca();
    }
    if (roles && !roles.includes(s.conta.role)) {
      location.replace(fora || destinoPorRole(s.conta.role));
      return nunca();
    }
    liberarPagina();
    // o topo único (js/topo.js) precisa estar na tela antes de receber o avatar e a troca de visão
    if (document.readyState === 'loading') await new Promise((r) => document.addEventListener('DOMContentLoaded', r, { once: true }));
    if (window.GGC.topo) window.GGC.topo.preencher(s.conta);
    montarMenuConta(s.conta);
    return s;
  }

  async function sair() {
    gravarVisao(null);   // sair sempre volta pra visão completa no próximo login
    guardarConta(null);
    try { await sb.auth.signOut(); } catch (e) { console.error(e); }
    location.replace(LOGIN);
  }

  // Mensagem amigável para erros do Postgres/Supabase
  function msgErro(e, padrao) {
    if (!e) return padrao;
    if (e.code === 'P0001' && e.message) return e.message;   // raise exception das funções/triggers
    if (e.code === '42501') return 'Sem permissão para isso.';
    if (e.code === '23505') {
      const m = String(e.message || '') + String(e.details || '');
      if (m.includes('numero')) return 'Esse número já tem dono.';
      if (m.includes('email')) return 'Esse e-mail já está na lista.';
    }
    return padrao;
  }

  // Avatar do usuário no topo: foto se tiver, senão a inicial (se a foto falhar, volta pra inicial).
  // Com foto, o círculo passa a ter fundo --avatar-fundo (padrão branco), pra parte transparente
  // de foto sem fundo não aparecer escura.
  const fotoPedida = new WeakMap();   // avatar -> última foto pedida para ele
  function preencherAvatar(el, conta, letra) {
    const inicial = (letra || '?').toUpperCase();
    el.textContent = inicial;
    el.style.background = '';   // o mesmo avatar pode ter mostrado a foto de outra pessoa
    fotoPedida.delete(el);
    if (!conta || !conta.foto_url) return;
    const img = new Image();
    fotoPedida.set(el, img);
    img.alt = '';
    img.style.cssText = 'width:100%;height:100%;border-radius:50%;object-fit:cover;display:block';
    img.onload = () => {
      if (fotoPedida.get(el) !== img) return;   // trocou de pessoa enquanto a foto carregava
      el.textContent = '';
      el.style.background = 'var(--avatar-fundo, #fff)';
      el.appendChild(img);
    };
    img.src = conta.foto_url;
  }

  // ---------------------------------------------------------------- menu da conta
  // Clique no avatar do topo abre um popup com o tema (todo mundo) e, para o dev, a troca de visão
  // ("Dev" ou "Votante"). Em tela sem avatar no topo, o dev ganha um botão redondo no canto de cima,
  // à direita. Trocar de visão sempre leva pro menu principal; trocar o tema vale na hora.
  // Visual em css/componentes.css e cores em css/tema.css; o tema em si, em js/tema.js.

  const TEMAS = [['claro', 'Claro'], ['escuro', 'Escuro'], ['sistema', 'Celular']];

  let menuMontado = false;
  function montarMenuConta(conta) {
    if (menuMontado) return;
    const dev = conta.roleReal === 'dev';
    const votante = visaoAtiva;
    const avatar = document.getElementById('iniciais');
    if (!avatar && !dev) return;   // sem avatar no topo, só o dev ganha o botão redondo

    menuMontado = true;

    let gatilho;
    const extras = [];
    if (avatar) {
      // o avatar vira o botão; o nome ao lado dele (quando tem) também abre o popup
      gatilho = avatar;
      const nome = document.getElementById('nome-chip');
      if (nome) { nome.classList.add('ggc-tv-gatilho'); extras.push(nome); }
      if (votante) avatar.classList.add('ggc-tv-anel');
    } else {
      gatilho = document.createElement('button');
      gatilho.type = 'button';
      gatilho.className = 'ggc-tv-flutuante' + (votante ? ' ggc-tv-anel' : '');
      const letra = (conta.apelido || conta.nome || '?').trim()[0];
      preencherAvatar(gatilho, conta, letra);
      document.body.appendChild(gatilho);
    }
    gatilho.classList.add('ggc-tv-gatilho');
    gatilho.setAttribute('role', 'button');
    gatilho.setAttribute('tabindex', '0');
    gatilho.removeAttribute('aria-hidden');
    gatilho.setAttribute('aria-haspopup', 'dialog');
    gatilho.setAttribute('aria-label', votante ? 'Vendo como votante. Abrir menu da conta' : 'Abrir menu da conta');
    gatilho.title = votante ? 'Vendo como votante' : 'Menu da conta';

    let fundo = null, pop = null;
    function fechar() {
      if (!pop) return;
      fundo.remove(); pop.remove(); fundo = pop = null;
      document.removeEventListener('keydown', teclaEsc);
      gatilho.focus({ preventScroll: true });
    }
    function teclaEsc(e) { if (e.key === 'Escape') fechar(); }
    function escolherVisao(paraVotante) {
      if (paraVotante === votante) { fechar(); return; }
      gravarVisao(paraVotante ? conta.id : null);
      location.href = MENU;
    }
    function escolherTema(valor) {
      window.GGC.tema.escolher(valor);
      pop.querySelectorAll('.ggc-tv-tema').forEach((b) => b.setAttribute('aria-checked', String(b.dataset.tema === valor)));
    }
    function abrir() {
      if (pop) return;
      fundo = document.createElement('div');
      fundo.className = 'ggc-tv-fundo';
      fundo.addEventListener('click', fechar);
      pop = document.createElement('div');
      pop.className = 'ggc-tv-pop';
      pop.setAttribute('role', 'dialog');
      pop.setAttribute('aria-modal', 'true');
      pop.setAttribute('aria-label', 'Menu da conta');
      const escolhido = window.GGC.tema ? window.GGC.tema.escolha() : 'claro';
      const secaoTema = window.GGC.tema ? `
        <div class="ggc-tv-secao">
          <h2 id="ggc-tv-tema-t">Tema</h2>
          <p>Celular: segue o modo claro ou escuro do aparelho.</p>
          <div class="ggc-tv-temas" role="radiogroup" aria-labelledby="ggc-tv-tema-t">
            ${TEMAS.map(([v, r]) => `<button type="button" class="ggc-tv-tema" role="radio" data-tema="${v}" aria-checked="${v === escolhido}">${r}</button>`).join('')}
          </div>
        </div>` : '';
      const secaoVisao = dev ? `
        <div class="ggc-tv-secao">
          <h2>Ver o sistema como</h2>
          <p>Só você, como dev, tem essa troca. Ao trocar, você volta pro menu.</p>
          <button type="button" class="ggc-tv-op" role="menuitemradio" aria-checked="${!votante}" data-votante="0">
            <span class="ggc-tv-marca" aria-hidden="true"></span>
            <span><b>Dev</b><small>Visão completa, todas as telas</small></span>
          </button>
          <button type="button" class="ggc-tv-op" role="menuitemradio" aria-checked="${votante}" data-votante="1">
            <span class="ggc-tv-marca" aria-hidden="true"></span>
            <span><b>Votante</b><small>Telas como um votante vê. O que fizer vale de verdade.</small></span>
          </button>
        </div>` : '';
      pop.innerHTML = secaoTema + secaoVisao;
      pop.querySelectorAll('.ggc-tv-tema').forEach((b) => b.addEventListener('click', () => escolherTema(b.dataset.tema)));
      pop.querySelectorAll('.ggc-tv-op').forEach((b) => b.addEventListener('click', () => escolherVisao(b.dataset.votante === '1')));
      document.body.append(fundo, pop);

      // abaixo do gatilho, alinhado à direita dele quando couber; senão, acima (botão flutuante)
      const r = gatilho.getBoundingClientRect();
      const w = pop.offsetWidth, h = pop.offsetHeight, m = 12;
      let left = Math.min(Math.max(m, r.left), window.innerWidth - w - m);
      let top = r.bottom + 8;
      if (top + h > window.innerHeight - m) top = Math.max(m, r.top - h - 8);
      pop.style.left = left + 'px';
      pop.style.top = top + 'px';
      document.addEventListener('keydown', teclaEsc);
      const foco = pop.querySelector('.ggc-tv-tema[aria-checked="true"], .ggc-tv-op[aria-checked="false"]');
      if (foco) foco.focus({ preventScroll: true });
    }
    [gatilho, ...extras].forEach((el) => el.addEventListener('click', (e) => { e.preventDefault(); e.stopPropagation(); abrir(); }));
    gatilho.addEventListener('keydown', (e) => {
      if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); abrir(); }
    });
  }

  // Object.assign: soma ao GGC que os outros scripts já montaram, sem trocar o objeto
  window.GGC = Object.assign(window.GGC || {}, { sessaoAtual, exigirSessao, destinoPorRole, sair, liberarPagina, msgErro, preencherAvatar, visaoVotante, LOGIN, MENU });
})();
