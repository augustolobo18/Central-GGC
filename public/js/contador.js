/* Contador do grupo: a lógica e o HTML comuns do Cervejômetro (cervejas.html) e do Cagômetro (cagometro.html).
   O visual fica em css/contador.css. Uso, no fim do <body>:

     GGC.contador({
       um: 'cerveja', varios: 'cervejas',      // os textos; "varios" também dá o nome das tabelas do realtime
       rpc: { painel, porAno, registrar, participar, membros, adicionarPara },   // sem adicionarPara, cada um só lança o seu
       dicaAnos: 'Toque numa caneca para ver o ano',
       ml: 400, sufixoLitros: '',              // quanto vale cada unidade, para o total em litros (#litros)
       aoMostrar: (painel) => {},              // opcional: o que só a página mostra
       painelPronto: (conta) => painel,        // opcional: painel já buscado, para mostrar sem esperar a rede
     });

   A página tem o card .vidro com o título e o desenho do total (#total, #total-rotulo e #litros); o resto entra
   embaixo: registrar, ranking, ano a ano e popups.
   - O + e o - só montam a quantidade na tela; nada vai para o banco até apertar Confirmar.
   - Confirmar grava UMA linha com a quantidade (ex.: +3), sempre no ano atual (o banco decide o ano).
   - Quantidade negativa (tirar) pede confirmação no popup; o banco recusa se a contagem ficaria negativa.
   - "Outra pessoa" (só com adicionarPara) grava na contagem do membro escolhido. Para os outros só dá para somar.
   - Ranking é opcional. O banco manda o ranking completo, com "participa" em cada pessoa; é esta tela
     que esconde quem saiu, e esconde o ranking inteiro de quem está fora.
   - Ano com tem_ranking = false (contado em parte fora do site) mostra só o total.
   - "Outros anos" abre as miniaturas com o total de cada ano; tocar numa troca o ano da tela. Os totais
     vêm em segundo plano depois do painel: assim o toque não espera a rede.
   - Quando alguém registra ou mexe no ranking, a tela atualiza sozinha (realtime).
   - Carregar antes: util.js, auth.js, topo.js e aviso.js. */
(function () {
  const $ = (id) => document.getElementById(id);

  function htmlCard({ cfg, varios }) {
    return `
<!-- registrar (só no ano atual): + e - montam a quantidade aqui; só o Confirmar vai para o banco -->
<section class="contador" id="contador" aria-label="Registrar ${varios}" hidden>
  <div class="para" ${cfg.rpc.adicionarPara ? '' : 'hidden'}>
    <div class="para-quem"><span>Para</span><span class="av" id="para-av" aria-hidden="true" hidden></span><b id="para-nome">você</b></div>
    <button type="button" class="btn-vidro" id="btn-para" aria-haspopup="dialog">Outra pessoa</button>
  </div>
  <div class="contador-linha">
    <button type="button" class="btn-menos" id="btn-menos" aria-label="Diminuir a quantidade">
      <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round"><path d="M5 12h14"/></svg>
    </button>
    <div class="qtd-box">
      <span class="qtd-num zero" id="qtd" aria-live="polite">0</span>
      <span class="qtd-rotulo" id="qtd-rotulo">use + e −</span>
    </div>
    <button type="button" class="btn-mais" id="btn-mais" aria-label="Aumentar a quantidade">
      <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round"><path d="M12 5v14"/><path d="M5 12h14"/></svg>
    </button>
  </div>
  <p class="meu-linha" id="meu-linha"></p>
  <button type="button" class="btn-confirmar btn-amarelo" id="btn-confirmar" disabled>Confirmar</button>
  <button type="button" class="btn-zerar oculto" id="btn-zerar">Zerar</button>
</section>
<div class="aviso-ano" id="aviso-ano" hidden>
  <p id="aviso-ano-texto"></p>
  <button type="button" class="btn-vidro" id="ir-ano-atual"></button>
</div>

<!-- ranking por membro -->
<section class="ranking" aria-labelledby="ranking-titulo">
  <div class="ranking-topo">
    <h2 id="ranking-titulo">Ranking</h2>
    <!-- só aparece quando existe mais de um ano -->
    <button type="button" class="btn-anos" id="btn-anos" aria-expanded="false" aria-controls="anos" hidden>
      <span id="btn-anos-texto">Outros anos</span>
      <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round"><path d="M6 9l6 6 6-6"/></svg>
    </button>
  </div>
  <!-- total de cada ano em canecas: tocar numa troca o ano da tela -->
  <div class="anos-dobra" id="anos"><div><div class="anos">
    <div class="anos-topo"><h3>Ano a ano</h3><span>${cfg.dicaAnos}</span></div>
    <div class="prateleira" id="prateleira"><div class="canecas" id="canecas"></div></div>
  </div></div></div>
  <ol class="lista" id="lista"></ol>
  <p class="vazio" id="ranking-vazio" hidden></p>
  <button type="button" class="btn-sair-ranking" id="btn-sair-ranking" hidden>Sair do ranking</button>
  <!-- no lugar da lista, para quem saiu -->
  <div class="vazio fora" id="fora" hidden>
    <p>Você está fora do ranking: ninguém vê você nele e ele não aparece para você. Suas ${varios} continuam contando no total.</p>
    <button type="button" class="btn-vidro" id="btn-entrar-ranking">Entrar no ranking</button>
  </div>
</section>`;
  }

  function htmlPopups({ um, varios }) {
    return `
<dialog class="popup" id="popup-menos" aria-labelledby="popup-titulo" aria-describedby="popup-texto">
  <form method="dialog">
    <h2 id="popup-titulo">Tirar ${varios}?</h2>
    <p id="popup-texto"></p>
    <p class="dica">Use para corrigir ${varios} registradas a mais.</p>
    <div class="popup-acoes">
      <button class="btn btn-sec" value="cancelar" autofocus>Cancelar</button>
      <button class="btn btn-pri" value="confirmar" id="popup-ok">Tirar</button>
    </div>
  </form>
</dialog>

<dialog class="popup popup-pessoas" id="popup-pessoas" aria-labelledby="pessoas-titulo">
  <form method="dialog">
    <h2 id="pessoas-titulo">${um[0].toUpperCase() + um.slice(1)} para quem?</h2>
    <ul class="pessoas" id="pessoas"></ul>
    <div class="popup-acoes"><button class="btn btn-sec" value="">Cancelar</button></div>
  </form>
</dialog>`;
  }

  function contador(cfg) {
    const { um, varios } = cfg;
    document.querySelector('.vidro').insertAdjacentHTML('beforeend', htmlCard({ cfg, varios }));
    document.body.insertAdjacentHTML('beforeend', htmlPopups({ um, varios }));

    const fmt = (n) => Number(n || 0).toLocaleString('pt-BR');
    const comSinal = (n) => (n > 0 ? `+${fmt(n)}` : n < 0 ? `−${fmt(-n)}` : '0');
    const plural = (n, um, varios) => (Math.abs(n) === 1 ? um : varios);
    const nomeCurto = GGC.nomeCurto;
    const LIMITE = 50;   // por confirmação, igual ao banco

    // abaixo de 1 L mostra em ml ("800 ml"); a partir de 1 L, em litros ("1,2 L")
    const litragem = (ml) => (ml < 1000 ? `${fmt(ml)} ml` : `${(ml / 1000).toLocaleString('pt-BR', { maximumFractionDigits: 1 })} L`);

    const estado = {
      painel: null,       // último painel que veio do banco
      qtd: 0,             // quantidade montada com + e -, ainda não enviada
      enviando: false,
      para: null,         // membro que vai receber; null = a própria pessoa
      anosAbertos: false,
      porAno: null,       // [{ ano, total }] das canecas; null = ainda não chegou
    };

    /* ---------------- tela ---------------- */
    function render() {
      const p = estado.painel;
      if (!p) return;
      const anoAtual = p.ano === p.ano_atual;
      const meu = p.meu_total;

      $('total').textContent = fmt(p.total);
      $('total-rotulo').textContent = `${varios} do GGC em ${p.ano}`;
      $('litros').hidden = !(p.total > 0);
      $('litros').textContent = `≈ ${litragem(p.total * cfg.ml)}${cfg.sufixoLitros || ''}`;
      if (cfg.aoMostrar) cfg.aoMostrar(p);

      // quantidade montada: no máximo +50; não dá para tirar mais do que a pessoa tem, nem tirar dos outros
      const para = estado.para;
      const minimo = para ? 0 : -Math.min(LIMITE, Math.max(meu, 0));
      estado.qtd = Math.max(minimo, Math.min(LIMITE, estado.qtd));
      const q = estado.qtd;

      $('contador').hidden = !anoAtual;
      $('qtd').textContent = comSinal(q);
      $('qtd').classList.toggle('zero', q === 0);
      $('qtd-rotulo').textContent = q > 0 ? 'para somar' : q < 0 ? 'para tirar' : 'use + e −';
      $('para-nome').textContent = para ? nomeCurto(para) : 'você';
      $('para-av').hidden = !para;
      $('btn-para').textContent = para ? 'Trocar' : 'Outra pessoa';
      $('btn-para').setAttribute('aria-label', para ? 'Trocar a pessoa' : `Adicionar ${varios} para outra pessoa`);
      $('btn-para').disabled = estado.enviando;
      $('meu-linha').textContent = para ? `Vai contar para ${nomeCurto(para)}, não para você.` : `Você tem ${fmt(meu)} ${plural(meu, um, varios)} em ${p.ano}` + (q ? ` → vai ficar com ${fmt(meu + q)}` : '');
      $('btn-mais').disabled = estado.enviando || q >= LIMITE;
      $('btn-menos').disabled = estado.enviando || q <= minimo;
      $('btn-menos').title = para ? 'Para outra pessoa só dá para somar' : q <= minimo && meu <= 0 ? `Você não tem ${um} em ${p.ano} para tirar` : '';
      $('btn-confirmar').disabled = estado.enviando || q === 0;
      $('btn-confirmar').textContent = estado.enviando ? 'Enviando…' : q ? `Confirmar ${comSinal(q)}` : 'Confirmar';
      $('btn-zerar').classList.toggle('oculto', q === 0 || estado.enviando);

      $('aviso-ano').hidden = anoAtual;
      $('aviso-ano-texto').textContent = `O + e o - valem só para ${p.ano_atual}.`;
      $('ir-ano-atual').textContent = `Ver ${p.ano_atual}`;

      renderRanking(p);
      renderAnos(p);
    }

    /* Canecas "Ano a ano": a do recorde fica cheia e as outras enchem na proporção dela */
    function renderAnos(p) {
      const aberto = estado.anosAbertos;
      $('btn-anos').hidden = p.anos.length < 2;
      $('btn-anos').setAttribute('aria-expanded', String(aberto));
      $('btn-anos-texto').textContent = aberto ? 'Fechar' : 'Outros anos';
      $('anos').classList.toggle('aberta', aberto);

      // o painel é sempre a resposta mais nova para o ano dele
      const lista = estado.porAno || p.anos.map((ano) => ({ ano, total: null })).reverse();
      const anos = lista.map((a) => (a.ano === p.ano ? { ano: a.ano, total: p.total } : a));
      const recorde = Math.max(...anos.map((a) => a.total));
      const box = $('canecas');
      // só monta de novo se a lista de anos mudou: assim o foco fica na caneca tocada e o nível anima
      const chave = anos.map((a) => a.ano).join(',');
      if (box.dataset.anos !== chave) {
        box.dataset.anos = chave;
        box.innerHTML = anos.map((a) => `<button type="button" class="mini" data-ano="${Number(a.ano)}">
          <span class="mini-selo">Recorde</span>
          <span class="mini-total"></span>
          <span class="mini-caneca" aria-hidden="true"><span class="mini-alca"></span><span class="mini-copo"><span class="mini-nivel"></span></span></span>
          <span class="mini-ano">${Number(a.ano)}</span>
        </button>`).join('');
      }
      anos.forEach((a, i) => {
        const b = box.children[i];
        const ehRecorde = !!estado.porAno && a.total > 0 && a.total === recorde;
        const nivel = b.querySelector('.mini-nivel');
        b.classList.toggle('recorde', ehRecorde);
        b.setAttribute('aria-pressed', String(a.ano === p.ano));
        b.setAttribute('aria-label', a.total === null ? `${a.ano}: carregando`
          : `${a.ano}: ${fmt(a.total)} ${plural(a.total, um, varios)}${ehRecorde ? ', recorde' : ''}`);
        b.querySelector('.mini-total').textContent = a.total === null ? '–' : fmt(a.total);
        // mínimo de 18% para um restinho aparecer
        nivel.style.height = a.total > 0 ? `${Math.max(18, Math.round((a.total / recorde) * 94))}%` : '0';
        nivel.classList.toggle('tem', a.total > 0);
      });
    }

    function renderRanking(p) {
      const lista = $('lista');
      lista.textContent = '';
      const vazio = $('ranking-vazio');
      $('ranking-titulo').textContent = p.participo ? `Ranking ${p.ano}` : 'Ranking';
      $('fora').hidden = p.participo;
      $('btn-sair-ranking').hidden = !p.participo || !p.tem_ranking;
      if (!p.participo) { vazio.hidden = true; return; }
      if (!p.tem_ranking) {
        vazio.textContent = `Em ${p.ano} parte da contagem foi feita fora do site, então não tem ranking por membro.`;
        vazio.hidden = false;
        return;
      }
      const ranking = p.ranking.filter((r) => r.participa);
      if (!ranking.length) {
        vazio.textContent = `Ninguém no ranking de ${p.ano} ainda.`;
        vazio.hidden = false;
        return;
      }
      vazio.hidden = true;
      for (const r of ranking) {
        // posição só entre quem participa; empate divide a posição (a lista já vem em ordem)
        const posicao = ranking.findIndex((o) => o.total === r.total) + 1;
        const li = document.createElement('li');
        li.className = 'linha' + (r.eu ? ' eu' : '') + (posicao <= 3 ? ' podio' : '') + (posicao === 1 ? ' primeiro' : '');

        const pos = document.createElement('span');
        pos.className = 'pos';
        pos.textContent = `${posicao}º`;

        const av = document.createElement('span');
        av.className = 'av';
        av.setAttribute('aria-hidden', 'true');
        const nome = nomeCurto(r);
        GGC.preencherAvatar(av, r, nome[0]);

        const n = document.createElement('span');
        n.className = 'nome';
        n.textContent = nome;
        if (r.eu) {
          const s = document.createElement('small');
          s.textContent = ' (você)';
          n.appendChild(s);
        }

        const q = document.createElement('span');
        q.className = 'qtd';
        q.textContent = fmt(r.total);
        q.setAttribute('aria-label', `${fmt(r.total)} ${plural(r.total, um, varios)}`);

        li.append(pos, av, n, q);
        lista.appendChild(li);
      }
    }

    function pulsar() {
      if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
      const el = $('total');
      el.classList.remove('pulsa');
      void el.offsetWidth;   // reinicia a animação
      el.classList.add('pulsa');
    }


    /* ---------------- dados ---------------- */
    let pedido = 0;   // tocando em várias canecas seguidas, só a última resposta vale
    async function carregar(ano) {
      const meu = ++pedido;
      const { data, error } = await sb.rpc(cfg.rpc.painel, ano ? { p_ano: ano } : {});
      if (meu !== pedido) return;
      if (error) throw error;
      estado.painel = data;
      render();
    }

    async function buscarPorAno() {
      const { data, error } = await sb.rpc(cfg.rpc.porAno);
      if (error) throw error;
      estado.porAno = data;
      renderAnos(estado.painel);
    }

    // troca o ano da tela (canecas e "Ver ano atual"); descarta a quantidade montada
    function verAno(ano) {
      estado.qtd = 0;
      escolherPessoa(null);
      return carregar(ano).catch((e) => { console.error(e); GGC.avisar('Não deu para carregar esse ano.', { erro: true }); });
    }

    /* ---------------- lançar para outra pessoa ---------------- */
    // membro = null volta para a própria pessoa
    function escolherPessoa(membro) {
      estado.para = membro;
      if (membro) GGC.preencherAvatar($('para-av'), membro, nomeCurto(membro)[0]);
      render();
    }

    async function abrirPessoas() {
      $('btn-para').disabled = true;
      try {
        const { data, error } = await sb.rpc(cfg.rpc.membros);
        if (error) throw error;
        const ul = $('pessoas');
        ul.textContent = '';
        // "Você" primeiro, para voltar; os outros em ordem alfabética (já vem do banco)
        for (const m of [...data].sort((a, b) => b.eu - a.eu)) {
          const nome = nomeCurto(m);
          const li = document.createElement('li');
          li.innerHTML = '<button type="button" class="pessoa"><span class="av" aria-hidden="true"></span><span class="nome"></span></button>';
          const b = li.firstChild;
          b.setAttribute('aria-pressed', String(m.eu ? !estado.para : !!estado.para && estado.para.conta_id === m.conta_id));
          GGC.preencherAvatar(b.querySelector('.av'), m, nome[0]);
          b.querySelector('.nome').textContent = m.eu ? 'Você' : nome;
          if (!m.eu && m.nome !== nome) {
            const s = document.createElement('small');
            s.textContent = ` ${m.nome}`;
            b.querySelector('.nome').appendChild(s);
          }
          b.addEventListener('click', () => { $('popup-pessoas').close(); escolherPessoa(m.eu ? null : m); });
          ul.appendChild(li);
        }
        $('popup-pessoas').showModal();
        ul.scrollTop = 0;
      } catch (e) {
        console.error(e);
        GGC.avisar('Não deu para abrir a lista. Confira a internet e tente de novo.', { erro: true });
      } finally {
        $('btn-para').disabled = false;
      }
    }

    /* ---------------- entrar e sair do ranking ---------------- */
    async function participar(participa) {
      const botoes = [$('btn-sair-ranking'), $('btn-entrar-ranking')];
      botoes.forEach((b) => { b.disabled = true; });
      try {
        const { error } = await sb.rpc(cfg.rpc.participar, { p_participa: participa });
        if (error) throw error;
        await carregar(estado.painel.ano);
        GGC.avisar(participa ? 'Você entrou no ranking.' : 'Você saiu do ranking.');
      } catch (e) {
        console.error(e);
        GGC.avisar(GGC.msgErro(e, 'Não deu para mudar. Confira a internet e tente de novo.'), { erro: true });
      } finally {
        botoes.forEach((b) => { b.disabled = false; });
      }
    }

    // Confirmar: manda a quantidade montada (uma linha no log). Se der erro, a quantidade fica para tentar de novo.
    async function enviar() {
      const qtd = estado.qtd;
      const para = estado.para;
      if (!qtd || estado.enviando) return;
      estado.enviando = true;
      render();
      try {
        const { data, error } = para
          ? await sb.rpc(cfg.rpc.adicionarPara, { p_conta: para.conta_id, p_quantidade: qtd })
          : await sb.rpc(cfg.rpc.registrar, { p_delta: qtd });
        if (error) throw error;
        estado.painel = data;
        estado.qtd = 0;
        estado.para = null;   // a próxima volta a ser da própria pessoa
        pulsar();
        GGC.avisar(qtd > 0
          ? `Registrado: ${comSinal(qtd)} ${plural(qtd, um, varios)}${para ? ` para ${nomeCurto(para)}` : ''}.`
          : `Tirado: ${fmt(-qtd)} ${plural(qtd, um, varios)}.`);
      } catch (e) {
        console.error(e);
        GGC.avisar(GGC.msgErro(e, 'Não deu para registrar. Confira a internet e tente de novo.'), { erro: true });
      } finally {
        estado.enviando = false;
        render();
      }
    }

    /* ---------------- eventos ---------------- */
    $('btn-mais').addEventListener('click', () => { estado.qtd += 1; render(); });
    $('btn-menos').addEventListener('click', () => { estado.qtd -= 1; render(); });
    $('btn-zerar').addEventListener('click', () => { estado.qtd = 0; render(); });

    // quantidade negativa (tirar) passa pelo popup antes de ir para o banco
    $('btn-confirmar').addEventListener('click', () => {
      const p = estado.painel;
      const q = estado.qtd;
      if (!q) return;
      if (q > 0) { enviar(); return; }
      const n = -q;
      $('popup-titulo').textContent = `Tirar ${fmt(n)} ${plural(n, um, varios)}?`;
      $('popup-texto').textContent = `Sua contagem em ${p.ano} vai de ${fmt(p.meu_total)} para ${fmt(p.meu_total - n)}.`;
      $('popup-ok').textContent = `Tirar ${fmt(n)}`;
      $('popup-menos').returnValue = '';
      $('popup-menos').showModal();
    });
    $('popup-menos').addEventListener('close', () => {
      if ($('popup-menos').returnValue === 'confirmar') enviar();
    });

    $('btn-para').addEventListener('click', abrirPessoas);
    $('btn-sair-ranking').addEventListener('click', () => participar(false));
    $('btn-entrar-ranking').addEventListener('click', () => participar(true));

    $('btn-anos').addEventListener('click', () => {
      estado.anosAbertos = !estado.anosAbertos;
      renderAnos(estado.painel);   // só as canecas: remontar o ranking no meio do slide engasga
      if (!estado.anosAbertos) return;
      // muitos anos: começa com o escolhido à vista
      const b = $('canecas').querySelector('[aria-pressed="true"]');
      if (b) $('prateleira').scrollLeft = b.offsetLeft + b.offsetWidth / 2 - $('prateleira').clientWidth / 2;
      buscarPorAno().catch((e) => {
        console.error(e);
        if (!estado.porAno) GGC.avisar('Não deu para carregar os outros anos.', { erro: true });
      });
    });
    $('canecas').addEventListener('click', (e) => {
      const b = e.target.closest('.mini');
      if (b && Number(b.dataset.ano) !== estado.painel.ano) verAno(Number(b.dataset.ano));
    });
    $('ir-ano-atual').addEventListener('click', () => verAno(estado.painel.ano_atual));

    /* ---------------- início ---------------- */
    (async function iniciar() {
      const { conta } = await GGC.exigirSessao();   // qualquer membro logado

      // painel buscado antes de a página abrir: aparece na hora, e o carregar() logo abaixo confere
      const pronto = cfg.painelPronto && cfg.painelPronto(conta);
      if (pronto) { estado.painel = pronto; render(); }
      try {
        await carregar();
      } catch (e) {
        console.error(e);
        if (pronto) { GGC.avisar('Não deu para atualizar. Confira a internet.', { erro: true }); return; }
        $('total').textContent = '–';
        $('total-rotulo').textContent = 'Não deu para carregar. Recarregue a página.';
        return;
      }

      // deixa as canecas prontas para o "Outros anos" abrir na hora; se falhar, o toque tenta de novo
      if (estado.painel.anos.length > 1) buscarPorAno().catch(console.error);

      // alguém registrou, entrou ou saiu do ranking: atualiza total e ranking (a quantidade montada aqui continua como está;
      // durante o envio não recarrega, porque a resposta do Confirmar já traz o painel novo)
      let timer;
      const atualizar = () => {
        clearTimeout(timer);
        timer = setTimeout(() => {
          if (estado.enviando) return;
          carregar(estado.painel && estado.painel.ano).catch(console.error);
          // canecas abertas: o total do ano atual muda mesmo com outro ano na tela
          if (estado.anosAbertos) buscarPorAno().catch(console.error);
        }, 400);
      };
      sb.channel(varios)
        .on('postgres_changes', { event: 'INSERT', schema: 'public', table: `${varios}_log` }, atualizar)
        .on('postgres_changes', { event: '*', schema: 'public', table: `${varios}_fora_ranking` }, atualizar)
        .subscribe();
    })();
  }

  window.GGC = Object.assign(window.GGC || {}, { contador });
})();
