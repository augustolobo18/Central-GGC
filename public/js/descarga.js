/* O segredo do menu: 3 toques no título dão a descarga e abrem o Cagômetro (cagometro.html).
     GGC.descarga.ligar(titulo, conta)
   - Os dois primeiros toques só tremem o título, o segundo mais forte. Parou por mais de 1,2 s, zera.
   - No terceiro, o título e os cards giram e descem pelo ralo, a água fecha e a página troca: 1,6 s ao todo.
   - A página e o painel já começam a ser buscados no primeiro toque; a animação nunca espera a rede.
   - Com "reduzir movimento" ligado no aparelho, abre direto.
   Tudo se mexe só com transform e opacity, que o navegador move sem repintar a tela. */
(function () {
  const DESTINO = 'cagometro.html';
  const TOQUES = 3;
  const INTERVALO = 1200;   // ms entre um toque e outro
  const DURACAO = 1600;     // ms da descarga inteira
  const CSS = `
    .ggc-descarga{position:fixed;inset:0;z-index:0;overflow:hidden;pointer-events:none;background:var(--agua-base)}
    .ggc-descarga svg{position:absolute;left:50%;top:50%;width:150vmax;height:150vmax;margin:-75vmax 0 0 -75vmax}
    .ggc-tampa{position:fixed;left:50%;top:50%;width:150vmax;height:150vmax;margin:-75vmax 0 0 -75vmax;border-radius:50%;z-index:2;
      pointer-events:none;background:var(--agua-base);transform:scale(0)}
    .ggc-descendo{overflow:hidden}
    .ggc-descendo .pagina{pointer-events:none}
    .ggc-descendo .ggc-topo{opacity:0;transition:opacity .2s}
    .ggc-descendo .vidro{background:none;border-color:transparent;-webkit-backdrop-filter:none;backdrop-filter:none}`;

  // redemoinho: braços em espiral que engrossam para fora, com o ralo no meio
  function redemoinho() {
    const ponto = (ang, giro) => {
      const r = 5 * Math.exp(.36 * ang);
      return `${(r * Math.cos(ang + giro)).toFixed(1)} ${(r * Math.sin(ang + giro)).toFixed(1)}`;
    };
    const cores = ['#fff', 'var(--ciano)', 'var(--ciano-claro)'];
    let bracos = '';
    for (let i = 0; i < 9; i++) {
      const giro = (i * 2 * Math.PI) / 9;
      const fora = [], dentro = [];
      for (let a = 0; a < 9.1; a += .1) {
        fora.push(ponto(a, giro));
        dentro.unshift(ponto(a, giro + (i % 3 ? .34 : .2)));
      }
      bracos += `<path d="M${fora.join('L')}L${dentro.join('L')}Z" style="fill:${cores[i % 3]}" opacity="${i % 3 ? .5 : .8}"/>`;
    }
    return `<svg aria-hidden="true" viewBox="-100 -100 200 200">${bracos}<circle r="9" style="fill:var(--marinho)"/></svg>`;
  }

  // caminho em espiral de um elemento até o meio da tela, encolhendo
  function espiral(el) {
    const q = el.getBoundingClientRect();
    const dx = q.left + q.width / 2 - innerWidth / 2;
    const dy = q.top + q.height / 2 - innerHeight / 2;
    return Array.from({ length: 25 }, (_, i) => {
      const t = (i / 24) ** 1.7;   // começa devagar e acelera
      const resta = 1 - t;
      const a = t * Math.PI * 2.2;
      const x = (dx * Math.cos(a) - dy * Math.sin(a)) * resta - dx;
      const y = (dx * Math.sin(a) + dy * Math.cos(a)) * resta - dy;
      return { transform: `translate(${x}px,${y}px) rotate(${t * 540}deg) scale(${resta})` };
    });
  }

  let descendo = false;
  function dar(titulo) {
    descendo = true;
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) { location.href = DESTINO; return; }
    const pecas = [titulo, ...document.querySelectorAll('.destinos .card')];
    const caminhos = pecas.map(espiral);   // mede tudo antes de mexer na tela
    const estilo = document.createElement('style');
    estilo.textContent = CSS;
    const agua = document.createElement('div');
    agua.className = 'ggc-descarga';
    agua.innerHTML = redemoinho();
    const tampa = document.createElement('div');
    tampa.className = 'ggc-tampa';
    document.head.appendChild(estilo);
    document.body.append(agua, tampa);
    document.documentElement.classList.add('ggc-descendo');

    const fim = { fill: 'both' };
    const animacoes = [
      agua.animate({ opacity: [0, 1] }, { duration: 220, ...fim }),
      agua.firstChild.animate({ transform: ['rotate(0) scale(1.15)', 'rotate(700deg) scale(1)'] }, { duration: DURACAO, easing: 'cubic-bezier(.3,0,.7,1)', ...fim }),
      ...pecas.map((el, i) => el.animate(caminhos[i], { duration: DURACAO - 500, delay: i * 70, ...fim })),
      tampa.animate({ transform: ['scale(0)', 'scale(1)'] }, { duration: 300, delay: DURACAO - 300, easing: 'ease-in', ...fim }),
    ];
    setTimeout(() => { location.href = DESTINO; }, DURACAO);

    // voltou pelo botão do celular e o navegador guardou a página: o menu reaparece inteiro
    addEventListener('pageshow', (e) => {
      if (!e.persisted) return;
      animacoes.forEach((a) => a.cancel());
      [estilo, agua, tampa].forEach((n) => n.remove());
      document.documentElement.classList.remove('ggc-descendo');
      descendo = false;
    }, { once: true });
  }

  // deixa a página no cache e o painel guardado para o Cagômetro abrir pronto
  function adiantar(conta) {
    const link = document.createElement('link');
    link.rel = 'prefetch';
    link.href = DESTINO;
    document.head.appendChild(link);
    sb.rpc('cagadas_painel').then(({ data, error }) => {
      if (!error) sessionStorage.setItem('ggc-cagometro', JSON.stringify({ conta: conta.id, painel: data }));
    }).catch(console.error);
  }

  function ligar(titulo, conta) {
    let toques = 0, ultimo = 0;
    titulo.addEventListener('click', () => {
      if (descendo) return;
      const agora = Date.now();
      toques = agora - ultimo > INTERVALO ? 1 : toques + 1;
      ultimo = agora;
      if (toques === 1) adiantar(conta);
      if (toques >= TOQUES) { toques = 0; dar(titulo); return; }
      if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
      const g = toques * 2.5;
      titulo.animate({ transform: ['none', `rotate(${-g}deg)`, `rotate(${g}deg)`, `rotate(${-g / 2}deg)`, 'none'] }, { duration: 320, easing: 'ease-out' });
    });
  }

  window.GGC = Object.assign(window.GGC || {}, { descarga: { ligar } });
})();
