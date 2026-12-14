/* Tema claro ou escuro. Carregar no <head>, logo depois de css/tema.css, para aplicar antes de pintar:
     <script src="js/tema.js?v=1"></script>

   A escolha fica no aparelho (localStorage 'ggc-tema'): 'claro' (padrão), 'escuro' ou 'sistema' (igual ao celular).
   O tema aplicado vai em <html data-tema="claro|escuro">; as cores estão em css/tema.css.

   GGC.tema.escolha()        -> 'claro' | 'escuro' | 'sistema'
   GGC.tema.atual()          -> 'claro' | 'escuro' (o que está na tela)
   GGC.tema.escolher(valor)  -> grava e aplica na hora */
(function () {
  const CHAVE = 'ggc-tema';
  const OPCOES = ['claro', 'escuro', 'sistema'];
  const escuroNoAparelho = window.matchMedia ? window.matchMedia('(prefers-color-scheme: dark)') : null;

  function escolha() {
    let v = null;
    try { v = localStorage.getItem(CHAVE); } catch (e) { /* modo privado */ }
    return OPCOES.includes(v) ? v : 'claro';
  }
  function resolver(v) {
    if (v === 'sistema') return escuroNoAparelho && escuroNoAparelho.matches ? 'escuro' : 'claro';
    return v;
  }
  function aplicar() {
    document.documentElement.dataset.tema = resolver(escolha());
  }
  function escolher(v) {
    if (!OPCOES.includes(v)) return;
    try { localStorage.setItem(CHAVE, v); } catch (e) { /* modo privado: vale só nesta página */ }
    document.documentElement.dataset.tema = resolver(v);
  }

  aplicar();
  // "igual ao celular": acompanha a troca do aparelho com a página aberta
  if (escuroNoAparelho) {
    const mudou = () => { if (escolha() === 'sistema') aplicar(); };
    if (escuroNoAparelho.addEventListener) escuroNoAparelho.addEventListener('change', mudou);
    else if (escuroNoAparelho.addListener) escuroNoAparelho.addListener(mudou);
  }
  // outra aba trocou o tema
  window.addEventListener('storage', (e) => { if (e.key === CHAVE) aplicar(); });

  const atual = () => document.documentElement.dataset.tema;
  window.GGC = Object.assign(window.GGC || {}, { tema: { escolha, atual, escolher } });
})();
