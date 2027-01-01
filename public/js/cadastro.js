/* Cadastro em lista com ordem: a lógica comum de Categorias (admin-categorias.html) e Competições
   (admin-futebol.html). O visual fica em css/cadastro.css. Uso, no fim do <body>:

     const cad = GGC.cadastro({
       tabela: 'categorias', colunas: 'id, ordem, titulo, descricao, principal',
       campo: 'titulo',                        // coluna do nome; os ids são #campo-titulo e #erro-titulo
       marca: 'principal', marcaPadrao: false, // coluna do toggle (#campo-principal) e o valor num item novo
       textos: { ... },                        // ver as duas páginas
       nomeUnico: false,                       // opcional: true se o banco também recusa nome repetido
       travada: () => false,                   // opcional: true desabilita tudo (ex.: votação aberta)
       classe: (c) => '', selo: (c) => '',     // opcionais: classe da linha e selo ao lado do nome
       resumo: (itens) => 'texto',             // linha embaixo do título da página
       aoMostrar: (itens) => {},               // opcional: o que só a página mostra, a cada render da lista
       aoEditar: (form, itens) => {},          // prévia e ajuda do formulário, a cada mudança
       textoExcluir: (c) => 'html',            // c já vem com o nome escapado em c.nomeHtml
     });
     await cad.iniciar(async () => { ... });   // opcional: o que mais precisa chegar antes de mostrar a lista
     cad.confirmar({ titulo, botao, html, executar, aviso });   // usa o popup de exclusão para outra ação

   A página tem #resumo, #btn-novo, #busca, #lista e os modais #modal-form (#form, #titulo-form, #campo-descricao,
   #btn-salvar) e #modal-excluir (#titulo-excluir, #texto-excluir, #btn-confirmar-exclusao).
   Quem garante as regras (papel, nome repetido, item travado) é o banco. */
(function () {
  const $ = (id) => document.getElementById(id);
  const limpar = (s) => String(s || '').replace(/\s+/g, ' ').trim();
  const svg = (largura, d) => `<svg aria-hidden="true" width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${largura}" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`;
  const ICONES = {
    sobe: svg(2.3, '<path d="M12 19V5"/><path d="M6 11l6-6 6 6"/>'),
    desce: svg(2.3, '<path d="M12 5v14"/><path d="M6 13l6 6 6-6"/>'),
    editar: svg(2.1, '<path d="M4 20h4L19 9l-4-4L4 16v4z"/><path d="M13.5 6.5l4 4"/>'),
    excluir: svg(2.1, '<path d="M4 7h16"/><path d="M10 11v6"/><path d="M14 11v6"/><path d="M6 7l1 13h10l1-13"/><path d="M9 7V4h6v3"/>'),
  };

  function cadastro(cfg) {
    const { campo, marca, textos } = cfg;
    const esc = GGC.esc;
    const travada = cfg.travada || (() => false);
    const campoNome = $(`campo-${campo}`);
    const erroNome = $(`erro-${campo}`);
    const campoMarca = $(`campo-${marca}`);

    const estado = {
      itens: [],
      busca: '',
      form: null,         // { id (null = novo), nome, descricao, marca }
      confirmando: null,  // { executar, aviso }
      ocupado: false,
      falhou: false,      // a primeira carga não veio: não dá para dizer que a lista está vazia
    };
    const porId = (id) => estado.itens.find((c) => String(c.id) === String(id));

    /* ---------------- banco ---------------- */
    async function recarregar() {
      const { data, error } = await sb.from(cfg.tabela).select(cfg.colunas).order('ordem').order(campo);
      if (error) throw error;
      estado.itens = data;
    }
    // o RLS não dá erro quando barra: volta sem nenhuma linha
    const exigirLinha = ({ data, error }, msg) => {
      if (error) throw error;
      if (!data || !data.length) throw new Error(msg);
    };
    async function criar(reg) {
      const { error } = await sb.from(cfg.tabela).insert(reg);
      if (error) throw error;
    }
    const atualizar = async (id, reg) =>
      exigirLinha(await sb.from(cfg.tabela).update(reg).eq('id', id).select('id'), 'Sem permissão para alterar.');
    const remover = async (id) =>
      exigirLinha(await sb.from(cfg.tabela).delete().eq('id', id).select('id'), 'Sem permissão para excluir.');

    /* ---------------- lista ---------------- */
    function botao(acao, rotulo, c, desligado) {
      return `
        <button class="icone${acao === 'excluir' ? ' perigo' : ''}" type="button" data-${acao}="${esc(c.id)}" ${desligado ? 'disabled' : ''} aria-label="${rotulo} ${esc(c[campo])}" title="${esc(travada() ? textos.travada : rotulo)}">
          ${ICONES[acao]}
        </button>`;
    }

    function linha(c, termo) {
      const trava = travada();
      const semOrdem = trava || !!termo;   // reordenar só com a lista completa
      return `
      <div class="linha ${cfg.classe ? cfg.classe(c) : ''}">
        <span class="num" title="${esc(textos.posicao)}">${c.pos}</span>
        <span class="col-nome nome-txt">
          <b>${esc(c[campo])} ${cfg.selo ? cfg.selo(c) : ''}</b>
          <span>${esc(c.descricao || 'Sem descrição')}</span>
        </span>
        <span class="col-acoes">${
          botao('sobe', 'Subir', c, semOrdem || c.pos === 1)}${
          botao('desce', 'Descer', c, semOrdem || c.pos === estado.itens.length)}${
          botao('editar', 'Editar', c, trava)}${
          botao('excluir', 'Excluir', c, trava)}
        </span>
      </div>`;
    }

    function render() {
      const termo = estado.busca.trim().toLowerCase();
      const todos = estado.itens;
      const tem = (t) => (t || '').toLowerCase().includes(termo);
      const lista = todos.map((c, i) => ({ ...c, pos: i + 1 })).filter((c) => !termo || tem(c[campo]) || tem(c.descricao));

      $('btn-novo').disabled = travada() || estado.falhou;
      if (estado.falhou) {
        $('lista').innerHTML = '<div class="vazio"><b>Não deu para carregar</b>Recarregue a página.</div>';
        return;
      }
      $('resumo').textContent = cfg.resumo(todos);
      if (cfg.aoMostrar) cfg.aoMostrar(todos);

      if (!lista.length) {
        const [titulo, dica] = todos.length ? ['Nada encontrado', 'Tente outro termo.'] : textos.vazio;
        $('lista').innerHTML = `<div class="vazio"><b>${esc(titulo)}</b>${esc(dica)}</div>`;
        return;
      }
      $('lista').innerHTML = lista.map((c) => linha(c, termo)).join('');
    }

    /* ---------------- reordenar ---------------- */
    async function mover(id, delta) {
      if (estado.ocupado || travada()) return;
      const arr = estado.itens.slice();
      const i = arr.indexOf(porId(id));
      const j = i + delta;
      if (i < 0 || j < 0 || j >= arr.length) return;
      [arr[i], arr[j]] = [arr[j], arr[i]];
      estado.ocupado = true;
      try {
        // renumera 1..n e grava só o que mudou
        await Promise.all(arr.map((c, k) => c.ordem === k + 1 ? null : atualizar(c.id, { ordem: k + 1 })).filter(Boolean));
      } catch (e) {
        console.error(e);
        GGC.avisar(GGC.msgErro(e, 'Não deu para reordenar. Tente de novo.'), { erro: true });
      } finally {
        try { await recarregar(); } catch (e) { console.error(e); }
        estado.ocupado = false;
        render();
      }
    }

    /* ---------------- formulário ---------------- */
    // Cancelar, X, clique no fundo e Esc já fecham (js/modal.js); aoFechar roda sempre que um modal fecha
    const aoFechar = () => { estado.form = null; estado.confirmando = null; };
    function fecharModais(foco) {
      GGC.modal.fechar('modal-form', { foco });
      GGC.modal.fechar('modal-excluir', { foco });
    }

    function setErro(msg) {
      campoNome.classList.toggle('invalido', !!msg);
      erroNome.hidden = !msg;
      erroNome.textContent = msg;
    }

    function abrirForm(c) {
      const f = c
        ? { id: c.id, nome: c[campo], descricao: c.descricao || '', marca: c[marca] }
        : { id: null, nome: '', descricao: '', marca: cfg.marcaPadrao };
      estado.form = f;
      $('titulo-form').textContent = c ? textos.editar : textos.novo;
      $('btn-salvar').textContent = c ? 'Salvar alterações' : textos.criar;
      campoNome.value = f.nome;
      $('campo-descricao').value = f.descricao;
      campoMarca.checked = f.marca;
      setErro('');
      cfg.aoEditar(f, estado.itens);
      GGC.modal.abrir('modal-form', { foco: campoNome, aoFechar });
    }

    function mudou(chave, valor) {
      if (!estado.form) return;
      estado.form[chave] = valor;
      if (chave === 'nome') setErro('');
      cfg.aoEditar(estado.form, estado.itens);
    }

    function validar(f) {
      const nome = limpar(f.nome).toLowerCase();
      if (!nome) { setErro(textos.semNome); return false; }
      if (estado.itens.some((c) => c.id !== f.id && limpar(c[campo]).toLowerCase() === nome)) { setErro(textos.repetido); return false; }
      return true;
    }

    async function salvar() {
      const f = estado.form;
      if (!f || estado.ocupado || !validar(f)) return;
      estado.ocupado = true;
      $('btn-salvar').disabled = true;
      try {
        const reg = { [campo]: limpar(f.nome), descricao: limpar(f.descricao) || null, [marca]: f.marca };
        if (f.id === null) {
          const maior = estado.itens.reduce((m, c) => Math.max(m, c.ordem), 0);
          await criar({ ...reg, ordem: maior + 1 });
          GGC.avisar(`${reg[campo]} foi criada.`);
        } else {
          await atualizar(f.id, reg);
          GGC.avisar('Alterações salvas.');
        }
        await recarregar();   // salvar um item pode mudar outro no banco (ex.: a principal anterior)
        fecharModais();
        render();
      } catch (e) {
        console.error(e);
        const repetido = !!e && e.code === '23505' && !!cfg.nomeUnico;
        if (repetido) setErro(textos.repetido);
        GGC.avisar(repetido ? textos.repetido : GGC.msgErro(e, 'Não deu para salvar. Tente de novo.'), { erro: true });
      } finally {
        estado.ocupado = false;
        $('btn-salvar').disabled = false;
      }
    }

    /* ---------------- exclusão ---------------- */
    function confirmar({ titulo, botao: rotulo, html, executar, aviso }) {
      estado.confirmando = { executar, aviso };
      $('titulo-excluir').textContent = titulo;
      $('btn-confirmar-exclusao').textContent = rotulo;
      $('texto-excluir').innerHTML = html;
      GGC.modal.abrir('modal-excluir', { foco: $('btn-confirmar-exclusao'), aoFechar });
    }

    function pedirExclusao(c) {
      confirmar({
        titulo: textos.excluir,
        botao: 'Excluir',
        html: cfg.textoExcluir({ ...c, nomeHtml: esc(c[campo]) }),
        executar: () => remover(c.id),
        aviso: `${c[campo]} foi excluída.`,
      });
    }

    async function executarConfirmacao() {
      const alvo = estado.confirmando;
      if (!alvo || estado.ocupado) return;
      estado.ocupado = true;
      try {
        await alvo.executar();
        await recarregar();
        fecharModais($('btn-novo'));
        render();
        GGC.avisar(alvo.aviso);
      } catch (e) {
        console.error(e);
        GGC.avisar(GGC.msgErro(e, 'Não deu para excluir. Tente de novo.'), { erro: true });
      } finally {
        estado.ocupado = false;
      }
    }

    /* ---------------- eventos ---------------- */
    $('btn-novo').addEventListener('click', () => { if (!travada()) abrirForm(null); });
    $('busca').addEventListener('input', (e) => { estado.busca = e.target.value; render(); });
    $('lista').addEventListener('click', (e) => {
      const b = e.target.closest('button');
      if (!b || b.disabled) return;
      const { sobe, desce, editar, excluir } = b.dataset;
      if (sobe) mover(sobe, -1);
      else if (desce) mover(desce, 1);
      else if (editar) abrirForm(porId(editar));
      else if (excluir) pedirExclusao(porId(excluir));
    });
    campoNome.addEventListener('input', (e) => mudou('nome', e.target.value));
    $('campo-descricao').addEventListener('input', (e) => mudou('descricao', e.target.value));
    campoMarca.addEventListener('change', (e) => mudou('marca', e.target.checked));
    $('form').addEventListener('submit', (e) => { e.preventDefault(); salvar(); });
    $('btn-confirmar-exclusao').addEventListener('click', executarConfirmacao);

    /* ---------------- início ---------------- */
    async function iniciar(buscarExtras = async () => {}) {
      try {
        await Promise.all([recarregar(), buscarExtras()]);
      } catch (e) {
        console.error(e);
        estado.falhou = true;
        GGC.avisar(textos.falha, { erro: true });
      }
      render();
    }

    return { iniciar, confirmar, itens: () => estado.itens };
  }

  window.GGC = Object.assign(window.GGC || {}, { cadastro });
})();
