/* Topo único das páginas da Central GGC: [Voltar] ......... [ações da página] [avatar + nome] [Sair]

   Uso (carregar depois de js/auth.js):
     <header class="ggc-topo" data-voltar="menu.html" data-voltar-texto="Voltar ao menu">
       <!-- opcional: botões extras da página, com o ícone em data-icone -->
       <a id="btn-admin" href="admin-futebol.html" data-icone="trofeu" hidden>Competições</a>
     </header>

   - Sem data-voltar, não tem botão de voltar (ex.: o menu principal).
   - class="ggc-topo ggc-topo-largo": faixa larga padrão das telas azuis (até 1120px, folga 24/32px; 16px no celular).
   - data-ambiente="admin" para as telas de admin (fundo cinza); sem isso, o visual de vidro das telas azuis.
   - No celular os botões viram só o ícone (o nome fica no aria-label).
   - O avatar (#iniciais) e o nome (#nome-chip) são preenchidos sozinhos pelo GGC.exigirSessao().
     O dev usa o avatar para trocar a visão (auth.js). O botão Sair (#btn-sair) já chama GGC.sair().
   - GGC.topo.voltar(href, texto) troca o destino do Voltar depois (ex.: votante volta para outro lugar).
   - GGC.topo.preencher(conta) preenche avatar e nome à mão (modo teste do início). */
(function () {
  const SVG = (d, w) => `<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${w || 2.2}" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`;
  const ICONES = {
    voltar: SVG('<path d="M19 12H5"/><path d="M11 6l-6 6 6 6"/>', 2.4),
    sair: SVG('<path d="M15 4h3a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-3"/><path d="M10 17l-5-5 5-5"/><path d="M5 12h11"/>'),
    trofeu: SVG('<path d="M8 21h8"/><path d="M12 17v4"/><path d="M7 4h10v5a5 5 0 0 1-10 0V4z"/><path d="M17 5h3v2a3 3 0 0 1-3 3"/><path d="M7 5H4v2a3 3 0 0 0 3 3"/>'),
    pessoas: SVG('<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20a6.5 6.5 0 0 1 13 0"/><path d="M16 4.5a3.5 3.5 0 0 1 0 7"/><path d="M18 14a6.5 6.5 0 0 1 3.5 6"/>'),
  };

  const CSS = `
    .ggc-topo{display:flex;align-items:center;justify-content:space-between;gap:10px;min-width:0;font-family:inherit}
    .ggc-topo-dir{display:flex;align-items:center;gap:10px;min-width:0;margin-left:auto}
    .ggc-topo-btn{flex-shrink:0;box-sizing:border-box;height:44px;padding:0 16px;display:inline-flex;align-items:center;justify-content:center;gap:8px;
      border-radius:999px;border:1.5px solid rgba(255,255,255,.45);background:rgba(255,255,255,.12);color:#fff;
      font:inherit;font-size:14px;font-weight:800;line-height:1;text-decoration:none;white-space:nowrap;cursor:pointer;-webkit-tap-highlight-color:transparent}
    .ggc-topo-btn:hover{background:rgba(255,255,255,.22)}
    .ggc-topo-btn:focus-visible{outline:3px solid #fff;outline-offset:3px}
    .ggc-topo-btn[hidden]{display:none}
    .ggc-topo-btn svg{width:18px;height:18px;flex-shrink:0}
    .ggc-topo-chip{box-sizing:border-box;height:44px;padding:4px 16px 4px 4px;display:flex;align-items:center;gap:10px;min-width:0;
      border-radius:999px;background:var(--m-sup-92);color:var(--m-sup-texto)}
    .ggc-topo-avatar{flex-shrink:0;width:36px;height:36px;border-radius:50%;background:#FFC21A;color:#0B2A4A;
      display:flex;align-items:center;justify-content:center;font-weight:900;font-size:14px;overflow:hidden}
    .ggc-topo-nome{font-size:15px;font-weight:700;max-width:160px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
    .ggc-topo-nome:empty{display:none}
    .ggc-topo-chip:has(.ggc-topo-nome:empty){padding-right:4px}

    /* faixa larga padrão das telas azuis (mesma largura e folga do menu) */
    .ggc-topo.ggc-topo-largo{box-sizing:border-box;width:100%;max-width:1120px;margin:0 auto;padding:24px 32px}

    /* telas de admin (fundo claro) */
    .ggc-topo[data-ambiente="admin"] .ggc-topo-btn{border-color:var(--borda);background:var(--card);color:var(--ink);font-weight:700}
    .ggc-topo[data-ambiente="admin"] .ggc-topo-btn:hover{background:var(--topo-hover)}
    .ggc-topo[data-ambiente="admin"] .ggc-topo-btn:focus-visible{outline-color:var(--foco)}
    .ggc-topo[data-ambiente="admin"] .ggc-topo-chip{background:var(--card);border:1.5px solid var(--borda);color:var(--ink)}
    .ggc-topo[data-ambiente="admin"] .ggc-topo-avatar{width:34px;height:34px;background:var(--btn-escuro);color:var(--btn-escuro-texto)}
    .ggc-topo[data-ambiente="admin"] .ggc-topo-nome{font-weight:600}

    /* celular: os botões viram só o ícone */
    @media (max-width:600px){
      .ggc-topo.ggc-topo-largo{padding:16px}
      .ggc-topo-dir{gap:8px}
      .ggc-topo-btn{width:44px;padding:0}
      .ggc-topo-rotulo{display:none}
      .ggc-topo-nome{max-width:110px}
    }
    @media (max-width:360px){
      .ggc-topo-nome{display:none}
      .ggc-topo-chip{padding-right:4px}
    }`;

  function el(tag, cls) {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    return e;
  }
  // transforma um link/botão em botão do topo: ícone + rótulo (que some no celular)
  function botao(b, icone, texto) {
    b.classList.add('ggc-topo-btn');
    b.setAttribute('aria-label', texto);
    b.title = texto;
    b.innerHTML = (ICONES[icone] || '') + '<span class="ggc-topo-rotulo"></span>';
    b.querySelector('.ggc-topo-rotulo').textContent = texto;
    return b;
  }

  function montar(h) {
    if (h.dataset.montado) return;
    h.dataset.montado = '1';
    const acoes = [...h.children];
    h.textContent = '';

    if (h.dataset.voltar) {
      const v = el('a');
      v.id = 'ggc-voltar';
      v.href = h.dataset.voltar;
      h.appendChild(botao(v, 'voltar', h.dataset.voltarTexto || 'Voltar'));
    }

    const dir = el('div', 'ggc-topo-dir');
    for (const a of acoes) {
      const escondido = a.hidden;
      botao(a, a.dataset.icone, a.textContent.trim());
      a.hidden = escondido;
      dir.appendChild(a);
    }
    const chip = el('div', 'ggc-topo-chip');
    const av = el('span', 'ggc-topo-avatar');
    av.id = 'iniciais';
    av.setAttribute('aria-hidden', 'true');
    av.textContent = '?';
    const nome = el('span', 'ggc-topo-nome');
    nome.id = 'nome-chip';
    chip.append(av, nome);
    const sair = el('button');
    sair.type = 'button';
    sair.id = 'btn-sair';
    botao(sair, 'sair', 'Sair');
    sair.addEventListener('click', () => window.GGC.sair());
    dir.append(chip, sair);
    h.appendChild(dir);
  }

  function montarTodos() {
    if (!document.getElementById('ggc-topo-css')) {
      const s = el('style');
      s.id = 'ggc-topo-css';
      s.textContent = CSS;
      document.head.appendChild(s);
    }
    document.querySelectorAll('header.ggc-topo').forEach(montar);
  }

  const nomeCurto = (c) => (c.apelido || String(c.nome || '').split(' ')[0] || '').trim();

  function preencher(conta) {
    montarTodos();
    const av = document.getElementById('iniciais');
    const nome = document.getElementById('nome-chip');
    if (!av || !conta || av.closest('.ggc-topo') === null) return;
    const apelido = nomeCurto(conta);
    if (nome) nome.textContent = apelido;
    window.GGC.preencherAvatar(av, conta, apelido[0]);
  }

  function voltar(href, texto) {
    const v = document.getElementById('ggc-voltar');
    if (!v) return;
    v.href = href;
    if (texto) {
      v.setAttribute('aria-label', texto);
      v.title = texto;
      v.querySelector('.ggc-topo-rotulo').textContent = texto;
    }
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', montarTodos);
  else montarTodos();

  window.GGC = window.GGC || {};
  window.GGC.topo = { montar: montarTodos, preencher, voltar };
})();
